import '../config/api_config.dart';
import '../models/user_summary.dart';
import 'api_client.dart';
import 'base_api_service.dart';

class UsersService extends BaseApiService {
  UsersService(ApiClient client) : super(client);

  Future<List<UserSummary>> fetchAll({
    int limit = 100,
    int offset = 0,
    bool coach = false,
    List<String>? specializations,
    List<String>? languages,
    String? timezone,
    int? minRate,
    int? maxRate,
    String? sortBy,
  }) async {
    final queryParams = <String, dynamic>{
      'limit': '$limit',
      'offset': '$offset',
      if (coach) 'coach': 'true',
      if (specializations != null) 'specializations': specializations,
      if (languages != null) 'languages': languages,
      if (timezone != null) 'timezone': timezone,
      if (minRate != null) 'min_rate': minRate,
      if (maxRate != null) 'max_rate': maxRate,
      if (sortBy != null) 'sort_by': sortBy,
    };

    final response = await apiClient.get(
      ApiConfig.usersAllEndpoint,
      queryParams: queryParams,
      context: 'UsersService.fetchAll',
    );
    if (response is List) {
      return response
          .whereType<Map<String, dynamic>>()
          .map(UserSummary.fromJson)
          .toList();
    }
    throw Exception('Unexpected response for users/all: $response');
  }

  Future<CoachCatalogResponse> fetchCoachesCatalog({
    String? q,
    List<String>? specializations,
    List<String>? languages,
    int? minRate,
    int? maxRate,
    String sortBy = 'recommended',
    int limit = 100,
    int offset = 0,
  }) async {
    final queryParams = <String, dynamic>{
      'limit': '$limit',
      'offset': '$offset',
      'sort_by': sortBy,
      if (q != null && q.trim().isNotEmpty) 'q': q.trim(),
      if (specializations != null && specializations.isNotEmpty)
        'specializations': specializations,
      if (languages != null && languages.isNotEmpty) 'languages': languages,
      if (minRate != null) 'min_rate': minRate,
      if (maxRate != null) 'max_rate': maxRate,
    };

    final response = await apiClient.get(
      ApiConfig.coachesCatalogEndpoint,
      queryParams: queryParams,
      context: 'UsersService.fetchCoachesCatalog',
    );
    if (response is Map<String, dynamic>) {
      return CoachCatalogResponse.fromJson(response);
    }
    throw Exception('Unexpected response for coaches/catalog: $response');
  }
}
