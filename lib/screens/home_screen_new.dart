import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workout_app/providers/providers.dart';
import 'package:workout_app/screens/all_users_screen.dart';
import 'package:workout_app/screens/workouts_screen.dart';
import 'package:workout_app/screens/calendar_plans_screen.dart';
import 'package:workout_app/screens/coach/coach_dashboard_screen.dart';
import 'package:workout_app/screens/debug_screen.dart';
import 'package:workout_app/screens/social/social_feed_screen.dart';
import 'package:workout_app/screens/user_profile_screen.dart';
import 'package:workout_app/screens/settings/settings_home_screen.dart';
import 'package:workout_app/widgets/custom_bottom_nav_bar.dart';
import 'package:workout_app/widgets/assistant_chat_host.dart';
import 'package:workout_app/config/theme/instrument_motion.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/config/theme/responsive.dart';
import 'package:workout_app/config/api_config.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/services/instrument_haptics.dart';

class HomeScreenNew extends ConsumerStatefulWidget {
  const HomeScreenNew({
    super.key,
    this.showDebugTabOverride,
  });

  @visibleForTesting
  final bool? showDebugTabOverride;

  @override
  ConsumerState<HomeScreenNew> createState() => _HomeScreenNewState();
}

enum HomeTab { workouts, plans, social, coaches, crm, debug }

class _HomeScreenNewState extends ConsumerState<HomeScreenNew> {
  HomeTab _activeTab = HomeTab.workouts;
  final Set<HomeTab> _visitedTabs = <HomeTab>{HomeTab.workouts};
  late final PageController _pageController;
  final ValueNotifier<double> _pagePosition = ValueNotifier<double>(0.0);
  bool _animatingToTab = false;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: 0);
    _pageController.addListener(_onPageScroll);
  }

  void _onPageScroll() {
    if (!_pageController.hasClients) return;
    final page = _pageController.page;
    if (page != null) {
      _pagePosition.value = page;
    }
  }

  @override
  void dispose() {
    _pageController.removeListener(_onPageScroll);
    _pageController.dispose();
    _pagePosition.dispose();
    super.dispose();
  }

  void _logTabSwitch(HomeTab tab) {
    switch (tab) {
      case HomeTab.workouts:
        debugPrint('Accessing endpoint: ${ApiConfig.workoutsEndpoint}');
        break;
      case HomeTab.plans:
        debugPrint('Accessing endpoint: ${ApiConfig.calendarPlansEndpoint}');
        break;
      case HomeTab.social:
        debugPrint('Opening social feed');
        break;
      case HomeTab.coaches:
        debugPrint('Opening coach directory');
        break;
      case HomeTab.crm:
        debugPrint('Navigating to CoachDashboardScreen');
        break;
      case HomeTab.debug:
        debugPrint('Navigating to DebugScreen');
        break;
    }
  }

  Future<void> _onItemTapped(HomeTab tab, List<HomeTab> tabs) async {
    final newIndex = tabs.indexOf(tab);
    if (newIndex < 0) return;
    if (_activeTab == tab) return;
    final reducedMotion = InstrumentMotion.isReducedMotion(context);
    setState(() {
      _activeTab = tab;
      _visitedTabs.add(tab);
    });
    _logTabSwitch(tab);
    if (!_pageController.hasClients) {
      _pagePosition.value = newIndex.toDouble();
      return;
    }
    if (reducedMotion) {
      _pageController.jumpToPage(newIndex);
      _pagePosition.value = newIndex.toDouble();
      return;
    }
    _animatingToTab = true;
    try {
      await _pageController.animateToPage(
        newIndex,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    } finally {
      _animatingToTab = false;
    }
  }

  void _onPageChanged(int index, List<HomeTab> tabs) {
    if (index < 0 || index >= tabs.length) return;
    final nextTab = tabs[index];
    if (_activeTab == nextTab) return;
    if (!_animatingToTab) {
      InstrumentHaptics.instance.tabSelected();
    }
    setState(() {
      _activeTab = nextTab;
      _visitedTabs.add(nextTab);
    });
    _logTabSwitch(nextTab);
  }

  Widget _tabBody(HomeTab tab) {
    final child = switch (tab) {
      HomeTab.workouts => WorkoutsScreen(),
      HomeTab.plans => CalendarPlansScreen(),
      HomeTab.social => SocialFeedScreen(),
      HomeTab.coaches => const AllUsersScreen(),
      HomeTab.crm => const CoachDashboardScreen(),
      HomeTab.debug => const DebugScreen(),
    };
    return KeyedSubtree(
      key: ValueKey<HomeTab>(tab),
      child: child,
    );
  }

  BottomNavBarItem _navItemFor(HomeTab tab, AppLocalizations l10n) {
    switch (tab) {
      case HomeTab.workouts:
        return BottomNavBarItem(
          icon: Icons.fitness_center,
          label: l10n.navWorkouts,
          activeLabel: l10n.navWorkouts,
        );
      case HomeTab.plans:
        return BottomNavBarItem(
          icon: Icons.schedule,
          label: l10n.navPlans,
          activeLabel: l10n.navPlans,
        );
      case HomeTab.social:
        return BottomNavBarItem(
          icon: Icons.dynamic_feed_outlined,
          label: l10n.navFeed,
          activeLabel: l10n.navFeed,
        );
      case HomeTab.coaches:
        return BottomNavBarItem(
          icon: Icons.people_outline_rounded,
          label: l10n.navCoaches,
          activeLabel: l10n.navCoaches,
        );
      case HomeTab.crm:
        return BottomNavBarItem(
          icon: Icons.analytics_outlined,
          label: l10n.navCrm,
          activeLabel: l10n.navCrm,
        );
      case HomeTab.debug:
        return BottomNavBarItem(
          icon: Icons.bug_report_outlined,
          label: l10n.navDebug,
          activeLabel: l10n.navDebug,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final profileAsync = ref.watch(userProfileProvider);
    final isCoach = profileAsync.maybeWhen(
      data: (profile) => profile.coaching?.enabled ?? false,
      orElse: () => false,
    );

    final showDebugTab = widget.showDebugTabOverride ?? kDebugMode;

    final tabs = <HomeTab>[
      HomeTab.workouts,
      HomeTab.plans,
      HomeTab.social,
      HomeTab.coaches,
      if (isCoach) HomeTab.crm,
      if (showDebugTab) HomeTab.debug,
    ];

    if (!tabs.contains(_activeTab)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() {
            _activeTab = HomeTab.workouts;
          });
        }
      });
    }

    final selectedIndex = tabs.indexOf(_activeTab).clamp(0, tabs.length - 1);
    final effectiveActiveTab = tabs[selectedIndex];
    final isWide = Responsive.isWide(context);
    final isExpanded = Responsive.isExpanded(context);

    return AssistantChatHost(
      builder: (context, openChat) {
        _visitedTabs.add(effectiveActiveTab);
        final safeBottom = MediaQuery.paddingOf(context).bottom;
        final rawBodyContent = PageView.builder(
          controller: _pageController,
          physics: const BouncingScrollPhysics(),
          itemCount: tabs.length,
          onPageChanged: (index) => _onPageChanged(index, tabs),
          itemBuilder: (context, index) {
            final tab = tabs[index];
            final isActive = tab == effectiveActiveTab;
            return _KeepAliveTab(
              child: TickerMode(
                enabled: isActive,
                child: _visitedTabs.contains(tab)
                    ? RepaintBoundary(child: _tabBody(tab))
                    : const SizedBox.shrink(),
              ),
            );
          },
        );
        final bodyContent = isWide
            ? rawBodyContent
            : ShaderMask(
                key: const ValueKey<String>('home_bottom_fade_mask'),
                blendMode: BlendMode.dstIn,
                shaderCallback: (bounds) {
                  final h = bounds.height <= 0 ? 1.0 : bounds.height;
                  final fadeStart = ((h - (safeBottom + 64.0)) / h).clamp(0.0, 1.0);
                  final fadeEnd = ((h - (safeBottom + 14.0)) / h).clamp(
                    fadeStart,
                    1.0,
                  );
                  return LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: const <Color>[
                      Colors.white,
                      Colors.white,
                      Colors.transparent,
                      Colors.transparent,
                    ],
                    stops: <double>[0.0, fadeStart, fadeEnd, 1.0],
                  ).createShader(bounds);
                },
                child: rawBodyContent,
              );

        if (isWide) {
          final theme = Theme.of(context);
          final isDark = theme.brightness == Brightness.dark;
          return Scaffold(
            backgroundColor: theme.scaffoldBackgroundColor,
            body: Row(
              children: [
                NavigationRail(
                  extended: isExpanded,
                  minExtendedWidth: 210,
                  selectedIndex: selectedIndex,
                  backgroundColor: isDark
                      ? InstrumentPalette.obsidianCardLow
                      : theme.colorScheme.surfaceContainerLowest,
                  onDestinationSelected: (index) {
                    if (index < 0 || index >= tabs.length) return;
                    _onItemTapped(tabs[index], tabs);
                  },
                  leading: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: theme.colorScheme.primary,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                Icons.fitness_center,
                                color: theme.colorScheme.onPrimary,
                                size: 20,
                              ),
                            ),
                            if (isExpanded) ...[
                              const SizedBox(width: 10),
                              Text(
                                AppLocalizations.of(context).appTitle,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 14),
                        if (isExpanded)
                          SizedBox(
                            width: 180,
                            child: FilledButton.tonalIcon(
                              onPressed: openChat,
                              icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                              label: Text(AppLocalizations.of(context).aiAssistant),
                            ),
                          )
                        else
                          IconButton.filledTonal(
                            tooltip: AppLocalizations.of(context).aiAssistant,
                            onPressed: openChat,
                            icon: const Icon(Icons.auto_awesome_outlined),
                          ),
                      ],
                    ),
                  ),
                  destinations: tabs
                      .map((tab) {
                        final item = _navItemFor(tab, AppLocalizations.of(context));
                        return NavigationRailDestination(
                          icon: Icon(item.icon),
                          label: Text(item.label),
                        );
                      })
                      .toList(growable: false),
                  trailing: Expanded(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (isExpanded) ...[
                              SizedBox(
                                width: 180,
                                child: TextButton.icon(
                                  onPressed: () {
                                    Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => const UserProfileScreen(),
                                      ),
                                    );
                                  },
                                  icon: const Icon(Icons.account_circle_outlined),
                                  label: Align(
                                    alignment: Alignment.centerLeft,
                                    child: Text(AppLocalizations.of(context).profile),
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 180,
                                child: TextButton.icon(
                                  onPressed: () {
                                    Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => const SettingsHomeScreen(),
                                      ),
                                    );
                                  },
                                  icon: const Icon(Icons.settings_outlined),
                                  label: Align(
                                    alignment: Alignment.centerLeft,
                                    child: Text(AppLocalizations.of(context).settings),
                                  ),
                                ),
                              ),
                            ] else ...[
                              IconButton(
                                tooltip: AppLocalizations.of(context).profile,
                                onPressed: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => const UserProfileScreen(),
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.account_circle_outlined),
                              ),
                              IconButton(
                                tooltip: AppLocalizations.of(context).settings,
                                onPressed: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => const SettingsHomeScreen(),
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.settings_outlined),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const VerticalDivider(width: 1, thickness: 1),
                Expanded(child: bodyContent),
              ],
            ),
          );
        }

        final theme = Theme.of(context);
        return Scaffold(
          extendBody: true,
          backgroundColor: theme.scaffoldBackgroundColor,
          body: bodyContent,
          bottomNavigationBar: CustomBottomNavBar(
            currentIndex: selectedIndex,
            pagePosition: _pagePosition,
            onTap: (index) {
              if (index < 0 || index >= tabs.length) return;
              _onItemTapped(tabs[index], tabs);
            },
            items: tabs
                .map((tab) => _navItemFor(tab, AppLocalizations.of(context)))
                .toList(),
          ),
        );
      },
    );
  }
}

class _KeepAliveTab extends StatefulWidget {
  final Widget child;

  const _KeepAliveTab({required this.child});

  @override
  State<_KeepAliveTab> createState() => _KeepAliveTabState();
}

class _KeepAliveTabState extends State<_KeepAliveTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
