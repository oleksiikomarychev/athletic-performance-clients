import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'dart:math' as math;
import 'package:intl/intl.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/config/constants/theme_constants.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/config/theme/ui_dimensions.dart';
import 'package:workout_app/models/plan_analytics.dart';
import 'package:workout_app/models/workout_session.dart';
import 'package:workout_app/models/user_profile.dart';
import 'package:workout_app/providers/providers.dart';
import 'package:workout_app/screens/subscriptions/paywall_screen.dart';
import 'package:workout_app/services/api_client.dart' show SwrSnapshot;
import 'package:workout_app/services/base_api_service.dart';
import 'package:workout_app/services/instrument_haptics.dart';
import 'package:workout_app/services/service_locator.dart' as sl;
import 'package:workout_app/services/subscriptions_service.dart';
import 'package:workout_app/services/user_analytics_service.dart';
import 'package:workout_app/screens/all_users_screen.dart';
import 'package:workout_app/screens/analytics_screen.dart';
import 'package:workout_app/screens/exercise_list_screen.dart';
import 'package:workout_app/screens/nutrition_plan_active.dart';
import 'package:workout_app/screens/nutrition_plans_list.dart';
import 'package:workout_app/screens/session_history_screen.dart';
import 'package:workout_app/screens/session_log_screen.dart';
import 'package:workout_app/screens/user_max_screen.dart';
import 'package:workout_app/config/constants/route_names.dart';
import 'dart:typed_data';
import 'package:workout_app/providers/interface_maker_provider.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/floating_header_bar.dart';
import 'package:workout_app/widgets/instrument_metric_matrix.dart';
import 'package:workout_app/widgets/instrument_modal.dart';
import 'package:workout_app/widgets/instrument_refresh_indicator.dart';
import 'package:workout_app/widgets/instrument_surface.dart';
import 'package:workout_app/widgets/parallax_depth_child.dart';
import 'package:workout_app/widgets/assistant_chat_host.dart';
import 'package:workout_app/widgets/offline_snapshot_pill.dart';
import 'package:workout_app/widgets/plan_analytics_chart.dart';
import 'package:workout_app/models/user_stats.dart' show DayActivity;
import 'package:workout_app/widgets/activity_heatmap.dart';
export 'package:workout_app/models/user_stats.dart' show DayActivity;
import 'package:workout_app/providers/profile_screen_sections_provider.dart';

const int kActivityWeeks = 48;
const int kProfileAnalyticsDays = 3650;
const int kProfileAnalyticsDaysDefault = 365;

final avatarPromptProvider = StateProvider<String>((ref) => '');
final avatarImageProvider = StateProvider<Uint8List?>((ref) => null);
final avatarLoadingProvider = StateProvider<bool>((ref) => false);

final _profileAnalyticsLayersProvider = StateProvider<List<String>>(
  (ref) => const [],
);

UserStats _parseUserStats(Map<String, dynamic> data) {
  final totalWorkouts = (data['total_workouts'] ?? 0) as int;
  final totalVolume = (data['total_volume'] ?? 0).toDouble();
  final activeDays = (data['active_days'] ?? 0) as int;
  final maxDayVolume = (data['max_day_volume'] ?? 0).toDouble();

  final activityRaw = data['activity_map'] as Map<String, dynamic>? ?? const {};
  final activityMap = <DateTime, DayActivity>{};
  activityRaw.forEach((key, value) {
    if (value is Map) {
      try {
        final dt = DateTime.parse(key);
        final day = DateTime(dt.year, dt.month, dt.day);
        final sc = (value['session_count'] ?? 0) as int;
        final vol = (value['volume'] ?? 0).toDouble();
        activityMap[day] = DayActivity(sessionCount: sc, volume: vol);
      } catch (_) {}
    }
  });
  final sessionsRaw = data['completed_sessions'] as List<dynamic>? ?? const [];
  final completedSessions = <WorkoutSession>[];
  for (final item in sessionsRaw) {
    if (item is Map<String, dynamic>) {
      try {
        completedSessions.add(WorkoutSession.fromJson(item));
      } catch (_) {}
    }
  }

  return UserStats(
    totalWorkouts: totalWorkouts,
    totalVolume: totalVolume,
    activeDays: activeDays,
    activityMap: activityMap,
    completedSessions: completedSessions.take(20).toList(),
    maxDayVolume: maxDayVolume,
  );
}

final profileWorkoutHistoryAnalyticsSWRMetaProvider =
    StreamProvider<SwrSnapshot<PlanAnalyticsResponse?>>((ref) {
      final analytics = ref.watch(sl.analyticsServiceProvider);
      final layers = ref.watch(_profileAnalyticsLayersProvider);
      final sectionPrefs = ref.watch(profileScreenSectionsProvider);
      final days = sectionPrefs.workoutAnalyticsShowAllTime
          ? kProfileAnalyticsDays
          : kProfileAnalyticsDaysDefault;
      return analytics.getWorkoutHistoryAnalyticsSWRWithMeta(
        days: days,
        layers: layers,
        includeMeta: true,
        topLayersLimit: 50,
      );
    });

final profileWorkoutHistoryAnalyticsProvider =
    StreamProvider<PlanAnalyticsResponse?>((ref) async* {
      final metaAsync = ref.watch(profileWorkoutHistoryAnalyticsSWRMetaProvider);
      if (metaAsync.hasValue) {
        yield metaAsync.requireValue.data;
      } else if (metaAsync.hasError) {
        Error.throwWithStackTrace(
          metaAsync.error!,
          metaAsync.stackTrace ?? StackTrace.current,
        );
      } else {
        final snapshot = await ref.watch(
          profileWorkoutHistoryAnalyticsSWRMetaProvider.future,
        );
        yield snapshot.data;
      }
    });

final profileAggregatesSWRMetaProvider =
    StreamProvider<SwrSnapshot<UserStats>>((ref) {
      final analytics = ref.watch(sl.analyticsServiceProvider);
      return analytics
          .getProfileAggregatesSWRWithMeta(
            weeks: kActivityWeeks,
            limit: 20,
          )
          .map(
            (snap) => SwrSnapshot<UserStats>(
              data: _parseUserStats(snap.data),
              fromCache: snap.fromCache,
              isExpired: snap.isExpired,
              isOfflineFallback: snap.isOfflineFallback,
              savedAt: snap.savedAt,
              lastError: snap.lastError,
            ),
          );
    });

final profileAggregatesProvider = StreamProvider<UserStats>((ref) async* {
  final metaAsync = ref.watch(profileAggregatesSWRMetaProvider);
  if (metaAsync.hasValue) {
    yield metaAsync.requireValue.data;
  } else if (metaAsync.hasError) {
    Error.throwWithStackTrace(
      metaAsync.error!,
      metaAsync.stackTrace ?? StackTrace.current,
    );
  } else {
    final snapshot = await ref.watch(profileAggregatesSWRMetaProvider.future);
    yield snapshot.data;
  }
});

class UserStats {
  final int totalWorkouts;
  final double totalVolume;
  final int activeDays;
  final Map<DateTime, DayActivity> activityMap;
  final List<WorkoutSession> completedSessions;
  final double maxDayVolume;

  const UserStats({
    required this.totalWorkouts,
    required this.totalVolume,
    required this.activeDays,
    required this.activityMap,
    required this.completedSessions,
    required this.maxDayVolume,
  });

  factory UserStats.empty() => const UserStats(
    totalWorkouts: 0,
    totalVolume: 0,
    activeDays: 0,
    activityMap: {},
    completedSessions: [],
    maxDayVolume: 0,
  );
}

Future<Map<String, dynamic>> _buildProfileChatContext() async {
  final nowIso = DateTime.now().toUtc().toIso8601String();
  return <String, dynamic>{
    'v': 1,
    'app': 'WorkoutApp',
    'screen': 'user_profile',
    'role': 'athlete',
    'timestamp': nowIso,
    'entities': <String, dynamic>{},
  };
}

class UserProfileScreen extends ConsumerWidget {
  const UserProfileScreen({super.key});

  User? _currentAuthUser() {
    try {
      return FirebaseAuth.instance.currentUser;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final user = _currentAuthUser();
    final profileAsync = ref.watch(userProfileProvider);

    return AssistantChatHost(
      contextBuilder: _buildProfileChatContext,
      builder: (hostContext, openChat) {
        return AmbientScaffoldShell(
          extendBody: false,
          appBar: FloatingHeaderBar(
            title: l10n.accountTitle,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back),
              onPressed: () => Navigator.of(hostContext).maybePop(),
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.settings),
                onPressed: () =>
                    Navigator.of(hostContext).pushNamed(RouteNames.settings),
              ),
            ],
            onTitleTap: openChat,
            onProfileTap: null,
          ),
          body: InstrumentRefreshIndicator(
            edgeOffset: AmbientScaffoldShell.topContentInset(hostContext),
            onRefresh: () async {
              try {
                _invalidateAllProfileProviders(ref);
                await Future.wait([
                  ref.read(userProfileProvider.future),
                  ref.read(profileAggregatesProvider.future),
                  ref.read(completedSessionsProvider.future),
                  ref.read(profileWorkoutHistoryAnalyticsProvider.future),
                ]);
              } catch (e) {
                // RefreshIndicator will handle the error display
                rethrow;
              }
            },
            child: profileAsync.when(
              skipLoadingOnRefresh: true,
              skipLoadingOnReload: true,
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => _buildErrorState(context, ref, error),
              data: (profile) {
                return ref
                    .watch(profileAggregatesProvider)
                    .when(
                      skipLoadingOnRefresh: true,
                      skipLoadingOnReload: true,
                      loading: () =>
                          const Center(child: CircularProgressIndicator()),
                      error: (error, _) => _buildErrorState(context, ref, error),
                      data: (stats) => _buildContent(
                        hostContext,
                        ref,
                        stats,
                        user,
                        profile,
                      ),
                    );
              },
            ),
          ),
        );
      },
    );
  }

  Future<void> _showEditProfileDialog(
    BuildContext context,
    WidgetRef ref,
    User? user,
    UserProfile profile,
  ) async {
    final draft = await showGeneralDialog<_EditProfileDraft>(
      context: context,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Theme.of(context).colorScheme.scrim.withValues(
        alpha: Theme.of(context).brightness == Brightness.dark ? 0.68 : 0.44,
      ),
      transitionDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      pageBuilder: (ctx, _, _) => _EditProfileDialog(
        user: user,
        profile: profile,
      ),
      transitionBuilder: (ctx, animation, _, child) {
        if (MediaQuery.disableAnimationsOf(ctx)) return child;
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.95, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );

    if (draft == null) return;

    try {
      final svc = ref.read(sl.profileServiceProvider);
      await svc.updateProfile(
        displayName: draft.displayName,
        bio: draft.bio,
        bodyweightKg: draft.bodyweightKg,
        heightCm: draft.heightCm,
        age: draft.age,
        sex: draft.sex,
        trainingExperienceYears: draft.trainingExperienceYears,
        trainingExperienceLevel: draft.experienceLevel,
        primaryDefaultGoal: draft.primaryGoal,
        trainingEnvironment: draft.trainingEnvironment,
      );
      ref.invalidate(userProfileSWRMetaProvider);
      ref.invalidate(userProfileProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context).profileUpdated)),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${AppLocalizations.of(context).failedToUpdateProfile}: $e',
            ),
          ),
        );
      }
    }
  }

  void _invalidateAllProfileProviders(WidgetRef ref) {
    ref.invalidate(userProfileSWRMetaProvider);
    ref.invalidate(userProfileProvider);
    ref.invalidate(profileAggregatesSWRMetaProvider);
    ref.invalidate(profileAggregatesProvider);
    ref.invalidate(completedSessionsProviderFamily(null));
    ref.invalidate(completedSessionsProvider);
    ref.invalidate(profileWorkoutHistoryAnalyticsSWRMetaProvider);
    ref.invalidate(profileWorkoutHistoryAnalyticsProvider);
  }

  Widget _buildErrorState(BuildContext context, WidgetRef ref, Object error) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.error_outline, size: 48, color: AppColors.error),
          const SizedBox(height: 16),
          Text(AppLocalizations.of(context).loadErrorWithDetails(error.toString())),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: () {
              InstrumentHaptics.instance.pillTap();
              _invalidateAllProfileProviders(ref);
            },
            child: Text(AppLocalizations.of(context).retry),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    WidgetRef ref,
    UserStats stats,
    User? user,
    UserProfile profile,
  ) {
    final sectionPrefs = ref.watch(profileScreenSectionsProvider);
    final dimensions = UiDimensions.of(context);
    final profileMetaAsync = ref.watch(userProfileSWRMetaProvider);
    final aggMetaAsync = ref.watch(profileAggregatesSWRMetaProvider);
    final profileOffline = profileMetaAsync.valueOrNull?.isOfflineFallback == true;
    final aggOffline = aggMetaAsync.valueOrNull?.isOfflineFallback == true;
    final showOfflinePill = profileOffline || aggOffline;
    final offlineSavedAt = profileOffline
        ? profileMetaAsync.valueOrNull?.savedAt
        : aggMetaAsync.valueOrNull?.savedAt;
    final isOfflineRetrying =
        profileMetaAsync.isRefreshing || aggMetaAsync.isRefreshing;

    void openAvatarTool() {
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (ctx) {
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.only(
                left: 16,
                right: 16,
                top: 16,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
              ),
              child: const SingleChildScrollView(
                child: _AvatarGeneratorSheet(),
              ),
            ),
          );
        },
      );
    }

    Widget wrapSection(Widget child) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: dimensions.pagePadding),
            child: child,
          ),
        ),
      );
    }

    return CustomScrollView(
      physics: InstrumentRefreshIndicator.scrollPhysics,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.only(
            top: AmbientScaffoldShell.topContentInset(context, extra: 12),
            bottom: MediaQuery.paddingOf(context).bottom + 24,
          ),
          sliver: SliverList.list(
            children: [
              if (showOfflinePill) ...[
                wrapSection(
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OfflineSnapshotPill(
                      savedAt: offlineSavedAt,
                      busy: isOfflineRetrying,
                      onRetry: () {
                        InstrumentHaptics.instance.pillTap();
                        _invalidateAllProfileProviders(ref);
                      },
                    ),
                  ),
                ),
                SizedBox(height: dimensions.sectionGap),
              ],
              wrapSection(
                _ProfileHeroHeaderCard(
                  profile: profile,
                  stats: stats,
                  user: user,
                  onEditProfile: () =>
                      _showEditProfileDialog(context, ref, user, profile),
                  onAvatarTool: openAvatarTool,
                ),
              ),
              SizedBox(height: dimensions.sectionGap),
              wrapSection(_buildCoachingShortcutsCard(context)),
              SizedBox(height: dimensions.sectionGap),
              wrapSection(_buildTrainingHubCard(context)),
              if (sectionPrefs.showWorkoutAnalytics) ...[
                SizedBox(height: dimensions.sectionGap),
                wrapSection(const _UserHistoryAnalyticsSection()),
              ],
              SizedBox(height: dimensions.sectionGap),
              if (sectionPrefs.showActivityChart) ...[
                wrapSection(_buildActivitySection(context, stats)),
                SizedBox(height: dimensions.sectionGap),
              ],
              if (sectionPrefs.showWorkoutHistory) ...[
                wrapSection(_buildCompletedWorkouts(context, ref)),
                SizedBox(height: dimensions.sectionGap),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildHubRow(
    BuildContext context, {
    required Key key,
    required IconData icon,
    required Color iconColor,
    required String title,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return InkWell(
      key: key,
      onTap: () {
        InstrumentHaptics.instance.pillTap();
        onTap();
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 18, color: iconColor),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.chevron_right_rounded,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCoachingShortcutsCard(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final hairline =
        (isDark ? instrument.hairlineBorder : scheme.outlineVariant)
            .withValues(alpha: isDark ? 0.85 : 0.55);

    return InstrumentSurface(
      tier: GlassTier.card,
      width: double.infinity,
      accentColor: instrument.workingAura,
      borderRadius: BorderRadius.circular(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Text(
              l10n.coachDirectoryEyebrow,
              style: InstrumentTheme.microLabel(
                context,
                color: instrument.workingAura,
              ),
            ),
          ),
          Container(height: 1, color: hairline),
          _buildHubRow(
            context,
            key: const ValueKey('profile_my_coaches_row'),
            icon: Icons.school_outlined,
            iconColor: instrument.workingAura,
            title: l10n.myCoachesTitle,
            onTap: () => Navigator.of(context).pushNamed(RouteNames.myCoaches),
          ),
          Container(height: 1, color: hairline),
          _buildHubRow(
            context,
            key: const ValueKey('profile_all_users_row'),
            icon: Icons.people_outline_rounded,
            iconColor: instrument.successColor,
            title: l10n.allUsersTitle,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const AllUsersScreen()),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTrainingHubCard(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final hairline =
        (isDark ? instrument.hairlineBorder : scheme.outlineVariant)
            .withValues(alpha: isDark ? 0.85 : 0.55);

    void pushScreen(Widget screen) {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    }

    return InstrumentSurface(
      tier: GlassTier.card,
      width: double.infinity,
      accentColor: instrument.workingAura,
      borderRadius: BorderRadius.circular(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.profileTrainingHubEyebrow,
                  style: InstrumentTheme.microLabel(
                    context,
                    color: instrument.workingAura,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  l10n.profileToolsAndHistoryTitle,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          Container(height: 1, color: hairline),
          _buildHubRow(
            context,
            key: const ValueKey('profile_user_maxes_row'),
            icon: Icons.emoji_events_outlined,
            iconColor: instrument.moderateEffortColor,
            title: l10n.userMaxesTitle,
            onTap: () => pushScreen(const UserMaxScreen()),
          ),
          Container(height: 1, color: hairline),
          _buildHubRow(
            context,
            key: const ValueKey('profile_exercises_row'),
            icon: Icons.fitness_center_rounded,
            iconColor: instrument.workingAura,
            title: l10n.exerciseListTitle,
            onTap: () => pushScreen(const ExerciseListScreen()),
          ),
          Container(height: 1, color: hairline),
          _buildHubRow(
            context,
            key: const ValueKey('profile_session_history_row'),
            icon: Icons.history_rounded,
            iconColor: instrument.deloadAura,
            title: l10n.sessionHistoryTitle,
            onTap: () => pushScreen(const SessionHistoryScreen()),
          ),
          Container(height: 1, color: hairline),
          _buildHubRow(
            context,
            key: const ValueKey('profile_analytics_row'),
            icon: Icons.show_chart_rounded,
            iconColor: instrument.successColor,
            title: l10n.analyticsLabel,
            onTap: () => pushScreen(const AnalyticsScreen()),
          ),
          Container(height: 1, color: hairline),
          _buildHubRow(
            context,
            key: const ValueKey('profile_nutrition_diary_row'),
            icon: Icons.restaurant_menu_rounded,
            iconColor: scheme.primary,
            title: l10n.nutritionSessionsTitle,
            onTap: () => pushScreen(const NutritionPlansList()),
          ),
          Container(height: 1, color: hairline),
          _buildHubRow(
            context,
            key: const ValueKey('profile_nutrition_active_row'),
            icon: Icons.local_fire_department_outlined,
            iconColor: instrument.peakEffortColor,
            title: l10n.activeNutritionPlanTitle,
            onTap: () => pushScreen(const NutritionPlanActive()),
          ),
        ],
      ),
    );
  }

  Widget _buildActivitySection(BuildContext context, UserStats stats) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.activityTitle,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
            color: colors.onSurface,
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(
                l10n.profileLastWeeks(kActivityWeeks.toString()),
                style: InstrumentTheme.tabular(
                  TextStyle(
                    fontSize: 14,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              Text(
                l10n.profileMaxDayVolume(stats.maxDayVolume.toStringAsFixed(0)),
                style: InstrumentTheme.tabular(
                  TextStyle(
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        ActivityHeatmap(
          activityMap: stats.activityMap,
          maxVolume: stats.maxDayVolume,
          weeks: kActivityWeeks,
        ),
      ],
    );
  }

  Widget _buildCompletedWorkouts(BuildContext context, WidgetRef ref) {
    final sessionsAsync = ref.watch(completedSessionsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.calendar_today, color: AppColors.primary, size: 24),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                AppLocalizations.of(context).completedWorkoutsTitle,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        sessionsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => Text(
            AppLocalizations.of(context).listLoadErrorWithDetails(error.toString()),
          ),
          data: (sessions) => Column(
            children: sessions
                .map((s) => _buildWorkoutCard(context, s))
                .toList(),
          ),
        ),
      ],
    );
  }

  Widget _buildWorkoutCard(BuildContext context, WorkoutSession session) {
    final dateFormat = DateFormat('MMM dd');
    final workoutCode = 'WO${session.workoutId}';
    final colors = Theme.of(context).colorScheme;
    final instrument = InstrumentTheme.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InstrumentSurface(
        tier: GlassTier.card,
        padding: const EdgeInsets.all(16),
        borderRadius: const BorderRadius.all(Radius.circular(16)),
        onTap: () {
          InstrumentHaptics.instance.pillTap();
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => SessionLogScreen(session: session),
            ),
          );
        },
        child: Row(
          children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: colors.tertiaryContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    workoutCode,
                    style: InstrumentTheme.tabular(
                      TextStyle(
                        color: colors.onTertiaryContainer,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Text(
                  dateFormat.format(session.startedAt),
                  style: InstrumentTheme.tabular(
                    TextStyle(
                      fontSize: 14,
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const Spacer(),
                Icon(
                  Icons.check_circle,
                  color: instrument.successColor,
                  size: 22,
                ),
              ],
            ),
      ),
    );
  }
}

class _ProfileHeroHeaderCard extends StatelessWidget {
  final UserProfile profile;
  final UserStats stats;
  final User? user;
  final VoidCallback onEditProfile;
  final VoidCallback onAvatarTool;

  const _ProfileHeroHeaderCard({
    required this.profile,
    required this.stats,
    required this.user,
    required this.onEditProfile,
    required this.onAvatarTool,
  });

  static String _formatGroupedInt(double val) {
    final rounded = val.round();
    final str = rounded.abs().toString();
    final buf = StringBuffer();
    if (rounded < 0) buf.write('-');
    for (int i = 0; i < str.length; i++) {
      final revIdx = str.length - i;
      buf.write(str[i]);
      if (revIdx > 1 && revIdx % 3 == 1) {
        buf.write(' ');
      }
    }
    return buf.toString();
  }

  static String _formatCompactDecimal(double val) {
    return val % 1 == 0 ? val.toStringAsFixed(0) : val.toStringAsFixed(1);
  }

  List<String> _buildAthleteSpecs(AppLocalizations l10n) {
    final specs = <String>[];
    if (profile.bodyweightKg != null) {
      specs.add(l10n.unitKgValue(_formatCompactDecimal(profile.bodyweightKg!)));
    }
    switch (profile.trainingExperienceLevel) {
      case 'beginner':
        specs.add(l10n.experienceBeginner);
      case 'intermediate':
        specs.add(l10n.experienceIntermediate);
      case 'advanced':
        specs.add(l10n.experienceAdvanced);
    }
    switch (profile.primaryDefaultGoal) {
      case 'strength':
        specs.add(l10n.goalStrength);
      case 'hypertrophy':
        specs.add(l10n.goalHypertrophy);
      case 'fat_loss':
        specs.add(l10n.goalFatLoss);
      case 'general_fitness':
        specs.add(l10n.goalGeneralFitness);
    }
    switch (profile.trainingEnvironment) {
      case 'commercial_gym':
        specs.add(l10n.envCommercialGym);
      case 'home':
        specs.add(l10n.envHome);
      case 'garage':
        specs.add(l10n.envGarage);
    }
    return specs;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final hairline =
        (isDark ? instrument.hairlineBorder : scheme.outlineVariant)
            .withValues(alpha: isDark ? 0.85 : 0.55);

    final avatarUrl = user?.photoURL ?? profile.photoUrl;
    final displayName = (profile.displayName?.trim().isNotEmpty ?? false)
        ? profile.displayName!.trim()
        : (user?.displayName?.trim().isNotEmpty ?? false)
        ? user!.displayName!.trim()
        : 'User ${profile.userId}';
    final email = user?.email?.trim() ?? '';
    final memberYear = user?.metadata.creationTime != null
        ? DateFormat('yyyy').format(user!.metadata.creationTime!)
        : DateFormat('yyyy').format(
            profile.createdAt.year > 1970 ? profile.createdAt : DateTime.now(),
          );
    final bio = profile.bio?.trim() ?? '';
    final specs = _buildAthleteSpecs(l10n);

    final initial = displayName.isNotEmpty
        ? displayName.substring(0, 1).toUpperCase()
        : '?';

    final badgeCutout = isDark
        ? InstrumentPalette.obsidianCardLow
        : scheme.surface;
    final badgeSurface = isDark
        ? InstrumentPalette.obsidianSlotHigh
        : scheme.surfaceContainerHighest;

    Widget buildAvatar(double radius) {
      return Stack(
        clipBehavior: Clip.none,
        children: [
          GestureDetector(
            onTap: () {
              InstrumentHaptics.instance.chromeOrbTap();
              onAvatarTool();
            },
            child: CircleAvatar(
              radius: radius,
              backgroundColor: instrument.workingAura.withValues(alpha: 0.16),
              backgroundImage: avatarUrl != null && avatarUrl.isNotEmpty
                  ? NetworkImage(avatarUrl)
                  : null,
              onBackgroundImageError:
                  avatarUrl != null && avatarUrl.isNotEmpty ? (_, __) {} : null,
              child: avatarUrl == null || avatarUrl.isEmpty
                  ? Text(
                      initial,
                      style: TextStyle(
                        fontSize: radius * 0.68,
                        fontWeight: FontWeight.w700,
                        color: instrument.workingAura,
                      ),
                    )
                  : null,
            ),
          ),
          Positioned(
            right: -11,
            bottom: -11,
            child: Semantics(
              button: true,
              label: l10n.avatarTooltip,
              child: Tooltip(
                message: l10n.avatarTooltip,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    key: const ValueKey('profile_avatar_tool_button'),
                    customBorder: const CircleBorder(),
                    onTap: () {
                      InstrumentHaptics.instance.chromeOrbTap();
                      onAvatarTool();
                    },
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: Center(
                        child: Container(
                          width: 28,
                          height: 28,
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: badgeCutout,
                          ),
                          child: Container(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: badgeSurface,
                            ),
                            child: Icon(
                              Icons.auto_awesome,
                              size: 14,
                              color: instrument.workingAura,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    Widget buildEditButton() {
      return Semantics(
        button: true,
        label: l10n.editProfileButton,
        child: Tooltip(
          message: l10n.editProfileButton,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              key: const ValueKey('profile_edit_button'),
              customBorder: const CircleBorder(),
              onTap: () {
                InstrumentHaptics.instance.chromeOrbTap();
                onEditProfile();
              },
              child: SizedBox(
                width: 48,
                height: 48,
                child: Center(
                  child: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isDark
                          ? InstrumentPalette.obsidianSlotHigh.withValues(
                              alpha: 0.85,
                            )
                          : scheme.surfaceContainerHighest.withValues(
                              alpha: 0.72,
                            ),
                    ),
                    child: Icon(
                      Icons.edit_outlined,
                      size: 18,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    Widget buildIdentityText({bool centered = false}) {
      return Column(
        crossAxisAlignment: centered
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            displayName,
            textAlign: centered ? TextAlign.center : TextAlign.start,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
              letterSpacing: -0.35,
              height: 1.15,
              color: scheme.onSurface,
            ),
          ),
          if (email.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              email,
              textAlign: centered ? TextAlign.center : TextAlign.start,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 13,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: 4),
          Text(
            l10n.profileMemberSince(memberYear),
            textAlign: centered ? TextAlign.center : TextAlign.start,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: InstrumentTheme.tabular(
              InstrumentTheme.microLabel(
                context,
                color: scheme.onSurfaceVariant.withValues(alpha: 0.85),
              ).copyWith(fontSize: 10.5, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      );
    }

    return InstrumentSurface(
      tier: GlassTier.hero,
      width: double.infinity,
      accentColor: instrument.workingAura,
      borderRadius: BorderRadius.circular(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 10, 14),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final stackHeader =
                    constraints.maxWidth < 290 || textScale > 1.35;
                if (stackHeader) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ParallaxDepthChild(
                            depth: 1.0,
                            child: buildAvatar(30),
                          ),
                          const Spacer(),
                          ParallaxDepthChild(
                            depth: 0.7,
                            child: buildEditButton(),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: buildIdentityText(),
                      ),
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    ParallaxDepthChild(
                      depth: 1.0,
                      child: buildAvatar(34),
                    ),
                    const SizedBox(width: 16),
                    Expanded(child: buildIdentityText()),
                    const SizedBox(width: 4),
                    Align(
                      alignment: Alignment.topRight,
                      child: ParallaxDepthChild(
                        depth: 0.7,
                        child: buildEditButton(),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          if (bio.isNotEmpty || specs.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (bio.isNotEmpty)
                    Text(
                      bio,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                        height: 1.35,
                      ),
                    ),
                  if (bio.isNotEmpty && specs.isNotEmpty)
                    const SizedBox(height: 6),
                  if (specs.isNotEmpty)
                    Text(
                      specs.join(' · '),
                      style: InstrumentTheme.tabular(
                        (theme.textTheme.labelMedium ?? const TextStyle())
                            .copyWith(
                              color: instrument.workingAura.withValues(
                                alpha: isDark ? 0.92 : 0.95,
                              ),
                              fontWeight: FontWeight.w500,
                            ),
                      ),
                    ),
                ],
              ),
            ),
          Container(height: 1, color: hairline),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
            child: Text(
              l10n.profileTelemetryEyebrow,
              style: InstrumentTheme.microLabel(
                context,
                color: instrument.workingAura,
              ),
            ),
          ),
          InstrumentMetricMatrix(
            padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
            labelMaxLines: 2,
            valueFontSize: 19,
            alignValuesBottom: true,
            cells: [
              InstrumentMetricCellData(
                slot: MetricSlot.setsCount,
                label: l10n.statsTotalWorkouts.toUpperCase(),
                value: _formatGroupedInt(stats.totalWorkouts.toDouble()),
                valueColor: instrument.workingAura,
              ),
              InstrumentMetricCellData(
                slot: MetricSlot.tonnage,
                label: l10n.statsVolumeKg.toUpperCase(),
                value: _formatGroupedInt(stats.totalVolume),
              ),
              InstrumentMetricCellData(
                slot: MetricSlot.frequencyPerWeek,
                label: l10n.statsActiveDays.toUpperCase(),
                value: _formatGroupedInt(stats.activeDays.toDouble()),
                valueColor: instrument.successColor,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EditProfileDraft {
  final String? displayName;
  final String? bio;
  final double? bodyweightKg;
  final double? heightCm;
  final int? age;
  final String? sex;
  final double? trainingExperienceYears;
  final String? experienceLevel;
  final String? primaryGoal;
  final String? trainingEnvironment;

  const _EditProfileDraft({
    this.displayName,
    this.bio,
    this.bodyweightKg,
    this.heightCm,
    this.age,
    this.sex,
    this.trainingExperienceYears,
    this.experienceLevel,
    this.primaryGoal,
    this.trainingEnvironment,
  });
}

class _EditProfileDialog extends StatefulWidget {
  final User? user;
  final UserProfile profile;

  const _EditProfileDialog({
    required this.user,
    required this.profile,
  });

  @override
  State<_EditProfileDialog> createState() => _EditProfileDialogState();
}

class _EditProfileDialogState extends State<_EditProfileDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _bioController;
  late final TextEditingController _bodyweightController;
  late final TextEditingController _heightController;
  late final TextEditingController _ageController;
  late final TextEditingController _experienceYearsController;

  String? _sex;
  String? _experienceLevel;
  String? _primaryGoal;
  String? _trainingEnvironment;

  @override
  void initState() {
    super.initState();
    final p = widget.profile;
    _nameController = TextEditingController(
      text: p.displayName ?? widget.user?.displayName ?? '',
    );
    _bioController = TextEditingController(text: p.bio ?? '');
    _bodyweightController = TextEditingController(
      text: p.bodyweightKg != null ? p.bodyweightKg!.toStringAsFixed(1) : '',
    );
    _heightController = TextEditingController(
      text: p.heightCm != null ? p.heightCm!.toStringAsFixed(0) : '',
    );
    _ageController = TextEditingController(
      text: p.age != null ? p.age!.toString() : '',
    );
    _experienceYearsController = TextEditingController(
      text: p.trainingExperienceYears != null
          ? p.trainingExperienceYears!.toStringAsFixed(1)
          : '',
    );
    _sex = p.sex;
    _experienceLevel = p.trainingExperienceLevel;
    _primaryGoal = p.primaryDefaultGoal;
    _trainingEnvironment = p.trainingEnvironment;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _bioController.dispose();
    _bodyweightController.dispose();
    _heightController.dispose();
    _ageController.dispose();
    _experienceYearsController.dispose();
    super.dispose();
  }

  double? _parseDouble(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;
    return double.tryParse(trimmed.replaceAll(',', '.'));
  }

  int? _parseInt(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;
    return int.tryParse(trimmed);
  }

  void _submit() {
    final displayName = _nameController.text.trim();
    final bio = _bioController.text.trim();
    Navigator.of(context).pop(
      _EditProfileDraft(
        displayName: displayName.isEmpty ? null : displayName,
        bio: bio.isEmpty ? null : bio,
        bodyweightKg: _parseDouble(_bodyweightController.text),
        heightCm: _parseDouble(_heightController.text),
        age: _parseInt(_ageController.text),
        sex: _sex,
        trainingExperienceYears: _parseDouble(_experienceYearsController.text),
        experienceLevel: _experienceLevel,
        primaryGoal: _primaryGoal,
        trainingEnvironment: _trainingEnvironment,
      ),
    );
  }

  InputDecoration _fieldDecoration(BuildContext context, {String? hintText}) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final fillColor = isDark
        ? InstrumentPalette.obsidianSlotHigh.withValues(alpha: 0.72)
        : scheme.surfaceContainerHighest.withValues(alpha: 0.55);

    return InputDecoration(
      isDense: true,
      filled: true,
      fillColor: fillColor,
      hintText: hintText,
      hintStyle: theme.textTheme.bodyMedium?.copyWith(
        color: scheme.onSurfaceVariant.withValues(alpha: 0.65),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(
          color: instrument.workingAura.withValues(alpha: 0.85),
          width: 1.5,
        ),
      ),
    );
  }

  Widget _labeledField(
    BuildContext context, {
    required String label,
    required Widget child,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 6),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: InstrumentTheme.microLabel(context).copyWith(
              fontSize: 11,
              letterSpacing: 0.25,
            ),
          ),
        ),
        child,
      ],
    );
  }

  Widget _responsivePair({
    required bool stack,
    required Widget left,
    required Widget right,
  }) {
    if (stack) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          left,
          const SizedBox(height: 12),
          right,
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: left),
        const SizedBox(width: 12),
        Expanded(child: right),
      ],
    );
  }

  Widget _buildDropdown({
    required BuildContext context,
    required String label,
    required String? value,
    required List<DropdownMenuItem<String>> items,
    required ValueChanged<String?> onChanged,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final validValue =
        items.any((item) => item.value == value) ? value : null;

    return _labeledField(
      context,
      label: label,
      child: DropdownButtonFormField<String>(
        initialValue: validValue,
        isExpanded: true,
        dropdownColor: isDark
            ? InstrumentPalette.obsidianCardMid
            : scheme.surface,
        icon: Icon(
          Icons.keyboard_arrow_down_rounded,
          size: 20,
          color: scheme.onSurfaceVariant,
        ),
        borderRadius: BorderRadius.circular(14),
        style: theme.textTheme.bodyMedium?.copyWith(
          color: scheme.onSurface,
          fontWeight: FontWeight.w500,
        ),
        decoration: _fieldDecoration(context),
        items: items,
        onChanged: onChanged,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final hairline =
        (isDark ? instrument.hairlineBorder : scheme.outlineVariant)
            .withValues(alpha: isDark ? 0.85 : 0.55);
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final textStyle = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurface,
      fontWeight: FontWeight.w500,
    );
    final numericStyle = InstrumentTheme.tabular(
      textStyle ?? TextStyle(color: scheme.onSurface, fontWeight: FontWeight.w500),
    );

    return InstrumentDialog(
      eyebrow: l10n.profileEyebrow,
      title: l10n.editProfileTitle,
      accentColor: instrument.workingAura,
      content: LayoutBuilder(
        builder: (context, constraints) {
          final stackPairs = constraints.maxWidth < 290 || textScale > 1.35;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _labeledField(
                context,
                label: l10n.displayName,
                child: TextField(
                  controller: _nameController,
                  textInputAction: TextInputAction.next,
                  style: textStyle,
                  decoration: _fieldDecoration(context),
                ),
              ),
              const SizedBox(height: 12),
              _labeledField(
                context,
                label: l10n.bio,
                child: TextField(
                  controller: _bioController,
                  minLines: 2,
                  maxLines: 4,
                  style: textStyle?.copyWith(
                    fontWeight: FontWeight.w500,
                    height: 1.35,
                  ),
                  decoration: _fieldDecoration(context),
                ),
              ),
              const SizedBox(height: 16),
              Container(height: 1, color: hairline),
              const SizedBox(height: 14),
              _responsivePair(
                stack: stackPairs,
                left: _labeledField(
                  context,
                  label: l10n.bodyweightKg,
                  child: TextField(
                    controller: _bodyweightController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    style: numericStyle,
                    decoration: _fieldDecoration(context),
                  ),
                ),
                right: _labeledField(
                  context,
                  label: l10n.heightCm,
                  child: TextField(
                    controller: _heightController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: false,
                    ),
                    style: numericStyle,
                    decoration: _fieldDecoration(context),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _responsivePair(
                stack: stackPairs,
                left: _labeledField(
                  context,
                  label: l10n.age,
                  child: TextField(
                    controller: _ageController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: false,
                    ),
                    style: numericStyle,
                    decoration: _fieldDecoration(context),
                  ),
                ),
                right: _labeledField(
                  context,
                  label: l10n.trainingYears,
                  child: TextField(
                    controller: _experienceYearsController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    style: numericStyle,
                    decoration: _fieldDecoration(context),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Container(height: 1, color: hairline),
              const SizedBox(height: 14),
              _responsivePair(
                stack: stackPairs,
                left: _buildDropdown(
                  context: context,
                  label: l10n.sexLabel,
                  value: _sex,
                  items: [
                    DropdownMenuItem(value: 'male', child: Text(l10n.sexMale)),
                    DropdownMenuItem(
                      value: 'female',
                      child: Text(l10n.sexFemale),
                    ),
                  ],
                  onChanged: (value) => setState(() => _sex = value),
                ),
                right: _buildDropdown(
                  context: context,
                  label: l10n.experienceLevelLabel,
                  value: _experienceLevel,
                  items: [
                    DropdownMenuItem(
                      value: 'beginner',
                      child: Text(l10n.experienceBeginner),
                    ),
                    DropdownMenuItem(
                      value: 'intermediate',
                      child: Text(l10n.experienceIntermediate),
                    ),
                    DropdownMenuItem(
                      value: 'advanced',
                      child: Text(l10n.experienceAdvanced),
                    ),
                  ],
                  onChanged: (value) =>
                      setState(() => _experienceLevel = value),
                ),
              ),
              const SizedBox(height: 12),
              _buildDropdown(
                context: context,
                label: l10n.primaryGoalLabel,
                value: _primaryGoal,
                items: [
                  DropdownMenuItem(
                    value: 'strength',
                    child: Text(l10n.goalStrength),
                  ),
                  DropdownMenuItem(
                    value: 'hypertrophy',
                    child: Text(l10n.goalHypertrophy),
                  ),
                  DropdownMenuItem(
                    value: 'fat_loss',
                    child: Text(l10n.goalFatLoss),
                  ),
                  DropdownMenuItem(
                    value: 'general_fitness',
                    child: Text(l10n.goalGeneralFitness),
                  ),
                ],
                onChanged: (value) => setState(() => _primaryGoal = value),
              ),
              const SizedBox(height: 12),
              _buildDropdown(
                context: context,
                label: l10n.trainingEnvironmentLabel,
                value: _trainingEnvironment,
                items: [
                  DropdownMenuItem(
                    value: 'commercial_gym',
                    child: Text(l10n.envCommercialGym),
                  ),
                  DropdownMenuItem(value: 'home', child: Text(l10n.envHome)),
                  DropdownMenuItem(
                    value: 'garage',
                    child: Text(l10n.envGarage),
                  ),
                ],
                onChanged: (value) =>
                    setState(() => _trainingEnvironment = value),
              ),
            ],
          );
        },
      ),
      actions: [
        InstrumentActionButton(
          label: l10n.cancel,
          variant: InstrumentActionVariant.secondary,
          onPressed: () => Navigator.of(context).pop(),
        ),
        InstrumentActionButton(
          label: l10n.save,
          accentColor: instrument.workingAura,
          onPressed: _submit,
        ),
      ],
    );
  }
}

class _ProfileAnalyticsSeriesConfig {
  final int id;
  final String metric;
  final Set<int> exerciseIds;
  final Set<String> muscles;

  const _ProfileAnalyticsSeriesConfig({
    required this.id,
    required this.metric,
    this.exerciseIds = const <int>{},
    this.muscles = const <String>{},
  });

  bool get isAll => exerciseIds.isEmpty && muscles.isEmpty;
}

class _UserHistoryAnalyticsSection extends ConsumerStatefulWidget {
  const _UserHistoryAnalyticsSection();

  @override
  ConsumerState<_UserHistoryAnalyticsSection> createState() =>
      _UserHistoryAnalyticsSectionState();
}

class _UserHistoryAnalyticsSectionState
    extends ConsumerState<_UserHistoryAnalyticsSection> {
  final List<String> _metrics = const [
    'sets_count',
    'volume_sum',
    'reps_per_set_avg',
    'kilograms_avg',
    'tonnage_sum',
    'one_rm_est_avg',
    'intensity_avg',
    'effort_avg',
  ];

  final List<_ProfileAnalyticsSeriesConfig> _seriesConfigs =
      <_ProfileAnalyticsSeriesConfig>[];
  int _nextSeriesId = 1;
  Map<int, String> _fallbackExerciseLabels = const <int, String>{};
  bool _hasLoadedFallbackExercises = false;

  Future<void> _ensureFallbackExercisesLoaded(
    Map<String, dynamic>? meta,
  ) async {
    final metaLabels = meta?['exercise_labels'];
    final hasMetaExercises = metaLabels is Map && metaLabels.isNotEmpty;
    if (hasMetaExercises || _hasLoadedFallbackExercises) return;
    _hasLoadedFallbackExercises = true;
    try {
      final explicitIds = <int>{};
      final metaIds = meta?['exercise_ids'] ?? meta?['available_exercise_ids'];
      if (metaIds is Iterable) {
        for (final raw in metaIds) {
          if (raw is int) {
            explicitIds.add(raw);
          } else if (raw is String) {
            final parsed = int.tryParse(raw);
            if (parsed != null) explicitIds.add(parsed);
          }
        }
      }
      for (final series in _seriesConfigs) {
        explicitIds.addAll(series.exerciseIds);
      }

      final exSvc = ref.read(sl.exerciseServiceProvider);
      final defs = explicitIds.isNotEmpty
          ? await exSvc.getExercisesByIds(explicitIds.toList())
          : await exSvc.getExerciseDefinitions(
              catalogTiers: const ['core'],
              limit: 500,
            );
      if (!mounted) return;
      final map = <int, String>{};
      for (final def in defs) {
        final id = def.id;
        final name = def.name.trim();
        if (id != null && name.isNotEmpty) {
          map[id] = name;
        }
      }
      if (map.isNotEmpty) {
        setState(() {
          _fallbackExerciseLabels = map;
        });
      }
    } catch (_) {
      _hasLoadedFallbackExercises = false;
    }
  }

  void _ensureDefaultSeries() {
    if (_seriesConfigs.isNotEmpty) return;
    _seriesConfigs.add(
      _ProfileAnalyticsSeriesConfig(id: _nextSeriesId, metric: 'effort_avg'),
    );
    _nextSeriesId += 1;
  }

  String _seriesMetricKey(int id) => 'series:$id';

  bool _isAvgMetric(String m) =>
      m == 'effort_avg' ||
      m == 'intensity_avg' ||
      m == 'reps_per_set_avg' ||
      m == 'kilograms_avg' ||
      m == 'one_rm_est_avg';

  List<String> _requestedLayersForSeries() {
    final out = <String>[];
    final seen = <String>{};
    for (final s in _seriesConfigs) {
      for (final id in s.exerciseIds) {
        final k = 'exercise:$id';
        if (seen.add(k)) out.add(k);
      }
      for (final m in s.muscles) {
        final k = 'muscle:$m';
        if (seen.add(k)) out.add(k);
      }
    }
    return out;
  }

  void _syncAnalyticsLayers() {
    final layers = _requestedLayersForSeries();
    ref.read(_profileAnalyticsLayersProvider.notifier).state =
        List.unmodifiable(layers);
    ref.invalidate(profileWorkoutHistoryAnalyticsSWRMetaProvider);
    ref.invalidate(profileWorkoutHistoryAnalyticsProvider);
  }

  String _metricLabel(String m) {
    final l10n = AppLocalizations.of(context);
    switch (m) {
      case 'sets_count':
        return l10n.coachAthletePlanMetricSets;
      case 'volume_sum':
        return l10n.chartMetricRepsTotal;
      case 'reps_per_set_avg':
        return l10n.chartMetricRepsPerSetAvg;
      case 'kilograms_avg':
        return l10n.chartMetricKgAvg;
      case 'tonnage_sum':
        return l10n.chartMetricTonnage;
      case 'one_rm_est_avg':
        return l10n.chartMetricE1rm;
      case 'intensity_avg':
        return l10n.coachAthletePlanMetricIntensity;
      case 'effort_avg':
        return l10n.coachAthletePlanMetricEffort;
      default:
        return m;
    }
  }

  List<int> _availableExerciseIdsFromMeta(Map<String, dynamic>? meta) {
    final ids = <int>{};
    final labels = meta?['exercise_labels'];
    if (labels is Map) {
      for (final k in labels.keys) {
        if (k is int) {
          ids.add(k);
        } else if (k is String) {
          final id = int.tryParse(k);
          if (id != null) ids.add(id);
        }
      }
    }
    if (ids.isEmpty && _fallbackExerciseLabels.isNotEmpty) {
      ids.addAll(_fallbackExerciseLabels.keys);
    }
    final out = ids.toList()
      ..sort(
        (a, b) => _layerKeyLabel('exercise:$a', meta).toLowerCase().compareTo(
          _layerKeyLabel('exercise:$b', meta).toLowerCase(),
        ),
      );
    return out;
  }

  List<String> _availableMusclesFromMeta(Map<String, dynamic>? meta) {
    final names = <String>{};
    final direct = meta?['available_muscles'];
    if (direct is List) {
      for (final m in direct) {
        final s = m?.toString().trim();
        if (s != null && s.isNotEmpty) names.add(s);
      }
    }
    final out = names.toList()..sort();
    return out;
  }

  String _layerKeyLabel(String layerKey, Map<String, dynamic>? meta) {
    final idx = layerKey.indexOf(':');
    if (idx <= 0 || idx >= layerKey.length - 1) {
      return layerKey;
    }
    final kind = layerKey.substring(0, idx);
    final raw = layerKey.substring(idx + 1);

    String titleCase(String s) {
      final cleaned = s.replaceAll('_', ' ').trim();
      final parts = cleaned.split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
      return parts
          .map((p) => p.isEmpty ? p : '${p[0].toUpperCase()}${p.substring(1)}')
          .join(' ');
    }

    if (kind == 'exercise') {
      final labels = meta?['exercise_labels'];
      final id = int.tryParse(raw);
      if (labels is Map) {
        final byString = labels[raw];
        if (byString is String && byString.trim().isNotEmpty) {
          return byString.trim();
        }
        if (id != null) {
          final byInt = labels[id];
          if (byInt is String && byInt.trim().isNotEmpty) {
            return byInt.trim();
          }
        }
      }
      if (id != null) {
        final fallback = _fallbackExerciseLabels[id];
        if (fallback != null && fallback.trim().isNotEmpty) {
          return fallback.trim();
        }
      }
      return 'Exercise #$raw';
    }

    if (kind == 'muscle') {
      return 'Muscle: ${titleCase(raw)}';
    }

    if (kind == 'muscle_group') {
      return 'Group: ${titleCase(raw)}';
    }

    return '${titleCase(kind)}: ${titleCase(raw)}';
  }

  String _seriesLabel(
    _ProfileAnalyticsSeriesConfig s,
    Map<String, dynamic>? meta,
  ) {
    final metricLabel = _metricLabel(s.metric);
    if (s.isAll) {
      return AppLocalizations.of(context).profileAllMetric(metricLabel);
    }

    final parts = <String>[];
    if (s.exerciseIds.isNotEmpty) {
      if (s.exerciseIds.length == 1) {
        parts.add(_layerKeyLabel('exercise:${s.exerciseIds.first}', meta));
      } else {
        parts.add('${s.exerciseIds.length} exercises');
      }
    }
    if (s.muscles.isNotEmpty) {
      if (s.muscles.length == 1) {
        parts.add(_layerKeyLabel('muscle:${s.muscles.first}', meta));
      } else {
        parts.add('${s.muscles.length} muscles');
      }
    }
    return '${parts.join(' + ')} · $metricLabel';
  }

  double _computeSeriesPointValue(
    _ProfileAnalyticsSeriesConfig s,
    Map<String, double> values,
  ) {
    if (s.isAll) {
      return values[s.metric] ?? 0.0;
    }

    final layerIds = <String>[];
    for (final id in s.exerciseIds) {
      layerIds.add('exercise:$id');
    }
    for (final m in s.muscles) {
      layerIds.add('muscle:$m');
    }
    if (layerIds.isEmpty) return values[s.metric] ?? 0.0;

    if (_isAvgMetric(s.metric)) {
      double wSum = 0.0;
      double vSum = 0.0;
      for (final layerId in layerIds) {
        final v = values['layer:$layerId:${s.metric}'];
        if (v == null || v == 0.0) continue;
        final wRaw = values['layer:$layerId:sets_count'];
        final w = (wRaw != null && wRaw > 0) ? wRaw : 1.0;
        vSum += v * w;
        wSum += w;
      }
      return wSum > 0 ? (vSum / wSum) : 0.0;
    }

    double total = 0.0;
    for (final layerId in layerIds) {
      total += values['layer:$layerId:${s.metric}'] ?? 0.0;
    }
    return total;
  }

  List<PlanAnalyticsPoint> _mapAnalyticsResponse(PlanAnalyticsResponse? resp) {
    if (resp == null) return const [];
    final items = List.of(resp.items);
    items.sort((a, b) {
      final ad = a.date?.toLocal();
      final bd = b.date?.toLocal();
      if (ad != null && bd != null) {
        final cmp = ad.compareTo(bd);
        if (cmp != 0) return cmp;
      }
      final ao = a.orderIndex ?? 1 << 30;
      final bo = b.orderIndex ?? 1 << 30;
      if (ao != bo) return ao.compareTo(bo);
      return a.workoutId.compareTo(b.workoutId);
    });
    int order = 0;
    return items
        .map((item) {
          final label = item.date != null
              ? DateFormat('MMM d').format(item.date!.toLocal())
              : (item.orderIndex != null
                    ? 'Day ${item.orderIndex}'
                    : '#${order + 1}');
          return PlanAnalyticsPoint(
            order: order++,
            label: label,
            values: item.metrics,
            actualValues: null,
          );
        })
        .toList(growable: false);
  }

  Future<void> _openSeriesEditor(
    PlanAnalyticsResponse? resp, {
    _ProfileAnalyticsSeriesConfig? initial,
  }) async {
    final meta = resp?.meta is Map<String, dynamic>
        ? (resp!.meta as Map<String, dynamic>)
        : null;
    await _ensureFallbackExercisesLoaded(meta);
    if (!mounted) return;
    final initialMetric = initial?.metric ?? 'volume_sum';
    final initialExerciseIds = Set<int>.from(
      initial?.exerciseIds ?? const <int>{},
    );
    final initialMuscles = Set<String>.from(
      initial?.muscles ?? const <String>{},
    );

    final allExerciseIds = _availableExerciseIdsFromMeta(meta);
    final allMuscles = _availableMusclesFromMeta(meta);
    var exerciseQuery = '';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        var metric = initialMetric;
        final selectedExerciseIds = initialExerciseIds;
        final selectedMuscles = initialMuscles;

        return StatefulBuilder(
          builder: (ctx2, setStateDialog) {
            final trimmedQuery = exerciseQuery.trim().toLowerCase();
            final filteredExerciseIds = trimmedQuery.isEmpty
                ? allExerciseIds
                : allExerciseIds
                      .where(
                        (id) => _layerKeyLabel(
                          'exercise:$id',
                          meta,
                        ).toLowerCase().contains(trimmedQuery),
                      )
                      .toList(growable: false);

            Widget buildMultiSelect<T>({
              required String title,
              required List<T> options,
              required Set<T> selected,
              required String Function(T) labelOf,
              Widget? header,
            }) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 10),
                  Text(
                    title,
                    style: TextStyle(fontWeight: FontWeight.w500),
                  ),
                  if (header != null) ...[
                    const SizedBox(height: 6),
                    header,
                  ],
                  const SizedBox(height: 6),
                  if (options.isEmpty)
                    Text(
                      AppLocalizations.of(ctx2).noOptions,
                      style: TextStyle(color: Theme.of(ctx2).colorScheme.onSurfaceVariant),
                    )
                  else
                    SizedBox(
                      height: 220,
                      child: ListView(
                        children: options.map((o) {
                          final checked = selected.contains(o);
                          return CheckboxListTile(
                            dense: true,
                            value: checked,
                            title: Text(labelOf(o)),
                            onChanged: (v) {
                              if (v == null) return;
                              setStateDialog(() {
                                if (v) {
                                  selected.add(o);
                                } else {
                                  selected.remove(o);
                                }
                              });
                            },
                          );
                        }).toList(),
                      ),
                    ),
                ],
              );
            }

            return Padding(
              padding: EdgeInsets.only(
                left: 16,
                right: 16,
                top: 6,
                bottom: 16 + MediaQuery.of(ctx2).viewInsets.bottom,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      initial == null
                          ? AppLocalizations.of(ctx2).profileAddSeriesTitle
                          : AppLocalizations.of(ctx2).profileEditSeriesTitle,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: metric,
                      decoration: InputDecoration(
                        labelText: AppLocalizations.of(ctx2).yAxisLabel,
                      ),
                      items: _metrics
                          .map(
                            (m) => DropdownMenuItem<String>(
                              value: m,
                              child: Text(_metricLabel(m)),
                            ),
                          )
                          .toList(growable: false),
                      onChanged: (v) {
                        if (v == null) return;
                        setStateDialog(() => metric = v);
                      },
                    ),
                    buildMultiSelect<int>(
                      title: AppLocalizations.of(ctx2).planDetailExercisesTitle,
                      options: filteredExerciseIds,
                      selected: selectedExerciseIds,
                      labelOf: (id) => _layerKeyLabel('exercise:$id', meta),
                      header: allExerciseIds.length > 6
                          ? TextField(
                              decoration: InputDecoration(
                                isDense: true,
                                prefixIcon: const Icon(Icons.search, size: 18),
                                hintText: AppLocalizations.of(
                                  ctx2,
                                ).exerciseSearchLabel,
                              ),
                              onChanged: (v) =>
                                  setStateDialog(() => exerciseQuery = v),
                            )
                          : null,
                    ),
                    buildMultiSelect<String>(
                      title: AppLocalizations.of(ctx2).musclesTitle,
                      options: allMuscles,
                      selected: selectedMuscles,
                      labelOf: (m) => _layerKeyLabel('muscle:$m', meta),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextButton(
                            onPressed: () {
                              InstrumentHaptics.instance.modalAction(
                                destructive: false,
                                primary: false,
                              );
                              Navigator.of(ctx2).pop();
                            },
                            child: Text(AppLocalizations.of(ctx2).cancel),
                          ),
                        ),
                        Expanded(
                          child: FilledButton(
                            onPressed: () {
                              InstrumentHaptics.instance.modalAction(
                                destructive: false,
                                primary: true,
                              );
                              final normalized = _ProfileAnalyticsSeriesConfig(
                                id: initial?.id ?? _nextSeriesId,
                                metric: metric,
                                exerciseIds: Set<int>.from(selectedExerciseIds),
                                muscles: Set<String>.from(selectedMuscles),
                              );

                              setState(() {
                                if (initial == null) {
                                  _seriesConfigs.add(normalized);
                                  _nextSeriesId += 1;
                                } else {
                                  final idx = _seriesConfigs.indexWhere(
                                    (e) => e.id == initial.id,
                                  );
                                  if (idx >= 0) {
                                    _seriesConfigs[idx] = normalized;
                                  }
                                }
                              });

                              _syncAnalyticsLayers();
                              Navigator.of(ctx2).pop();
                            },
                            child: Text(AppLocalizations.of(ctx2).apply),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    _ensureDefaultSeries();
    final async = ref.watch(profileWorkoutHistoryAnalyticsProvider);
    final sectionPrefs = ref.watch(profileScreenSectionsProvider);
    final useHScroll = sectionPrefs.workoutAnalyticsUseHorizontalScroll;

    return async.when(
      loading: () => const SizedBox(
        height: 280,
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => SizedBox(
        height: 280,
        child: Center(child: Text(l10n.failedToLoadAnalytics('$e'))),
      ),
      data: (resp) {
        final meta = resp?.meta is Map<String, dynamic>
            ? (resp!.meta as Map<String, dynamic>)
            : null;
        final analytics = _mapAnalyticsResponse(resp);

        final colors = Theme.of(context).colorScheme;
        final instrument = InstrumentTheme.of(context);
        final palette = <Color>[
          colors.primary,
          instrument.successColor,
          instrument.moderateEffortColor,
          instrument.lightEffortColor,
          colors.tertiary,
          instrument.peakEffortColor,
        ];

        final series = <PlanAnalyticsLineSeries>[];
        for (int i = 0; i < _seriesConfigs.length; i++) {
          final s = _seriesConfigs[i];
          series.add(
            PlanAnalyticsLineSeries(
              metric: _seriesMetricKey(s.id),
              name: _seriesLabel(s, meta),
              color: palette[i % palette.length],
            ),
          );
        }

        final derivedPoints = <PlanAnalyticsPoint>[];
        for (final p in analytics) {
          final nextValues = Map<String, double>.from(p.values);
          for (final s in _seriesConfigs) {
            final key = _seriesMetricKey(s.id);
            nextValues[key] = _computeSeriesPointValue(s, p.values);
          }
          derivedPoints.add(
            PlanAnalyticsPoint(
              order: p.order,
              label: p.label,
              values: nextValues,
              actualValues: null,
            ),
          );
        }

        final title = Text(
          AppLocalizations.of(context).profileWorkoutAnalyticsEyebrow,
          style: InstrumentTheme.microLabel(context),
        );

        final metricX = _seriesConfigs.isNotEmpty
            ? _seriesMetricKey(_seriesConfigs.first.id)
            : 'volume_sum';

        return InstrumentSurface(
          tier: GlassTier.card,
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          borderRadius: const BorderRadius.all(Radius.circular(18)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: title),
                  SizedBox(
                    width: 48,
                    height: 48,
                    child: IconButton(
                      style: IconButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        tapTargetSize: MaterialTapTargetSize.padded,
                      ),
                      tooltip: l10n.addSeriesTooltip,
                      onPressed: () {
                        InstrumentHaptics.instance.chromeOrbTap();
                        _openSeriesEditor(resp);
                      },
                      icon: const Icon(Icons.add),
                    ),
                  ),
                  SizedBox(
                    width: 48,
                    height: 48,
                    child: IconButton(
                      style: IconButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        tapTargetSize: MaterialTapTargetSize.padded,
                      ),
                      tooltip: l10n.clearTooltip,
                      onPressed: () {
                        InstrumentHaptics.instance.itemDeleted();
                        setState(() {
                          _seriesConfigs.clear();
                          _ensureDefaultSeries();
                        });
                        _syncAnalyticsLayers();
                      },
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final s in _seriesConfigs)
                    Builder(
                      builder: (context) {
                        final theme = Theme.of(context);
                        final scheme = theme.colorScheme;
                        final isDark = theme.brightness == Brightness.dark;
                        final label = _seriesLabel(s, meta);
                        final fillColor = isDark
                            ? InstrumentPalette.obsidianSlotHigh.withValues(
                                alpha: 0.78,
                              )
                            : scheme.surfaceContainerHigh.withValues(
                                alpha: 0.72,
                              );
                        return DecoratedBox(
                          decoration: BoxDecoration(
                            color: fillColor,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Semantics(
                                button: true,
                                label: label,
                                child: Material(
                                  color: Colors.transparent,
                                  child: InkWell(
                                    onTap: () {
                                      InstrumentHaptics.instance.pillTap();
                                      _openSeriesEditor(resp, initial: s);
                                    },
                                    borderRadius: const BorderRadius.horizontal(
                                      left: Radius.circular(999),
                                    ),
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        minHeight: 48,
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                          14,
                                          8,
                                          6,
                                          8,
                                        ),
                                        child: Center(
                                          widthFactor: 1.0,
                                          child: Text(
                                            label,
                                            style: InstrumentTheme.tabular(
                                              (theme.textTheme.labelMedium ??
                                                      const TextStyle())
                                                  .copyWith(
                                                    color: scheme.onSurface,
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w500,
                                                  ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              Semantics(
                                button: true,
                                label: '$label, ${l10n.delete}',
                                child: Material(
                                  color: Colors.transparent,
                                  child: InkWell(
                                    onTap: () {
                                      InstrumentHaptics.instance.itemDeleted();
                                      setState(() {
                                        _seriesConfigs.removeWhere(
                                          (e) => e.id == s.id,
                                        );
                                        _ensureDefaultSeries();
                                      });
                                      _syncAnalyticsLayers();
                                    },
                                    borderRadius: const BorderRadius.horizontal(
                                      right: Radius.circular(999),
                                    ),
                                    child: SizedBox(
                                      width: 48,
                                      height: 48,
                                      child: Icon(
                                        Icons.close_rounded,
                                        size: 16,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 150,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final pointCount = math.max(derivedPoints.length, 1);
                    final desiredWidth = useHScroll
                        ? math.max(constraints.maxWidth, pointCount * 42.0)
                        : constraints.maxWidth;

                    final chart = SizedBox(
                      width: desiredWidth,
                      child: PlanAnalyticsChart(
                        points: derivedPoints,
                        metricX: metricX,
                        metricY: metricX,
                        lineSeries: series,
                        scatterSeries: null,
                        emptyText: AppLocalizations.of(context).noData,
                        showScatterAxisTitles: false,
                        bottomLabelModulo:
                            useHScroll && desiredWidth > constraints.maxWidth
                            ? 1
                            : null,
                      ),
                    );

                    if (!useHScroll) {
                      return chart;
                    }

                    return SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: chart,
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _AvatarGeneratorSheet extends ConsumerStatefulWidget {
  const _AvatarGeneratorSheet();

  @override
  ConsumerState<_AvatarGeneratorSheet> createState() =>
      _AvatarGeneratorSheetState();
}

class _AvatarGeneratorSheetState extends ConsumerState<_AvatarGeneratorSheet> {
  static const List<String> _randomPrompts = <String>[
    'Minimalist futuristic athlete portrait with neon cyan rim lighting',
    'Stylized powerlifter avatar in obsidian gym gear, bold geometric emblem',
    'Focused strength athlete silhouette with glowing telemetry accents',
    'Athletic kettlebell warrior mascot, crisp modern badge illustration',
    'Cybernetic runner emblem with teal and cobalt studio lighting',
    'Modern fitness coach character with headphones and barbell, high contrast',
  ];

  final math.Random _random = math.Random();
  late final TextEditingController _promptController;

  @override
  void initState() {
    super.initState();
    _promptController = TextEditingController(
      text: ref.read(avatarPromptProvider),
    );
  }

  @override
  void dispose() {
    _promptController.dispose();
    super.dispose();
  }

  void _randomizePrompt() {
    InstrumentHaptics.instance.avatarDieRattle();
    final current = _promptController.text.trim();
    final candidates = _randomPrompts.where((p) => p != current).toList();
    final pool = candidates.isEmpty ? _randomPrompts : candidates;
    final next = pool[_random.nextInt(pool.length)];
    _promptController.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    ref.read(avatarPromptProvider.notifier).state = next;
  }

  Future<void> _generateAvatar() async {
    final text = _promptController.text.trim();
    if (text.isEmpty) return;
    ref.read(avatarPromptProvider.notifier).state = text;
    ref.read(avatarLoadingProvider.notifier).state = true;
    try {
      final svc = ref.read(sl.avatarServiceProvider);
      final bytes = await svc.generateAvatar(prompt: text);
      ref.read(avatarImageProvider.notifier).state = bytes;
      InstrumentHaptics.instance.avatarGenerated();
      await UserAnalyticsService.instance.trackAiFeatureUsed(
        feature: 'avatar_generation',
      );
    } catch (e) {
      final code = ApiException.extractErrorCode(e);
      if (code == 'AI_QUOTA_EXCEEDED' || code == 'AI_FAIR_USE_LIMIT_EXCEEDED') {
        await UserAnalyticsService.instance.trackAiQuotaExceeded(
          feature: 'avatar_generation',
          errorCode: code,
        );
        if (mounted) {
          await PaywallScreen.show(
            context,
            initialTier: PaywallTier.aiSubscribe,
            trigger: 'ai_quota',
            reasonMessage: e is ApiException ? e.message : '$e',
          );
        }
        return;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).failedWithError('$e')),
          ),
        );
      }
    } finally {
      ref.read(avatarLoadingProvider.notifier).state = false;
    }
  }

  Future<void> _applyAsProfile(Uint8List imageBytes) async {
    try {
      final svc = ref.read(sl.avatarServiceProvider);
      final url = await svc.applyAsProfile(pngBytes: imageBytes);
      try {
        await FirebaseAuth.instance.currentUser?.reload();
      } catch (_) {}
      ref.invalidate(profileAggregatesSWRMetaProvider);
      ref.invalidate(profileAggregatesProvider);
      if (mounted) {
        final l10n = AppLocalizations.of(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              url.isNotEmpty ? l10n.profilePhotoUpdated : l10n.profileAvatarSaved,
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).failedToApply('$e')),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final loading = ref.watch(avatarLoadingProvider);
    final imageBytes = ref.watch(avatarImageProvider);
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final promptField = TextField(
      key: const ValueKey('avatar_prompt_field'),
      controller: _promptController,
      onChanged: (v) => ref.read(avatarPromptProvider.notifier).state = v,
      decoration: InputDecoration(
        prefixIcon: IconButton(
          key: const ValueKey('avatar_randomize_prompt_button'),
          tooltip: l10n.profileRandomizePromptTooltip,
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          icon: const Icon(Icons.casino_outlined),
          onPressed: loading ? null : _randomizePrompt,
        ),
        hintText: l10n.describeYourAvatarHint,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 14,
        ),
        filled: true,
        fillColor: scheme.surfaceContainerLow,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.auto_awesome_outlined, color: scheme.primary, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                l10n.profileGenerateAvatarTitle,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w500,
                  color: scheme.onSurface,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (imageBytes != null) ...[
          Center(
            child: Container(
              width: 96,
              height: 96,
              decoration: const BoxDecoration(shape: BoxShape.circle),
              clipBehavior: Clip.antiAlias,
              child: Image.memory(imageBytes, fit: BoxFit.cover),
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: TextButton.icon(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: loading
                  ? null
                  : () {
                      InstrumentHaptics.instance.modalAction(
                        destructive: false,
                        primary: true,
                      );
                      _applyAsProfile(imageBytes);
                    },
              icon: const Icon(Icons.check_circle_outline),
              label: Text(l10n.useAsProfilePicture),
            ),
          ),
          const SizedBox(height: 12),
        ],
        LayoutBuilder(
          builder: (context, constraints) {
            final stackControls =
                constraints.maxWidth < 360 ||
                MediaQuery.textScalerOf(context).scale(14) >= 21;
            if (stackControls) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  promptField,
                  const SizedBox(height: 10),
                  InstrumentActionButton(
                    label: l10n.generate,
                    loading: loading,
                    expanded: true,
                    onPressed: loading ? null : _generateAvatar,
                  ),
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: promptField),
                const SizedBox(width: 8),
                InstrumentActionButton(
                  label: l10n.generate,
                  loading: loading,
                  onPressed: loading ? null : _generateAvatar,
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 8),
        Text(
          l10n.profileGenerateAvatarHint,
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
