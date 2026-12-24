import 'package:workout_app/config/api_config.dart';
import 'package:workout_app/config/cache_groups.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/base_api_service.dart';
import 'package:workout_app/services/logger_service.dart';
import 'package:workout_app/models/plan_analytics.dart';

class AnalyticsService extends BaseApiService {
  final ApiClient apiClient;
  final LoggerService _logger = LoggerService('AnalyticsService');

  AnalyticsService(this.apiClient) : super(apiClient);

  Map<String, dynamic> _parseProfileAggregates(
    dynamic response, {
    required int weeks,
  }) {
    if (response is Map<String, dynamic>) {
      return response;
    }
    _logger.w('Unexpected profile aggregates response: $response');
    return <String, dynamic>{
      'generated_at': DateTime.now().toIso8601String(),
      'weeks': weeks,
      'total_workouts': 0,
      'total_volume': 0.0,
      'active_days': 0,
      'max_day_volume': 0.0,
      'activity_map': <String, dynamic>{},
      'completed_sessions': <dynamic>[],
    };
  }

  Map<String, dynamic> _parseMetrics(dynamic response) {
    if (response is Map<String, dynamic>) {
      return response;
    }
    _logger.w('Unexpected analytics response: $response');
    return {
      'items': <Map<String, dynamic>>[],
      'one_rm': <Map<String, dynamic>>[],
    };
  }

  PlanAnalyticsResponse? _parseWorkoutHistoryAnalytics(dynamic response) {
    if (response is Map<String, dynamic>) {
      return PlanAnalyticsResponse.fromJson(response);
    }
    _logger.w('Unexpected workout history analytics response: $response');
    return null;
  }

  Map<String, String> _profileAggregatesQuery({
    required int weeks,
    required int limit,
    String? userId,
  }) {
    return <String, String>{
      'weeks': weeks.toString(),
      'limit': limit.toString(),
      if (userId != null && userId.isNotEmpty) 'user_id': userId,
    };
  }

  List<String> _profileAggregatesGroups(String? userId) {
    if (userId != null && userId.isNotEmpty) {
      return [CacheGroups.publicProfile(userId)];
    }
    return const [CacheGroups.profileAggregates];
  }

  Map<String, String> _metricsQuery({
    required int planId,
    required String metricX,
    required String metricY,
    DateTime? dateFrom,
    DateTime? dateTo,
  }) {
    return <String, String>{
      'plan_id': planId.toString(),
      'metric_x': metricX,
      'metric_y': metricY,
      if (dateFrom != null) 'date_from': dateFrom.toIso8601String(),
      if (dateTo != null) 'date_to': dateTo.toIso8601String(),
    };
  }

  Map<String, dynamic> _workoutHistoryQuery({
    required int days,
    List<String>? layers,
    required bool includeMeta,
    required int topLayersLimit,
  }) {
    final query = <String, dynamic>{
      'days': days.toString(),
    };
    if (layers != null && layers.isNotEmpty) {
      query['layers'] = layers;
    }
    if (includeMeta) {
      query['include_meta'] = 'true';
      query['top_layers_limit'] = topLayersLimit.toString();
    }
    return query;
  }

  Future<Map<String, dynamic>> getProfileAggregates({
    int weeks = 48,
    int limit = 20,
    String? userId,
  }) async {
    try {
      final response = await apiClient.get(
        ApiConfig.profileAggregatesEndpoint,
        queryParams: _profileAggregatesQuery(
          weeks: weeks,
          limit: limit,
          userId: userId,
        ),
        context: 'AnalyticsService.getProfileAggregates',
      );
      return _parseProfileAggregates(response, weeks: weeks);
    } catch (e, st) {
      handleError('Failed to fetch profile aggregates', e, st);
    }
  }

  Stream<SwrSnapshot<Map<String, dynamic>>> getProfileAggregatesSWRWithMeta({
    int weeks = 48,
    int limit = 20,
    String? userId,
    int ttlSeconds = 600,
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) async* {
    await for (final snapshot in apiClient.getSWRWithMeta(
      ApiConfig.profileAggregatesEndpoint,
      queryParams: _profileAggregatesQuery(
        weeks: weeks,
        limit: limit,
        userId: userId,
      ),
      context: 'AnalyticsService.getProfileAggregatesSWR',
      ttlSeconds: ttlSeconds,
      groups: _profileAggregatesGroups(userId),
      emitExpired: emitExpired,
      skipNetworkIfFresh: skipNetworkIfFresh,
    )) {
      yield SwrSnapshot<Map<String, dynamic>>(
        data: _parseProfileAggregates(snapshot.data, weeks: weeks),
        fromCache: snapshot.fromCache,
        isExpired: snapshot.isExpired,
        isOfflineFallback: snapshot.isOfflineFallback,
        savedAt: snapshot.savedAt,
        lastError: snapshot.lastError,
      );
    }
  }

  Stream<Map<String, dynamic>> getProfileAggregatesSWR({
    int weeks = 48,
    int limit = 20,
    String? userId,
    int ttlSeconds = 600,
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) async* {
    await for (final snapshot in getProfileAggregatesSWRWithMeta(
      weeks: weeks,
      limit: limit,
      userId: userId,
      ttlSeconds: ttlSeconds,
      emitExpired: emitExpired,
      skipNetworkIfFresh: skipNetworkIfFresh,
    )) {
      if (snapshot.isOfflineFallback) continue;
      yield snapshot.data;
    }
  }

  Future<Map<String, dynamic>> fetchMetrics({
    required int planId,
    required String metricX,
    required String metricY,
    DateTime? dateFrom,
    DateTime? dateTo,
  }) async {
    try {
      final response = await apiClient.get(
        ApiConfig.workoutMetricsEndpoint,
        queryParams: _metricsQuery(
          planId: planId,
          metricX: metricX,
          metricY: metricY,
          dateFrom: dateFrom,
          dateTo: dateTo,
        ),
        context: 'AnalyticsService.fetchMetrics',
      );
      return _parseMetrics(response);
    } catch (e, st) {
      handleError('Failed to fetch analytics metrics', e, st);
    }
  }

  Stream<SwrSnapshot<Map<String, dynamic>>> fetchMetricsSWRWithMeta({
    required int planId,
    required String metricX,
    required String metricY,
    DateTime? dateFrom,
    DateTime? dateTo,
    int ttlSeconds = 600,
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) async* {
    await for (final snapshot in apiClient.getSWRWithMeta(
      ApiConfig.workoutMetricsEndpoint,
      queryParams: _metricsQuery(
        planId: planId,
        metricX: metricX,
        metricY: metricY,
        dateFrom: dateFrom,
        dateTo: dateTo,
      ),
      context: 'AnalyticsService.fetchMetricsSWR',
      ttlSeconds: ttlSeconds,
      groups: const [CacheGroups.analytics],
      emitExpired: emitExpired,
      skipNetworkIfFresh: skipNetworkIfFresh,
    )) {
      yield SwrSnapshot<Map<String, dynamic>>(
        data: _parseMetrics(snapshot.data),
        fromCache: snapshot.fromCache,
        isExpired: snapshot.isExpired,
        isOfflineFallback: snapshot.isOfflineFallback,
        savedAt: snapshot.savedAt,
        lastError: snapshot.lastError,
      );
    }
  }

  Stream<Map<String, dynamic>> fetchMetricsSWR({
    required int planId,
    required String metricX,
    required String metricY,
    DateTime? dateFrom,
    DateTime? dateTo,
    int ttlSeconds = 600,
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) async* {
    await for (final snapshot in fetchMetricsSWRWithMeta(
      planId: planId,
      metricX: metricX,
      metricY: metricY,
      dateFrom: dateFrom,
      dateTo: dateTo,
      ttlSeconds: ttlSeconds,
      emitExpired: emitExpired,
      skipNetworkIfFresh: skipNetworkIfFresh,
    )) {
      if (snapshot.isOfflineFallback) continue;
      yield snapshot.data;
    }
  }

  Future<PlanAnalyticsResponse?> getWorkoutHistoryAnalytics({
    int days = 365,
    List<String>? layers,
    bool includeMeta = true,
    int topLayersLimit = 50,
  }) async {
    try {
      final response = await apiClient.get(
        ApiConfig.workoutsAnalyticsHistoryEndpoint,
        queryParams: _workoutHistoryQuery(
          days: days,
          layers: layers,
          includeMeta: includeMeta,
          topLayersLimit: topLayersLimit,
        ),
        context: 'AnalyticsService.getWorkoutHistoryAnalytics',
      );
      return _parseWorkoutHistoryAnalytics(response);
    } catch (e, st) {
      handleError('Failed to fetch workout history analytics', e, st);
    }
  }

  Stream<SwrSnapshot<PlanAnalyticsResponse?>> getWorkoutHistoryAnalyticsSWRWithMeta({
    int days = 365,
    List<String>? layers,
    bool includeMeta = true,
    int topLayersLimit = 50,
    int ttlSeconds = 600,
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) async* {
    await for (final snapshot in apiClient.getSWRWithMeta(
      ApiConfig.workoutsAnalyticsHistoryEndpoint,
      queryParams: _workoutHistoryQuery(
        days: days,
        layers: layers,
        includeMeta: includeMeta,
        topLayersLimit: topLayersLimit,
      ),
      context: 'AnalyticsService.getWorkoutHistoryAnalyticsSWR',
      ttlSeconds: ttlSeconds,
      groups: const [CacheGroups.analytics],
      emitExpired: emitExpired,
      skipNetworkIfFresh: skipNetworkIfFresh,
    )) {
      yield SwrSnapshot<PlanAnalyticsResponse?>(
        data: _parseWorkoutHistoryAnalytics(snapshot.data),
        fromCache: snapshot.fromCache,
        isExpired: snapshot.isExpired,
        isOfflineFallback: snapshot.isOfflineFallback,
        savedAt: snapshot.savedAt,
        lastError: snapshot.lastError,
      );
    }
  }

  Stream<PlanAnalyticsResponse?> getWorkoutHistoryAnalyticsSWR({
    int days = 365,
    List<String>? layers,
    bool includeMeta = true,
    int topLayersLimit = 50,
    int ttlSeconds = 600,
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) async* {
    await for (final snapshot in getWorkoutHistoryAnalyticsSWRWithMeta(
      days: days,
      layers: layers,
      includeMeta: includeMeta,
      topLayersLimit: topLayersLimit,
      ttlSeconds: ttlSeconds,
      emitExpired: emitExpired,
      skipNetworkIfFresh: skipNetworkIfFresh,
    )) {
      if (snapshot.isOfflineFallback) continue;
      yield snapshot.data;
    }
  }
}
