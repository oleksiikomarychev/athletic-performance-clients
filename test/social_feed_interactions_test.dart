import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_app/config/theme/app_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/models/user_profile.dart';
import 'package:workout_app/models/user_stats.dart';
import 'package:workout_app/providers/providers.dart';
import 'package:workout_app/screens/public_user_profile_screen.dart';
import 'package:workout_app/screens/social/social_feed_screen.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/service_locator.dart' as sl;
import 'package:workout_app/services/social_service.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/instrument_modal.dart';
import 'package:workout_app/widgets/instrument_surface.dart';
import 'package:workout_app/widgets/primary_app_bar.dart';

class _FakeSocialService extends Fake implements SocialService {
  final List<SocialFeedPage> pages;
  final Map<String, Map<String, dynamic>> users;
  final Map<String, List<Map<String, dynamic>>> commentsByPost;
  Set<String> subscriptions;

  final List<String?> requestedCursors = [];
  int toggleReactionCalls = 0;
  Future<Map<String, dynamic>> Function(String postId, String type)?
  onToggleReaction;

  final List<String> followedUsers = [];
  final List<String> unfollowedUsers = [];
  bool failFollow = false;

  final List<Map<String, dynamic>> updatedPosts = [];
  final List<String> deletedPostIds = [];
  final List<Map<String, dynamic>> addedComments = [];

  _FakeSocialService({
    required this.pages,
    required this.users,
    Map<String, List<Map<String, dynamic>>>? commentsByPost,
    Set<String>? subscriptions,
  }) : commentsByPost = commentsByPost ?? {},
       subscriptions = subscriptions ?? <String>{};

  @override
  Future<SocialFeedPage> getWorkoutFeedPage({
    int limit = 20,
    String scope = 'home',
    String? contextType,
    String? cursor,
    String? expand,
  }) async {
    requestedCursors.add(cursor);
    if (cursor == null) {
      return pages.first;
    }
    if (pages.length > 1) {
      return pages[1];
    }
    return const SocialFeedPage(posts: [], cursor: null, hasMore: false);
  }

  @override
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

  @override
  Future<List<Map<String, dynamic>>> getUsersByIds(List<String> userIds) async {
    return userIds
        .map((id) => users[id])
        .whereType<Map<String, dynamic>>()
        .toList();
  }

  @override
  Future<Set<String>> getMySubscriptions({int limit = 100}) async {
    return Set<String>.from(subscriptions);
  }

  @override
  Future<Map<String, dynamic>> toggleReaction({
    required String postId,
    required String reactionType,
  }) async {
    toggleReactionCalls++;
    if (onToggleReaction != null) {
      return onToggleReaction!(postId, reactionType);
    }
    return {'post_id': postId, 'type': reactionType, 'action': 'created'};
  }

  @override
  Future<List<Map<String, dynamic>>> getPostComments({
    required String postId,
    int limit = 20,
    String? cursor,
  }) async {
    return List<Map<String, dynamic>>.from(commentsByPost[postId] ?? const []);
  }

  @override
  Future<Map<String, dynamic>> addComment({
    required String postId,
    required String content,
    String? replyToCommentId,
  }) async {
    final comment = <String, dynamic>{
      'id': 'comment-${addedComments.length + 100}',
      'post_id': postId,
      'author_id': 'user-1',
      'firebase_uid': 'user-1',
      'content': content,
      'created_at': '2026-05-01T12:30:00Z',
    };
    addedComments.add(comment);
    commentsByPost.putIfAbsent(postId, () => []).add(comment);
    return comment;
  }

  @override
  Future<void> followUser(String userId) async {
    if (failFollow) {
      throw Exception('Follow network error');
    }
    followedUsers.add(userId);
    subscriptions.add(userId);
  }

  @override
  Future<void> unfollowUser(String userId) async {
    if (failFollow) {
      throw Exception('Unfollow network error');
    }
    unfollowedUsers.add(userId);
    subscriptions.remove(userId);
  }

  @override
  Future<Map<String, dynamic>> updatePost({
    required String postId,
    String? content,
    String? scope,
  }) async {
    final result = <String, dynamic>{
      'id': postId,
      if (content != null) 'content': content,
      if (scope != null) 'scope': scope,
      'updated_at': '2026-05-01T13:00:00Z',
    };
    updatedPosts.add(result);
    return result;
  }

  @override
  Future<void> deletePost({required String postId}) async {
    deletedPostIds.add(postId);
  }
}

Map<String, dynamic> _samplePost({
  required String id,
  required String userId,
  required String content,
  String scope = 'public',
  int likes = 2,
  bool userReacted = false,
  List<Map<String, dynamic>> attachments = const [],
}) {
  return <String, dynamic>{
    'id': id,
    'author_id': userId,
    'firebase_uid': userId,
    'content': content,
    'scope': scope,
    'attachments': attachments,
    'created_at': '2026-05-01T10:00:00Z',
    'updated_at': '2026-05-01T10:00:00Z',
    'reactions': [
      {'type': 'like', 'count': likes, 'user_reacted': userReacted},
    ],
  };
}

Widget _buildFeedApp(
  _FakeSocialService service, {
  String currentUserId = 'user-1',
  double textScale = 1.0,
  List<Override> extraOverrides = const [],
}) {
  return ProviderScope(
    overrides: [
      sl.socialServiceProvider.overrideWithValue(service),
      socialCurrentUserIdProvider.overrideWithValue(currentUserId),
      ...extraOverrides,
    ],
    child: MaterialApp(
      theme: AppTheme.darkTheme(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: true,
          textScaler: TextScaler.linear(textScale),
        ),
        child: child!,
      ),
      home: const SocialFeedScreen(),
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'tapping post author opens PublicUserProfileScreen with author userId and initialName',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final service = _FakeSocialService(
        pages: [
          SocialFeedPage(
            posts: [
              _samplePost(
                id: 'post-2',
                userId: 'user-2',
                content: 'Heavy deadlift day',
              ),
            ],
            hasMore: false,
          ),
        ],
        users: {
          'user-2': {'user_id': 'user-2', 'display_name': 'Coach Maya'},
        },
      );

      final pendingProfile = Completer<UserProfile>();
      final pendingStats = Completer<UserStats>();

      await tester.pumpWidget(
        _buildFeedApp(
          service,
          extraOverrides: [
            publicUserProfileSWRMetaProvider('user-2').overrideWith(
              (ref) => Stream.fromFuture(
                pendingProfile.future.then(
                  (p) => SwrSnapshot<UserProfile>(
                    data: p,
                    fromCache: false,
                    isExpired: false,
                    isOfflineFallback: false,
                  ),
                ),
              ),
            ),
            publicUserProfileProvider(
              'user-2',
            ).overrideWith((ref) => Stream.fromFuture(pendingProfile.future)),
            publicProfileAggregatesSWRMetaProvider('user-2').overrideWith(
              (ref) => Stream.fromFuture(
                pendingStats.future.then(
                  (s) => SwrSnapshot<UserStats>(
                    data: s,
                    fromCache: false,
                    isExpired: false,
                    isOfflineFallback: false,
                  ),
                ),
              ),
            ),
            publicProfileAggregatesProvider(
              'user-2',
            ).overrideWith((ref) => Stream.fromFuture(pendingStats.future)),
          ],
        ),
      );
      await tester.pumpAndSettle();

      final authorTap = find.byKey(const ValueKey('post_author_post-2'));
      expect(authorTap, findsOneWidget);
      expect(tester.getSize(authorTap).height, greaterThanOrEqualTo(48));

      await tester.tap(authorTap);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final profileFinder = find.byType(PublicUserProfileScreen);
      expect(profileFinder, findsOneWidget);
      final screen = tester.widget<PublicUserProfileScreen>(profileFinder);
      expect(screen.userId, 'user-2');
      expect(screen.initialName, 'Coach Maya');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'liking awaits toggleReaction with optimistic UI, prevents double-tap race, and rolls back on error',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final service = _FakeSocialService(
        pages: [
          SocialFeedPage(
            posts: [
              _samplePost(
                id: 'post-like-test',
                userId: 'user-2',
                content: 'Squat volume block',
                likes: 2,
                userReacted: false,
              ),
            ],
            hasMore: false,
          ),
        ],
        users: {
          'user-2': {'user_id': 'user-2', 'display_name': 'Coach Maya'},
        },
      );

      final firstCompleter = Completer<Map<String, dynamic>>();
      service.onToggleReaction = (_, __) => firstCompleter.future;

      await tester.pumpWidget(_buildFeedApp(service));
      await tester.pumpAndSettle();

      final likeButton = find.byKey(const ValueKey('post_like_post-like-test'));
      final likeCount = find.byKey(
        const ValueKey('post_like_count_post-like-test'),
      );
      expect(tester.widget<Text>(likeCount).data, '2');

      // First tap: optimistic update immediately, request still in flight
      await tester.tap(likeButton);
      await tester.pump();
      expect(tester.widget<Text>(likeCount).data, '3');
      expect(service.toggleReactionCalls, 1);

      // Second tap while in flight is ignored (race-free)
      await tester.tap(likeButton);
      await tester.pump();
      expect(service.toggleReactionCalls, 1);
      expect(tester.widget<Text>(likeCount).data, '3');

      // Resolve first request
      firstCompleter.complete({'action': 'created'});
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(likeCount).data, '3');

      // Next tap fails -> optimistic decrement to 2, then rolls back to 3 + error snackbar
      service.onToggleReaction = (_, __) async =>
          throw Exception('Network timeout');
      await tester.tap(likeButton);
      await tester.pump();
      await tester.pump();

      expect(service.toggleReactionCalls, 2);
      expect(tester.widget<Text>(likeCount).data, '3');
      expect(find.textContaining('Error updating reaction'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'opening comments bottom sheet loads existing comments and appends a newly submitted comment',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final service = _FakeSocialService(
        pages: [
          SocialFeedPage(
            posts: [
              _samplePost(
                id: 'post-c1',
                userId: 'user-2',
                content: 'Bench press 5x5 completed',
              ),
            ],
            hasMore: false,
          ),
        ],
        users: {
          'user-1': {'user_id': 'user-1', 'display_name': 'Alex Athlete'},
          'user-2': {'user_id': 'user-2', 'display_name': 'Coach Maya'},
        },
        commentsByPost: {
          'post-c1': [
            {
              'id': 'c-1',
              'post_id': 'post-c1',
              'author_id': 'user-2',
              'firebase_uid': 'user-2',
              'content': 'Solid bar speed on set 5!',
              'created_at': '2026-05-01T11:00:00Z',
            },
          ],
        },
      );

      await tester.pumpWidget(_buildFeedApp(service));
      await tester.pumpAndSettle();

      final commentsBtn = find.byKey(const ValueKey('post_comments_post-c1'));
      expect(commentsBtn, findsOneWidget);
      expect(tester.getSize(commentsBtn).height, greaterThanOrEqualTo(48));

      await tester.tap(commentsBtn);
      await tester.pumpAndSettle();

      expect(find.byType(InstrumentBottomSheetShell), findsOneWidget);
      expect(find.text('Solid bar speed on set 5!'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('comment_input_field')),
        'Thanks Coach!',
      );
      await tester.tap(find.byKey(const ValueKey('comment_submit_button')));
      await tester.pumpAndSettle();

      expect(service.addedComments.length, 1);
      expect(service.addedComments.first['content'], 'Thanks Coach!');
      expect(find.text('Thanks Coach!'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'own post shows edit/delete actions while other author post shows Follow/Following toggle with rollback',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final service = _FakeSocialService(
        pages: [
          SocialFeedPage(
            posts: [
              _samplePost(
                id: 'post-own',
                userId: 'user-1',
                content: 'My original session note',
                scope: 'public',
              ),
              _samplePost(
                id: 'post-other',
                userId: 'user-2',
                content: 'Coach Maya tempo squats',
                scope: 'public',
              ),
            ],
            hasMore: false,
          ),
        ],
        users: {
          'user-1': {'user_id': 'user-1', 'display_name': 'Alex Athlete'},
          'user-2': {'user_id': 'user-2', 'display_name': 'Coach Maya'},
        },
      );

      await tester.pumpWidget(_buildFeedApp(service, currentUserId: 'user-1'));
      await tester.pumpAndSettle();

      // Own post exposes edit/delete and hides follow
      expect(find.byKey(const ValueKey('post_edit_post-own')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('post_delete_post-own')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('post_follow_post-own')), findsNothing);

      // Other post hides edit/delete and exposes Follow toggle
      expect(find.byKey(const ValueKey('post_edit_post-other')), findsNothing);
      expect(find.byKey(const ValueKey('post_delete_post-other')), findsNothing);
      final followBtn = find.byKey(const ValueKey('post_follow_post-other'));
      expect(followBtn, findsOneWidget);
      expect(find.text('Follow'), findsOneWidget);

      // Tap Follow -> Following
      await tester.tap(followBtn);
      await tester.pumpAndSettle();
      expect(service.followedUsers, ['user-2']);
      expect(find.text('Following'), findsOneWidget);

      // Tap Following -> unfollow -> Follow
      await tester.tap(followBtn);
      await tester.pumpAndSettle();
      expect(service.unfollowedUsers, ['user-2']);
      expect(find.text('Follow'), findsOneWidget);

      // Failed follow rolls back to Follow + snackbar
      service.failFollow = true;
      await tester.tap(followBtn);
      await tester.pump();
      await tester.pump();
      expect(find.text('Follow'), findsOneWidget);
      expect(
        find.textContaining('Error updating subscription'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 4));

      // Edit own post via InstrumentDialog
      await tester.tap(find.byKey(const ValueKey('post_edit_post-own')));
      await tester.pumpAndSettle();
      expect(find.byType(InstrumentDialog), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('edit_post_content_field')),
        'Edited PR session note',
      );
      await tester.tap(find.byKey(const ValueKey('edit_post_save_button')));
      await tester.pumpAndSettle();

      expect(service.updatedPosts.length, 1);
      expect(service.updatedPosts.first['id'], 'post-own');
      expect(service.updatedPosts.first['content'], 'Edited PR session note');
      expect(find.text('Edited PR session note'), findsOneWidget);

      // Delete own post via InstrumentDialog
      await tester.tap(find.byKey(const ValueKey('post_delete_post-own')));
      await tester.pumpAndSettle();
      expect(find.byType(InstrumentDialog), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('delete_post_confirm_button')),
      );
      await tester.pumpAndSettle();

      expect(service.deletedPostIds, ['post-own']);
      expect(find.text('Edited PR session note'), findsNothing);
      expect(find.text('Coach Maya tempo squats'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('cursor pagination appends next page when tapping Load more', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final service = _FakeSocialService(
      pages: [
        SocialFeedPage(
          posts: [
            _samplePost(id: 'post-p1', userId: 'user-2', content: 'Page 1 post'),
          ],
          cursor: 'next-cursor-1',
          hasMore: true,
        ),
        SocialFeedPage(
          posts: [
            _samplePost(id: 'post-p2', userId: 'user-3', content: 'Page 2 post'),
          ],
          cursor: null,
          hasMore: false,
        ),
      ],
      users: {
        'user-2': {'user_id': 'user-2', 'display_name': 'Coach Maya'},
        'user-3': {'user_id': 'user-3', 'display_name': 'Coach Liam'},
      },
    );

    await tester.pumpWidget(_buildFeedApp(service));
    await tester.pumpAndSettle();

    expect(find.text('Page 1 post'), findsOneWidget);
    expect(find.text('Page 2 post'), findsNothing);

    final loadMoreBtn = find.byKey(const ValueKey('social_load_more_button'));
    expect(loadMoreBtn, findsOneWidget);

    await tester.tap(loadMoreBtn);
    await tester.pumpAndSettle();

    expect(service.requestedCursors, [null, 'next-cursor-1']);
    expect(find.text('Page 1 post'), findsOneWidget);
    expect(find.text('Page 2 post'), findsOneWidget);
    expect(find.text('Coach Liam'), findsOneWidget);
    expect(loadMoreBtn, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'renders own and other posts with stats and Load more at 320px @ 2.0x without overflow and with >=48dp targets',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final service = _FakeSocialService(
        pages: [
          SocialFeedPage(
            posts: [
              _samplePost(
                id: 'post-own-narrow',
                userId: 'user-1',
                content: 'Heavy triples at RPE 8',
                attachments: const [
                  {'type': 'workout_stats', 'volume': '12400', 'sets': '18'},
                ],
              ),
              _samplePost(
                id: 'post-other-narrow',
                userId: 'user-2',
                content: 'Tempo squats and accessories',
              ),
            ],
            cursor: 'cursor-narrow',
            hasMore: true,
          ),
        ],
        users: {
          'user-1': {'user_id': 'user-1', 'display_name': 'Alex Athlete'},
          'user-2': {'user_id': 'user-2', 'display_name': 'Coach Maya'},
        },
        subscriptions: {'user-2'},
      );

      await tester.pumpWidget(
        _buildFeedApp(service, currentUserId: 'user-1', textScale: 2.0),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(AmbientScaffoldShell), findsOneWidget);
      expect(find.byType(PrimaryAppBar), findsOneWidget);
      expect(find.byType(InstrumentSurface), findsWidgets);
      expect(find.byType(Card), findsNothing);
      expect(find.byType(ElevatedButton), findsNothing);
      expect(find.byType(OutlinedButton), findsNothing);

      // Verify >= 48dp touch targets on own post
      for (final key in const [
        ValueKey('post_author_post-own-narrow'),
        ValueKey('post_edit_post-own-narrow'),
        ValueKey('post_delete_post-own-narrow'),
        ValueKey('post_comments_post-own-narrow'),
        ValueKey('post_like_post-own-narrow'),
      ]) {
        final finder = find.byKey(key);
        expect(finder, findsOneWidget);
        expect(tester.getSize(finder).height, greaterThanOrEqualTo(48));
      }

      // Scroll to other post and Load more button to verify zero overflow
      final followFinder = find.byKey(
        const ValueKey('post_follow_post-other-narrow'),
      );
      await tester.scrollUntilVisible(
        followFinder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(followFinder).height, greaterThanOrEqualTo(48));

      final loadMoreFinder = find.byKey(
        const ValueKey('social_load_more_button'),
      );
      await tester.scrollUntilVisible(
        loadMoreFinder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(loadMoreFinder).height, greaterThanOrEqualTo(48));
      expect(tester.takeException(), isNull);
    },
  );
}
