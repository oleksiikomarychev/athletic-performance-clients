import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workout_app/config/constants/legal_constants.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/config/theme/responsive.dart';
import 'package:workout_app/config/theme/ui_dimensions.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/screens/settings/settings_legal_screen.dart';
import 'package:workout_app/services/service_locator.dart';
import 'package:workout_app/services/subscriptions_service.dart';
import 'package:workout_app/services/user_analytics_service.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/instrument_modal.dart';
import 'package:workout_app/widgets/instrument_surface.dart';
import 'package:workout_app/widgets/interface_maker_sheet.dart';
import 'package:workout_app/widgets/primary_app_bar.dart';
import 'package:workout_app/widgets/responsive_container.dart';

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
  final Map<PaywallTier, TierOfferingPrice> _prices = {};

  @override
  void initState() {
    super.initState();
    _selectedTier = widget.initialTier;
    UserAnalyticsService.instance.trackPaywallViewed(
      tier: _selectedTier.entitlementId,
      trigger: widget.trigger,
      properties: {
        'has_reason_message':
            widget.reasonMessage != null &&
            widget.reasonMessage!.trim().isNotEmpty,
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_loadLocalizedPrices());
      }
    });
  }

  Future<void> _loadLocalizedPrices() async {
    try {
      final service = ref.read(subscriptionsServiceProvider);
      if (!service.storeAdapter.isConfigured) return;

      final results = await Future.wait([
        service.getLocalizedTierPrice(PaywallTier.coachPro),
        service.getLocalizedTierPrice(PaywallTier.aiSubscribe),
      ]);
      if (!mounted) return;
      final coachPrice = results[0];
      final aiPrice = results[1];
      if (coachPrice == null && aiPrice == null) return;
      setState(() {
        if (coachPrice != null) _prices[PaywallTier.coachPro] = coachPrice;
        if (aiPrice != null) _prices[PaywallTier.aiSubscribe] = aiPrice;
      });
    } catch (_) {
      // Price lookup is best-effort; never block checkout UI when unavailable.
    }
  }

  void _selectTier(PaywallTier next) {
    if (next == _selectedTier) return;
    final previous = _selectedTier;
    setState(() {
      _selectedTier = next;
      _statusMessage = null;
    });
    UserAnalyticsService.instance.trackPaywallTierSwitched(
      fromTier: previous.entitlementId,
      toTier: _selectedTier.entitlementId,
      trigger: widget.trigger,
    );
  }

  Future<void> _onPurchase() async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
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
          _statusMessage = l10n.paywallNotConfigured;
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
          _statusMessage = l10n.paywallPurchaseNotCompleted;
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
        _statusMessage = l10n.paywallPurchaseFailed(e.toString());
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
    final l10n = AppLocalizations.of(context);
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
          _statusMessage = l10n.paywallRestoreNotFound;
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
        _statusMessage = l10n.paywallRestoreFailed(e.toString());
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
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);
    final dims = UiDimensions.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isCoachPro = _selectedTier == PaywallTier.coachPro;
    final tierAccent =
        isCoachPro ? instrument.workingAura : instrument.deloadAura;
    final hairline =
        (isDark ? instrument.hairlineBorder : scheme.outlineVariant)
            .withValues(alpha: isDark ? 0.85 : 0.55);
    final localizedPrice = _prices[_selectedTier];
    final linkColor = isDark ? instrument.workingAura : scheme.primary;
    final legalButtonStyle = TextButton.styleFrom(
      minimumSize: const Size(48, 48),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      foregroundColor: linkColor,
    );

    final benefits = isCoachPro
        ? [
            l10n.paywallCoachProBenefitAthletes,
            l10n.paywallCoachProBenefitAssistant,
            l10n.paywallCoachProBenefitIncludesAi,
            l10n.paywallCoachProBenefitCommission,
          ]
        : [
            l10n.paywallAiBenefitChat,
            l10n.paywallAiBenefitPlanGen,
            l10n.paywallAiBenefitMassEdit,
            l10n.paywallAiBenefitAvatars,
          ];

    return AmbientScaffoldShell(
      appBar: PrimaryAppBar.detail(
        title: l10n.paywallUpgradeTitle,
        leading: IconButton(
          tooltip: l10n.tooltipClose,
          icon: const Icon(Icons.close),
          color: instrument.chromeForegroundColor,
          onPressed: () => Navigator.of(context).pop(false),
        ),
      ),
      body: ResponsiveContainer(
        maxWidth: Breakpoints.maxContentWidthNarrow,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            dims.pagePadding,
            AmbientScaffoldShell.topContentInset(context),
            dims.pagePadding,
            MediaQuery.paddingOf(context).bottom + 28,
          ),
          children: [
            if (widget.reasonMessage != null &&
                widget.reasonMessage!.trim().isNotEmpty) ...[
              InstrumentSurface(
                tier: GlassTier.card,
                accentColor: instrument.moderateEffortColor,
                borderRadius: const BorderRadius.all(Radius.circular(18)),
                padding: EdgeInsets.all(dims.cardPadding),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 18,
                      color: instrument.moderateEffortColor,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        widget.reasonMessage!,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: dims.sectionGap),
            ],
            CanvasPillStrip(
              padding: EdgeInsets.zero,
              items: [
                CanvasPillItem(
                  label: 'CoachPro',
                  icon: Icons.workspace_premium_outlined,
                  selected: isCoachPro,
                  accentColor: instrument.workingAura,
                  onTap: () => _selectTier(PaywallTier.coachPro),
                ),
                CanvasPillItem(
                  label: 'AISubscribe',
                  icon: Icons.auto_awesome_outlined,
                  selected: !isCoachPro,
                  accentColor: instrument.deloadAura,
                  onTap: () => _selectTier(PaywallTier.aiSubscribe),
                ),
              ],
            ),
            SizedBox(height: dims.sectionGap),
            InstrumentSurface(
              tier: GlassTier.hero,
              accentColor: tierAccent,
              borderRadius: const BorderRadius.all(Radius.circular(22)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: EdgeInsets.all(dims.cardPadding + 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        InstrumentStatusPill(
                          label: isCoachPro
                              ? l10n.paywallCoachAiBadge
                              : l10n.paywallPersonalAiBadge,
                          icon: isCoachPro
                              ? Icons.workspace_premium_outlined
                              : Icons.auto_awesome_outlined,
                          color: tierAccent,
                        ),
                        SizedBox(height: dims.rowGap + 2),
                        Text(
                          isCoachPro ? 'CoachPro' : 'AISubscribe',
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (localizedPrice != null) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.end,
                            spacing: 6,
                            children: [
                              Text(
                                localizedPrice.priceString,
                                style: InstrumentTheme.tabular(
                                  (theme.textTheme.headlineMedium ??
                                          const TextStyle())
                                      .copyWith(
                                        fontWeight: FontWeight.w700,
                                        color: scheme.onSurface,
                                      ),
                                ),
                              ),
                              if (localizedPrice.periodLabel != null)
                                Text(
                                  '/ ${localizedPrice.periodLabel}',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 8),
                        Text(
                          isCoachPro
                              ? l10n.paywallCoachProSubtitle
                              : l10n.paywallAiSubscribeSubtitle,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(height: 1, color: hairline),
                  Padding(
                    padding: EdgeInsets.all(dims.cardPadding + 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (int i = 0; i < benefits.length; i++) ...[
                          if (i > 0) const SizedBox(height: 10),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.check_circle_outline,
                                size: 20,
                                color: tierAccent,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  benefits[i],
                                  style: theme.textTheme.bodyMedium,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: dims.sectionGap),
            if (_statusMessage != null) ...[
              InstrumentSurface(
                tier: GlassTier.card,
                enableTilt: false,
                accentColor: scheme.error,
                borderRadius: const BorderRadius.all(Radius.circular(16)),
                padding: EdgeInsets.all(dims.cardPadding),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.error_outline,
                      size: 18,
                      color: scheme.error,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _statusMessage!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.error,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: dims.rowGap + 2),
            ],
            InstrumentActionButton(
              label: l10n.paywallContinueWith(
                isCoachPro ? 'CoachPro' : 'AISubscribe',
              ),
              accentColor: tierAccent,
              loading: _busy,
              expanded: true,
              onPressed: _busy ? null : _onPurchase,
            ),
            const SizedBox(height: 10),
            InstrumentActionButton(
              label: l10n.paywallRestorePurchases,
              variant: InstrumentActionVariant.secondary,
              expanded: true,
              onPressed: _busy ? null : _onRestore,
            ),
            SizedBox(height: dims.sectionGap),
            Text(
              l10n.paywallAutoRenewDisclaimer,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              children: [
                TextButton(
                  style: legalButtonStyle,
                  onPressed: () => _openLegal(LegalDocumentType.terms),
                  child: Text(
                    l10n.legalTermsOfService,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: linkColor,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                Text(
                  '•',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                TextButton(
                  style: legalButtonStyle,
                  onPressed: () => _openLegal(LegalDocumentType.privacy),
                  child: Text(
                    l10n.legalPrivacyPolicy,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: linkColor,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
