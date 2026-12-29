import 'package:flutter/material.dart';
import 'package:workout_app/config/api_config.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';

/// Resolves a relative API media path or full URL into a fetchable public URL.
///
/// Exercise media routes are public edge-cached endpoints and do not require
/// an `Authorization` header or Firebase ID token.
String resolveExerciseMediaUrl(String pathOrUrl) {
  final trimmed = pathOrUrl.trim();
  if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
    return trimmed;
  }
  if (trimmed.startsWith('api/')) {
    return ApiConfig.buildFullUrl(trimmed);
  }
  if (trimmed.startsWith('/')) {
    final endpoint = ApiConfig.buildEndpoint(trimmed);
    return ApiConfig.buildFullUrl(endpoint);
  }
  return ApiConfig.buildFullUrl(trimmed);
}

/// Compact borderless exercise thumbnail decoded at `96x96` for fast lists.
class ExerciseMediaThumb extends StatelessWidget {
  final String? imageUrl;
  final double size;

  const ExerciseMediaThumb({
    super.key,
    required this.imageUrl,
    this.size = 44,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bgColor = isDark
        ? InstrumentPalette.obsidianSlotHigh
        : theme.colorScheme.surfaceContainerHigh;
    final iconColor = theme.colorScheme.onSurfaceVariant;
    final trimmed = imageUrl?.trim();

    Widget placeholder() => SizedBox(
      width: size,
      height: size,
      child: Center(
        child: Icon(
          Icons.fitness_center_rounded,
          size: size * 0.45,
          color: iconColor,
        ),
      ),
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: size,
        height: size,
        color: bgColor,
        child: (trimmed == null || trimmed.isEmpty)
            ? placeholder()
            : Image.network(
                resolveExerciseMediaUrl(trimmed),
                width: size,
                height: size,
                cacheWidth: 96,
                cacheHeight: 96,
                fit: BoxFit.cover,
                loadingBuilder: (context, child, loadingProgress) {
                  if (loadingProgress == null) return child;
                  return placeholder();
                },
                errorBuilder: (context, error, stackTrace) => placeholder(),
              ),
      ),
    );
  }
}

/// Unified exercise media viewer supporting static preview, opt-in GIF toggle,
/// `MediaQuery.disableAnimations`, and license attribution caption.
class ExerciseMediaViewer extends StatefulWidget {
  final String? imageUrl;
  final String? gifUrl;
  final String? attribution;
  final double height;

  const ExerciseMediaViewer({
    super.key,
    this.imageUrl,
    this.gifUrl,
    this.attribution,
    this.height = 220,
  });

  @override
  State<ExerciseMediaViewer> createState() => _ExerciseMediaViewerState();
}

class _ExerciseMediaViewerState extends State<ExerciseMediaViewer> {
  bool _showAnimation = false;
  bool _hasUserToggled = false;

  @override
  void didUpdateWidget(covariant ExerciseMediaViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl ||
        oldWidget.gifUrl != widget.gifUrl) {
      _showAnimation = false;
      _hasUserToggled = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    final image = widget.imageUrl?.trim();
    final gif = widget.gifUrl?.trim();
    final hasImage = image != null && image.isNotEmpty;
    final hasGif = gif != null && gif.isNotEmpty;
    final attribution = widget.attribution?.trim();

    final bool showGif =
        hasGif &&
        (_hasUserToggled
            ? _showAnimation
            : (_showAnimation || (!hasImage && !disableAnimations)));

    final String? activeUrl;
    if (showGif) {
      activeUrl = resolveExerciseMediaUrl(gif);
    } else if (hasImage) {
      activeUrl = resolveExerciseMediaUrl(image);
    } else {
      activeUrl = null;
    }

    final bgColor = isDark
        ? InstrumentPalette.obsidianSlotHigh
        : theme.colorScheme.surfaceContainerHigh;

    Widget buildFallback({bool isTapToPlayPlaceholder = false}) {
      return SizedBox(
        height: widget.height,
        width: double.infinity,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isTapToPlayPlaceholder
                      ? Icons.play_circle_outline_rounded
                      : Icons.fitness_center_rounded,
                  size: 36,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: 8),
                Text(
                  isTapToPlayPlaceholder
                      ? l10n.exerciseMediaShowAnimation
                      : l10n.exerciseMediaFailedLoad,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final toggleLabel = showGif
        ? l10n.exerciseMediaShowPreview
        : l10n.exerciseMediaShowAnimation;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Container(
            height: widget.height,
            width: double.infinity,
            color: bgColor,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (activeUrl != null)
                  Image.network(
                    activeUrl,
                    fit: BoxFit.cover,
                    height: widget.height,
                    width: double.infinity,
                    loadingBuilder: (context, child, loadingProgress) {
                      if (loadingProgress == null) return child;
                      return SizedBox(
                        height: widget.height,
                        child: Center(
                          child: CircularProgressIndicator(
                            value: loadingProgress.expectedTotalBytes != null
                                ? loadingProgress.cumulativeBytesLoaded /
                                      loadingProgress.expectedTotalBytes!
                                : null,
                          ),
                        ),
                      );
                    },
                    errorBuilder: (context, error, stackTrace) =>
                        buildFallback(),
                  )
                else
                  buildFallback(isTapToPlayPlaceholder: hasGif),
                if (hasGif)
                  Positioned(
                    top: 4,
                    left: 4,
                    right: 4,
                    child: Align(
                      alignment: Alignment.topRight,
                      child: Semantics(
                        button: true,
                        label: toggleLabel,
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            key: const Key('exercise_media_toggle'),
                            borderRadius: BorderRadius.circular(999),
                            onTap: () {
                              setState(() {
                                _hasUserToggled = true;
                                _showAnimation = !showGif;
                              });
                            },
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                minWidth: 48,
                                minHeight: 48,
                              ),
                              child: Center(
                                widthFactor: 1.0,
                                heightFactor: 1.0,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(
                                      0xFF0A0E14,
                                    ).withValues(alpha: 0.72),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        showGif
                                            ? Icons.image_outlined
                                            : Icons.play_arrow_rounded,
                                        size: 16,
                                        color: Colors.white,
                                      ),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          toggleLabel,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                                color: Colors.white,
                                                fontWeight: FontWeight.w600,
                                              ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (attribution != null && attribution.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            attribution,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}
