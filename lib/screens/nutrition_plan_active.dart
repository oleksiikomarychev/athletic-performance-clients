import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/models/applied_calendar_plan.dart';
import 'package:workout_app/providers/interface_maker_provider.dart';
import 'package:workout_app/providers/plan_providers.dart';
import 'package:workout_app/screens/nutrition_plan_create.dart';
import 'package:workout_app/screens/nutrition_plans_list.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/src/api/nutrition_api.dart';
import 'package:workout_app/src/widgets/snack_utils.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/assistant_chat_host.dart';
import 'package:workout_app/widgets/empty_state.dart';
import 'package:workout_app/widgets/error_message.dart';
import 'package:workout_app/widgets/instrument_metric_matrix.dart';
import 'package:workout_app/widgets/instrument_modal.dart';
import 'package:workout_app/widgets/instrument_surface.dart';
import 'package:workout_app/widgets/loading_indicator.dart';
import 'package:workout_app/widgets/offline_snapshot_pill.dart';
import 'package:workout_app/widgets/primary_app_bar.dart';

final nutritionDailyOverviewSWRMetaProvider =
    StreamProvider.autoDispose<SwrSnapshot<Map<String, dynamic>?>>((ref) {
      return NutritionApi.getNutritionOverviewSWRWithMeta();
    });

final nutritionDailyOverviewProvider =
    Provider.autoDispose<AsyncValue<Map<String, dynamic>?>>((ref) {
      return ref
          .watch(nutritionDailyOverviewSWRMetaProvider)
          .whenData((snapshot) => snapshot.data);
    });

class NutritionPlanActive extends ConsumerWidget {
  const NutritionPlanActive({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activePlanAsync = ref.watch(activeAppliedPlanSWRProvider);
    final overviewMetaAsync = ref.watch(nutritionDailyOverviewSWRMetaProvider);
    final activePlanSnapshot = activePlanAsync.asData?.value;
    final overviewMeta = overviewMetaAsync.asData?.value;
    final overviewSnapshot = overviewMeta?.data;
    final isOverviewOffline = overviewMeta?.isOfflineFallback ?? false;
    final overviewSavedAt = overviewMeta?.savedAt;

    final overviewTarget = _asMap(overviewSnapshot?['target']);
    final actualTotals = _asMap(overviewSnapshot?['actual_totals']);
    final remainingTotals = _asMap(overviewSnapshot?['remaining']);

    return AssistantChatHost(
      contextBuilder: () async => {
        'screen': 'nutrition_plan_active',
        'plan_name': activePlanSnapshot?.calendarPlan.name,
        'has_nutrition_plan':
            activePlanSnapshot?.calendarPlan.nutritionPlan?.isNotEmpty ?? false,
        'has_overview': overviewSnapshot != null,
        if (overviewTarget != null) 'daily_target': overviewTarget,
        if (actualTotals != null) 'actual_totals': actualTotals,
      },
      builder: (context, openChat) {
        final l10n = AppLocalizations.of(context);
        final topInset = AmbientScaffoldShell.topContentInset(context);
        final bottomInset = AmbientScaffoldShell.bottomContentInset(context);

        Future<void> handleEditTarget() => _openEditTargetDialog(
          context: context,
          ref: ref,
          overviewTarget: overviewTarget,
          planNutrition: activePlanSnapshot?.calendarPlan.nutritionPlan,
          sourcePlanId: activePlanSnapshot?.calendarPlanId,
        );

        void handleRetry() {
          ref.invalidate(activeAppliedPlanSWRProvider);
          ref.invalidate(nutritionDailyOverviewSWRMetaProvider);
        }

        Future<void> handleLogEntry() async {
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const NutritionPlanCreate(),
            ),
          );
          ref.invalidate(nutritionDailyOverviewSWRMetaProvider);
        }

        Future<void> handleOpenDiary() async {
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const NutritionPlansList(),
            ),
          );
          ref.invalidate(nutritionDailyOverviewSWRMetaProvider);
        }

        Widget? buildOfflinePill() {
          if (!isOverviewOffline) return null;
          return Align(
            alignment: Alignment.centerLeft,
            child: OfflineSnapshotPill(
              savedAt: overviewSavedAt,
              busy: overviewMetaAsync.isRefreshing,
              onRetry: handleRetry,
              margin: const EdgeInsets.only(bottom: 12),
            ),
          );
        }

        Widget buildContent(AppliedCalendarPlan? activePlan) {
          final planNutrition = activePlan?.calendarPlan.nutritionPlan;
          final hasPlanNutrition =
              planNutrition != null && planNutrition.isNotEmpty;
          final hasOverview = overviewSnapshot != null;
          final offlinePill = buildOfflinePill();

          if (!hasOverview && activePlan == null) {
            return ListView(
              padding: EdgeInsets.fromLTRB(
                16,
                topInset + 8,
                16,
                bottomInset + 24,
              ),
              children: [
                if (offlinePill != null) offlinePill,
                EmptyState(
                  icon: Icons.calendar_today_outlined,
                  title: l10n.noActiveCalendarPlan,
                  description: l10n.nutritionApplyPlanPrompt,
                ),
                const SizedBox(height: 14),
                _UnifiedActionsSurface(
                  onEditTarget: handleEditTarget,
                  onLogEntry: handleLogEntry,
                  onOpenDiary: handleOpenDiary,
                ),
              ],
            );
          }

          if (!hasOverview && !hasPlanNutrition) {
            return ListView(
              padding: EdgeInsets.fromLTRB(
                16,
                topInset + 8,
                16,
                bottomInset + 24,
              ),
              children: [
                if (offlinePill != null) offlinePill,
                EmptyState(
                  icon: Icons.restaurant_menu_rounded,
                  title: l10n.noNutritionPlanConfigured,
                  description: l10n.nutritionNoGuidelines,
                ),
                const SizedBox(height: 14),
                _UnifiedActionsSurface(
                  onEditTarget: handleEditTarget,
                  onLogEntry: handleLogEntry,
                  onOpenDiary: handleOpenDiary,
                ),
              ],
            );
          }

          final targetCells = overviewTarget != null
              ? _extractTargetCells(context, overviewTarget)
              : (hasPlanNutrition
                    ? _extractMacroCells(context, planNutrition)
                    : const <InstrumentMetricCellData>[]);
          final actualCells = actualTotals != null
              ? _extractTotalsCells(context, actualTotals)
              : const <InstrumentMetricCellData>[];
          final remainingCells = remainingTotals != null
              ? _extractTotalsCells(
                  context,
                  remainingTotals,
                  highlightNegative: true,
                )
              : const <InstrumentMetricCellData>[];

          final sections = hasPlanNutrition
              ? planNutrition.entries
                    .where((e) => !_isMacroSummaryKey(e.key))
                    .toList(growable: false)
              : const <MapEntry<String, dynamic>>[];
          final targetNotes = overviewTarget?['notes']?.toString().trim();
          final overviewDate = overviewSnapshot?['date']?.toString().trim();
          final entriesCount = _parseNum(actualTotals?['entries_count'])?.toInt();

          return ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              topInset + 8,
              16,
              bottomInset + 24,
            ),
            children: [
              if (offlinePill != null) offlinePill,
              _UnifiedNutritionOverviewCard(
                title:
                    activePlan?.calendarPlan.name ??
                    l10n.activeNutritionPlanTitle,
                overviewDate: overviewDate,
                entriesCount: entriesCount,
                targetCells: targetCells,
                actualCells: actualCells,
                remainingCells: remainingCells,
                onEditTarget: handleEditTarget,
                onLogEntry: handleLogEntry,
                onOpenDiary: handleOpenDiary,
              ),
              if (targetNotes != null && targetNotes.isNotEmpty) ...[
                const SizedBox(height: 14),
                _NutritionSectionCard(
                  sectionKey: l10n.nutritionActiveTargetEyebrow,
                  value: targetNotes,
                ),
              ],
              if (sections.isNotEmpty) const SizedBox(height: 14),
              for (int i = 0; i < sections.length; i++) ...[
                _NutritionSectionCard(
                  sectionKey: sections[i].key,
                  value: sections[i].value,
                ),
                if (i < sections.length - 1) const SizedBox(height: 12),
              ],
            ],
          );
        }

        return AmbientScaffoldShell(
          appBar: PrimaryAppBar(
            title: l10n.activeNutritionPlanTitle,
            onTitleTap: openChat,
            showBack: true,
            actions: [
              IconButton(
                onPressed: handleEditTarget,
                icon: const Icon(Icons.tune_rounded),
                tooltip: l10n.edit,
              ),
            ],
          ),
          body: activePlanAsync.when(
            skipLoadingOnReload: true,
            loading: () {
              if (overviewSnapshot != null) {
                return buildContent(null);
              }
              return Padding(
                padding: EdgeInsets.only(top: topInset, bottom: bottomInset),
                child: const LoadingIndicator(),
              );
            },
            error: (error, _) {
              if (overviewSnapshot != null) {
                return buildContent(null);
              }
              return Padding(
                padding: EdgeInsets.only(top: topInset, bottom: bottomInset),
                child: ErrorMessage(
                  message: l10n.genericError('$error'),
                  onRetry: handleRetry,
                ),
              );
            },
            data: buildContent,
          ),
        );
      },
    );
  }

  static Future<void> _openEditTargetDialog({
    required BuildContext context,
    required WidgetRef ref,
    required Map<String, dynamic>? overviewTarget,
    required Map<String, dynamic>? planNutrition,
    required int? sourcePlanId,
  }) async {
    double? readInitial(
      String targetKey,
      List<String> planKeys,
    ) {
      final fromTarget = _parseNum(overviewTarget?[targetKey]);
      if (fromTarget != null) return fromTarget.toDouble();
      if (planNutrition != null) {
        for (final entry in planNutrition.entries) {
          if (planKeys.contains(entry.key.toLowerCase())) {
            final parsed = _parseNum(entry.value);
            if (parsed != null) return parsed.toDouble();
          }
        }
      }
      return null;
    }

    final initialCalories = readInitial('daily_calories', const ['kcal', 'calories']);
    final initialProteins = readInitial(
      'daily_proteins_g',
      const ['protein', 'proteins', 'protein_g'],
    );
    final initialFats = readInitial(
      'daily_fats_g',
      const ['fat', 'fats', 'fat_g'],
    );
    final initialCarbs = readInitial(
      'daily_carbs_g',
      const ['carbs', 'carbohydrates', 'carbs_g'],
    );
    final initialNotes = overviewTarget?['notes']?.toString() ?? '';

    String formatInitial(double? value) =>
        value == null ? '' : _formatNumber(value);
    double parseNonNegative(String raw) {
      final parsed = double.tryParse(raw.trim().replaceAll(',', '.')) ?? 0.0;
      return parsed < 0 ? 0.0 : parsed;
    }

    final draft = _NutritionTargetDraft(
      calories: formatInitial(initialCalories),
      proteins: formatInitial(initialProteins),
      fats: formatInitial(initialFats),
      carbs: formatInitial(initialCarbs),
      notes: initialNotes,
    );
    final saving = ValueNotifier<bool>(false);

    final l10n = AppLocalizations.of(context);
    final instrument = InstrumentTheme.of(context);

    final saved = await showInstrumentDialog<bool>(
      context: context,
      eyebrow: l10n.nutritionActiveTargetEyebrow,
      title: l10n.activeNutritionPlanTitle,
      accentColor: instrument.deloadAura,
      content: _NutritionTargetFormFields(draft: draft),
      actionsBuilder: (dialogContext) => [
        ValueListenableBuilder<bool>(
          valueListenable: saving,
          builder: (_, isSaving, _) => InstrumentActionButton(
            label: l10n.cancel,
            variant: InstrumentActionVariant.secondary,
            onPressed: isSaving
                ? null
                : () => Navigator.of(dialogContext).pop(false),
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: saving,
          builder: (_, isSaving, _) => InstrumentActionButton(
            key: const ValueKey('nutrition_save_target_button'),
            label: l10n.save,
            variant: InstrumentActionVariant.primary,
            accentColor: instrument.deloadAura,
            loading: isSaving,
            onPressed: isSaving
                ? null
                : () async {
                    saving.value = true;
                    try {
                      final notesText = draft.notes.trim();
                      await NutritionApi.upsertNutritionTarget(
                        dailyCalories: parseNonNegative(draft.calories),
                        dailyProteinsG: parseNonNegative(draft.proteins),
                        dailyFatsG: parseNonNegative(draft.fats),
                        dailyCarbsG: parseNonNegative(draft.carbs),
                        sourcePlanId: sourcePlanId,
                        notes: notesText.isEmpty ? null : notesText,
                      );
                      if (dialogContext.mounted) {
                        Navigator.of(dialogContext).pop(true);
                      }
                    } catch (e) {
                      saving.value = false;
                      if (context.mounted) {
                        showAppSnackBar(
                          context,
                          AppLocalizations.of(context).genericError('$e'),
                          isError: true,
                        );
                      }
                    }
                  },
          ),
        ),
      ],
    );

    if (saved == true) {
      ref.invalidate(nutritionDailyOverviewSWRMetaProvider);
    }
  }

  static Map<String, dynamic>? _asMap(dynamic value) {
    if (value is Map) {
      return Map<String, dynamic>.from(value);
    }
    return null;
  }

  static num? _parseNum(dynamic raw) {
    if (raw is num) return raw;
    if (raw is String) return num.tryParse(raw.trim().replaceAll(',', '.'));
    return null;
  }

  static String _formatNumber(num value) {
    final rounded = (value * 10).round() / 10;
    if (rounded == rounded.truncateToDouble()) {
      return rounded.toInt().toString();
    }
    return rounded.toStringAsFixed(1);
  }

  static bool _isMacroSummaryKey(String rawKey) {
    final k = rawKey.toLowerCase();
    return k == 'kcal' ||
        k == 'calories' ||
        k == 'protein' ||
        k == 'proteins' ||
        k == 'protein_g' ||
        k == 'fat' ||
        k == 'fats' ||
        k == 'fat_g' ||
        k == 'carbs' ||
        k == 'carbohydrates' ||
        k == 'carbs_g';
  }

  static List<InstrumentMetricCellData> _extractTargetCells(
    BuildContext context,
    Map<String, dynamic> target,
  ) {
    final l10n = AppLocalizations.of(context);
    final instrument = InstrumentTheme.of(context);
    final kcal = _parseNum(target['daily_calories']);
    final protein = _parseNum(target['daily_proteins_g']);
    final fat = _parseNum(target['daily_fats_g']);
    final carbs = _parseNum(target['daily_carbs_g']);

    return [
      InstrumentMetricCellData(
        slot: MetricSlot.tonnage,
        label: l10n.kcalUpperLabel,
        value: kcal != null ? _formatNumber(kcal) : '—',
        valueColor: instrument.stormAura,
      ),
      InstrumentMetricCellData(
        slot: MetricSlot.peakIntensity,
        label: l10n.proteinUpperLabel,
        value: protein != null ? '${_formatNumber(protein)}g' : '—',
        valueColor: instrument.deloadAura,
      ),
      InstrumentMetricCellData(
        slot: MetricSlot.avgRpe,
        label: l10n.fatUpperLabel,
        value: fat != null ? '${_formatNumber(fat)}g' : '—',
        valueColor: instrument.moderateEffortColor,
      ),
      InstrumentMetricCellData(
        slot: MetricSlot.setsCount,
        label: l10n.carbUpperLabel,
        value: carbs != null ? '${_formatNumber(carbs)}g' : '—',
        valueColor: instrument.workingAura,
      ),
    ];
  }

  static List<InstrumentMetricCellData> _extractTotalsCells(
    BuildContext context,
    Map<String, dynamic> totals, {
    bool highlightNegative = false,
  }) {
    final l10n = AppLocalizations.of(context);
    final instrument = InstrumentTheme.of(context);
    final kcal = _parseNum(totals['calories']);
    final protein = _parseNum(totals['proteins_g']);
    final fat = _parseNum(totals['fats_g']);
    final carbs = _parseNum(totals['carbs_g']);

    Color pickColor(num? v, Color normal) {
      if (highlightNegative && v != null && v < 0) {
        return instrument.peakEffortColor;
      }
      return normal;
    }

    return [
      InstrumentMetricCellData(
        slot: MetricSlot.tonnage,
        label: l10n.kcalUpperLabel,
        value: kcal != null ? _formatNumber(kcal) : '—',
        valueColor: pickColor(kcal, instrument.stormAura),
      ),
      InstrumentMetricCellData(
        slot: MetricSlot.peakIntensity,
        label: l10n.proteinUpperLabel,
        value: protein != null ? '${_formatNumber(protein)}g' : '—',
        valueColor: pickColor(protein, instrument.deloadAura),
      ),
      InstrumentMetricCellData(
        slot: MetricSlot.avgRpe,
        label: l10n.fatUpperLabel,
        value: fat != null ? '${_formatNumber(fat)}g' : '—',
        valueColor: pickColor(fat, instrument.moderateEffortColor),
      ),
      InstrumentMetricCellData(
        slot: MetricSlot.setsCount,
        label: l10n.carbUpperLabel,
        value: carbs != null ? '${_formatNumber(carbs)}g' : '—',
        valueColor: pickColor(carbs, instrument.workingAura),
      ),
    ];
  }

  static List<InstrumentMetricCellData> _extractMacroCells(
    BuildContext context,
    Map<String, dynamic> source,
  ) {
    String? pickValue(List<String> keys) {
      for (final entry in source.entries) {
        if (keys.contains(entry.key.toLowerCase()) && entry.value != null) {
          final parsed = _parseNum(entry.value);
          return parsed != null ? _formatNumber(parsed) : entry.value.toString();
        }
      }
      return null;
    }

    final kcal = pickValue(const ['kcal', 'calories']);
    final protein = pickValue(const ['protein', 'proteins', 'protein_g']);
    final fat = pickValue(const ['fat', 'fats', 'fat_g']);
    final carbs = pickValue(const ['carbs', 'carbohydrates', 'carbs_g']);

    if (kcal == null && protein == null && fat == null && carbs == null) {
      return const [];
    }

    final l10n = AppLocalizations.of(context);
    final instrument = InstrumentTheme.of(context);
    return [
      InstrumentMetricCellData(
        slot: MetricSlot.tonnage,
        label: l10n.kcalUpperLabel,
        value: kcal ?? '—',
        valueColor: instrument.stormAura,
      ),
      InstrumentMetricCellData(
        slot: MetricSlot.peakIntensity,
        label: l10n.proteinUpperLabel,
        value: protein != null ? '${protein}g' : '—',
        valueColor: instrument.deloadAura,
      ),
      InstrumentMetricCellData(
        slot: MetricSlot.avgRpe,
        label: l10n.fatUpperLabel,
        value: fat != null ? '${fat}g' : '—',
        valueColor: instrument.moderateEffortColor,
      ),
      InstrumentMetricCellData(
        slot: MetricSlot.setsCount,
        label: l10n.carbUpperLabel,
        value: carbs != null ? '${carbs}g' : '—',
        valueColor: instrument.workingAura,
      ),
    ];
  }
}

class _UnifiedNutritionOverviewCard extends StatelessWidget {
  final String title;
  final String? overviewDate;
  final int? entriesCount;
  final List<InstrumentMetricCellData> targetCells;
  final List<InstrumentMetricCellData> actualCells;
  final List<InstrumentMetricCellData> remainingCells;
  final VoidCallback onEditTarget;
  final VoidCallback onLogEntry;
  final VoidCallback onOpenDiary;

  const _UnifiedNutritionOverviewCard({
    required this.title,
    required this.overviewDate,
    required this.entriesCount,
    required this.targetCells,
    required this.actualCells,
    required this.remainingCells,
    required this.onEditTarget,
    required this.onLogEntry,
    required this.onOpenDiary,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final instrument = InstrumentTheme.of(context);

    final eyebrowText = (overviewDate != null && overviewDate!.isNotEmpty)
        ? '${l10n.nutritionActiveTargetEyebrow} · $overviewDate'
        : l10n.nutritionActiveTargetEyebrow;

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
                  eyebrowText,
                  style: InstrumentTheme.tabular(
                    InstrumentTheme.microLabel(
                      context,
                      color: instrument.deloadAura,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  title,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          if (targetCells.isNotEmpty) ...[
            Container(height: 1, color: instrument.hairlineBorder),
            InstrumentMetricMatrix(
              cells: targetCells,
              accentColor: instrument.deloadAura,
            ),
          ],
          if (actualCells.isNotEmpty) ...[
            Container(height: 1, color: instrument.hairlineBorder),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Text(
                    l10n.actualUpperLabel,
                    style: InstrumentTheme.microLabel(
                      context,
                      color: instrument.workingAura,
                    ),
                  ),
                  if (entriesCount != null)
                    Text(
                      '$entriesCount ${l10n.nutritionEntriesLabel.toLowerCase()}',
                      style: InstrumentTheme.tabular(
                        InstrumentTheme.microLabel(context),
                      ),
                    ),
                ],
              ),
            ),
            InstrumentMetricMatrix(
              cells: actualCells,
              accentColor: instrument.workingAura,
            ),
          ],
          if (remainingCells.isNotEmpty) ...[
            Container(height: 1, color: instrument.hairlineBorder),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
              child: Text(
                'REMAINING',
                style: InstrumentTheme.microLabel(
                  context,
                  color: instrument.stormAura,
                ),
              ),
            ),
            InstrumentMetricMatrix(
              cells: remainingCells,
              accentColor: instrument.stormAura,
            ),
          ],
          Container(height: 1, color: instrument.hairlineBorder),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: _NutritionQuickActionsWrap(
              onEditTarget: onEditTarget,
              onLogEntry: onLogEntry,
              onOpenDiary: onOpenDiary,
            ),
          ),
        ],
      ),
    );
  }
}

class _UnifiedActionsSurface extends StatelessWidget {
  final VoidCallback onEditTarget;
  final VoidCallback onLogEntry;
  final VoidCallback onOpenDiary;

  const _UnifiedActionsSurface({
    required this.onEditTarget,
    required this.onLogEntry,
    required this.onOpenDiary,
  });

  @override
  Widget build(BuildContext context) {
    final instrument = InstrumentTheme.of(context);
    return InstrumentSurface(
      tier: GlassTier.card,
      accentColor: instrument.deloadAura,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: _NutritionQuickActionsWrap(
        onEditTarget: onEditTarget,
        onLogEntry: onLogEntry,
        onOpenDiary: onOpenDiary,
      ),
    );
  }
}

class _NutritionQuickActionsWrap extends StatelessWidget {
  final VoidCallback onEditTarget;
  final VoidCallback onLogEntry;
  final VoidCallback onOpenDiary;

  const _NutritionQuickActionsWrap({
    required this.onEditTarget,
    required this.onLogEntry,
    required this.onOpenDiary,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final instrument = InstrumentTheme.of(context);

    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        InstrumentSelectablePill(
          key: const ValueKey('nutrition_log_entry_button'),
          label: l10n.createSessionButton,
          icon: Icons.add_rounded,
          selected: true,
          bordered: false,
          accentColor: instrument.deloadAura,
          onTap: onLogEntry,
        ),
        InstrumentSelectablePill(
          key: const ValueKey('nutrition_open_diary_button'),
          label: l10n.nutritionSessionsTitle,
          icon: Icons.history_rounded,
          selected: false,
          bordered: false,
          accentColor: instrument.workingAura,
          onTap: onOpenDiary,
        ),
        InstrumentSelectablePill(
          key: const ValueKey('nutrition_edit_target_button'),
          label: l10n.edit,
          icon: Icons.tune_rounded,
          selected: false,
          bordered: false,
          accentColor: instrument.stormAura,
          onTap: onEditTarget,
        ),
      ],
    );
  }
}

class _NutritionTargetDraft {
  String calories;
  String proteins;
  String fats;
  String carbs;
  String notes;

  _NutritionTargetDraft({
    required this.calories,
    required this.proteins,
    required this.fats,
    required this.carbs,
    required this.notes,
  });
}

class _NutritionTargetFormFields extends StatefulWidget {
  final _NutritionTargetDraft draft;

  const _NutritionTargetFormFields({required this.draft});

  @override
  State<_NutritionTargetFormFields> createState() =>
      _NutritionTargetFormFieldsState();
}

class _NutritionTargetFormFieldsState
    extends State<_NutritionTargetFormFields> {
  late final TextEditingController _caloriesController;
  late final TextEditingController _proteinsController;
  late final TextEditingController _fatsController;
  late final TextEditingController _carbsController;
  late final TextEditingController _notesController;

  @override
  void initState() {
    super.initState();
    _caloriesController = TextEditingController(text: widget.draft.calories);
    _proteinsController = TextEditingController(text: widget.draft.proteins);
    _fatsController = TextEditingController(text: widget.draft.fats);
    _carbsController = TextEditingController(text: widget.draft.carbs);
    _notesController = TextEditingController(text: widget.draft.notes);
  }

  @override
  void dispose() {
    _caloriesController.dispose();
    _proteinsController.dispose();
    _fatsController.dispose();
    _carbsController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final inputStyle = InstrumentTheme.tabular(
      Theme.of(context).textTheme.bodyLarge ?? const TextStyle(),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('nutrition_target_calories_field'),
          controller: _caloriesController,
          onChanged: (v) => widget.draft.calories = v,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: inputStyle,
          decoration: InputDecoration(labelText: l10n.kcalUpperLabel),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey('nutrition_target_proteins_field'),
          controller: _proteinsController,
          onChanged: (v) => widget.draft.proteins = v,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: inputStyle,
          decoration: InputDecoration(
            labelText: '${l10n.proteinUpperLabel} (g)',
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey('nutrition_target_fats_field'),
          controller: _fatsController,
          onChanged: (v) => widget.draft.fats = v,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: inputStyle,
          decoration: InputDecoration(labelText: '${l10n.fatUpperLabel} (g)'),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey('nutrition_target_carbs_field'),
          controller: _carbsController,
          onChanged: (v) => widget.draft.carbs = v,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: inputStyle,
          decoration: InputDecoration(labelText: '${l10n.carbUpperLabel} (g)'),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey('nutrition_target_notes_field'),
          controller: _notesController,
          onChanged: (v) => widget.draft.notes = v,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'Notes'),
        ),
      ],
    );
  }
}

class _NutritionSectionCard extends StatelessWidget {
  final String sectionKey;
  final dynamic value;

  const _NutritionSectionCard({
    required this.sectionKey,
    required this.value,
  });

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
                  AppLocalizations.of(context).nutritionModuleEyebrow,
                  style: InstrumentTheme.microLabel(context),
                ),
                const SizedBox(height: 4),
                Text(
                  sectionKey,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          Container(height: 1, color: instrument.hairlineBorder),
          if (value is Map)
            _buildMapEntries(context, Map<String, dynamic>.from(value as Map))
          else
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                value?.toString() ?? 'N/A',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMapEntries(BuildContext context, Map<String, dynamic> map) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);
    final entries = map.entries.toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (int i = 0; i < entries.length; i++) ...[
          if (i > 0) Container(height: 1, color: instrument.hairlineBorder),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 4,
              children: [
                Text(
                  entries[i].key,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  entries[i].value?.toString() ?? 'N/A',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
