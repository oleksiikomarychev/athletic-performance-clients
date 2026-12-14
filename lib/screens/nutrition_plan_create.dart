import 'package:flutter/material.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/src/api/nutrition_api.dart';
import 'package:workout_app/src/widgets/snack_utils.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/assistant_chat_host.dart';
import 'package:workout_app/widgets/instrument_modal.dart';
import 'package:workout_app/widgets/instrument_surface.dart';
import 'package:workout_app/widgets/loading_indicator.dart';
import 'package:workout_app/widgets/primary_app_bar.dart';

class NutritionPlanCreate extends StatefulWidget {
  final Map<String, dynamic>? initialPlan;

  const NutritionPlanCreate({super.key, this.initialPlan});

  @override
  State<NutritionPlanCreate> createState() => _NutritionPlanCreateState();
}

class _NutritionPlanCreateState extends State<NutritionPlanCreate> {
  final _formKey = GlobalKey<FormState>();

  late final String _sessionId;
  late final bool _isEditing;
  int? _workoutId;
  int? _appliedPlanWorkoutId;

  List<Map<String, dynamic>> _foodList = [];
  List<Map<String, dynamic>> _supplementList = [];
  List<Map<String, dynamic>> _medicationList = [];
  List<Map<String, dynamic>> _selectedEntries = [];
  final Set<String> _expandedCategories = {'food'};

  bool _isLoading = false;
  bool _isLoadingItems = false;
  DateTime _selectedDate = DateTime.now();

  int? _parseOptionalInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  @override
  void initState() {
    super.initState();
    final rawSessionId = widget.initialPlan?['session_id']?.toString().trim();
    if (rawSessionId != null && rawSessionId.isNotEmpty) {
      _isEditing = true;
      _sessionId = rawSessionId;
    } else {
      _isEditing = false;
      _sessionId = DateTime.now().millisecondsSinceEpoch.toString();
    }
    _workoutId = _parseOptionalInt(widget.initialPlan?['workout_id']);
    _appliedPlanWorkoutId = _parseOptionalInt(
      widget.initialPlan?['applied_plan_workout_id'],
    );
    final rawDate = widget.initialPlan?['date']?.toString();
    if (rawDate != null && rawDate.isNotEmpty) {
      final parsed = DateTime.tryParse(rawDate);
      if (parsed != null) _selectedDate = parsed;
    }
    final rawEntries = widget.initialPlan?['entries'];
    if (rawEntries is List) {
      _selectedEntries = rawEntries
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    }
    _loadItems();
  }

  Future<void> _loadItems() async {
    setState(() => _isLoadingItems = true);

    try {
      final food = await NutritionApi.getAllFood();
      final supplements = await NutritionApi.getAllSupplements();
      final medications = await NutritionApi.getAllMedications();

      if (mounted) {
        setState(() {
          _foodList = food;
          _supplementList = supplements;
          _medicationList = medications;
          _isLoadingItems = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoadingItems = false);
        showAppSnackBar(
          context,
          AppLocalizations.of(context).errorLoadingItems('$e'),
          isError: true,
        );
      }
    }
  }

  Future<void> _addEntry(Map<String, dynamic> item, String type) async {
    final l10n = AppLocalizations.of(context);
    final dosageController = TextEditingController(
      text: item['dosage']?.toString() ?? '',
    );

    final result = await showInstrumentDialog<bool>(
      context: context,
      eyebrow: type.toUpperCase(),
      title: l10n.addItemTitle(
        item['name']?.toString() ?? l10n.itemGenericName,
      ),
      content: TextField(
        controller: dosageController,
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
        decoration: InstrumentTheme.inputDecoration(
          context,
          labelText: l10n.dosageWithUnitLabel(item['unit']?.toString() ?? ''),
          hintText: item['dosage']?.toString(),
        ),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
      ),
      actions: [
        InstrumentActionButton(
          label: l10n.cancel,
          variant: InstrumentActionVariant.secondary,
          onPressed: () => Navigator.pop(context, false),
        ),
        InstrumentActionButton(
          label: l10n.addLabel,
          icon: Icons.add_rounded,
          onPressed: () => Navigator.pop(context, true),
        ),
      ],
    );

    if (result == true && mounted) {
      final newDosage = double.tryParse(
        dosageController.text.trim().replaceAll(',', '.'),
      );
      if (newDosage != null && newDosage > 0) {
        setState(() {
          _selectedEntries.add({...item, 'type': type, 'dosage': newDosage});
        });
      }
    }

    dosageController.dispose();
  }

  void _removeEntry(int index) {
    setState(() {
      _selectedEntries.removeAt(index);
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
    );
    if (picked != null) {
      setState(() => _selectedDate = picked);
    }
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();

    if (!(_formKey.currentState?.validate() ?? true)) {
      return;
    }

    if (_selectedEntries.isEmpty) {
      showAppSnackBar(
        context,
        AppLocalizations.of(context).nutritionAddAtLeastOneEntry,
        isError: true,
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      final date = _selectedDate.toIso8601String();

      final Map<String, dynamic>? result;
      if (_isEditing) {
        result = await NutritionApi.updateSession(
          _sessionId,
          entries: _selectedEntries,
          workoutId: _workoutId,
          appliedPlanWorkoutId: _appliedPlanWorkoutId,
          date: date,
        );
      } else {
        result = await NutritionApi.createSession(
          sessionId: _sessionId,
          entries: _selectedEntries,
          workoutId: _workoutId,
          appliedPlanWorkoutId: _appliedPlanWorkoutId,
          date: date,
        );
      }

      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      showAppSnackBar(
        context,
        _isEditing
            ? l10n.nutritionSessionUpdated
            : l10n.nutritionSessionCreated,
      );
      Navigator.pop(context, result);
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        AppLocalizations.of(context).genericError('$e'),
        isError: true,
      );
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AssistantChatHost(
      contextBuilder: () async => {
        'screen': 'nutrition_plan_create',
        'is_editing': _isEditing,
        'entities': {
          'selected_entries_count': _selectedEntries.length,
          if (_workoutId != null) 'workout_id': _workoutId,
        },
      },
      builder: (context, openChat) {
        final l10n = AppLocalizations.of(context);
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final instrument = InstrumentTheme.of(context);
        final topInset = AmbientScaffoldShell.topContentInset(context);
        final bottomInset = AmbientScaffoldShell.bottomContentInset(context);
        final formattedDate =
            _selectedDate.toLocal().toString().split(' ').first;

        return AmbientScaffoldShell(
          appBar: PrimaryAppBar(
            title: _isEditing
                ? l10n.nutritionEditSession
                : l10n.nutritionCreateSession,
            onTitleTap: openChat,
            showBack: true,
            actions: [
              IconButton(
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: _isLoading ? null : _save,
                icon: const Icon(Icons.check_rounded),
                tooltip: l10n.save,
              ),
            ],
          ),
          body: Form(
            key: _formKey,
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                16,
                topInset + 8,
                16,
                bottomInset + 28,
              ),
              children: [
                _NutritionFormCard(
                  eyebrow: l10n.nutritionStepSessionEyebrow,
                  title: l10n.sessionConfigurationTitle,
                  flushBody: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      InkWell(
                        onTap: _pickDate,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 52),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        l10n.dateLabel,
                                        style: InstrumentTheme.microLabel(
                                          context,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        formattedDate,
                                        style: theme.textTheme.bodyLarge
                                            ?.copyWith(
                                              fontWeight: FontWeight.w600,
                                              fontFeatures: const [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(
                                  Icons.calendar_today_outlined,
                                  size: 20,
                                  color: instrument.workingAura,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (_workoutId != null) ...[
                        Container(height: 1, color: instrument.hairlineBorder),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 12,
                            runSpacing: 4,
                            children: [
                              Text(
                                l10n.workoutIdLabel,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                              Text(
                                '#$_workoutId',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _NutritionFormCard(
                  eyebrow: l10n.nutritionStepSelectedIntakeEyebrow(
                    _selectedEntries.length.toString(),
                  ),
                  title: l10n.selectedEntriesTitle,
                  accentColor: instrument.deloadAura,
                  flushBody: true,
                  child: _selectedEntries.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(20),
                          child: Text(
                            l10n.nutritionNoEntriesSelected,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (int i = 0; i < _selectedEntries.length; i++) ...[
                              if (i > 0)
                                Container(
                                  height: 1,
                                  color: instrument.hairlineBorder,
                                ),
                              _SelectedEntryRow(
                                item: _selectedEntries[i],
                                onRemove: () => _removeEntry(i),
                              ),
                            ],
                          ],
                        ),
                ),
                const SizedBox(height: 14),
                _NutritionFormCard(
                  eyebrow: l10n.nutritionStepCatalogEyebrow,
                  title: l10n.availableItemsTitle,
                  flushBody: true,
                  child: _isLoadingItems
                      ? const Padding(
                          padding: EdgeInsets.all(20),
                          child: LoadingIndicator(),
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildCollapsibleCategory(
                              context,
                              title: l10n.foodLabel,
                              items: _foodList,
                              type: 'food',
                              isFirst: true,
                            ),
                            _buildCollapsibleCategory(
                              context,
                              title: l10n.supplementsLabel,
                              items: _supplementList,
                              type: 'supplement',
                            ),
                            _buildCollapsibleCategory(
                              context,
                              title: l10n.medicationsLabel,
                              items: _medicationList,
                              type: 'medication',
                            ),
                          ],
                        ),
                ),
                const SizedBox(height: 16),
                InstrumentActionButton(
                  label: _isEditing
                      ? l10n.updateSession
                      : l10n.createSessionButton,
                  icon: Icons.check_rounded,
                  expanded: true,
                  loading: _isLoading,
                  onPressed: _isLoading ? null : _save,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCollapsibleCategory(
    BuildContext context, {
    required String title,
    required List<Map<String, dynamic>> items,
    required String type,
    bool isFirst = false,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);
    final expanded = _expandedCategories.contains(type);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!isFirst) Container(height: 1, color: instrument.hairlineBorder),
        InkWell(
          onTap: () {
            setState(() {
              if (expanded) {
                _expandedCategories.remove(type);
              } else {
                _expandedCategories.add(type);
              }
            });
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    '${items.length}',
                    style: InstrumentTheme.microLabel(context).copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    expanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (expanded) ...[
          Container(height: 1, color: instrument.hairlineBorder),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Text(
                AppLocalizations.of(context).nutritionNoItemsAvailable,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            )
          else
            for (int i = 0; i < items.length; i++) ...[
              if (i > 0) Container(height: 1, color: instrument.hairlineBorder),
              _CatalogItemRow(
                item: items[i],
                onAdd: () => _addEntry(items[i], type),
              ),
            ],
        ],
      ],
    );
  }
}

class _NutritionFormCard extends StatelessWidget {
  final String eyebrow;
  final String title;
  final Widget child;
  final Color? accentColor;
  final bool flushBody;

  const _NutritionFormCard({
    required this.eyebrow,
    required this.title,
    required this.child,
    this.accentColor,
    this.flushBody = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final instrument = InstrumentTheme.of(context);

    return InstrumentSurface(
      tier: GlassTier.card,
      accentColor: accentColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  eyebrow,
                  style: InstrumentTheme.microLabel(
                    context,
                    color: accentColor,
                  ).copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          Container(height: 1, color: instrument.hairlineBorder),
          if (flushBody)
            child
          else
            Padding(padding: const EdgeInsets.all(16), child: child),
        ],
      ),
    );
  }
}

class _SelectedEntryRow extends StatelessWidget {
  final Map<String, dynamic> item;
  final VoidCallback onRemove;

  const _SelectedEntryRow({required this.item, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item['name']?.toString() ?? 'Unknown',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${item['type']} · ${item['dosage']} ${item['unit'] ?? ''}'
                      .trim(),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: IconButton(
              icon: Icon(
                Icons.remove_circle_outline_rounded,
                color: instrument.peakEffortColor,
              ),
              tooltip: AppLocalizations.of(context).removeEntryTooltip,
              onPressed: onRemove,
            ),
          ),
        ],
      ),
    );
  }
}

class _CatalogItemRow extends StatelessWidget {
  final Map<String, dynamic> item;
  final VoidCallback onAdd;

  const _CatalogItemRow({required this.item, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);

    return InkWell(
      onTap: onAdd,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item['name']?.toString() ?? 'Unknown',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${item['dosage'] ?? '—'} ${item['unit'] ?? ''}'.trim(),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: IconButton(
                icon: Icon(
                  Icons.add_circle_outline_rounded,
                  color: instrument.workingAura,
                ),
                tooltip: AppLocalizations.of(context).addEntryTooltip,
                onPressed: onAdd,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
