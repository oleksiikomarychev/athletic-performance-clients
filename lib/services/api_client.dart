import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../config/api_config.dart';
import 'logger_service.dart';
import 'base_api_service.dart';
import 'local_cache_store.dart';

class SwrSnapshot<T> {
  final T data;
  final bool fromCache;
  final bool isExpired;
  final bool isOfflineFallback;
  final DateTime? savedAt;
  final Object? lastError;

  const SwrSnapshot({
    required this.data,
    required this.fromCache,
    required this.isExpired,
    required this.isOfflineFallback,
    this.savedAt,
    this.lastError,
  });
}

class ApiClient {
  final http.Client _httpClient;
  final Map<String, String> _defaultHeaders;
  final LocalCacheStore? _cacheOverride;
  final String? Function()? _userIdProvider;
  final String Function()? _baseUrlProvider;
  final LoggerService _logger = LoggerService('ApiClient');

  static LocalCacheStore? _cache;
  static const int _isolateJsonThresholdChars = 16384;

  static dynamic _jsonDecodeTopLevel(String source) => json.decode(source);

  static bool _jsonValuesEqual(dynamic a, dynamic b) {
    if (identical(a, b)) return true;
    if (a is Map && b is Map) {
      if (a.length != b.length) return false;
      for (final entry in a.entries) {
        final key = entry.key;
        if (!b.containsKey(key)) return false;
        if (!_jsonValuesEqual(entry.value, b[key])) return false;
      }
      return true;
    }
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_jsonValuesEqual(a[i], b[i])) return false;
      }
      return true;
    }
    return a == b;
  }

  ApiClient({
    http.Client? httpClient,
    Map<String, String>? defaultHeaders,
    LocalCacheStore? cacheStore,
    String? Function()? userIdProvider,
    String Function()? baseUrlProvider,
  }) :
    _httpClient = httpClient ?? http.Client(),
    _cacheOverride = cacheStore,
    _userIdProvider = userIdProvider,
    _baseUrlProvider = baseUrlProvider,
    _defaultHeaders = {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      ...?defaultHeaders,
    };
  factory ApiClient.create() {
    return ApiClient();
  }

  String _truncateForLog(String value, {int maxLen = 800}) {
    if (value.length <= maxLen) return value;
    return '${value.substring(0, maxLen)}…(truncated ${value.length - maxLen} chars)';
  }

  Future<dynamic> postMultipart(
    String endpoint, {
    Map<String, dynamic>? queryParams,
    required List<int> bytes,
    required String fileField,
    required String filename,
    MediaType? contentType,
    String? context,
    Duration timeout = const Duration(seconds: 5000),
  }) async {
    final uri = _buildUri(endpoint, queryParams: queryParams);

    Future<dynamic> sendOnce({required bool forceRefresh}) async {
      final authHeaders = await _getHeaders(forceRefresh: forceRefresh);
      final headers = <String, String>{
        if (authHeaders['Authorization'] != null) 'Authorization': authHeaders['Authorization']!,
        'Accept': 'application/json',
      };

      final request = http.MultipartRequest('POST', uri);
      request.headers.addAll(headers);
      request.files.add(
        http.MultipartFile.fromBytes(
          fileField,
          bytes,
          filename: filename,
          contentType: contentType,
        ),
      );

      final streamed = await request.send().timeout(timeout);
      final response = await http.Response.fromStream(streamed);
      _logResponse(response, context: context);
      return await _handleResponse(response);
    }

    _logRequest('POST(multipart)', uri, context: context);
    try {
      final result = await sendOnce(forceRefresh: false);
      return result;
    } catch (e) {
      if (e is ApiException && e.statusCode == 401) {
        try {
          await FirebaseAuth.instance.currentUser?.getIdToken(true);
          return await sendOnce(forceRefresh: true);
        } catch (e2) {
          _logError('POST(multipart/retry)', uri, e2, context: context);
          rethrow;
        }
      }
      _logError('POST(multipart)', uri, e, context: context);
      rethrow;
    }
  }

  Future<LocalCacheStore> _getCache() async {
    final override = _cacheOverride;
    if (override != null) return override;
    final existing = _cache;
    if (existing != null) return existing;
    final created = await LocalCacheStore.instance();
    _cache = created;
    return created;
  }

  String _getBaseUrlForCache() {
    final provider = _baseUrlProvider;
    if (provider != null) return provider();
    return ApiConfig.getBaseUrl();
  }

  String _buildFullUrl(String endpoint) {
    final provider = _baseUrlProvider;
    if (provider == null) {
      return ApiConfig.buildFullUrl(endpoint);
    }
    final rawBase = provider();
    final base = rawBase.endsWith('/')
        ? rawBase.substring(0, rawBase.length - 1)
        : rawBase;
    final cleanPath = endpoint.startsWith('/') ? endpoint.substring(1) : endpoint;
    return '$base/$cleanPath';
  }

  Uri _buildUri(
    String endpoint, {
    Map<String, dynamic>? queryParams,
  }) {
    final url = _buildFullUrl(endpoint);
    final base = Uri.parse(url);
    if (queryParams == null || queryParams.isEmpty) {
      return base;
    }

    final merged = <String, List<String>>{...base.queryParametersAll};
    for (final entry in queryParams.entries) {
      final key = entry.key;
      final value = entry.value;
      if (key.trim().isEmpty || value == null) continue;

      if (value is Iterable) {
        final values = value
            .where((v) => v != null)
            .map((v) => v.toString())
            .where((v) => v.trim().isNotEmpty)
            .toList(growable: false);
        if (values.isEmpty) continue;
        merged[key] = values;
      } else {
        merged[key] = [value.toString()];
      }
    }

    final parts = <String>[];
    final keys = merged.keys.toList()..sort();
    for (final k in keys) {
      final values = (merged[k] ?? const <String>[]).toList();
      for (final v in values) {
        parts.add('${Uri.encodeQueryComponent(k)}=${Uri.encodeQueryComponent(v)}');
      }
    }
    final query = parts.join('&');
    return base.replace(query: query);
  }

  String? _currentUserIdForCache() {
    final provider = _userIdProvider;
    if (provider != null) return provider();
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  String _cacheNamespace(String baseUrl, String userId) {
    return '${Uri.encodeComponent(baseUrl)}:${Uri.encodeComponent(userId)}';
  }

  String _cacheKeyForRequest({
    required String method,
    required Uri uri,
    required String baseUrl,
    required String userId,
  }) {
    final ns = _cacheNamespace(baseUrl, userId);

    final qp = uri.queryParametersAll;
    final parts = <String>[];
    final keys = qp.keys.toList()..sort();
    for (final k in keys) {
      final values = (qp[k] ?? []).toList()..sort();
      for (final v in values) {
        parts.add('${Uri.encodeQueryComponent(k)}=${Uri.encodeQueryComponent(v)}');
      }
    }
    final canonical = parts.join('&');
    final requestId = canonical.isEmpty ? uri.path : '${uri.path}?$canonical';
    final encodedRequestId = Uri.encodeComponent(requestId);

    return 'cache:v1:$ns:$method:$encodedRequestId';
  }

  Future<dynamic> getCachedGet(
    String endpoint, {
    Map<String, dynamic>? queryParams,
    bool allowExpired = true,
  }) async {
    final userId = _currentUserIdForCache();
    if (userId == null || userId.isEmpty) return null;
    final baseUrl = _getBaseUrlForCache();
    final uri = _buildUri(endpoint, queryParams: queryParams);
    try {
      final store = await _getCache();
      final cacheKey = _cacheKeyForRequest(method: 'GET', uri: uri, baseUrl: baseUrl, userId: userId);
      final entry = await store.getEntry(cacheKey);
      if (entry == null) return null;
      if (!allowExpired && entry.isExpired) return null;
      return entry.data;
    } catch (_) {
      return null;
    }
  }

  Future<void> setCachedGet(
    String endpoint,
    dynamic data, {
    Map<String, dynamic>? queryParams,
    required int ttlSeconds,
    List<String> groups = const [],
    bool pinned = false,
  }) async {
    final userId = _currentUserIdForCache();
    if (userId == null || userId.isEmpty) return;
    final baseUrl = _getBaseUrlForCache();
    final uri = _buildUri(endpoint, queryParams: queryParams);
    try {
      final store = await _getCache();
      final cacheKey = _cacheKeyForRequest(method: 'GET', uri: uri, baseUrl: baseUrl, userId: userId);
      await store.setEntry(
        cacheKey,
        data,
        ttlSeconds: ttlSeconds,
        groups: _namespacedGroups(groups, baseUrl: baseUrl, userId: userId),
        pinned: pinned,
      );
    } catch (_) {}
  }

  List<String> _namespacedGroups(
    Iterable<String> groups, {
    required String baseUrl,
    required String userId,
  }) {
    final ns = _cacheNamespace(baseUrl, userId);
    final out = <String>[];
    for (final g in groups) {
      final trimmed = g.trim();
      if (trimmed.isEmpty) continue;
      out.add('cache_group:v1:$ns:$trimmed');
    }
    return out;
  }

  Future<void> invalidateCacheGroups(Iterable<String> groups) async {
    final userId = _currentUserIdForCache();
    if (userId == null || userId.isEmpty) return;
    final baseUrl = _getBaseUrlForCache();
    final store = await _getCache();
    await store.invalidateGroups(
      _namespacedGroups(groups, baseUrl: baseUrl, userId: userId),
    );
  }

  Future<void> clearCacheForCurrentUser() async {
    final userId = _currentUserIdForCache();
    if (userId == null || userId.isEmpty) return;
    final baseUrl = _getBaseUrlForCache();
    final ns = _cacheNamespace(baseUrl, userId);
    final store = await _getCache();
    await store.clearByPrefix('cache:v1:$ns:');
    await store.clearByPrefix('cache_index:v1:cache_group:v1:$ns:');
    await store.clearByPrefix('cache_lru:v1:$ns');
  }
  Future<dynamic> patch(
    String endpoint,
    Map<String, dynamic> data, {
    Map<String, dynamic>? queryParams,
    String? context,
    Duration timeout = const Duration(seconds: ApiConfig.receiveTimeout),
  }) async {
    final url = ApiConfig.buildFullUrl(endpoint);
    final uri = Uri.parse(url).replace(queryParameters: queryParams);

    _logRequest('PATCH', uri, body: data, context: context);
    try {
      final headers = {
        ..._defaultHeaders,
        ...await _getHeaders(),
      };
      final response = await _httpClient.patch(
        uri,
        headers: headers,
        body: json.encode(data),
      ).timeout(timeout);

      if (response.statusCode == 401) {
        try {
          await FirebaseAuth.instance.currentUser?.getIdToken(true);
          final retryHeaders = {
            ..._defaultHeaders,
            ...await _getHeaders(forceRefresh: true),
          };
          final retryResponse = await _httpClient
              .patch(
                uri,
                headers: retryHeaders,
                body: json.encode(data),
              )
              .timeout(timeout);
          _logResponse(retryResponse, context: context);
          return await _handleResponse(retryResponse);
        } catch (e) {
          _logError('PATCH(retry)', uri, e, context: context);
        }
      }

      _logResponse(response, context: context);
      return await _handleResponse(response);
    } catch (e) {
      _logError('PATCH', uri, e, context: context);
      rethrow;
    }
  }

  Stream<SwrSnapshot<dynamic>> getSWRWithMeta(
    String endpoint, {
    Map<String, dynamic>? queryParams,
    String? context,
    required int ttlSeconds,
    List<String> groups = const [],
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
    bool pinned = false,
    Duration timeout = const Duration(seconds: ApiConfig.receiveTimeout),
  }) async* {
    final userId = _currentUserIdForCache();
    final hasCacheUser = userId != null && userId.isNotEmpty;
    String? baseUrl;
    Uri? uri;

    bool yieldedCache = false;
    bool cachedWasFresh = false;
    bool cachedWasExpired = false;
    dynamic cachedData;
    DateTime? cachedSavedAt;

    if (hasCacheUser) {
      try {
        baseUrl = _getBaseUrlForCache();
        uri = _buildUri(endpoint, queryParams: queryParams);
        final store = await _getCache();
        final cacheKey = _cacheKeyForRequest(
          method: 'GET',
          uri: uri,
          baseUrl: baseUrl,
          userId: userId,
        );
        final entry = await store.getEntry(cacheKey);
        if (entry != null &&
            entry.data != null &&
            (emitExpired || !entry.isExpired)) {
          yieldedCache = true;
          cachedWasExpired = entry.isExpired;
          cachedWasFresh = !entry.isExpired;
          cachedData = entry.data;
          cachedSavedAt = DateTime.fromMillisecondsSinceEpoch(
            entry.savedAtEpochSeconds * 1000,
            isUtc: true,
          );
          yield SwrSnapshot<dynamic>(
            data: entry.data,
            fromCache: true,
            isExpired: entry.isExpired,
            isOfflineFallback: false,
            savedAt: cachedSavedAt,
          );
        }
      } catch (_) {
        yieldedCache = false;
        cachedWasFresh = false;
        cachedWasExpired = false;
        cachedData = null;
        cachedSavedAt = null;
      }
    }

    if (yieldedCache && cachedWasFresh && skipNetworkIfFresh) {
      return;
    }

    try {
      final fresh = await get(
        endpoint,
        queryParams: queryParams,
        context: context,
        timeout: timeout,
      );

      if (fresh != null && hasCacheUser) {
        try {
          final resolvedBaseUrl = baseUrl ?? _getBaseUrlForCache();
          final resolvedUri = uri ?? _buildUri(endpoint, queryParams: queryParams);
          final store = await _getCache();
          final cacheKey = _cacheKeyForRequest(
            method: 'GET',
            uri: resolvedUri,
            baseUrl: resolvedBaseUrl,
            userId: userId,
          );
          await store.setEntry(
            cacheKey,
            fresh,
            ttlSeconds: ttlSeconds,
            groups: _namespacedGroups(
              groups,
              baseUrl: resolvedBaseUrl,
              userId: userId,
            ),
            pinned: pinned,
          );
        } catch (_) {}
      }

      if (!yieldedCache ||
          !_jsonValuesEqual(cachedData, fresh) ||
          cachedWasExpired) {
        yield SwrSnapshot<dynamic>(
          data: fresh,
          fromCache: false,
          isExpired: false,
          isOfflineFallback: false,
          savedAt: DateTime.now().toUtc(),
        );
      }
    } catch (e) {
      if (yieldedCache) {
        yield SwrSnapshot<dynamic>(
          data: cachedData,
          fromCache: true,
          isExpired: cachedWasExpired,
          isOfflineFallback: true,
          savedAt: cachedSavedAt,
          lastError: e,
        );
        return;
      }
      rethrow;
    }
  }

  Stream<dynamic> getSWR(
    String endpoint, {
    Map<String, dynamic>? queryParams,
    String? context,
    required int ttlSeconds,
    List<String> groups = const [],
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
    bool pinned = false,
    Duration timeout = const Duration(seconds: ApiConfig.receiveTimeout),
  }) async* {
    await for (final snapshot in getSWRWithMeta(
      endpoint,
      queryParams: queryParams,
      context: context,
      ttlSeconds: ttlSeconds,
      groups: groups,
      emitExpired: emitExpired,
      skipNetworkIfFresh: skipNetworkIfFresh,
      pinned: pinned,
      timeout: timeout,
    )) {
      if (snapshot.isOfflineFallback) continue;
      yield snapshot.data;
    }
  }
  Future<Map<String, String>> _getHeaders({bool forceRefresh = false}) async {
    String? idToken;
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        idToken = await user.getIdToken(forceRefresh);
      }
    } catch (e) {

    }

    return {
      'Content-Type': 'application/json',
      if (idToken != null) 'Authorization': 'Bearer $idToken',
    };
  }

  Future<dynamic> get(
    String endpoint, {
    Map<String, dynamic>? queryParams,
    String? context,
    Duration timeout = const Duration(seconds: ApiConfig.receiveTimeout),
  }) async {
    final uri = _buildUri(endpoint, queryParams: queryParams);

    _logRequest('GET', uri, context: context);
    try {
      final headers = {
        ..._defaultHeaders,
        ...await _getHeaders(),
      };
      http.Response response;
      try {
        response = await _httpClient.get(
          uri,
          headers: headers,
        ).timeout(timeout);
      } on TimeoutException catch (e) {
        _logError('GET(timeout/retry)', uri, e, context: context);
        response = await _httpClient.get(
          uri,
          headers: headers,
        ).timeout(timeout);
      }

      if (kDebugMode) {
        _logger.d('GET ${uri.toString()} -> ${response.statusCode}');
        _logger.d('GET body: ${_truncateForLog(response.body)}');
      }

      if (response.statusCode == 401) {

        try {
          await FirebaseAuth.instance.currentUser?.getIdToken(true);
          final retryHeaders = {
            ..._defaultHeaders,
            ...await _getHeaders(forceRefresh: true),
          };
          final retryResponse = await _httpClient
              .get(uri, headers: retryHeaders)
              .timeout(timeout);
          _logResponse(retryResponse, context: context);
          return await _handleResponse(retryResponse);
        } catch (e) {
          _logError('GET(retry)', uri, e, context: context);
        }
      }

      _logResponse(response, context: context);
      return await _handleResponse(response);
    } catch (e) {
      _logError('GET', uri, e, context: context);
      rethrow;
    }
  }
  Future<dynamic> post(
    String endpoint,
    dynamic data, {
    Map<String, dynamic>? queryParams,
    String? context,
    Duration timeout = const Duration(seconds: ApiConfig.receiveTimeout),
  }) async {
    final uri = _buildUri(endpoint, queryParams: queryParams);

    _logRequest('POST', uri, body: data, context: context);
    try {
      final headers = {
        ..._defaultHeaders,
        ...await _getHeaders(),
      };

      if (kDebugMode) {
        _logger.d('POST ${uri.toString()}');
        try {
          _logger.d('POST body: ${_truncateForLog(json.encode(data))}');
        } catch (_) {}
      }

      final response = await _httpClient.post(
        uri,
        headers: headers,
        body: json.encode(data),
      ).timeout(timeout);

      if (kDebugMode) {
        _logger.d('POST ${uri.toString()} -> ${response.statusCode}');
        _logger.d('POST body: ${_truncateForLog(response.body)}');
      }

      if (response.statusCode == 401) {
        try {
          await FirebaseAuth.instance.currentUser?.getIdToken(true);
          final retryHeaders = {
            ..._defaultHeaders,
            ...await _getHeaders(forceRefresh: true),
          };
          final retryResponse = await _httpClient
              .post(
                uri,
                headers: retryHeaders,
                body: json.encode(data),
              )
              .timeout(timeout);
          _logResponse(retryResponse, context: context);
          return await _handleResponse(retryResponse);
        } catch (e) {
          _logError('POST(retry)', uri, e, context: context);
        }
      }

      _logResponse(response, context: context);
      return await _handleResponse(response);
    } catch (e) {
      _logError('POST', uri, e, context: context);
      rethrow;
    }
  }

  Future<dynamic> put(
    String endpoint,
    Map<String, dynamic> data, {
    Map<String, dynamic>? queryParams,
    String? context,
    Duration timeout = const Duration(seconds: ApiConfig.receiveTimeout),
  }) async {
    final uri = _buildUri(endpoint, queryParams: queryParams);

    _logRequest('PUT', uri, body: data, context: context);
    try {
      final headers = {
        ..._defaultHeaders,
        ...await _getHeaders(),
      };
      final response = await _httpClient.put(
        uri,
        headers: headers,
        body: json.encode(data),
      ).timeout(timeout);

      if (response.statusCode == 401) {
        try {
          await FirebaseAuth.instance.currentUser?.getIdToken(true);
          final retryHeaders = {
            ..._defaultHeaders,
            ...await _getHeaders(forceRefresh: true),
          };
          final retryResponse = await _httpClient
              .put(
                uri,
                headers: retryHeaders,
                body: json.encode(data),
              )
              .timeout(timeout);
          _logResponse(retryResponse, context: context);
          return await _handleResponse(retryResponse);
        } catch (e) {
          _logError('PUT(retry)', uri, e, context: context);
        }
      }

      _logResponse(response, context: context);
      return await _handleResponse(response);
    } catch (e) {
      _logError('PUT', uri, e, context: context);
      rethrow;
    }
  }

  Future<dynamic> delete(
    String endpoint, {
    Map<String, dynamic>? queryParams,
    String? context,
    Duration timeout = const Duration(seconds: ApiConfig.receiveTimeout),
  }) async {
    final uri = _buildUri(endpoint, queryParams: queryParams);

    _logRequest('DELETE', uri, context: context);
    try {
      final headers = {
        ..._defaultHeaders,
        ...await _getHeaders(),
      };

      final response = await _httpClient.delete(
        uri,
        headers: headers,
      ).timeout(timeout);

      if (kDebugMode) {
        _logger.d('DELETE ${uri.toString()} -> ${response.statusCode}');
        _logger.d('DELETE body: ${_truncateForLog(response.body)}');
      }

      if (response.statusCode == 401) {
        try {
          await FirebaseAuth.instance.currentUser?.getIdToken(true);
          final retryHeaders = {
            ..._defaultHeaders,
            ...await _getHeaders(forceRefresh: true),
          };
          final retryResponse = await _httpClient
              .delete(
                uri,
                headers: retryHeaders,
              )
              .timeout(timeout);
          _logResponse(retryResponse, context: context);
          return await _handleResponse(retryResponse);
        } catch (e) {
          print('Error in DELETE(retry) request to $uri: $e');
          _logError('DELETE(retry)', uri, e, context: context);
        }
      }

      _logResponse(response, context: context);
      return await _handleResponse(response);
    } catch (e) {
      print('Error in DELETE request to $uri: $e');
      _logError('DELETE', uri, e, context: context);
      rethrow;
    }
  }

  Future<dynamic> _decodeJsonBody(String body) {
    if (!kIsWeb && body.length > _isolateJsonThresholdChars) {
      return compute(_jsonDecodeTopLevel, body);
    }
    return Future<dynamic>.value(json.decode(body));
  }

  Future<dynamic> _handleResponse(http.Response response) async {
    final statusCode = response.statusCode;
    final responseBody = response.body;

    _logger.d('Response status: $statusCode');
    _logger.d('Response body: $responseBody');

    if (statusCode >= 200 && statusCode < 300) {
      if (responseBody.isEmpty) {
        return null;
      }
      try {
        return await _decodeJsonBody(responseBody);
      } catch (e) {
        _logger.e('Failed to parse response body: $e');
        return responseBody;
      }
    } else {
      String errorMessage;
      try {
        final errorJson = await _decodeJsonBody(responseBody) as Map<String, dynamic>;
        errorMessage = errorJson['detail'] ?? errorJson['message'] ?? 'Unknown error';
      } catch (e) {
        errorMessage = 'Request failed with status: $statusCode';
      }
      throw ApiException(
        errorMessage,
        statusCode: statusCode,
        rawResponse: responseBody,
      );
    }
  }

  void _logRequest(String method, Uri uri, {dynamic body, String? context}) {
    if (kDebugMode) {
      developer.log(
        '→ $method ${uri.toString()}${body != null ? ' | Body: ${json.encode(body)}' : ''}',
        name: 'ApiClient${context != null ? '/$context' : ''}',
      );
    }
  }
  void _logResponse(http.Response response, {String? context}) {
    if (kDebugMode) {
      developer.log(
        '← ${response.statusCode} ${response.reasonPhrase} | URL: ${response.request?.url} | Body: ${response.body}',
        name: 'ApiClient${context != null ? '/$context' : ''}',
      );
    }
  }
  void _logError(String method, Uri uri, dynamic error, {String? context}) {
    if (kDebugMode) {
      developer.log(
        '✖ $method ${uri.toString()} | Error: $error',
        name: 'ApiClient${context != null ? '/$context' : ''}',
        error: error,
      );
    }
  }


  void dispose() {
    _httpClient.close();
  }
}
