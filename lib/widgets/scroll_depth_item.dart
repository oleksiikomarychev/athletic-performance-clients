import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Applies a lightweight, GPU-friendly depth-recess and fade-out transform
/// as a scroll item approaches and passes behind a top chrome threshold.
///
/// Items fully below [zoneBottomY] paint directly without intermediate layers
/// or transforms, keeping normal list scrolling at zero extra cost.
class ScrollDepthItem extends SingleChildRenderObjectWidget {
  /// Scroll activity source (for example a [ScrollController] or [ScrollPosition])
  /// that triggers paint-only re-evaluation as items scroll into the top zone.
  final Listenable scrollListenable;

  /// Top edge (in viewport coordinates) where opacity reaches `0.0`.
  final ValueListenable<double> zoneTopY;

  /// Bottom edge (in viewport coordinates) where the depth fade begins.
  final ValueListenable<double> zoneBottomY;

  /// Disables the transform and opacity when `false`.
  final bool enabled;

  /// When `true`, omits 3D scale/tilt and retains only a gentle opacity fade.
  final bool disableAnimations;

  const ScrollDepthItem({
    super.key,
    required this.scrollListenable,
    required this.zoneTopY,
    required this.zoneBottomY,
    this.enabled = true,
    this.disableAnimations = false,
    required super.child,
  });

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderScrollDepthItem(
      scrollListenable: scrollListenable,
      zoneTopY: zoneTopY,
      zoneBottomY: zoneBottomY,
      enabled: enabled,
      disableAnimations: disableAnimations,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderScrollDepthItem renderObject,
  ) {
    renderObject
      ..scrollListenable = scrollListenable
      ..zoneTopY = zoneTopY
      ..zoneBottomY = zoneBottomY
      ..enabled = enabled
      ..disableAnimations = disableAnimations;
  }
}

class _RenderScrollDepthItem extends RenderProxyBox {
  _RenderScrollDepthItem({
    required Listenable scrollListenable,
    required ValueListenable<double> zoneTopY,
    required ValueListenable<double> zoneBottomY,
    required bool enabled,
    required bool disableAnimations,
  }) : _scrollListenable = scrollListenable,
       _zoneTopY = zoneTopY,
       _zoneBottomY = zoneBottomY,
       _enabled = enabled,
       _disableAnimations = disableAnimations;

  bool _wasInZone = false;
  final LayerHandle<TransformLayer> _transformLayer =
      LayerHandle<TransformLayer>();
  final LayerHandle<OpacityLayer> _opacityLayer = LayerHandle<OpacityLayer>();

  Listenable _scrollListenable;
  set scrollListenable(Listenable value) {
    if (identical(_scrollListenable, value)) return;
    if (attached) {
      _scrollListenable.removeListener(_onScrollChanged);
    }
    _scrollListenable = value;
    if (attached) {
      _scrollListenable.addListener(_onScrollChanged);
      markNeedsPaint();
    }
  }

  ValueListenable<double> _zoneTopY;
  set zoneTopY(ValueListenable<double> value) {
    if (identical(_zoneTopY, value)) return;
    if (attached) {
      _zoneTopY.removeListener(_onScrollChanged);
    }
    _zoneTopY = value;
    if (attached) {
      _zoneTopY.addListener(_onScrollChanged);
    }
    markNeedsPaint();
  }

  ValueListenable<double> _zoneBottomY;
  set zoneBottomY(ValueListenable<double> value) {
    if (identical(_zoneBottomY, value)) return;
    if (attached) {
      _zoneBottomY.removeListener(_onScrollChanged);
    }
    _zoneBottomY = value;
    if (attached) {
      _zoneBottomY.addListener(_onScrollChanged);
    }
    markNeedsPaint();
  }

  bool _enabled;
  set enabled(bool value) {
    if (_enabled == value) return;
    _enabled = value;
    markNeedsPaint();
  }

  bool _disableAnimations;
  set disableAnimations(bool value) {
    if (_disableAnimations == value) return;
    _disableAnimations = value;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _scrollListenable.addListener(_onScrollChanged);
    _zoneTopY.addListener(_onScrollChanged);
    _zoneBottomY.addListener(_onScrollChanged);
  }

  @override
  void detach() {
    _scrollListenable.removeListener(_onScrollChanged);
    _zoneTopY.removeListener(_onScrollChanged);
    _zoneBottomY.removeListener(_onScrollChanged);
    super.detach();
  }

  void _onScrollChanged() {
    if (!attached) return;
    if (!_enabled && !_wasInZone) return;
    markNeedsPaint();
  }

  void _clearCachedLayers() {
    _wasInZone = false;
    _transformLayer.layer = null;
    _opacityLayer.layer = null;
  }

  @override
  void dispose() {
    _transformLayer.layer = null;
    _opacityLayer.layer = null;
    super.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    if (!_enabled) {
      _clearCachedLayers();
      context.paintChild(child, offset);
      return;
    }

    final viewport = RenderAbstractViewport.maybeOf(this);
    if (viewport == null) {
      _clearCachedLayers();
      context.paintChild(child, offset);
      return;
    }

    final transformToViewport = getTransformTo(viewport);
    final itemTop = MatrixUtils.transformPoint(
      transformToViewport,
      Offset.zero,
    ).dy;

    final bottomY = _zoneBottomY.value;
    final topY = _zoneTopY.value;
    if (bottomY <= topY) {
      _clearCachedLayers();
      context.paintChild(child, offset);
      return;
    }

    // Track upper-body anchor so cards begin receding smoothly before clipping.
    final anchorY = itemTop + math.min(size.height * 0.42, 46.0);
    if (anchorY >= bottomY) {
      _clearCachedLayers();
      context.paintChild(child, offset);
      return;
    }

    final p = ((bottomY - anchorY) / (bottomY - topY)).clamp(0.0, 1.0);
    final opacity = (1.0 - math.pow(p, 1.15)).clamp(0.0, 1.0);
    if (opacity <= 0.004) {
      _clearCachedLayers();
      return;
    }

    _wasInZone = true;
    final alpha = (opacity * 255).round().clamp(0, 255);
    if (_disableAnimations) {
      _transformLayer.layer = null;
      _opacityLayer.layer = context.pushOpacity(
        offset,
        alpha,
        (opacityContext, childOffset) {
          opacityContext.paintChild(child, childOffset);
        },
        oldLayer: _opacityLayer.layer,
      );
      return;
    }

    final eased = Curves.easeInOut.transform(p);
    final scale = 1.0 - 0.11 * eased;
    // Negative rotateX with positive perspective entry [3,2] tilts the top edge
    // away from the viewer into the background, matching wheel-picker depth.
    final tiltX = -0.15 * eased;
    final shiftY = 6.0 * eased;

    final centerX = offset.dx + size.width * 0.5;
    final centerY = offset.dy + size.height * 0.5;
    final local = Matrix4.identity()
      ..setEntry(3, 2, 0.0012)
      ..translateByDouble(0.0, shiftY, 0.0, 1.0)
      ..scaleByDouble(scale, scale, 1.0, 1.0)
      ..rotateX(tiltX);
    final matrix = Matrix4.identity()
      ..translateByDouble(centerX, centerY, 0.0, 1.0)
      ..multiply(local)
      ..translateByDouble(-centerX, -centerY, 0.0, 1.0);

    _transformLayer.layer = context.pushTransform(
      needsCompositing,
      offset,
      matrix,
      (ctx, innerOffset) {
        _opacityLayer.layer = ctx.pushOpacity(
          innerOffset,
          alpha,
          (opacityContext, childOffset) {
            opacityContext.paintChild(child, childOffset);
          },
          oldLayer: _opacityLayer.layer,
        );
      },
      oldLayer: _transformLayer.layer,
    );
  }
}
