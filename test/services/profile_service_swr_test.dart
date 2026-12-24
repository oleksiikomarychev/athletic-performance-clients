import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_app/config/api_config.dart';
import 'package:workout_app/config/cache_groups.dart';
import 'package:workout_app/config/theme/app_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/models/user_summary.dart';
import 'package:workout_app/models/workout.dart';
import 'package:workout_app/providers/app_locale_provider.dart';
import 'package:workout_app/providers/plan_catalog_provider.dart';
import 'package:workout_app/providers/providers.dart';
import 'package:workout_app/screens/home_screen_new.dart';
import 'package:workout_app/screens/social/social_feed_screen.dart';
import 'package:workout_app/screens/workouts_screen.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/local_cache_store.dart';
import 'package:workout_app/services/profile_service.dart';
import 'package:workout_app/services/service_locator.dart' as sl;
import 'package:workout_app/services/workout_service.dart';

class _NoopApiClient extends Fake implements ApiClient {}

class _FakeWorkoutService extends Fake implements WorkoutService {
  @override
  Stream<List<Workout>> getWorkoutsByTypeSWR(
    WorkoutType workoutType, {
    int ttlSeconds = 60,
  }) => Stream.value(const <Workout>[]);
}

class _FakePlanCatalogController extends PlanCatalogController {
  _FakePlanCatalogController() : super(_NoopApiClient());

  @override
  Future<void> refresh() async {}
}

void main() {
  late SharedPreferences prefs;
  late LocalCacheStore cacheStore;

  const baseUrl = 'https://api.example.com';
  const userId = 'user-42';

  String cacheKeyFor(String endpoint) {
    final ns = '${Uri.encodeComponent(baseUrl)}:${Uri.encodeComponent(userId)}';
    return 'cache:v1:$ns:GET:${Uri.encodeComponent(endpoint)}';
  }

  Map<String, dynamic> profileJson({
    String displayName = 'Alex Athlete',
    String locale = 'uk',
    bool coachingEnabled = false,
  }) {
    return {
      'user_id': userId,
      'display_name': displayName,
      'bio': 'Strength athlete',
      'photo_url': null,
      'is_public': true,
      'created_at': '2026-01-01T00:00:00Z',
      'updated_at': '2026-04-01T00:00:00Z',
      'settings': {
        'unit_system': 'metric',
        'locale': locale,
        'timezone': 'Europe/Kyiv',
        'notifications_enabled': true,
      },
      if (coachingEnabled)
        'coaching': {
          'enabled': true,
          'tagline': 'Strength coach',
          'description': 'Programming',
          'specializations': ['strength'],
          'languages': ['uk'],
          'rate_plan': {'amount_minor': 10000, 'currency': 'USD'},
          'created_at': '2026-01-01T00:00:00Z',
          'updated_at': '2026-04-01T00:00:00Z',
        },
    };
  }

  ApiClient createClient(http.Client httpClient, {LocalCacheStore? store}) {
    return ApiClient(
      httpClient: httpClient,
      cacheStore: store ?? cacheStore,
      userIdProvider: () => userId,
      baseUrlProvider: () => baseUrl,
    );
  }

  setUp(() async {
    dotenv.testLoad(fileInput: 'LOCAL_API_BASE_URL=$baseUrl');
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    cacheStore = LocalCacheStore.forTesting(prefs, maxEntries: 180);
  });

  group('ProfileService SWR', () {
    test(
      'fetchProfileSWRWithMeta returns pinned cached profile offline with isOfflineFallback metadata',
      () async {
        final onlineService = ProfileService(
          createClient(
            MockClient((request) async {
              expect(request.url.path, '/${ApiConfig.profileMeEndpoint}');
              return http.Response(
                jsonEncode(
                  profileJson(displayName: 'Elena Coach', coachingEnabled: true),
                ),
                200,
              );
            }),
          ),
        );

        final warm = await onlineService.fetchProfileSWRWithMeta().toList();
        expect(warm, hasLength(1));
        expect(warm[0].fromCache, isFalse);
        expect(warm[0].isOfflineFallback, isFalse);
        expect(warm[0].data.displayName, 'Elena Coach');
        expect(warm[0].data.coaching?.enabled, isTrue);

        final offlineService = ProfileService(
          createClient(
            MockClient((_) async => throw const SocketException('offline')),
          ),
        );

        final snapshots = await offlineService.fetchProfileSWRWithMeta().toList();
        expect(snapshots, hasLength(2));
        expect(snapshots[0].fromCache, isTrue);
        expect(snapshots[0].isExpired, isFalse);
        expect(snapshots[0].isOfflineFallback, isFalse);
        expect(snapshots[0].data.displayName, 'Elena Coach');
        expect(snapshots[0].data.coaching?.enabled, isTrue);

        expect(snapshots[1].fromCache, isTrue);
        expect(snapshots[1].isOfflineFallback, isTrue);
        expect(snapshots[1].savedAt, isNotNull);
        expect(snapshots[1].lastError, isA<SocketException>());
        expect(snapshots[1].data.displayName, 'Elena Coach');
      },
    );

    test(
      'fetchProfileSWR hides duplicate isOfflineFallback emission',
      () async {
        final onlineService = ProfileService(
          createClient(
            MockClient(
              (_) async => http.Response(
                jsonEncode(profileJson(displayName: 'Cached Athlete')),
                200,
              ),
            ),
          ),
        );
        await onlineService.fetchProfileSWR().drain<void>();

        final offlineService = ProfileService(
          createClient(
            MockClient((_) async => throw const SocketException('offline')),
          ),
        );
        final emissions = await offlineService.fetchProfileSWR().toList();
        expect(emissions, hasLength(1));
        expect(emissions[0].displayName, 'Cached Athlete');
      },
    );

    test(
      'own profile cache entry is pinned and survives LRU eviction',
      () async {
        final smallStore = LocalCacheStore.forTesting(prefs, maxEntries: 2);
        final client = createClient(
          MockClient((request) async {
            if (request.url.path == '/${ApiConfig.profileMeEndpoint}') {
              return http.Response(jsonEncode(profileJson()), 200);
            }
            return http.Response(jsonEncode({'ok': true}), 200);
          }),
          store: smallStore,
        );
        final service = ProfileService(client);

        await service.fetchProfileSWRWithMeta().drain<void>();
        await client
            .getSWRWithMeta('/api/v1/unpinned-1', ttlSeconds: 300)
            .drain<void>();
        await client
            .getSWRWithMeta('/api/v1/unpinned-2', ttlSeconds: 300)
            .drain<void>();
        await client
            .getSWRWithMeta('/api/v1/unpinned-3', ttlSeconds: 300)
            .drain<void>();

        final profileEntry = await smallStore.getEntry(
          cacheKeyFor('/${ApiConfig.profileMeEndpoint}'),
        );
        expect(profileEntry, isNotNull);
        expect(profileEntry!.ttlSeconds, 900);

        final evictedEntry = await smallStore.getEntry(
          cacheKeyFor('/api/v1/unpinned-1'),
        );
        expect(evictedEntry, isNull);
      },
    );

    test('cold-cache offline fetchProfileSWRWithMeta rethrows network error', () async {
      final offlineService = ProfileService(
        createClient(
          MockClient((_) async => throw const SocketException('offline')),
        ),
      );

      await expectLater(
        offlineService.fetchProfileSWRWithMeta().toList(),
        throwsA(isA<SocketException>()),
      );
    });

    test(
      'updateProfile, updateSettings, and updateCoachingProfile invalidate CacheGroups.userProfile (and publicProfile when userId present)',
      () async {
        final client = createClient(
          MockClient((request) async {
            if (request.url.path == '/${ApiConfig.profileSettingsEndpoint}') {
              return http.Response(
                jsonEncode({
                  'unit_system': 'imperial',
                  'locale': 'en',
                  'timezone': 'UTC',
                  'notifications_enabled': false,
                }),
                200,
              );
            }
            return http.Response(
              jsonEncode(profileJson(displayName: 'New Name', coachingEnabled: true)),
              200,
            );
          }),
        );
        final service = ProfileService(client);

        Future<void> seedCaches() async {
          await client.setCachedGet(
            ApiConfig.profileMeEndpoint,
            profileJson(displayName: 'Old Name'),
            ttlSeconds: 900,
            pinned: true,
            groups: const [CacheGroups.userProfile],
          );
          await client.setCachedGet(
            ApiConfig.profileByIdEndpoint(userId),
            profileJson(displayName: 'Old Public'),
            ttlSeconds: 900,
            groups: [CacheGroups.publicProfile(userId)],
          );
        }

        // 1. updateProfile invalidates both userProfile and publicProfile
        await seedCaches();
        await service.updateProfile(displayName: 'New Name');
        expect(
          await cacheStore.getEntry(cacheKeyFor('/${ApiConfig.profileMeEndpoint}')),
          isNull,
        );
        expect(
          await cacheStore.getEntry(
            cacheKeyFor('/${ApiConfig.profileByIdEndpoint(userId)}'),
          ),
          isNull,
        );

        // 2. updateSettings invalidates userProfile
        await seedCaches();
        await service.updateSettings(unitSystem: 'imperial');
        expect(
          await cacheStore.getEntry(cacheKeyFor('/${ApiConfig.profileMeEndpoint}')),
          isNull,
        );

        // 3. updateCoachingProfile invalidates both userProfile and publicProfile
        await seedCaches();
        await service.updateCoachingProfile(enabled: true, tagline: 'Coach');
        expect(
          await cacheStore.getEntry(cacheKeyFor('/${ApiConfig.profileMeEndpoint}')),
          isNull,
        );
        expect(
          await cacheStore.getEntry(
            cacheKeyFor('/${ApiConfig.profileByIdEndpoint(userId)}'),
          ),
          isNull,
        );
      },
    );
  });

  group('userProfileSWRMetaProvider & userProfileProvider', () {
    test(
      'shares single HTTP request, applies profile locale, and serves cached profile offline',
      () async {
        // Warm cache first via online client
        final warmService = ProfileService(
          createClient(
            MockClient(
              (_) async => http.Response(
                jsonEncode(
                  profileJson(
                    displayName: 'Warm User',
                    locale: 'uk',
                    coachingEnabled: true,
                  ),
                ),
                200,
              ),
            ),
          ),
        );
        await warmService.fetchProfileSWRWithMeta().drain<void>();

        var offlineCalls = 0;
        final offlineService = ProfileService(
          createClient(
            MockClient((_) async {
              offlineCalls++;
              throw const SocketException('offline');
            }),
          ),
        );

        final container = ProviderContainer(
          overrides: [
            sl.profileServiceProvider.overrideWithValue(offlineService),
          ],
        );
        addTearDown(container.dispose);

        final metaSub = container.listen(
          userProfileSWRMetaProvider,
          (_, __) {},
        );
        final profileSub = container.listen(userProfileProvider, (_, __) {});
        addTearDown(metaSub.close);
        addTearDown(profileSub.close);

        final profile = await container.read(userProfileProvider.future);
        // Allow background revalidation to finish and emit offline fallback
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(offlineCalls, 1);
        expect(profile.displayName, 'Warm User');
        expect(profile.coaching?.enabled, isTrue);

        final meta = container.read(userProfileSWRMetaProvider).requireValue;
        expect(meta.fromCache, isTrue);
        expect(meta.isOfflineFallback, isTrue);
        expect(meta.savedAt, isNotNull);
        expect(meta.lastError, isA<SocketException>());

        final derived = container.read(userProfileProvider).requireValue;
        expect(derived.displayName, 'Warm User');
        expect(container.read(appLocaleProvider), const Locale('uk'));
      },
    );

    testWidgets(
      'HomeScreenNew renders cached coach profile offline (keeps CRM tab visible)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final warmService = ProfileService(
          createClient(
            MockClient(
              (_) async => http.Response(
                jsonEncode(
                  profileJson(
                    displayName: 'Coach Offline',
                    locale: 'en',
                    coachingEnabled: true,
                  ),
                ),
                200,
              ),
            ),
          ),
        );
        await warmService.fetchProfileSWRWithMeta().drain<void>();

        final offlineService = ProfileService(
          createClient(
            MockClient((_) async => throw const SocketException('offline')),
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sl.profileServiceProvider.overrideWithValue(offlineService),
              sl.workoutServiceProvider.overrideWithValue(_FakeWorkoutService()),
              nextWorkoutProvider.overrideWith((ref) => Stream.value(null)),
              planCatalogProvider.overrideWith(
                (ref) => _FakePlanCatalogController(),
              ),
              socialFeedProvider.overrideWith(
                (ref) async => <String, dynamic>{
                  'posts': <Map<String, dynamic>>[],
                  'authors': <String, dynamic>{},
                },
              ),
              filteredUsersProvider(
                const UserFilters(coach: false),
              ).overrideWith((ref) async => const <UserSummary>[]),
            ],
            child: MaterialApp(
              theme: AppTheme.darkTheme(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: true),
                child: child!,
              ),
              home: const HomeScreenNew(showDebugTabOverride: false),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('CRM'), findsOneWidget);
        expect(find.text('COACHES'), findsOneWidget);
      },
    );
  });
}
