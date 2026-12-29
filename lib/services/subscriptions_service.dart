import 'package:flutter/foundation.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:purchases_ui_flutter/purchases_ui_flutter.dart';
import 'package:workout_app/config/api_config.dart';
import 'package:workout_app/models/app_entitlements.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/base_api_service.dart';
import 'package:workout_app/services/user_analytics_service.dart';

/// Product tier options presented in the native IAP paywall.
enum PaywallTier {
  coachPro,
  aiSubscribe,
}

extension PaywallTierEntitlement on PaywallTier {
  String get entitlementId => switch (this) {
        PaywallTier.coachPro => 'coach_pro',
        PaywallTier.aiSubscribe => 'ai_subscribe',
      };
}

/// Localized pricing info fetched from store offerings.
@immutable
class TierOfferingPrice {
  final String priceString;
  final String? periodLabel;

  const TierOfferingPrice({
    required this.priceString,
    this.periodLabel,
  });

  String get formatted =>
      (periodLabel != null && periodLabel!.isNotEmpty)
          ? '$priceString / $periodLabel'
          : priceString;
}

/// Optional capability interface for store adapters that can query localized
/// offering prices without breaking existing `implements IapStoreAdapter` fakes.
abstract interface class IapOfferingPriceProvider {
  Future<TierOfferingPrice?> getLocalizedPrice(PaywallTier tier);
}

/// Port for store IAP SDK integration (RevenueCat `purchases_flutter` + `purchases_ui_flutter`).
abstract class IapStoreAdapter {
  bool get isConfigured;
  Future<void> logIn(String firebaseUid);
  Future<void> logOut();
  Future<void> setAnalyticsAttribution({
    String? amplitudeUserId,
    String? amplitudeDeviceId,
  });
  Future<bool> purchaseTier(PaywallTier tier);
  Future<bool> restorePurchases();
}

/// RevenueCat SDK adapter backed by `purchases_flutter` and `purchases_ui_flutter`.
class RevenueCatStoreAdapter
    implements IapStoreAdapter, IapOfferingPriceProvider {
  bool _sdkConfigured = false;
  String? _boundUid;

  bool get _isSupportedPlatform {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.macOS;
  }

  String _resolveApiKey() {
    if (kIsWeb) return '';
    String key = '';
    if (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS) {
      key = ApiConfig.revenueCatAppleApiKey;
    } else if (defaultTargetPlatform == TargetPlatform.android) {
      key = ApiConfig.revenueCatGoogleApiKey;
    }
    if (kReleaseMode && key.startsWith('test_')) {
      return '';
    }
    return key;
  }

  @override
  bool get isConfigured => _isSupportedPlatform && _resolveApiKey().isNotEmpty;

  Future<bool> _ensureConfigured({String? appUserId}) async {
    if (!isConfigured) return false;
    if (_sdkConfigured) return true;
    final key = _resolveApiKey();
    if (key.isEmpty) return false;
    if (kDebugMode) {
      await Purchases.setLogLevel(LogLevel.debug);
    }
    final config = PurchasesConfiguration(key)..appUserID = appUserId;
    await Purchases.configure(config);
    _sdkConfigured = true;
    if (appUserId != null && appUserId.isNotEmpty) {
      _boundUid = appUserId;
    }
    return true;
  }

  @override
  Future<void> logIn(String firebaseUid) async {
    final uid = firebaseUid.trim();
    if (uid.isEmpty || !isConfigured) return;
    final ready = await _ensureConfigured(appUserId: uid);
    if (!ready) return;
    if (_boundUid == uid) return;
    await Purchases.logIn(uid);
    _boundUid = uid;
  }

  @override
  Future<void> logOut() async {
    if (!_sdkConfigured) return;
    try {
      final isAnon = await Purchases.isAnonymous;
      if (!isAnon) {
        await Purchases.logOut();
      }
    } catch (e) {
      debugPrint('RevenueCat logOut skipped: $e');
    } finally {
      _boundUid = null;
    }
  }

  @override
  Future<void> setAnalyticsAttribution({
    String? amplitudeUserId,
    String? amplitudeDeviceId,
  }) async {
    final ready = await _ensureConfigured();
    if (!ready) return;
    final attrs = <String, String>{};
    if (amplitudeUserId != null && amplitudeUserId.trim().isNotEmpty) {
      attrs[r'$amplitudeUserId'] = amplitudeUserId.trim();
    }
    if (amplitudeDeviceId != null && amplitudeDeviceId.trim().isNotEmpty) {
      attrs[r'$amplitudeDeviceId'] = amplitudeDeviceId.trim();
    }
    if (attrs.isEmpty) return;
    try {
      await Purchases.setAttributes(attrs);
    } catch (e) {
      debugPrint('RevenueCat setAttributes skipped: $e');
    }
  }

  @override
  Future<bool> purchaseTier(PaywallTier tier) async {
    final ready = await _ensureConfigured();
    if (!ready) return false;

    final result = await RevenueCatUI.presentPaywallIfNeeded(
      tier.entitlementId,
      displayCloseButton: true,
    );
    return result == PaywallResult.purchased ||
        result == PaywallResult.restored;
  }

  @override
  Future<bool> restorePurchases() async {
    final ready = await _ensureConfigured();
    if (!ready) return false;
    final info = await Purchases.restorePurchases();
    return info.entitlements.active.isNotEmpty;
  }

  @override
  Future<TierOfferingPrice?> getLocalizedPrice(PaywallTier tier) async {
    if (!isConfigured) return null;
    try {
      final ready = await _ensureConfigured();
      if (!ready) return null;
      final offerings = await Purchases.getOfferings();
      final pkg = _findPackageForTier(offerings, tier);
      if (pkg == null) return null;
      final price = pkg.storeProduct.priceString.trim();
      if (price.isEmpty) return null;
      return TierOfferingPrice(
        priceString: price,
        periodLabel: _periodLabelForPackage(pkg),
      );
    } catch (e) {
      debugPrint('RevenueCat getOfferings skipped: $e');
      return null;
    }
  }

  Package? _findPackageForTier(Offerings offerings, PaywallTier tier) {
    final key = tier.entitlementId;
    final dedicated = offerings.getOffering(key);
    if (dedicated != null && dedicated.availablePackages.isNotEmpty) {
      return dedicated.monthly ??
          dedicated.annual ??
          dedicated.availablePackages.first;
    }
    final current = offerings.current;
    if (current != null) {
      for (final pkg in current.availablePackages) {
        final id = pkg.identifier.toLowerCase();
        final prodId = pkg.storeProduct.identifier.toLowerCase();
        if (id.contains(key) || prodId.contains(key)) {
          return pkg;
        }
      }
    }
    return null;
  }

  String? _periodLabelForPackage(Package pkg) {
    switch (pkg.packageType) {
      case PackageType.weekly:
        return 'week';
      case PackageType.monthly:
        return 'month';
      case PackageType.twoMonth:
        return '2 months';
      case PackageType.threeMonth:
        return '3 months';
      case PackageType.sixMonth:
        return '6 months';
      case PackageType.annual:
        return 'year';
      case PackageType.lifetime:
        return 'lifetime';
      case PackageType.custom:
      case PackageType.unknown:
        return _formatIsoPeriod(pkg.storeProduct.subscriptionPeriod);
    }
  }

  String? _formatIsoPeriod(String? iso) {
    switch (iso?.toUpperCase()) {
      case 'P1W':
      case 'P7D':
        return 'week';
      case 'P1M':
        return 'month';
      case 'P2M':
        return '2 months';
      case 'P3M':
        return '3 months';
      case 'P6M':
        return '6 months';
      case 'P1Y':
        return 'year';
      default:
        return null;
    }
  }
}

class SubscriptionsService extends BaseApiService {
  final IapStoreAdapter storeAdapter;
  AppEntitlementSnapshot? _cached;

  SubscriptionsService(
    ApiClient apiClient, {
    IapStoreAdapter? storeAdapter,
  })  : storeAdapter = storeAdapter ?? RevenueCatStoreAdapter(),
        super(apiClient);

  AppEntitlementSnapshot? get cachedSnapshot => _cached;

  void clearCache() {
    _cached = null;
  }

  Future<AppEntitlementSnapshot> getMyEntitlements({bool forceRefresh = false}) async {
    if (!forceRefresh && _cached != null) {
      return _cached!;
    }
    try {
      final snap = await get<AppEntitlementSnapshot>(
        ApiConfig.subscriptionsMeEndpoint,
        AppEntitlementSnapshot.fromJson,
      );
      _cached = snap;
      await UserAnalyticsService.instance.syncEntitlementProperties(snap);
      return snap;
    } catch (e, st) {
      handleError('Failed to fetch subscription entitlements', e, st);
    }
  }

  Future<AppEntitlementSnapshot> syncEntitlements() async {
    try {
      final snap = await post<AppEntitlementSnapshot>(
        ApiConfig.subscriptionsSyncEndpoint,
        const <String, dynamic>{},
        AppEntitlementSnapshot.fromJson,
      );
      _cached = snap;
      await UserAnalyticsService.instance.syncEntitlementProperties(snap);
      return snap;
    } catch (e, st) {
      handleError('Failed to sync subscription entitlements', e, st);
    }
  }

  Future<void> bindStoreUser(
    String firebaseUid, {
    String? amplitudeDeviceId,
  }) async {
    await storeAdapter.logIn(firebaseUid);
    await storeAdapter.setAnalyticsAttribution(
      amplitudeUserId: firebaseUid,
      amplitudeDeviceId: amplitudeDeviceId,
    );
  }

  Future<TierOfferingPrice?> getLocalizedTierPrice(PaywallTier tier) async {
    if (!storeAdapter.isConfigured) return null;
    final Object adapter = storeAdapter;
    if (adapter is IapOfferingPriceProvider) {
      return adapter.getLocalizedPrice(tier);
    }
    return null;
  }

  Future<void> unbindStoreUser() async {
    _cached = null;
    await storeAdapter.logOut();
  }
}
