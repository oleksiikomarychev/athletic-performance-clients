import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_app/config/theme/app_theme.dart';
import 'package:workout_app/config/theme/ui_dimensions.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/models/chat_message.dart';
import 'package:workout_app/providers/ambient_environment_provider.dart';
import 'package:workout_app/providers/chat_provider.dart';
import 'package:workout_app/screens/chat_screen.dart';
import 'package:workout_app/services/chat_service.dart';
import 'package:workout_app/services/user_analytics_service.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/instrument_surface.dart';
import 'package:workout_app/widgets/workout_detail/rest_timer_module.dart';

class _FakeChatService extends ChatService {
  final StreamController<ChatEvent> _fakeEvents =
      StreamController<ChatEvent>.broadcast();
  final StreamController<ChatConnectionState> _fakeConnection =
      StreamController<ChatConnectionState>.broadcast();

  ChatConnectionState _fakeState = ChatConnectionState.disconnected;
  final List<String> sentMessages = <String>[];
  int connectCalls = 0;
  int disconnectCalls = 0;
  int retryCalls = 0;

  @override
  Stream<ChatEvent> get events => _fakeEvents.stream;

  @override
  Stream<ChatConnectionState> get connectionStream => _fakeConnection.stream;

  @override
  ChatConnectionState get connectionState => _fakeState;

  void emitEvent(ChatEvent event) {
    if (!_fakeEvents.isClosed) {
      _fakeEvents.add(event);
    }
  }

  void emitConnection(ChatConnectionState next) {
    _fakeState = next;
    if (!_fakeConnection.isClosed) {
      _fakeConnection.add(next);
    }
  }

  @override
  Future<void> connect() async {
    connectCalls++;
  }

  @override
  Future<void> disconnect({bool graceful = true}) async {
    disconnectCalls++;
    emitConnection(ChatConnectionState.disconnected);
  }

  @override
  Future<void> retry() async {
    retryCalls++;
    emitConnection(ChatConnectionState.connected);
  }

  @override
  Future<void> sendMessage(String content) async {
    sentMessages.add(content);
    emitEvent(
      MessageReceivedEvent(
        ChatMessage(
          id: 'user_${sentMessages.length}',
          role: ChatRole.user,
          content: content,
          timestamp: DateTime.utc(2026, 12, 13, 10, 0),
          sessionId: 'sess-1',
        ),
      ),
    );
  }

  @override
  Future<void> sendContext(Map<String, dynamic> context) async {}

  @override
  void dispose() {
    _fakeEvents.close();
    _fakeConnection.close();
    super.dispose();
  }
}

void main() {
  group('ChatController reconnect preservation & persistence', () {
    test(
      'preserves messages on SessionStartedEvent reconnect and clears on clearHistory()',
      () async {
        final service = _FakeChatService();
        final controller = ChatController(
          service,
          enablePersistence: false,
          autoConnect: false,
        );
        addTearDown(() {
          controller.dispose();
          service.dispose();
        });

        service.emitEvent(const SessionStartedEvent('session-1'));
        service.emitEvent(
          MessageReceivedEvent(
            ChatMessage(
              id: 'm1',
              role: ChatRole.user,
              content: 'Analyze my active plan',
              timestamp: DateTime.utc(2026, 12, 13, 9, 0),
              sessionId: 'session-1',
            ),
          ),
        );
        service.emitEvent(
          MessageReceivedEvent(
            ChatMessage(
              id: 'm2',
              role: ChatRole.assistant,
              content: 'Your squat intensity is trending up.',
              timestamp: DateTime.utc(2026, 12, 13, 9, 1),
              sessionId: 'session-1',
            ),
          ),
        );
        service.emitEvent(const ErrorEvent('Temporary disconnect'));
        service.emitEvent(const TypingEvent(true));
        await Future<void>.delayed(Duration.zero);

        expect(controller.state.messages, hasLength(2));
        expect(controller.state.errorMessage, 'Temporary disconnect');
        expect(controller.state.isTyping, isTrue);

        // Reconnect produces a new SessionStartedEvent — must NOT wipe messages!
        service.emitEvent(const SessionStartedEvent('session-2'));
        await Future<void>.delayed(Duration.zero);

        expect(controller.state.sessionId, 'session-2');
        expect(controller.state.errorMessage, isNull);
        expect(controller.state.isTyping, isFalse);
        expect(controller.state.messages, hasLength(2));
        expect(controller.state.messages.first.content, 'Analyze my active plan');

        await controller.clearHistory();
        expect(controller.state.messages, isEmpty);
        expect(controller.state.lastMassEditResult, isNull);
      },
    );

    test(
      'persists last 40 messages in SharedPreferences and restores them cleanly',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final service1 = _FakeChatService();
        final controller1 = ChatController(
          service1,
          enablePersistence: true,
          autoConnect: false,
        );

        for (int i = 1; i <= 45; i++) {
          service1.emitEvent(
            MessageReceivedEvent(
              ChatMessage(
                id: 'msg_$i',
                role: i.isOdd ? ChatRole.user : ChatRole.assistant,
                content: 'Message #$i',
                timestamp: DateTime.utc(2026, 12, 13, 10, i % 60),
                sessionId: 'sess-1',
              ),
            ),
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));

        controller1.dispose();
        service1.dispose();

        final service2 = _FakeChatService();
        final controller2 = ChatController(
          service2,
          enablePersistence: true,
          autoConnect: false,
        );
        addTearDown(() {
          controller2.dispose();
          service2.dispose();
        });

        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(controller2.state.messages, hasLength(40));
        expect(controller2.state.messages.first.id, 'msg_6');
        expect(controller2.state.messages.last.id, 'msg_45');

        await controller2.clearHistory();
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString(ChatController.chatHistoryPrefsKey), isNull);
      },
    );
  });

  group('ChatScreen empty state, quick prompts & clear history', () {
    testWidgets(
      'renders welcome InstrumentSurface and quick prompts without overflow at 320px @ 2.0x',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final service = _FakeChatService();
        final controller = ChatController(
          service,
          enablePersistence: false,
          autoConnect: false,
        );
        addTearDown(() {
          service.dispose();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              chatServiceProvider.overrideWithValue(service),
              chatControllerProvider.overrideWith((_) => controller),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: AppTheme.darkTheme(density: UiDensity.compact),
              home: const MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(2.0)),
                child: ChatScreen(),
              ),
            ),
          ),
        );

        await tester.pump();
        expect(tester.takeException(), isNull);

        expect(find.byKey(const ValueKey('chat_empty_welcome_card')), findsOneWidget);
        expect(find.byKey(const ValueKey('chat_quick_prompt_plan')), findsOneWidget);
        expect(find.byKey(const ValueKey('chat_quick_prompt_mass_edit')), findsOneWidget);
        expect(find.byKey(const ValueKey('chat_quick_prompt_generator')), findsOneWidget);
        expect(find.byKey(const ValueKey('chat_clear_history_button')), findsNothing);

        // Verify >= 48dp interactive targets on quick prompts.
        for (final key in const [
          ValueKey('chat_quick_prompt_plan'),
          ValueKey('chat_quick_prompt_mass_edit'),
          ValueKey('chat_quick_prompt_generator'),
        ]) {
          final size = tester.getSize(find.byKey(key));
          expect(size.height, greaterThanOrEqualTo(48.0));
          expect(size.width, greaterThanOrEqualTo(48.0));
        }

        // Tapping /mass_edit populates input field without throwing.
        await tester.ensureVisible(
          find.byKey(const ValueKey('chat_quick_prompt_mass_edit')),
        );
        await tester.tap(find.byKey(const ValueKey('chat_quick_prompt_mass_edit')));
        await tester.pump();
        expect(tester.takeException(), isNull);

        final textField = tester.widget<TextField>(find.byType(TextField));
        expect(textField.controller?.text, '/mass_edit ');

        // Connect and tap "Analyze my active plan" to submit immediately.
        service.emitConnection(ChatConnectionState.connected);
        await tester.pump();
        await tester.ensureVisible(
          find.byKey(const ValueKey('chat_quick_prompt_plan')),
        );
        await tester.tap(find.byKey(const ValueKey('chat_quick_prompt_plan')));
        await tester.pump();

        expect(service.sentMessages, contains('Analyze my active plan'));
        expect(find.byKey(const ValueKey('chat_clear_history_button')), findsOneWidget);

        final clearBtnSize = tester.getSize(
          find.byKey(const ValueKey('chat_clear_history_button')),
        );
        expect(clearBtnSize.width, greaterThanOrEqualTo(48.0));
        expect(clearBtnSize.height, greaterThanOrEqualTo(48.0));

        // Tap clear history -> returns to welcome state.
        await tester.tap(find.byKey(const ValueKey('chat_clear_history_button')));
        await tester.pump();
        expect(controller.state.messages, isEmpty);
        expect(find.byKey(const ValueKey('chat_empty_welcome_card')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('RestTimerController & RestTimerModule', () {
    test('controller handles presets, adjustments, pause, reset, and auto-start', () {
      final controller = RestTimerController();
      addTearDown(controller.dispose);

      expect(controller.presetSeconds, 90);
      expect(controller.remainingSeconds, 90);
      expect(controller.formattedRemaining, '01:30');
      expect(controller.isRunning, isFalse);
      expect(controller.isFinished, isFalse);
      expect(controller.autoStartOnSetComplete, isTrue);

      controller.selectPreset(120);
      expect(controller.presetSeconds, 120);
      expect(controller.remainingSeconds, 120);
      expect(controller.formattedRemaining, '02:00');

      controller.adjustBy(15);
      expect(controller.remainingSeconds, 135);
      expect(controller.formattedRemaining, '02:15');

      controller.adjustBy(-200);
      expect(controller.remainingSeconds, 0);
      expect(controller.isFinished, isTrue);
      expect(controller.isRunning, isFalse);

      controller.reset();
      expect(controller.remainingSeconds, 120);
      expect(controller.isFinished, isFalse);

      controller.toggleAutoStart();
      expect(controller.autoStartOnSetComplete, isFalse);
    });

    testWidgets(
      'RestTimerModule selects preset, adjusts +15s/-15s, ticks down, pauses, resets cleanly at 320px @ 2.0x',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final controller = RestTimerController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: AppTheme.darkTheme(density: UiDensity.compact),
            home: MediaQuery(
              data: const MediaQueryData(
                textScaler: TextScaler.linear(2.0),
                disableAnimations: true,
              ),
              child: AmbientScaffoldShell(
                environment: const TrainingEnvironmentData(
                  state: TrainingEnvironmentState.liveExecution,
                  peakIntensity: 85,
                  avgRpe: 8.5,
                  totalSets: 5,
                  badgeLabel: 'LIVE',
                  tacticalBriefing: 'Live session active.',
                  carrotSnarkBriefing: 'Move the bar.',
                ),
                body: ListView(
                  padding: const EdgeInsets.all(10),
                  children: [
                    RestTimerModule(controller: controller),
                  ],
                ),
              ),
            ),
          ),
        );

        await tester.pump();
        expect(tester.takeException(), isNull);

        // Verify tabular figures on countdown text.
        final countdownText = tester.widget<Text>(
          find.byKey(const ValueKey('rest_timer_countdown')),
        );
        expect(
          countdownText.style?.fontFeatures,
          contains(const FontFeature.tabularFigures()),
        );
        expect(countdownText.data, '01:30');

        // Verify Max Border Depth = 1 (zero nested BoxDecoration borders inside InstrumentSurface).
        final surfaceFinder = find.byKey(const ValueKey('rest_timer_module'));
        expect(surfaceFinder, findsOneWidget);
        expect(
          tester.widget<InstrumentSurface>(surfaceFinder).tier,
          GlassTier.card,
        );
        final innerContainers = find.descendant(
          of: surfaceFinder,
          matching: find.byType(Container),
        );
        for (final element in innerContainers.evaluate()) {
          final container = element.widget as Container;
          final decoration = container.decoration;
          if (decoration is BoxDecoration) {
            expect(decoration.border, isNull);
          }
        }

        // Verify >= 48dp targets on all interactive controls.
        for (final key in const [
          ValueKey('rest_timer_preset_60s'),
          ValueKey('rest_timer_preset_90s'),
          ValueKey('rest_timer_preset_120s'),
          ValueKey('rest_timer_preset_180s'),
          ValueKey('rest_timer_minus_15'),
          ValueKey('rest_timer_toggle'),
          ValueKey('rest_timer_plus_15'),
          ValueKey('rest_timer_reset'),
          ValueKey('rest_timer_autostart_toggle'),
        ]) {
          final size = tester.getSize(find.byKey(key));
          expect(size.height, greaterThanOrEqualTo(48.0));
          expect(size.width, greaterThanOrEqualTo(48.0));
        }

        // Select 90s preset, tap +15s -> 01:45.
        await tester.tap(find.byKey(const ValueKey('rest_timer_preset_90s')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('rest_timer_plus_15')));
        await tester.pump();
        expect(find.text('01:45'), findsOneWidget);

        // Start timer and advance 3 seconds -> 01:42.
        await tester.tap(find.byKey(const ValueKey('rest_timer_toggle')));
        await tester.pump();
        expect(find.text('RESTING'), findsOneWidget);

        await tester.pump(const Duration(seconds: 3));
        expect(find.text('01:42'), findsOneWidget);

        // Pause freezes remaining seconds across further elapsed time.
        await tester.tap(find.byKey(const ValueKey('rest_timer_toggle')));
        await tester.pump();
        expect(find.text('PAUSED'), findsOneWidget);

        await tester.pump(const Duration(seconds: 5));
        expect(find.text('01:42'), findsOneWidget);

        // Reset restores selected 90s preset (01:30).
        await tester.tap(find.byKey(const ValueKey('rest_timer_reset')));
        await tester.pump();
        expect(find.text('01:30'), findsOneWidget);
        expect(find.text('READY'), findsOneWidget);

        // -15s subtracts 15 seconds -> 01:15.
        await tester.tap(find.byKey(const ValueKey('rest_timer_minus_15')));
        await tester.pump();
        expect(find.text('01:15'), findsOneWidget);

        expect(tester.takeException(), isNull);
      },
    );
  });

  group('UserAnalyticsService placeholder-free metrics', () {
    test('resolveUserExperienceLevel falls back to unknown and trims valid values', () {
      final analytics = UserAnalyticsService.instance;
      expect(analytics.resolveUserExperienceLevel(null), 'unknown');
      expect(analytics.resolveUserExperienceLevel(''), 'unknown');
      expect(analytics.resolveUserExperienceLevel('   '), 'unknown');
      expect(analytics.resolveUserExperienceLevel('  advanced  '), 'advanced');
      expect(analytics.resolveUserExperienceLevel('beginner'), 'beginner');
    });

    test('calculateDropoutRate computes accurate percentage and guards non-positive denominators', () {
      final analytics = UserAnalyticsService.instance;
      expect(
        analytics.calculateDropoutRate(5, totalActivePlans: 25),
        closeTo(20.0, 0.0001),
      );
      expect(
        analytics.calculateDropoutRate(5, totalActivePlans: 0),
        0.0,
      );
      expect(
        analytics.calculateDropoutRate(5, totalActivePlans: -10),
        0.0,
      );
      expect(
        analytics.calculateDropoutRate(5),
        0.0,
      );
      expect(
        analytics.calculateDropoutRate(50, totalActivePlans: 10),
        100.0,
      );
      expect(
        analytics.calculateDropoutRate(-3, totalActivePlans: 10),
        0.0,
      );
    });
  });
}
