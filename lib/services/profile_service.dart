import '../config/api_config.dart';
import '../config/cache_groups.dart';
import '../models/user_profile.dart';
import '../models/user_summary.dart';
import 'api_client.dart';
import 'base_api_service.dart';

class ProfileService extends BaseApiService {
  final ApiClient apiClient;

  ProfileService(this.apiClient) : super(apiClient);

  UserProfile _parseProfile(dynamic response) {
    if (response is Map<String, dynamic>) {
      return UserProfile.fromJson(response);
    }
    if (response is Map) {
      return UserProfile.fromJson(Map<String, dynamic>.from(response));
    }
    throw Exception('Unexpected profile response: $response');
  }

  Map<String, dynamic>? _parsePublicActivePlan(dynamic response) {
    if (response is Map<String, dynamic>) {
      return Map<String, dynamic>.from(response);
    }
    if (response is Map) {
      return Map<String, dynamic>.from(response);
    }
    return null;
  }

  Map<String, String> _authorPublicPlansQuery({
    required int limit,
    required int offset,
  }) => <String, String>{
    'limit': '$limit',
    'offset': '$offset',
  };

  List<AuthorPublicPlanItem> _parseAuthorPublicPlans(dynamic response) {
    if (response is Map) {
      final items = response['items'] as List<dynamic>? ?? const [];
      return items
          .whereType<Map>()
          .map(
            (e) => AuthorPublicPlanItem.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList();
    }
    return const [];
  }

  Future<UserProfile> fetchProfile() async {
    try {
      final response = await apiClient.get(
        ApiConfig.profileMeEndpoint,
        context: 'ProfileService.fetchProfile',
      );
      return _parseProfile(response);
    } catch (e, st) {
      handleError('Failed to fetch profile', e, st);
    }
  }

  Stream<SwrSnapshot<UserProfile>> fetchProfileSWRWithMeta({
    int ttlSeconds = 900,
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) async* {
    await for (final snapshot in apiClient.getSWRWithMeta(
      ApiConfig.profileMeEndpoint,
      context: 'ProfileService.fetchProfileSWR',
      ttlSeconds: ttlSeconds,
      groups: const [CacheGroups.userProfile],
      emitExpired: emitExpired,
      skipNetworkIfFresh: skipNetworkIfFresh,
      pinned: true,
    )) {
      yield SwrSnapshot<UserProfile>(
        data: _parseProfile(snapshot.data),
        fromCache: snapshot.fromCache,
        isExpired: snapshot.isExpired,
        isOfflineFallback: snapshot.isOfflineFallback,
        savedAt: snapshot.savedAt,
        lastError: snapshot.lastError,
      );
    }
  }

  Stream<UserProfile> fetchProfileSWR({
    int ttlSeconds = 900,
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) async* {
    await for (final snapshot in fetchProfileSWRWithMeta(
      ttlSeconds: ttlSeconds,
      emitExpired: emitExpired,
      skipNetworkIfFresh: skipNetworkIfFresh,
    )) {
      if (snapshot.isOfflineFallback) continue;
      yield snapshot.data;
    }
  }

  Future<UserProfile> fetchProfileById(String userId) async {
    try {
      final response = await apiClient.get(
        ApiConfig.profileByIdEndpoint(userId),
        context: 'ProfileService.fetchProfileById',
      );
      return _parseProfile(response);
    } catch (e, st) {
      handleError('Failed to fetch profile by id', e, st);
    }
  }

  Stream<SwrSnapshot<UserProfile>> fetchProfileByIdSWRWithMeta(
    String userId, {
    int ttlSeconds = 600,
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) async* {
    await for (final snapshot in apiClient.getSWRWithMeta(
      ApiConfig.profileByIdEndpoint(userId),
      context: 'ProfileService.fetchProfileByIdSWR',
      ttlSeconds: ttlSeconds,
      groups: [CacheGroups.publicProfile(userId)],
      emitExpired: emitExpired,
      skipNetworkIfFresh: skipNetworkIfFresh,
      pinned: false,
    )) {
      yield SwrSnapshot<UserProfile>(
        data: _parseProfile(snapshot.data),
        fromCache: snapshot.fromCache,
        isExpired: snapshot.isExpired,
        isOfflineFallback: snapshot.isOfflineFallback,
        savedAt: snapshot.savedAt,
        lastError: snapshot.lastError,
      );
    }
  }

  Stream<UserProfile> fetchProfileByIdSWR(
    String userId, {
    int ttlSeconds = 600,
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) async* {
    await for (final snapshot in fetchProfileByIdSWRWithMeta(
      userId,
      ttlSeconds: ttlSeconds,
      emitExpired: emitExpired,
      skipNetworkIfFresh: skipNetworkIfFresh,
    )) {
      if (snapshot.isOfflineFallback) continue;
      yield snapshot.data;
    }
  }

  Future<UserProfile> updateCoachingProfile({
    required bool enabled,
    String? tagline,
    String? description,
    List<String>? specializations,
    List<String>? languages,
    CoachingRatePlan? ratePlan,
  }) async {
    final payload = <String, dynamic>{
      'enabled': enabled,
    };
    if (tagline != null) payload['tagline'] = tagline;
    if (description != null) payload['description'] = description;
    if (specializations != null) payload['specializations'] = specializations;
    if (languages != null) payload['languages'] = languages;
    if (ratePlan != null) payload['rate_plan'] = ratePlan.toJson();

    try {
      final response = await apiClient.patch(
        ApiConfig.profileMeCoachingEndpoint,
        payload,
        context: 'ProfileService.updateCoachingProfile',
      );
      if (response is Map<String, dynamic>) {
        final profile = UserProfile.fromJson(response);
        await apiClient.invalidateCacheGroups([
          CacheGroups.userProfile,
          if (profile.userId.isNotEmpty)
            CacheGroups.publicProfile(profile.userId),
        ]);
        return profile;
      }
      throw Exception('Unexpected coaching profile update response: $response');
    } catch (e, st) {
      handleError('Failed to update coaching profile', e, st);
    }
  }

  Future<UserProfile> updateProfile({
    String? displayName,
    String? bio,
    bool? isPublic,
    double? bodyweightKg,
    double? heightCm,
    int? age,
    String? sex,
    double? trainingExperienceYears,
    String? trainingExperienceLevel,
    String? primaryDefaultGoal,
    String? trainingEnvironment,
  }) async {
    final payload = <String, dynamic>{};
    if (displayName != null) payload['display_name'] = displayName;
    if (bio != null) payload['bio'] = bio;
    if (isPublic != null) payload['is_public'] = isPublic;
    if (bodyweightKg != null) payload['bodyweight_kg'] = bodyweightKg;
    if (heightCm != null) payload['height_cm'] = heightCm;
    if (age != null) payload['age'] = age;
    if (sex != null) payload['sex'] = sex;
    if (trainingExperienceYears != null) {
      payload['training_experience_years'] = trainingExperienceYears;
    }
    if (trainingExperienceLevel != null) {
      payload['training_experience_level'] = trainingExperienceLevel;
    }
    if (primaryDefaultGoal != null) {
      payload['primary_default_goal'] = primaryDefaultGoal;
    }
    if (trainingEnvironment != null) {
      payload['training_environment'] = trainingEnvironment;
    }

    try {
      final response = await apiClient.patch(
        ApiConfig.profileMeEndpoint,
        payload,
        context: 'ProfileService.updateProfile',
      );
      if (response is Map<String, dynamic>) {
        final profile = UserProfile.fromJson(response);
        await apiClient.invalidateCacheGroups([
          CacheGroups.userProfile,
          if (profile.userId.isNotEmpty)
            CacheGroups.publicProfile(profile.userId),
        ]);
        return profile;
      }
      throw Exception('Unexpected profile update response: $response');
    } catch (e, st) {
      handleError('Failed to update profile', e, st);
    }
  }

  Future<UserSettings> updateSettings({
    String? unitSystem,
    String? locale,
    String? timezone,
    bool? notificationsEnabled,
    bool? trainingDataPublic,
  }) async {
    final payload = <String, dynamic>{};
    if (unitSystem != null) payload['unit_system'] = unitSystem;
    if (locale != null) payload['locale'] = locale;
    if (timezone != null) payload['timezone'] = timezone;
    if (notificationsEnabled != null) {
      payload['notifications_enabled'] = notificationsEnabled;
    }
    if (trainingDataPublic != null) {
      payload['training_data_public'] = trainingDataPublic;
    }

    try {
      final response = await apiClient.patch(
        ApiConfig.profileSettingsEndpoint,
        payload,
        context: 'ProfileService.updateSettings',
      );
      if (response is Map<String, dynamic>) {
        final settings = UserSettings.fromJson(response);
        await apiClient.invalidateCacheGroups(const [CacheGroups.userProfile]);
        return settings;
      }
      throw Exception('Unexpected settings update response: $response');
    } catch (e, st) {
      handleError('Failed to update settings', e, st);
    }
  }

  Future<Map<String, dynamic>?> fetchPublicActivePlan(String userId) async {
    try {
      final response = await apiClient.get(
        ApiConfig.publicActivePlanEndpoint(userId),
        context: 'ProfileService.fetchPublicActivePlan',
      );
      return _parsePublicActivePlan(response);
    } on ApiException catch (e) {
      if (e.statusCode == 403 || e.statusCode == 404) {
        return null;
      }
      rethrow;
    }
  }

  Stream<SwrSnapshot<Map<String, dynamic>?>> fetchPublicActivePlanSWRWithMeta(
    String userId, {
    int ttlSeconds = 600,
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) async* {
    try {
      await for (final snapshot in apiClient.getSWRWithMeta(
        ApiConfig.publicActivePlanEndpoint(userId),
        context: 'ProfileService.fetchPublicActivePlanSWR',
        ttlSeconds: ttlSeconds,
        groups: [CacheGroups.publicProfile(userId)],
        emitExpired: emitExpired,
        skipNetworkIfFresh: skipNetworkIfFresh,
        pinned: false,
      )) {
        final err = snapshot.lastError;
        if (snapshot.isOfflineFallback &&
            err is ApiException &&
            (err.statusCode == 403 || err.statusCode == 404)) {
          yield const SwrSnapshot<Map<String, dynamic>?>(
            data: null,
            fromCache: false,
            isExpired: false,
            isOfflineFallback: false,
          );
          continue;
        }
        yield SwrSnapshot<Map<String, dynamic>?>(
          data: _parsePublicActivePlan(snapshot.data),
          fromCache: snapshot.fromCache,
          isExpired: snapshot.isExpired,
          isOfflineFallback: snapshot.isOfflineFallback,
          savedAt: snapshot.savedAt,
          lastError: snapshot.lastError,
        );
      }
    } on ApiException catch (e) {
      if (e.statusCode == 403 || e.statusCode == 404) {
        yield const SwrSnapshot<Map<String, dynamic>?>(
          data: null,
          fromCache: false,
          isExpired: false,
          isOfflineFallback: false,
        );
        return;
      }
      rethrow;
    }
  }

  Stream<Map<String, dynamic>?> fetchPublicActivePlanSWR(
    String userId, {
    int ttlSeconds = 600,
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) async* {
    await for (final snapshot in fetchPublicActivePlanSWRWithMeta(
      userId,
      ttlSeconds: ttlSeconds,
      emitExpired: emitExpired,
      skipNetworkIfFresh: skipNetworkIfFresh,
    )) {
      if (snapshot.isOfflineFallback) continue;
      yield snapshot.data;
    }
  }

  Future<List<Map<String, dynamic>>> fetchPublicWorkouts(
    String userId, {
    int limit = 20,
    int offset = 0,
  }) async {
    try {
      final response = await apiClient.get(
        ApiConfig.publicWorkoutsEndpoint(userId),
        queryParams: {'limit': '$limit', 'offset': '$offset'},
        context: 'ProfileService.fetchPublicWorkouts',
      );
      if (response is List) {
        return response
            .whereType<Map<String, dynamic>>()
            .map(Map<String, dynamic>.from)
            .toList();
      }
      return const [];
    } on ApiException catch (e) {
      if (e.statusCode == 403 || e.statusCode == 404) {
        return const [];
      }
      rethrow;
    }
  }

  Future<List<AuthorPublicPlanItem>> fetchAuthorPublicPlans(
    String authorUserId, {
    int limit = 20,
    int offset = 0,
  }) async {
    try {
      final response = await apiClient.get(
        ApiConfig.authorPublicPlansEndpoint(authorUserId),
        queryParams: _authorPublicPlansQuery(limit: limit, offset: offset),
        context: 'ProfileService.fetchAuthorPublicPlans',
      );
      return _parseAuthorPublicPlans(response);
    } on ApiException catch (e) {
      if (e.statusCode == 404) {
        return const [];
      }
      rethrow;
    }
  }

  Stream<SwrSnapshot<List<AuthorPublicPlanItem>>>
  fetchAuthorPublicPlansSWRWithMeta(
    String authorUserId, {
    int limit = 20,
    int offset = 0,
    int ttlSeconds = 600,
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) async* {
    try {
      await for (final snapshot in apiClient.getSWRWithMeta(
        ApiConfig.authorPublicPlansEndpoint(authorUserId),
        queryParams: _authorPublicPlansQuery(limit: limit, offset: offset),
        context: 'ProfileService.fetchAuthorPublicPlansSWR',
        ttlSeconds: ttlSeconds,
        groups: [CacheGroups.publicProfile(authorUserId)],
        emitExpired: emitExpired,
        skipNetworkIfFresh: skipNetworkIfFresh,
        pinned: false,
      )) {
        final err = snapshot.lastError;
        if (snapshot.isOfflineFallback &&
            err is ApiException &&
            err.statusCode == 404) {
          yield const SwrSnapshot<List<AuthorPublicPlanItem>>(
            data: [],
            fromCache: false,
            isExpired: false,
            isOfflineFallback: false,
          );
          continue;
        }
        yield SwrSnapshot<List<AuthorPublicPlanItem>>(
          data: _parseAuthorPublicPlans(snapshot.data),
          fromCache: snapshot.fromCache,
          isExpired: snapshot.isExpired,
          isOfflineFallback: snapshot.isOfflineFallback,
          savedAt: snapshot.savedAt,
          lastError: snapshot.lastError,
        );
      }
    } on ApiException catch (e) {
      if (e.statusCode == 404) {
        yield const SwrSnapshot<List<AuthorPublicPlanItem>>(
          data: [],
          fromCache: false,
          isExpired: false,
          isOfflineFallback: false,
        );
        return;
      }
      rethrow;
    }
  }

  Stream<List<AuthorPublicPlanItem>> fetchAuthorPublicPlansSWR(
    String authorUserId, {
    int limit = 20,
    int offset = 0,
    int ttlSeconds = 600,
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) async* {
    await for (final snapshot in fetchAuthorPublicPlansSWRWithMeta(
      authorUserId,
      limit: limit,
      offset: offset,
      ttlSeconds: ttlSeconds,
      emitExpired: emitExpired,
      skipNetworkIfFresh: skipNetworkIfFresh,
    )) {
      if (snapshot.isOfflineFallback) continue;
      yield snapshot.data;
    }
  }

  Future<Map<String, dynamic>> createStripeConnectOnboardingLink() async {
    try {
      final response = await apiClient.post(
        ApiConfig.profileMeStripeConnectOnboardingEndpoint,
        const <String, dynamic>{},
        context: 'ProfileService.createStripeConnectOnboardingLink',
      );
      if (response is Map<String, dynamic>) {
        return Map<String, dynamic>.from(response);
      }
      throw Exception('Unexpected onboarding link response: $response');
    } catch (e, st) {
      handleError('Failed to create Stripe Connect onboarding link', e, st);
    }
  }
}
