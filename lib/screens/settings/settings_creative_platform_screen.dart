import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/config/theme/responsive.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/providers/app_acoustic_aura_provider.dart';
import 'package:workout_app/providers/app_haptics_mode_provider.dart';
import 'package:workout_app/providers/app_parallax_mode_provider.dart';
import 'package:workout_app/providers/app_surface_mode_provider.dart';
import 'package:workout_app/services/instrument_audio.dart';
import 'package:workout_app/services/instrument_haptics.dart';
import 'package:workout_app/services/instrument_parallax.dart';
import 'package:workout_app/src/widgets/snack_utils.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/instrument_modal.dart';
import 'package:workout_app/widgets/instrument_surface.dart';
import 'package:workout_app/widgets/primary_app_bar.dart';
import 'package:workout_app/widgets/responsive_container.dart';

class SettingsCreativePlatformScreen extends ConsumerWidget {
  const SettingsCreativePlatformScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final hapticsMode = ref.watch(appHapticsModeProvider);
    final parallaxMode = ref.watch(appParallaxModeProvider);
    final surfaceMode = ref.watch(appSurfaceModeProvider);
    final acousticAuraMode = ref.watch(appAcousticAuraModeProvider);
    final creativePrefs = ref.watch(creativePlatformPrefsProvider);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);

    final topInset = AmbientScaffoldShell.topContentInset(context);
    final bottomInset = AmbientScaffoldShell.bottomContentInset(context);

    String hapticsSubtitle() {
      switch (hapticsMode) {
        case AppHapticsMode.off:
          return l10n.settingsHapticsOff;
        case AppHapticsMode.subtle:
          return l10n.settingsHapticsSubtle;
        case AppHapticsMode.instrument:
          return l10n.settingsHapticsInstrument;
      }
    }

    Future<void> pickHapticsMode() async {
      final selected = await showInstrumentBottomSheet<AppHapticsMode>(
        context: context,
        eyebrow: l10n.settingsHapticsEyebrow,
        title: l10n.settingsHapticsTitle,
        builder: (ctx) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _SheetOptionRow(
              label: l10n.settingsHapticsInstrument,
              subtitle: l10n.settingsHapticsInstrumentSubtitle,
              selected: hapticsMode == AppHapticsMode.instrument,
              emitHaptic: false,
              onTap: () => Navigator.of(ctx).pop(AppHapticsMode.instrument),
            ),
            const _Hairline(),
            _SheetOptionRow(
              label: l10n.settingsHapticsSubtle,
              subtitle: l10n.settingsHapticsSubtleSubtitle,
              selected: hapticsMode == AppHapticsMode.subtle,
              emitHaptic: false,
              onTap: () => Navigator.of(ctx).pop(AppHapticsMode.subtle),
            ),
            const _Hairline(),
            _SheetOptionRow(
              label: l10n.settingsHapticsOff,
              subtitle: l10n.settingsHapticsOffSubtitle,
              selected: hapticsMode == AppHapticsMode.off,
              emitHaptic: false,
              onTap: () => Navigator.of(ctx).pop(AppHapticsMode.off),
            ),
          ],
        ),
      );
      if (selected == null) return;
      InstrumentHaptics.instance.previewMode(selected);
      await ref.read(appHapticsModeProvider.notifier).setMode(selected);
    }

    String parallaxSubtitle() {
      switch (parallaxMode) {
        case AppParallaxMode.off:
          return l10n.settingsParallaxOff;
        case AppParallaxMode.subtle:
          return l10n.settingsParallaxSubtle;
        case AppParallaxMode.instrument:
          return l10n.settingsParallaxInstrument;
      }
    }

    Future<void> pickParallaxMode() async {
      final selected = await showInstrumentBottomSheet<AppParallaxMode>(
        context: context,
        eyebrow: l10n.settingsParallaxEyebrow,
        title: l10n.settingsParallaxTitle,
        builder: (ctx) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _SheetOptionRow(
              label: l10n.settingsParallaxInstrument,
              subtitle: l10n.settingsParallaxInstrumentSubtitle,
              selected: parallaxMode == AppParallaxMode.instrument,
              emitHaptic: false,
              onTap: () => Navigator.of(ctx).pop(AppParallaxMode.instrument),
            ),
            const _Hairline(),
            _SheetOptionRow(
              label: l10n.settingsParallaxSubtle,
              subtitle: l10n.settingsParallaxSubtleSubtitle,
              selected: parallaxMode == AppParallaxMode.subtle,
              emitHaptic: false,
              onTap: () => Navigator.of(ctx).pop(AppParallaxMode.subtle),
            ),
            const _Hairline(),
            _SheetOptionRow(
              label: l10n.settingsParallaxOff,
              subtitle: l10n.settingsParallaxOffSubtitle,
              selected: parallaxMode == AppParallaxMode.off,
              emitHaptic: false,
              onTap: () => Navigator.of(ctx).pop(AppParallaxMode.off),
            ),
          ],
        ),
      );
      if (selected == null) return;
      await ref.read(appParallaxModeProvider.notifier).setMode(selected);
      InstrumentHaptics.instance.parallaxModePreviewed(selected.name);
    }

    String surfaceModeSubtitle() {
      switch (surfaceMode) {
        case AppSurfaceMode.glass:
          return l10n.settingsSurfaceGlass;
        case AppSurfaceMode.veil:
          return l10n.settingsSurfaceVeil;
        case AppSurfaceMode.ghost:
          return l10n.settingsSurfaceGhost;
        case AppSurfaceMode.reactiveGhost:
          return l10n.settingsSurfaceReactiveGhost;
      }
    }

    Future<void> pickSurfaceMode() async {
      final selected = await showInstrumentBottomSheet<AppSurfaceMode>(
        context: context,
        eyebrow: l10n.settingsSurfaceStyleEyebrow,
        title: l10n.settingsSurfaceStyleTitle,
        builder: (ctx) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _SheetOptionRow(
              label: l10n.settingsSurfaceGlass,
              subtitle: l10n.settingsSurfaceGlassSubtitle,
              selected: surfaceMode == AppSurfaceMode.glass,
              emitHaptic: false,
              onTap: () => Navigator.of(ctx).pop(AppSurfaceMode.glass),
            ),
            const _Hairline(),
            _SheetOptionRow(
              label: l10n.settingsSurfaceVeil,
              subtitle: l10n.settingsSurfaceVeilSubtitle,
              selected: surfaceMode == AppSurfaceMode.veil,
              emitHaptic: false,
              onTap: () => Navigator.of(ctx).pop(AppSurfaceMode.veil),
            ),
            const _Hairline(),
            _SheetOptionRow(
              label: l10n.settingsSurfaceGhost,
              subtitle: l10n.settingsSurfaceGhostSubtitle,
              selected: surfaceMode == AppSurfaceMode.ghost,
              emitHaptic: false,
              onTap: () => Navigator.of(ctx).pop(AppSurfaceMode.ghost),
            ),
            const _Hairline(),
            _SheetOptionRow(
              label: l10n.settingsSurfaceReactiveGhost,
              subtitle: l10n.settingsSurfaceReactiveGhostSubtitle,
              selected: surfaceMode == AppSurfaceMode.reactiveGhost,
              emitHaptic: false,
              onTap: () => Navigator.of(ctx).pop(AppSurfaceMode.reactiveGhost),
            ),
          ],
        ),
      );
      if (selected == null) return;
      await ref.read(appSurfaceModeProvider.notifier).setMode(selected);
      InstrumentHaptics.instance.pillTap();
    }

    String acousticAuraSubtitle() {
      switch (acousticAuraMode) {
        case AppAcousticAuraMode.off:
          return l10n.settingsAcousticAuraOff;
        case AppAcousticAuraMode.subtle:
          return l10n.settingsAcousticAuraSubtle;
        case AppAcousticAuraMode.reactive:
          return l10n.settingsAcousticAuraReactive;
      }
    }

    Future<void> pickAcousticAuraMode() async {
      final selected = await showInstrumentBottomSheet<AppAcousticAuraMode>(
        context: context,
        eyebrow: l10n.settingsAcousticAuraEyebrow,
        title: l10n.settingsAcousticAuraTitle,
        builder: (ctx) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SheetOptionRow(
              label: l10n.settingsAcousticAuraReactive,
              subtitle: l10n.settingsAcousticAuraReactiveSubtitle,
              selected: acousticAuraMode == AppAcousticAuraMode.reactive,
              onTap: () => Navigator.of(ctx).pop(AppAcousticAuraMode.reactive),
            ),
            const _Hairline(),
            _SheetOptionRow(
              label: l10n.settingsAcousticAuraSubtle,
              subtitle: l10n.settingsAcousticAuraSubtleSubtitle,
              selected: acousticAuraMode == AppAcousticAuraMode.subtle,
              onTap: () => Navigator.of(ctx).pop(AppAcousticAuraMode.subtle),
            ),
            const _Hairline(),
            _SheetOptionRow(
              label: l10n.settingsAcousticAuraOff,
              subtitle: l10n.settingsAcousticAuraOffSubtitle,
              selected: acousticAuraMode == AppAcousticAuraMode.off,
              onTap: () => Navigator.of(ctx).pop(AppAcousticAuraMode.off),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                l10n.settingsAcousticAuraPrivacyNote,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      );
      if (selected == null) return;
      if (selected == AppAcousticAuraMode.off) {
        await ref
            .read(appAcousticAuraModeProvider.notifier)
            .setMode(AppAcousticAuraMode.off);
        return;
      }
      final granted = await InstrumentAudio.instance.ensurePermission();
      if (!granted) {
        await ref
            .read(appAcousticAuraModeProvider.notifier)
            .setMode(AppAcousticAuraMode.off);
        if (context.mounted) {
          showAppSnackBar(
            context,
            l10n.settingsAcousticAuraPermissionDenied,
            isError: true,
          );
        }
        return;
      }
      await ref.read(appAcousticAuraModeProvider.notifier).setMode(selected);
    }

    return AmbientScaffoldShell(
      appBar: PrimaryAppBar.detail(title: l10n.settingsCreativePlatformTitle),
      body: ResponsiveContainer(
        maxWidth: Breakpoints.maxContentWidthNarrow,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            topInset + 8,
            16,
            bottomInset + 24,
          ),
          children: [
            _CreativeModuleCard(
              eyebrow: l10n.settingsCreativeSensoryEyebrow,
              title: l10n.settingsCreativeSensoryTitle,
              accentColor: instrument.workingAura,
              children: [
                _CreativeNavRow(
                  title: l10n.settingsHapticsTitle,
                  subtitle: hapticsSubtitle(),
                  onTap: pickHapticsMode,
                ),
                const _Hairline(),
                _CreativeNavRow(
                  title: l10n.settingsParallaxTitle,
                  subtitle: parallaxSubtitle(),
                  onTap: pickParallaxMode,
                ),
                const _Hairline(),
                _CreativeNavRow(
                  title: l10n.settingsAcousticAuraTitle,
                  subtitle: acousticAuraSubtitle(),
                  onTap: pickAcousticAuraMode,
                ),
                const _Hairline(),
                _CreativeNavRow(
                  title: l10n.settingsSurfaceStyleTitle,
                  subtitle: surfaceModeSubtitle(),
                  onTap: pickSurfaceMode,
                ),
              ],
            ),
            const SizedBox(height: 14),
            _CreativeModuleCard(
              eyebrow: l10n.settingsCreativeTuningEyebrow,
              title: l10n.settingsCreativeTuningTitle,
              children: [
                _CreativeToggleRow(
                  title: l10n.settingsAudioColorShiftTitle,
                  subtitle: l10n.settingsAudioColorShiftSubtitle,
                  value: creativePrefs.audioColorShiftEnabled,
                  onChanged: (v) {
                    InstrumentHaptics.instance.switchToggled(value: v);
                    ref
                        .read(creativePlatformPrefsProvider.notifier)
                        .setAudioColorShift(v);
                  },
                ),
                const _Hairline(),
                _CreativeToggleRow(
                  title: l10n.settingsAudioRimGlowTitle,
                  subtitle: l10n.settingsAudioRimGlowSubtitle,
                  value: creativePrefs.audioRimGlowEnabled,
                  onChanged: (v) {
                    InstrumentHaptics.instance.switchToggled(value: v);
                    ref
                        .read(creativePlatformPrefsProvider.notifier)
                        .setAudioRimGlow(v);
                  },
                ),
                const _Hairline(),
                _CreativeToggleRow(
                  title: l10n.settingsAudioHapticsTitle,
                  subtitle: l10n.settingsAudioHapticsSubtitle,
                  value: creativePrefs.audioHapticsEnabled,
                  onChanged: (v) {
                    InstrumentHaptics.instance.switchToggled(value: v);
                    ref
                        .read(creativePlatformPrefsProvider.notifier)
                        .setAudioHaptics(v);
                  },
                ),
                const _Hairline(),
                _CreativeToggleRow(
                  title: l10n.settingsScrollGlassHapticsTitle,
                  subtitle: l10n.settingsScrollGlassHapticsSubtitle,
                  value: creativePrefs.scrollGlassHapticsEnabled,
                  onChanged: (v) {
                    InstrumentHaptics.instance.switchToggled(value: v);
                    ref
                        .read(creativePlatformPrefsProvider.notifier)
                        .setScrollGlassHaptics(v);
                  },
                ),
              ],
            ),
            if (acousticAuraMode != AppAcousticAuraMode.off) ...[
              const SizedBox(height: 14),
              _LiveSignalMonitorCard(
                eyebrow: l10n.settingsCreativeLiveSignalEyebrow,
                title: l10n.settingsCreativeLiveSignalTitle,
                idleHint: l10n.settingsCreativeSignalIdleHint,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CreativeModuleCard extends StatelessWidget {
  final String eyebrow;
  final String title;
  final Color? accentColor;
  final List<Widget> children;

  const _CreativeModuleCard({
    required this.eyebrow,
    required this.title,
    this.accentColor,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final instrument = InstrumentTheme.of(context);

    return InstrumentSurface(
      tier: GlassTier.card,
      accentColor: accentColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  eyebrow,
                  style: InstrumentTheme.microLabel(
                    context,
                    color: accentColor ?? instrument.workingAura,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const _Hairline(),
          ...children,
        ],
      ),
    );
  }
}

class _CreativeNavRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _CreativeNavRow({
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return InkWell(
      onTap: () {
        InstrumentHaptics.instance.pillTap();
        onTap();
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CreativeToggleRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _CreativeToggleRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);

    return InkWell(
      onTap: () => onChanged(!value),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Switch.adaptive(
                value: value,
                onChanged: onChanged,
                activeTrackColor: instrument.workingAura.withValues(
                  alpha: 0.55,
                ),
                activeThumbColor: instrument.workingAura,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LiveSignalMonitorCard extends StatelessWidget {
  final String eyebrow;
  final String title;
  final String idleHint;

  const _LiveSignalMonitorCard({
    required this.eyebrow,
    required this.title,
    required this.idleHint,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);

    return InstrumentSurface(
      tier: GlassTier.card,
      accentColor: instrument.workingAura,
      child: ValueListenableBuilder<AcousticFeatures>(
        valueListenable: InstrumentAudio.instance.features,
        builder: (context, features, _) {
          final channels = <({String label, double value, Color color})>[
            (
              label: l10n.settingsSignalSub,
              value: features.bass,
              color: instrument.workingAura,
            ),
            (
              label: l10n.settingsSignalMid,
              value: features.mid,
              color: instrument.deloadAura,
            ),
            (
              label: l10n.settingsSignalGrowl,
              value: features.growl,
              color: instrument.peakEffortColor,
            ),
            (
              label: l10n.settingsSignalAir,
              value: features.air,
              color: instrument.moderateEffortColor,
            ),
            (
              label: l10n.settingsSignalKick,
              value: features.bassFlux,
              color: instrument.workingAura,
            ),
            (
              label: l10n.settingsSignalGrit,
              value: features.growlGrit,
              color: instrument.peakEffortColor,
            ),
            (
              label: l10n.settingsSignalBright,
              value: features.centroid,
              color: instrument.deloadAura,
            ),
          ];

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      eyebrow,
                      style: InstrumentTheme.microLabel(
                        context,
                        color: instrument.workingAura,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (features.isZero) ...[
                      const SizedBox(height: 4),
                      Text(
                        idleHint,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const _Hairline(),
              for (int i = 0; i < channels.length; i++) ...[
                if (i > 0) const _Hairline(),
                _SignalChannelRow(
                  label: channels[i].label,
                  value: channels[i].value,
                  color: channels[i].color,
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _SignalChannelRow extends StatelessWidget {
  final String label;
  final double value;
  final Color color;

  const _SignalChannelRow({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);
    final clamped = value.clamp(0.0, 1.0);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: InstrumentTheme.microLabel(
                    context,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                clamped.toStringAsFixed(2),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 3,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(
                  color: instrument.hairlineBorder.withValues(alpha: 0.4),
                ),
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: clamped,
                  child: ColoredBox(color: color),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SheetOptionRow extends StatelessWidget {
  final String label;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;
  final bool emitHaptic;

  const _SheetOptionRow({
    required this.label,
    this.subtitle,
    required this.selected,
    required this.onTap,
    this.emitHaptic = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);

    return InkWell(
      onTap: () {
        if (emitHaptic) {
          InstrumentHaptics.instance.pillTap();
        }
        onTap();
      },
      borderRadius: BorderRadius.circular(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 54),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w600,
                        color: selected
                            ? instrument.workingAura
                            : scheme.onSurface,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (selected) ...[
                const SizedBox(width: 12),
                Icon(
                  Icons.check_rounded,
                  size: 20,
                  color: instrument.workingAura,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Hairline extends StatelessWidget {
  const _Hairline();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 1,
      color: InstrumentTheme.of(context).hairlineBorder,
    );
  }
}
