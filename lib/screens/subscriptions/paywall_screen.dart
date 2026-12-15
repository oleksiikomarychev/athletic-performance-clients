import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workout_app/config/constants/legal_constants.dart';
import 'package:workout_app/screens/settings/settings_legal_screen.dart';
import 'package:workout_app/services/service_locator.dart';
import 'package:workout_app/services/subscriptions_service.dart';
import 'package:workout_app/services/user_analytics_service.dart';

class PaywallScreen extends ConsumerStatefulWidget {
  final PaywallTier initialTier;
  final String? reasonMessage;
  final String trigger;

  const PaywallScreen({
    super.key,
    this.initialTier = PaywallTier.coachPro,
    this.reasonMessage,
    this.trigger = 'manual',
  });

  static Future<bool> show(
    BuildContext context, {
    PaywallTier initialTier = PaywallTier.coachPro,
    String? reasonMessage,
    String trigger = 'manual',
  }) async {
    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PaywallScreen(
          initialTier: initialTier,
          reasonMessage: reasonMessage,
          trigger: trigger,
        ),
      ),
    );
    return result == true;
  }

  @override
  ConsumerState<PaywallScreen> createState() => _PaywallScreenState();
}

class _PaywallScreenState extends ConsumerState<PaywallScreen> {
  late PaywallTier _selectedTier;
  bool _busy = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _selectedTier = widget.initialTier;
    UserAnalyticsService.instance.trackPaywallViewed(
      tier: _selectedTier.entitlementId,
      trigger: widget.trigger,
      properties: {
        'has_reason_message':
            widget.reasonMessage != null && widget.reasonMessage!.trim().isNotEmpty,
      },
    );
  }

  Future<void> _onPurchase() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    final tierId = _selectedTier.entitlementId;
    UserAnalyticsService.instance.trackPaywallPurchaseStarted(
      tier: tierId,
      trigger: widget.trigger,
    );
    try {
      final service = ref.read(subscriptionsServiceProvider);
      if (!service.storeAdapter.isConfigured) {
        UserAnalyticsService.instance.trackPaywallPurchaseOutcome(
          tier: tierId,
          trigger: widget.trigger,
          outcome: 'unconfigured',
        );
        if (!mounted) return;
        setState(() {
          _statusMessage =
              'In-app purchases are not configured in this build yet. Connect App Store / Google Play RevenueCat keys to enable checkout.';
        });
        return;
      }

      final purchased = await service.storeAdapter.purchaseTier(_selectedTier);
      if (!purchased) {
        UserAnalyticsService.instance.trackPaywallPurchaseOutcome(
          tier: tierId,
          trigger: widget.trigger,
          outcome: 'cancelled',
        );
        if (!mounted) return;
        setState(() {
          _statusMessage = 'Purchase was not completed.';
        });
        return;
      }

      await service.syncEntitlements();
      UserAnalyticsService.instance.trackPaywallPurchaseOutcome(
        tier: tierId,
        trigger: widget.trigger,
        outcome: 'completed',
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      UserAnalyticsService.instance.trackPaywallPurchaseOutcome(
        tier: tierId,
        trigger: widget.trigger,
        outcome: 'failed',
        errorMessage: e.toString(),
      );
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Could not complete purchase: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Future<void> _onRestore() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    final tierId = _selectedTier.entitlementId;
    try {
      final service = ref.read(subscriptionsServiceProvider);
      if (service.storeAdapter.isConfigured) {
        await service.storeAdapter.restorePurchases();
      }
      final snap = await service.syncEntitlements();
      if (!mounted) return;
      final restored = _selectedTier == PaywallTier.coachPro
          ? snap.isCoachPro
          : snap.hasAiSubscribe;
      if (restored) {
        UserAnalyticsService.instance.trackPaywallRestoreOutcome(
          tier: tierId,
          trigger: widget.trigger,
          outcome: 'restored',
        );
        Navigator.of(context).pop(true);
      } else {
        UserAnalyticsService.instance.trackPaywallRestoreOutcome(
          tier: tierId,
          trigger: widget.trigger,
          outcome: 'not_found',
        );
        setState(() {
          _statusMessage = 'No active subscription found to restore.';
        });
      }
    } catch (e) {
      UserAnalyticsService.instance.trackPaywallRestoreOutcome(
        tier: tierId,
        trigger: widget.trigger,
        outcome: 'failed',
        errorMessage: e.toString(),
      );
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Restore failed: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  void _openLegal(LegalDocumentType type) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SettingsLegalScreen(initialDocument: type),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isCoachPro = _selectedTier == PaywallTier.coachPro;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Upgrade Plan'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).pop(false),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (widget.reasonMessage != null &&
                widget.reasonMessage!.trim().isNotEmpty) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: theme.colorScheme.secondaryContainer.withValues(
                    alpha: 0.45,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  widget.reasonMessage!,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
              const SizedBox(height: 16),
            ],
            SegmentedButton<PaywallTier>(
              segments: const [
                ButtonSegment(
                  value: PaywallTier.coachPro,
                  label: Text('CoachPro'),
                  icon: Icon(Icons.workspace_premium_outlined),
                ),
                ButtonSegment(
                  value: PaywallTier.aiSubscribe,
                  label: Text('AISubscribe'),
                  icon: Icon(Icons.auto_awesome_outlined),
                ),
              ],
              selected: {_selectedTier},
              onSelectionChanged: (sel) {
                if (sel.isNotEmpty && sel.first != _selectedTier) {
                  final previous = _selectedTier;
                  setState(() {
                    _selectedTier = sel.first;
                    _statusMessage = null;
                  });
                  UserAnalyticsService.instance.trackPaywallTierSwitched(
                    fromTier: previous.entitlementId,
                    toTier: _selectedTier.entitlementId,
                    trigger: widget.trigger,
                  );
                }
              },
            ),
            const SizedBox(height: 20),
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: theme.colorScheme.outlineVariant),
              ),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isCoachPro ? 'CoachPro' : 'AISubscribe',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      isCoachPro
                          ? 'Unlimited active athletes + full personal & coach AI tools'
                          : 'Full personal AI chat, training plan generation, mass-edit & avatars',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 16),
                    ...(isCoachPro
                            ? const [
                                'Unlimited active athletes in CRM (beyond 3 free slots)',
                                'Full Coach AI portfolio & athlete plan assistant',
                                'Includes all AISubscribe personal AI features',
                                '0% platform commission on your coaching sessions',
                              ]
                            : const [
                                'Expanded monthly AI coach chat & tool assistant',
                                'AI training plan generation & rationale',
                                'AI mass-edit & smart schedule adjustments',
                                'AI avatar generation',
                              ])
                        .map(
                      (benefit) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.check_circle_outline,
                              size: 20,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 10),
                            Expanded(child: Text(benefit)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (_statusMessage != null) ...[
              Text(
                _statusMessage!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
              const SizedBox(height: 12),
            ],
            FilledButton(
              onPressed: _busy ? null : _onPurchase,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
              ),
              child: _busy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(
                      isCoachPro
                          ? 'Continue with CoachPro'
                          : 'Continue with AISubscribe',
                    ),
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: _busy ? null : _onRestore,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(44),
              ),
              child: const Text('Restore Purchases'),
            ),
            const SizedBox(height: 16),
            Text(
              'Subscriptions renew automatically unless canceled at least 24 hours before the end of the current billing period in your App Store or Google Play account settings.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TextButton(
                  onPressed: () => _openLegal(LegalDocumentType.terms),
                  child: const Text('Terms of Use'),
                ),
                const Text('•'),
                TextButton(
                  onPressed: () => _openLegal(LegalDocumentType.privacy),
                  child: const Text('Privacy Policy'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
