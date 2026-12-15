import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:workout_app/models/app_entitlements.dart';
import 'package:workout_app/models/crm_coach_athlete_link.dart';
import 'package:workout_app/models/user_profile.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/base_api_service.dart';
import 'package:workout_app/services/subscriptions_service.dart';
import 'package:workout_app/services/user_analytics_service.dart';

class _FakeAnalyticsTransport implements AnalyticsTransport {
  final List<(String, Map<String, dynamic>)> events = [];
  final List<Map<String, dynamic>> identifies = [];
  String? userId;
  String? deviceId = 'amp-device-123';
  bool resetCalled = false;
  bool flushCalled = false;

  @override
  bool get isConfigured => true;

  @override
  Future<bool> track(String eventType, Map<String, dynamic> eventProperties) async {
    events.add((eventType, Map<String, dynamic>.from(eventProperties)));
    return true;
  }

  @override
  Future<void> identify(Map<String, dynamic> userProperties) async {
    identifies.add(Map<String, dynamic>.from(userProperties));
  }

  @override
  Future<void> setUserId(String? userId) async {
    this.userId = userId;
  }

  @override
  Future<String?> getDeviceId() async => deviceId;

  @override
  Future<void> reset() async {
    resetCalled = true;
    userId = null;
  }

  @override
  Future<void> flush() async {
    flushCalled = true;
  }
}

class _FakeIapStoreAdapter implements IapStoreAdapter {
  String? loggedInUid;
  bool loggedOut = false;
  String? amplitudeUserId;
  String? amplitudeDeviceId;

  @override
  bool get isConfigured => true;

  @override
  Future<void> logIn(String firebaseUid) async {
    loggedInUid = firebaseUid;
  }

  @override
  Future<void> logOut() async {
    loggedOut = true;
    loggedInUid = null;
  }

  @override
  Future<void> setAnalyticsAttribution({
    String? amplitudeUserId,
    String? amplitudeDeviceId,
  }) async {
    this.amplitudeUserId = amplitudeUserId;
    this.amplitudeDeviceId = amplitudeDeviceId;
  }

  @override
  Future<bool> purchaseTier(PaywallTier tier) async => true;

  @override
  Future<bool> restorePurchases() async => true;
}

void main() {
  test('AppEntitlementSnapshot parses Freemium and CoachPro payloads', () {
    final freeSnap = AppEntitlementSnapshot.fromJson({
      'user_id': 'u1',
      'coach_plan': 'free',
      'max_active_athletes': 3,
      'ai_plan': 'free',
      'has_unlimited_ai': false,
      'free_ai_limits': {
        'chat_messages_per_month': 10,
        'plan_generations_per_month': 1,
        'mass_edits_per_month': 3,
        'avatars_per_month': 1,
      },
      'paid_ai_fair_use_limits': {
        'chat_messages_per_month': 1000,
        'plan_generations_per_month': 50,
        'mass_edits_per_month': 200,
        'avatars_per_month': 100,
      },
      'subscriptions': [],
    });
    expect(freeSnap.isCoachPro, isFalse);
    expect(freeSnap.hasAiSubscribe, isFalse);
    expect(freeSnap.maxActiveAthletes, 3);
    expect(freeSnap.freeAiLimits.chatMessagesPerMonth, 10);

    final proSnap = AppEntitlementSnapshot.fromJson({
      'user_id': 'u2',
      'coach_plan': 'coach_pro',
      'max_active_athletes': null,
      'ai_plan': 'coach_pro',
      'has_unlimited_ai': true,
      'free_ai_limits': {},
      'paid_ai_fair_use_limits': {},
      'subscriptions': [
        {
          'product_tier': 'coach_pro',
          'provider': 'revenuecat_apple',
          'status': 'active',
          'is_currently_active': true,
        },
      ],
    });
    expect(proSnap.isCoachPro, isTrue);
    expect(proSnap.hasAiSubscribe, isTrue);
    expect(proSnap.maxActiveAthletes, isNull);
    expect(proSnap.subscriptions.single.isCurrentlyActive, isTrue);
  });

  test('CoachAthleteLink parses settlement_mode and activated_at', () {
    final link = CoachAthleteLink.fromJson({
      'id': 42,
      'coach_id': 'c1',
      'athlete_id': 'a1',
      'status': 'active',
      'settlement_mode': 'off_platform',
      'created_at': '2026-12-15T10:00:00Z',
      'updated_at': '2026-12-15T10:00:00Z',
      'activated_at': '2026-12-15T11:00:00Z',
    });
    expect(link.isOffPlatform, isTrue);
    expect(link.isPlatformManaged, isFalse);
    expect(link.activatedAt, isNotNull);
  });

  test('CoachingProfile parses share_url', () {
    final profile = CoachingProfile.fromJson({
      'enabled': true,
      'tagline': 'Strength',
      'specializations': ['strength'],
      'languages': ['en'],
      'share_url': 'https://workoutapp.fit/coaches/c1',
      'created_at': '2026-12-15T10:00:00Z',
      'updated_at': '2026-12-15T10:00:00Z',
    });
    expect(profile.shareUrl, 'https://workoutapp.fit/coaches/c1');
  });

  test('ApiException extracts structured FastAPI error_code', () {
    final resp = http.Response(
      jsonEncode({
        'detail': {
          'detail': 'Coach active athlete limit reached',
          'error_code': 'COACH_ATHLETE_LIMIT_REACHED',
          'max_active_athletes': 3,
        },
      }),
      409,
    );
    final err = ApiException.fromResponse(resp);
    expect(err.statusCode, 409);
    expect(err.message, 'Coach active athlete limit reached');
    expect(ApiException.extractErrorCode(err), 'COACH_ATHLETE_LIMIT_REACHED');
  });

  test('UserAnalyticsService binds Firebase UID, emits new funnels, and resets on logout', () async {
    final fakeTransport = _FakeAnalyticsTransport();
    final analytics = UserAnalyticsService.instance;
    analytics.setTransportForTesting(fakeTransport);
    addTearDown(() => analytics.setTransportForTesting(null));

    final deviceId = await analytics.bindUser('firebase-uid-42');
    expect(deviceId, 'amp-device-123');
    expect(fakeTransport.userId, 'firebase-uid-42');
    expect(analytics.currentUserId, 'firebase-uid-42');

    await analytics.trackCoachSlotLimitHit(linkId: 77);
    await analytics.trackPaywallViewed(tier: 'coach_pro', trigger: 'slot_limit');
    await analytics.trackAiQuotaExceeded(feature: 'avatar_generation');

    expect(fakeTransport.events.map((e) => e.$1).toList(), [
      'coach_slot_limit_hit',
      'paywall_viewed',
      'ai_quota_exceeded',
    ]);
    expect(fakeTransport.events[0].$2['error_code'], 'COACH_ATHLETE_LIMIT_REACHED');
    expect(fakeTransport.events[0].$2['client_platform'], isNot('Flutter Web'));
    expect(fakeTransport.events[1].$2['tier'], 'coach_pro');
    expect(fakeTransport.events[1].$2['trigger'], 'slot_limit');
    expect(fakeTransport.events[2].$2['feature'], 'avatar_generation');

    await analytics.syncEntitlementProperties(
      AppEntitlementSnapshot.fromJson({
        'user_id': 'firebase-uid-42',
        'coach_plan': 'coach_pro',
        'max_active_athletes': null,
        'ai_plan': 'coach_pro',
        'has_unlimited_ai': true,
        'free_ai_limits': {},
        'paid_ai_fair_use_limits': {},
        'subscriptions': [],
      }),
    );
    expect(fakeTransport.identifies.last['coach_tier'], 'coach_pro');
    expect(fakeTransport.identifies.last['ai_tier'], 'ai_subscribe');
    expect(fakeTransport.identifies.last['has_unlimited_ai'], isTrue);

    await analytics.unbindUser();
    expect(fakeTransport.resetCalled, isTrue);
    expect(analytics.currentUserId, isNull);
  });

  test('SubscriptionsService forwards Amplitude attribution to RevenueCat adapter', () async {
    final fakeStore = _FakeIapStoreAdapter();
    final service = SubscriptionsService(
      ApiClient(),
      storeAdapter: fakeStore,
    );

    await service.bindStoreUser(
      'firebase-uid-99',
      amplitudeDeviceId: 'amp-dev-99',
    );
    expect(fakeStore.loggedInUid, 'firebase-uid-99');
    expect(fakeStore.amplitudeUserId, 'firebase-uid-99');
    expect(fakeStore.amplitudeDeviceId, 'amp-dev-99');

    await service.unbindStoreUser();
    expect(fakeStore.loggedOut, isTrue);
  });
}
