import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:workout_app/models/calendar_plan.dart';
import 'package:workout_app/screens/user_profile_screen.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/config/theme/responsive.dart';
import 'package:workout_app/config/theme/ui_dimensions.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/widgets/primary_app_bar.dart';
import 'package:workout_app/widgets/responsive_container.dart';
import 'package:workout_app/widgets/loading_indicator.dart';
import 'package:workout_app/widgets/error_message.dart';
import 'package:workout_app/widgets/empty_state.dart';
import 'package:workout_app/widgets/assistant_chat_host.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/instrument_refresh_indicator.dart';
import 'package:workout_app/widgets/instrument_surface.dart';
import 'package:workout_app/widgets/scroll_depth_item.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workout_app/providers/plan_catalog_provider.dart';
import 'package:workout_app/services/instrument_haptics.dart';
import 'package:workout_app/services/service_locator.dart';
import 'package:workout_app/config/api_config.dart';
import 'package:workout_app/widgets/plan_catalog_filters.dart';
import 'package:workout_app/widgets/calendar_plan_card.dart';
import 'package:workout_app/widgets/offline_snapshot_pill.dart';
import 'package:workout_app/config/cache_groups.dart';
import 'calendar_plan_create.dart';
import 'calendar_plan_detail.dart';

class CalendarPlansScreen extends ConsumerStatefulWidget {
  const CalendarPlansScreen({super.key});

  @override
  ConsumerState<CalendarPlansScreen> createState() =>
      _CalendarPlansScreenState();
}

class _CalendarPlansScreenState extends ConsumerState<CalendarPlansScreen> {
  static const double _collapseScrollDistance = 84.0;
  static const double _compactPillMinHeight = 48.0;

  final _search = TextEditingController();
  final _searchFocusNode = FocusNode();
  final _scrollController = ScrollController();
  final _collapseProgress = ValueNotifier<double>(0.0);
  final _zoneTopY = ValueNotifier<double>(0.0);
  final _zoneBottomY = ValueNotifier<double>(0.0);
  final _headerKey = GlobalKey();

  double? _measuredExpandedHeaderHeight;
  double _cachedExpandedHeight = 0.0;
  double _cachedCompactBottomY = 0.0;
  double _cachedTopInsetCompact = 0.0;
  bool _disableAnimations = false;
  bool _measureScheduled = false;
  int? _openingPlanId;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _searchFocusNode.addListener(_onSearchFocusChanged);
  }

  void _onScroll() {
    final offset = _scrollController.hasClients
        ? _scrollController.offset.clamp(0.0, double.infinity)
        : 0.0;
    final t = _disableAnimations
        ? (offset > 24.0 ? 1.0 : 0.0)
        : (offset / _collapseScrollDistance).clamp(0.0, 1.0);
    _collapseProgress.value = t;
    _syncZoneBounds(t);
  }

  void _onSearchFocusChanged() {
    if (!_searchFocusNode.hasFocus) return;
    if (!_scrollController.hasClients || _scrollController.offset <= 1.0) {
      return;
    }
    if (_disableAnimations) {
      _scrollController.jumpTo(0);
      return;
    }
    _scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  void _syncZoneBounds(double t) {
    final nextTopY = _cachedTopInsetCompact + 6.0;
    if ((nextTopY - _zoneTopY.value).abs() > 0.25) {
      _zoneTopY.value = nextTopY;
    }
    final currentBottom =
        lerpDouble(_cachedExpandedHeight, _cachedCompactBottomY, t) ??
        _cachedCompactBottomY;
    final nextBottomY = currentBottom + 20.0;
    if ((nextBottomY - _zoneBottomY.value).abs() > 0.25) {
      _zoneBottomY.value = nextBottomY;
    }
  }

  void _scheduleExpandedHeaderMeasure() {
    if (_measureScheduled) return;
    _measureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureScheduled = false;
      if (!mounted) return;
      if (_collapseProgress.value > 0.02) return;
      final renderObject = _headerKey.currentContext?.findRenderObject();
      if (renderObject is! RenderBox || !renderObject.hasSize) return;
      final measured = renderObject.size.height;
      final previous = _measuredExpandedHeaderHeight;
      if (previous == null || (measured - previous).abs() > 0.5) {
        setState(() {
          _measuredExpandedHeaderHeight = measured;
        });
      }
    });
  }

  Future<Map<String, dynamic>?> _buildChatContext() async {
    final plans = (ref.read(planCatalogProvider).page.items)
        .map(
          (p) => <String, dynamic>{
            'id': p.id,
            'name': p.name,
            'duration_weeks': p.durationWeeks,
            'is_active': p.isActive,
            'primary_goal': p.primaryGoal,
            'intended_experience_level': p.intendedExperienceLevel,
            'intended_frequency_per_week': p.intendedFrequencyPerWeek,
            'session_duration_target_min': p.sessionDurationTargetMin,
            'required_equipment': p.requiredEquipment,
            'notes': p.notes,
          },
        )
        .toList(growable: false);

    return <String, dynamic>{
      'v': 1,
      'app': 'WorkoutApp',
      'screen': 'calendar_plans',
      'search_query': ref.read(planCatalogProvider).query,
      'filters': {
        for (final e in ref.read(planCatalogProvider).filters.entries)
          e.key: e.value.toList(),
      },
      'total_results': ref.read(planCatalogProvider).page.total,
      'timestamp': DateTime.now().toUtc().toIso8601String(),
      'entities': <String, dynamic>{'calendar_plans': plans},
    };
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _searchFocusNode.removeListener(_onSearchFocusChanged);
    _scrollController.dispose();
    _searchFocusNode.dispose();
    _collapseProgress.dispose();
    _zoneTopY.dispose();
    _zoneBottomY.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _openPlan(CalendarPlan summary) async {
    if (_openingPlanId != null) return;
    setState(() => _openingPlanId = summary.id);
    try {
      // Catalog items deliberately omit the workout hierarchy. Load full data
      // before opening details so Apply never receives a partial plan.
      final data = await ref
          .read(apiClientProvider)
          .getSWR(
            ApiConfig.getCalendarPlanEndpoint(summary.id.toString()),
            context: 'catalog_open_plan',
            ttlSeconds: 900,
            groups: [
              CacheGroups.plansDetail,
              CacheGroups.planDetail(summary.id),
            ],
            emitExpired: true,
          )
          .first;
      if (!mounted) return;
      final plan = CalendarPlan.fromJson(Map<String, dynamic>.from(data));
      await Navigator.push<bool>(
        context,
        MaterialPageRoute(builder: (_) => CalendarPlanDetail(plan: plan)),
      );
      if (mounted) await ref.read(planCatalogProvider.notifier).refresh();
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context).plansOpenError(error.toString()),
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => _openingPlanId = null);
    }
  }

  Future<void> _createPlan(dynamic controller) async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (context) => const CalendarPlanCreate(),
      ),
    );
    if (!mounted) return;
    if (result == true) {
      controller.refresh();
    }
  }

  Future<void> _showFilters() async {
    FocusScope.of(context).unfocus();
    final filters = await PlanCatalogFilters.show(
      context,
      initial: ref.read(planCatalogProvider),
    );
    if (mounted && filters != null) {
      if (_scrollController.hasClients && _scrollController.offset > 0) {
        _scrollController.jumpTo(0);
      }
      _measuredExpandedHeaderHeight = null;
      await ref.read(planCatalogProvider.notifier).setFilters(filters);
    }
  }

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(planCatalogProvider);
    final controller = ref.read(planCatalogProvider.notifier);
    final dimensions = UiDimensions.of(context);
    final theme = Theme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final topInsetFull = AmbientScaffoldShell.topContentInset(context);
    final topInsetCompact = AmbientScaffoldShell.topContentInset(
      context,
      extra: 4,
    );
    final bottomInset = AmbientScaffoldShell.bottomContentInset(context);
    final compactBottomY = topInsetCompact + _compactPillMinHeight;
    final fallbackExpandedHeight =
        topInsetFull +
        56.0 +
        dimensions.rowGap +
        (catalog.filterCount > 0 ? 48.0 : 0.0) +
        (!catalog.loading && catalog.error == null
            ? 24.0 + dimensions.rowGap
            : 0.0);
    final expandedHeaderHeight =
        _measuredExpandedHeaderHeight ?? fallbackExpandedHeight;

    _disableAnimations = disableAnimations;
    _cachedTopInsetCompact = topInsetCompact;
    _cachedCompactBottomY = compactBottomY;
    _cachedExpandedHeight = expandedHeaderHeight;
    _syncZoneBounds(_collapseProgress.value);
    if (_collapseProgress.value <= 0.02) {
      _scheduleExpandedHeaderMeasure();
    }

    final showCompactCount =
        !catalog.loading &&
        catalog.error == null &&
        MediaQuery.textScalerOf(context).scale(1) <= 1.35;

    final searchField = TextField(
      key: const ValueKey('catalog_search_field'),
      controller: _search,
      focusNode: _searchFocusNode,
      onChanged: controller.setQuery,
      onSubmitted: (_) => controller.refresh(),
      decoration: InputDecoration(
        hintText: l10nFallbackHint(context),
        filled: false,
        fillColor: Colors.transparent,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 8,
          vertical: 11,
        ),
        prefixIcon: const Icon(Icons.search),
        suffixIcon: catalog.query.isEmpty
            ? null
            : IconButton(
                tooltip: AppLocalizations.of(context).plansClearSearchTooltip,
                style: IconButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
                icon: const Icon(Icons.close),
                onPressed: () {
                  _search.clear();
                  controller.setQuery('');
                },
              ),
      ),
    );

    return AssistantChatHost(
      contextBuilder: _buildChatContext,
      builder: (context, openChat) {
        final l10n = AppLocalizations.of(context);
        return AmbientScaffoldShell(
          appBar: PrimaryAppBar(
            title: l10n.navPlans,
            onTitleTap: openChat,
            actions: [
              IconButton(
                tooltip: l10n.actionCreate,
                icon: const Icon(Icons.add),
                onPressed: () => _createPlan(controller),
              ),
              IconButton(
                tooltip: l10n.profile,
                icon: const Icon(Icons.person),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const UserProfileScreen()),
                ),
              ),
            ],
          ),
          body: ResponsiveContainer(
            maxWidth: Breakpoints.maxContentWidthWide,
            child: Stack(
              children: [
                Positioned.fill(
                  child: InstrumentRefreshIndicator(
                    edgeOffset: expandedHeaderHeight,
                    onRefresh: controller.refresh,
                    child: catalog.loading && catalog.page.items.isEmpty
                        ? Padding(
                            padding: EdgeInsets.only(
                              top: expandedHeaderHeight,
                              bottom: bottomInset,
                            ),
                            child: const LoadingIndicator(),
                          )
                        : catalog.error != null && catalog.page.items.isEmpty
                        ? ListView(
                            controller: _scrollController,
                            physics: InstrumentRefreshIndicator.scrollPhysics,
                            padding: EdgeInsets.fromLTRB(
                              dimensions.pagePadding,
                              expandedHeaderHeight,
                              dimensions.pagePadding,
                              bottomInset,
                            ),
                            children: [
                              ErrorMessage(
                                message: l10n.plansLoadError(
                                  catalog.error.toString(),
                                ),
                                onRetry: controller.refresh,
                              ),
                            ],
                          )
                        : Responsive.isWide(context) &&
                              catalog.page.items.isNotEmpty
                        ? _buildWideCatalogList(
                            context,
                            catalog,
                            controller,
                            dimensions,
                            expandedHeaderHeight,
                            bottomInset,
                            disableAnimations,
                          )
                        : () {
                            final showOfflinePill =
                                catalog.isOfflineFallback &&
                                catalog.page.items.isNotEmpty;
                            final headerOffset = showOfflinePill ? 1 : 0;
                            return ListView.separated(
                              controller: _scrollController,
                              physics: InstrumentRefreshIndicator.scrollPhysics,
                              keyboardDismissBehavior:
                                  ScrollViewKeyboardDismissBehavior.onDrag,
                              padding: EdgeInsets.fromLTRB(
                                dimensions.pagePadding,
                                expandedHeaderHeight,
                                dimensions.pagePadding,
                                bottomInset,
                              ),
                              itemCount: catalog.page.items.isEmpty
                                  ? 1
                                  : headerOffset +
                                        catalog.page.items.length +
                                        (catalog.hasMore ? 1 : 0),
                              separatorBuilder: (_, _) =>
                                  SizedBox(height: dimensions.rowGap),
                              itemBuilder: (context, index) {
                                if (catalog.page.items.isEmpty) {
                                  return ScrollDepthItem(
                                    scrollListenable: _scrollController,
                                    zoneTopY: _zoneTopY,
                                    zoneBottomY: _zoneBottomY,
                                    disableAnimations: disableAnimations,
                                    child: EmptyState(
                                      icon: Icons.search_off,
                                      title: l10n.plansEmptyTitle,
                                      description: l10n.plansEmptyDescription,
                                    ),
                                  );
                                }
                                if (showOfflinePill && index == 0) {
                                  return ScrollDepthItem(
                                    scrollListenable: _scrollController,
                                    zoneTopY: _zoneTopY,
                                    zoneBottomY: _zoneBottomY,
                                    disableAnimations: disableAnimations,
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: OfflineSnapshotPill(
                                        savedAt: catalog.savedAt,
                                        onRetry: controller.refresh,
                                        busy: catalog.loading,
                                      ),
                                    ),
                                  );
                                }
                                final planIndex = index - headerOffset;
                                if (planIndex == catalog.page.items.length) {
                                  return ScrollDepthItem(
                                    scrollListenable: _scrollController,
                                    zoneTopY: _zoneTopY,
                                    zoneBottomY: _zoneBottomY,
                                    disableAnimations: disableAnimations,
                                    child: catalog.loadingMore
                                        ? const Center(
                                            child: CircularProgressIndicator(),
                                          )
                                        : TextButton(
                                            onPressed: controller.loadMore,
                                            child: Text(
                                              catalog.error == null
                                                  ? l10n.actionLoadMore
                                                  : l10n.actionLoadFailedRetry,
                                            ),
                                          ),
                                  );
                                }
                                final plan = catalog.page.items[planIndex];
                                return ScrollDepthItem(
                                  scrollListenable: _scrollController,
                                  zoneTopY: _zoneTopY,
                                  zoneBottomY: _zoneBottomY,
                                  disableAnimations: disableAnimations,
                                  child: Column(
                                    children: [
                                      CalendarPlanCard(
                                        key: ValueKey(plan.id),
                                        plan: plan,
                                        onTap: () => _openPlan(plan),
                                      ),
                                      if (_openingPlanId == plan.id)
                                        const LinearProgressIndicator(),
                                    ],
                                  ),
                                );
                              },
                            );
                          }(),
                  ),
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: KeyedSubtree(
                    key: _headerKey,
                    child: ValueListenableBuilder<double>(
                      valueListenable: _collapseProgress,
                      child: searchField,
                      builder: (context, t, fieldChild) {
                        final topPadding =
                            lerpDouble(topInsetFull, topInsetCompact, t) ??
                            topInsetFull;
                        final horizontalPadding =
                            lerpDouble(
                              dimensions.pagePadding,
                              dimensions.pagePadding + 6,
                              t,
                            ) ??
                            dimensions.pagePadding;
                        final pillRadius = lerpDouble(18.0, 24.0, t) ?? 18.0;
                        final pillVerticalPad = lerpDouble(4.0, 0.0, t) ?? 4.0;
                        final pillHorizontalPad = lerpDouble(6.0, 4.0, t) ?? 6.0;
                        final metaFade = (1.0 - t * 1.75).clamp(0.0, 1.0);
                        final chipsFactor = (1.0 - t * 1.2).clamp(0.0, 1.0);
                        final countFactor = (1.0 - t * 1.3).clamp(0.0, 1.0);
                        final bottomGap =
                            (lerpDouble(dimensions.rowGap, 0.0, t) ?? 0.0).clamp(
                              0.0,
                              dimensions.rowGap,
                            );
                        final compactReveal = ((t - 0.18) / 0.52).clamp(
                          0.0,
                          1.0,
                        );

                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: EdgeInsets.fromLTRB(
                                horizontalPadding,
                                topPadding,
                                horizontalPadding,
                                (dimensions.rowGap * (1.0 - t)).clamp(
                                  0.0,
                                  dimensions.rowGap,
                                ),
                              ),
                              child: InstrumentSurface(
                                tier: GlassTier.hero,
                                constraints: const BoxConstraints(
                                  minHeight: _compactPillMinHeight,
                                ),
                                padding: EdgeInsets.symmetric(
                                  horizontal: pillHorizontalPad,
                                  vertical: pillVerticalPad,
                                ),
                                borderRadius: BorderRadius.circular(pillRadius),
                                child: Row(
                                  children: [
                                    Expanded(child: fieldChild!),
                                    if (showCompactCount && compactReveal > 0)
                                      Opacity(
                                        opacity: compactReveal,
                                        child: Align(
                                          widthFactor: compactReveal,
                                          alignment: Alignment.centerRight,
                                          child: Container(
                                            margin: const EdgeInsets.only(
                                              right: 4,
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: theme
                                                  .colorScheme
                                                  .surfaceContainerHighest
                                                  .withValues(alpha: 0.45),
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                            ),
                                            child: Text(
                                              '${catalog.page.total}',
                                              style: InstrumentTheme.tabular(
                                                InstrumentTheme.microLabel(
                                                  context,
                                                  color: theme
                                                      .colorScheme
                                                      .onSurfaceVariant,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    const SizedBox(width: 4),
                                    Badge(
                                      isLabelVisible: catalog.filterCount > 0,
                                      label: Text(
                                        '${catalog.filterCount}',
                                        style: InstrumentTheme.tabular(
                                          const TextStyle(fontSize: 11),
                                        ),
                                      ),
                                      child: IconButton(
                                        tooltip: l10n.plansFiltersTooltip,
                                        style: IconButton.styleFrom(
                                          minimumSize: const Size(48, 48),
                                          tapTargetSize:
                                              MaterialTapTargetSize.padded,
                                        ),
                                        onPressed: _showFilters,
                                        icon: const Icon(Icons.tune),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (catalog.filterCount > 0 && chipsFactor > 0.01)
                              ClipRect(
                                child: Align(
                                  alignment: Alignment.topCenter,
                                  heightFactor: chipsFactor,
                                  child: Opacity(
                                    opacity: metaFade,
                                    child: Padding(
                                      padding: EdgeInsets.only(
                                        bottom: dimensions.rowGap,
                                      ),
                                      child: SingleChildScrollView(
                                        scrollDirection: Axis.horizontal,
                                        padding: EdgeInsets.symmetric(
                                          horizontal: dimensions.pagePadding,
                                        ),
                                        child: Row(
                                          children: [
                                            for (final facet
                                                in catalog.filters.entries)
                                              for (final value in facet.value)
                                                Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                        right: 6,
                                                      ),
                                                  child: Builder(
                                                    builder: (context) {
                                                      final theme = Theme.of(
                                                        context,
                                                      );
                                                      final scheme =
                                                          theme.colorScheme;
                                                      final instrument =
                                                          InstrumentTheme.of(
                                                            context,
                                                          );
                                                      final isDark =
                                                          theme.brightness ==
                                                          Brightness.dark;
                                                      final label =
                                                          catalogFilterLabel(
                                                            facet.key,
                                                            value,
                                                            l10n,
                                                          );
                                                      final fillColor = isDark
                                                          ? InstrumentPalette
                                                                .obsidianSlotHigh
                                                                .withValues(
                                                                  alpha: 0.78,
                                                                )
                                                          : scheme
                                                                .surfaceContainerHigh
                                                                .withValues(
                                                                  alpha: 0.72,
                                                                );
                                                      void removeFilter() {
                                                        InstrumentHaptics
                                                            .instance
                                                            .pillTap();
                                                        final next = {
                                                          for (final e
                                                              in catalog
                                                                  .filters
                                                                  .entries)
                                                            e.key: {...e.value},
                                                        };
                                                        next[facet.key]!.remove(
                                                          value,
                                                        );
                                                        _measuredExpandedHeaderHeight =
                                                            null;
                                                        controller.setFilters(
                                                          next,
                                                        );
                                                      }

                                                      return Semantics(
                                                        button: true,
                                                        label:
                                                            '$label, ${l10n.delete}',
                                                        child: Material(
                                                          color: Colors
                                                              .transparent,
                                                          child: InkWell(
                                                            onTap: removeFilter,
                                                            borderRadius:
                                                                BorderRadius.circular(
                                                                  999,
                                                                ),
                                                            child: ConstrainedBox(
                                                              constraints:
                                                                  const BoxConstraints(
                                                                    minHeight:
                                                                        48,
                                                                  ),
                                                              child: Center(
                                                                widthFactor:
                                                                    1.0,
                                                                child: Container(
                                                                  padding:
                                                                      const EdgeInsets.fromLTRB(
                                                                        14,
                                                                        8,
                                                                        10,
                                                                        8,
                                                                      ),
                                                                  decoration: BoxDecoration(
                                                                    color:
                                                                        fillColor,
                                                                    borderRadius:
                                                                        BorderRadius.circular(
                                                                          999,
                                                                        ),
                                                                    border:
                                                                        instrument.surfaceBorderWidth >
                                                                            0
                                                                        ? Border.all(
                                                                            color: isDark
                                                                                ? instrument.hairlineBorder
                                                                                : scheme.outlineVariant.withValues(
                                                                                    alpha: 0.60,
                                                                                  ),
                                                                            width:
                                                                                instrument.surfaceBorderWidth,
                                                                          )
                                                                        : null,
                                                                  ),
                                                                  child: Row(
                                                                    mainAxisSize:
                                                                        MainAxisSize
                                                                            .min,
                                                                    children: [
                                                                      Text(
                                                                        label,
                                                                        style: InstrumentTheme.tabular(
                                                                          (theme.textTheme.labelMedium ??
                                                                                  const TextStyle())
                                                                              .copyWith(
                                                                                color: scheme.onSurface,
                                                                                fontWeight: FontWeight.w500,
                                                                              ),
                                                                        ),
                                                                      ),
                                                                      const SizedBox(
                                                                        width:
                                                                            6,
                                                                      ),
                                                                      Icon(
                                                                        Icons
                                                                            .close_rounded,
                                                                        size:
                                                                            16,
                                                                        color: scheme
                                                                            .onSurfaceVariant,
                                                                      ),
                                                                    ],
                                                                  ),
                                                                ),
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                      );
                                                    },
                                                  ),
                                                ),
                                            TextButton(
                                              onPressed: () {
                                                _measuredExpandedHeaderHeight =
                                                    null;
                                                controller.setFilters({});
                                              },
                                              child: Text(
                                                l10n.interfaceMakerReset,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            if (!catalog.loading &&
                                catalog.error == null &&
                                countFactor > 0.01)
                              ClipRect(
                                child: Align(
                                  alignment: Alignment.topCenter,
                                  heightFactor: countFactor,
                                  child: Opacity(
                                    opacity: metaFade,
                                    child: Padding(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: dimensions.pagePadding,
                                        vertical: 2,
                                      ),
                                      child: Align(
                                        alignment: Alignment.centerLeft,
                                        child: Text(
                                          l10n.plansFoundCount(
                                            catalog.page.total,
                                          ),
                                          style: InstrumentTheme.tabular(
                                            theme.textTheme.bodySmall?.copyWith(
                                                  color: theme
                                                      .colorScheme
                                                      .onSurfaceVariant,
                                                  fontWeight: FontWeight.w500,
                                                ) ??
                                                const TextStyle(fontSize: 12),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            if (bottomGap > 0) SizedBox(height: bottomGap),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  String l10nFallbackHint(BuildContext context) =>
      AppLocalizations.of(context).plansSearchHint;

  Widget _buildWideCatalogList(
    BuildContext context,
    PlanCatalogState catalog,
    PlanCatalogController controller,
    UiDimensions dimensions,
    double topPadding,
    double bottomPadding,
    bool disableAnimations,
  ) {
    final columns = Responsive.gridColumns(
      context,
      compact: 1,
      medium: 2,
      expanded: 3,
    );
    final items = catalog.page.items;
    final showOfflinePill = catalog.isOfflineFallback && items.isNotEmpty;
    final headerOffset = showOfflinePill ? 1 : 0;
    final rowCount = (items.length / columns).ceil();
    final totalRows = headerOffset + rowCount + (catalog.hasMore ? 1 : 0);

    return ListView.separated(
      controller: _scrollController,
      physics: InstrumentRefreshIndicator.scrollPhysics,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(
        dimensions.pagePadding,
        topPadding,
        dimensions.pagePadding,
        bottomPadding,
      ),
      itemCount: totalRows,
      separatorBuilder: (_, _) => SizedBox(height: dimensions.rowGap),
      itemBuilder: (context, rowIndex) {
        if (showOfflinePill && rowIndex == 0) {
          return ScrollDepthItem(
            scrollListenable: _scrollController,
            zoneTopY: _zoneTopY,
            zoneBottomY: _zoneBottomY,
            disableAnimations: disableAnimations,
            child: Align(
              alignment: Alignment.centerLeft,
              child: OfflineSnapshotPill(
                savedAt: catalog.savedAt,
                onRetry: controller.refresh,
                busy: catalog.loading,
              ),
            ),
          );
        }
        final dataRowIndex = rowIndex - headerOffset;
        if (dataRowIndex == rowCount) {
          return ScrollDepthItem(
            scrollListenable: _scrollController,
            zoneTopY: _zoneTopY,
            zoneBottomY: _zoneBottomY,
            disableAnimations: disableAnimations,
            child: catalog.loadingMore
                ? const Center(child: CircularProgressIndicator())
                : TextButton(
                    onPressed: controller.loadMore,
                    child: Text(
                      catalog.error == null
                          ? AppLocalizations.of(context).actionLoadMore
                          : AppLocalizations.of(context).actionLoadFailedRetry,
                    ),
                  ),
          );
        }
        final start = dataRowIndex * columns;
        return ScrollDepthItem(
          scrollListenable: _scrollController,
          zoneTopY: _zoneTopY,
          zoneBottomY: _zoneBottomY,
          disableAnimations: disableAnimations,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var c = 0; c < columns; c++) ...[
                if (c > 0) SizedBox(width: dimensions.rowGap),
                Expanded(
                  child: start + c < items.length
                      ? Column(
                          children: [
                            CalendarPlanCard(
                              key: ValueKey(items[start + c].id),
                              plan: items[start + c],
                              onTap: () => _openPlan(items[start + c]),
                            ),
                            if (_openingPlanId == items[start + c].id)
                              const LinearProgressIndicator(),
                          ],
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
