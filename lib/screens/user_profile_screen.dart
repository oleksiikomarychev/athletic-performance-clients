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
import 'package:workout_app/services/service_locator.dart' as sl;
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
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/floating_header_bar.dart';
import 'package:workout_app/widgets/instrument_modal.dart';
import 'package:workout_app/widgets/instrument_surface.dart';
import 'package:workout_app/widgets/assistant_chat_host.dart';
import 'package:workout_app/widgets/plan_analytics_chart.dart';
import 'package:workout_app/widgets/activity_heatmap_colors.dart';
import 'package:workout_app/providers/profile_screen_sections_provider.dart';
import '../widgets/user_profile_view.dart';

const int kActivityWeeks = 48;
const int kProfileAnalyticsDays = 3650;
const int kProfileAnalyticsDaysDefault = 365;

final avatarPromptProvider = StateProvider<String>((ref) => '');
final avatarImageProvider = StateProvider<Uint8List?>((ref) => null);
final avatarLoadingProvider = StateProvider<bool>((ref) => false);

final _profileAnalyticsLayersProvider = StateProvider<List<String>>(
  (ref) => const [],
);

final profileWorkoutHistoryAnalyticsProvider =
    FutureProvider<PlanAnalyticsResponse?>((ref) async {
      final analytics = ref.watch(sl.analyticsServiceProvider);
      final layers = ref.watch(_profileAnalyticsLayersProvider);
      final sectionPrefs = ref.watch(profileScreenSectionsProvider);
      final days = sectionPrefs.workoutAnalyticsShowAllTime
          ? kProfileAnalyticsDays
          : kProfileAnalyticsDaysDefault;
      return await analytics.getWorkoutHistoryAnalytics(
        days: days,
        layers: layers,
        includeMeta: true,
        topLayersLimit: 50,
      );
    });

final profileAggregatesProvider = FutureProvider<UserStats>((ref) async {
  final analytics = ref.watch(sl.analyticsServiceProvider);
  final data = await analytics.getProfileAggregates(
    weeks: kActivityWeeks,
    limit: 20,
  );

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

class DayActivity {
  final int sessionCount;
  final double volume;

  const DayActivity({required this.sessionCount, required this.volume});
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
          body: RefreshIndicator(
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
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => _buildErrorState(context, ref, error),
              data: (profile) {
                return ref
                    .watch(profileAggregatesProvider)
                    .when(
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

  Widget _buildStatsRow(BuildContext context, UserStats stats) {
    final l10n = AppLocalizations.of(context);
    return Row(
      children: [
        Expanded(
          child: _buildStatCard(
            context,
            '${stats.totalWorkouts}',
            l10n.statsTotalWorkouts,
            Theme.of(context).colorScheme.tertiaryContainer,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _buildStatCard(
            context,
            stats.totalVolume.toStringAsFixed(0),
            l10n.statsVolumeKg,
            Theme.of(context).colorScheme.primaryContainer,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _buildStatCard(
            context,
            '${stats.activeDays}',
            l10n.statsActiveDays,
            Theme.of(context).colorScheme.secondaryContainer,
          ),
        ),
      ],
    );
  }

  Future<void> _showEditProfileDialog(
    BuildContext context,
    WidgetRef ref,
    User? user,
    UserProfile profile,
  ) async {
    final nameController = TextEditingController(
      text: profile.displayName ?? user?.displayName ?? '',
    );
    final bioController = TextEditingController(text: profile.bio ?? '');

    final bodyweightController = TextEditingController(
      text: profile.bodyweightKg != null
          ? profile.bodyweightKg!.toStringAsFixed(1)
          : '',
    );
    final heightController = TextEditingController(
      text: profile.heightCm != null
          ? profile.heightCm!.toStringAsFixed(0)
          : '',
    );
    final ageController = TextEditingController(
      text: profile.age != null ? profile.age!.toString() : '',
    );
    final experienceYearsController = TextEditingController(
      text: profile.trainingExperienceYears != null
          ? profile.trainingExperienceYears!.toStringAsFixed(1)
          : '',
    );

    String? sex = profile.sex;
    String? experienceLevel = profile.trainingExperienceLevel;
    String? primaryGoal = profile.primaryDefaultGoal;
    String? trainingEnvironment = profile.trainingEnvironment;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final result = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: isDark ? 0.68 : 0.44),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setState) {
            final l10n = AppLocalizations.of(ctx);
            return InstrumentDialog(
              eyebrow: l10n.profileEyebrow,
              title: l10n.editProfileTitle,
              content: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: nameController,
                      decoration: InputDecoration(labelText: l10n.displayName),
                    ),
                    TextField(
                      controller: bioController,
                      decoration: InputDecoration(labelText: l10n.bio),
                      maxLines: 3,
                    ),
                    const SizedBox(height: 12),

                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: bodyweightController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: InputDecoration(
                              labelText: l10n.bodyweightKg,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: heightController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: false,
                            ),
                            decoration: InputDecoration(
                              labelText: l10n.heightCm,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: ageController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: false,
                            ),
                            decoration: InputDecoration(labelText: l10n.age),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: experienceYearsController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: InputDecoration(
                              labelText: l10n.trainingYears,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: sex,
                            decoration: InputDecoration(labelText: l10n.sexLabel),
                            items: [
                              DropdownMenuItem(
                                value: 'male',
                                child: Text(l10n.sexMale),
                              ),
                              DropdownMenuItem(
                                value: 'female',
                                child: Text(l10n.sexFemale),
                              ),
                            ],
                            onChanged: (value) {
                              setState(() => sex = value);
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: experienceLevel,
                            decoration: InputDecoration(
                              labelText: l10n.experienceLevelLabel,
                            ),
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
                            onChanged: (value) {
                              setState(() => experienceLevel = value);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: primaryGoal,
                      decoration: InputDecoration(
                        labelText: l10n.primaryGoalLabel,
                      ),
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
                      onChanged: (value) {
                        setState(() => primaryGoal = value);
                      },
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: trainingEnvironment,
                      decoration: InputDecoration(
                        labelText: l10n.trainingEnvironmentLabel,
                      ),
                      items: [
                        DropdownMenuItem(
                          value: 'commercial_gym',
                          child: Text(l10n.envCommercialGym),
                        ),
                        DropdownMenuItem(
                          value: 'home',
                          child: Text(l10n.envHome),
                        ),
                        DropdownMenuItem(
                          value: 'garage',
                          child: Text(l10n.envGarage),
                        ),
                      ],
                      onChanged: (value) {
                        setState(() => trainingEnvironment = value);
                      },
                    ),
                ],
              ),
              actions: [
                InstrumentActionButton(
                  label: l10n.cancel,
                  variant: InstrumentActionVariant.secondary,
                  onPressed: () => Navigator.of(ctx).pop(false),
                ),
                InstrumentActionButton(
                  label: l10n.save,
                  onPressed: () => Navigator.of(ctx).pop(true),
                ),
              ],
            );
          },
        );
      },
    );

    if (result != true) return;

    final displayName = nameController.text.trim();
    final bio = bioController.text.trim();

    double? _parseDouble(String text) {
      if (text.trim().isEmpty) return null;
      return double.tryParse(text.replaceAll(',', '.'));
    }

    int? _parseInt(String text) {
      if (text.trim().isEmpty) return null;
      return int.tryParse(text);
    }

    try {
      final svc = ref.read(sl.profileServiceProvider);
      await svc.updateProfile(
        displayName: displayName.isEmpty ? null : displayName,
        bio: bio.isEmpty ? null : bio,
        bodyweightKg: _parseDouble(bodyweightController.text),
        heightCm: _parseDouble(heightController.text),
        age: _parseInt(ageController.text),
        sex: sex,
        trainingExperienceYears: _parseDouble(experienceYearsController.text),
        trainingExperienceLevel: experienceLevel,
        primaryDefaultGoal: primaryGoal,
        trainingEnvironment: trainingEnvironment,
      );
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
    ref.invalidate(userProfileProvider);
    ref.invalidate(profileAggregatesProvider);
    ref.invalidate(completedSessionsProvider);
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
            onPressed: () => _invalidateAllProfileProviders(ref),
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

    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      child: Column(
        children: [
          SizedBox(height: AmbientScaffoldShell.topContentInset(context, extra: 16)),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: dimensions.pagePadding),
                child: UserProfileView(
                  profile: profile,
                  isOwner: true,
                  subtitle: '',
                  avatarUrlOverride: user?.photoURL,
                  onEditProfile: () =>
                      _showEditProfileDialog(context, ref, user, profile),
                  onManageCoaching: null,
                  onAvatarTool: openAvatarTool,
                  showCoachingCard: false,
                  additionalSections: [
                    SizedBox(height: dimensions.rowGap),
                    Text(
                      user?.email ?? '',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      AppLocalizations.of(context).profileMemberSince(
                        user?.metadata.creationTime != null
                            ? DateFormat('yyyy')
                                .format(user!.metadata.creationTime!)
                            : DateFormat('yyyy').format(DateTime.now()),
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    SizedBox(height: dimensions.sectionGap),
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 520),
                        child: _buildStatsRow(context, stats),
                      ),
                    ),
                    SizedBox(height: dimensions.sectionGap),
                    _buildCoachingShortcutsCard(context),
                    SizedBox(height: dimensions.sectionGap),
                    _buildTrainingHubCard(context),
                    if (sectionPrefs.showWorkoutAnalytics) ...[
                      SizedBox(height: dimensions.sectionGap),
                      const _UserHistoryAnalyticsSection(),
                    ],
                  ],
                ),
              ),
            ),
          ),
          SizedBox(height: dimensions.sectionGap),
          if (sectionPrefs.showActivityChart) ...[
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: dimensions.pagePadding),
                  child: _buildActivitySection(context, stats),
                ),
              ),
            ),
            SizedBox(height: dimensions.sectionGap),
          ],
          if (sectionPrefs.showWorkoutHistory) ...[
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: dimensions.pagePadding),
                  child: _buildCompletedWorkouts(context, ref),
                ),
              ),
            ),
            SizedBox(height: dimensions.sectionGap),
          ],
          SizedBox(height: MediaQuery.paddingOf(context).bottom + 24),
        ],
      ),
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
      onTap: onTap,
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
                    fontWeight: FontWeight.w600,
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

  Widget _buildStatCard(BuildContext context, String value, String label, Color color) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return InstrumentSurface(
      tier: GlassTier.card,
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      accentColor: color,
      borderRadius: const BorderRadius.all(Radius.circular(16)),
      child: Column(
        children: [
          Text(
            value,
            style: InstrumentTheme.tabular(
              TextStyle(
                fontSize: UiDimensions.of(context).statValueFontSize,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
                color: colors.onSurface,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label.toUpperCase(),
            textAlign: TextAlign.center,
            style: InstrumentTheme.microLabel(context),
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
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _buildActivityGrid(context, stats.activityMap, stats.maxDayVolume),
        const SizedBox(height: 8),
        _buildActivityLegend(context, stats.maxDayVolume),
      ],
    );
  }

  Widget _buildActivityGrid(
    BuildContext context,
    Map<DateTime, DayActivity> activityMap,
    double maxVolume,
  ) {
    final today = DateTime.now();
    final endDate = DateTime(today.year, today.month, today.day);

    final endWeekStart = endDate.subtract(Duration(days: endDate.weekday - 1));
    final startWeekStart = endWeekStart.subtract(
      Duration(days: (kActivityWeeks - 1) * 7),
    );

    final weeks = <List<DateTime>>[];
    for (int w = 0; w < kActivityWeeks; w++) {
      final weekStart = startWeekStart.add(Duration(days: w * 7));
      final weekDays = <DateTime>[];
      for (int d = 0; d < 7; d++) {
        weekDays.add(weekStart.add(Duration(days: d)));
      }
      weeks.add(weekDays);
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: weeks.map((weekDays) {
          String label = '';
          for (final d in weekDays) {
            if (d.day == 1) {
              label = DateFormat('MMM').format(d);
              break;
            }
          }

          return Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 12,
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                    textAlign: TextAlign.center,
                    softWrap: false,
                    overflow: TextOverflow.visible,
                  ),
                ),
                const SizedBox(height: 6),
                for (final date in weekDays)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Builder(
                      builder: (_) {
                        final normalized = DateTime(
                          date.year,
                          date.month,
                          date.day,
                        );
                        final dayActivity = _getActivityForDate(
                          activityMap,
                          normalized,
                        );
                        final volume = dayActivity?.volume ?? 0;
                        final color = ActivityHeatmapColors.forVolume(context, volume, maxVolume);
                        return Tooltip(
                          message: dayActivity != null
                              ? '${DateFormat('MMM d').format(date)}\n${dayActivity.sessionCount} session(s)\n${volume.toStringAsFixed(0)} kg'
                              : '${DateFormat('MMM d').format(date)}\nNo activity',
                          child: Container(
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                              color: color,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  DayActivity? _getActivityForDate(
    Map<DateTime, DayActivity> map,
    DateTime date,
  ) {
    for (final entry in map.entries) {
      final d = entry.key;
      if (d.year == date.year && d.month == date.month && d.day == date.day) {
        return entry.value;
      }
    }
    return null;
  }

  Widget _buildActivityLegend(BuildContext context, double maxVolume) {
    final l10n = AppLocalizations.of(context);
    final colors = ActivityHeatmapColors.palette(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          l10n.less,
          style: TextStyle(fontSize: 10, color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        const SizedBox(width: 4),
        _legendBox(colors[0]),
        const SizedBox(width: 2),
        _legendBox(colors[1]),
        const SizedBox(width: 2),
        _legendBox(colors[2]),
        const SizedBox(width: 2),
        _legendBox(colors[3]),
        const SizedBox(width: 2),
        _legendBox(colors[4]),
        const SizedBox(width: 4),
        Text(
          l10n.more,
          style: TextStyle(fontSize: 10, color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }

  Widget _legendBox(Color color) {
    return Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(2),
      ),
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
                      fontWeight: FontWeight.w600,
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
    final out = ids.toList()..sort();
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
      if (labels is Map) {
        final byString = labels[raw];
        if (byString is String && byString.trim().isNotEmpty) {
          return byString.trim();
        }
        final id = int.tryParse(raw);
        if (id != null) {
          final byInt = labels[id];
          if (byInt is String && byInt.trim().isNotEmpty) {
            return byInt.trim();
          }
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
    final initialMetric = initial?.metric ?? 'volume_sum';
    final initialExerciseIds = Set<int>.from(
      initial?.exerciseIds ?? const <int>{},
    );
    final initialMuscles = Set<String>.from(
      initial?.muscles ?? const <String>{},
    );

    final allExerciseIds = _availableExerciseIdsFromMeta(meta);
    final allMuscles = _availableMusclesFromMeta(meta);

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
            Widget buildMultiSelect<T>({
              required String title,
              required List<T> options,
              required Set<T> selected,
              required String Function(T) labelOf,
            }) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 10),
                  Text(
                    title,
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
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
                      options: allExerciseIds,
                      selected: selectedExerciseIds,
                      labelOf: (id) => _layerKeyLabel('exercise:$id', meta),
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
                            onPressed: () => Navigator.of(ctx2).pop(),
                            child: Text(AppLocalizations.of(ctx2).cancel),
                          ),
                        ),
                        Expanded(
                          child: FilledButton(
                            onPressed: () {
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
                      onPressed: () => _openSeriesEditor(resp),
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
                    InputChip(
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      labelPadding: const EdgeInsets.symmetric(horizontal: 6),
                      label: Text(
                        _seriesLabel(s, meta),
                        style: TextStyle(fontSize: 12),
                      ),
                      onPressed: () => _openSeriesEditor(resp, initial: s),
                      onDeleted: () {
                        setState(() {
                          _seriesConfigs.removeWhere((e) => e.id == s.id);
                          _ensureDefaultSeries();
                        });
                        _syncAnalyticsLayers();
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
    } catch (e) {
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
                  fontWeight: FontWeight.w600,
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
              onPressed: loading ? null : () => _applyAsProfile(imageBytes),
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
