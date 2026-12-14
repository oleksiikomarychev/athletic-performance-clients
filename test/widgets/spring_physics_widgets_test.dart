import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workout_app/config/theme/app_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/providers/chat_provider.dart';
import 'package:workout_app/screens/chat_screen.dart';
import 'package:workout_app/services/chat_service.dart';
import 'package:workout_app/widgets/assistant_chat_overlay.dart';
import 'package:workout_app/widgets/custom_bottom_nav_bar.dart';

class _FakeChatService extends ChatService {
  final StreamController<ChatEvent> _events =
      StreamController<ChatEvent>.broadcast();
  final StreamController<ChatConnectionState> _connection =
      StreamController<ChatConnectionState>.broadcast();

  @override
  Stream<ChatEvent> get events => _events.stream;

  @override
  Stream<ChatConnectionState> get connectionStream => _connection.stream;

  @override
  ChatConnectionState get connectionState => ChatConnectionState.connected;

  @override
  Future<void> connect() async {}

  @override
  Future<void> disconnect({bool graceful = true}) async {}

  @override
  Future<void> sendContext(Map<String, dynamic> context) async {}

  @override
  void dispose() {
    _events.close();
    _connection.close();
    super.dispose();
  }
}

Widget _buildTestApp({
  required Widget child,
  List<Override> overrides = const [],
  bool disableAnimations = false,
  double textScale = 1.0,
}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: AppTheme.darkTheme(),
      builder: (context, appChild) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: disableAnimations,
          textScaler: TextScaler.linear(textScale),
        ),
        child: appChild!,
      ),
      home: child,
    ),
  );
}

void main() {
  group('AssistantChatOverlay spring physics', () {
    late _FakeChatService fakeChat;
    late ChatController chatController;

    setUp(() {
      fakeChat = _FakeChatService();
      chatController = ChatController(
        fakeChat,
        enablePersistence: false,
        autoConnect: false,
      );
    });

    tearDown(() {
      chatController.dispose();
      fakeChat.dispose();
    });

    testWidgets('hidden overlay renders SizedBox.shrink with zero subtree cost',
        (tester) async {
      await tester.pumpWidget(
        _buildTestApp(
          overrides: [
            chatControllerProvider.overrideWith((_) => chatController),
          ],
          child: Scaffold(
            body: Stack(
              children: [
                const Center(child: Text('Underlying Screen')),
                AssistantChatOverlay(
                  visible: false,
                  onClose: () {},
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.byType(ChatScreen), findsNothing);
      expect(
        find.byKey(const ValueKey('assistant_chat_drag_handle')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byType(AssistantChatOverlay),
          matching: find.byType(SizedBox),
        ),
        findsOneWidget,
      );
    });

    testWidgets('toggling visible animates via SpringSimulation and settles',
        (tester) async {
      bool visible = false;
      late StateSetter setHostState;

      await tester.pumpWidget(
        _buildTestApp(
          overrides: [
            chatControllerProvider.overrideWith((_) => chatController),
          ],
          child: StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              return Scaffold(
                body: Stack(
                  children: [
                    const Center(child: Text('Underlying Screen')),
                    AssistantChatOverlay(
                      visible: visible,
                      onClose: () => setState(() => visible = false),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      );

      expect(find.byType(ChatScreen), findsNothing);

      setHostState(() => visible = true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(ChatScreen), findsOneWidget);
      final midOpacity = tester.widget<Opacity>(
        find.descendant(
          of: find.byType(AssistantChatOverlay),
          matching: find.byType(Opacity),
        ),
      );
      expect(midOpacity.opacity, greaterThan(0.0));
      expect(midOpacity.opacity, lessThan(1.0));

      await tester.pumpAndSettle();
      final settledOpacity = tester.widget<Opacity>(
        find.descendant(
          of: find.byType(AssistantChatOverlay),
          matching: find.byType(Opacity),
        ),
      );
      expect(settledOpacity.opacity, closeTo(1.0, 0.001));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'toggling visible mid-flight interrupts cleanly and removes off-tree when closed',
      (tester) async {
        bool visible = false;
        late StateSetter setHostState;

        await tester.pumpWidget(
          _buildTestApp(
            overrides: [
              chatControllerProvider.overrideWith((_) => chatController),
            ],
            child: StatefulBuilder(
              builder: (context, setState) {
                setHostState = setState;
                return Scaffold(
                  body: Stack(
                    children: [
                      const Center(child: Text('Underlying Screen')),
                      AssistantChatOverlay(
                        visible: visible,
                        onClose: () => setState(() => visible = false),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );

        // Open, interrupt to close mid-flight, then interrupt to re-open.
        setHostState(() => visible = true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));

        setHostState(() => visible = false);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));

        setHostState(() => visible = true);
        await tester.pump();
        await tester.pumpAndSettle();
        expect(find.byType(ChatScreen), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Close and verify it animates out and unmounts from the tree.
        setHostState(() => visible = false);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 40));
        expect(find.byType(ChatScreen), findsOneWidget);

        await tester.pumpAndSettle();
        expect(find.byType(ChatScreen), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'drag-to-dismiss gesture with velocity triggers onClose while small drag springs back',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        int closeCount = 0;
        bool visible = true;

        await tester.pumpWidget(
          _buildTestApp(
            overrides: [
              chatControllerProvider.overrideWith((_) => chatController),
            ],
            child: StatefulBuilder(
              builder: (context, setState) {
                return Scaffold(
                  body: Stack(
                    children: [
                      const Center(child: Text('Underlying Screen')),
                      AssistantChatOverlay(
                        visible: visible,
                        onClose: () {
                          closeCount++;
                          setState(() => visible = false);
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        final handleFinder = find.byKey(
          const ValueKey('assistant_chat_drag_handle'),
        );
        expect(handleFinder, findsOneWidget);
        expect(tester.getSize(handleFinder).height, greaterThanOrEqualTo(48.0));

        // Gentle short drag below threshold should spring back without closing.
        await tester.drag(handleFinder, const Offset(0, 24));
        await tester.pumpAndSettle();
        expect(closeCount, 0);
        expect(find.byType(ChatScreen), findsOneWidget);

        // Fast downward fling should dismiss with velocity and call onClose.
        await tester.fling(handleFinder, const Offset(0, 140), 900);
        await tester.pumpAndSettle();
        expect(closeCount, 1);
        expect(find.byType(ChatScreen), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'disableAnimations snaps immediately without BackdropFilter',
      (tester) async {
        bool visible = false;
        late StateSetter setHostState;

        await tester.pumpWidget(
          _buildTestApp(
            disableAnimations: true,
            overrides: [
              chatControllerProvider.overrideWith((_) => chatController),
            ],
            child: StatefulBuilder(
              builder: (context, setState) {
                setHostState = setState;
                return Scaffold(
                  body: Stack(
                    children: [
                      const Center(child: Text('Underlying Screen')),
                      AssistantChatOverlay(
                        visible: visible,
                        onClose: () => setState(() => visible = false),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );

        setHostState(() => visible = true);
        await tester.pump();

        expect(find.byType(ChatScreen), findsOneWidget);
        final opacity = tester.widget<Opacity>(
          find.descendant(
            of: find.byType(AssistantChatOverlay),
            matching: find.byType(Opacity),
          ),
        );
        expect(opacity.opacity, 1.0);
        expect(
          find.descendant(
            of: find.byType(AssistantChatOverlay),
            matching: find.byType(BackdropFilter),
          ),
          findsNothing,
        );

        // Closing also snaps immediately without lingering frames.
        setHostState(() => visible = false);
        await tester.pump();
        expect(find.byType(ChatScreen), findsNothing);
      },
    );

    testWidgets('scrim tap calls onClose', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      int closeCount = 0;

      await tester.pumpWidget(
        _buildTestApp(
          overrides: [
            chatControllerProvider.overrideWith((_) => chatController),
          ],
          child: Scaffold(
            body: Stack(
              children: [
                const Center(child: Text('Underlying Screen')),
                AssistantChatOverlay(
                  visible: true,
                  onClose: () => closeCount++,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap outside the panel's 12px left padding where the scrim is exposed.
      await tester.tapAt(const Offset(4, 200));
      await tester.pump();
      expect(closeCount, 1);
    });
  });

  group('CustomBottomNavBar spring physics', () {
    const navItems = [
      BottomNavBarItem(icon: Icons.fitness_center, label: 'Workouts'),
      BottomNavBarItem(icon: Icons.calendar_today, label: 'Plans'),
      BottomNavBarItem(icon: Icons.people, label: 'Social'),
      BottomNavBarItem(icon: Icons.business, label: 'Clients'),
      BottomNavBarItem(icon: Icons.person, label: 'Profile'),
    ];

    testWidgets('tapping switches tab and slides spring indicator smoothly',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      int currentIndex = 0;

      await tester.pumpWidget(
        _buildTestApp(
          child: StatefulBuilder(
            builder: (context, setState) {
              return Scaffold(
                body: const SizedBox.expand(),
                bottomNavigationBar: CustomBottomNavBar(
                  currentIndex: currentIndex,
                  onTap: (index) => setState(() => currentIndex = index),
                  items: navItems,
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final indicatorFinder = find.byKey(
        const ValueKey('bottom_nav_spring_indicator'),
      );
      expect(indicatorFinder, findsOneWidget);

      final initialLeft = tester.getTopLeft(indicatorFinder).dx;
      final targetCenter = tester.getCenter(find.text('Clients'));

      await tester.tap(find.text('Clients'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 45));

      final midLeft = tester.getTopLeft(indicatorFinder).dx;
      expect(midLeft, greaterThan(initialLeft));

      await tester.pumpAndSettle();
      final settledRect = tester.getRect(indicatorFinder);
      expect(settledRect.center.dx, closeTo(targetCenter.dx, 2.0));
      expect(currentIndex, 3);
      expect(tester.takeException(), isNull);
    });

    testWidgets('rapid multi-tab tapping mid-flight completes cleanly',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      int currentIndex = 0;

      await tester.pumpWidget(
        _buildTestApp(
          child: StatefulBuilder(
            builder: (context, setState) {
              return Scaffold(
                body: const SizedBox.expand(),
                bottomNavigationBar: CustomBottomNavBar(
                  currentIndex: currentIndex,
                  onTap: (index) => setState(() => currentIndex = index),
                  items: navItems,
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Clients'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));

      await tester.tap(find.text('Plans'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));

      await tester.tap(find.text('Profile'));
      await tester.pump();
      await tester.pumpAndSettle();

      final indicatorFinder = find.byKey(
        const ValueKey('bottom_nav_spring_indicator'),
      );
      final settledRect = tester.getRect(indicatorFinder);
      final profileCenter = tester.getCenter(find.text('Profile'));

      expect(currentIndex, 4);
      expect(settledRect.center.dx, closeTo(profileCenter.dx, 2.0));
      expect(tester.takeException(), isNull);
    });

    testWidgets('disableAnimations snaps indicator immediately',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      int currentIndex = 0;

      await tester.pumpWidget(
        _buildTestApp(
          disableAnimations: true,
          child: StatefulBuilder(
            builder: (context, setState) {
              return Scaffold(
                body: const SizedBox.expand(),
                bottomNavigationBar: CustomBottomNavBar(
                  currentIndex: currentIndex,
                  onTap: (index) => setState(() => currentIndex = index),
                  items: navItems,
                ),
              );
            },
          ),
        ),
      );
      await tester.pump();

      final targetCenter = tester.getCenter(find.text('Profile'));
      await tester.tap(find.text('Profile'));
      await tester.pump();

      final indicatorRect = tester.getRect(
        find.byKey(const ValueKey('bottom_nav_spring_indicator')),
      );
      expect(indicatorRect.center.dx, closeTo(targetCenter.dx, 2.0));
      expect(
        find.descendant(
          of: find.byType(CustomBottomNavBar),
          matching: find.byType(BackdropFilter),
        ),
        findsNothing,
      );
    });

    testWidgets(
      'renders at 320px width and 2.0x textScale with zero overflow and >= 48dp targets',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _buildTestApp(
            textScale: 2.0,
            child: Scaffold(
              body: const SizedBox.expand(),
              bottomNavigationBar: CustomBottomNavBar(
                currentIndex: 1,
                onTap: (_) {},
                items: const [
                  BottomNavBarItem(
                    icon: Icons.fitness_center,
                    label: 'Тренировки',
                  ),
                  BottomNavBarItem(
                    icon: Icons.schedule,
                    label: 'Планы тренировок',
                  ),
                  BottomNavBarItem(icon: Icons.people, label: 'Сообщество'),
                  BottomNavBarItem(icon: Icons.business, label: 'Клиенты'),
                  BottomNavBarItem(icon: Icons.bug_report, label: 'Отладка'),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final inkWells = find.descendant(
          of: find.byType(CustomBottomNavBar),
          matching: find.byType(InkWell),
        );
        expect(inkWells, findsNWidgets(5));
        for (int i = 0; i < 5; i++) {
          final size = tester.getSize(inkWells.at(i));
          expect(size.width, greaterThanOrEqualTo(48.0));
          expect(size.height, greaterThanOrEqualTo(48.0));
        }
      },
    );
  });
}
