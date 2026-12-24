import '../config/api_config.dart';
import '../config/cache_groups.dart';
import '../models/applied_calendar_plan.dart';
import '../models/workout.dart';
import '../models/plan_analytics.dart';
import 'api_client.dart';
import 'base_api_service.dart';
import 'logger_service.dart';

class PlanService extends BaseApiService {
  final ApiClient apiClient;
  final LoggerService _logger = LoggerService('PlanService');

  PlanService({required this.apiClient}) : super(apiClient);

  Stream<AppliedCalendarPlan?> getActivePlanSWR({int ttlSeconds = 60}) async* {
    final endpoint = ApiConfig.getActivePlanEndpoint;
    yield* apiClient
        .getSWR(
          endpoint,
          context: 'PlanService.getActivePlanSWR',
          ttlSeconds: ttlSeconds,
          groups: const [CacheGroups.plansActive],
          skipNetworkIfFresh: false,
          timeout: const Duration(seconds: 30),
        )
        .map((data) {
      if (data == null) return null;
      if (data is Map<String, dynamic>) {
        return AppliedCalendarPlan.fromJson(data);
      }
      return null;
    });
  }

  Future<AppliedCalendarPlan?> getActivePlan() async {
    try {
      final endpoint = ApiConfig.getActivePlanEndpoint;
      _logger.d('GET Active Plan: $endpoint');
      final response = await apiClient.get(
        endpoint,
        context: 'PlanService.getActivePlan',
        timeout: const Duration(seconds: 30),
      );
      if (response is Map<String, dynamic>) {
        _logger.d('Active plan fetched successfully');
        await apiClient.setCachedGet(
          endpoint,
          response,
          ttlSeconds: 60,
          groups: const [CacheGroups.plansActive],
        );
        return AppliedCalendarPlan.fromJson(response);
      }
      _logger.d('Active plan not found (null or invalid format)');
      return null;
    } catch (e, stackTrace) {
      handleError('Failed to get active plan', e, stackTrace);
    }
  }

  Future<bool> applyPlan(int planId, List<int> userMaxIds) async {
    try {
      if (userMaxIds.isEmpty) {
        throw Exception('At least one user_max_id is required');
      }
      final endpoint = ApiConfig.applyPlanEndpoint(planId.toString());
      final response = await apiClient.post(
        endpoint,
        {},
        queryParams: {'user_max_ids': userMaxIds.join(',')},
        timeout: const Duration(seconds: 120),
        context: 'PlanService.applyPlan',
      );
      final ok = response != null;
      if (ok) {
        await apiClient.invalidateCacheGroups(const [
          CacheGroups.plansActive,
          CacheGroups.plansList,
          CacheGroups.plansVariants,
          CacheGroups.workoutsList,
          CacheGroups.workoutsHistoryAll,
        ]);
      }
      return ok;
    } catch (e, stackTrace) {
      handleError('Failed to apply plan', e, stackTrace);
    }
  }

  Future<Workout?> getNextWorkoutInActivePlan(int planId) async {
    try {
      final endpoint = ApiConfig.nextWorkoutInActivePlanEndpoint(planId.toString());
      _logger.d('GET Next Workout In Active Plan: $endpoint');
      final response = await apiClient.get(
        endpoint,
        context: 'PlanService.getNextWorkoutInActivePlan',
      );
      if (response is Map<String, dynamic>) {
        _logger.d('Next workout (by plan order) fetched successfully');
        return Workout.fromJson(response);
      }
      _logger.d('No next workout returned by endpoint');
      return null;
    } catch (e, stackTrace) {
      handleError('Failed to get next workout in active plan', e, stackTrace);
    }
  }

  Map<String, dynamic> _buildAppliedPlanAnalyticsQuery({
    DateTime? from,
    DateTime? to,
    String? groupBy,
    List<String>? layers,
    bool includeMeta = false,
    int topLayersLimit = 20,
  }) {
    final query = <String, dynamic>{};
    if (from != null) query['from'] = from.toUtc().toIso8601String();
    if (to != null) query['to'] = to.toUtc().toIso8601String();
    if (groupBy != null) query['group_by'] = groupBy;
    if (layers != null && layers.isNotEmpty) query['layers'] = layers;
    if (includeMeta) {
      query['include_meta'] = 'true';
      query['top_layers_limit'] = topLayersLimit.toString();
    }
    return query;
  }

  Stream<SwrSnapshot<PlanAnalyticsResponse?>> getAppliedPlanAnalyticsSWRWithMeta(
    int appliedPlanId, {
    DateTime? from,
    DateTime? to,
    String? groupBy = 'order',
    List<String>? layers,
    bool includeMeta = false,
    int topLayersLimit = 20,
    int ttlSeconds = 300,
  }) {
    final endpoint = ApiConfig.appliedPlanAnalyticsEndpoint(
      appliedPlanId.toString(),
    );
    final query = _buildAppliedPlanAnalyticsQuery(
      from: from,
      to: to,
      groupBy: groupBy,
      layers: layers,
      includeMeta: includeMeta,
      topLayersLimit: topLayersLimit,
    );
    return apiClient
        .getSWRWithMeta(
          endpoint,
          queryParams: query.isEmpty ? null : query,
          context: 'PlanService.getAppliedPlanAnalyticsSWR',
          ttlSeconds: ttlSeconds,
          groups: const [CacheGroups.plansActiveAnalytics],
        )
        .map((snapshot) {
          final data = snapshot.data;
          return SwrSnapshot<PlanAnalyticsResponse?>(
            data: data is Map<String, dynamic>
                ? PlanAnalyticsResponse.fromJson(data)
                : null,
            fromCache: snapshot.fromCache,
            isExpired: snapshot.isExpired,
            isOfflineFallback: snapshot.isOfflineFallback,
            savedAt: snapshot.savedAt,
            lastError: snapshot.lastError,
          );
        });
  }

  Stream<PlanAnalyticsResponse?> getAppliedPlanAnalyticsSWR(
    int appliedPlanId, {
    DateTime? from,
    DateTime? to,
    String? groupBy = 'order',
    List<String>? layers,
    bool includeMeta = false,
    int topLayersLimit = 20,
    int ttlSeconds = 300,
  }) {
    return getAppliedPlanAnalyticsSWRWithMeta(
      appliedPlanId,
      from: from,
      to: to,
      groupBy: groupBy,
      layers: layers,
      includeMeta: includeMeta,
      topLayersLimit: topLayersLimit,
      ttlSeconds: ttlSeconds,
    )
        .where((snapshot) => !snapshot.isOfflineFallback)
        .map((snapshot) => snapshot.data);
  }

  Future<PlanAnalyticsResponse?> getAppliedPlanAnalytics(
    int appliedPlanId, {
    DateTime? from,
    DateTime? to,
    String? groupBy,
    List<String>? layers,
    bool includeMeta = false,
    int topLayersLimit = 20,
  }) async {
    try {
      final endpoint = ApiConfig.appliedPlanAnalyticsEndpoint(appliedPlanId.toString());
      final query = _buildAppliedPlanAnalyticsQuery(
        from: from,
        to: to,
        groupBy: groupBy,
        layers: layers,
        includeMeta: includeMeta,
        topLayersLimit: topLayersLimit,
      );
      final response = await apiClient.get(
        endpoint,
        queryParams: query.isEmpty ? null : query,
        context: 'PlanService.getAppliedPlanAnalytics',
      );
      if (response is Map<String, dynamic>) {
        return PlanAnalyticsResponse.fromJson(response);
      }
      return null;
    } catch (e, stackTrace) {
      handleError('Failed to get applied plan analytics', e, stackTrace);
    }
  }

  Future<bool> cancelAppliedPlan(int appliedPlanId, {String? dropoutReason}) async {
    try {
      final endpoint = ApiConfig.cancelAppliedPlanEndpoint(appliedPlanId.toString());
      _logger.d('POST Cancel Applied Plan: $endpoint');
      final response = await apiClient.post(
        endpoint,
        {
          if (dropoutReason != null && dropoutReason.trim().isNotEmpty)
            'dropout_reason': dropoutReason.trim(),
        },
        context: 'PlanService.cancelAppliedPlan',
      );
      final ok = response != null;
      if (!ok) {
        _logger.w('Cancel applied plan returned null response');
      } else {
        await apiClient.invalidateCacheGroups([
          CacheGroups.plansActive,
          CacheGroups.plansList,
          CacheGroups.plansVariants,
          CacheGroups.workoutsList,
          CacheGroups.workoutsHistoryAll,
          CacheGroups.workoutsHistoryById(appliedPlanId),
        ]);
      }
      return ok;
    } catch (e, stackTrace) {
      handleError('Failed to cancel applied plan', e, stackTrace);
    }
  }
}
