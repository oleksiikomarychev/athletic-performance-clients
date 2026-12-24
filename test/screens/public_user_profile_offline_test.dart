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
import 'package:workout_app/constants/profile_constants.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/providers/providers.dart' as app_providers;
import 'package:workout_app/screens/public_user_profile_screen.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/crm_reviews_service.dart';
import 'package:workout_app/services/local_cache_store.dart';
import 'package:workout_app/services/profile_service.dart';
import 'package:workout_app/services/service_locator.dart' as sl;
import 'package:workout_app/widgets/offline_snapshot_pill.dart';

void main() {
  const baseUrl = 'https://api.example.com';
  const currentUserId = 'athlete-viewer';
  const targetUserId = 'coach-77';

  late SharedPreferences prefs;
  late LocalCacheStore cacheStore;

  String namespace() =>
      '${Uri.encodeComponent(baseUrl)}:${Uri.encodeComponent(currentUserId)}';

  String normalizePath(String endpoint) =>
      endpoint.startsWith('/') ? endpoint : '/$endpoint';

  String cacheKeyFor(
    String endpoint, {
    Map<String, String>? queryParams,
  }) {
    final clean = normalizePath(endpoint);
    final uri = Uri.parse('$baseUrl$clean');
    String requestId = uri.path;
    if (queryParams != null && queryParams.isNotEmpty) {
      final keys = queryParams.keys.toList()..sort();
      final canonical = keys
          .map(
            (k) =>
                '${Uri.encodeQueryComponent(k)}=${Uri.encodeQueryComponent(queryParams[k]!)}',
          )
          .join('&');
      requestId = '${uri.path}?$canonical';
    }
    return 'cache:v1:${namespace()}:GET:${Uri.encodeComponent(requestId)}';
  }

  Future<void> seedEntry({
    required String endpoint,
    required dynamic data,
    Map<String, String>? queryParams,
    int ttlSeconds = 600,
    int ageSeconds = 900,
    String? group,
    bool pinned = false,
  }) async {
    final nowEpoch = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    final savedAt = nowEpoch - ageSeconds;
    final key = cacheKeyFor(endpoint, queryParams: queryParams);
    await cacheStore.setEntry(
      key,
      data,
      ttlSeconds: ttlSeconds,
      groups: [
        'cache_group:v1:${namespace()}:${group ?? CacheGroups.publicProfile(targetUserId)}',
      ],
      pinned: pinned,
    );
    final raw = prefs.getString(key)!;
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    decoded['savedAt'] = savedAt;
    await prefs.setString(key, jsonEncode(decoded));
  }

  Map<String, dynamic> profileJson({
    required String userId,
    required String displayName,
    String? bio,
    bool coachingEnabled = true,
    bool trainingDataPublic = true,
  }) {
    return {
      'user_id': userId,
      'display_name': displayName,
      'bio': bio ?? 'Strength coach bio',
      'is_public': true,
      'settings': {
        'unit_system': 'kg',
        'locale': 'en',
        'timezone': 'UTC',
        'notifications_enabled': true,
        'training_data_public': trainingDataPublic,
      },
      if (coachingEnabled)
        'coaching': {
          'enabled': true,
          'tagline': 'Evidence-based strength',
          'description': 'Hypertrophy and powerlifting',
          'specializations': ['powerlifting'],
          'languages': ['en'],
          'average_rating': 4.9,
          'review_count': 1,
        },
    };
  }

  Map<String, dynamic> activePlanJson({
    required String name,
    int durationWeeks = 8,
  }) {
    return {
      'id': 10,
      'name': name,
      'calendar_plan': {
        'id': 5,
        'name': name,
        'duration_weeks': durationWeeks,
      },
    };
  }

  Map<String, dynamic> authorPlansJson({
    required String name,
    int durationWeeks = 12,
    int uniqueAdopters = 42,
  }) {
    return {
      'items': [
        {
          'id': 1,
          'name': name,
          'duration_weeks': durationWeeks,
          'unique_adopters': uniqueAdopters,
          'is_public': true,
        },
      ],
    };
  }

  Map<String, dynamic> aggregatesJson({
    int totalWorkouts = 12,
    double totalVolume = 15000,
    int activeDays = 9,
  }) {
    return {
      'generated_at': '2026-06-01T10:00:00Z',
      'weeks': kProfileActivityWeeks,
      'total_workouts': totalWorkouts,
      'total_volume': totalVolume,
      'active_days': activeDays,
      'max_day_volume': 2500.0,
      'activity_map': <String, dynamic>{},
      'completed_sessions': <dynamic>[],
    };
  }

  Map<String, dynamic> reviewsJson({
    required String coachId,
    required String comment,
    int rating = 5,
    String reviewerName = 'Alex',
  }) {
    return {
      'reviews': [
        {
          'id': 101,
          'link_id': 7,
          'reviewer_id': 'reviewer-1',
          'reviewer_name': reviewerName,
          'coach_id': coachId,
          'rating': rating,
          'comment': comment,
          'created_at': '2026-05-01T10:00:00Z',
          'updated_at': '2026-05-01T10:00:00Z',
        },
      ],
      'total': 1,
      'limit': 100,
      'offset': 0,
    };
  }

  Map<String, dynamic> reviewJson({
    required String coachId,
    int id = 101,
    int linkId = 7,
    int rating = 5,
    String comment = 'Great coach',
  }) {
    return {
      'id': id,
      'link_id': linkId,
      'reviewer_id': currentUserId,
      'reviewer_name': 'Viewer',
      'coach_id': coachId,
      'rating': rating,
      'comment': comment,
      'created_at': '2026-06-01T10:00:00Z',
      'updated_at': '2026-06-01T10:00:00Z',
    };
  }

  ApiClient buildClient(Future<http.Response> Function(http.Request) handler) {
    return ApiClient(
      httpClient: MockClient(handler),
      cacheStore: cacheStore,
      userIdProvider: () => currentUserId,
      baseUrlProvider: () => baseUrl,
    );
  }

  Widget buildApp({required ApiClient apiClient, double textScale = 1.0}) {
    return ProviderScope(
      overrides: [
        sl.apiClientProvider.overrideWithValue(apiClient),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.darkTheme(),
        builder: (context, inner) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: true,
          ),
          child: inner!,
        ),
        home: const PublicUserProfileScreen(
          userId: targetUserId,
          initialName: 'Coach Elena',
        ),
      ),
    );
  }

  setUpAll(() {
    dotenv.testLoad(fileInput: '');
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    cacheStore = LocalCacheStore.forTesting(prefs, maxEntries: 180);
  });

  group('Public profile SWR services & LRU behavior', () {
    test(
      'caches profile, active plan, author plans, and reviews unpinned under CacheGroups.publicProfile',
      () async {
        cacheStore = LocalCacheStore.forTesting(prefs, maxEntries: 4);

        final client = buildClient((request) async {
          final path = request.url.path;
          if (path == normalizePath(ApiConfig.profileByIdEndpoint(targetUserId))) {
            return http.Response(
              jsonEncode(
                profileJson(userId: targetUserId, displayName: 'Coach Elena'),
              ),
              200,
            );
          }
          if (path ==
              normalizePath(ApiConfig.publicActivePlanEndpoint(targetUserId))) {
            return http.Response(
              jsonEncode(activePlanJson(name: 'Strength Block A')),
              200,
            );
          }
          if (path ==
              normalizePath(ApiConfig.authorPublicPlansEndpoint(targetUserId))) {
            return http.Response(
              jsonEncode(authorPlansJson(name: 'Published Power')),
              200,
            );
          }
          if (path ==
              normalizePath(ApiConfig.crmReviewsCoachEndpoint(targetUserId))) {
            return http.Response(
              jsonEncode(
                reviewsJson(coachId: targetUserId, comment: 'Solid programming'),
              ),
              200,
            );
          }
          return http.Response('{}', 200);
        });

        final profileSvc = ProfileService(client);
        final reviewsSvc = CrmReviewsService(client);

        await profileSvc.fetchProfileByIdSWRWithMeta(targetUserId).toList();
        await profileSvc
            .fetchPublicActivePlanSWRWithMeta(targetUserId)
            .toList();
        await profileSvc
            .fetchAuthorPublicPlansSWRWithMeta(targetUserId, limit: 10)
            .toList();
        await reviewsSvc
            .getCoachReviewsSWRWithMeta(coachId: targetUserId)
            .toList();

        final profileKey =
            cacheKeyFor(ApiConfig.profileByIdEndpoint(targetUserId));
        final activePlanKey =
            cacheKeyFor(ApiConfig.publicActivePlanEndpoint(targetUserId));
        final authorPlansKey = cacheKeyFor(
          ApiConfig.authorPublicPlansEndpoint(targetUserId),
          queryParams: const {'limit': '10', 'offset': '0'},
        );
        final reviewsKey = cacheKeyFor(
          ApiConfig.crmReviewsCoachEndpoint(targetUserId),
          queryParams: const {'limit': '100', 'offset': '0'},
        );

        expect(await cacheStore.getEntry(profileKey), isNotNull);
        expect(await cacheStore.getEntry(activePlanKey), isNotNull);
        expect(await cacheStore.getEntry(authorPlansKey), isNotNull);
        expect(await cacheStore.getEntry(reviewsKey), isNotNull);

        // Verify all 4 entries are unpinned and LRU-evictable when capacity fills.
        for (var i = 0; i < 4; i++) {
          await cacheStore.setEntry(
            'cache:v1:${namespace()}:GET:filler_$i',
            {'filler': i},
            ttlSeconds: 600,
          );
        }

        expect(await cacheStore.getEntry(profileKey), isNull);
        expect(await cacheStore.getEntry(activePlanKey), isNull);
        expect(await cacheStore.getEntry(authorPlansKey), isNull);
        expect(await cacheStore.getEntry(reviewsKey), isNull);
      },
    );

    test(
      'createReview and upsertReview invalidate CacheGroups.publicProfile(coachId)',
      () async {
        Future<void> seedGroup() async {
          await seedEntry(
            endpoint: ApiConfig.profileByIdEndpoint(targetUserId),
            data: profileJson(
              userId: targetUserId,
              displayName: 'Coach Elena',
            ),
            ageSeconds: 10,
          );
          await seedEntry(
            endpoint: ApiConfig.publicActivePlanEndpoint(targetUserId),
            data: activePlanJson(name: 'Cached Plan'),
            ageSeconds: 10,
          );
          await seedEntry(
            endpoint: ApiConfig.authorPublicPlansEndpoint(targetUserId),
            queryParams: const {'limit': '10', 'offset': '0'},
            data: authorPlansJson(name: 'Cached Author Plan'),
            ageSeconds: 10,
          );
          await seedEntry(
            endpoint: ApiConfig.crmReviewsCoachEndpoint(targetUserId),
            queryParams: const {'limit': '100', 'offset': '0'},
            data: reviewsJson(coachId: targetUserId, comment: 'Old review'),
            ageSeconds: 10,
          );
        }

        final client = buildClient((request) async {
          if (request.method == 'POST' &&
              request.url.path ==
                  normalizePath(ApiConfig.crmReviewsCreateEndpoint(7))) {
            return http.Response(
              jsonEncode(reviewJson(coachId: targetUserId)),
              200,
            );
          }
          return http.Response('{}', 200);
        });
        final reviewsSvc = CrmReviewsService(client);

        final keys = [
          cacheKeyFor(ApiConfig.profileByIdEndpoint(targetUserId)),
          cacheKeyFor(ApiConfig.publicActivePlanEndpoint(targetUserId)),
          cacheKeyFor(
            ApiConfig.authorPublicPlansEndpoint(targetUserId),
            queryParams: const {'limit': '10', 'offset': '0'},
          ),
          cacheKeyFor(
            ApiConfig.crmReviewsCoachEndpoint(targetUserId),
            queryParams: const {'limit': '100', 'offset': '0'},
          ),
        ];

        await seedGroup();
        for (final key in keys) {
          expect(await cacheStore.getEntry(key), isNotNull);
        }

        await reviewsSvc.createReview(
          linkId: 7,
          rating: 5,
          comment: 'Great coach',
        );
        for (final key in keys) {
          expect(await cacheStore.getEntry(key), isNull);
        }

        await seedGroup();
        for (final key in keys) {
          expect(await cacheStore.getEntry(key), isNotNull);
        }

        await reviewsSvc.upsertReview(
          linkId: 7,
          rating: 4,
          comment: 'Updated review',
        );
        for (final key in keys) {
          expect(await cacheStore.getEntry(key), isNull);
        }
      },
    );

    test(
      'fetchPublicActivePlanSWRWithMeta treats 403/404 as null (not offline fallback)',
      () async {
        await seedEntry(
          endpoint: ApiConfig.publicActivePlanEndpoint(targetUserId),
          data: activePlanJson(name: 'Formerly Public Plan'),
          ageSeconds: 900,
        );

        final client = buildClient((request) async {
          return http.Response(jsonEncode({'detail': 'Forbidden'}), 403);
        });
        final profileSvc = ProfileService(client);

        final snaps = await profileSvc
            .fetchPublicActivePlanSWRWithMeta(targetUserId)
            .toList();
        expect(snaps.last.data, isNull);
        expect(snaps.last.isOfflineFallback, isFalse);

        final plain = await profileSvc
            .fetchPublicActivePlanSWR(targetUserId)
            .toList();
        expect(plain.last, isNull);
      },
    );

    test(
      'fetchAuthorPublicPlansSWRWithMeta treats 404 as empty list (not offline fallback)',
      () async {
        await seedEntry(
          endpoint: ApiConfig.authorPublicPlansEndpoint(targetUserId),
          queryParams: const {'limit': '10', 'offset': '0'},
          data: authorPlansJson(name: 'Removed Plan'),
          ageSeconds: 900,
        );

        final client = buildClient((request) async {
          return http.Response(jsonEncode({'detail': 'Not found'}), 404);
        });
        final profileSvc = ProfileService(client);

        final snaps = await profileSvc
            .fetchAuthorPublicPlansSWRWithMeta(targetUserId, limit: 10)
            .toList();
        expect(snaps.last.data, isEmpty);
        expect(snaps.last.isOfflineFallback, isFalse);
      },
    );

    test(
      'publicUserProfileSWRMetaProvider & publicUserProfileProvider share single HTTP request',
      () async {
        var profileCalls = 0;
        var aggregatesCalls = 0;

        final client = buildClient((request) async {
          final path = request.url.path;
          if (path == normalizePath(ApiConfig.profileByIdEndpoint(targetUserId))) {
            profileCalls++;
            return http.Response(
              jsonEncode(
                profileJson(userId: targetUserId, displayName: 'Coach Elena'),
              ),
              200,
            );
          }
          if (path == normalizePath(ApiConfig.profileAggregatesEndpoint)) {
            aggregatesCalls++;
            return http.Response(jsonEncode(aggregatesJson()), 200);
          }
          return http.Response('{}', 200);
        });

        final container = ProviderContainer(
          overrides: [sl.apiClientProvider.overrideWithValue(client)],
        );
        addTearDown(container.dispose);

        final subProfileMeta = container.listen(
          app_providers.publicUserProfileSWRMetaProvider(targetUserId),
          (_, __) {},
        );
        final subProfile = container.listen(
          app_providers.publicUserProfileProvider(targetUserId),
          (_, __) {},
        );
        final subAggMeta = container.listen(
          app_providers.publicProfileAggregatesSWRMetaProvider(targetUserId),
          (_, __) {},
        );
        final subAgg = container.listen(
          app_providers.publicProfileAggregatesProvider(targetUserId),
          (_, __) {},
        );
        addTearDown(subProfileMeta.close);
        addTearDown(subProfile.close);
        addTearDown(subAggMeta.close);
        addTearDown(subAgg.close);

        final profile = await container.read(
          app_providers.publicUserProfileProvider(targetUserId).future,
        );
        final stats = await container.read(
          app_providers.publicProfileAggregatesProvider(targetUserId).future,
        );

        expect(profileCalls, 1);
        expect(aggregatesCalls, 1);
        expect(profile.displayName, 'Coach Elena');
        expect(stats.totalWorkouts, 12);
      },
    );
  });

  group('PublicUserProfileScreen offline SWR', () {
    testWidgets(
      'renders cached public profile, active plan, author plans, and reviews offline with OfflineSnapshotPill and recovers on retry',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await seedEntry(
          endpoint: ApiConfig.profileByIdEndpoint(targetUserId),
          data: profileJson(
            userId: targetUserId,
            displayName: 'Coach Elena Cached',
          ),
        );
        await seedEntry(
          endpoint: ApiConfig.profileAggregatesEndpoint,
          queryParams: {
            'weeks': kProfileActivityWeeks.toString(),
            'limit': kProfileCompletedSessionsLimit.toString(),
            'user_id': targetUserId,
          },
          data: aggregatesJson(totalWorkouts: 14),
        );
        await seedEntry(
          endpoint: ApiConfig.publicActivePlanEndpoint(targetUserId),
          data: activePlanJson(name: 'Cached Active Block', durationWeeks: 8),
        );
        await seedEntry(
          endpoint: ApiConfig.authorPublicPlansEndpoint(targetUserId),
          queryParams: const {'limit': '10', 'offset': '0'},
          data: authorPlansJson(
            name: 'Cached Author Program',
            durationWeeks: 12,
            uniqueAdopters: 42,
          ),
        );
        await seedEntry(
          endpoint: ApiConfig.crmReviewsCoachEndpoint(targetUserId),
          queryParams: const {'limit': '100', 'offset': '0'},
          data: reviewsJson(
            coachId: targetUserId,
            comment: 'Cached great review',
          ),
        );

        var online = false;
        var profileCalls = 0;
        var activePlanCalls = 0;
        var authorPlansCalls = 0;
        var reviewsCalls = 0;

        final client = buildClient((request) async {
          final path = request.url.path;
          if (path == normalizePath(ApiConfig.profileByIdEndpoint(targetUserId))) {
            profileCalls++;
            if (!online) throw const SocketException('No internet');
            return http.Response(
              jsonEncode(
                profileJson(
                  userId: targetUserId,
                  displayName: 'Coach Elena Live',
                ),
              ),
              200,
            );
          }
          if (path == normalizePath(ApiConfig.profileAggregatesEndpoint)) {
            if (!online) throw const SocketException('No internet');
            return http.Response(
              jsonEncode(aggregatesJson(totalWorkouts: 15)),
              200,
            );
          }
          if (path ==
              normalizePath(ApiConfig.publicActivePlanEndpoint(targetUserId))) {
            activePlanCalls++;
            if (!online) throw const SocketException('No internet');
            return http.Response(
              jsonEncode(
                activePlanJson(name: 'Live Active Block', durationWeeks: 10),
              ),
              200,
            );
          }
          if (path ==
              normalizePath(ApiConfig.authorPublicPlansEndpoint(targetUserId))) {
            authorPlansCalls++;
            if (!online) throw const SocketException('No internet');
            return http.Response(
              jsonEncode(
                authorPlansJson(
                  name: 'Live Author Program',
                  durationWeeks: 16,
                  uniqueAdopters: 50,
                ),
              ),
              200,
            );
          }
          if (path ==
              normalizePath(ApiConfig.crmReviewsCoachEndpoint(targetUserId))) {
            reviewsCalls++;
            if (!online) throw const SocketException('No internet');
            return http.Response(
              jsonEncode(
                reviewsJson(
                  coachId: targetUserId,
                  comment: 'Live updated review',
                ),
              ),
              200,
            );
          }
          return http.Response('{}', 200);
        });

        await tester.pumpWidget(buildApp(apiClient: client));
        await tester.pumpAndSettle();

        expect(profileCalls, 1);
        expect(activePlanCalls, 1);
        expect(authorPlansCalls, 1);
        expect(reviewsCalls, 1);

        expect(find.byType(OfflineSnapshotPill), findsOneWidget);
        expect(find.text('Coach Elena Cached'), findsOneWidget);
        expect(find.text('Cached Active Block'), findsOneWidget);

        final retryButton = find.descendant(
          of: find.byType(OfflineSnapshotPill),
          matching: find.byType(IconButton),
        );
        expect(retryButton, findsOneWidget);
        final retrySize = tester.getSize(retryButton);
        expect(retrySize.width, greaterThanOrEqualTo(48));
        expect(retrySize.height, greaterThanOrEqualTo(48));
        expect(
          tester.widget<IconButton>(retryButton).onPressed,
          isNotNull,
          reason: 'OfflineSnapshotPill retry button should be enabled once offline fallback settled',
        );

        final scrollable = find.byType(Scrollable).first;
        final listView = tester.state<ScrollableState>(scrollable);
        await tester.scrollUntilVisible(
          find.text('Cached great review'),
          300,
          scrollable: scrollable,
        );
        expect(find.text('Cached Author Program'), findsOneWidget);
        expect(find.text('Cached great review'), findsOneWidget);

        listView.position.jumpTo(0);
        await tester.pumpAndSettle();

        online = true;
        await tester.tap(retryButton);
        await tester.pumpAndSettle();

        expect(profileCalls, 2);
        expect(activePlanCalls, 2);
        expect(authorPlansCalls, 2);
        expect(reviewsCalls, 2);

        expect(find.byType(OfflineSnapshotPill), findsNothing);
        expect(find.text('Coach Elena Live'), findsOneWidget);
        expect(find.text('Live Active Block'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('Live updated review'),
          300,
          scrollable: scrollable,
        );
        expect(find.text('Live Author Program'), findsOneWidget);
        expect(find.text('Live updated review'), findsOneWidget);
      },
    );
  });
}
