import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workout_app/config/constants/route_names.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/config/theme/ui_dimensions.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/models/user_profile.dart';
import 'package:workout_app/models/user_stats.dart';
import 'package:workout_app/providers/ambient_environment_provider.dart';
import 'package:workout_app/providers/providers.dart';
import 'package:workout_app/screens/coach/coach_chat_screen.dart';
import 'package:workout_app/services/base_api_service.dart';
import 'package:workout_app/services/service_locator.dart' as sl;
import 'package:workout_app/services/user_analytics_service.dart';
import 'package:workout_app/src/widgets/snack_utils.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/assistant_chat_host.dart';
import 'package:workout_app/widgets/coach_rating_display.dart';
import 'package:workout_app/widgets/instrument_modal.dart';
import 'package:workout_app/widgets/instrument_refresh_indicator.dart';
import 'package:workout_app/widgets/instrument_surface.dart';
import 'package:workout_app/widgets/primary_app_bar.dart';
import 'package:workout_app/widgets/profile_sections.dart';
import 'package:workout_app/widgets/review_card.dart';
import 'package:workout_app/widgets/review_form_dialog.dart';
import 'package:workout_app/widgets/user_profile_view.dart';

class PublicUserProfileScreen extends ConsumerWidget {
  final String userId;
  final String? initialName;

  const PublicUserProfileScreen({
    super.key,
    required this.userId,
    this.initialName,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileAsync = ref.watch(publicUserProfileProvider(userId));
    final aggregatesAsync = ref.watch(publicProfileAggregatesProvider(userId));
    final env = ref.watch(activeTrainingEnvironmentProvider(null));

    return AssistantChatHost(
      builder: (context, openChat) {
        final l10n = AppLocalizations.of(context);
        return AmbientScaffoldShell(
          environment: env,
          appBar: PrimaryAppBar(
            title: initialName ?? l10n.profileTitle,
            onTitleTap: openChat,
          ),
          body: InstrumentRefreshIndicator(
            onRefresh: () async {
              ref.invalidate(publicUserProfileProvider(userId));
              ref.invalidate(publicProfileAggregatesProvider(userId));
              ref.invalidate(publicActivePlanProvider(userId));
              ref.invalidate(authorPublicPlansProvider(userId));
              ref.invalidate(coachReviewsProvider(userId));
              await Future.wait<void>([
                ref.read(publicUserProfileProvider(userId).future).then((_) {}),
                ref
                    .read(publicProfileAggregatesProvider(userId).future)
                    .then((_) {}, onError: (_) {}),
                ref
                    .read(publicActivePlanProvider(userId).future)
                    .then((_) {}, onError: (_) {}),
                ref
                    .read(authorPublicPlansProvider(userId).future)
                    .then((_) {}, onError: (_) {}),
                ref
                    .read(coachReviewsProvider(userId).future)
                    .then((_) {}, onError: (_) {}),
              ]);
            },
            child: profileAsync.when(
              skipLoadingOnRefresh: true,
              skipLoadingOnReload: true,
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => _buildErrorState(context, ref, error),
              data: (profile) {
                final stats = aggregatesAsync.maybeWhen(
                  data: (value) => value,
                  orElse: () => null,
                );
                final trainingHidden =
                    !profile.settings.trainingDataPublic &&
                    (FirebaseAuth.instance.currentUser?.uid != profile.userId);
                return _buildContent(
                  context,
                  ref,
                  profile,
                  stats,
                  aggregatesLoading: aggregatesAsync.isLoading,
                  trainingHidden: trainingHidden,
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildErrorState(BuildContext context, WidgetRef ref, Object error) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);
    final dims = UiDimensions.of(context);

    return Center(
      child: Padding(
        padding: EdgeInsets.all(dims.pagePadding),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline,
              size: 40,
              color: instrument.peakEffortColor,
            ),
            const SizedBox(height: 12),
            Text(
              AppLocalizations.of(context).failedToLoadProfile('$error'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            InstrumentActionButton(
              label: AppLocalizations.of(context).retry,
              icon: Icons.refresh,
              variant: InstrumentActionVariant.primary,
              onPressed: () {
                ref.invalidate(publicUserProfileProvider(userId));
                ref.invalidate(publicProfileAggregatesProvider(userId));
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    WidgetRef ref,
    UserProfile profile,
    UserStats? stats, {
    required bool aggregatesLoading,
    required bool trainingHidden,
  }) {
    final currentUser = FirebaseAuth.instance.currentUser;
    final isSelf = currentUser != null && currentUser.uid == profile.userId;
    final coaching = profile.coaching;
    final canRequestCoaching = !isSelf && coaching != null && coaching.enabled;
    final canMessage = !isSelf && currentUser != null;
    final dims = UiDimensions.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final activePlanAsync = trainingHidden
        ? null
        : ref.watch(publicActivePlanProvider(profile.userId));
    final authorPlansAsync = (coaching != null && coaching.enabled)
        ? ref.watch(authorPublicPlansProvider(profile.userId))
        : null;

    return ListView(
      physics: InstrumentRefreshIndicator.scrollPhysics,
      padding: EdgeInsets.fromLTRB(
        dims.pagePadding,
        AmbientScaffoldShell.topContentInset(context),
        dims.pagePadding,
        AmbientScaffoldShell.bottomContentInset(context),
      ),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: UserProfileView(
              profile: profile,
              isOwner: false,
              subtitle: profile.userId,
              onRequestCoaching: canRequestCoaching
                  ? () => _showRequestDialog(context, ref, profile)
                  : null,
              onMessageCoach: canMessage
                  ? () => _openDirectChat(context, ref, profile)
                  : null,
              showCoachingCard: true,
              additionalSections: [
                if (!trainingHidden && stats != null) ...[
                  SizedBox(height: dims.sectionGap),
                  ProfileStatsRow(stats: stats, padding: EdgeInsets.zero),
                ],
              ],
            ),
          ),
        ),
        if (trainingHidden) ...[
          SizedBox(height: dims.sectionGap),
          InstrumentSurface(
            tier: GlassTier.card,
            borderRadius: BorderRadius.circular(18),
            padding: EdgeInsets.all(dims.cardPadding),
            child: Row(
              children: [
                Icon(Icons.lock_outline, color: scheme.onSurfaceVariant),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    AppLocalizations.of(context).publicProfileTrainingHidden,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ] else ...[
          if (activePlanAsync != null)
            activePlanAsync.maybeWhen(
              data: (plan) {
                if (plan == null) return const SizedBox.shrink();
                final calPlan = plan['calendar_plan'] as Map<String, dynamic>?;
                final l10n = AppLocalizations.of(context);
                final planName =
                    calPlan?['name']?.toString() ??
                    plan['name']?.toString() ??
                    l10n.activePlanTitle;
                final durationWeeks = calPlan?['duration_weeks'];
                return Padding(
                  padding: EdgeInsets.only(top: dims.sectionGap),
                  child: InstrumentSurface(
                    tier: GlassTier.card,
                    borderRadius: BorderRadius.circular(18),
                    padding: EdgeInsets.all(dims.cardPadding),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.publicProfileActivePlanEyebrow,
                          style: InstrumentTheme.microLabel(context),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          planName,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (durationWeeks != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            l10n.publicProfileDurationWeeks(
                              durationWeeks.toString(),
                            ),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
              orElse: () => const SizedBox.shrink(),
            ),
          if (stats != null) ...[
            SizedBox(height: dims.sectionGap),
            ProfileActivitySection(stats: stats, padding: EdgeInsets.zero),
            SizedBox(height: dims.sectionGap),
            ProfileCompletedWorkoutsSection(
              sessions: stats.completedSessions,
              padding: EdgeInsets.zero,
              onSessionTap: (session) {
                Navigator.of(
                  context,
                ).pushNamed('/session-log', arguments: session);
              },
            ),
          ] else if (aggregatesLoading) ...[
            SizedBox(height: dims.sectionGap),
            const Center(child: CircularProgressIndicator()),
          ],
        ],
        if (authorPlansAsync != null)
          authorPlansAsync.maybeWhen(
            data: (plans) {
              if (plans.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: EdgeInsets.only(top: dims.sectionGap),
                child: InstrumentSurface(
                  tier: GlassTier.card,
                  enableTilt: false,
                  borderRadius: BorderRadius.circular(18),
                  padding: EdgeInsets.all(dims.cardPadding),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AppLocalizations.of(
                          context,
                        ).publicProfilePublishedPlansEyebrow,
                        style: InstrumentTheme.microLabel(context),
                      ),
                      const SizedBox(height: 8),
                      for (final plan in plans) ...[
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  plan.name,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                AppLocalizations.of(
                                  context,
                                ).publicProfilePlanSummary(
                                  plan.durationWeeks.toString(),
                                  plan.uniqueAdopters.toString(),
                                ),
                                style: InstrumentTheme.tabular(
                                  (theme.textTheme.bodySmall ??
                                          const TextStyle())
                                      .copyWith(color: scheme.onSurfaceVariant),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
            orElse: () => const SizedBox.shrink(),
          ),
        if (coaching != null && coaching.enabled) ...[
          SizedBox(height: dims.sectionGap),
          _buildReviewsSection(context, ref, profile),
        ],
      ],
    );
  }

  Future<void> _openDirectChat(
    BuildContext context,
    WidgetRef ref,
    UserProfile profile,
  ) async {
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null) return;
    try {
      final messaging = ref.read(sl.messagingServiceProvider);
      final channelId = await messaging.getOrCreateDirectChannel(
        currentUserId: currentUser.uid,
        peerUserId: profile.userId,
      );
      if (!context.mounted) return;
      Navigator.of(context).pushNamed(
        RouteNames.coachChat,
        arguments: CoachChatScreenArgs(
          channelId: channelId,
          title: profile.displayName ?? profile.userId,
          peerUserId: profile.userId,
          peerDisplayName: profile.displayName,
          viewerRole: 'athlete',
          currentUserId: currentUser.uid,
        ),
      );
    } catch (e) {
      if (context.mounted) {
        final message = e is ApiException
            ? e.message
            : AppLocalizations.of(
                context,
              ).publicProfileFailedOpenChat(e.toString());
        showAppSnackBar(context, message, isError: true);
      }
    }
  }

  Future<void> _showRequestDialog(
    BuildContext context,
    WidgetRef ref,
    UserProfile profile,
  ) async {
    final l10n = AppLocalizations.of(context);
    final noteController = TextEditingController();
    final result = await showInstrumentDialog<bool>(
      context: context,
      eyebrow: l10n.coachingRequestEyebrow,
      title: l10n.requestCoachingFromTitle(
        profile.displayName ?? profile.userId,
      ),
      content: TextField(
        controller: noteController,
        decoration: InstrumentTheme.inputDecoration(
          context,
          labelText: l10n.messageOptionalLabel,
        ),
        maxLines: 3,
      ),
      actionsBuilder: (ctx) => [
        InstrumentActionButton(
          label: l10n.cancel,
          variant: InstrumentActionVariant.secondary,
          onPressed: () => Navigator.of(ctx).pop(false),
        ),
        InstrumentActionButton(
          label: l10n.sendLabel,
          variant: InstrumentActionVariant.primary,
          onPressed: () => Navigator.of(ctx).pop(true),
        ),
      ],
    );

    if (result != true) return;

    try {
      final svc = ref.read(sl.crmRelationshipsServiceProvider);
      final trimmedNote = noteController.text.trim();
      await svc.requestCoaching(
        coachId: profile.userId,
        note: trimmedNote,
      );
      await UserAnalyticsService.instance.trackCoachingRequestSent(
        coachId: profile.userId,
        hasNote: trimmedNote.isNotEmpty,
      );
      if (context.mounted) {
        showAppSnackBar(context, l10n.requestSentMessage);
      }
    } catch (e) {
      if (context.mounted) {
        final message = e is ApiException
            ? e.message
            : l10n.publicProfileFailedSendRequest(e.toString());
        showAppSnackBar(context, message, isError: true);
      }
    }
  }

  Widget _buildReviewsSection(
    BuildContext context,
    WidgetRef ref,
    UserProfile profile,
  ) {
    final reviewsAsync = ref.watch(coachReviewsProvider(profile.userId));
    final coaching = profile.coaching;
    final currentUser = FirebaseAuth.instance.currentUser;
    final isSelf = currentUser != null && currentUser.uid == profile.userId;
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dims = UiDimensions.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              l10n.publicProfileReviewsTitle,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            if (coaching != null && coaching.averageRating != null)
              CoachRatingDisplay(
                averageRating: coaching.averageRating,
                reviewCount: coaching.reviewCount,
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (!isSelf && coaching != null && coaching.enabled) ...[
          InstrumentActionButton(
            label: l10n.writeReviewLabel,
            icon: Icons.star_rounded,
            variant: InstrumentActionVariant.primary,
            onPressed: () => _showReviewDialog(context, ref, profile),
          ),
          const SizedBox(height: 12),
        ],
        reviewsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => Center(
            child: Text(
              l10n.publicProfileFailedLoadReviews,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          data: (response) {
            if (response.reviews.isEmpty) {
              return InstrumentSurface(
                tier: GlassTier.card,
                borderRadius: BorderRadius.circular(18),
                padding: EdgeInsets.all(dims.cardPadding),
                child: Center(
                  child: Text(
                    l10n.publicProfileNoReviewsYet,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              );
            }
            return Column(
              children: response.reviews
                  .map((review) => ReviewCard(review: review))
                  .toList(),
            );
          },
        ),
      ],
    );
  }

  Future<void> _showReviewDialog(
    BuildContext context,
    WidgetRef ref,
    UserProfile profile,
  ) async {
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null) return;

    try {
      final svc = ref.read(sl.crmRelationshipsServiceProvider);
      final links = await svc.getMyCoaches();
      final matching = links
          .where((l) => l.coachId == profile.userId && l.isReviewableStatus)
          .toList();
      if (matching.isEmpty) {
        final msg = context.mounted
            ? AppLocalizations.of(context).publicProfileReviewRequirement
            : 'You need a paid active or ended coaching relationship to leave a review';
        throw Exception(msg);
      }
      final link = matching.first;

      int initialRating = 0;
      String? initialComment;
      final existingReviews = ref.read(coachReviewsProvider(profile.userId)).value;
      if (existingReviews != null) {
        for (final review in existingReviews.reviews) {
          if (review.reviewerId == currentUser.uid) {
            initialRating = review.rating;
            initialComment = review.comment;
            break;
          }
        }
      }

      if (!context.mounted) return;

      await showDialog(
        context: context,
        builder: (ctx) => ReviewFormDialog(
          linkId: link.id,
          coachName: profile.displayName ?? profile.userId,
          initialRating: initialRating,
          initialComment: initialComment,
          onSubmit: (linkId, rating, comment) async {
            final reviewSvc = ref.read(sl.crmReviewsServiceProvider);
            await reviewSvc.upsertReview(
              linkId: linkId,
              rating: rating,
              comment: comment,
            );
            await UserAnalyticsService.instance.trackCoachReviewSubmitted(
              coachId: profile.userId,
              linkId: linkId,
              rating: rating,
            );
            ref.invalidate(coachReviewsProvider(profile.userId));
            ref.invalidate(publicUserProfileProvider(profile.userId));
          },
        ),
      );
    } catch (e) {
      final code = ApiException.extractErrorCode(e);
      await UserAnalyticsService.instance.trackCoachReviewBlocked(
        coachId: profile.userId,
        reason: code ?? e.toString(),
      );
      if (context.mounted) {
        showAppSnackBar(
          context,
          AppLocalizations.of(context).cannotReviewError('$e'),
          isError: true,
        );
      }
    }
  }
}
