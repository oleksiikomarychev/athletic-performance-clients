import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth, User;
import 'package:firebase_core/firebase_core.dart' show Firebase, FirebaseApp;
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workout_app/config/constants/route_names.dart';
import 'package:workout_app/config/theme/app_theme.dart';
import 'package:workout_app/features/auth/sign_in_screen.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/models/crm_coach_athlete_link.dart';
import 'package:workout_app/models/exercise_definition.dart';
import 'package:workout_app/models/exercise_instance.dart';
import 'package:workout_app/models/exercise_set_dto.dart';
import 'package:workout_app/models/user_profile.dart';
import 'package:workout_app/models/workout.dart';
import 'package:workout_app/models/workout_session.dart';
import 'package:workout_app/providers/providers.dart';
import 'package:workout_app/screens/coach/coach_chat_screen.dart';
import 'package:workout_app/screens/coaching/my_coaches_screen.dart';
import 'package:workout_app/screens/session_log_screen.dart';
import 'package:workout_app/screens/user_profile_screen.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/exercise_service.dart';
import 'package:workout_app/services/service_locator.dart' as sl;
import 'package:workout_app/services/workout_service.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/primary_app_bar.dart';

class _FakeFirebaseAuth extends Fake implements FirebaseAuth {
  @override
  FirebaseApp get app => Firebase.app();

  @override
  User? get currentUser => null;
}

class _ScriptedWorkoutService extends Fake implements WorkoutService {
  final Future<Workout> Function(int id) onGetWorkout;
  int callCount = 0;

  _ScriptedWorkoutService(this.onGetWorkout);

  @override
  Future<Workout> getWorkoutWithDetails(int id) {
    callCount++;
    return onGetWorkout(id);
  }
}

class _FakeExerciseService extends Fake implements ExerciseService {
  final List<ExerciseDefinition> definitions;

  _FakeExerciseService(this.definitions);

  @override
  Future<List<ExerciseDefinition>> getExercisesByIds(List<int> ids) async {
    return definitions.where((d) => ids.contains(d.id)).toList();
  }
}

Widget _wrapNarrowApp(
  Widget home, {
  List<Override> overrides = const [],
  double textScale = 2.0,
  RouteFactory? onGenerateRoute,
}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: AppTheme.darkTheme(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      onGenerateRoute: onGenerateRoute,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: true,
          textScaler: TextScaler.linear(textScale),
        ),
        child: child!,
      ),
      home: home,
    ),
  );
}

WorkoutSession _sampleSession() {
  return WorkoutSession(
    id: 42,
    workoutId: 777,
    startedAt: DateTime(2026, 5, 1, 9, 0),
    finishedAt: DateTime(2026, 5, 1, 10, 2, 5),
    status: 'completed',
    durationSeconds: 3725,
    progress: const <String, dynamic>{
      'completed': <String, dynamic>{
        '1': <int>[10],
      },
    },
  );
}

Workout _sampleWorkout() {
  return const Workout(
    id: 777,
    name: 'Upper Strength A',
    exerciseInstances: [
      ExerciseInstance(
        id: 1,
        exerciseListId: 101,
        sets: [
          ExerciseSetDto(id: 10, reps: 5, weight: 100.0, rpe: 8.0),
          ExerciseSetDto(id: 11, reps: 5, weight: 100.0, rpe: 8.5),
        ],
      ),
    ],
  );
}

UserProfile _sampleUserProfile() {
  final now = DateTime.utc(2026, 4, 1);
  return UserProfile(
    userId: 'athlete-1',
    displayName: 'Alex Athlete',
    bio: 'Strength training',
    photoUrl: null,
    isPublic: true,
    createdAt: now,
    updatedAt: now,
    settings: const UserSettings(
      unitSystem: 'metric',
      locale: 'en',
      timezone: 'UTC',
      notificationsEnabled: true,
    ),
  );
}

void main() {
  group('formatSessionDuration', () {
    test('formats null, zero, seconds, minutes, and hours cleanly', () {
      expect(formatSessionDuration(null), '0s');
      expect(formatSessionDuration(0), '0s');
      expect(formatSessionDuration(-12), '0s');
      expect(formatSessionDuration(45), '45s');
      expect(formatSessionDuration(60), '1m');
      expect(formatSessionDuration(725), '12m 5s');
      expect(formatSessionDuration(3600), '1h');
      expect(formatSessionDuration(3725), '1h 2m');
    });
  });

  group('SessionLogScreen polish & error handling', () {
    testWidgets(
      'uses AmbientScaffoldShell, formats duration with tabularFigures, and hides RAW PROGRESS / WORKOUT ID at 320px @ 2.0x',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final workoutService = _ScriptedWorkoutService(
          (_) async => _sampleWorkout(),
        );
        final exerciseService = _FakeExerciseService(const [
          ExerciseDefinition(id: 101, name: 'Bench Press'),
        ]);

        await tester.pumpWidget(
          _wrapNarrowApp(
            SessionLogScreen(session: _sampleSession()),
            overrides: [
              sl.workoutServiceProvider.overrideWithValue(workoutService),
              sl.exerciseServiceProvider.overrideWithValue(exerciseService),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(AmbientScaffoldShell), findsOneWidget);
        expect(find.byType(PrimaryAppBar), findsOneWidget);
        expect(find.text('Upper Strength A'), findsOneWidget);
        expect(find.text('Bench Press'), findsOneWidget);

        final durationFinder = find.text('1h 2m');
        expect(durationFinder, findsOneWidget);
        final durationText = tester.widget<Text>(durationFinder);
        expect(
          durationText.style?.fontFeatures,
          contains(const FontFeature.tabularFigures()),
        );

        expect(find.textContaining('RAW PROGRESS'), findsNothing);
        expect(find.textContaining('Diagnostics only'), findsNothing);
        expect(find.textContaining('WORKOUT ID'), findsNothing);
        expect(find.textContaining('3725 s'), findsNothing);
        expect(find.textContaining('{completed:'), findsNothing);
      },
    );

    testWidgets(
      'surfaces error state with >=48dp Retry button on workout load failure and recovers on retry at 320px @ 2.0x',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        var shouldFail = true;
        final workoutService = _ScriptedWorkoutService((_) async {
          if (shouldFail) {
            throw Exception('Network unavailable');
          }
          return _sampleWorkout();
        });
        final exerciseService = _FakeExerciseService(const [
          ExerciseDefinition(id: 101, name: 'Bench Press'),
        ]);

        await tester.pumpWidget(
          _wrapNarrowApp(
            SessionLogScreen(session: _sampleSession()),
            overrides: [
              sl.workoutServiceProvider.overrideWithValue(workoutService),
              sl.exerciseServiceProvider.overrideWithValue(exerciseService),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(workoutService.callCount, 1);
        expect(find.textContaining('RAW PROGRESS'), findsNothing);
        expect(find.textContaining('WORKOUT ID'), findsNothing);

        final retryFinder = find.byKey(
          const ValueKey('session_log_retry_button'),
        );
        expect(retryFinder, findsOneWidget);
        final retrySize = tester.getSize(retryFinder);
        expect(retrySize.width, greaterThanOrEqualTo(48));
        expect(retrySize.height, greaterThanOrEqualTo(48));

        shouldFail = false;
        await Scrollable.ensureVisible(
          tester.element(retryFinder),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        await tester.tap(retryFinder);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(workoutService.callCount, 2);
        expect(retryFinder, findsNothing);
        expect(find.text('Bench Press'), findsOneWidget);
        expect(find.text('Upper Strength A'), findsOneWidget);
      },
    );
  });

  group('SignInScreen branding', () {
    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      setupFirebaseCoreMocks();
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
    });

    testWidgets(
      'renders branded Workout App emblem without stock FlutterLogo at 320px @ 2.0x',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 820));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrapNarrowApp(SignInScreen(auth: _FakeFirebaseAuth())),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(FlutterLogo), findsNothing);
        expect(
          find.byKey(const ValueKey('sign_in_brand_emblem')),
          findsOneWidget,
        );
        expect(find.byIcon(Icons.fitness_center_rounded), findsOneWidget);
        expect(find.text('Workout App'), findsOneWidget);

        final termsFinder = find.text('Terms of Service');
        expect(termsFinder, findsOneWidget);
        final termsButton = find.ancestor(
          of: termsFinder,
          matching: find.byType(TextButton),
        );
        expect(tester.getSize(termsButton).height, greaterThanOrEqualTo(48));
      },
    );
  });

  group('MyCoachesScreen copy & navigation args', () {
    testWidgets(
      'omits COACH LINK and raw Channel UUIDs while preserving CoachChatScreenArgs at 320px @ 2.0x',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 820));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        CoachChatScreenArgs? capturedArgs;

        final links = [
          CoachAthleteLink(
            id: 1,
            coachId: 'coach-1',
            athleteId: 'athlete-1',
            status: 'active',
            channelId: 'chan-uuid-1234-5678',
            createdAt: DateTime(2026, 4, 1),
            updatedAt: DateTime(2026, 4, 10),
          ),
          CoachAthleteLink(
            id: 2,
            coachId: 'coach-2',
            athleteId: 'athlete-1',
            status: 'pending',
            channelId: null,
            createdAt: DateTime(2026, 4, 12),
            updatedAt: DateTime(2026, 4, 12),
          ),
        ];

        await tester.pumpWidget(
          _wrapNarrowApp(
            const MyCoachesScreen(),
            overrides: [
              myCoachesSWRMetaProvider.overrideWith(
                (ref) => Stream.value(
                  SwrSnapshot<List<CoachAthleteLink>>(
                    data: links,
                    fromCache: false,
                    isExpired: false,
                    isOfflineFallback: false,
                  ),
                ),
              ),
              myCoachesProvider.overrideWith((ref) => Stream.value(links)),
              coachDisplayNameProvider('coach-1').overrideWith(
                (ref) async => 'Coach Elena',
              ),
              coachDisplayNameProvider('coach-2').overrideWith(
                (ref) async => 'Coach Marcus',
              ),
              coachSubscriptionStatusProvider(1).overrideWith(
                (ref) async => const <String, dynamic>{
                  'active': true,
                  'valid_until': '2026-06-01',
                },
              ),
              coachSubscriptionStatusProvider(2).overrideWith(
                (ref) async => const <String, dynamic>{'active': false},
              ),
            ],
            onGenerateRoute: (settings) {
              if (settings.name == RouteNames.coachChat) {
                capturedArgs = settings.arguments as CoachChatScreenArgs?;
                return MaterialPageRoute(
                  builder: (_) =>
                      const Scaffold(body: Center(child: Text('CHAT_TARGET'))),
                );
              }
              return null;
            },
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('COACHING'), findsNWidgets(2));
        expect(find.text('Coach Elena'), findsOneWidget);
        expect(find.text('Coach Marcus'), findsOneWidget);
        expect(find.textContaining('COACH LINK'), findsNothing);
        expect(find.textContaining('Channel:'), findsNothing);
        expect(find.textContaining('chan-uuid-1234-5678'), findsNothing);
        expect(
          find.text('Chat becomes available once approved'),
          findsOneWidget,
        );

        final chatButton = find.text('Chat').first;
        await Scrollable.ensureVisible(
          tester.element(chatButton),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        await tester.tap(chatButton);
        await tester.pumpAndSettle();

        expect(find.text('CHAT_TARGET'), findsOneWidget);
        expect(capturedArgs, isNotNull);
        expect(capturedArgs!.channelId, 'chan-uuid-1234-5678');
        expect(capturedArgs!.peerUserId, 'coach-1');
        expect(capturedArgs!.peerDisplayName, 'Coach Elena');
        expect(capturedArgs!.viewerRole, 'athlete');
      },
    );
  });

  group('UserProfileScreen Avatar tool', () {
    testWidgets(
      'omits internal model name and randomizes prompt via >=48dp dice button at 320px @ 2.0x',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 820));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        late ProviderContainer container;
        final profile = _sampleUserProfile();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              userProfileSWRMetaProvider.overrideWith(
                (ref) => Stream.value(
                  SwrSnapshot<UserProfile>(
                    data: profile,
                    fromCache: false,
                    isExpired: false,
                    isOfflineFallback: false,
                  ),
                ),
              ),
              userProfileProvider.overrideWith(
                (ref) => Stream.value(profile),
              ),
              profileAggregatesSWRMetaProvider.overrideWith(
                (ref) => Stream.value(
                  SwrSnapshot<UserStats>(
                    data: UserStats.empty(),
                    fromCache: false,
                    isExpired: false,
                    isOfflineFallback: false,
                  ),
                ),
              ),
              profileAggregatesProvider.overrideWith(
                (ref) => Stream.value(UserStats.empty()),
              ),
              profileWorkoutHistoryAnalyticsProvider.overrideWith(
                (ref) => Stream.value(null),
              ),
              completedSessionsProvider.overrideWith(
                (ref) => Stream.value(const []),
              ),
            ],
            child: Consumer(
              builder: (context, ref, _) {
                container = ProviderScope.containerOf(context, listen: false);
                return MaterialApp(
                  theme: AppTheme.darkTheme(),
                  localizationsDelegates:
                      AppLocalizations.localizationsDelegates,
                  supportedLocales: AppLocalizations.supportedLocales,
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context).copyWith(
                      disableAnimations: true,
                      textScaler: const TextScaler.linear(2.0),
                    ),
                    child: child!,
                  ),
                  home: const UserProfileScreen(),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);

        final avatarTrigger = find.byIcon(Icons.auto_awesome);
        expect(avatarTrigger, findsOneWidget);
        await tester.tap(avatarTrigger);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.textContaining('fofr/sdxl-emoji'), findsNothing);

        final diceFinder = find.byKey(
          const ValueKey('avatar_randomize_prompt_button'),
        );
        expect(diceFinder, findsOneWidget);
        final diceSize = tester.getSize(diceFinder);
        expect(diceSize.width, greaterThanOrEqualTo(48));
        expect(diceSize.height, greaterThanOrEqualTo(48));

        final fieldFinder = find.byKey(const ValueKey('avatar_prompt_field'));
        expect(fieldFinder, findsOneWidget);
        expect(tester.widget<TextField>(fieldFinder).controller?.text, isEmpty);

        await tester.tap(diceFinder);
        await tester.pumpAndSettle();

        final firstPrompt =
            tester.widget<TextField>(fieldFinder).controller?.text ?? '';
        expect(firstPrompt, isNotEmpty);
        expect(container.read(avatarPromptProvider), firstPrompt);

        await tester.tap(diceFinder);
        await tester.pumpAndSettle();

        final secondPrompt =
            tester.widget<TextField>(fieldFinder).controller?.text ?? '';
        expect(secondPrompt, isNotEmpty);
        expect(secondPrompt, isNot(equals(firstPrompt)));
        expect(container.read(avatarPromptProvider), secondPrompt);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
