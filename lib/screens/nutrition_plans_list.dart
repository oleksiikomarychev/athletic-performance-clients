import 'dart:async';

import 'package:flutter/material.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/src/api/nutrition_api.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/assistant_chat_host.dart';
import 'package:workout_app/widgets/empty_state.dart';
import 'package:workout_app/widgets/error_message.dart';
import 'package:workout_app/widgets/instrument_modal.dart';
import 'package:workout_app/widgets/instrument_refresh_indicator.dart';
import 'package:workout_app/widgets/instrument_surface.dart';
import 'package:workout_app/widgets/loading_indicator.dart';
import 'package:workout_app/widgets/offline_snapshot_pill.dart';
import 'package:workout_app/widgets/primary_app_bar.dart';

import 'nutrition_plan_create.dart';
import 'nutrition_plan_detail.dart';

class NutritionPlansList extends StatefulWidget {
  const NutritionPlansList({super.key});

  @override
  State<NutritionPlansList> createState() => _NutritionPlansListState();
}

class _NutritionPlansListState extends State<NutritionPlansList> {
  List<Map<String, dynamic>> _sessions = [];
  StreamSubscription<SwrSnapshot<List<Map<String, dynamic>>>>? _sessionsSub;
  int _loadGeneration = 0;
  bool _isLoading = true;
  bool _isRefreshing = false;
  bool _isOfflineFallback = false;
  DateTime? _savedAt;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadSessions();
  }

  @override
  void dispose() {
    _loadGeneration++;
    _sessionsSub?.cancel();
    super.dispose();
  }

  Future<void> _loadSessions({
    bool showSpinner = true,
    bool awaitCompletion = false,
  }) async {
    final prevSub = _sessionsSub;
    _sessionsSub = null;
    if (prevSub != null) {
      unawaited(prevSub.cancel());
    }
    if (!mounted) return;

    final generation = ++_loadGeneration;
    setState(() {
      if (showSpinner && _sessions.isEmpty) {
        _isLoading = true;
        _errorMessage = null;
      } else {
        _isRefreshing = true;
      }
    });

    final completer = awaitCompletion ? Completer<void>() : null;
    void finish() {
      if (completer != null && !completer.isCompleted) {
        completer.complete();
      }
    }

    _sessionsSub = NutritionApi.getAllSessionsSWRWithMeta().listen(
      (snapshot) {
        if (!mounted || generation != _loadGeneration) return;
        setState(() {
          _sessions = snapshot.data;
          _isLoading = false;
          _errorMessage = null;
          _isOfflineFallback = snapshot.isOfflineFallback;
          _savedAt = snapshot.savedAt;
          if (!snapshot.fromCache || snapshot.isOfflineFallback) {
            _isRefreshing = false;
          }
        });
      },
      onError: (Object e) {
        if (!mounted || generation != _loadGeneration) {
          finish();
          return;
        }
        setState(() {
          _isRefreshing = false;
          if (_sessions.isEmpty) {
            _isLoading = false;
            _errorMessage = e.toString();
          }
        });
        finish();
      },
      onDone: () {
        if (mounted && generation == _loadGeneration && _isRefreshing) {
          setState(() {
            _isRefreshing = false;
          });
        }
        finish();
      },
    );

    if (completer != null) {
      await completer.future;
    }
  }

  Future<void> _refreshSessions() async {
    await _loadSessions(showSpinner: false, awaitCompletion: true);
  }

  Future<void> _createSession() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const NutritionPlanCreate()),
    );
    if (result != null) {
      await _refreshSessions();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AssistantChatHost(
      contextBuilder: () async => {
        'screen': 'nutrition_plans_list',
        'entities': {'sessions_count': _sessions.length},
      },
      builder: (context, openChat) {
        return AmbientScaffoldShell(
          appBar: PrimaryAppBar(
            title: l10n.nutritionSessionsTitle,
            onTitleTap: openChat,
            actions: [
              IconButton(
                onPressed: _createSession,
                icon: const Icon(Icons.add_rounded),
                tooltip: l10n.createSessionTooltip,
              ),
            ],
          ),
          body: InstrumentRefreshIndicator(
            onRefresh: _refreshSessions,
            child: _buildBody(context, l10n),
          ),
        );
      },
    );
  }

  Widget _buildBody(BuildContext context, AppLocalizations l10n) {
    final topInset = AmbientScaffoldShell.topContentInset(context);
    final bottomInset = AmbientScaffoldShell.bottomContentInset(context);

    if (_isLoading && _sessions.isEmpty) {
      return Padding(
        padding: EdgeInsets.only(top: topInset, bottom: bottomInset),
        child: const LoadingIndicator(),
      );
    }

    if (_errorMessage != null && _sessions.isEmpty) {
      return Padding(
        padding: EdgeInsets.only(top: topInset, bottom: bottomInset),
        child: ErrorMessage(
          message: l10n.failedToLoadNutritionSessions('$_errorMessage'),
          onRetry: _loadSessions,
        ),
      );
    }

    if (_sessions.isEmpty) {
      return ListView(
        physics: InstrumentRefreshIndicator.scrollPhysics,
        padding: EdgeInsets.fromLTRB(16, topInset + 24, 16, bottomInset + 24),
        children: [
          if (_isOfflineFallback)
            Align(
              alignment: Alignment.centerLeft,
              child: OfflineSnapshotPill(
                savedAt: _savedAt,
                busy: _isRefreshing,
                onRetry: _refreshSessions,
                margin: const EdgeInsets.only(bottom: 12),
              ),
            ),
          EmptyState(
            icon: Icons.restaurant_rounded,
            title: l10n.nutritionSessionsEmpty,
            description: l10n.nutritionSessionsEmptyDesc,
            action: InstrumentActionButton(
              label: l10n.createSessionButton,
              icon: Icons.add_rounded,
              onPressed: _createSession,
            ),
          ),
        ],
      );
    }

    final headerCount = _isOfflineFallback ? 1 : 0;
    return ListView.separated(
      physics: InstrumentRefreshIndicator.scrollPhysics,
      padding: EdgeInsets.fromLTRB(16, topInset + 8, 16, bottomInset + 24),
      itemCount: _sessions.length + headerCount,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        if (_isOfflineFallback && index == 0) {
          return Align(
            alignment: Alignment.centerLeft,
            child: OfflineSnapshotPill(
              savedAt: _savedAt,
              busy: _isRefreshing,
              onRetry: _refreshSessions,
            ),
          );
        }
        final session = _sessions[index - headerCount];
        return _NutritionSessionCard(
          session: session,
          l10n: l10n,
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => NutritionPlanDetail(sessionData: session),
              ),
            ).then((_) => _refreshSessions());
          },
        );
      },
    );
  }
}

class _NutritionSessionCard extends StatelessWidget {
  final Map<String, dynamic> session;
  final AppLocalizations l10n;
  final VoidCallback onTap;

  const _NutritionSessionCard({
    required this.session,
    required this.l10n,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);
    final entries = session['entries'] as List<dynamic>? ?? const [];
    final dateRaw = session['date']?.toString();
    final dateLabel = (dateRaw != null && dateRaw.isNotEmpty)
        ? dateRaw.split('T').first
        : l10n.nutritionUnscheduled;
    final sessionIdLabel = session['session_id']?.toString() ?? '—';
    final workoutId = session['workout_id'];

    return InstrumentSurface(
      tier: GlassTier.card,
      padding: const EdgeInsets.all(16),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.nutritionDateEyebrow(dateLabel),
                  style: InstrumentTheme.microLabel(
                    context,
                    color: instrument.deloadAura,
                  ).copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            l10n.nutritionSessionTitle(sessionIdLabel),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 12),
          Container(height: 1, color: instrument.hairlineBorder),
          const SizedBox(height: 10),
          Wrap(
            spacing: 16,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(
                l10n.entriesCount(entries.length),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (workoutId != null)
                Text(
                  '${l10n.workoutIdLabel} #$workoutId',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
