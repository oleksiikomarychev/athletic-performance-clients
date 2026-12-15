import 'package:flutter/material.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/config/theme/responsive.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/services/user_analytics_service.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/instrument_modal.dart';
import 'package:workout_app/widgets/instrument_surface.dart';
import 'package:workout_app/widgets/primary_app_bar.dart';
import 'package:workout_app/widgets/responsive_container.dart';

class AmplitudeTestScreen extends StatefulWidget {
  const AmplitudeTestScreen({super.key});

  @override
  State<AmplitudeTestScreen> createState() => _AmplitudeTestScreenState();
}

class _AmplitudeTestScreenState extends State<AmplitudeTestScreen> {
  bool _isSending = false;
  String _lastStatus = '';
  bool _lastSuccess = true;

  Future<void> _sendTestEvent() async {
    setState(() {
      _isSending = true;
      _lastSuccess = true;
      _lastStatus = 'Sending test event...';
    });

    try {
      await UserAnalyticsService.instance.trackTestEvent();
      setState(() {
        _lastSuccess = true;
        _lastStatus = '✅ Test event sent successfully!';
      });
    } catch (e) {
      setState(() {
        _lastSuccess = false;
        _lastStatus = '❌ Failed to send test event: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSending = false;
        });
      }
    }
  }

  Future<void> _sendCustomEvent() async {
    setState(() {
      _isSending = true;
      _lastSuccess = true;
      _lastStatus = 'Sending custom event...';
    });

    try {
      await UserAnalyticsService.instance.trackUserAction(
        'custom_test_event',
        properties: {
          'button_clicked': 'custom_button',
          'screen': 'amplitude_test_screen',
          'user_action': 'testing_custom_event',
          'timestamp': DateTime.now().toIso8601String(),
        },
      );
      setState(() {
        _lastSuccess = true;
        _lastStatus = '✅ Custom event sent successfully!';
      });
    } catch (e) {
      setState(() {
        _lastSuccess = false;
        _lastStatus = '❌ Failed to send custom event: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSending = false;
        });
      }
    }
  }

  Future<void> _testFunnelEvents() async {
    setState(() {
      _isSending = true;
      _lastSuccess = true;
      _lastStatus = 'Testing funnel events...';
    });

    try {
      await UserAnalyticsService.instance.trackCoachProfilePublished(
        properties: {
          'has_tagline': true,
          'has_description': true,
          'has_specializations': true,
          'profile_completion_score': 0.8,
        },
      );

      await UserAnalyticsService.instance.trackCoachShareLinkCopied(
        shareUrl: 'https://workoutapp.fit/coaches/test_coach',
      );

      await UserAnalyticsService.instance.trackCoachSlotActivated(
        linkId: 101,
        settlementMode: 'off_platform',
      );

      await UserAnalyticsService.instance.trackCoachSlotLimitHit(
        linkId: 104,
      );

      await UserAnalyticsService.instance.trackPaywallViewed(
        tier: 'coach_pro',
        trigger: 'slot_limit',
      );

      await UserAnalyticsService.instance.flush();

      setState(() {
        _lastSuccess = true;
        _lastStatus =
            '✅ Funnel events flushed!\n\n🎯 CoachPro Conversion funnel:\n1. coach_profile_published ✅\n2. coach_share_link_copied ✅\n3. coach_slot_activated ✅\n4. coach_slot_limit_hit ✅\n5. paywall_viewed ✅';
      });
    } catch (e) {
      setState(() {
        _lastSuccess = false;
        _lastStatus = '❌ Failed to send funnel events: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSending = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);

    final topInset = AmbientScaffoldShell.topContentInset(context);
    final bottomInset = AmbientScaffoldShell.bottomContentInset(context);
    final statusColor = _lastSuccess
        ? instrument.successColor
        : instrument.peakEffortColor;

    final l10n = AppLocalizations.of(context);
    return AmbientScaffoldShell(
      appBar: PrimaryAppBar.detail(title: l10n.settingsAmplitudeTest),
      body: ResponsiveContainer(
        maxWidth: Breakpoints.maxContentWidthNarrow,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            topInset + 12,
            16,
            bottomInset + 24,
          ),
          children: [
            InstrumentSurface(
              tier: GlassTier.card,
              padding: const EdgeInsets.all(18),
              accentColor: instrument.workingAura,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.analytics_outlined,
                        color: instrument.workingAura,
                        size: 24,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'TELEMETRY DIAGNOSTICS',
                          style: InstrumentTheme.microLabel(
                            context,
                            color: instrument.workingAura,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Amplitude Analytics Test',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Test your Amplitude integration by sending events to analytics.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 18),
                  InstrumentActionButton(
                    label: l10n.amplitudeSendTestEvent,
                    icon: Icons.bolt_rounded,
                    loading: _isSending,
                    expanded: true,
                    onPressed: _isSending ? null : _sendTestEvent,
                  ),
                  const SizedBox(height: 10),
                  InstrumentActionButton(
                    label: l10n.amplitudeSendCustomEvent,
                    icon: Icons.analytics_outlined,
                    variant: InstrumentActionVariant.secondary,
                    expanded: true,
                    onPressed: _isSending ? null : _sendCustomEvent,
                  ),
                  const SizedBox(height: 10),
                  InstrumentActionButton(
                    label: l10n.amplitudeShowDebugInfo,
                    icon: Icons.bug_report_outlined,
                    variant: InstrumentActionVariant.secondary,
                    expanded: true,
                    onPressed: () {
                      UserAnalyticsService.instance.debugInfo();
                      setState(() {
                        _lastSuccess = true;
                        _lastStatus = '🔍 Debug info logged to console';
                      });
                    },
                  ),
                  const SizedBox(height: 10),
                  InstrumentActionButton(
                    label: l10n.amplitudeTestFunnel,
                    icon: Icons.trending_up_rounded,
                    variant: InstrumentActionVariant.secondary,
                    expanded: true,
                    onPressed: _isSending ? null : _testFunnelEvents,
                  ),
                ],
              ),
            ),
            if (_lastStatus.isNotEmpty) ...[
              const SizedBox(height: 14),
              InstrumentSurface(
                tier: GlassTier.card,
                padding: const EdgeInsets.all(16),
                accentColor: statusColor,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _lastSuccess ? 'DISPATCH RESULT' : 'DISPATCH ERROR',
                      style: InstrumentTheme.microLabel(
                        context,
                        color: statusColor,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _lastStatus,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: statusColor,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
