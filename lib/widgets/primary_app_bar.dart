import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/material.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/config/theme/responsive.dart';
import 'package:workout_app/config/theme/ui_dimensions.dart';
import 'package:workout_app/services/instrument_haptics.dart';
import 'package:workout_app/widgets/assistant_chat_host.dart';
import 'package:workout_app/widgets/instrument_surface.dart';

/// Shared detached circular glass orb (40x40 visual contour inside >=48x48 tap target).
class DetachedGlassOrb extends StatelessWidget {
  final Widget child;
  final Color? fillColor;
  final Color? borderColor;
  final double visualSize;
  final BackdropKey? backdropKey;
  final bool emitHapticOnTap;

  const DetachedGlassOrb({
    super.key,
    required this.child,
    this.fillColor,
    this.borderColor,
    this.visualSize = 40,
    this.backdropKey,
    this.emitHapticOnTap = false,
  });

  @override
  Widget build(BuildContext context) {
    final instrument = InstrumentTheme.of(context);
    final Widget orbChild =
        emitHapticOnTap && !_isDisabledOrbChild(child)
            ? _OrbHapticListener(child: child)
            : child;
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      child: Stack(
        alignment: Alignment.center,
        children: [
          IgnorePointer(
            child: InstrumentSurface(
              tier: GlassTier.chrome,
              isCircular: true,
              width: visualSize,
              height: visualSize,
              fillColor: fillColor,
              borderColor: borderColor,
              backdropKey: backdropKey,
              child: const SizedBox.expand(),
            ),
          ),
          IconTheme(
            data: IconThemeData(
              color: instrument.chromeForegroundColor,
              size: 20,
            ),
            child: orbChild,
          ),
        ],
      ),
    );
  }
}

bool _isDisabledOrbChild(Widget child) {
  if (child is IconButton) return child.onPressed == null;
  if (child is PopupMenuButton) return !child.enabled;
  if (child is SizedBox && child.child != null) {
    return _isDisabledOrbChild(child.child!);
  }
  if (child is Padding && child.child != null) {
    return _isDisabledOrbChild(child.child!);
  }
  if (child is Tooltip && child.child != null) {
    return _isDisabledOrbChild(child.child!);
  }
  if (child is Semantics && child.child != null) {
    return _isDisabledOrbChild(child.child!);
  }
  return false;
}

class _OrbHapticListener extends StatefulWidget {
  final Widget child;

  const _OrbHapticListener({required this.child});

  @override
  State<_OrbHapticListener> createState() => _OrbHapticListenerState();
}

class _OrbHapticListenerState extends State<_OrbHapticListener> {
  int? _activePointer;
  Offset? _downPosition;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        if (_activePointer != null) return;
        _activePointer = event.pointer;
        _downPosition = event.position;
      },
      onPointerUp: (event) {
        if (event.pointer != _activePointer) return;
        final down = _downPosition;
        _activePointer = null;
        _downPosition = null;
        if (down != null && (event.position - down).distance <= kTouchSlop) {
          InstrumentHaptics.instance.chromeOrbTap();
        }
      },
      onPointerCancel: (event) {
        if (event.pointer != _activePointer) return;
        _activePointer = null;
        _downPosition = null;
      },
      child: widget.child,
    );
  }
}

/// Shared floating translucent center capsule for header titles and AI triggers.
class FloatingTitleCapsule extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final Color? fillColor;
  final Color? borderColor;
  final BackdropKey? backdropKey;

  const FloatingTitleCapsule({
    super.key,
    required this.child,
    this.onTap,
    this.fillColor,
    this.borderColor,
    this.backdropKey,
  });

  @override
  Widget build(BuildContext context) {
    Widget capsule = InstrumentSurface(
      tier: GlassTier.chrome,
      borderRadius: BorderRadius.circular(999),
      constraints: const BoxConstraints(minHeight: 40),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      fillColor: fillColor,
      borderColor: borderColor,
      backdropKey: backdropKey,
      child: child,
    );

    if (onTap != null) {
      capsule = Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            InstrumentHaptics.instance.aiCapsuleTap();
            onTap!();
          },
          borderRadius: BorderRadius.circular(999),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Center(widthFactor: 1, child: capsule),
          ),
        ),
      );
    }

    return capsule;
  }
}

class PrimaryAppBar extends StatelessWidget implements PreferredSizeWidget {
  static const double _toolbarHeight = 64;

  final String? title;
  final Widget? titleWidget;
  final VoidCallback? onTitleTap;
  final List<Widget>? actions;
  final bool? showBack;
  final VoidCallback? onBack;
  final Widget? leading;
  final bool centerTitle;
  final Color? backgroundColor;
  final TextStyle? titleTextStyle;
  final double elevation;
  final PreferredSizeWidget? bottom;

  const PrimaryAppBar({
    super.key,
    this.title,
    this.titleWidget,
    this.onTitleTap,
    this.actions,
    this.showBack,
    this.onBack,
    this.leading,
    this.centerTitle = true,
    this.backgroundColor,
    this.titleTextStyle,
    this.elevation = 0,
    this.bottom,
  });

  const PrimaryAppBar.main({
    super.key,
    required String this.title,
    this.onTitleTap,
    this.actions,
    this.backgroundColor,
    this.bottom,
  })  : titleWidget = null,
        showBack = null,
        onBack = null,
        leading = null,
        centerTitle = true,
        titleTextStyle = null,
        elevation = 0;

  const PrimaryAppBar.detail({
    super.key,
    required String this.title,
    this.actions,
    this.onBack,
    this.leading,
    this.centerTitle = true,
    this.backgroundColor,
    this.titleTextStyle,
    this.elevation = 0,
    this.bottom,
  })  : titleWidget = null,
        onTitleTap = null,
        showBack = true;

  @override
  Size get preferredSize {
    final double bottomHeight = bottom?.preferredSize.height ?? 0;
    return Size.fromHeight(_toolbarHeight + bottomHeight);
  }

  @override
  Widget build(BuildContext context) {
    final dimensions = UiDimensions.of(context);
    final instrument = InstrumentTheme.of(context);
    final VoidCallback? effectiveOnTitleTap =
        onTitleTap ?? AssistantChatHost.of(context)?.openChat;
    final TextStyle effectiveTitleStyle = titleTextStyle ??
        Theme.of(context).textTheme.titleMedium?.copyWith(
              color: instrument.chromeForegroundColor,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
            ) ??
        TextStyle(
          color: instrument.chromeForegroundColor,
          fontSize: 16,
          fontWeight: FontWeight.w700,
        );

    final bool effectiveShowBack =
        showBack ?? (ModalRoute.of(context)?.canPop ?? false);

    Widget? resolvedLeading = leading;
    bool leadingHandlesHaptic = false;
    if (resolvedLeading == null && effectiveShowBack) {
      leadingHandlesHaptic = true;
      resolvedLeading = IconButton(
        icon: const Icon(Icons.arrow_back),
        color: instrument.chromeForegroundColor,
        onPressed: () {
          InstrumentHaptics.instance.chromeOrbTap();
          if (onBack != null) {
            onBack!();
          } else {
            Navigator.of(context).maybePop();
          }
        },
      );
    }

    if (resolvedLeading != null) {
      resolvedLeading = Padding(
        padding: const EdgeInsets.only(right: 4),
        child: DetachedGlassOrb(
          fillColor: backgroundColor,
          emitHapticOnTap: !leadingHandlesHaptic,
          child: resolvedLeading,
        ),
      );
    }

    Widget? resolvedTitle = titleWidget;
    if (resolvedTitle == null && title != null) {
      resolvedTitle = Text(
        title!,
        style: effectiveTitleStyle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }

    if (resolvedTitle != null) {
      resolvedTitle = FloatingTitleCapsule(
        onTap: effectiveOnTitleTap,
        fillColor: backgroundColor,
        child: resolvedTitle,
      );
    }

    final List<Widget> wrappedActions = actions != null
        ? actions!
            .map(
              (action) => Padding(
                padding: const EdgeInsets.only(left: 4),
                child: DetachedGlassOrb(
                  fillColor: backgroundColor,
                  emitHapticOnTap: true,
                  child: action,
                ),
              ),
            )
            .toList(growable: false)
        : const <Widget>[];

    return AppBar(
      automaticallyImplyLeading: false,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      toolbarHeight: _toolbarHeight,
      titleSpacing: 0,
      bottom: bottom,
      flexibleSpace: SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            dimensions.headerInset,
            8,
            dimensions.headerInset,
            8,
          ),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: kIsWeb
                  ? const BoxConstraints(
                      maxWidth: Breakpoints.maxContentWidthWide,
                    )
                  : const BoxConstraints(),
              child: SizedBox(
                height: dimensions.headerHeight,
                child: StableBackdropGroup(
                  child: CustomMultiChildLayout(
                    delegate: _HeaderLayoutDelegate(centerTitle: centerTitle),
                    children: [
                      if (resolvedLeading != null)
                        LayoutId(
                          id: _HeaderSlot.leading,
                          child: resolvedLeading,
                        ),
                      if (resolvedTitle != null)
                        LayoutId(
                          id: _HeaderSlot.title,
                          child: resolvedTitle,
                        ),
                      if (wrappedActions.isNotEmpty)
                        LayoutId(
                          id: _HeaderSlot.actions,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: wrappedActions,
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
    );
  }
}

enum _HeaderSlot { leading, title, actions }

class _HeaderLayoutDelegate extends MultiChildLayoutDelegate {
  final bool centerTitle;

  _HeaderLayoutDelegate({required this.centerTitle});

  @override
  void performLayout(Size size) {
    Size leading = Size.zero;
    Size actions = Size.zero;
    final sideConstraints = BoxConstraints.loose(
      Size(size.width / 2, size.height),
    );
    if (hasChild(_HeaderSlot.leading)) {
      leading = layoutChild(_HeaderSlot.leading, sideConstraints);
      positionChild(
        _HeaderSlot.leading,
        Offset(0, (size.height - leading.height) / 2),
      );
    }
    if (hasChild(_HeaderSlot.actions)) {
      actions = layoutChild(_HeaderSlot.actions, sideConstraints);
      positionChild(
        _HeaderSlot.actions,
        Offset(
          size.width - actions.width,
          (size.height - actions.height) / 2,
        ),
      );
    }
    if (hasChild(_HeaderSlot.title)) {
      final reserve = centerTitle
          ? (leading.width > actions.width ? leading.width : actions.width)
          : leading.width;
      final availableWidth = centerTitle
          ? (size.width - 2 * reserve - 8).clamp(0.0, size.width)
          : (size.width - leading.width - actions.width - 8).clamp(
              0.0,
              size.width,
            );
      final title = layoutChild(
        _HeaderSlot.title,
        BoxConstraints.loose(Size(availableWidth, size.height)),
      );
      positionChild(
        _HeaderSlot.title,
        Offset(
          centerTitle ? (size.width - title.width) / 2 : leading.width + 4,
          (size.height - title.height) / 2,
        ),
      );
    }
  }

  @override
  bool shouldRelayout(covariant _HeaderLayoutDelegate oldDelegate) =>
      oldDelegate.centerTitle != centerTitle;
}
