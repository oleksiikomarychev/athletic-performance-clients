import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workout_app/config/api_config.dart';
import 'package:workout_app/config/cache_groups.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/config/theme/ui_dimensions.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/models/workout_session.dart';
import 'package:workout_app/providers/providers.dart';
import 'package:workout_app/screens/session_log_screen.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/assistant_chat_host.dart';
import 'package:workout_app/widgets/empty_state.dart';
import 'package:workout_app/widgets/error_message.dart';
import 'package:workout_app/widgets/loading_indicator.dart';
import 'package:workout_app/widgets/offline_snapshot_pill.dart';
import 'package:workout_app/widgets/primary_app_bar.dart';
import 'package:workout_app/widgets/session_instrument_card.dart';

List<WorkoutSession> _parseSessionsResponse(dynamic data) {
  if (data is List) {
    return data
        .whereType<Map<String, dynamic>>()
        .map(WorkoutSession.fromJson)
        .toList();
  }
  if (data is Map<String, dynamic>) {
    return [WorkoutSession.fromJson(data)];
  }
  return <WorkoutSession>[];
}

List<WorkoutSession> _selectCompletedSessions(List<WorkoutSession> items) {
  final completed = items
      .where(
        (s) => s.status.toLowerCase() == 'completed' || s.finishedAt != null,
      )
      .toList();
  completed.sort((a, b) => b.startedAt.compareTo(a.startedAt));
  return completed.take(20).toList();
}

/// Metadata-aware SWR stream mirroring [sessionsHistorySWRProvider] /
/// [allSessionsHistorySWRProvider] on identical cache keys and TTLs so the
/// screen performs a single HTTP request per load while surfacing real
/// offline-fallback status and timestamps in [OfflineSnapshotPill].
final _sessionHistorySnapshotProvider = StreamProvider.autoDispose
    .family<SwrSnapshot<List<WorkoutSession>>, int?>((ref, workoutId) {
  final apiClient = ref.watch(apiClientProvider);
  final endpoint = workoutId != null
      ? ApiConfig.getSessionHistoryEndpoint(workoutId.toString())
      : ApiConfig.getAllSessionsHistoryEndpoint();
  final ttlSeconds = workoutId != null ? 600 : 900;
  final groups = workoutId != null
      ? <String>[
          CacheGroups.workoutsHistory,
          CacheGroups.workoutsHistoryById(workoutId),
          CacheGroups.sessionsByWorkout(workoutId),
        ]
      : const <String>[
          CacheGroups.workoutsHistoryAll,
          CacheGroups.sessionsAll,
        ];

  return apiClient
      .getSWRWithMeta(
        endpoint,
        context: workoutId != null
            ? 'WorkoutSessionService.listSessionsSWR'
            : 'WorkoutSessionService.listAllSessionsSWR',
        ttlSeconds: ttlSeconds,
        groups: groups,
      )
      .map(
        (snapshot) => SwrSnapshot<List<WorkoutSession>>(
          data: _selectCompletedSessions(_parseSessionsResponse(snapshot.data)),
          fromCache: snapshot.fromCache,
          isExpired: snapshot.isExpired,
          isOfflineFallback: snapshot.isOfflineFallback,
          savedAt: snapshot.savedAt,
          lastError: snapshot.lastError,
        ),
      );
});

class SessionHistoryScreen extends ConsumerStatefulWidget {
  const SessionHistoryScreen({super.key});

  @override
  ConsumerState<SessionHistoryScreen> createState() =>
      _SessionHistoryScreenState();
}

class _SessionHistoryScreenState extends ConsumerState<SessionHistoryScreen> {
  final TextEditingController _workoutIdController = TextEditingController();
  int? _filterWorkoutId;

  @override
  void dispose() {
    _workoutIdController.dispose();
    super.dispose();
  }

  Future<void> _handleLoadTapped() async {
    final raw = _workoutIdController.text.trim();
    final workoutId = raw.isEmpty ? null : int.tryParse(raw);
    setState(() {
      _filterWorkoutId = workoutId;
    });
  }

  void _handleRetry() {
    ref.invalidate(_sessionHistorySnapshotProvider(_filterWorkoutId));
  }

  Future<void> _handleRefresh() async {
    ref.invalidate(_sessionHistorySnapshotProvider(_filterWorkoutId));
    try {
      await ref.read(
        _sessionHistorySnapshotProvider(_filterWorkoutId).future,
      );
    } catch (_) {
      // Cold-cache failure is rendered via ErrorMessage; warm-cache failure
      // surfaces through OfflineSnapshotPill.
    }
  }

  @override
  Widget build(BuildContext context) {
    final dimensions = UiDimensions.of(context);
    final snapshotAsync = ref.watch(
      _sessionHistorySnapshotProvider(_filterWorkoutId),
    );

    return AssistantChatHost(
      contextBuilder: () async => {
        'screen': 'session_history',
        'entities': {'filter_workout_id': _filterWorkoutId},
      },
      builder: (context, openChat) {
        final l10n = AppLocalizations.of(context);
        return AmbientScaffoldShell(
          appBar: PrimaryAppBar(
            title: l10n.sessionHistoryTitle,
            onTitleTap: openChat,
            showBack: true,
          ),
          body: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  dimensions.pagePadding,
                  AmbientScaffoldShell.topContentInset(context),
                  dimensions.pagePadding,
                  dimensions.pagePadding,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _workoutIdController,
                        keyboardType: TextInputType.number,
                        style: InstrumentTheme.tabular(
                          Theme.of(context).textTheme.bodyMedium ??
                              const TextStyle(),
                        ),
                        decoration: InstrumentTheme.inputDecoration(
                          context,
                          labelText: l10n.workoutIdLabel,
                          prefixIcon: const Icon(Icons.tag),
                        ),
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        onSubmitted: (_) => _handleLoadTapped(),
                      ),
                    ),
                    SizedBox(width: dimensions.rowGap),
                    SizedBox(
                      width: 48,
                      height: 48,
                      child: IconButton.filledTonal(
                        tooltip: l10n.loadSessionsLabel,
                        style: IconButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          tapTargetSize: MaterialTapTargetSize.padded,
                        ),
                        icon: const Icon(Icons.search),
                        onPressed: _handleLoadTapped,
                      ),
                    ),
                    const SizedBox(width: 4),
                    SizedBox(
                      width: 48,
                      height: 48,
                      child: IconButton(
                        tooltip: l10n.clearFilterLabel,
                        style: IconButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          tapTargetSize: MaterialTapTargetSize.padded,
                        ),
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _workoutIdController.clear();
                          setState(() => _filterWorkoutId = null);
                        },
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: snapshotAsync.when(
                  skipLoadingOnReload: true,
                  loading: () => const LoadingIndicator(),
                  error: (err, _) => ErrorMessage(
                    message: l10n.errorLoadingHistory('$err'),
                    onRetry: _handleRetry,
                  ),
                  data: (snapshot) {
                    final sessions = snapshot.data;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (snapshot.isOfflineFallback)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: OfflineSnapshotPill(
                              savedAt: snapshot.savedAt,
                              busy: snapshotAsync.isRefreshing,
                              onRetry: _handleRetry,
                              margin: EdgeInsets.fromLTRB(
                                dimensions.pagePadding,
                                0,
                                dimensions.pagePadding,
                                dimensions.rowGap,
                              ),
                            ),
                          ),
                        Expanded(
                          child: RefreshIndicator(
                            onRefresh: _handleRefresh,
                            child: sessions.isEmpty
                                ? CustomScrollView(
                                    physics:
                                        const AlwaysScrollableScrollPhysics(),
                                    slivers: [
                                      SliverFillRemaining(
                                        hasScrollBody: false,
                                        child: EmptyState(
                                          icon: Icons.history,
                                          title: l10n.noSessionsFound,
                                          description:
                                              l10n.tryChangingYourFilter,
                                        ),
                                      ),
                                    ],
                                  )
                                : ListView.separated(
                                    physics:
                                        const AlwaysScrollableScrollPhysics(),
                                    padding: EdgeInsets.fromLTRB(
                                      dimensions.pagePadding,
                                      0,
                                      dimensions.pagePadding,
                                      MediaQuery.paddingOf(context).bottom +
                                          dimensions.pagePadding,
                                    ),
                                    itemCount: sessions.length,
                                    separatorBuilder: (_, __) =>
                                        SizedBox(height: dimensions.rowGap),
                                    itemBuilder: (context, index) {
                                      final session = sessions[index];
                                      return SessionInstrumentCard(
                                        session: session,
                                        onTap: () {
                                          Navigator.of(context).push(
                                            MaterialPageRoute(
                                              builder: (_) => SessionLogScreen(
                                                session: session,
                                              ),
                                            ),
                                          );
                                        },
                                      );
                                    },
                                  ),
                          ),
                        ),
                      ],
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
