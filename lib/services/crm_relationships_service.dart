import 'package:workout_app/config/api_config.dart';
import 'package:workout_app/config/cache_groups.dart';
import 'package:workout_app/models/crm_coach_athlete_link.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/base_api_service.dart';

class CrmRelationshipsService extends BaseApiService {
  CrmRelationshipsService(ApiClient apiClient) : super(apiClient);

  List<CoachAthleteLink> _parseCoachAthleteLinks(dynamic response) {
    if (response is List) {
      return response
          .whereType<Map>()
          .map(
            (item) =>
                CoachAthleteLink.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList();
    } else if (response is Map) {
      return [
        CoachAthleteLink.fromJson(Map<String, dynamic>.from(response)),
      ];
    } else {
      throw Exception('Unexpected response format: expected List or Map');
    }
  }

  Map<String, dynamic> _myCoachesQuery({
    String? status,
    int limit = 100,
    int offset = 0,
  }) => <String, dynamic>{
    'limit': limit.toString(),
    'offset': offset.toString(),
    if (status != null) 'status': status,
  };

  Future<List<CoachAthleteLink>> getMyAthletes({
    String? status,
    int limit = 100,
    int offset = 0,
  }) async {
    try {
      final query = <String, dynamic>{
        'limit': limit.toString(),
        'offset': offset.toString(),
        if (status != null) 'status': status,
      };
      final list = await getList<CoachAthleteLink>(
        ApiConfig.crmMyRelationshipsEndpoint,
        CoachAthleteLink.fromJson,
        queryParams: query,
      );
      return list;
    } catch (e, st) {
      handleError('Failed to fetch CRM relationships', e, st);
    }
  }

  Future<List<CoachAthleteLink>> getMyCoaches({
    String? status,
    int limit = 100,
    int offset = 0,
  }) async {
    try {
      final response = await apiClient.get(
        ApiConfig.crmMyCoachesEndpoint,
        queryParams: _myCoachesQuery(
          status: status,
          limit: limit,
          offset: offset,
        ),
      );
      return _parseCoachAthleteLinks(response);
    } catch (e, st) {
      handleError('Failed to fetch CRM coaches', e, st);
    }
  }

  Stream<SwrSnapshot<List<CoachAthleteLink>>> getMyCoachesSWRWithMeta({
    String? status,
    int limit = 100,
    int offset = 0,
    int ttlSeconds = 300,
  }) async* {
    await for (final snapshot in apiClient.getSWRWithMeta(
      ApiConfig.crmMyCoachesEndpoint,
      queryParams: _myCoachesQuery(
        status: status,
        limit: limit,
        offset: offset,
      ),
      context: 'CrmRelationshipsService.getMyCoachesSWR',
      ttlSeconds: ttlSeconds,
      groups: const [CacheGroups.myCoaches],
      emitExpired: true,
    )) {
      yield SwrSnapshot<List<CoachAthleteLink>>(
        data: _parseCoachAthleteLinks(snapshot.data),
        fromCache: snapshot.fromCache,
        isExpired: snapshot.isExpired,
        isOfflineFallback: snapshot.isOfflineFallback,
        savedAt: snapshot.savedAt,
        lastError: snapshot.lastError,
      );
    }
  }

  Stream<List<CoachAthleteLink>> getMyCoachesSWR({
    String? status,
    int limit = 100,
    int offset = 0,
    int ttlSeconds = 300,
  }) async* {
    await for (final snapshot in getMyCoachesSWRWithMeta(
      status: status,
      limit: limit,
      offset: offset,
      ttlSeconds: ttlSeconds,
    )) {
      if (snapshot.isOfflineFallback) continue;
      yield snapshot.data;
    }
  }

  Future<CoachAthleteLink> requestCoaching({
    required String coachId,
    String? note,
  }) async {
    try {
      final body = <String, dynamic>{
        'coach_id': coachId,
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      };
      final result = await post<CoachAthleteLink>(
        ApiConfig.crmRelationshipsEndpoint,
        body,
        CoachAthleteLink.fromJson,
      );
      await apiClient.invalidateCacheGroups(const [CacheGroups.myCoaches]);
      return result;
    } catch (e, st) {
      handleError('Failed to request coaching', e, st);
    }
  }

  Future<CoachAthleteLink> updateStatus({
    required int id,
    required String status,
    String? endedReason,
  }) async {
    try {
      final body = <String, dynamic>{
        'status': status,
        if (endedReason != null && endedReason.trim().isNotEmpty)
          'ended_reason': endedReason.trim(),
      };
      final result = await patch<CoachAthleteLink>(
        ApiConfig.crmRelationshipStatusEndpoint(id.toString()),
        body,
        CoachAthleteLink.fromJson,
      );
      await apiClient.invalidateCacheGroups(const [CacheGroups.myCoaches]);
      return result;
    } catch (e, st) {
      handleError('Failed to update CRM relationship status', e, st);
    }
  }
}
