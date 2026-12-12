import '../config/api_config.dart';
import '../models/user_profile.dart';
import '../models/user_summary.dart';
import 'api_client.dart';
import 'base_api_service.dart';

class ProfileService extends BaseApiService {
  final ApiClient apiClient;

  ProfileService(this.apiClient) : super(apiClient);

  Future<UserProfile> fetchProfile() async {
    try {
      final response = await apiClient.get(
        ApiConfig.profileMeEndpoint,
        context: 'ProfileService.fetchProfile',
      );
      if (response is Map<String, dynamic>) {
        return UserProfile.fromJson(response);
      }
      throw Exception('Unexpected profile response: $response');
    } catch (e, st) {
      handleError('Failed to fetch profile', e, st);
    }
  }

  Future<UserProfile> fetchProfileById(String userId) async {
    try {
      final response = await apiClient.get(
        ApiConfig.profileByIdEndpoint(userId),
        context: 'ProfileService.fetchProfileById',
      );
      if (response is Map<String, dynamic>) {
        return UserProfile.fromJson(response);
      }
      throw Exception('Unexpected profile response: $response');
    } catch (e, st) {
      handleError('Failed to fetch profile by id', e, st);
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
        return UserProfile.fromJson(response);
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
        return UserProfile.fromJson(response);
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
        return UserSettings.fromJson(response);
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
      if (response is Map<String, dynamic>) {
        return Map<String, dynamic>.from(response);
      }
      return null;
    } on ApiException catch (e) {
      if (e.statusCode == 403 || e.statusCode == 404) {
        return null;
      }
      rethrow;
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
        queryParams: {'limit': '$limit', 'offset': '$offset'},
        context: 'ProfileService.fetchAuthorPublicPlans',
      );
      if (response is Map<String, dynamic>) {
        final items = response['items'] as List<dynamic>? ?? const [];
        return items
            .whereType<Map<String, dynamic>>()
            .map(AuthorPublicPlanItem.fromJson)
            .toList();
      }
      return const [];
    } on ApiException catch (e) {
      if (e.statusCode == 404) {
        return const [];
      }
      rethrow;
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
