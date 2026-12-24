import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:workout_app/config/api_config.dart';
import 'package:workout_app/config/cache_groups.dart';
import 'package:workout_app/services/api_client.dart';

class NutritionApi {
  static ApiClient _apiClient = ApiClient();

  @visibleForTesting
  static void setApiClientForTesting(ApiClient client) {
    _apiClient = client;
  }

  @visibleForTesting
  static void resetApiClientForTesting() {
    _apiClient = ApiClient();
  }

  static List<Map<String, dynamic>> _castMapList(dynamic data) {
    if (data is List) {
      return data
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    }
    return [];
  }

  static Map<String, dynamic>? _asNullableMap(dynamic data) {
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return null;
  }

  static Future<void> _invalidateCatalogAffectingGroups() {
    return _apiClient.invalidateCacheGroups(const [
      CacheGroups.nutritionSessions,
      CacheGroups.nutritionOverview,
    ]);
  }

  static Future<void> _invalidateSessionGroups(String sessionId) {
    final groups = <String>[
      CacheGroups.nutritionSessions,
      if (sessionId.isNotEmpty) CacheGroups.nutritionSession(sessionId),
      CacheGroups.nutritionOverview,
    ];
    return _apiClient.invalidateCacheGroups(groups);
  }

  static Future<Map<String, dynamic>> createFood({
    required String name,
    required String unit,
    required double dosage,
    double calories = 0,
    double proteins = 0,
    double fats = 0,
    double carbs = 0,
    required double weightG,
  }) async {
    final endpoint = ApiConfig.createFoodEndpoint();
    final payload = {
      'name': name,
      'unit': unit,
      'dosage': dosage,
      'calories': calories,
      'proteins': proteins,
      'fats': fats,
      'carbs': carbs,
      'weight_g': weightG,
    };
    final data = await _apiClient.post(
      endpoint,
      payload,
      context: 'createFood',
    );
    await _invalidateCatalogAffectingGroups();
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return <String, dynamic>{};
  }

  static Future<Map<String, dynamic>?> getFood(int foodId) async {
    final endpoint = ApiConfig.getFoodEndpoint(foodId);
    final data = await _apiClient.get(
      endpoint,
      context: 'getFood',
    );
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return null;
  }

  static Future<List<Map<String, dynamic>>> getAllFood() async {
    final endpoint = ApiConfig.getAllFoodEndpoint();
    final data = await _apiClient.get(
      endpoint,
      context: 'getAllFood',
    );
    return _castMapList(data);
  }

  static Future<Map<String, dynamic>?> updateFood(
    int foodId, {
    required String name,
    required String unit,
    required double dosage,
    double calories = 0,
    double proteins = 0,
    double fats = 0,
    double carbs = 0,
    required double weightG,
  }) async {
    final endpoint = ApiConfig.updateFoodEndpoint(foodId);
    final payload = {
      'name': name,
      'unit': unit,
      'dosage': dosage,
      'calories': calories,
      'proteins': proteins,
      'fats': fats,
      'carbs': carbs,
      'weight_g': weightG,
    };
    final data = await _apiClient.put(
      endpoint,
      payload,
      context: 'updateFood',
    );
    await _invalidateCatalogAffectingGroups();
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return null;
  }

  static Future<bool> deleteFood(int foodId) async {
    final endpoint = ApiConfig.deleteFoodEndpoint(foodId);
    final data = await _apiClient.delete(
      endpoint,
      context: 'deleteFood',
    );
    if (data is Map && data['deleted'] == true) {
      await _invalidateCatalogAffectingGroups();
      return true;
    }
    return false;
  }

  static Future<Map<String, dynamic>> createSupplement({
    required String name,
    required String unit,
    required double dosage,
  }) async {
    final endpoint = ApiConfig.createSupplementEndpoint();
    final payload = {
      'name': name,
      'unit': unit,
      'dosage': dosage,
    };
    final data = await _apiClient.post(
      endpoint,
      payload,
      context: 'createSupplement',
    );
    await _invalidateCatalogAffectingGroups();
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return <String, dynamic>{};
  }

  static Future<Map<String, dynamic>?> getSupplement(int supplementId) async {
    final endpoint = ApiConfig.getSupplementEndpoint(supplementId);
    final data = await _apiClient.get(
      endpoint,
      context: 'getSupplement',
    );
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return null;
  }

  static Future<List<Map<String, dynamic>>> getAllSupplements() async {
    final endpoint = ApiConfig.getAllSupplementsEndpoint();
    final data = await _apiClient.get(
      endpoint,
      context: 'getAllSupplements',
    );
    return _castMapList(data);
  }

  static Future<Map<String, dynamic>?> updateSupplement(
    int supplementId, {
    required String name,
    required String unit,
    required double dosage,
  }) async {
    final endpoint = ApiConfig.updateSupplementEndpoint(supplementId);
    final payload = {
      'name': name,
      'unit': unit,
      'dosage': dosage,
    };
    final data = await _apiClient.put(
      endpoint,
      payload,
      context: 'updateSupplement',
    );
    await _invalidateCatalogAffectingGroups();
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return null;
  }

  static Future<bool> deleteSupplement(int supplementId) async {
    final endpoint = ApiConfig.deleteSupplementEndpoint(supplementId);
    final data = await _apiClient.delete(
      endpoint,
      context: 'deleteSupplement',
    );
    if (data is Map && data['deleted'] == true) {
      await _invalidateCatalogAffectingGroups();
      return true;
    }
    return false;
  }

  static Future<Map<String, dynamic>> createMedication({
    required String name,
    required String unit,
    required double dosage,
    double? halfLifeHours,
    double? concentration,
  }) async {
    final endpoint = ApiConfig.createMedicationEndpoint();
    final payload = {
      'name': name,
      'unit': unit,
      'dosage': dosage,
      if (halfLifeHours != null) 'half_life_hours': halfLifeHours,
      if (concentration != null) 'concentration': concentration,
    };
    final data = await _apiClient.post(
      endpoint,
      payload,
      context: 'createMedication',
    );
    await _invalidateCatalogAffectingGroups();
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return <String, dynamic>{};
  }

  static Future<Map<String, dynamic>?> getMedication(int medicationId) async {
    final endpoint = ApiConfig.getMedicationEndpoint(medicationId);
    final data = await _apiClient.get(
      endpoint,
      context: 'getMedication',
    );
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return null;
  }

  static Future<List<Map<String, dynamic>>> getAllMedications() async {
    final endpoint = ApiConfig.getAllMedicationsEndpoint();
    final data = await _apiClient.get(
      endpoint,
      context: 'getAllMedications',
    );
    return _castMapList(data);
  }

  static Future<Map<String, dynamic>?> updateMedication(
    int medicationId, {
    required String name,
    required String unit,
    required double dosage,
    double? halfLifeHours,
    double? concentration,
  }) async {
    final endpoint = ApiConfig.updateMedicationEndpoint(medicationId);
    final payload = {
      'name': name,
      'unit': unit,
      'dosage': dosage,
      if (halfLifeHours != null) 'half_life_hours': halfLifeHours,
      if (concentration != null) 'concentration': concentration,
    };
    final data = await _apiClient.put(
      endpoint,
      payload,
      context: 'updateMedication',
    );
    await _invalidateCatalogAffectingGroups();
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return null;
  }

  static Future<bool> deleteMedication(int medicationId) async {
    final endpoint = ApiConfig.deleteMedicationEndpoint(medicationId);
    final data = await _apiClient.delete(
      endpoint,
      context: 'deleteMedication',
    );
    if (data is Map && data['deleted'] == true) {
      await _invalidateCatalogAffectingGroups();
      return true;
    }
    return false;
  }

  static Future<Map<String, dynamic>> createSession({
    String? userId,
    required String sessionId,
    required List<Map<String, dynamic>> entries,
    int? workoutId,
    int? appliedPlanWorkoutId,
    required String date,
  }) async {
    final endpoint = ApiConfig.createSessionEndpoint();
    final payload = <String, dynamic>{
      if (userId != null && userId.isNotEmpty) 'user_id': userId,
      'session_id': sessionId,
      'entries': entries,
      if (workoutId != null) 'workout_id': workoutId,
      if (appliedPlanWorkoutId != null)
        'applied_plan_workout_id': appliedPlanWorkoutId,
      'date': date,
    };
    final data = await _apiClient.post(
      endpoint,
      payload,
      context: 'createSession',
    );
    final created = data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
    final createdSessionId = created['session_id']?.toString() ?? sessionId;
    await _invalidateSessionGroups(createdSessionId);
    if (createdSessionId != sessionId && sessionId.isNotEmpty) {
      await _invalidateSessionGroups(sessionId);
    }
    return created;
  }

  static Future<Map<String, dynamic>?> getSession(String sessionId) async {
    final endpoint = ApiConfig.getSessionEndpoint(sessionId);
    final data = await _apiClient.get(
      endpoint,
      context: 'getSession',
    );
    return _asNullableMap(data);
  }

  static Stream<SwrSnapshot<Map<String, dynamic>?>> getSessionSWRWithMeta(
    String sessionId, {
    int ttlSeconds = 900,
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) async* {
    final endpoint = ApiConfig.getSessionEndpoint(sessionId);
    await for (final snapshot in _apiClient.getSWRWithMeta(
      endpoint,
      context: 'getSessionSWR',
      ttlSeconds: ttlSeconds,
      groups: [
        CacheGroups.nutritionSessions,
        CacheGroups.nutritionSession(sessionId),
      ],
      emitExpired: emitExpired,
      skipNetworkIfFresh: skipNetworkIfFresh,
    )) {
      yield SwrSnapshot<Map<String, dynamic>?>(
        data: _asNullableMap(snapshot.data),
        fromCache: snapshot.fromCache,
        isExpired: snapshot.isExpired,
        isOfflineFallback: snapshot.isOfflineFallback,
        savedAt: snapshot.savedAt,
        lastError: snapshot.lastError,
      );
    }
  }

  static Stream<Map<String, dynamic>?> getSessionSWR(
    String sessionId, {
    int ttlSeconds = 900,
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) async* {
    await for (final snapshot in getSessionSWRWithMeta(
      sessionId,
      ttlSeconds: ttlSeconds,
      emitExpired: emitExpired,
      skipNetworkIfFresh: skipNetworkIfFresh,
    )) {
      if (snapshot.isOfflineFallback) continue;
      yield snapshot.data;
    }
  }

  static Future<Map<String, dynamic>?> getSessionByUserId(String userId) async {
    final endpoint = ApiConfig.buildEndpoint(
      '/workouts/supplements/session/user/$userId',
    );
    final data = await _apiClient.get(
      endpoint,
      context: 'getSessionByUserId',
    );
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return null;
  }

  static Future<Map<String, dynamic>?> getSessionByWorkoutId(
    int workoutId,
  ) async {
    final endpoint = ApiConfig.getSessionByWorkoutIdEndpoint(workoutId);
    final data = await _apiClient.get(
      endpoint,
      context: 'getSessionByWorkoutId',
    );
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return null;
  }

  static Future<Map<String, dynamic>?> getSessionByAppliedPlanWorkoutId(
    int appliedPlanWorkoutId,
  ) async {
    final endpoint = ApiConfig.getSessionByAppliedPlanWorkoutIdEndpoint(
      appliedPlanWorkoutId,
    );
    final data = await _apiClient.get(
      endpoint,
      context: 'getSessionByAppliedPlanWorkoutId',
    );
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return null;
  }

  static Future<List<Map<String, dynamic>>> getAllSessions() async {
    final endpoint = ApiConfig.getAllSessionsEndpoint();
    final data = await _apiClient.get(
      endpoint,
      context: 'getAllSessions',
    );
    return _castMapList(data);
  }

  static Stream<SwrSnapshot<List<Map<String, dynamic>>>>
      getAllSessionsSWRWithMeta({
    int ttlSeconds = 600,
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) async* {
    final endpoint = ApiConfig.getAllSessionsEndpoint();
    await for (final snapshot in _apiClient.getSWRWithMeta(
      endpoint,
      context: 'getAllSessionsSWR',
      ttlSeconds: ttlSeconds,
      groups: const [CacheGroups.nutritionSessions],
      emitExpired: emitExpired,
      skipNetworkIfFresh: skipNetworkIfFresh,
    )) {
      yield SwrSnapshot<List<Map<String, dynamic>>>(
        data: _castMapList(snapshot.data),
        fromCache: snapshot.fromCache,
        isExpired: snapshot.isExpired,
        isOfflineFallback: snapshot.isOfflineFallback,
        savedAt: snapshot.savedAt,
        lastError: snapshot.lastError,
      );
    }
  }

  static Stream<List<Map<String, dynamic>>> getAllSessionsSWR({
    int ttlSeconds = 600,
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) async* {
    await for (final snapshot in getAllSessionsSWRWithMeta(
      ttlSeconds: ttlSeconds,
      emitExpired: emitExpired,
      skipNetworkIfFresh: skipNetworkIfFresh,
    )) {
      if (snapshot.isOfflineFallback) continue;
      yield snapshot.data;
    }
  }

  static Future<List<Map<String, dynamic>>> getSessionsByUserId(
    String userId,
  ) async {
    final endpoint = ApiConfig.buildEndpoint(
      '/workouts/supplements/session/user/$userId',
    );
    final data = await _apiClient.get(
      endpoint,
      context: 'getSessionsByUserId',
    );
    return _castMapList(data);
  }

  static Future<Map<String, dynamic>?> updateSession(
    String sessionId, {
    String? userId,
    required List<Map<String, dynamic>> entries,
    int? workoutId,
    int? appliedPlanWorkoutId,
    required String date,
  }) async {
    final endpoint = ApiConfig.updateSessionEndpoint(sessionId);
    final payload = <String, dynamic>{
      if (userId != null && userId.isNotEmpty) 'user_id': userId,
      'session_id': sessionId,
      'entries': entries,
      if (workoutId != null) 'workout_id': workoutId,
      if (appliedPlanWorkoutId != null)
        'applied_plan_workout_id': appliedPlanWorkoutId,
      'date': date,
    };
    final data = await _apiClient.put(
      endpoint,
      payload,
      context: 'updateSession',
    );
    await _invalidateSessionGroups(sessionId);
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return null;
  }

  static Future<bool> deleteSession(String sessionId) async {
    final endpoint = ApiConfig.deleteSessionEndpoint(sessionId);
    final data = await _apiClient.delete(
      endpoint,
      context: 'deleteSession',
    );
    if (data is Map && data['deleted'] == true) {
      await _invalidateSessionGroups(sessionId);
      return true;
    }
    return false;
  }

  static Future<Map<String, dynamic>?> getNutritionTarget() async {
    final endpoint = ApiConfig.buildEndpoint('/workouts/supplements/target');
    final data = await _apiClient.get(
      endpoint,
      context: 'getNutritionTarget',
    );
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return null;
  }

  static Future<Map<String, dynamic>> upsertNutritionTarget({
    required double dailyCalories,
    required double dailyProteinsG,
    required double dailyFatsG,
    required double dailyCarbsG,
    int? sourcePlanId,
    String? notes,
  }) async {
    final endpoint = ApiConfig.buildEndpoint('/workouts/supplements/target');
    final payload = <String, dynamic>{
      'daily_calories': dailyCalories,
      'daily_proteins_g': dailyProteinsG,
      'daily_fats_g': dailyFatsG,
      'daily_carbs_g': dailyCarbsG,
      if (sourcePlanId != null) 'source_plan_id': sourcePlanId,
      if (notes != null) 'notes': notes,
    };
    final data = await _apiClient.put(
      endpoint,
      payload,
      context: 'upsertNutritionTarget',
    );
    await _apiClient.invalidateCacheGroups(const [
      CacheGroups.nutritionOverview,
    ]);
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return <String, dynamic>{};
  }

  static Future<Map<String, dynamic>?> getNutritionOverview({
    String? date,
  }) async {
    final endpoint = ApiConfig.buildEndpoint('/workouts/supplements/overview');
    final data = await _apiClient.get(
      endpoint,
      queryParams: date != null && date.isNotEmpty ? {'date': date} : null,
      context: 'getNutritionOverview',
    );
    return _asNullableMap(data);
  }

  static Stream<SwrSnapshot<Map<String, dynamic>?>>
      getNutritionOverviewSWRWithMeta({
    String? date,
    int ttlSeconds = 300,
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) async* {
    final endpoint = ApiConfig.buildEndpoint('/workouts/supplements/overview');
    await for (final snapshot in _apiClient.getSWRWithMeta(
      endpoint,
      queryParams: date != null && date.isNotEmpty ? {'date': date} : null,
      context: 'getNutritionOverviewSWR',
      ttlSeconds: ttlSeconds,
      groups: const [CacheGroups.nutritionOverview],
      emitExpired: emitExpired,
      skipNetworkIfFresh: skipNetworkIfFresh,
    )) {
      yield SwrSnapshot<Map<String, dynamic>?>(
        data: _asNullableMap(snapshot.data),
        fromCache: snapshot.fromCache,
        isExpired: snapshot.isExpired,
        isOfflineFallback: snapshot.isOfflineFallback,
        savedAt: snapshot.savedAt,
        lastError: snapshot.lastError,
      );
    }
  }

  static Stream<Map<String, dynamic>?> getNutritionOverviewSWR({
    String? date,
    int ttlSeconds = 300,
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) async* {
    await for (final snapshot in getNutritionOverviewSWRWithMeta(
      date: date,
      ttlSeconds: ttlSeconds,
      emitExpired: emitExpired,
      skipNetworkIfFresh: skipNetworkIfFresh,
    )) {
      if (snapshot.isOfflineFallback) continue;
      yield snapshot.data;
    }
  }
}
