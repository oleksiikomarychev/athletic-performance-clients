import 'package:workout_app/config/api_config.dart';
import 'package:workout_app/services/base_api_service.dart';

class SocialFeedPage {
  final List<Map<String, dynamic>> posts;
  final String? cursor;
  final bool hasMore;

  const SocialFeedPage({
    required this.posts,
    this.cursor,
    this.hasMore = false,
  });
}

class SocialService extends BaseApiService {
  SocialService(super.apiClient);

  Future<SocialFeedPage> getWorkoutFeedPage({
    int limit = 20,
    String scope = 'home',
    String? contextType,
    String? cursor,
    String? expand,
  }) async {
    final query = <String, dynamic>{
      'scope': scope,
      'limit': limit.toString(),
    };
    if (contextType != null && contextType.isNotEmpty) {
      query['context_type'] = contextType;
    }
    if (cursor != null && cursor.isNotEmpty) {
      query['cursor'] = cursor;
    }
    if (expand != null && expand.isNotEmpty) {
      query['expand'] = expand;
    }

    final response = await get<Map<String, dynamic>>(
      ApiConfig.socialPostsEndpoint,
      (json) => json,
      queryParams: query,
    );
    final posts = (response['posts'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    final nextCursor = response['cursor']?.toString();
    final hasMore = response['has_more'] == true;
    return SocialFeedPage(
      posts: posts,
      cursor: (nextCursor != null && nextCursor.isNotEmpty) ? nextCursor : null,
      hasMore: hasMore,
    );
  }

  Future<List<Map<String, dynamic>>> getWorkoutFeed({
    int limit = 20,
    String scope = 'home',
    String? contextType,
    String? cursor,
    String? expand,
  }) async {
    final page = await getWorkoutFeedPage(
      limit: limit,
      scope: scope,
      contextType: contextType,
      cursor: cursor,
      expand: expand,
    );
    return page.posts;
  }

  Future<Map<String, dynamic>> createWorkoutPost({
    String? workoutId,
    String? ownerId,
    required String content,
    String scope = 'public',
    Map<String, dynamic>? stats,
  }) async {
    final attachments = <Map<String, dynamic>>[];
    if (stats != null && stats.isNotEmpty) {
      attachments.add({
        'type': 'workout_stats',
        ...stats,
      });
    }

    final body = <String, dynamic>{
      'content': content,
      'scope': scope,
      'attachments': attachments,
    };

    if (workoutId != null && workoutId.isNotEmpty) {
      body['context_resource'] = {
        'type': 'workout',
        'id': workoutId,
        if (ownerId != null && ownerId.isNotEmpty) 'owner_id': ownerId,
      };
    }

    return post<Map<String, dynamic>>(
      ApiConfig.socialPostsEndpoint,
      body,
      (json) => json,
    );
  }

  Future<Map<String, dynamic>> updatePost({
    required String postId,
    String? content,
    String? scope,
  }) async {
    final body = <String, dynamic>{
      if (content != null) 'content': content,
      if (scope != null) 'scope': scope,
    };

    return patch<Map<String, dynamic>>(
      ApiConfig.socialPostEndpoint(postId),
      body,
      (json) => json,
    );
  }

  Future<void> deletePost({required String postId}) async {
    await delete(ApiConfig.socialPostEndpoint(postId));
  }

  Future<List<Map<String, dynamic>>> getPostComments({
    required String postId,
    int limit = 20,
    String? cursor,
  }) async {
    final query = <String, dynamic>{
      'limit': limit.toString(),
      if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
    };

    final response = await get<Map<String, dynamic>>(
      ApiConfig.socialPostCommentsEndpoint(postId),
      (json) => json,
      queryParams: query,
    );
    return (response['comments'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<Map<String, dynamic>> addComment({
    required String postId,
    required String content,
    String? replyToCommentId,
  }) async {
    final body = <String, dynamic>{
      'content': content,
    };
    if (replyToCommentId != null && replyToCommentId.isNotEmpty) {
      body['reply_to'] = replyToCommentId;
    }

    return post<Map<String, dynamic>>(
      ApiConfig.socialPostCommentsEndpoint(postId),
      body,
      (json) => json,
    );
  }

  Future<Map<String, dynamic>> toggleReaction({
    required String postId,
    required String reactionType,
  }) async {
    final body = <String, dynamic>{'type': reactionType};

    return post<Map<String, dynamic>>(
      ApiConfig.socialPostReactionsEndpoint(postId),
      body,
      (json) => json,
    );
  }

  Future<void> followUser(String userId) async {
    await post<Map<String, dynamic>>(
      ApiConfig.socialFollowEndpoint(userId),
      const <String, dynamic>{},
      (json) => json,
    );
  }

  Future<void> unfollowUser(String userId) async {
    await delete(ApiConfig.socialFollowEndpoint(userId));
  }

  Future<Set<String>> getMySubscriptions({int limit = 100}) async {
    final response = await get<Map<String, dynamic>>(
      ApiConfig.socialSubscriptionsEndpoint,
      (json) => json,
      queryParams: {'limit': limit.toString()},
    );

    final rawList =
        response['users'] ?? response['subscriptions'] ?? response['items'];
    if (rawList is! List) return <String>{};

    final ids = <String>{};
    for (final item in rawList) {
      if (item is Map) {
        for (final key in const ['followee_id', 'firebase_uid', 'user_id']) {
          final value = item[key]?.toString();
          if (value != null && value.isNotEmpty) {
            ids.add(value);
          }
        }
      } else if (item is String && item.isNotEmpty) {
        ids.add(item);
      }
    }
    return ids;
  }

  Future<List<Map<String, dynamic>>> getUsersByIds(List<String> userIds) async {
    if (userIds.isEmpty) return [];

    final query = <String, dynamic>{
      'user_ids': userIds.join(','),
    };

    final response = await apiClient.get(
      ApiConfig.accountUsersEndpoint,
      queryParams: query,
    );

    if (response is List) {
      return response.whereType<Map<String, dynamic>>().toList();
    }

    return [];
  }
}
