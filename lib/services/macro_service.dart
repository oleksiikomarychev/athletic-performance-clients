import 'package:workout_app/config/api_config.dart';
import 'package:workout_app/config/cache_groups.dart';
import 'package:workout_app/models/macro.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/base_api_service.dart';

class MacroService extends BaseApiService {
  @override
  final ApiClient apiClient;

  MacroService({required this.apiClient}) : super(apiClient);

  List<PlanMacro> _parseMacros(dynamic res) {
    if (res is List) {
      return res
          .whereType<Map>()
          .map((j) => PlanMacro.fromJson(Map<String, dynamic>.from(j)))
          .toList();
    }
    if (res is Map) {
      Map<String, dynamic> m;
      try {
        m = Map<String, dynamic>.from(res);
      } catch (_) {
        return [];
      }
      List<dynamic>? pickList(Map<String, dynamic> src) {
        for (final k in const ['results', 'items', 'data', 'macros']) {
          final v = src[k];
          if (v is List) return v;
          if (v is Map && v['items'] is List) return v['items'] as List;
        }
        return null;
      }

      final list = pickList(m);
      if (list != null) {
        return list
            .whereType<Map>()
            .map((j) => PlanMacro.fromJson(Map<String, dynamic>.from(j)))
            .toList();
      }
      if (m.containsKey('id')) {
        return [PlanMacro.fromJson(m)];
      }
    }
    return [];
  }

  Future<List<PlanMacro>> listMacros(int calendarPlanId) async {
    final res = await apiClient.get(
      ApiConfig.listMacrosEndpoint(calendarPlanId.toString()),
      context: 'MacroService.listMacros',
    );
    return _parseMacros(res);
  }

  Stream<SwrSnapshot<List<PlanMacro>>> listMacrosSWRWithMeta(
    int calendarPlanId, {
    int ttlSeconds = 600,
  }) async* {
    await for (final snapshot in apiClient.getSWRWithMeta(
      ApiConfig.listMacrosEndpoint(calendarPlanId.toString()),
      context: 'MacroService.listMacrosSWR',
      ttlSeconds: ttlSeconds,
      groups: [CacheGroups.planMacros(calendarPlanId)],
      emitExpired: true,
    )) {
      yield SwrSnapshot<List<PlanMacro>>(
        data: _parseMacros(snapshot.data),
        fromCache: snapshot.fromCache,
        isExpired: snapshot.isExpired,
        isOfflineFallback: snapshot.isOfflineFallback,
        savedAt: snapshot.savedAt,
        lastError: snapshot.lastError,
      );
    }
  }

  Stream<List<PlanMacro>> listMacrosSWR(
    int calendarPlanId, {
    int ttlSeconds = 600,
  }) async* {
    await for (final snapshot in listMacrosSWRWithMeta(
      calendarPlanId,
      ttlSeconds: ttlSeconds,
    )) {
      if (snapshot.isOfflineFallback) continue;
      yield snapshot.data;
    }
  }

  Future<PlanMacro> createMacro({
    required int calendarPlanId,
    required String name,
    bool isActive = true,
    int priority = 100,
    required MacroRule rule,
  }) async {
    final payload = {
      'name': name,
      'is_active': isActive,
      'priority': priority,
      'rule': rule.toJson(),
    };
    final res = await apiClient.post(
      ApiConfig.createMacroEndpoint(calendarPlanId.toString()),
      payload,
      context: 'MacroService.createMacro',
    );
    await apiClient.invalidateCacheGroups([
      CacheGroups.planMacros(calendarPlanId),
    ]);
    return PlanMacro.fromJson(res as Map<String, dynamic>);
  }

  Future<PlanMacro> updateMacro({
    required int calendarPlanId,
    required int macroId,
    String? name,
    bool? isActive,
    int? priority,
    MacroRule? rule,
  }) async {
    final payload = <String, dynamic>{
      if (name != null) 'name': name,
      if (isActive != null) 'is_active': isActive,
      if (priority != null) 'priority': priority,
      if (rule != null) 'rule': rule.toJson(),
    };
    final res = await apiClient.put(
      ApiConfig.updateMacroEndpoint(calendarPlanId.toString(), macroId.toString()),
      payload,
      context: 'MacroService.updateMacro',
    );
    await apiClient.invalidateCacheGroups([
      CacheGroups.planMacros(calendarPlanId),
    ]);
    return PlanMacro.fromJson(res as Map<String, dynamic>);
  }

  Future<void> deleteMacro({required int calendarPlanId, required int macroId}) async {
    await apiClient.delete(
      ApiConfig.deleteMacroEndpoint(calendarPlanId.toString(), macroId.toString()),
      context: 'MacroService.deleteMacro',
    );
    await apiClient.invalidateCacheGroups([
      CacheGroups.planMacros(calendarPlanId),
    ]);
  }

  Future<Map<String, dynamic>> runPreview({required int appliedPlanId, int? observationWorkoutId, Map<String, dynamic>? legacyWeights}) async {
    final res = await apiClient.post(
      ApiConfig.runMacrosEndpoint(appliedPlanId.toString()) +
          (observationWorkoutId == null ? '' : '?observation_workout_id=$observationWorkoutId'),
      {if (legacyWeights != null) 'legacy_weights': legacyWeights},
      context: 'MacroService.runPreview',
    );
    return (res as Map).cast<String, dynamic>();
  }

  Future<Map<String, dynamic>> applyMacros({
    required int appliedPlanId,
    String? previewId,
    bool mesocyclesOnly = false,
    int? calendarPlanId,
  }) async {
    final res = await apiClient.post(
      ApiConfig.applyMacrosEndpoint(appliedPlanId.toString()),
      {if (previewId != null) 'preview_id': previewId, if (mesocyclesOnly) 'mesocycles_only': true},
      context: 'MacroService.applyMacros',
    );
    await apiClient.invalidateCacheGroups([
      if (calendarPlanId != null) CacheGroups.planMacros(calendarPlanId),
      CacheGroups.plansActive,
      CacheGroups.plansActiveWorkouts,
    ]);
    return (res as Map).cast<String, dynamic>();
  }
}
