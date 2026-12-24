import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:workout_app/config/constants/route_names.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/config/theme/ui_dimensions.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/models/crm_coach_athlete_link.dart';
import 'package:workout_app/providers/ambient_environment_provider.dart';
import 'package:workout_app/screens/coach/coach_chat_screen.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/base_api_service.dart';
import 'package:workout_app/services/service_locator.dart' as sl;
import 'package:workout_app/services/user_analytics_service.dart';
import 'package:workout_app/src/widgets/snack_utils.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/assistant_chat_host.dart';
import 'package:workout_app/widgets/instrument_modal.dart';
import 'package:workout_app/widgets/instrument_refresh_indicator.dart';
import 'package:workout_app/widgets/instrument_surface.dart';
import 'package:workout_app/widgets/offline_snapshot_pill.dart';
import 'package:workout_app/widgets/primary_app_bar.dart';

final myCoachesSWRMetaProvider =
    StreamProvider<SwrSnapshot<List<CoachAthleteLink>>>((ref) {
      final svc = ref.watch(sl.crmRelationshipsServiceProvider);
      return svc.getMyCoachesSWRWithMeta();
    });

final myCoachesProvider = StreamProvider<List<CoachAthleteLink>>((ref) async* {
  final metaAsync = ref.watch(myCoachesSWRMetaProvider);
  if (metaAsync.hasValue) {
    yield metaAsync.requireValue.data;
  } else if (metaAsync.hasError) {
    Error.throwWithStackTrace(
      metaAsync.error!,
      metaAsync.stackTrace ?? StackTrace.current,
    );
  } else {
    final snapshot = await ref.watch(myCoachesSWRMetaProvider.future);
    yield snapshot.data;
  }
});

final coachSubscriptionStatusProvider =
    FutureProvider.family<Map<String, dynamic>, int>((ref, linkId) async {
      final billing = ref.watch(sl.crmBillingServiceProvider);
      try {
        final status = await billing.getSubscriptionStatus(linkId);
        return status;
      } catch (_) {
        return const <String, dynamic>{};
      }
    });

final coachDisplayNameProvider =
    FutureProvider.family<String, String>((ref, coachId) async {
      final profileService = ref.watch(sl.profileServiceProvider);
      try {
        final profile = await profileService.fetchProfileById(coachId);
        final displayName = profile.displayName;
        if (displayName != null && displayName.trim().isNotEmpty) {
          return displayName;
        }
      } catch (_) {}
      return coachId;
    });

class MyCoachesScreen extends ConsumerWidget {
  const MyCoachesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncLinksMeta = ref.watch(myCoachesSWRMetaProvider);
    final env = ref.watch(activeTrainingEnvironmentProvider(null));
    final instrument = InstrumentTheme.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dims = UiDimensions.of(context);
    final hairline =
        (theme.brightness == Brightness.dark
                ? instrument.hairlineBorder
                : scheme.outlineVariant)
            .withValues(alpha: 0.65);

    return AssistantChatHost(
      builder: (context, openChat) {
        final l10n = AppLocalizations.of(context);
        return AmbientScaffoldShell(
          environment: env,
          appBar: PrimaryAppBar(
            title: l10n.myCoachesTitle,
            onTitleTap: openChat,
            actions: [
              IconButton(
                icon: const Icon(Icons.refresh),
                tooltip: l10n.refresh,
                onPressed: () => ref.invalidate(myCoachesSWRMetaProvider),
              ),
            ],
          ),
          body: asyncLinksMeta.when(
            skipLoadingOnRefresh: true,
            skipLoadingOnReload: true,
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => Center(
              child: Padding(
                padding: EdgeInsets.all(dims.pagePadding),
                child: Text(
                  l10n.genericErrorWithDetails(error.toString()),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            data: (snapshot) {
              final links = snapshot.data;
              final isOfflineFallback = snapshot.isOfflineFallback;
              void offlineRetry() => ref.invalidate(myCoachesSWRMetaProvider);

              Future<void> handleRefresh() async {
                try {
                  final refreshedSnapshot = await ref.refresh(
                    myCoachesSWRMetaProvider.future,
                  );
                  final refreshedLinks = refreshedSnapshot.data;
                  if (refreshedLinks.isNotEmpty) {
                    await Future.wait<void>(
                      refreshedLinks.map((link) {
                        ref.invalidate(
                          coachSubscriptionStatusProvider(link.id),
                        );
                        return ref
                            .read(
                              coachSubscriptionStatusProvider(link.id).future,
                            )
                            .then<void>((_) {}, onError: (_, __) {});
                      }),
                    );
                  }
                } catch (_) {}
              }

              if (links.isEmpty) {
                return InstrumentRefreshIndicator(
                  onRefresh: handleRefresh,
                  child: ListView(
                    physics: InstrumentRefreshIndicator.scrollPhysics,
                    padding: EdgeInsets.fromLTRB(
                      dims.pagePadding,
                      AmbientScaffoldShell.topContentInset(context),
                      dims.pagePadding,
                      AmbientScaffoldShell.bottomContentInset(context),
                    ),
                    children: [
                      if (isOfflineFallback)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: OfflineSnapshotPill(
                            savedAt: snapshot.savedAt,
                            busy: asyncLinksMeta.isRefreshing,
                            onRetry: offlineRetry,
                            margin: const EdgeInsets.only(bottom: 12),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 48),
                        child: Center(
                          child: Text(
                            l10n.myCoachesEmpty,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }
              final headerCount = isOfflineFallback ? 1 : 0;
              return InstrumentRefreshIndicator(
                onRefresh: handleRefresh,
                child: ListView.separated(
                  physics: InstrumentRefreshIndicator.scrollPhysics,
                  padding: EdgeInsets.fromLTRB(
                    dims.pagePadding,
                    AmbientScaffoldShell.topContentInset(context),
                    dims.pagePadding,
                    AmbientScaffoldShell.bottomContentInset(context),
                  ),
                  itemCount: links.length + headerCount,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    if (isOfflineFallback && index == 0) {
                      return Align(
                        alignment: Alignment.centerLeft,
                        child: OfflineSnapshotPill(
                          savedAt: snapshot.savedAt,
                          busy: asyncLinksMeta.isRefreshing,
                          onRetry: offlineRetry,
                        ),
                      );
                    }
                    final link = links[index - headerCount];
                    final hasChannel = (link.channelId ?? '').isNotEmpty;
                    final statusLower = link.status.toLowerCase();
                    final statusUpper = link.status.toUpperCase();
                    final statusAccent = switch (statusLower) {
                      'active' => instrument.successColor,
                      'accepted' => instrument.workingAura,
                      'pending' => instrument.moderateEffortColor,
                      'ended' || 'declined' || 'cancelled' || 'expired' =>
                        instrument.peakEffortColor,
                      _ => scheme.onSurfaceVariant,
                    };
                    final displayNameAsync = ref.watch(
                      coachDisplayNameProvider(link.coachId),
                    );
                    final coachTitle = displayNameAsync.when(
                      data: (value) => value,
                      loading: () => link.coachId,
                      error: (_, __) => link.coachId,
                    );
                    final subscriptionAsync = ref.watch(
                      coachSubscriptionStatusProvider(link.id),
                    );
                    final subActive = subscriptionAsync.maybeWhen(
                      data: (sub) => sub['active'] == true,
                      orElse: () => false,
                    );
                    final canCheckout =
                        link.isPlatformManaged &&
                        (statusLower == 'accepted' ||
                            (statusLower == 'active' && !subActive));

                    return InstrumentSurface(
                      tier: GlassTier.card,
                      accentColor: switch (statusLower) {
                        'active' => instrument.successColor,
                        'accepted' => instrument.workingAura,
                        'pending' => instrument.moderateEffortColor,
                        _ => null,
                      },
                      borderRadius: BorderRadius.circular(22),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              dims.cardPadding,
                              dims.cardPadding,
                              dims.cardPadding,
                              12,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            l10n.myCoachesEyebrow,
                                            style: InstrumentTheme.microLabel(
                                              context,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            coachTitle,
                                            style: theme.textTheme.titleMedium
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      statusUpper,
                                      style: InstrumentTheme.microLabel(
                                        context,
                                        color: statusAccent,
                                      ),
                                    ),
                                  ],
                                ),
                                if (!hasChannel) ...[
                                  const SizedBox(height: 8),
                                  Text(
                                    l10n.myCoachesChatPendingApproval,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                                if ((link.note ?? '').isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    l10n.myCoachesNoteLabel(link.note!),
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                                if (statusLower == 'accepted') ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    link.isOffPlatform
                                        ? 'Request accepted — chat with your coach to start; your coach will activate access.'
                                        : (link.expiresAt != null
                                            ? l10n.myCoachesApprovedPayBefore(
                                                DateFormat('MMM d, HH:mm')
                                                    .format(
                                                  link.expiresAt!.toLocal(),
                                                ),
                                              )
                                            : l10n.myCoachesApprovedCompletePayment),
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: instrument.workingAura,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 6),
                                subscriptionAsync.when(
                                  skipLoadingOnRefresh: true,
                                  skipLoadingOnReload: true,
                                  loading: () => Text(
                                    l10n.myCoachesSubscriptionLoading,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                  error: (error, _) => Text(
                                    l10n.myCoachesSubscriptionError(
                                      error.toString(),
                                    ),
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: instrument.peakEffortColor,
                                    ),
                                  ),
                                  data: (sub) {
                                    final active = sub['active'] == true;
                                    final validUntil = sub['valid_until']
                                        ?.toString();
                                    return Text(
                                      active
                                          ? (link.isOffPlatform &&
                                                  validUntil == null
                                              ? 'Active coaching'
                                              : l10n.myCoachesSubscriptionActiveUntil(
                                                  validUntil ??
                                                      l10n.myCoachesSubscriptionUnknownDate,
                                                ))
                                          : l10n.myCoachesSubscriptionInactive,
                                      style: InstrumentTheme.tabular(
                                        (theme.textTheme.bodySmall ??
                                                const TextStyle())
                                            .copyWith(
                                              color: active
                                                  ? instrument.successColor
                                                  : scheme.onSurfaceVariant,
                                              fontWeight: active
                                                  ? FontWeight.w600
                                                  : FontWeight.w400,
                                            ),
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                          Container(height: 1, color: hairline),
                          Padding(
                            padding: EdgeInsets.all(dims.cardPadding),
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                if (statusLower == 'active')
                                  InstrumentActionButton(
                                    label: l10n.analyticsLabel,
                                    icon: Icons.insights_outlined,
                                    variant: InstrumentActionVariant.secondary,
                                    onPressed: () {
                                      Navigator.of(context).pushNamed(
                                        RouteNames.coachAthleteDetail,
                                        arguments: link.athleteId,
                                      );
                                    },
                                  ),
                                InstrumentActionButton(
                                  label: l10n.chatLabel,
                                  icon: Icons.chat_bubble_outline,
                                  variant: InstrumentActionVariant.secondary,
                                  onPressed: hasChannel
                                      ? () {
                                          Navigator.of(context).pushNamed(
                                            RouteNames.coachChat,
                                            arguments: CoachChatScreenArgs(
                                              channelId: link.channelId!,
                                              title: coachTitle,
                                              peerUserId: link.coachId,
                                              peerDisplayName: coachTitle,
                                              viewerRole: 'athlete',
                                            ),
                                          );
                                        }
                                      : null,
                                ),
                                if (canCheckout)
                                  InstrumentActionButton(
                                    label: l10n.subscribeLabel,
                                    icon: Icons.credit_card_outlined,
                                    variant: InstrumentActionVariant.primary,
                                    onPressed: () async {
                                      await _startCheckoutForLink(
                                        context,
                                        ref,
                                        link.id,
                                      );
                                      ref.invalidate(myCoachesSWRMetaProvider);
                                      ref.invalidate(
                                        coachSubscriptionStatusProvider(
                                          link.id,
                                        ),
                                      );
                                    },
                                  ),
                                if (statusLower == 'pending' ||
                                    statusLower == 'accepted')
                                  InstrumentActionButton(
                                    label: l10n.cancel,
                                    icon: Icons.cancel_outlined,
                                    variant:
                                        InstrumentActionVariant.destructive,
                                    onPressed: () => _updateAthleteLinkStatus(
                                      context,
                                      ref,
                                      link.id,
                                      'cancelled',
                                    ),
                                  ),
                                if (statusLower == 'active')
                                  InstrumentActionButton(
                                    label: l10n.coachRelationshipsEndCoaching,
                                    icon: Icons.stop_circle_outlined,
                                    variant:
                                        InstrumentActionVariant.destructive,
                                    onPressed: () => _updateAthleteLinkStatus(
                                      context,
                                      ref,
                                      link.id,
                                      'ended',
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              );
            },
          ),
        );
      },
    );
  }
}

Future<void> _updateAthleteLinkStatus(
  BuildContext context,
  WidgetRef ref,
  int linkId,
  String targetStatus,
) async {
  try {
    final svc = ref.read(sl.crmRelationshipsServiceProvider);
    await svc.updateStatus(id: linkId, status: targetStatus);
    await UserAnalyticsService.instance.trackCoachingRelationshipEnded(
      linkId: linkId,
      endedBy: 'athlete',
      targetStatus: targetStatus,
    );
    ref.invalidate(myCoachesSWRMetaProvider);
    ref.invalidate(coachSubscriptionStatusProvider(linkId));
    if (context.mounted) {
      final l10n = AppLocalizations.of(context);
      showAppSnackBar(
        context,
        targetStatus == 'cancelled'
            ? l10n.myCoachesRequestCancelled
            : l10n.coachRelationshipsCoachingEnded,
      );
    }
  } catch (e) {
    if (context.mounted) {
      final l10n = AppLocalizations.of(context);
      final message = e is ApiException
          ? e.message
          : l10n.myCoachesFailedUpdateStatus(e.toString());
      showAppSnackBar(context, message, isError: true);
    }
  }
}

Future<void> _startCheckoutForLink(
  BuildContext context,
  WidgetRef ref,
  int linkId,
) async {
  try {
    final billing = ref.read(sl.crmBillingServiceProvider);
    final result = await billing.createCheckoutSession(linkId);
    final urlStr = (result['checkout_url'] ?? result['url'])?.toString();
    if (urlStr == null || urlStr.isEmpty) {
      if (context.mounted) {
        showAppSnackBar(
          context,
          AppLocalizations.of(context).myCoachesFailedCreateCheckout,
          isError: true,
        );
      }
      return;
    }
    final uri = Uri.tryParse(urlStr);
    if (uri == null) {
      if (context.mounted) {
        showAppSnackBar(
          context,
          AppLocalizations.of(context).invalidCheckoutUrl,
          isError: true,
        );
      }
      return;
    }
    final canLaunch = await canLaunchUrl(uri);
    if (!canLaunch) {
      if (context.mounted) {
        showAppSnackBar(
          context,
          AppLocalizations.of(context).cannotOpenCheckoutUrl,
          isError: true,
        );
      }
      return;
    }
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (e) {
    if (context.mounted) {
      final message = e is ApiException
          ? e.message
          : AppLocalizations.of(context).myCoachesFailedStartCheckout(
              e.toString(),
            );
      showAppSnackBar(context, message, isError: true);
    }
  }
}
