import 'package:flutter/material.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/widgets/instrument_surface.dart';

/// Compact single-contour status pill shown when a screen falls back to a
/// cached offline snapshot after a failed network revalidation.
///
/// Adheres to the Adaptive Training Instrument architecture:
/// - Single-contour [InstrumentSurface] (`Max Border Depth = 1`, zero nested borders)
/// - Tabular numerals for snapshot timestamps ([InstrumentTheme.tabular])
/// - `>= 48×48dp` retry target when [onRetry] is provided
/// - Respects [MediaQuery.disableAnimationsOf]
class OfflineSnapshotPill extends StatelessWidget {
  final DateTime? savedAt;
  final VoidCallback? onRetry;
  final bool busy;
  final EdgeInsetsGeometry? margin;

  const OfflineSnapshotPill({
    super.key,
    this.savedAt,
    this.onRetry,
    this.busy = false,
    this.margin,
  });

  static String formatSavedAt(DateTime savedAt, {DateTime? now}) {
    final local = savedAt.toLocal();
    final ref = (now ?? DateTime.now()).toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    final sameDay =
        local.year == ref.year &&
        local.month == ref.month &&
        local.day == ref.day;
    if (sameDay) return '$hh:$mm';
    final dd = local.day.toString().padLeft(2, '0');
    final mo = local.month.toString().padLeft(2, '0');
    return '$dd.$mo $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final accent = instrument.moderateEffortColor;

    final label = savedAt != null
        ? l10n.offlineSnapshotLabel(formatSavedAt(savedAt!))
        : l10n.offlineSnapshotNoTime;

    final textStyle = InstrumentTheme.tabular(
      (theme.textTheme.labelMedium ?? const TextStyle(fontSize: 12)).copyWith(
        color: scheme.onSurface.withValues(alpha: 0.90),
        fontWeight: FontWeight.w600,
      ),
    );

    final pill = InstrumentSurface(
      tier: GlassTier.card,
      borderRadius: const BorderRadius.all(Radius.circular(999)),
      accentColor: accent,
      enableBlur: false,
      enableTilt: false,
      padding: EdgeInsets.only(
        left: 14,
        right: onRetry != null ? 4 : 14,
        top: onRetry != null ? 0 : 8,
        bottom: onRetry != null ? 0 : 8,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.cloud_off_rounded,
            size: 16,
            color: accent,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: onRetry != null ? 10 : 0),
              child: Text(
                label,
                style: textStyle,
                softWrap: true,
              ),
            ),
          ),
          if (onRetry != null) ...[
            const SizedBox(width: 4),
            IconButton(
              onPressed: busy ? null : onRetry,
              tooltip: l10n.offlineSnapshotRetryTooltip,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              padding: const EdgeInsets.all(12),
              visualDensity: VisualDensity.standard,
              style: IconButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.padded,
                minimumSize: const Size(48, 48),
                disabledForegroundColor: accent,
              ),
              color: accent,
              icon: busy
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: accent,
                        value: disableAnimations ? 0.72 : null,
                      ),
                    )
                  : const Icon(Icons.refresh_rounded, size: 20),
            ),
          ],
        ],
      ),
    );

    if (margin != null) {
      return Padding(padding: margin!, child: pill);
    }
    return pill;
  }
}
