import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:workout_app/config/api_config.dart';
import 'package:workout_app/config/messaging_config.dart';
import 'package:workout_app/services/base_api_service.dart';

enum MessagingConnectionState {
  disconnected,
  connecting,
  connected,
  reconnecting,
  error,
}

class MessagingMessagesPage {
  final List<Map<String, dynamic>> messages;
  final String? cursor;
  final bool hasMore;

  const MessagingMessagesPage({
    required this.messages,
    this.cursor,
    this.hasMore = false,
  });
}

typedef MessagingWebSocketChannelFactory = WebSocketChannel Function(Uri uri);
typedef MessagingTokenProvider = Future<String?> Function();

class MessagingSocketSession {
  MessagingSocketSession({
    required this.channelId,
    this.tokenOverride,
    MessagingWebSocketChannelFactory? channelFactory,
    MessagingTokenProvider? tokenProvider,
    Duration heartbeatInterval = const Duration(seconds: 25),
    Duration initialBackoff = const Duration(seconds: 1),
    Duration maxBackoff = const Duration(seconds: 15),
  })  : _channelFactory = channelFactory ?? WebSocketChannel.connect,
        _tokenProvider = tokenProvider ?? _defaultTokenProvider,
        _heartbeatInterval = heartbeatInterval,
        _initialBackoff = initialBackoff,
        _maxBackoff = maxBackoff,
        _currentBackoff = initialBackoff;

  final String channelId;
  final String? tokenOverride;
  final MessagingWebSocketChannelFactory _channelFactory;
  final MessagingTokenProvider _tokenProvider;
  final Duration _heartbeatInterval;
  final Duration _initialBackoff;
  final Duration _maxBackoff;

  final StreamController<MessagingConnectionState> _connectionController =
      StreamController<MessagingConnectionState>.broadcast();
  final StreamController<Map<String, dynamic>> _messagesController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> _receiptsController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<String> _errorsController =
      StreamController<String>.broadcast();

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _channelSubscription;
  Timer? _heartbeatTimer;
  Timer? _reconnectTimer;
  Duration _currentBackoff;
  MessagingConnectionState _connectionState =
      MessagingConnectionState.disconnected;
  bool _manuallyClosed = false;
  bool _disposed = false;

  Stream<MessagingConnectionState> get connectionStream =>
      _connectionController.stream;
  MessagingConnectionState get connectionState => _connectionState;
  Stream<Map<String, dynamic>> get messagesStream => _messagesController.stream;
  Stream<Map<String, dynamic>> get receiptsStream => _receiptsController.stream;
  Stream<String> get errorsStream => _errorsController.stream;
  bool get isConnected =>
      _connectionState == MessagingConnectionState.connected &&
      _channel != null;

  static Future<String?> _defaultTokenProvider() async {
    try {
      return await FirebaseAuth.instance.currentUser?.getIdToken();
    } catch (_) {
      return null;
    }
  }

  Future<void> connect() async {
    if (_disposed) return;
    if (_connectionState == MessagingConnectionState.connecting ||
        _connectionState == MessagingConnectionState.connected) {
      return;
    }

    _manuallyClosed = false;
    _setConnectionState(MessagingConnectionState.connecting);
    await _openChannel();
  }

  bool sendMessage(String content, {String kind = 'text'}) {
    if (!isConnected) {
      return false;
    }

    final payload = jsonEncode(<String, dynamic>{
      'type': 'send_message',
      'channel_id': channelId,
      'content': content,
      'kind': kind,
    });

    try {
      _channel!.sink.add(payload);
      return true;
    } catch (e) {
      _emitError('Failed to send WebSocket message: $e');
      _scheduleReconnect();
      return false;
    }
  }

  Future<void> disconnect() async {
    _manuallyClosed = true;
    _cancelHeartbeat();
    _cancelReconnectTimer();
    await _channelSubscription?.cancel();
    _channelSubscription = null;
    try {
      await _channel?.sink.close();
    } catch (_) {}
    _channel = null;
    _setConnectionState(MessagingConnectionState.disconnected);
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _manuallyClosed = true;
    _cancelHeartbeat();
    _cancelReconnectTimer();
    _channelSubscription?.cancel();
    _channelSubscription = null;
    try {
      _channel?.sink.close();
    } catch (_) {}
    _channel = null;
    _connectionController.close();
    _messagesController.close();
    _receiptsController.close();
    _errorsController.close();
  }

  Future<void> _openChannel() async {
    _cancelReconnectTimer();
    if (_disposed || _manuallyClosed) return;

    try {
      final token = (tokenOverride != null && tokenOverride!.isNotEmpty)
          ? tokenOverride
          : await _tokenProvider();
      if (_disposed || _manuallyClosed) return;

      final uri = MessagingConfig.messagingWsUri(token: token);
      final channel = _channelFactory(uri);
      _channel = channel;

      _channelSubscription = channel.stream.listen(
        _handleIncoming,
        onDone: _handleDone,
        onError: _handleError,
        cancelOnError: false,
      );

      channel.sink.add(
        jsonEncode(<String, dynamic>{
          'type': 'join_channel',
          'channel_id': channelId,
        }),
      );
      _startHeartbeat();
    } catch (e, stackTrace) {
      debugPrint('MessagingSocketSession: failed to connect: $e\n$stackTrace');
      _channel = null;
      _setConnectionState(MessagingConnectionState.error);
      _emitError('Failed to connect to messaging socket: $e');
      _scheduleReconnect();
    }
  }

  void _handleIncoming(dynamic data) {
    if (_disposed) return;
    try {
      final Map<String, dynamic> payload;
      if (data is String) {
        payload = jsonDecode(data) as Map<String, dynamic>;
      } else if (data is List<int>) {
        payload = jsonDecode(utf8.decode(data)) as Map<String, dynamic>;
      } else {
        throw const FormatException('Unsupported WebSocket frame type');
      }

      final type = payload['type']?.toString();
      switch (type) {
        case 'joined':
          _currentBackoff = _initialBackoff;
          _setConnectionState(MessagingConnectionState.connected);
          break;
        case 'message':
          final normalized = Map<String, dynamic>.from(payload);
          final id = (payload['id'] ?? payload['message_id'])?.toString();
          if (id != null && id.isNotEmpty) {
            normalized['id'] = id;
            normalized['message_id'] = id;
          }
          final createdAt = (payload['created_at'] ?? payload['timestamp'])
              ?.toString();
          if (createdAt != null && createdAt.isNotEmpty) {
            normalized['created_at'] = createdAt;
            normalized['timestamp'] = createdAt;
          }
          if (!_messagesController.isClosed) {
            _messagesController.add(normalized);
          }
          break;
        case 'delivered':
        case 'read':
          final normalized = Map<String, dynamic>.from(payload);
          final messageId =
              (payload['message_id'] ?? payload['id'])?.toString();
          if (messageId != null && messageId.isNotEmpty) {
            normalized['message_id'] = messageId;
            normalized['id'] = messageId;
          }
          if (!_receiptsController.isClosed) {
            _receiptsController.add(normalized);
          }
          break;
        case 'error':
          final msg =
              payload['message']?.toString() ??
              payload['code']?.toString() ??
              'Messaging error';
          _emitError(msg);
          break;
        default:
          break;
      }
    } catch (e) {
      _emitError('Malformed messaging frame: $e');
    }
  }

  void _handleDone() {
    _cancelHeartbeat();
    _channel = null;
    if (_disposed || _manuallyClosed) {
      _setConnectionState(MessagingConnectionState.disconnected);
      return;
    }
    _scheduleReconnect();
  }

  void _handleError(Object error, StackTrace stackTrace) {
    debugPrint('MessagingSocketSession: stream error: $error\n$stackTrace');
    _cancelHeartbeat();
    _channel = null;
    _emitError('WebSocket error: $error');
    if (_disposed || _manuallyClosed) {
      _setConnectionState(MessagingConnectionState.disconnected);
      return;
    }
    _setConnectionState(MessagingConnectionState.error);
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_disposed || _manuallyClosed) return;
    _cancelReconnectTimer();
    final delay = _currentBackoff;
    _setConnectionState(MessagingConnectionState.reconnecting);
    _reconnectTimer = Timer(delay, () async {
      if (_disposed || _manuallyClosed) return;
      await _openChannel();
    });

    final nextSeconds = (_currentBackoff.inSeconds * 2).clamp(
      _initialBackoff.inSeconds,
      _maxBackoff.inSeconds,
    );
    _currentBackoff = Duration(seconds: nextSeconds);
  }

  void _startHeartbeat() {
    _cancelHeartbeat();
    _heartbeatTimer = Timer.periodic(_heartbeatInterval, (_) {
      if (_disposed || _manuallyClosed || _channel == null) return;
      try {
        _channel!.sink.add(jsonEncode(const <String, dynamic>{'type': 'heartbeat'}));
      } catch (e) {
        _emitError('Heartbeat failed: $e');
        _scheduleReconnect();
      }
    });
  }

  void _cancelHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }

  void _cancelReconnectTimer() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
  }

  void _setConnectionState(MessagingConnectionState state) {
    _connectionState = state;
    if (!_disposed && !_connectionController.isClosed) {
      _connectionController.add(state);
    }
  }

  void _emitError(String message) {
    if (!_disposed && !_errorsController.isClosed) {
      _errorsController.add(message);
    }
  }
}

class MessagingService extends BaseApiService {
  MessagingService(
    super.apiClient, {
    MessagingWebSocketChannelFactory? wsChannelFactory,
    MessagingTokenProvider? wsTokenProvider,
  })  : _wsChannelFactory = wsChannelFactory,
        _wsTokenProvider = wsTokenProvider;

  final MessagingWebSocketChannelFactory? _wsChannelFactory;
  final MessagingTokenProvider? _wsTokenProvider;
  final Map<String, MessagingMessagesPage> _lastFetchedPages =
      <String, MessagingMessagesPage>{};

  MessagingSocketSession openChannelSocket({
    required String channelId,
    String? tokenOverride,
    MessagingWebSocketChannelFactory? channelFactory,
    MessagingTokenProvider? tokenProvider,
  }) {
    return MessagingSocketSession(
      channelId: channelId,
      tokenOverride: tokenOverride,
      channelFactory: channelFactory ?? _wsChannelFactory,
      tokenProvider: tokenProvider ?? _wsTokenProvider,
    );
  }

  Future<String> getOrCreateDirectChannel({
    required String currentUserId,
    required String peerUserId,
  }) async {
    final response = await post<Map<String, dynamic>>(
      ApiConfig.messagingChannelsEndpoint,
      <String, dynamic>{
        'type': 'direct',
        'members': [currentUserId, peerUserId],
      },
      (json) => json,
    );
    final channelId = response['id']?.toString() ?? '';
    if (channelId.isEmpty) {
      throw Exception('Failed to resolve direct channel id');
    }
    return channelId;
  }

  Future<List<Map<String, dynamic>>> getChannels({
    int limit = 20,
    String? cursor,
  }) async {
    final query = <String, dynamic>{'limit': limit.toString()};
    if (cursor != null && cursor.isNotEmpty) {
      query['cursor'] = cursor;
    }

    final raw = await apiClient.get(
      ApiConfig.messagingChannelsEndpoint,
      queryParams: query,
    );

    if (raw is List) {
      return raw
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    }

    if (raw is Map<String, dynamic>) {
      final rawChannels = raw['channels'] as List<dynamic>? ?? const [];
      return rawChannels
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    }

    return const <Map<String, dynamic>>[];
  }

  Future<MessagingMessagesPage> _fetchChannelMessagesPageRaw({
    required String channelId,
    int limit = 30,
    DateTime? before,
  }) async {
    final query = <String, dynamic>{
      'limit': limit.toString(),
      'sort': 'desc',
    };
    if (before != null) {
      query['before'] = before.toUtc().toIso8601String();
    }

    final raw = await apiClient.get(
      ApiConfig.messagingChannelMessagesEndpoint(channelId),
      queryParams: query,
    );

    if (raw is List) {
      final messages = raw
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      return MessagingMessagesPage(messages: messages, hasMore: false);
    }

    if (raw is Map<String, dynamic>) {
      final rawMessages = raw['messages'] as List<dynamic>? ?? const [];
      final messages = rawMessages
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      final rawCursor = raw['cursor']?.toString();
      final cursor = (rawCursor != null && rawCursor.isNotEmpty)
          ? rawCursor
          : null;
      final hasMore = raw['has_more'] == true || raw['hasMore'] == true;
      return MessagingMessagesPage(
        messages: messages,
        cursor: cursor,
        hasMore: hasMore,
      );
    }

    return const MessagingMessagesPage(messages: <Map<String, dynamic>>[]);
  }

  Future<MessagingMessagesPage> getChannelMessagesPage({
    required String channelId,
    int limit = 30,
    DateTime? before,
  }) async {
    _lastFetchedPages.remove(channelId);
    final messages = await getChannelMessages(
      channelId: channelId,
      limit: limit,
      before: before,
    );
    final cached = _lastFetchedPages.remove(channelId);
    if (cached != null) {
      return cached;
    }
    return MessagingMessagesPage(
      messages: messages,
      cursor: null,
      hasMore: false,
    );
  }

  Future<List<Map<String, dynamic>>> getChannelMessages({
    required String channelId,
    int limit = 50,
    DateTime? before,
  }) async {
    final page = await _fetchChannelMessagesPageRaw(
      channelId: channelId,
      limit: limit,
      before: before,
    );
    _lastFetchedPages[channelId] = page;
    return page.messages;
  }

  Future<Map<String, dynamic>> acknowledgeMessage({
    required String messageId,
    required String status,
  }) async {
    return post<Map<String, dynamic>>(
      ApiConfig.messagingMessageAckEndpoint(messageId),
      <String, dynamic>{'status': status},
      (json) => json,
    );
  }

  Future<Map<String, dynamic>> registerPushToken({
    required String token,
    required String platform,
  }) async {
    return post<Map<String, dynamic>>(
      ApiConfig.messagingPushTokensEndpoint,
      <String, dynamic>{'token': token, 'platform': platform},
      (json) => json,
    );
  }

  Future<bool> unregisterPushToken(String token) async {
    return delete(ApiConfig.messagingPushTokenEndpoint(token));
  }

  Future<Map<String, dynamic>> sendTextMessage({
    required String channelId,
    required String content,
    String? workoutId,
  }) async {
    final body = <String, dynamic>{
      'content': content,
      'kind': 'text',
    };
    if (workoutId != null && workoutId.isNotEmpty) {
      body['context_resource'] = {
        'type': 'workout',
        'id': workoutId,
      };
    }

    return post<Map<String, dynamic>>(
      ApiConfig.messagingChannelMessagesEndpoint(channelId),
      body,
      (json) => json,
    );
  }
}
