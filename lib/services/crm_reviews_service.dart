import 'package:workout_app/config/api_config.dart';
import 'package:workout_app/config/cache_groups.dart';
import 'package:workout_app/models/coach_review.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/base_api_service.dart';

class CrmReviewsService extends BaseApiService {
  CrmReviewsService(ApiClient apiClient) : super(apiClient);

  Map<String, String> _coachReviewsQuery({
    int limit = 100,
    int offset = 0,
  }) => <String, String>{
    'limit': limit.toString(),
    'offset': offset.toString(),
  };

  CoachReviewListResponse _parseCoachReviews(dynamic response) {
    if (response is Map<String, dynamic>) {
      return CoachReviewListResponse.fromJson(response);
    }
    if (response is Map) {
      return CoachReviewListResponse.fromJson(
        Map<String, dynamic>.from(response),
      );
    }
    throw Exception('Unexpected coach reviews response: $response');
  }

  Future<CoachReview> createReview({
    required int linkId,
    required int rating,
    String? comment,
  }) async {
    return upsertReview(linkId: linkId, rating: rating, comment: comment);
  }

  Future<CoachReview> upsertReview({
    required int linkId,
    required int rating,
    String? comment,
  }) async {
    try {
      final body = <String, dynamic>{
        'rating': rating,
        if (comment != null && comment.trim().isNotEmpty)
          'comment': comment.trim(),
      };
      final review = await post<CoachReview>(
        ApiConfig.crmReviewsCreateEndpoint(linkId),
        body,
        CoachReview.fromJson,
      );
      if (review.coachId.isNotEmpty) {
        await apiClient.invalidateCacheGroups([
          CacheGroups.publicProfile(review.coachId),
        ]);
      }
      return review;
    } catch (e, st) {
      handleError('Failed to submit review', e, st);
    }
  }

  Future<CoachReviewListResponse> getCoachReviews({
    required String coachId,
    int limit = 100,
    int offset = 0,
  }) async {
    try {
      final response = await apiClient.get(
        ApiConfig.crmReviewsCoachEndpoint(coachId),
        queryParams: _coachReviewsQuery(limit: limit, offset: offset),
        context: 'CrmReviewsService.getCoachReviews',
      );
      return _parseCoachReviews(response);
    } catch (e, st) {
      handleError('Failed to fetch coach reviews', e, st);
    }
  }

  Stream<SwrSnapshot<CoachReviewListResponse>> getCoachReviewsSWRWithMeta({
    required String coachId,
    int limit = 100,
    int offset = 0,
    int ttlSeconds = 600,
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) async* {
    await for (final snapshot in apiClient.getSWRWithMeta(
      ApiConfig.crmReviewsCoachEndpoint(coachId),
      queryParams: _coachReviewsQuery(limit: limit, offset: offset),
      context: 'CrmReviewsService.getCoachReviewsSWR',
      ttlSeconds: ttlSeconds,
      groups: [CacheGroups.publicProfile(coachId)],
      emitExpired: emitExpired,
      skipNetworkIfFresh: skipNetworkIfFresh,
      pinned: false,
    )) {
      yield SwrSnapshot<CoachReviewListResponse>(
        data: _parseCoachReviews(snapshot.data),
        fromCache: snapshot.fromCache,
        isExpired: snapshot.isExpired,
        isOfflineFallback: snapshot.isOfflineFallback,
        savedAt: snapshot.savedAt,
        lastError: snapshot.lastError,
      );
    }
  }

  Stream<CoachReviewListResponse> getCoachReviewsSWR({
    required String coachId,
    int limit = 100,
    int offset = 0,
    int ttlSeconds = 600,
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) async* {
    await for (final snapshot in getCoachReviewsSWRWithMeta(
      coachId: coachId,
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
}
