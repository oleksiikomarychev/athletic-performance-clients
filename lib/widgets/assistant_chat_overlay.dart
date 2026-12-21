import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workout_app/config/theme/instrument_motion.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/config/theme/responsive.dart';
import 'package:workout_app/providers/chat_provider.dart';
import 'package:workout_app/screens/chat_screen.dart';
import 'package:workout_app/services/instrument_haptics.dart';
import 'package:workout_app/widgets/instrument_surface.dart';

class AssistantChatOverlay extends StatefulWidget {
  const AssistantChatOverlay({
    super.key,
    required this.visible,
    required this.onClose,
    this.initialMessage,
    this.contextBuilder,
  });

  final bool visible;
  final VoidCallback onClose;
  final String? initialMessage;
  final Future<Map<String, dynamic>?> Function()? contextBuilder;

  @override
  State<AssistantChatOverlay> createState() => _AssistantChatOverlayState();
}

class _AssistantChatOverlayState extends State<AssistantChatOverlay>
    with SingleTickerProviderStateMixin {
  static const double _kDismissProgressThreshold = 0.72;
  static const double _kDismissVelocityThreshold = -1.2;

  late final AnimationController _controller;
  bool _seeded = false;
  bool _isDismissingFromDrag = false;
  bool _crossedDismissThreshold = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController.unbounded(
      vsync: this,
      value: widget.visible ? 1.0 : 0.0,
    )..addStatusListener(_handleAnimationStatus);
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_handleAnimationStatus);
    _controller.dispose();
    super.dispose();
  }

  void _handleAnimationStatus(AnimationStatus status) {
    if ((status == AnimationStatus.completed ||
            status == AnimationStatus.dismissed) &&
        !widget.visible &&
        _controller.value <= 0.001) {
      _controller.value = 0.0;
      if (mounted) {
        setState(() {});
      }
    }
  }

  void _animateWithSpring(double target, {double? velocity}) {
    final simulation = InstrumentMotion.simulation(
      spring: InstrumentMotion.sheet,
      from: _controller.value,
      to: target,
      velocity: velocity ?? _controller.velocity,
    );
    _controller.animateWith(simulation);
  }

  @override
  void didUpdateWidget(covariant AssistantChatOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.visible && widget.visible) {
      _isDismissingFromDrag = false;
      _crossedDismissThreshold = false;
      _trySeedChat();
      if (MediaQuery.disableAnimationsOf(context)) {
        _controller.value = 1.0;
      } else {
        _animateWithSpring(1.0);
      }
    } else if (oldWidget.visible && !widget.visible) {
      _seeded = false;
      if (MediaQuery.disableAnimationsOf(context)) {
        _isDismissingFromDrag = false;
        _controller.value = 0.0;
      } else if (_isDismissingFromDrag) {
        _isDismissingFromDrag = false;
      } else {
        _animateWithSpring(0.0);
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.visible && !_seeded) {
      _trySeedChat();
    }
  }

  Future<void> _trySeedChat() async {
    if (_seeded || !mounted) return;
    _seeded = true;

    final contextPayload = widget.contextBuilder != null
        ? await widget.contextBuilder!()
        : null;

    await Future.microtask(() {
      if (!mounted) return;
      final container = ProviderScope.containerOf(context, listen: false);
      final controller = container.read(chatControllerProvider.notifier);

      if (contextPayload != null) {
        controller.sendContext(contextPayload);
      }

      final message = widget.initialMessage?.trim();
      if (message != null && message.isNotEmpty) {
        controller.sendMessage(message);
      }
    });
  }

  void _handleDragUpdate(double delta, double dismissExtent) {
    if (!widget.visible || dismissExtent <= 0) return;
    _isDismissingFromDrag = false;
    final nextValue = (_controller.value - delta / dismissExtent).clamp(
      0.0,
      1.05,
    );
    final isPastDismiss = nextValue < _kDismissProgressThreshold;
    if (isPastDismiss != _crossedDismissThreshold) {
      _crossedDismissThreshold = isPastDismiss;
      InstrumentHaptics.instance.chatThresholdCrossed();
    }
    _controller.value = nextValue;
  }

  void _handleDragEnd(DragEndDetails details, double dismissExtent) {
    if (!widget.visible || dismissExtent <= 0) return;
    _crossedDismissThreshold = false;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final normalizedVelocity = -(details.primaryVelocity ?? 0.0) / dismissExtent;
    final shouldDismiss =
        _controller.value < _kDismissProgressThreshold ||
        normalizedVelocity < _kDismissVelocityThreshold;

    if (shouldDismiss) {
      if (disableAnimations) {
        _controller.value = 0.0;
      } else {
        _isDismissingFromDrag = true;
        _animateWithSpring(0.0, velocity: normalizedVelocity);
      }
      widget.onClose();
    } else {
      InstrumentHaptics.instance.chatRebound();
      if (disableAnimations) {
        _controller.value = 1.0;
      } else {
        _animateWithSpring(1.0, velocity: normalizedVelocity);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.visible &&
        _controller.value <= 0.001 &&
        !_controller.isAnimating) {
      return const SizedBox.shrink();
    }

    final isWide = Responsive.isWide(context);
    final screenSize = MediaQuery.sizeOf(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final dismissExtent = isWide
        ? 460.0
        : math.max(200.0, math.min(screenSize.height * 0.45, 360.0));
    final instrument = InstrumentTheme.of(context);
    final baseScrimAlpha = isWide ? 0.28 : 0.34;

    final dragHandle = GestureDetector(
      key: const ValueKey('assistant_chat_drag_handle'),
      behavior: HitTestBehavior.opaque,
      onVerticalDragUpdate: isWide
          ? null
          : (details) => _handleDragUpdate(details.delta.dy, dismissExtent),
      onVerticalDragEnd: isWide
          ? null
          : (details) => _handleDragEnd(details, dismissExtent),
      onHorizontalDragUpdate: isWide
          ? (details) => _handleDragUpdate(details.delta.dx, dismissExtent)
          : null,
      onHorizontalDragEnd: isWide
          ? (details) => _handleDragEnd(details, dismissExtent)
          : null,
      child: SizedBox(
        height: 48,
        width: double.infinity,
        child: Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: instrument.chromeMutedForegroundColor.withValues(
                alpha: 0.45,
              ),
              borderRadius: BorderRadius.circular(999),
            ),
            child: const SizedBox(width: 36, height: 4),
          ),
        ),
      ),
    );

    final panelContent = RepaintBoundary(
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
            dragHandle,
            const Expanded(
              child: ChatScreen(
                embedded: true,
                transparentBackground: true,
              ),
            ),
          ],
        ),
      ),
    );

    return Positioned.fill(
      child: IgnorePointer(
        ignoring: !widget.visible,
        child: AnimatedBuilder(
          animation: _controller,
          child: panelContent,
          builder: (context, child) {
            final progress = _controller.value;
            final clampedProgress = progress.clamp(0.0, 1.0);
            final scrimColor = Colors.black.withValues(
              alpha: baseScrimAlpha * clampedProgress,
            );

            final scrim = GestureDetector(
              key: const ValueKey('assistant_chat_scrim'),
              behavior: HitTestBehavior.translucent,
              onTap: widget.onClose,
              child: ColoredBox(color: scrimColor),
            );

            final translationOffset = isWide
                ? Offset((1.0 - progress) * dismissExtent, 0.0)
                : Offset(0.0, (1.0 - progress) * dismissExtent);
            final scale = (0.96 + 0.04 * progress).clamp(0.92, 1.02);

            return Stack(
              children: [
                Positioned.fill(child: scrim),
                SafeArea(
                  child: Align(
                    alignment: isWide
                        ? Alignment.centerRight
                        : Alignment.center,
                    child: ConstrainedBox(
                      constraints: isWide
                          ? const BoxConstraints(maxWidth: 460)
                          : const BoxConstraints(),
                      child: Padding(
                        padding: isWide
                            ? const EdgeInsets.fromLTRB(12, 12, 16, 12)
                            : const EdgeInsets.fromLTRB(12, 8, 12, 12),
                        child: Opacity(
                          opacity: clampedProgress,
                          child: Transform.translate(
                            offset: translationOffset,
                            child: Transform.scale(
                              scale: scale,
                              child: InstrumentSurface(
                                tier: GlassTier.modal,
                                accentColor: instrument.workingAura,
                                borderRadius: BorderRadius.circular(24),
                                enableBlur:
                                    clampedProgress >= 0.99 &&
                                    !disableAnimations,
                                child: child!,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
