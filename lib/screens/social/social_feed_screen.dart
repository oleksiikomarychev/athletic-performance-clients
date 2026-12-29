import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:workout_app/config/constants/route_names.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/config/theme/responsive.dart';
import 'package:workout_app/config/theme/ui_dimensions.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/providers/ambient_environment_provider.dart';
import 'package:workout_app/providers/interface_maker_provider.dart';
import 'package:workout_app/screens/public_user_profile_screen.dart';
import 'package:workout_app/services/instrument_haptics.dart';
import 'package:workout_app/services/service_locator.dart' as sl;
import 'package:workout_app/src/widgets/snack_utils.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/assistant_chat_host.dart';
import 'package:workout_app/widgets/instrument_metric_matrix.dart';
import 'package:workout_app/widgets/instrument_modal.dart';
import 'package:workout_app/widgets/instrument_refresh_indicator.dart';
import 'package:workout_app/widgets/instrument_surface.dart';
import 'package:workout_app/widgets/interface_maker_sheet.dart';
import 'package:workout_app/widgets/primary_app_bar.dart';
import 'package:workout_app/widgets/responsive_container.dart';

enum _SocialFeedFilter { all, withStats, liked }

final _socialFeedFilterProvider = StateProvider<_SocialFeedFilter>(
  (_) => _SocialFeedFilter.all,
);

/// Provides the currently authenticated Firebase UID (safe fallback to `null`
/// when Firebase is uninitialized in widget tests; overridable in tests).
final socialCurrentUserIdProvider = Provider<String?>((ref) {
  try {
    return FirebaseAuth.instance.currentUser?.uid;
  } catch (_) {
    return null;
  }
});

/// Initial feed loader kept backward-compatible with existing test overrides
/// (`socialFeedProvider.overrideWith((ref) async => {'posts': ..., 'authors': ...})`).
final socialFeedProvider = FutureProvider.autoDispose<Map<String, dynamic>>((
  ref,
) async {
  final svc = ref.watch(sl.socialServiceProvider);
  final page = await svc.getWorkoutFeedPage(limit: 20, expand: 'reactions');

  final authorIds = page.posts
      .map((p) => p['firebase_uid']?.toString() ?? p['author_id']?.toString())
      .whereType<String>()
      .where((id) => id.isNotEmpty)
      .toSet()
      .toList();

  final authors = await svc.getUsersByIds(authorIds);
  final authorsMap = <String, Map<String, dynamic>>{
    for (final a in authors) a['user_id'].toString(): a,
  };

  Set<String> followingIds = const {};
  try {
    followingIds = await svc.getMySubscriptions();
  } catch (_) {
    // Best-effort: subscription loading errors must not break the feed.
  }

  return <String, dynamic>{
    'posts': page.posts,
    'authors': authorsMap,
    'cursor': page.cursor,
    'hasMore': page.hasMore,
    'followingIds': followingIds.toList(),
  };
});

class SocialFeedState {
  static const Object _sentinel = Object();

  final List<Map<String, dynamic>> posts;
  final Map<String, Map<String, dynamic>> authors;
  final Set<String> followingIds;
  final String? nextCursor;
  final bool hasMore;
  final bool isLoadingMore;
  final Set<String> likingPostIds;
  final Set<String> togglingFollowUserIds;

  const SocialFeedState({
    required this.posts,
    required this.authors,
    this.followingIds = const {},
    this.nextCursor,
    this.hasMore = false,
    this.isLoadingMore = false,
    this.likingPostIds = const {},
    this.togglingFollowUserIds = const {},
  });

  factory SocialFeedState.fromFeedMap(Map<String, dynamic> map) {
    final rawPosts = map['posts'] as List<dynamic>? ?? const [];
    final posts = rawPosts
        .whereType<Map>()
        .map((p) => Map<String, dynamic>.from(p))
        .toList();

    final rawAuthors = map['authors'] as Map? ?? const {};
    final authors = <String, Map<String, dynamic>>{};
    rawAuthors.forEach((key, value) {
      if (value is Map) {
        authors[key.toString()] = Map<String, dynamic>.from(value);
      }
    });

    final rawFollowing = map['followingIds'];
    final followingIds = <String>{};
    if (rawFollowing is Iterable) {
      for (final item in rawFollowing) {
        final id = item?.toString();
        if (id != null && id.isNotEmpty) {
          followingIds.add(id);
        }
      }
    }

    final rawCursor = map['cursor']?.toString();
    final nextCursor = (rawCursor != null && rawCursor.isNotEmpty)
        ? rawCursor
        : null;
    final hasMore = map['hasMore'] == true || map['has_more'] == true;

    return SocialFeedState(
      posts: posts,
      authors: authors,
      followingIds: followingIds,
      nextCursor: nextCursor,
      hasMore: hasMore,
    );
  }

  SocialFeedState copyWith({
    List<Map<String, dynamic>>? posts,
    Map<String, Map<String, dynamic>>? authors,
    Set<String>? followingIds,
    Object? nextCursor = _sentinel,
    bool? hasMore,
    bool? isLoadingMore,
    Set<String>? likingPostIds,
    Set<String>? togglingFollowUserIds,
  }) {
    return SocialFeedState(
      posts: posts ?? this.posts,
      authors: authors ?? this.authors,
      followingIds: followingIds ?? this.followingIds,
      nextCursor: identical(nextCursor, _sentinel)
          ? this.nextCursor
          : nextCursor as String?,
      hasMore: hasMore ?? this.hasMore,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      likingPostIds: likingPostIds ?? this.likingPostIds,
      togglingFollowUserIds:
          togglingFollowUserIds ?? this.togglingFollowUserIds,
    );
  }
}

class SocialFeedNotifier extends StateNotifier<AsyncValue<SocialFeedState>> {
  final Ref _ref;

  SocialFeedNotifier(this._ref, AsyncValue<Map<String, dynamic>> initialFeed)
    : super(initialFeed.whenData(SocialFeedState.fromFeedMap));

  Future<void> refresh() async {
    final data = await _ref.refresh(socialFeedProvider.future);
    if (!mounted) return;
    state = AsyncValue.data(SocialFeedState.fromFeedMap(data));
  }

  Future<void> loadMore() async {
    final current = state.valueOrNull;
    if (current == null ||
        !current.hasMore ||
        current.isLoadingMore ||
        current.nextCursor == null ||
        current.nextCursor!.isEmpty) {
      return;
    }

    state = AsyncValue.data(current.copyWith(isLoadingMore: true));
    final svc = _ref.read(sl.socialServiceProvider);

    try {
      final page = await svc.getWorkoutFeedPage(
        limit: 20,
        cursor: current.nextCursor,
        expand: 'reactions',
      );
      if (!mounted) return;

      final latest = state.valueOrNull ?? current;
      final existingIds = latest.posts
          .map((p) => p['id']?.toString())
          .whereType<String>()
          .toSet();
      final newPosts = page.posts.where((p) {
        final id = p['id']?.toString();
        return id == null || !existingIds.contains(id);
      }).toList();

      final missingAuthorIds = newPosts
          .map((p) => p['firebase_uid']?.toString() ?? p['author_id']?.toString())
          .whereType<String>()
          .where((id) => id.isNotEmpty && !latest.authors.containsKey(id))
          .toSet()
          .toList();

      final mergedAuthors = Map<String, Map<String, dynamic>>.from(
        latest.authors,
      );
      if (missingAuthorIds.isNotEmpty) {
        try {
          final fetched = await svc.getUsersByIds(missingAuthorIds);
          for (final a in fetched) {
            final uid = a['user_id']?.toString();
            if (uid != null && uid.isNotEmpty) {
              mergedAuthors[uid] = a;
            }
          }
        } catch (_) {
          // Best-effort author hydration for paginated posts.
        }
      }

      if (!mounted) return;
      final latestAfterAuthors = state.valueOrNull ?? latest;
      state = AsyncValue.data(
        latestAfterAuthors.copyWith(
          posts: [...latestAfterAuthors.posts, ...newPosts],
          authors: mergedAuthors,
          nextCursor: page.cursor,
          hasMore: page.hasMore,
          isLoadingMore: false,
        ),
      );
    } catch (_) {
      if (mounted) {
        final latest = state.valueOrNull;
        if (latest != null) {
          state = AsyncValue.data(latest.copyWith(isLoadingMore: false));
        }
      }
      rethrow;
    }
  }

  Future<void> toggleLike(String postId) async {
    final current = state.valueOrNull;
    if (current == null || current.likingPostIds.contains(postId)) return;

    final postIndex = current.posts.indexWhere(
      (p) => p['id']?.toString() == postId,
    );
    if (postIndex == -1) return;

    final originalPost = Map<String, dynamic>.from(current.posts[postIndex]);
    final optimisticPost = _withToggledLike(originalPost);
    final optimisticPosts = List<Map<String, dynamic>>.from(current.posts)
      ..[postIndex] = optimisticPost;

    state = AsyncValue.data(
      current.copyWith(
        posts: optimisticPosts,
        likingPostIds: {...current.likingPostIds, postId},
      ),
    );

    final svc = _ref.read(sl.socialServiceProvider);
    try {
      await svc.toggleReaction(postId: postId, reactionType: 'like');
      if (!mounted) return;
      final latest = state.valueOrNull;
      if (latest != null) {
        final nextLiking = Set<String>.from(latest.likingPostIds)
          ..remove(postId);
        state = AsyncValue.data(latest.copyWith(likingPostIds: nextLiking));
      }
    } catch (_) {
      if (mounted) {
        final latest = state.valueOrNull;
        if (latest != null) {
          final revertPosts = List<Map<String, dynamic>>.from(latest.posts);
          final idx = revertPosts.indexWhere(
            (p) => p['id']?.toString() == postId,
          );
          if (idx != -1) {
            revertPosts[idx] = originalPost;
          }
          final nextLiking = Set<String>.from(latest.likingPostIds)
            ..remove(postId);
          state = AsyncValue.data(
            latest.copyWith(posts: revertPosts, likingPostIds: nextLiking),
          );
        }
      }
      rethrow;
    }
  }

  Future<void> toggleFollow(
    String targetUserId, {
    String? secondaryAuthorId,
  }) async {
    final current = state.valueOrNull;
    if (current == null ||
        current.togglingFollowUserIds.contains(targetUserId)) {
      return;
    }

    final hadTarget = current.followingIds.contains(targetUserId);
    final hadSecondary =
        secondaryAuthorId != null &&
        current.followingIds.contains(secondaryAuthorId);
    final wasFollowing = hadTarget || hadSecondary;

    final optimisticFollowing = Set<String>.from(current.followingIds);
    if (wasFollowing) {
      optimisticFollowing.remove(targetUserId);
      if (secondaryAuthorId != null) {
        optimisticFollowing.remove(secondaryAuthorId);
      }
    } else {
      optimisticFollowing.add(targetUserId);
    }

    state = AsyncValue.data(
      current.copyWith(
        followingIds: optimisticFollowing,
        togglingFollowUserIds: {...current.togglingFollowUserIds, targetUserId},
      ),
    );

    final svc = _ref.read(sl.socialServiceProvider);
    try {
      if (wasFollowing) {
        await svc.unfollowUser(targetUserId);
      } else {
        await svc.followUser(targetUserId);
      }
      if (!mounted) return;
      final latest = state.valueOrNull;
      if (latest != null) {
        final nextToggling = Set<String>.from(latest.togglingFollowUserIds)
          ..remove(targetUserId);
        state = AsyncValue.data(
          latest.copyWith(togglingFollowUserIds: nextToggling),
        );
      }
    } catch (_) {
      if (mounted) {
        final latest = state.valueOrNull;
        if (latest != null) {
          final revertedFollowing = Set<String>.from(latest.followingIds);
          if (wasFollowing) {
            if (hadTarget) revertedFollowing.add(targetUserId);
            if (hadSecondary) {
              revertedFollowing.add(secondaryAuthorId);
            }
          } else {
            revertedFollowing.remove(targetUserId);
          }
          final nextToggling = Set<String>.from(latest.togglingFollowUserIds)
            ..remove(targetUserId);
          state = AsyncValue.data(
            latest.copyWith(
              followingIds: revertedFollowing,
              togglingFollowUserIds: nextToggling,
            ),
          );
        }
      }
      rethrow;
    }
  }

  Future<void> createPost({
    required String content,
    required String scope,
  }) async {
    final svc = _ref.read(sl.socialServiceProvider);
    final created = await svc.createWorkoutPost(content: content, scope: scope);
    if (!mounted) return;

    final current = state.valueOrNull;
    if (current == null) {
      _ref.invalidate(socialFeedProvider);
      return;
    }

    final currentUid = _ref.read(socialCurrentUserIdProvider);
    final postMap = Map<String, dynamic>.from(created);
    if ((postMap['firebase_uid'] == null ||
            postMap['firebase_uid'].toString().isEmpty) &&
        currentUid != null &&
        currentUid.isNotEmpty) {
      postMap['firebase_uid'] = currentUid;
    }
    postMap.putIfAbsent('reactions', () => <Map<String, dynamic>>[]);

    final newId = postMap['id']?.toString();
    final updatedPosts = <Map<String, dynamic>>[
      postMap,
      ...current.posts.where((p) => p['id']?.toString() != newId),
    ];
    state = AsyncValue.data(current.copyWith(posts: updatedPosts));
  }

  Future<void> editPost({
    required String postId,
    required String content,
    required String scope,
  }) async {
    final svc = _ref.read(sl.socialServiceProvider);
    final updated = await svc.updatePost(
      postId: postId,
      content: content,
      scope: scope,
    );
    if (!mounted) return;

    final current = state.valueOrNull;
    if (current == null) return;

    final updatedPosts = current.posts.map((p) {
      if (p['id']?.toString() != postId) return p;
      return <String, dynamic>{
        ...p,
        ...updated,
        'content': updated['content'] ?? content,
        'scope': updated['scope'] ?? scope,
      };
    }).toList();

    state = AsyncValue.data(current.copyWith(posts: updatedPosts));
  }

  Future<void> deletePost(String postId) async {
    final svc = _ref.read(sl.socialServiceProvider);
    await svc.deletePost(postId: postId);
    if (!mounted) return;

    final current = state.valueOrNull;
    if (current == null) return;

    final remaining = current.posts
        .where((p) => p['id']?.toString() != postId)
        .toList();
    state = AsyncValue.data(current.copyWith(posts: remaining));
  }

  static Map<String, dynamic> _withToggledLike(Map<String, dynamic> post) {
    final rawReactions = post['reactions'] as List<dynamic>? ?? const [];
    final nextReactions = <Map<String, dynamic>>[];
    bool foundLike = false;

    for (final r in rawReactions) {
      if (r is Map) {
        final copy = Map<String, dynamic>.from(r);
        if (copy['type'] == 'like') {
          foundLike = true;
          final wasLiked = copy['user_reacted'] == true;
          final prevCount = (copy['count'] as num?)?.toInt() ?? 0;
          final nextCount = wasLiked
              ? (prevCount > 0 ? prevCount - 1 : 0)
              : prevCount + 1;
          copy['user_reacted'] = !wasLiked;
          copy['count'] = nextCount;
        }
        nextReactions.add(copy);
      }
    }

    if (!foundLike) {
      nextReactions.add(<String, dynamic>{
        'type': 'like',
        'count': 1,
        'user_reacted': true,
      });
    }

    return <String, dynamic>{...post, 'reactions': nextReactions};
  }
}

final socialFeedControllerProvider = StateNotifierProvider.autoDispose<
  SocialFeedNotifier,
  AsyncValue<SocialFeedState>
>((ref) {
  final initialFeed = ref.watch(socialFeedProvider);
  return SocialFeedNotifier(ref, initialFeed);
});

class SocialFeedScreen extends ConsumerWidget {
  const SocialFeedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncFeed = ref.watch(socialFeedControllerProvider);
    final activeFilter = ref.watch(_socialFeedFilterProvider);
    final currentUserId = ref.watch(socialCurrentUserIdProvider);
    final env = ref.watch(activeTrainingEnvironmentProvider(null));
    final instrument = InstrumentTheme.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dims = UiDimensions.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final hairline =
        (isDark ? instrument.hairlineBorder : scheme.outlineVariant).withValues(
          alpha: 0.65,
        );

    return AssistantChatHost(
      builder: (context, openChat) {
        final l10n = AppLocalizations.of(context);
        return AmbientScaffoldShell(
          environment: env,
          appBar: PrimaryAppBar(
            title: l10n.workoutFeedTitle,
            onTitleTap: openChat,
            actions: [
              IconButton(
                key: const ValueKey('social_inbox_button'),
                icon: const Icon(Icons.forum_outlined),
                tooltip: 'Messages',
                onPressed: () =>
                    Navigator.of(context).pushNamed(RouteNames.messagesInbox),
              ),
              IconButton(
                key: const ValueKey('social_my_coaches_button'),
                icon: const Icon(Icons.school_outlined),
                tooltip: l10n.myCoachesTitle,
                onPressed: () =>
                    Navigator.of(context).pushNamed(RouteNames.myCoaches),
              ),
            ],
          ),
          body: asyncFeed.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => Center(
              child: Padding(
                padding: EdgeInsets.all(dims.pagePadding),
                child: Text(
                  l10n.genericError('$error'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            data: (feedState) {
              final filteredPosts = feedState.posts.where((post) {
                if (activeFilter == _SocialFeedFilter.withStats) {
                  final attachments = post['attachments'];
                  return attachments is List &&
                      attachments.whereType<Map>().any(
                        (att) => att['type'] == 'workout_stats',
                      );
                }
                if (activeFilter == _SocialFeedFilter.liked) {
                  final reactions = post['reactions'] as List<dynamic>? ?? [];
                  return reactions.any(
                    (r) =>
                        r is Map &&
                        r['type'] == 'like' &&
                        (r['user_reacted'] == true),
                  );
                }
                return true;
              }).toList();

              final contentCount =
                  filteredPosts.isEmpty ? 1 : filteredPosts.length;
              final itemCount = 1 + contentCount + (feedState.hasMore ? 1 : 0);

              return InstrumentRefreshIndicator(
                onRefresh: () =>
                    ref.read(socialFeedControllerProvider.notifier).refresh(),
                child: ResponsiveContainer(
                  maxWidth: Breakpoints.maxContentWidthNarrow,
                  child: ListView.builder(
                    physics: InstrumentRefreshIndicator.scrollPhysics,
                    padding: EdgeInsets.fromLTRB(
                      0,
                      AmbientScaffoldShell.topContentInset(context),
                      0,
                      AmbientScaffoldShell.bottomContentInset(context),
                    ),
                    itemCount: itemCount,
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: CanvasPillStrip(
                            padding: EdgeInsets.symmetric(
                              horizontal: dims.pagePadding,
                            ),
                            items: [
                              CanvasPillItem(
                                key: const ValueKey('feed_all'),
                                label: l10n.allPostsLabel,
                                selected:
                                    activeFilter == _SocialFeedFilter.all,
                                onTap: () =>
                                    ref
                                            .read(
                                              _socialFeedFilterProvider
                                                  .notifier,
                                            )
                                            .state =
                                        _SocialFeedFilter.all,
                              ),
                              CanvasPillItem(
                                key: const ValueKey('feed_stats'),
                                label: l10n.withStatsLabel,
                                icon: Icons.bar_chart_rounded,
                                selected:
                                    activeFilter ==
                                    _SocialFeedFilter.withStats,
                                accentColor: instrument.workingAura,
                                onTap: () =>
                                    ref
                                            .read(
                                              _socialFeedFilterProvider
                                                  .notifier,
                                            )
                                            .state =
                                        _SocialFeedFilter.withStats,
                              ),
                              CanvasPillItem(
                                key: const ValueKey('feed_liked'),
                                label: l10n.likedLabel,
                                icon: Icons.favorite_outline,
                                selected:
                                    activeFilter == _SocialFeedFilter.liked,
                                accentColor: instrument.peakEffortColor,
                                onTap: () =>
                                    ref
                                            .read(
                                              _socialFeedFilterProvider
                                                  .notifier,
                                            )
                                            .state =
                                        _SocialFeedFilter.liked,
                              ),
                            ],
                          ),
                        );
                      }

                      if (filteredPosts.isEmpty && index == 1) {
                        return Padding(
                          padding: EdgeInsets.all(dims.pagePadding * 2),
                          child: Center(
                            child: Text(
                              l10n.socialNoPostsYet,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        );
                      }

                      final postIndex = index - 1;
                      if (filteredPosts.isNotEmpty &&
                          postIndex < filteredPosts.length) {
                        final post = filteredPosts[postIndex];
                        return Padding(
                          padding: EdgeInsets.fromLTRB(
                            dims.pagePadding,
                            0,
                            dims.pagePadding,
                            12,
                          ),
                          child: _SocialPostModule(
                            post: post,
                            authors: feedState.authors,
                            followingIds: feedState.followingIds,
                            likingPostIds: feedState.likingPostIds,
                            togglingFollowUserIds:
                                feedState.togglingFollowUserIds,
                            currentUserId: currentUserId,
                            hairline: hairline,
                          ),
                        );
                      }

                      return Padding(
                        padding: EdgeInsets.fromLTRB(
                          dims.pagePadding,
                          4,
                          dims.pagePadding,
                          16,
                        ),
                        child: InstrumentActionButton(
                          key: const ValueKey('social_load_more_button'),
                          label: l10n.socialLoadMore,
                          icon: Icons.expand_more,
                          variant: InstrumentActionVariant.secondary,
                          expanded: true,
                          loading: feedState.isLoadingMore,
                          onPressed: feedState.isLoadingMore
                              ? null
                              : () async {
                                  try {
                                    await ref
                                        .read(
                                          socialFeedControllerProvider
                                              .notifier,
                                        )
                                        .loadMore();
                                  } catch (e) {
                                    if (context.mounted) {
                                      showAppSnackBar(
                                        context,
                                        l10n.socialErrorLoadingMore(
                                          e.toString(),
                                        ),
                                        isError: true,
                                      );
                                    }
                                  }
                                },
                        ),
                      );
                    },
                  ),
                ),
              );
            },
          ),
          bottomNavigationBar: Container(
            decoration: BoxDecoration(
              color: isDark
                  ? InstrumentPalette.obsidianDock.withValues(alpha: 0.94)
                  : scheme.surface.withValues(alpha: 0.96),
              border: Border(top: BorderSide(color: hairline, width: 1.0)),
            ),
            child: SafeArea(
              top: false,
              child: ResponsiveContainer(
                maxWidth: Breakpoints.maxContentWidthNarrow,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    dims.pagePadding,
                    10,
                    dims.pagePadding,
                    10,
                  ),
                  child: InstrumentActionButton(
                    label: l10n.createPostLabel,
                    icon: Icons.add,
                    variant: InstrumentActionVariant.primary,
                    expanded: true,
                    onPressed: () => _showCreatePostDialog(context, ref),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _showCreatePostDialog(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    showDialog<void>(
      context: context,
      barrierColor: Theme.of(context).colorScheme.scrim.withValues(
        alpha: Theme.of(context).brightness == Brightness.dark ? 0.68 : 0.44,
      ),
      builder: (dialogCtx) => _PostComposerDialog(
        eyebrow: l10n.socialFeedEyebrow,
        title: l10n.createPostLabel,
        submitLabel: l10n.postLabel,
        initialContent: '',
        initialScope: 'public',
        onSubmit: (content, scope) => ref
            .read(socialFeedControllerProvider.notifier)
            .createPost(content: content, scope: scope),
        errorPrefix: l10n.socialErrorCreatingPost,
        hostContext: context,
      ),
    );
  }
}

class _SocialPostModule extends ConsumerWidget {
  final Map<String, dynamic> post;
  final Map<String, Map<String, dynamic>> authors;
  final Set<String> followingIds;
  final Set<String> likingPostIds;
  final Set<String> togglingFollowUserIds;
  final String? currentUserId;
  final Color hairline;

  const _SocialPostModule({
    required this.post,
    required this.authors,
    required this.followingIds,
    required this.likingPostIds,
    required this.togglingFollowUserIds,
    required this.currentUserId,
    required this.hairline,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);
    final dims = UiDimensions.of(context);

    final postId = post['id']?.toString() ?? '';
    final rawFirebaseUid = post['firebase_uid']?.toString();
    final rawAuthorId = post['author_id']?.toString();
    final authorId = (rawFirebaseUid != null && rawFirebaseUid.isNotEmpty)
        ? rawFirebaseUid
        : (rawAuthorId != null && rawAuthorId.isNotEmpty ? rawAuthorId : null);

    final author =
        (authorId != null ? authors[authorId] : null) ??
        (rawAuthorId != null ? authors[rawAuthorId] : null);
    final authorName = author?['display_name']?.toString() ?? 'Unknown';
    final authorPhoto = author?['photo_url']?.toString();
    final content = post['content']?.toString() ?? '';
    final createdAt = post['created_at']?.toString();
    final createdDate = createdAt == null ? null : DateTime.tryParse(createdAt);
    final displayDate = createdDate == null
        ? (createdAt ?? '')
        : DateFormat('dd.MM.yyyy HH:mm').format(createdDate.toLocal());

    final isOwnPost =
        currentUserId != null &&
        currentUserId!.isNotEmpty &&
        (currentUserId == rawFirebaseUid || currentUserId == rawAuthorId);
    final isFollowing =
        (authorId != null && followingIds.contains(authorId)) ||
        (rawAuthorId != null && followingIds.contains(rawAuthorId));
    final isTogglingFollow =
        authorId != null && togglingFollowUserIds.contains(authorId);
    final isLiking = likingPostIds.contains(postId);

    final reactions = post['reactions'] as List<dynamic>? ?? const [];
    final likeReaction = reactions.whereType<Map>().firstWhere(
      (r) => r['type'] == 'like',
      orElse: () => const {'count': 0, 'user_reacted': false},
    );
    final likeCount = (likeReaction['count'] as num?)?.toInt() ?? 0;
    final userReacted = likeReaction['user_reacted'] == true;

    final stats = (post['attachments'] is List)
        ? (post['attachments'] as List).whereType<Map>().firstWhere(
            (att) => att['type'] == 'workout_stats',
            orElse: () => const {},
          )
        : const {};

    final statEntries = stats.entries
        .where((e) => e.key.toString() != 'type')
        .toList();

    return InstrumentSurface(
      tier: GlassTier.card,
      borderRadius: BorderRadius.circular(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              dims.cardPadding,
              10,
              dims.cardPadding - 4,
              10,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      key: ValueKey('post_author_$postId'),
                      borderRadius: BorderRadius.circular(12),
                      onTap: authorId == null
                          ? null
                          : () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => PublicUserProfileScreen(
                                    userId: authorId,
                                    initialName: authorName,
                                  ),
                                ),
                              );
                            },
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 18,
                              backgroundColor: instrument.workingAura
                                  .withValues(alpha: 0.16),
                              backgroundImage: authorPhoto != null
                                  ? NetworkImage(authorPhoto)
                                  : null,
                              child: authorPhoto == null
                                  ? Icon(
                                      Icons.person,
                                      color: instrument.workingAura,
                                      size: 18,
                                    )
                                  : null,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    authorName,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    displayDate,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: InstrumentTheme.tabular(
                                      (theme.textTheme.bodySmall ??
                                              const TextStyle())
                                          .copyWith(
                                            color: scheme.onSurfaceVariant,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                if (isOwnPost) ...[
                  IconButton(
                    key: ValueKey('post_edit_$postId'),
                    icon: Icon(
                      Icons.edit_outlined,
                      size: 20,
                      color: scheme.onSurfaceVariant,
                    ),
                    tooltip: l10n.edit,
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    onPressed: () => _showEditPostDialog(context, ref),
                  ),
                  IconButton(
                    key: ValueKey('post_delete_$postId'),
                    icon: Icon(
                      Icons.delete_outline,
                      size: 20,
                      color: instrument.peakEffortColor,
                    ),
                    tooltip: l10n.delete,
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    onPressed: () => _showDeletePostDialog(context, ref),
                  ),
                ] else if (authorId != null)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 132),
                    child: InstrumentSelectablePill(
                      key: ValueKey('post_follow_$postId'),
                      label: isFollowing
                          ? l10n.socialFollowingLabel
                          : l10n.socialFollowLabel,
                      selected: isFollowing,
                      bordered: false,
                      accentColor: instrument.workingAura,
                      onTap: isTogglingFollow
                          ? null
                          : () async {
                              try {
                                await ref
                                    .read(socialFeedControllerProvider.notifier)
                                    .toggleFollow(
                                      authorId,
                                      secondaryAuthorId: rawAuthorId,
                                    );
                              } catch (e) {
                                if (context.mounted) {
                                  showAppSnackBar(
                                    context,
                                    l10n.socialErrorUpdatingSubscription(
                                      e.toString(),
                                    ),
                                    isError: true,
                                  );
                                }
                              }
                            },
                    ),
                  ),
              ],
            ),
          ),
          Container(height: 1, color: hairline),
          Padding(
            padding: EdgeInsets.all(dims.cardPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  content,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurface,
                    height: 1.4,
                  ),
                ),
                if (statEntries.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  InstrumentMetricMatrix(
                    cells: statEntries
                        .take(4)
                        .toList()
                        .asMap()
                        .entries
                        .map(
                          (entry) => InstrumentMetricCellData(
                            slot: MetricSlot.values[
                              entry.key % MetricSlot.values.length
                            ],
                            label: entry.value.key.toString().toUpperCase(),
                            value: '${entry.value.value}',
                            valueColor: instrument.workingAura,
                          ),
                        )
                        .toList(),
                  ),
                ],
              ],
            ),
          ),
          Container(height: 1, color: hairline),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: dims.cardPadding,
              vertical: 6,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.socialWorkoutLogEyebrow,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: InstrumentTheme.microLabel(context),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  key: ValueKey('post_comments_$postId'),
                  icon: Icon(
                    Icons.chat_bubble_outline,
                    size: 20,
                    color: scheme.onSurfaceVariant,
                  ),
                  tooltip: l10n.socialCommentsLabel,
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: () => _openCommentsSheet(context, postId),
                ),
                Text(
                  '$likeCount',
                  key: ValueKey('post_like_count_$postId'),
                  style: InstrumentTheme.tabular(
                    (theme.textTheme.labelLarge ?? const TextStyle()).copyWith(
                      fontWeight: FontWeight.w700,
                      color: userReacted
                          ? instrument.peakEffortColor
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                IconButton(
                  key: ValueKey('post_like_$postId'),
                  icon: Icon(
                    userReacted ? Icons.favorite : Icons.favorite_border,
                    color: userReacted
                        ? instrument.peakEffortColor
                        : scheme.onSurfaceVariant,
                  ),
                  tooltip: l10n.likeLabel,
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: isLiking
                      ? null
                      : () async {
                          final nextLiked = !userReacted;
                          InstrumentHaptics.instance.socialLikeToggled(
                            liked: nextLiked,
                          );
                          try {
                            await ref
                                .read(socialFeedControllerProvider.notifier)
                                .toggleLike(postId);
                          } catch (e) {
                            if (context.mounted) {
                              showAppSnackBar(
                                context,
                                l10n.socialErrorUpdatingReaction(e.toString()),
                                isError: true,
                              );
                            }
                          }
                        },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _openCommentsSheet(BuildContext context, String postId) {
    final l10n = AppLocalizations.of(context);
    showInstrumentBottomSheet<void>(
      context: context,
      eyebrow: l10n.socialFeedEyebrow,
      title: l10n.socialCommentsLabel,
      heightFactor: 0.72,
      builder: (_) => _CommentsSheet(postId: postId, initialAuthors: authors),
    );
  }

  void _showEditPostDialog(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final postId = post['id']?.toString() ?? '';
    String initialScope = post['scope']?.toString() ?? 'public';
    if (initialScope != 'public' &&
        initialScope != 'followers' &&
        initialScope != 'private') {
      initialScope = 'public';
    }

    showDialog<void>(
      context: context,
      barrierColor: Theme.of(context).colorScheme.scrim.withValues(
        alpha: Theme.of(context).brightness == Brightness.dark ? 0.68 : 0.44,
      ),
      builder: (dialogCtx) => _PostComposerDialog(
        eyebrow: l10n.socialFeedEyebrow,
        title: l10n.socialEditPostTitle,
        submitLabel: l10n.save,
        contentFieldKey: const ValueKey('edit_post_content_field'),
        submitButtonKey: const ValueKey('edit_post_save_button'),
        initialContent: post['content']?.toString() ?? '',
        initialScope: initialScope,
        onSubmit: (content, scope) => ref
            .read(socialFeedControllerProvider.notifier)
            .editPost(postId: postId, content: content, scope: scope),
        errorPrefix: l10n.socialErrorUpdatingPost,
        hostContext: context,
      ),
    );
  }

  void _showDeletePostDialog(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final instrument = InstrumentTheme.of(context);
    final postId = post['id']?.toString() ?? '';

    showInstrumentDialog<void>(
      context: context,
      eyebrow: l10n.socialFeedEyebrow,
      title: l10n.socialDeletePostTitle,
      accentColor: instrument.peakEffortColor,
      message: l10n.socialDeletePostConfirm,
      actionsBuilder: (dialogCtx) => [
        InstrumentActionButton(
          label: l10n.cancel,
          variant: InstrumentActionVariant.secondary,
          onPressed: () => Navigator.of(dialogCtx).pop(),
        ),
        InstrumentActionButton(
          key: const ValueKey('delete_post_confirm_button'),
          label: l10n.delete,
          variant: InstrumentActionVariant.destructive,
          onPressed: () async {
            try {
              await ref
                  .read(socialFeedControllerProvider.notifier)
                  .deletePost(postId);
              InstrumentHaptics.instance.itemDeleted();
              if (dialogCtx.mounted) {
                Navigator.of(dialogCtx).pop();
              }
            } catch (e) {
              if (context.mounted) {
                showAppSnackBar(
                  context,
                  l10n.socialErrorDeletingPost(e.toString()),
                  isError: true,
                );
              }
            }
          },
        ),
      ],
    );
  }
}

class _PostComposerDialog extends StatefulWidget {
  final String eyebrow;
  final String title;
  final String submitLabel;
  final String initialContent;
  final String initialScope;
  final Key? contentFieldKey;
  final Key? submitButtonKey;
  final Future<void> Function(String content, String scope) onSubmit;
  final String errorPrefix;
  final BuildContext hostContext;

  const _PostComposerDialog({
    required this.eyebrow,
    required this.title,
    required this.submitLabel,
    required this.initialContent,
    required this.initialScope,
    required this.onSubmit,
    required this.errorPrefix,
    required this.hostContext,
    this.contentFieldKey,
    this.submitButtonKey,
  });

  @override
  State<_PostComposerDialog> createState() => _PostComposerDialogState();
}

class _PostComposerDialogState extends State<_PostComposerDialog> {
  late final TextEditingController _controller;
  late String _selectedScope;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialContent);
    _selectedScope = widget.initialScope;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _handleSubmit() async {
    final content = _controller.text.trim();
    if (content.isEmpty || _submitting) return;

    setState(() => _submitting = true);
    try {
      await widget.onSubmit(content, _selectedScope);
      if (mounted) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _submitting = false);
      }
      if (widget.hostContext.mounted) {
        showAppSnackBar(
          widget.hostContext,
          '${widget.errorPrefix}: $e',
          isError: true,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return InstrumentDialog(
      eyebrow: widget.eyebrow,
      title: widget.title,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: widget.contentFieldKey,
            controller: _controller,
            maxLines: 5,
            decoration: InstrumentTheme.inputDecoration(
              context,
              hintText: l10n.socialComposerHint,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            l10n.visibilityUpperLabel,
            style: InstrumentTheme.microLabel(context),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              InstrumentSelectablePill(
                label: l10n.visibilityPublic,
                selected: _selectedScope == 'public',
                bordered: false,
                onTap: () => setState(() => _selectedScope = 'public'),
              ),
              InstrumentSelectablePill(
                label: l10n.visibilityFollowers,
                selected: _selectedScope == 'followers',
                bordered: false,
                onTap: () => setState(() => _selectedScope = 'followers'),
              ),
              InstrumentSelectablePill(
                label: l10n.visibilityPrivate,
                selected: _selectedScope == 'private',
                bordered: false,
                onTap: () => setState(() => _selectedScope = 'private'),
              ),
            ],
          ),
        ],
      ),
      actions: [
        InstrumentActionButton(
          label: l10n.cancel,
          variant: InstrumentActionVariant.secondary,
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
        ),
        InstrumentActionButton(
          key: widget.submitButtonKey,
          label: widget.submitLabel,
          variant: InstrumentActionVariant.primary,
          loading: _submitting,
          onPressed: _submitting ? null : _handleSubmit,
        ),
      ],
    );
  }
}

class _CommentsSheet extends ConsumerStatefulWidget {
  final String postId;
  final Map<String, Map<String, dynamic>> initialAuthors;

  const _CommentsSheet({required this.postId, required this.initialAuthors});

  @override
  ConsumerState<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends ConsumerState<_CommentsSheet> {
  final TextEditingController _commentController = TextEditingController();
  late Map<String, Map<String, dynamic>> _authors;
  List<Map<String, dynamic>> _comments = [];
  bool _loading = true;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _authors = Map<String, Map<String, dynamic>>.from(widget.initialAuthors);
    _loadComments();
  }

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _loadComments() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final svc = ref.read(sl.socialServiceProvider);
    try {
      final fetched = await svc.getPostComments(postId: widget.postId);
      final missingIds = fetched
          .map(
            (c) => c['firebase_uid']?.toString() ?? c['author_id']?.toString(),
          )
          .whereType<String>()
          .where((id) => id.isNotEmpty && !_authors.containsKey(id))
          .toSet()
          .toList();

      if (missingIds.isNotEmpty) {
        try {
          final users = await svc.getUsersByIds(missingIds);
          for (final u in users) {
            final uid = u['user_id']?.toString();
            if (uid != null && uid.isNotEmpty) {
              _authors[uid] = u;
            }
          }
        } catch (_) {
          // Best-effort author hydration for comments.
        }
      }

      if (!mounted) return;
      setState(() {
        _comments = fetched;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _submitComment() async {
    final text = _commentController.text.trim();
    if (text.isEmpty || _submitting) return;

    setState(() => _submitting = true);
    final svc = ref.read(sl.socialServiceProvider);
    try {
      final created = await svc.addComment(
        postId: widget.postId,
        content: text,
      );
      if (!mounted) return;
      InstrumentHaptics.instance.messageSent();
      _commentController.clear();
      setState(() {
        _comments = [..._comments, created];
        _submitting = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      showAppSnackBar(
        context,
        AppLocalizations.of(context).socialErrorAddingComment(e.toString()),
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final hairline =
        (isDark ? instrument.hairlineBorder : scheme.outlineVariant).withValues(
          alpha: 0.65,
        );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 12),
                        InstrumentActionButton(
                          label: AppLocalizations.of(context).retry,
                          variant: InstrumentActionVariant.secondary,
                          onPressed: _loadComments,
                        ),
                      ],
                    ),
                  ),
                )
              : _comments.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      l10n.socialNoCommentsYet,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  itemCount: _comments.length,
                  separatorBuilder: (_, __) => Container(
                    height: 1,
                    margin: const EdgeInsets.symmetric(vertical: 10),
                    color: hairline,
                  ),
                  itemBuilder: (context, index) {
                    final comment = _comments[index];
                    final authorKey =
                        comment['firebase_uid']?.toString() ??
                        comment['author_id']?.toString();
                    final author = authorKey != null
                        ? _authors[authorKey]
                        : null;
                    final authorName =
                        comment['author_name']?.toString() ??
                        author?['display_name']?.toString() ??
                        l10n.socialAthleteFallback;
                    final createdAt = comment['created_at']?.toString();
                    final parsedDate = createdAt == null
                        ? null
                        : DateTime.tryParse(createdAt);
                    final displayDate = parsedDate == null
                        ? (createdAt ?? '')
                        : DateFormat(
                            'dd.MM.yyyy HH:mm',
                          ).format(parsedDate.toLocal());

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                authorName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelLarge?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              displayDate,
                              style: InstrumentTheme.tabular(
                                (theme.textTheme.bodySmall ?? const TextStyle())
                                    .copyWith(color: scheme.onSurfaceVariant),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          comment['content']?.toString() ?? '',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurface,
                            height: 1.35,
                          ),
                        ),
                      ],
                    );
                  },
                ),
        ),
        Container(height: 1, color: hairline),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 10, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('comment_input_field'),
                  controller: _commentController,
                  minLines: 1,
                  maxLines: 3,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _submitComment(),
                  decoration: InstrumentTheme.inputDecoration(
                    context,
                    hintText: l10n.socialAddCommentHint,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                key: const ValueKey('comment_submit_button'),
                icon: _submitting
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: instrument.workingAura,
                        ),
                      )
                    : Icon(Icons.send_rounded, color: instrument.workingAura),
                tooltip: l10n.socialSendCommentTooltip,
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: _submitting ? null : _submitComment,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
