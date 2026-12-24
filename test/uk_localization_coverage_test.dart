import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_app/config/theme/app_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/models/crm_analytics.dart';
import 'package:workout_app/models/crm_coach_athlete_link.dart';
import 'package:workout_app/providers/chat_provider.dart';
import 'package:workout_app/screens/chat_screen.dart';
import 'package:workout_app/screens/coach/coach_dashboard_screen.dart';
import 'package:workout_app/screens/coaching/my_coaches_screen.dart';
import 'package:workout_app/screens/settings/settings_home_screen.dart';
import 'package:workout_app/screens/settings/settings_import_screen.dart';
import 'package:workout_app/screens/social/social_feed_screen.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/chat_service.dart';
import 'package:workout_app/services/service_locator.dart' as sl;
import 'package:workout_app/services/social_service.dart';
import 'package:workout_app/widgets/workout_detail/rest_timer_module.dart';

class _FakeSocialService extends Fake implements SocialService {
  @override
  Future<SocialFeedPage> getWorkoutFeedPage({
    int limit = 20,
    String scope = 'home',
    String? contextType,
    String? cursor,
    String? expand,
  }) async {
    return const SocialFeedPage(
      posts: [
        {
          'id': 'post-1',
          'author_id': 'coach-1',
          'firebase_uid': 'coach-1',
          'content': 'Heavy squat block complete',
          'scope': 'public',
          'reactions': [
            {'type': 'like', 'count': 3, 'user_reacted': false},
          ],
          'user_reacted': false,
        },
      ],
      cursor: 'next-cursor',
      hasMore: true,
    );
  }

  @override
  Future<List<Map<String, dynamic>>> getUsersByIds(List<String> userIds) async {
    return const [
      {'user_id': 'coach-1', 'display_name': 'Coach Olena'},
    ];
  }

  @override
  Future<Set<String>> getMySubscriptions({int limit = 100}) async {
    return const <String>{};
  }
}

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

Widget _wrapUkNarrowApp(
  Widget home, {
  List<Override> overrides = const [],
}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      locale: const Locale('uk'),
      theme: AppTheme.darkTheme(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: true,
          textScaler: const TextScaler.linear(2.0),
        ),
        child: child!,
      ),
      home: home,
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets(
    'SettingsHomeScreen renders Ukrainian copy without overflow at 320px @ 2.0x',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _wrapUkNarrowApp(
          const SettingsHomeScreen(showDebugToolsOverride: false),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('КЕРУВАННЯ ІНСТРУМЕНТОМ'), findsOneWidget);
      expect(find.text('Простір і акаунт'), findsOneWidget);
      expect(
        find.text('Тема, щільність, мова, коучинг і акаунт'),
        findsOneWidget,
      );
      expect(find.text('Політика конфіденційності та умови'), findsOneWidget);
      expect(find.text('INSTRUMENT CONTROL'), findsNothing);
    },
  );

  testWidgets(
    'SettingsImportScreen renders Ukrainian copy without overflow at 320px @ 2.0x',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _wrapUkNarrowApp(const SettingsImportScreen()),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('ІМПОРТ CSV-ДАНИХ'), findsOneWidget);
      expect(find.text('Експорт тренувань Hevy'), findsOneWidget);
      expect(find.text('Обрати CSV-файл'), findsOneWidget);
      expect(find.text('CSV DATA PIPELINE'), findsNothing);
    },
  );

  testWidgets(
    'SocialFeedScreen renders Ukrainian copy without overflow at 320px @ 2.0x',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final fakeSocial = _FakeSocialService();
      await tester.pumpWidget(
        _wrapUkNarrowApp(
          const SocialFeedScreen(),
          overrides: [
            sl.socialServiceProvider.overrideWithValue(fakeSocial),
            socialCurrentUserIdProvider.overrideWithValue('me-1'),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('ЖУРНАЛ ТРЕНУВАННЯ'), findsOneWidget);
      expect(find.text('Підписатися'), findsOneWidget);
      expect(find.text('Завантажити ще'), findsOneWidget);
      expect(find.text('WORKOUT LOG'), findsNothing);
      expect(find.text('Load more'), findsNothing);
    },
  );

  testWidgets(
    'CoachDashboardScreen renders Ukrainian copy without overflow at 320px @ 2.0x',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final summary = CoachSummaryAnalyticsModel(
        coachId: 'coach-1',
        generatedAt: DateTime(2026, 5, 1),
        weeks: 12,
        totalAthletes: 12,
        activeLinks: 10,
        avgSessionsPerWeek: 3.8,
        inactiveAthletesCount: 2,
        avgPlanAdherence: 0.86,
        avgIntensity: 78.5,
        avgEffort: 8.1,
        segmentCounts: const {'on_track': 8, 'at_risk': 2},
      );

      await tester.pumpWidget(
        _wrapUkNarrowApp(
          const CoachDashboardScreen(),
          overrides: [
            coachSummaryAnalyticsProvider.overrideWith((ref) async => summary),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('ПАНЕЛЬ ТРЕНЕРА · ТЕЛЕМЕТРІЯ'), findsOneWidget);
      expect(find.text('Огляд портфоліо'), findsOneWidget);
      expect(find.text('УВАГА'), findsOneWidget);
      expect(find.text('Portfolio Overview'), findsNothing);
    },
  );

  testWidgets(
    'MyCoachesScreen renders Ukrainian copy without overflow at 320px @ 2.0x',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final link = CoachAthleteLink(
        id: 1,
        coachId: 'coach-1',
        athleteId: 'ath-1',
        status: 'pending',
        channelId: null,
        note: 'Strength prep',
        createdAt: DateTime.utc(2026, 5, 1),
        updatedAt: DateTime.utc(2026, 5, 1),
      );

      await tester.pumpWidget(
        _wrapUkNarrowApp(
          const MyCoachesScreen(),
          overrides: [
            myCoachesSWRMetaProvider.overrideWith(
              (ref) => Stream.value(
                SwrSnapshot<List<CoachAthleteLink>>(
                  data: [link],
                  fromCache: false,
                  isExpired: false,
                  isOfflineFallback: false,
                ),
              ),
            ),
            myCoachesProvider.overrideWith((ref) => Stream.value([link])),
            coachDisplayNameProvider('coach-1')
                .overrideWith((ref) async => 'Coach Olena'),
            coachSubscriptionStatusProvider(1)
                .overrideWith((ref) async => const {'active': false}),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('КОУЧИНГ'), findsOneWidget);
      expect(
        find.text('Чат стане доступним після підтвердження'),
        findsOneWidget,
      );
      expect(find.text('Підписка: неактивна'), findsOneWidget);
      expect(find.text('COACHING'), findsNothing);
    },
  );

  testWidgets(
    'ChatScreen renders Ukrainian empty state without overflow at 320px @ 2.0x',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final fakeChat = _FakeChatService();
      final controller = ChatController(
        fakeChat,
        enablePersistence: false,
        autoConnect: false,
      );
      addTearDown(() {
        controller.dispose();
        fakeChat.dispose();
      });

      await tester.pumpWidget(
        _wrapUkNarrowApp(
          const Scaffold(body: ChatScreen(embedded: true)),
          overrides: [
            chatControllerProvider.overrideWith((ref) => controller),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('ШІ-АСИСТЕНТ'), findsOneWidget);
      expect(find.text('Проаналізуй мій активний план'), findsOneWidget);
      expect(find.text('AI ASSISTANT'), findsNothing);
    },
  );

  testWidgets(
    'RestTimerModule renders Ukrainian copy without overflow at 320px @ 2.0x',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final controller = RestTimerController(initialPresetSeconds: 90);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrapUkNarrowApp(
          Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: RestTimerModule(controller: controller),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('ТАЙМЕР ВІДПОЧИНКУ'), findsOneWidget);
      expect(find.text('ГОТОВО'), findsOneWidget);
      expect(find.text('АВТО УВІМК.'), findsOneWidget);
      expect(find.text('Старт'), findsOneWidget);
      expect(find.text('Скинути'), findsOneWidget);
      expect(find.text('REST TIMER'), findsNothing);
    },
  );
}
