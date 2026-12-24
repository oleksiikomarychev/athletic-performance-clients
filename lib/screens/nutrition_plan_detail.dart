import 'dart:async';

import 'package:flutter/material.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/providers/interface_maker_provider.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/src/api/nutrition_api.dart';
import 'package:workout_app/src/widgets/snack_utils.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/assistant_chat_host.dart';
import 'package:workout_app/widgets/instrument_metric_matrix.dart';
import 'package:workout_app/widgets/instrument_modal.dart';
import 'package:workout_app/widgets/instrument_surface.dart';
import 'package:workout_app/widgets/offline_snapshot_pill.dart';
import 'package:workout_app/widgets/primary_app_bar.dart';

import 'nutrition_plan_create.dart';

class NutritionPlanDetail extends StatefulWidget {
  final Map<String, dynamic> sessionData;

  const NutritionPlanDetail({super.key, required this.sessionData});

  @override
  State<NutritionPlanDetail> createState() => _NutritionPlanDetailState();
}

class _NutritionPlanDetailState extends State<NutritionPlanDetail> {
  late Map<String, dynamic> _sessionData;
  StreamSubscription<SwrSnapshot<Map<String, dynamic>?>>? _sessionSub;
  int _loadGeneration = 0;
  bool _isOfflineFallback = false;
  bool _isRefreshing = false;
  DateTime? _savedAt;

  @override
  void initState() {
    super.initState();
    _sessionData = Map<String, dynamic>.from(widget.sessionData);
    _loadSession();
  }

  @override
  void dispose() {
    _loadGeneration++;
    _sessionSub?.cancel();
    super.dispose();
  }

  void _loadSession({bool isRetry = false}) {
    final sessionId = _sessionData['session_id']?.toString() ?? '';
    if (sessionId.isEmpty) return;

    final prevSub = _sessionSub;
    _sessionSub = null;
    if (prevSub != null) {
      unawaited(prevSub.cancel());
    }
    if (!mounted) return;

    final generation = ++_loadGeneration;
    if (isRetry) {
      setState(() {
        _isRefreshing = true;
      });
    }

    _sessionSub = NutritionApi.getSessionSWRWithMeta(sessionId).listen(
      (snapshot) {
        if (!mounted || generation != _loadGeneration) return;
        setState(() {
          if (snapshot.data != null && snapshot.data!.isNotEmpty) {
            _sessionData = snapshot.data!;
          }
          _isOfflineFallback = snapshot.isOfflineFallback;
          _savedAt = snapshot.savedAt;
          if (!snapshot.fromCache || snapshot.isOfflineFallback) {
            _isRefreshing = false;
          }
        });
      },
      onError: (_) {
        if (!mounted || generation != _loadGeneration) return;
        setState(() {
          _isRefreshing = false;
        });
      },
      onDone: () {
        if (mounted && generation == _loadGeneration && _isRefreshing) {
          setState(() {
            _isRefreshing = false;
          });
        }
      },
    );
  }

  Future<void> _deleteSession() async {
    final l10n = AppLocalizations.of(context);
    final instrument = InstrumentTheme.of(context);
    final confirmed = await showInstrumentDialog<bool>(
      context: context,
      eyebrow: l10n.destructiveActionEyebrow,
      title: l10n.deleteSessionTitle,
      message: l10n.deleteSessionConfirm,
      accentColor: instrument.peakEffortColor,
      actions: [
        InstrumentActionButton(
          label: l10n.cancel,
          variant: InstrumentActionVariant.secondary,
          onPressed: () => Navigator.pop(context, false),
        ),
        InstrumentActionButton(
          label: l10n.delete,
          variant: InstrumentActionVariant.destructive,
          onPressed: () => Navigator.pop(context, true),
        ),
      ],
    );

    if (confirmed == true) {
      try {
        final sessionId = _sessionData['session_id']?.toString() ?? '';
        await NutritionApi.deleteSession(sessionId);
        if (!mounted) return;
        showAppSnackBar(context, l10n.sessionDeletedSuccess);
        Navigator.pop(context);
      } catch (e) {
        if (!mounted) return;
        showAppSnackBar(context, l10n.genericError('$e'), isError: true);
      }
    }
  }

  Future<void> _editSession() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) =>
            NutritionPlanCreate(initialPlan: _sessionData),
      ),
    );
    if (result != null && mounted) {
      Navigator.pop(context, result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final entries = _sessionData['entries'] as List<dynamic>? ?? const [];

    return AssistantChatHost(
      contextBuilder: () async => {
        'screen': 'nutrition_plan_detail',
        'entities': {
          'session_id': _sessionData['session_id']?.toString(),
          'user_id': _sessionData['user_id']?.toString(),
          'entries_count': entries.length,
        },
      },
      builder: (context, openChat) {
        final topInset = AmbientScaffoldShell.topContentInset(context);
        final bottomInset = AmbientScaffoldShell.bottomContentInset(context);

        return AmbientScaffoldShell(
          appBar: PrimaryAppBar(
            title: l10n.nutritionSessionTitle(
              _sessionData['session_id']?.toString() ?? '—',
            ),
            onTitleTap: openChat,
            showBack: true,
            actions: [
              IconButton(
                icon: const Icon(Icons.edit_outlined),
                tooltip: l10n.editSessionTooltip,
                onPressed: _editSession,
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline_rounded),
                tooltip: l10n.deleteSessionTooltip,
                onPressed: _deleteSession,
              ),
            ],
          ),
          body: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              topInset + 8,
              16,
              bottomInset + 24,
            ),
            children: [
              if (_isOfflineFallback)
                Align(
                  alignment: Alignment.centerLeft,
                  child: OfflineSnapshotPill(
                    savedAt: _savedAt,
                    busy: _isRefreshing,
                    onRetry: () => _loadSession(isRetry: true),
                    margin: const EdgeInsets.only(bottom: 12),
                  ),
                ),
              _SessionTelemetryCard(
                sessionData: _sessionData,
                entries: entries,
                l10n: l10n,
              ),
              const SizedBox(height: 14),
              _NutritionEntriesModule(entries: entries, l10n: l10n),
            ],
          ),
        );
      },
    );
  }
}

class _SessionTelemetryCard extends StatelessWidget {
  final Map<String, dynamic> sessionData;
  final List<dynamic> entries;
  final AppLocalizations l10n;

  const _SessionTelemetryCard({
    required this.sessionData,
    required this.entries,
    required this.l10n,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);

    final macroCells = _buildMacroSummaryCells(context);
    final dateRaw = sessionData['date']?.toString();
    final dateText = (dateRaw != null && dateRaw.isNotEmpty)
        ? dateRaw.split('T').first
        : 'N/A';

    return InstrumentSurface(
      tier: GlassTier.hero,
      accentColor: instrument.deloadAura,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.nutritionSessionTelemetryEyebrow,
                  style: InstrumentTheme.microLabel(
                    context,
                    color: instrument.deloadAura,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  l10n.nutritionSessionTitle(
                    sessionData['session_id']?.toString() ?? '—',
                  ),
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          if (macroCells != null) ...[
            Container(height: 1, color: instrument.hairlineBorder),
            InstrumentMetricMatrix(
              cells: macroCells,
              accentColor: instrument.deloadAura,
            ),
          ],
          Container(height: 1, color: instrument.hairlineBorder),
          _TelemetryLineRow(
            label: l10n.nutritionEntriesLabel,
            value: '${entries.length}',
          ),
          Container(height: 1, color: instrument.hairlineBorder),
          _TelemetryLineRow(label: l10n.dateLabel, value: dateText),
          if (sessionData['workout_id'] != null) ...[
            Container(height: 1, color: instrument.hairlineBorder),
            _TelemetryLineRow(
              label: l10n.workoutIdLabel,
              value: '#${sessionData['workout_id']}',
            ),
          ],
          if (sessionData['applied_plan_workout_id'] != null) ...[
            Container(height: 1, color: instrument.hairlineBorder),
            _TelemetryLineRow(
              label: l10n.appliedPlanWorkoutIdLabel,
              value: '#${sessionData['applied_plan_workout_id']}',
              mutedValue: scheme.onSurfaceVariant,
            ),
          ],
        ],
      ),
    );
  }

  List<InstrumentMetricCellData>? _buildMacroSummaryCells(
    BuildContext context,
  ) {
    double? kcal = _sumNumericField(['kcal', 'calories']);
    double? protein = _sumNumericField(['protein', 'proteins', 'protein_g']);
    double? fat = _sumNumericField(['fat', 'fats', 'fat_g']);
    double? carbs = _sumNumericField(['carbs', 'carbohydrates', 'carbs_g']);

    if (kcal == null && protein == null && fat == null && carbs == null) {
      return null;
    }

    final instrument = InstrumentTheme.of(context);
    String fmt(double? v, String unit) {
      if (v == null) return '—';
      final s = v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);
      return unit.isEmpty ? s : '$s$unit';
    }

    final l10n = AppLocalizations.of(context);
    return [
      InstrumentMetricCellData(
        slot: MetricSlot.tonnage,
        label: l10n.kcalUpperLabel,
        value: fmt(kcal, ''),
        valueColor: instrument.stormAura,
      ),
      InstrumentMetricCellData(
        slot: MetricSlot.peakIntensity,
        label: l10n.proteinUpperLabel,
        value: fmt(protein, 'g'),
        valueColor: instrument.deloadAura,
      ),
      InstrumentMetricCellData(
        slot: MetricSlot.avgRpe,
        label: l10n.fatUpperLabel,
        value: fmt(fat, 'g'),
        valueColor: instrument.moderateEffortColor,
      ),
      InstrumentMetricCellData(
        slot: MetricSlot.setsCount,
        label: l10n.carbUpperLabel,
        value: fmt(carbs, 'g'),
        valueColor: instrument.workingAura,
      ),
    ];
  }

  double? _sumNumericField(List<String> keys) {
    double? total;
    for (final raw in entries) {
      if (raw is! Map) continue;
      for (final key in keys) {
        final v = raw[key];
        final parsed = v is num ? v.toDouble() : double.tryParse('$v');
        if (parsed != null) {
          total = (total ?? 0) + parsed;
          break;
        }
      }
    }
    if (total != null) return total;
    for (final key in keys) {
      final v = sessionData[key];
      final parsed = v is num ? v.toDouble() : double.tryParse('$v');
      if (parsed != null) return parsed;
    }
    return null;
  }
}

class _TelemetryLineRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? mutedValue;

  const _TelemetryLineRow({
    required this.label,
    required this.value,
    this.mutedValue,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 4,
        children: [
          Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w500,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Text(
            value,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: mutedValue ?? scheme.onSurface,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _NutritionEntriesModule extends StatelessWidget {
  final List<dynamic> entries;
  final AppLocalizations l10n;

  const _NutritionEntriesModule({required this.entries, required this.l10n});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);

    return InstrumentSurface(
      tier: GlassTier.card,
      enableTilt: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.nutritionIntakeLogEyebrow(entries.length.toString()),
                  style: InstrumentTheme.microLabel(context).copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  l10n.nutritionEntriesLabel,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          Container(height: 1, color: instrument.hairlineBorder),
          if (entries.isEmpty)
            Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                l10n.nutritionNoEntries,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            )
          else
            for (int i = 0; i < entries.length; i++) ...[
              if (i > 0) Container(height: 1, color: instrument.hairlineBorder),
              _NutritionEntryRow(
                entryMap: Map<String, dynamic>.from(entries[i] as Map),
                l10n: l10n,
              ),
            ],
        ],
      ),
    );
  }
}

class _NutritionEntryRow extends StatelessWidget {
  final Map<String, dynamic> entryMap;
  final AppLocalizations l10n;

  const _NutritionEntryRow({required this.entryMap, required this.l10n});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);
    final typeText = entryMap['type']?.toString() ?? 'Unknown';
    final dosageText =
        '${entryMap['dosage'] ?? 0} ${entryMap['unit'] ?? ''}'.trim();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            entryMap['name']?.toString() ?? 'Unknown',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(
                '${l10n.typeLabel}: $typeText',
                style: InstrumentTheme.microLabel(
                  context,
                  color: instrument.workingAura,
                ),
              ),
              Text(
                '${l10n.dosageLabel}: $dosageText',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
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
