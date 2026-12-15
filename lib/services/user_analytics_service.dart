import 'package:amplitude_flutter/amplitude.dart';
import 'package:amplitude_flutter/configuration.dart';
import 'package:amplitude_flutter/events/base_event.dart';
import 'package:amplitude_flutter/events/identify.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:workout_app/models/app_entitlements.dart';
import 'package:workout_app/services/logger_service.dart';

/// Abstraction over the Amplitude SDK so analytics calls are testable without
/// native platform channels or network I/O.
abstract class AnalyticsTransport {
  bool get isConfigured;
  Future<bool> track(String eventType, Map<String, dynamic> eventProperties);
  Future<void> identify(Map<String, dynamic> userProperties);
  Future<void> setUserId(String? userId);
  Future<String?> getDeviceId();
  Future<void> reset();
  Future<void> flush();
}

/// Official `amplitude_flutter` v4 SDK transport with batching, persistent
/// device IDs, and automatic platform/version metadata.
class AmplitudeSdkTransport implements AnalyticsTransport {
  final LoggerService _logger = LoggerService('AmplitudeSdkTransport');
  Amplitude? _client;
  bool _initialized = false;
  bool _unavailable = false;

  String _resolveApiKey() {
    try {
      return dotenv.env['AMPLITUDE_API_KEY']?.trim() ?? '';
    } catch (_) {
      return '';
    }
  }

  @override
  bool get isConfigured => _resolveApiKey().isNotEmpty && !_unavailable;

  Future<Amplitude?> _ensureClient() async {
    if (_unavailable) return null;
    if (_client != null && _initialized) return _client;

    final apiKey = _resolveApiKey();
    if (apiKey.isEmpty) {
      return null;
    }

    try {
      final client = _client ?? Amplitude(Configuration(apiKey: apiKey));
      _client = client;
      final built = await client.isBuilt;
      if (!built) {
        _unavailable = true;
        _logger.w('Amplitude SDK failed to build; disabling transport');
        return null;
      }
      _initialized = true;
      return client;
    } on MissingPluginException {
      _unavailable = true;
      return null;
    } catch (e) {
      _logger.w('Amplitude SDK initialization skipped: $e');
      return null;
    }
  }

  @override
  Future<bool> track(
    String eventType,
    Map<String, dynamic> eventProperties,
  ) async {
    final client = await _ensureClient();
    if (client == null) return false;
    try {
      await client.track(
        BaseEvent(
          eventType,
          eventProperties: eventProperties,
        ),
      );
      return true;
    } on MissingPluginException {
      _unavailable = true;
      return false;
    } catch (e) {
      _logger.w('Amplitude track($eventType) failed: $e');
      return false;
    }
  }

  @override
  Future<void> identify(Map<String, dynamic> userProperties) async {
    if (userProperties.isEmpty) return;
    final client = await _ensureClient();
    if (client == null) return;
    try {
      final id = Identify();
      userProperties.forEach((key, value) {
        if (value != null) {
          id.set(key, value);
        }
      });
      if (id.properties.isEmpty) return;
      await client.identify(id);
    } on MissingPluginException {
      _unavailable = true;
    } catch (e) {
      _logger.w('Amplitude identify failed: $e');
    }
  }

  @override
  Future<void> setUserId(String? userId) async {
    final client = await _ensureClient();
    if (client == null) return;
    try {
      await client.setUserId(userId);
    } on MissingPluginException {
      _unavailable = true;
    } catch (e) {
      _logger.w('Amplitude setUserId failed: $e');
    }
  }

  @override
  Future<String?> getDeviceId() async {
    final client = await _ensureClient();
    if (client == null) return null;
    try {
      return await client.getDeviceId();
    } on MissingPluginException {
      _unavailable = true;
      return null;
    } catch (e) {
      _logger.w('Amplitude getDeviceId failed: $e');
      return null;
    }
  }

  @override
  Future<void> reset() async {
    final client = await _ensureClient();
    if (client == null) return;
    try {
      await client.reset();
    } on MissingPluginException {
      _unavailable = true;
    } catch (e) {
      _logger.w('Amplitude reset failed: $e');
    }
  }

  @override
  Future<void> flush() async {
    final client = await _ensureClient();
    if (client == null) return;
    try {
      await client.flush();
    } on MissingPluginException {
      _unavailable = true;
    } catch (e) {
      _logger.w('Amplitude flush failed: $e');
    }
  }
}

/// Unified product analytics service backed by `amplitude_flutter`.
///
/// Identity is bound to `FirebaseAuth.currentUser.uid` (matching RevenueCat's
/// `app_user_id`), enabling end-to-end funnel stitching with RevenueCat's
/// server-to-server Amplitude integration.
class UserAnalyticsService {
  static UserAnalyticsService? _instance;
  final LoggerService _logger = LoggerService('UserAnalyticsService');
  AnalyticsTransport _transport;
  String? _currentUserId;

  static UserAnalyticsService get instance {
    _instance ??= UserAnalyticsService._(AmplitudeSdkTransport());
    return _instance!;
  }

  UserAnalyticsService._(this._transport);

  @visibleForTesting
  void setTransportForTesting(AnalyticsTransport? transport) {
    _transport = transport ?? AmplitudeSdkTransport();
    _currentUserId = null;
  }

  String? get currentUserId => _currentUserId;

  bool get isConfigured => _transport.isConfigured;

  String get clientPlatform {
    if (kIsWeb) return 'web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.iOS => 'ios',
      TargetPlatform.android => 'android',
      TargetPlatform.macOS => 'macos',
      TargetPlatform.windows => 'windows',
      TargetPlatform.linux => 'linux',
      TargetPlatform.fuchsia => 'fuchsia',
    };
  }

  /// Binds Firebase UID as the Amplitude userId and returns the Amplitude
  /// deviceId (when available) so RevenueCat can stitch S2S revenue events.
  Future<String?> bindUser(String firebaseUid) async {
    final uid = firebaseUid.trim();
    if (uid.isEmpty) return null;
    if (_currentUserId != uid) {
      await _transport.setUserId(uid);
      _currentUserId = uid;
      await _transport.identify({'client_platform': clientPlatform});
    }
    return _transport.getDeviceId();
  }

  /// Resets Amplitude identity on sign-out so subsequent events are not
  /// attributed to the previous user.
  Future<void> unbindUser() async {
    _currentUserId = null;
    await _transport.reset();
  }

  Future<String?> getDeviceId() => _transport.getDeviceId();

  Future<void> setUserProperties(Map<String, dynamic> properties) async {
    await _transport.identify(_sanitizeProperties(properties));
  }

  Future<void> syncEntitlementProperties(AppEntitlementSnapshot snapshot) async {
    await setUserProperties({
      'coach_tier': snapshot.isCoachPro ? 'coach_pro' : 'free',
      'ai_tier': snapshot.hasAiSubscribe ? 'ai_subscribe' : 'free',
      'has_unlimited_ai': snapshot.hasUnlimitedAi,
      if (snapshot.maxActiveAthletes != null)
        'max_active_athletes': snapshot.maxActiveAthletes,
    });
  }

  Future<void> flush() => _transport.flush();

  Map<String, dynamic> _sanitizeProperties(Map<String, dynamic> raw) {
    final sanitized = <String, dynamic>{};
    raw.forEach((key, value) {
      if (value != null) {
        sanitized[key] = value;
      }
    });
    return sanitized;
  }

  Future<bool> _sendEvent(
    String eventType,
    Map<String, dynamic> eventProperties,
  ) async {
    final payload = _sanitizeProperties({
      'client_platform': clientPlatform,
      ...eventProperties,
    });
    return _transport.track(eventType, payload);
  }

  // ===== CORE NAVIGATION & WORKOUT EVENTS =====

  Future<void> trackScreenOpen(
    String screenName, {
    Map<String, dynamic>? properties,
  }) async {
    await _sendEvent('screen_open', {
      'screen_name': screenName,
      ...?properties,
    });
  }

  Future<void> trackWorkoutAction(
    String action,
    int? workoutId, {
    Map<String, dynamic>? properties,
  }) async {
    await _sendEvent('workout_action', {
      'action': action,
      if (workoutId != null) 'workout_id': workoutId,
      ...?properties,
    });
  }

  Future<void> trackExerciseAction(
    String action,
    int? exerciseId, {
    Map<String, dynamic>? properties,
  }) async {
    await _sendEvent('exercise_action', {
      'action': action,
      if (exerciseId != null) 'exercise_id': exerciseId,
      ...?properties,
    });
  }

  Future<void> trackUserAction(
    String action, {
    Map<String, dynamic>? properties,
  }) async {
    await _sendEvent('user_action', {
      'action': action,
      ...?properties,
    });
  }

  Future<void> trackError(
    String errorType,
    String errorMessage, {
    Map<String, dynamic>? properties,
  }) async {
    await _sendEvent('app_error', {
      'error_type': errorType,
      'error_message': errorMessage,
      ...?properties,
    });
  }

  Future<bool> trackTestEvent() async {
    final sent = await _sendEvent('amplitude_test_event', {
      'test_source': 'debug_screen',
    });
    await flush();
    return sent;
  }

  // ===== FUNNEL 1: COACH ACQUISITION & COACH_PRO CONVERSION =====

  Future<void> trackCoachProfilePublished({
    Map<String, dynamic>? properties,
  }) async {
    await _sendEvent('coach_profile_published', {
      'funnel': 'coach_pro_conversion',
      ...?properties,
    });
  }

  Future<void> trackCoachShareLinkCopied({
    required String shareUrl,
    Map<String, dynamic>? properties,
  }) async {
    await _sendEvent('coach_share_link_copied', {
      'funnel': 'coach_pro_conversion',
      'has_share_url': shareUrl.isNotEmpty,
      ...?properties,
    });
  }

  Future<void> trackCoachSlotActivated({
    required int linkId,
    required String settlementMode,
    Map<String, dynamic>? properties,
  }) async {
    await _sendEvent('coach_slot_activated', {
      'funnel': 'coach_pro_conversion',
      'link_id': linkId,
      'settlement_mode': settlementMode,
      ...?properties,
    });
  }

  Future<void> trackCoachSlotLimitHit({
    required int linkId,
    Map<String, dynamic>? properties,
  }) async {
    await _sendEvent('coach_slot_limit_hit', {
      'funnel': 'coach_pro_conversion',
      'link_id': linkId,
      'error_code': 'COACH_ATHLETE_LIMIT_REACHED',
      ...?properties,
    });
  }

  // ===== FUNNEL 2: COACH SOFT-FREEZE RECOVERY =====

  Future<void> trackCoachSlotFrozenViewed({
    required String athleteId,
    Map<String, dynamic>? properties,
  }) async {
    await _sendEvent('coach_slot_frozen_viewed', {
      'funnel': 'coach_soft_freeze_recovery',
      'athlete_id': athleteId,
      'error_code': 'COACH_PRO_REQUIRED',
      ...?properties,
    });
  }

  // ===== FUNNEL 3: IAP PAYWALL (STITCHED WITH REVENUECAT S2S REVENUE) =====

  Future<void> trackPaywallViewed({
    required String tier,
    required String trigger,
    Map<String, dynamic>? properties,
  }) async {
    await _sendEvent('paywall_viewed', {
      'funnel': 'iap_paywall',
      'tier': tier,
      'trigger': trigger,
      ...?properties,
    });
  }

  Future<void> trackPaywallTierSwitched({
    required String fromTier,
    required String toTier,
    required String trigger,
  }) async {
    await _sendEvent('paywall_tier_switched', {
      'funnel': 'iap_paywall',
      'from_tier': fromTier,
      'to_tier': toTier,
      'trigger': trigger,
    });
  }

  Future<void> trackPaywallPurchaseStarted({
    required String tier,
    required String trigger,
  }) async {
    await _sendEvent('paywall_purchase_started', {
      'funnel': 'iap_paywall',
      'tier': tier,
      'trigger': trigger,
    });
  }

  Future<void> trackPaywallPurchaseOutcome({
    required String tier,
    required String trigger,
    required String outcome,
    String? errorMessage,
  }) async {
    await _sendEvent('paywall_purchase_outcome', {
      'funnel': 'iap_paywall',
      'tier': tier,
      'trigger': trigger,
      'outcome': outcome,
      if (errorMessage != null && errorMessage.isNotEmpty)
        'error_message': errorMessage,
    });
  }

  Future<void> trackPaywallRestoreOutcome({
    required String tier,
    required String trigger,
    required String outcome,
    String? errorMessage,
  }) async {
    await _sendEvent('paywall_restore_outcome', {
      'funnel': 'iap_paywall',
      'tier': tier,
      'trigger': trigger,
      'outcome': outcome,
      if (errorMessage != null && errorMessage.isNotEmpty)
        'error_message': errorMessage,
    });
  }

  // ===== FUNNEL 4: AI DEMO QUOTA & AI_SUBSCRIBE CONVERSION =====

  Future<void> trackAiFeatureUsed({
    required String feature,
    Map<String, dynamic>? properties,
  }) async {
    await _sendEvent('ai_feature_used', {
      'funnel': 'ai_quota_conversion',
      'feature': feature,
      ...?properties,
    });
  }

  Future<void> trackAiQuotaExceeded({
    required String feature,
    String? errorCode,
    Map<String, dynamic>? properties,
  }) async {
    await _sendEvent('ai_quota_exceeded', {
      'funnel': 'ai_quota_conversion',
      'feature': feature,
      'error_code': errorCode ?? 'AI_QUOTA_EXCEEDED',
      ...?properties,
    });
  }

  // ===== FUNNEL 5: ATHLETE DISCOVERY, RELATIONSHIPS & REVIEWS =====

  Future<void> trackCoachingRequestSent({
    required String coachId,
    bool hasNote = false,
  }) async {
    await _sendEvent('coaching_request_sent', {
      'funnel': 'athlete_coaching_lifecycle',
      'coach_id': coachId,
      'has_note': hasNote,
    });
  }

  Future<void> trackCoachingRelationshipEnded({
    required int linkId,
    required String endedBy,
    required String targetStatus,
  }) async {
    await _sendEvent('coaching_relationship_ended', {
      'funnel': 'athlete_coaching_lifecycle',
      'link_id': linkId,
      'ended_by': endedBy,
      'target_status': targetStatus,
    });
  }

  Future<void> trackCoachReviewSubmitted({
    required String coachId,
    required int linkId,
    required int rating,
  }) async {
    await _sendEvent('coach_review_submitted', {
      'funnel': 'athlete_coaching_lifecycle',
      'coach_id': coachId,
      'link_id': linkId,
      'rating': rating,
    });
  }

  Future<void> trackCoachReviewBlocked({
    required String coachId,
    required String reason,
  }) async {
    await _sendEvent('coach_review_blocked', {
      'funnel': 'athlete_coaching_lifecycle',
      'coach_id': coachId,
      'reason': reason,
    });
  }

  // ===== PURE METRIC HELPERS =====

  String resolveUserExperienceLevel(String? level) {
    final normalized = level?.trim();
    if (normalized == null || normalized.isEmpty) {
      return 'unknown';
    }
    return normalized;
  }

  double calculateDropoutRate(int totalDropouts, {int? totalActivePlans}) {
    if (totalActivePlans == null || totalActivePlans <= 0) {
      return 0.0;
    }
    if (totalDropouts <= 0) {
      return 0.0;
    }
    return ((totalDropouts / totalActivePlans) * 100.0).clamp(0.0, 100.0);
  }

  void debugInfo() {
    _logger.i('UserAnalyticsService Debug Info:');
    _logger.i('  SDK configured: $isConfigured');
    _logger.i('  Platform: $clientPlatform');
    _logger.i('  Bound userId: ${_currentUserId ?? '<anonymous>'}');
  }
}
