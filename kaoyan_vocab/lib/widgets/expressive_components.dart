import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../theme/expressive_theme.dart';
import 'ui_inspector.dart';

/// Runs a real damped-harmonic-oscillator SpringSimulation matching Jetpack Compose's
/// `spring(dampingRatio, stiffness)` while preserving current velocity for interruptible motion.
TickerFuture _runSpring(
  AnimationController controller,
  double target, {
  required double dampingRatio,
  required double stiffness,
  double distanceTolerance = 0.001,
  double velocityTolerance = 0.001,
}) {
  final desc = SpringDescription.withDampingRatio(
    mass: 1.0,
    stiffness: stiffness,
    ratio: dampingRatio,
  );
  final sim = SpringSimulation(
    desc,
    controller.value,
    target,
    controller.velocity,
    tolerance: Tolerance(
      distance: distanceTolerance,
      velocity: velocityTolerance,
    ),
  );
  return controller.animateWith(sim);
}

/// Custom geometric tech-minimalist brand mark matching assets/app_icon.svg.
class KaoyanLogoMark extends StatelessWidget {
  const KaoyanLogoMark({super.key, this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return UiInspectTag(
      page: '导航框架',
      label: '品牌 Logo 图标',
      symbol: 'KaoyanLogoMark',
      file: 'lib/widgets/expressive_components.dart',
      line: 39,
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _KaoyanLogoPainter(isDark: isDark)),
      ),
    );
  }
}

class _KaoyanLogoPainter extends CustomPainter {
  const _KaoyanLogoPainter({required this.isDark});

  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 108.0;
    Offset p(double x, double y) => Offset(x * s, y * s);

    final bgRect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(size.width * 0.28),
    );
    canvas.drawRRect(
      bgRect,
      Paint()
        ..color = isDark ? const Color(0xFF152533) : const Color(0xFFEAF3FB),
    );

    final spine = Path()
      ..moveTo(p(30, 30).dx, p(30, 30).dy)
      ..lineTo(p(43, 23).dx, p(43, 23).dy)
      ..lineTo(p(43, 85).dx, p(43, 85).dy)
      ..lineTo(p(30, 78).dx, p(30, 78).dy)
      ..close();
    canvas.drawPath(
      spine,
      Paint()
        ..color = isDark ? const Color(0xFF63B8EE) : const Color(0xFF006494),
    );

    final bot = Path()
      ..moveTo(p(43, 54).dx, p(43, 54).dy)
      ..lineTo(p(57, 54).dx, p(57, 54).dy)
      ..lineTo(p(81, 82).dx, p(81, 82).dy)
      ..lineTo(p(64, 82).dx, p(64, 82).dy)
      ..close();
    canvas.drawPath(
      bot,
      Paint()
        ..color = isDark ? const Color(0xFF4CD6B8) : const Color(0xFF008970),
    );

    final fold = Path()
      ..moveTo(p(43, 54).dx, p(43, 54).dy)
      ..lineTo(p(57, 54).dx, p(57, 54).dy)
      ..lineTo(p(63, 61).dx, p(63, 61).dy)
      ..lineTo(p(49, 61).dx, p(49, 61).dy)
      ..close();
    canvas.drawPath(fold, Paint()..color = const Color(0x4400382D));

    final top = Path()
      ..moveTo(p(64, 26).dx, p(64, 26).dy)
      ..lineTo(p(81, 26).dx, p(81, 26).dy)
      ..lineTo(p(57, 54).dx, p(57, 54).dy)
      ..lineTo(p(43, 54).dx, p(43, 54).dy)
      ..close();
    canvas.drawPath(
      top,
      Paint()
        ..color = isDark ? const Color(0xFF9BE0FF) : const Color(0xFF29B6F6),
    );

    final diamond = Path()
      ..moveTo(p(75, 54).dx, p(75, 54).dy)
      ..lineTo(p(81, 48).dx, p(81, 48).dy)
      ..lineTo(p(87, 54).dx, p(87, 54).dy)
      ..lineTo(p(81, 60).dx, p(81, 60).dy)
      ..close();
    canvas.drawPath(
      diamond,
      Paint()
        ..color = (isDark ? const Color(0xFF8FCEFF) : const Color(0xFF006494))
            .withValues(alpha: 0.25),
    );
  }

  @override
  bool shouldRepaint(covariant _KaoyanLogoPainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}

/// Borderless M3 Expressive tonal card with clipped ink ripple and spring press scale.
class ExpressiveCard extends StatefulWidget {
  const ExpressiveCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.color,
    this.borderRadius = ExpressiveRadii.lg,
    this.onTap,
    this.onLongPress,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final double borderRadius;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  State<ExpressiveCard> createState() => _ExpressiveCardState();
}

class _ExpressiveCardState extends State<ExpressiveCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _scaleCtrl;

  bool get _interactive => widget.onTap != null || widget.onLongPress != null;

  @override
  void initState() {
    super.initState();
    _scaleCtrl = AnimationController.unbounded(vsync: this, value: 1.0);
  }

  @override
  void dispose() {
    _scaleCtrl.dispose();
    super.dispose();
  }

  void _setPressed(bool pressed) {
    if (!_interactive) return;
    _runSpring(
      _scaleCtrl,
      pressed ? 0.985 : 1.0,
      dampingRatio: 0.72,
      stiffness: 560,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(widget.borderRadius),
    );

    final card = Material(
      color: widget.color ?? scheme.surfaceContainerLow,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: _interactive
          ? InkWell(
              customBorder: shape,
              onTap: widget.onTap,
              onLongPress: widget.onLongPress,
              onHighlightChanged: _setPressed,
              child: Padding(padding: widget.padding, child: widget.child),
            )
          : Padding(padding: widget.padding, child: widget.child),
    );

    if (!_interactive) return card;

    return AnimatedBuilder(
      animation: _scaleCtrl,
      builder: (context, child) =>
          Transform.scale(scale: _scaleCtrl.value, child: child),
      child: card,
    );
  }
}

/// 1:1 port of Jetpack Compose Material 3 Switch (ZeroInterruptClicker LabSwitchRow):
/// - Exact 52x32 capsule track (2dp outline when off, solid primary when on).
/// - Real spring physics (dampingRatio = 0.72, stiffness = 520) for thumb travel &
///   M3 tactile diameter morph: 16dp (off) -> 24dp (on) -> 28dp (pressed).
/// - Unclipped 44dp circular state-layer & expanding circular water ripple centered
///   dynamically on the thumb so the ripple rings smoothly around the capsule.
class ExpressiveSwitch extends StatefulWidget {
  const ExpressiveSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool enabled;

  @override
  State<ExpressiveSwitch> createState() => _ExpressiveSwitchState();
}

class _ExpressiveSwitchState extends State<ExpressiveSwitch>
    with TickerProviderStateMixin {
  late final AnimationController _posCtrl;
  late final AnimationController _thumbSizeCtrl;
  late final AnimationController _rippleCtrl;
  bool _pressed = false;
  bool _hovered = false;

  double _targetThumbDiameter() {
    if (_pressed) return 28.0;
    return widget.value ? 24.0 : 16.0;
  }

  @override
  void initState() {
    super.initState();
    _posCtrl = AnimationController.unbounded(
      vsync: this,
      value: widget.value ? 1.0 : 0.0,
    );
    _thumbSizeCtrl = AnimationController.unbounded(
      vsync: this,
      value: _targetThumbDiameter(),
    );
    _rippleCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    );
  }

  @override
  void didUpdateWidget(covariant ExpressiveSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      _runSpring(
        _posCtrl,
        widget.value ? 1.0 : 0.0,
        dampingRatio: 0.72,
        stiffness: 520,
      );
      _runSpring(
        _thumbSizeCtrl,
        _targetThumbDiameter(),
        dampingRatio: 0.72,
        stiffness: 560,
        distanceTolerance: 0.05,
        velocityTolerance: 0.05,
      );
    }
  }

  @override
  void dispose() {
    _posCtrl.dispose();
    _thumbSizeCtrl.dispose();
    _rippleCtrl.dispose();
    super.dispose();
  }

  void _setPressed(bool next) {
    if (_pressed == next) return;
    setState(() => _pressed = next);
    _runSpring(
      _thumbSizeCtrl,
      _targetThumbDiameter(),
      dampingRatio: 0.72,
      stiffness: 560,
      distanceTolerance: 0.05,
      velocityTolerance: 0.05,
    );
  }

  void _triggerToggle() {
    if (!widget.enabled || widget.onChanged == null) return;
    HapticFeedback.selectionClick();
    _rippleCtrl.forward(from: 0.0);
    widget.onChanged!(!widget.value);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const trackW = 52.0;
    const trackH = 32.0;
    const haloDiameter = 44.0;
    const padX = 6.0;
    const padY = 6.0;
    const boxW = trackW + padX * 2;
    const boxH = trackH + padY * 2;

    return UiInspectTag(
      page: '共享组件',
      label: '弹簧胶囊开关',
      symbol: 'ExpressiveSwitch',
      file: 'lib/widgets/expressive_components.dart',
      line: 228,
      child: MouseRegion(
        cursor: widget.enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) {
          if (!widget.enabled) return;
          _setPressed(true);
          _rippleCtrl.forward(from: 0.0);
        },
        onTapUp: (_) => _setPressed(false),
        onTapCancel: () => _setPressed(false),
        onTap: _triggerToggle,
        child: SizedBox(
          width: boxW,
          height: boxH,
          child: AnimatedBuilder(
            animation: Listenable.merge([_posCtrl, _thumbSizeCtrl, _rippleCtrl]),
            builder: (context, _) {
              final rawT = _posCtrl.value;
              final colorT = rawT.clamp(0.0, 1.0);
              final trackColor = Color.lerp(
                scheme.surfaceContainerHighest,
                scheme.primary,
                colorT,
              )!;
              final borderColor = Color.lerp(
                scheme.outline,
                Colors.transparent,
                colorT,
              )!;
              final thumbColor = Color.lerp(
                scheme.outline,
                scheme.onPrimary,
                colorT,
              )!;

              final thumbD = _thumbSizeCtrl.value.clamp(12.0, 30.0);
              final thumbCx = padX + 16.0 + 20.0 * rawT.clamp(-0.08, 1.08);
              const thumbCy = padY + trackH / 2;

              final rt = _rippleCtrl.value;
              final rippleActive = _rippleCtrl.isAnimating || _pressed;
              final rippleRadius = _pressed
                  ? (haloDiameter / 2) *
                      (0.68 + 0.32 * Curves.easeOutCubic.transform(rt.clamp(0.0, 1.0)))
                  : (haloDiameter / 2) *
                      (0.45 + 0.55 * Curves.easeOutCubic.transform(rt));
              final rippleAlpha = _pressed
                  ? 0.16
                  : (1.0 - Curves.easeOut.transform(rt)) * 0.22;
              final rippleColor =
                  widget.value ? scheme.primary : scheme.onSurface;

              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: padX,
                    top: padY,
                    width: trackW,
                    height: trackH,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: widget.enabled
                            ? trackColor
                            : trackColor.withValues(alpha: 0.38),
                        borderRadius: BorderRadius.circular(trackH / 2),
                        border: colorT < 0.99
                            ? Border.all(
                                color: widget.enabled
                                    ? borderColor
                                    : borderColor.withValues(alpha: 0.38),
                                width: 2.0 * (1.0 - colorT),
                              )
                            : null,
                      ),
                    ),
                  ),
                  if (_hovered && !rippleActive && widget.enabled)
                    Positioned(
                      left: thumbCx - haloDiameter / 2,
                      top: thumbCy - haloDiameter / 2,
                      width: haloDiameter,
                      height: haloDiameter,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: rippleColor.withValues(alpha: 0.08),
                          ),
                        ),
                      ),
                    ),
                  if (rippleActive && rippleAlpha > 0.005)
                    Positioned(
                      left: thumbCx - rippleRadius,
                      top: thumbCy - rippleRadius,
                      width: rippleRadius * 2,
                      height: rippleRadius * 2,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: rippleColor.withValues(alpha: rippleAlpha),
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    left: thumbCx - thumbD / 2,
                    top: thumbCy - thumbD / 2,
                    width: thumbD,
                    height: thumbD,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: widget.enabled
                            ? thumbColor
                            : thumbColor.withValues(alpha: 0.5),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ),
    );
  }
}

/// Clean switch setting row matching ZeroInterruptClicker's LabSwitchRow.
class ExpressiveSwitchRow extends StatelessWidget {
  const ExpressiveSwitchRow({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return UiInspectTag(
      page: '共享组件',
      label: '开关设置行 ($title)',
      symbol: 'ExpressiveSwitchRow($title)',
      file: 'lib/widgets/expressive_components.dart',
      line: 471,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.selectionClick();
                  onChanged(!value);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    title,
                    style: textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurface,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            ExpressiveSwitch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}

/// Expressive M3 accordion expand/collapse container with staggered fade + vertical settle.
class ExpressiveAccordionReveal extends StatefulWidget {
  const ExpressiveAccordionReveal({
    super.key,
    required this.expanded,
    required this.child,
    this.expandDuration = const Duration(milliseconds: 320),
    this.collapseDuration = const Duration(milliseconds: 200),
  });

  final bool expanded;
  final Widget child;
  final Duration expandDuration;
  final Duration collapseDuration;

  @override
  State<ExpressiveAccordionReveal> createState() =>
      _ExpressiveAccordionRevealState();
}

class _ExpressiveAccordionRevealState extends State<ExpressiveAccordionReveal>
    with SingleTickerProviderStateMixin {
  static const Curve _expandCurve = Cubic(0.18, 0.88, 0.24, 1.0);
  static const Curve _collapseCurve = Curves.easeInCubic;

  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: widget.expandDuration,
      reverseDuration: widget.collapseDuration,
      value: widget.expanded ? 1.0 : 0.0,
    );
  }

  @override
  void didUpdateWidget(covariant ExpressiveAccordionReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expandDuration != widget.expandDuration) {
      _ctrl.duration = widget.expandDuration;
    }
    if (oldWidget.collapseDuration != widget.collapseDuration) {
      _ctrl.reverseDuration = widget.collapseDuration;
    }
    if (oldWidget.expanded != widget.expanded) {
      if (widget.expanded) {
        _ctrl.forward();
      } else {
        _ctrl.reverse();
      }
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, child) {
        if (_ctrl.value <= 0.001 && !widget.expanded) {
          return const SizedBox.shrink();
        }
        final isClosing = _ctrl.status == AnimationStatus.reverse;
        final t = _ctrl.value;
        final sizeT = (isClosing
                ? _collapseCurve.transform(t)
                : _expandCurve.transform(t))
            .clamp(0.0, 1.0);
        // Staggered content opacity: fades in after height opens, fades out before closing finishes.
        final fadeT = isClosing
            ? ((t - 0.15) / 0.85).clamp(0.0, 1.0)
            : ((t - 0.12) / 0.78).clamp(0.0, 1.0);
        final smoothFade = Curves.easeOutCubic.transform(fadeT);
        final slideY = (1.0 - smoothFade) * -8.0;

        return ClipRect(
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: sizeT,
            child: Opacity(
              opacity: smoothFade,
              child: Transform.translate(
                offset: Offset(0, slideY),
                child: child,
              ),
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// 1:1 port of ZeroInterruptClicker's ExpressiveSlider (ExpressiveComponents.kt):
/// - 14dp tall split capsule track with 8dp gap on both sides of the thumb.
/// - Trailing 2.2dp M3 stop dot inside the right inactive end cap.
/// - Tall vertical capsule thumb: 4x26dp idle -> real spring(0.72, 480) to 6x32dp while dragging.
/// - Floating dark pill tooltip (inverseSurface / onInverseSurface) with 90ms fade+scale (0.8->1.0).
class ExpressiveSlider extends StatefulWidget {
  const ExpressiveSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
    this.floatingLabelBuilder,
    this.enabled = true,
  });

  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;
  final int? divisions;
  final String Function(double value)? floatingLabelBuilder;
  final bool enabled;

  @override
  State<ExpressiveSlider> createState() => _ExpressiveSliderState();
}

class _ExpressiveSliderState extends State<ExpressiveSlider>
    with TickerProviderStateMixin {
  late final AnimationController _thumbInteractCtrl;
  late final AnimationController _tooltipAnimCtrl;
  final LayerLink _layerLink = LayerLink();
  OverlayEntry? _tooltipEntry;
  double _lastWidth = 0;

  double get _fraction {
    final span = widget.max - widget.min;
    if (span <= 0) return 0.0;
    return ((widget.value - widget.min) / span).clamp(0.0, 1.0);
  }

  @override
  void initState() {
    super.initState();
    _thumbInteractCtrl = AnimationController.unbounded(
      vsync: this,
      value: 0.0,
    );
    _tooltipAnimCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 90),
      reverseDuration: const Duration(milliseconds: 90),
      value: 0.0,
    )..addStatusListener((status) {
        if (status == AnimationStatus.dismissed) {
          _tooltipEntry?.remove();
          _tooltipEntry = null;
        }
      });
  }

  double _snapValue(double rawFraction) {
    final clamped = rawFraction.clamp(0.0, 1.0);
    double next = widget.min + (widget.max - widget.min) * clamped;
    if (widget.divisions != null && widget.divisions! > 0) {
      final step = (widget.max - widget.min) / widget.divisions!;
      next = widget.min + ((next - widget.min) / step).round() * step;
    }
    return next.clamp(widget.min, widget.max);
  }

  void _updateFromLocalX(double dx, double width) {
    if (!widget.enabled || width <= 0) return;
    _lastWidth = width;
    final next = _snapValue(dx / width);
    if ((next - widget.value).abs() > 1e-6) {
      HapticFeedback.selectionClick();
      widget.onChanged(next);
    }
    _tooltipEntry?.markNeedsBuild();
  }

  void _setInteracting(bool active) {
    _runSpring(
      _thumbInteractCtrl,
      active ? 1.0 : 0.0,
      dampingRatio: 0.72,
      stiffness: 480,
    );
    if (active) {
      _showTooltip();
    } else {
      _hideTooltip();
    }
  }

  void _showTooltip() {
    if (widget.floatingLabelBuilder == null) return;
    if (_tooltipEntry == null) {
      final overlay = Overlay.of(context, rootOverlay: true);
      _tooltipEntry = OverlayEntry(
        builder: (ctx) {
          final scheme = Theme.of(ctx).colorScheme;
          final textTheme = Theme.of(ctx).textTheme;
          final x = _lastWidth * _fraction;
          final label = widget.floatingLabelBuilder!(widget.value);
          return Positioned(
            left: 0,
            top: 0,
            child: IgnorePointer(
              child: CompositedTransformFollower(
                link: _layerLink,
                showWhenUnlinked: false,
                offset: Offset(x, -40),
                child: FractionalTranslation(
                  translation: const Offset(-0.5, 0),
                  child: AnimatedBuilder(
                    animation: _tooltipAnimCtrl,
                    builder: (context, child) {
                      final t =
                          Curves.easeOutCubic.transform(_tooltipAnimCtrl.value);
                      return Opacity(
                        opacity: t.clamp(0.0, 1.0),
                        child: Transform.scale(
                          scale: 0.8 + 0.2 * t,
                          alignment: Alignment.bottomCenter,
                          child: child,
                        ),
                      );
                    },
                    child: Material(
                      color: scheme.inverseSurface,
                      shape: const StadiumBorder(),
                      elevation: 4,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        child: Text(
                          label,
                          style: textTheme.labelMedium?.copyWith(
                            color: scheme.onInverseSurface,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
      overlay.insert(_tooltipEntry!);
    }
    _tooltipAnimCtrl.forward();
  }

  void _hideTooltip() {
    if (_tooltipEntry != null) {
      _tooltipAnimCtrl.reverse();
    }
  }

  @override
  void didUpdateWidget(covariant ExpressiveSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_tooltipEntry != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _tooltipEntry?.markNeedsBuild();
      });
    }
  }

  @override
  void dispose() {
    _tooltipEntry?.remove();
    _tooltipEntry = null;
    _thumbInteractCtrl.dispose();
    _tooltipAnimCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final activeColor = widget.enabled
        ? scheme.primary
        : scheme.onSurface.withValues(alpha: 0.28);
    final inactiveColor = widget.enabled
        ? scheme.secondaryContainer
        : scheme.onSurface.withValues(alpha: 0.12);
    final stopDotColor = widget.enabled
        ? scheme.primary.withValues(alpha: 0.75)
        : scheme.onSurface.withValues(alpha: 0.22);

    return UiInspectTag(
      page: '共享组件',
      label: '粗轨道胶囊滑块',
      symbol: 'ExpressiveSlider',
      file: 'lib/widgets/expressive_components.dart',
      line: 524,
      child: CompositedTransformTarget(
      link: _layerLink,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          _lastWidth = w;
          final thumbX = (w * _fraction).clamp(0.0, w);

          return MouseRegion(
            cursor: widget.enabled
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragDown: (d) {
                if (!widget.enabled) return;
                _updateFromLocalX(d.localPosition.dx, w);
                _setInteracting(true);
              },
              onHorizontalDragUpdate: (d) {
                _updateFromLocalX(d.localPosition.dx, w);
              },
              onHorizontalDragEnd: (_) => _setInteracting(false),
              onHorizontalDragCancel: () => _setInteracting(false),
              onTapDown: (d) {
                if (!widget.enabled) return;
                _updateFromLocalX(d.localPosition.dx, w);
                _setInteracting(true);
              },
              onTapUp: (_) => _setInteracting(false),
              child: SizedBox(
                height: 36,
                width: double.infinity,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.centerLeft,
                  children: [
                    CustomPaint(
                      size: Size(w, 14),
                      painter: _ExpressiveSliderTrackPainter(
                        fraction: _fraction,
                        activeColor: activeColor,
                        inactiveColor: inactiveColor,
                        stopDotColor: stopDotColor,
                      ),
                    ),
                    Positioned(
                      left: thumbX - 8,
                      top: 0,
                      bottom: 0,
                      width: 16,
                      child: AnimatedBuilder(
                        animation: _thumbInteractCtrl,
                        builder: (context, _) {
                          final p = _thumbInteractCtrl.value;
                          final thumbW = (4.0 + 2.0 * p).clamp(3.0, 8.0);
                          final thumbH = (26.0 + 6.0 * p).clamp(22.0, 36.0);
                          return Center(
                            child: Container(
                              width: thumbW,
                              height: thumbH,
                              decoration: BoxDecoration(
                                color: activeColor,
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ),
    );
  }
}

class _ExpressiveSliderTrackPainter extends CustomPainter {
  const _ExpressiveSliderTrackPainter({
    required this.fraction,
    required this.activeColor,
    required this.inactiveColor,
    required this.stopDotColor,
  });

  final double fraction;
  final Color activeColor;
  final Color inactiveColor;
  final Color stopDotColor;

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height;
    final w = size.width;
    const gap = 8.0;
    final splitX = (w * fraction).clamp(0.0, w);
    final radius = Radius.circular(h / 2);

    final activeEnd = math.max(0.0, splitX - gap);
    if (activeEnd >= h * 0.65) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, activeEnd, h), radius),
        Paint()..color = activeColor,
      );
    }

    final inactiveStart = math.min(w, splitX + gap);
    final inactiveW = math.max(0.0, w - inactiveStart);
    if (inactiveW >= h * 0.65) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(inactiveStart, 0, inactiveW, h),
          radius,
        ),
        Paint()..color = inactiveColor,
      );
      if (inactiveW > h * 0.7) {
        canvas.drawCircle(
          Offset(w - h / 2, h / 2),
          2.2,
          Paint()..color = stopDotColor,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ExpressiveSliderTrackPainter oldDelegate) =>
      oldDelegate.fraction != fraction ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.inactiveColor != inactiveColor;
}

/// Complete SliderBlock matching ZeroInterruptClicker's TuningTab SliderBlock.
class ExpressiveSliderBlock extends StatelessWidget {
  const ExpressiveSliderBlock({
    super.key,
    required this.label,
    required this.valueBadge,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
    this.floatingLabelBuilder,
    this.trailingAction,
    this.enabled = true,
  });

  final String label;
  final String valueBadge;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;
  final int? divisions;
  final String Function(double value)? floatingLabelBuilder;
  final Widget? trailingAction;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return UiInspectTag(
      page: '共享组件',
      label: '滑块面板 ($label)',
      symbol: 'ExpressiveSliderBlock($label)',
      file: 'lib/widgets/expressive_components.dart',
      line: 857,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                label,
                style: textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
              const Spacer(),
              if (trailingAction != null) ...[
                trailingAction!,
                const SizedBox(width: 6),
              ],
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  valueBadge,
                  style: textTheme.labelMedium?.copyWith(
                    color: scheme.onSecondaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ExpressiveSlider(
            value: value,
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
            floatingLabelBuilder: floatingLabelBuilder ?? (_) => valueBadge,
            enabled: enabled,
          ),
        ],
      ),
    );
  }
}

class ExpressiveSegmentItem<T> {
  const ExpressiveSegmentItem({
    required this.value,
    required this.label,
    this.icon,
  });

  final T value;
  final String label;
  final IconData? icon;
}

/// 1:1 port of ZeroInterruptClicker's ExpressiveConnectedGroup (ExpressiveComponents.kt):
/// - 2dp spacing, 42dp (compact) / 44dp height.
/// - Real SpringSimulation: pressScale (1.0 -> 0.96, dampingRatio=0.72, stiffness=560)
///   and innerCorner (8dp -> 14dp pressed -> height/2 selected, dampingRatio=0.72, stiffness=440).
/// - Clean indication-free surface morph (matching Compose `indication = null`) + 180ms color lerp.
class ExpressiveConnectedGroup<T> extends StatelessWidget {
  const ExpressiveConnectedGroup({
    super.key,
    required this.items,
    required this.selectedValue,
    required this.onChanged,
    this.compact = false,
    this.height,
  });

  final List<ExpressiveSegmentItem<T>> items;
  final T selectedValue;
  final ValueChanged<T> onChanged;
  final bool compact;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final effectiveHeight = height ?? (compact ? 42.0 : 44.0);
    final isSlim = effectiveHeight <= 34.0;
    final groupDesc = items.map((e) => e.label).join('|');
    return UiInspectTag(
      page: '共享组件',
      label: '连体分段按钮组 ($groupDesc)',
      symbol: 'ExpressiveConnectedGroup($groupDesc)',
      file: 'lib/widgets/expressive_components.dart',
      line: 954,
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(width: 2),
            Expanded(
              child: _ExpressiveSegmentButton<T>(
                item: items[i],
                selected: items[i].value == selectedValue,
                isFirst: i == 0,
                isLast: i == items.length - 1,
                height: effectiveHeight,
                compactLayout: items.length >= 4 || isSlim,
                slim: isSlim,
                onTap: () {
                  HapticFeedback.selectionClick();
                  onChanged(items[i].value);
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ExpressiveSegmentButton<T> extends StatefulWidget {
  const _ExpressiveSegmentButton({
    required this.item,
    required this.selected,
    required this.isFirst,
    required this.isLast,
    required this.height,
    required this.compactLayout,
    this.slim = false,
    required this.onTap,
  });

  final ExpressiveSegmentItem<T> item;
  final bool selected;
  final bool isFirst;
  final bool isLast;
  final double height;
  final bool compactLayout;
  final bool slim;
  final VoidCallback onTap;

  @override
  State<_ExpressiveSegmentButton<T>> createState() =>
      _ExpressiveSegmentButtonState<T>();
}

class _ExpressiveSegmentButtonState<T>
    extends State<_ExpressiveSegmentButton<T>>
    with TickerProviderStateMixin {
  late final AnimationController _cornerCtrl;
  late final AnimationController _scaleCtrl;
  bool _pressed = false;

  double get _maxCorner => widget.height / 2;

  double _targetInnerRadius() {
    if (widget.selected) return _maxCorner;
    if (_pressed) return math.min(_maxCorner * 0.65, widget.slim ? 10.0 : 14.0);
    return widget.slim ? 6.0 : 8.0;
  }

  @override
  void initState() {
    super.initState();
    _cornerCtrl = AnimationController.unbounded(
      vsync: this,
      value: _targetInnerRadius(),
    );
    _scaleCtrl = AnimationController.unbounded(vsync: this, value: 1.0);
  }

  void _animateCorner() {
    _runSpring(
      _cornerCtrl,
      _targetInnerRadius(),
      dampingRatio: 0.72,
      stiffness: 440,
      distanceTolerance: 0.05,
      velocityTolerance: 0.05,
    );
  }

  void _setPressed(bool next) {
    if (_pressed == next) return;
    _pressed = next;
    _runSpring(
      _scaleCtrl,
      _pressed ? 0.96 : 1.0,
      dampingRatio: 0.72,
      stiffness: 560,
    );
    _animateCorner();
  }

  @override
  void didUpdateWidget(covariant _ExpressiveSegmentButton<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected ||
        oldWidget.height != widget.height) {
      _animateCorner();
    }
  }

  @override
  void dispose() {
    _cornerCtrl.dispose();
    _scaleCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bgColor =
        widget.selected ? scheme.primary : scheme.secondaryContainer;
    final fgColor =
        widget.selected ? scheme.onPrimary : scheme.onSecondaryContainer;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _setPressed(true),
        onTapUp: (_) => _setPressed(false),
        onTapCancel: () => _setPressed(false),
        onTap: widget.onTap,
        child: AnimatedBuilder(
          animation: Listenable.merge([_cornerCtrl, _scaleCtrl]),
          builder: (context, child) {
            final innerR = _cornerCtrl.value.clamp(0.0, _maxCorner);
            final leftR = widget.isFirst ? _maxCorner : innerR;
            final rightR = widget.isLast ? _maxCorner : innerR;

            return Transform.scale(
              scale: _scaleCtrl.value,
              child: TweenAnimationBuilder<Color?>(
                tween: ColorTween(end: bgColor),
                duration: const Duration(milliseconds: 180),
                builder: (context, animBg, _) {
                  return Container(
                    height: widget.height,
                    decoration: BoxDecoration(
                      color: animBg ?? bgColor,
                      borderRadius: BorderRadius.horizontal(
                        left: Radius.circular(leftR),
                        right: Radius.circular(rightR),
                      ),
                    ),
                    child: child,
                  );
                },
              ),
            );
          },
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: widget.compactLayout ? 4 : 8,
            ),
            child: Center(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.item.icon != null) ...[
                    Icon(widget.item.icon, size: 15, color: fgColor),
                    const SizedBox(width: 4),
                  ],
                  Flexible(
                    child: Text(
                      widget.item.label,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            fontSize: widget.compactLayout ? 12 : 12.5,
                            color: fgColor,
                            fontWeight: widget.selected
                                ? FontWeight.w600
                                : FontWeight.w500,
                          ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 1:1 port of ZeroInterruptClicker's ExpressiveFabMenu.kt + PresetAddSpeedDial:
/// - Exact M3FabMenuTokens:
///   * fastSpatialFloat = spring(dampingRatio = 0.6, stiffness = 800) [unclamped overshoot!]
///   * fastEffectsFloat = spring(dampingRatio = 1.0, stiffness = 3800)
///   * slowEffectsInt   = spring(dampingRatio = 1.0, stiffness = 800) [bottom-to-top stagger ruler]
/// - Each menu capsule owns its own width & alpha spring controllers; its outer StadiumBorder
///   physically stretches horizontally from the right edge via `_SpringWidthStretch` (matching
///   Compose `Row.layout { width = placeable.width * max(widthAnim, 0); place(width - placeable.width, 0) }`).
/// - Toggle FAB uses unbounded fastSpatialFloat spring: rotation overshoots past 45 deg cleanly,
///   while clamped value morphs size 58->48dp, corner 18->24dp, icon 26->22dp, primaryContainer->primary.
class ExpressiveFabMenuAction {
  const ExpressiveFabMenuAction({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
}

class ExpressiveFabMenu extends StatefulWidget {
  const ExpressiveFabMenu({
    super.key,
    required this.expanded,
    required this.onExpandedChanged,
    required this.actions,
  });

  final bool expanded;
  final ValueChanged<bool> onExpandedChanged;
  final List<ExpressiveFabMenuAction> actions;

  @override
  State<ExpressiveFabMenu> createState() => _ExpressiveFabMenuState();
}

class _ExpressiveFabMenuState extends State<ExpressiveFabMenu>
    with TickerProviderStateMixin {
  late final AnimationController _fabCtrl;
  late final AnimationController _staggerCtrl;

  @override
  void initState() {
    super.initState();
    _fabCtrl = AnimationController.unbounded(
      vsync: this,
      value: widget.expanded ? 1.0 : 0.0,
    );
    _staggerCtrl = AnimationController.unbounded(
      vsync: this,
      value: widget.expanded ? widget.actions.length.toDouble() : 0.0,
    );
  }

  @override
  void didUpdateWidget(covariant ExpressiveFabMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expanded != widget.expanded ||
        (widget.expanded && oldWidget.actions.length != widget.actions.length)) {
      _runSpring(
        _fabCtrl,
        widget.expanded ? 1.0 : 0.0,
        dampingRatio: 0.6,
        stiffness: 800,
      );
      _runSpring(
        _staggerCtrl,
        widget.expanded ? widget.actions.length.toDouble() : 0.0,
        dampingRatio: 1.0,
        stiffness: 800,
        distanceTolerance: 0.05,
        velocityTolerance: 0.05,
      );
    }
  }

  @override
  void dispose() {
    _fabCtrl.dispose();
    _staggerCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.actions.length;

    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          ignoring: !widget.expanded,
          child: AnimatedOpacity(
            opacity: widget.expanded ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => widget.onExpandedChanged(false),
              child: ColoredBox(color: Colors.black.withValues(alpha: 0.28)),
            ),
          ),
        ),
        Positioned(
          right: 16,
          bottom: 16,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              IgnorePointer(
                ignoring: !widget.expanded,
                child: AnimatedBuilder(
                  animation: _staggerCtrl,
                  builder: (context, _) {
                    final visibleCount = _staggerCtrl.value.round();
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (var i = 0; i < total; i++) ...[
                          _ExpressiveFabMenuItemWidget(
                            action: widget.actions[i],
                            visible: i >= total - visibleCount,
                            onSelected: () {
                              HapticFeedback.selectionClick();
                              widget.onExpandedChanged(false);
                              widget.actions[i].onTap();
                            },
                          ),
                          if (i < total - 1) const SizedBox(height: 4),
                        ],
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
              _buildToggleFab(context),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildToggleFab(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return AnimatedBuilder(
      animation: _fabCtrl,
      builder: (context, _) {
        final progress = _fabCtrl.value.clamp(0.0, 1.25);
        final clamped = _fabCtrl.value.clamp(0.0, 1.0);
        // Exact PresetAddSpeedDial tokens: 58dp (r=18) -> 48dp (r=24 circle)
        final size = 58.0 + (48.0 - 58.0) * clamped;
        final radius = 18.0 + (24.0 - 18.0) * clamped;
        final iconSize = 26.0 + (22.0 - 26.0) * clamped;
        final bg = Color.lerp(scheme.primaryContainer, scheme.primary, clamped)!;
        final fg =
            Color.lerp(scheme.onPrimaryContainer, scheme.onPrimary, clamped)!;

        return UiInspectTag(
          page: '共享组件',
          label: '右下角弹性加号按钮',
          symbol: 'ExpressiveFabMenu',
          file: 'lib/widgets/expressive_components.dart',
          line: 1187,
          layer: 20,
          child: SizedBox(
            width: 58,
            height: 58,
            child: Center(
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    HapticFeedback.lightImpact();
                    widget.onExpandedChanged(!widget.expanded);
                  },
                  child: Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(radius),
                    ),
                    child: Center(
                      child: Transform.rotate(
                        angle: progress * (math.pi / 4),
                        child: Icon(Icons.add_rounded, size: iconSize, color: fg),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ExpressiveFabMenuItemWidget extends StatefulWidget {
  const _ExpressiveFabMenuItemWidget({
    required this.action,
    required this.visible,
    required this.onSelected,
  });

  final ExpressiveFabMenuAction action;
  final bool visible;
  final VoidCallback onSelected;

  @override
  State<_ExpressiveFabMenuItemWidget> createState() =>
      _ExpressiveFabMenuItemWidgetState();
}

class _ExpressiveFabMenuItemWidgetState
    extends State<_ExpressiveFabMenuItemWidget>
    with TickerProviderStateMixin {
  late final AnimationController _widthCtrl;
  late final AnimationController _alphaCtrl;

  @override
  void initState() {
    super.initState();
    final initial = widget.visible ? 1.0 : 0.0;
    _widthCtrl = AnimationController.unbounded(vsync: this, value: initial);
    _alphaCtrl = AnimationController.unbounded(vsync: this, value: initial);
  }

  @override
  void didUpdateWidget(covariant _ExpressiveFabMenuItemWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible != widget.visible) {
      final target = widget.visible ? 1.0 : 0.0;
      _runSpring(
        _widthCtrl,
        target,
        dampingRatio: 0.6,
        stiffness: 800,
      );
      _runSpring(
        _alphaCtrl,
        target,
        dampingRatio: 1.0,
        stiffness: 3800,
      );
    }
  }

  @override
  void dispose() {
    _widthCtrl.dispose();
    _alphaCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return AnimatedBuilder(
      animation: Listenable.merge([_widthCtrl, _alphaCtrl]),
      builder: (context, child) {
        final alpha = _alphaCtrl.value.clamp(0.0, 1.0);
        final widthFactor = math.max(0.0, _widthCtrl.value);
        if (alpha <= 0.005) {
          return const SizedBox(height: 54, width: 0);
        }

        return IgnorePointer(
          ignoring: !widget.visible,
          child: Opacity(
            opacity: alpha,
            child: UiInspectTag(
              page: '共享组件',
              label: '加号菜单项 (${widget.action.label})',
              symbol: '_ExpressiveFabMenuItemWidget(${widget.action.label})',
              file: 'lib/widgets/expressive_components.dart',
              line: 1364,
              layer: 20,
              child: Material(
                color: scheme.primaryContainer,
                shape: const StadiumBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: widget.onSelected,
                  child: _SpringWidthStretch(
                    widthFactor: widthFactor,
                    child: child!,
                  ),
                ),
              ),
            ),
          ),
        );
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 56, minHeight: 54),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                widget.action.icon,
                size: 22,
                color: scheme.onPrimaryContainer,
              ),
              const SizedBox(width: 10),
              Text(
                widget.action.label,
                maxLines: 1,
                softWrap: false,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: scheme.onPrimaryContainer,
                      fontWeight: FontWeight.w500,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Right-anchored horizontal spring stretch render object matching Compose
/// `ExpressiveFabMenu.kt` lines 309-316 (supports unclamped widthFactor > 1.0 overshoot!).
class _SpringWidthStretch extends SingleChildRenderObjectWidget {
  const _SpringWidthStretch({
    required this.widthFactor,
    required super.child,
  });

  final double widthFactor;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSpringWidthStretch(widthFactor);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSpringWidthStretch renderObject,
  ) {
    renderObject.widthFactor = widthFactor;
  }
}

class _RenderSpringWidthStretch extends RenderShiftedBox {
  _RenderSpringWidthStretch(this._widthFactor) : super(null);

  double _widthFactor;
  double get widthFactor => _widthFactor;
  set widthFactor(double value) {
    if (_widthFactor == value) return;
    _widthFactor = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final c = child;
    if (c == null) {
      size = constraints.smallest;
      return;
    }
    c.layout(
      BoxConstraints(
        minWidth: 0,
        maxWidth: constraints.maxWidth,
        minHeight: constraints.minHeight,
        maxHeight: constraints.maxHeight,
      ),
      parentUsesSize: true,
    );
    final naturalW = c.size.width;
    final naturalH = c.size.height;
    final currentW = (naturalW * math.max(0.0, _widthFactor)).roundToDouble();
    size = constraints.constrain(Size(currentW, naturalH));
    final childParentData = c.parentData! as BoxParentData;
    // Right-anchored (Alignment.End): child aligns to the right edge during stretch & overshoot
    childParentData.offset = Offset(size.width - naturalW, 0);
  }
}

/// M3 Expressive wavy linear progress indicator ported from ZeroInterruptClicker.
class M3WavyLinearProgressIndicator extends StatefulWidget {
  const M3WavyLinearProgressIndicator({
    super.key,
    required this.value,
    this.activeColor,
    this.trackColor,
    this.height = 12,
    this.strokeWidth = 3.2,
    this.wavelength = 24,
    this.amplitude = 2.5,
    this.animate = true,
  });

  final double value;
  final Color? activeColor;
  final Color? trackColor;
  final double height;
  final double strokeWidth;
  final double wavelength;
  final double amplitude;
  final bool animate;

  @override
  State<M3WavyLinearProgressIndicator> createState() =>
      _M3WavyLinearProgressIndicatorState();
}

class _M3WavyLinearProgressIndicatorState
    extends State<M3WavyLinearProgressIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1350),
    );
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant M3WavyLinearProgressIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate ||
        oldWidget.value != widget.value) {
      _syncAnimation();
    }
  }

  void _syncAnimation() {
    final clamped = widget.value.clamp(0.0, 1.0);
    final shouldRun = widget.animate && clamped > 0.005 && clamped < 0.995;
    if (shouldRun) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else {
      if (_controller.isAnimating) {
        _controller.stop();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final active = widget.activeColor ?? scheme.primary;
    final track = widget.trackColor ?? scheme.secondaryContainer;

    return UiInspectTag(
      page: '共享组件',
      label: '波浪进度条',
      symbol: 'M3WavyLinearProgressIndicator',
      file: 'lib/widgets/expressive_components.dart',
      line: 1545,
      child: TweenAnimationBuilder<double>(
      tween: Tween<double>(end: widget.value.clamp(0.0, 1.0)),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      builder: (context, animatedValue, _) {
        return AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            return SizedBox(
              height: widget.height,
              width: double.infinity,
              child: CustomPaint(
                painter: _WavyProgressPainter(
                  value: animatedValue,
                  phase: _controller.value * math.pi * 2,
                  activeColor: active,
                  trackColor: track,
                  strokeWidth: widget.strokeWidth,
                  wavelength: widget.wavelength,
                  amplitude: widget.amplitude,
                ),
              ),
            );
          },
        );
      },
    ),
    );
  }
}

class _WavyProgressPainter extends CustomPainter {
  const _WavyProgressPainter({
    required this.value,
    required this.phase,
    required this.activeColor,
    required this.trackColor,
    required this.strokeWidth,
    required this.wavelength,
    required this.amplitude,
  });

  final double value;
  final double phase;
  final Color activeColor;
  final Color trackColor;
  final double strokeWidth;
  final double wavelength;
  final double amplitude;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final centerY = size.height / 2;
    final pad = strokeWidth / 2;
    final usableWidth = math.max(0.0, size.width - pad * 2);
    final activeEnd = pad + usableWidth * value;
    const gap = 6.0;

    final lowTaper = (value / 0.08).clamp(0.0, 1.0);
    final highTaper = ((1.0 - value) / 0.06).clamp(0.0, 1.0);
    final effectiveAmp = amplitude * lowTaper * highTaper;

    final trackStart = value <= 0.001 ? pad : activeEnd + gap;
    final trackEnd = size.width - pad;
    if (trackStart < trackEnd) {
      final trackPaint = Paint()
        ..color = trackColor
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      canvas.drawLine(
        Offset(trackStart, centerY),
        Offset(trackEnd, centerY),
        trackPaint,
      );

      final dotPaint = Paint()
        ..color = activeColor
        ..style = PaintingStyle.fill;
      canvas.drawCircle(
        Offset(trackEnd, centerY),
        strokeWidth * 0.52,
        dotPaint,
      );
    }

    if (value > 0.001 && activeEnd > pad) {
      final activePaint = Paint()
        ..color = activeColor
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      if (effectiveAmp < 0.05) {
        canvas.drawLine(
          Offset(pad, centerY),
          Offset(activeEnd, centerY),
          activePaint,
        );
      } else {
        final path = Path();
        final length = activeEnd - pad;
        final steps = math.max(8, (length / 2.5).ceil());
        for (var i = 0; i <= steps; i++) {
          final t = i / steps;
          final x = pad + length * t;
          final edgeEase = math.sin(t * math.pi).clamp(0.0, 1.0);
          final localAmp =
              effectiveAmp * (0.35 + 0.65 * math.pow(edgeEase, 0.4));
          final y = centerY +
              math.sin((x / wavelength) * math.pi * 2 - phase) * localAmp;
          if (i == 0) {
            path.moveTo(x, y);
          } else {
            path.lineTo(x, y);
          }
        }
        canvas.drawPath(path, activePaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _WavyProgressPainter oldDelegate) {
    return oldDelegate.value != value ||
        oldDelegate.phase != phase ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.trackColor != trackColor;
  }
}

/// Clean single-line M3 PageTopHeader matching ZeroInterruptClicker (52-64dp + feathered fade).
class StickyBlurredPageHeader extends StatelessWidget {
  const StickyBlurredPageHeader({
    super.key,
    required this.title,
    this.trailing,
  });

  final String title;
  final List<Widget>? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isWide = MediaQuery.sizeOf(context).width >= 900;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        UiInspectTag(
          page: '共享组件',
          label: '顶部吸顶标题栏 ($title)',
          symbol: 'StickyBlurredPageHeader($title)',
          file: 'lib/widgets/expressive_components.dart',
          line: 1756,
          layer: 10,
          child: Container(
            color: scheme.surface.withValues(alpha: 0.96),
            padding: EdgeInsets.fromLTRB(isWide ? 28 : 20, 10, isWide ? 28 : 16, 6),
            height: isWide ? 66 : 60,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1440),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.headlineMedium?.copyWith(
                          color: scheme.onSurface,
                          fontSize: 26,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0.0,
                          height: 1.2,
                        ),
                      ),
                    ),
                    if (trailing != null && trailing!.isNotEmpty)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < trailing!.length; i++) ...[
                            if (i > 0) const SizedBox(width: 6),
                            trailing![i],
                          ],
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        IgnorePointer(
          child: Container(
            height: 12,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  scheme.surface.withValues(alpha: 0.92),
                  scheme.surface.withValues(alpha: 0.0),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

enum ExpressiveNavTabKind { courses, review, stats, sync }

class ExpressiveNavDestination {
  const ExpressiveNavDestination({
    required this.kind,
    required this.label,
  });

  final ExpressiveNavTabKind kind;
  final String label;
}

/// Responsive M3 Expressive Navigation Shell matching ZeroInterruptClicker's MainScreen.kt.
class ExpressiveNavShell extends StatefulWidget {
  const ExpressiveNavShell({
    super.key,
    required this.destinations,
    required this.currentIndex,
    required this.onDestinationSelected,
    required this.pages,
  });

  final List<ExpressiveNavDestination> destinations;
  final int currentIndex;
  final ValueChanged<int> onDestinationSelected;
  final List<Widget> pages;

  @override
  State<ExpressiveNavShell> createState() => _ExpressiveNavShellState();
}

class _ExpressiveNavShellState extends State<ExpressiveNavShell>
    with SingleTickerProviderStateMixin {
  late final AnimationController _transitionCtrl;
  late final Animation<double> _fadeAnim;
  late final Animation<double> _scaleAnim;
  late int _previousIndex;

  @override
  void initState() {
    super.initState();
    _previousIndex = widget.currentIndex;
    // Exact TabContentHost pacing: 15ms delay + 145ms fade + 155ms scale(0.994->1.0)
    _transitionCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 170),
      value: 1.0,
    );
    _fadeAnim = CurvedAnimation(
      parent: _transitionCtrl,
      curve: const Interval(0.09, 0.94, curve: Curves.easeOutCubic),
    );
    _scaleAnim = Tween<double>(begin: 0.994, end: 1.0).animate(
      CurvedAnimation(
        parent: _transitionCtrl,
        curve: const Interval(0.09, 1.0, curve: Curves.easeOutCubic),
      ),
    );
  }

  @override
  void didUpdateWidget(covariant ExpressiveNavShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentIndex != widget.currentIndex) {
      _previousIndex = oldWidget.currentIndex;
      _transitionCtrl.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _transitionCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 720;
    final scheme = Theme.of(context).colorScheme;

    final bodyContent = FadeTransition(
      opacity: _fadeAnim,
      child: ScaleTransition(
        scale: _scaleAnim,
        child: IndexedStack(
          index: widget.currentIndex,
          children: [
            for (var i = 0; i < widget.pages.length; i++)
              UiInspectVisibility(
                visible: i == widget.currentIndex,
                child: widget.pages[i],
              ),
          ],
        ),
      ),
    );

    if (isWide) {
      return Scaffold(
        body: SafeArea(
          child: Row(
            children: [
              UiInspectTag(
                page: '导航框架',
                label: '宽屏左侧导航栏',
                symbol: 'ExpressiveNavShell',
                file: 'lib/widgets/expressive_components.dart',
                line: 1847,
                layer: 10,
                child: Container(
                  width: 84,
                  color: scheme.surfaceContainer,
                  child: Column(
                    children: [
                      const Spacer(),
                      for (var i = 0; i < widget.destinations.length; i++) ...[
                        if (i > 0) const SizedBox(height: 10),
                        SizedBox(
                          width: 74,
                          height: 58,
                          child: _ClassicM3NavBarItem(
                            destination: widget.destinations[i],
                            selected: i == widget.currentIndex,
                            peerDirection: (i == widget.currentIndex
                                    ? _previousIndex - widget.currentIndex
                                    : widget.currentIndex - i)
                                .sign,
                            isVerticalAxis: true,
                            onTap: () {
                              if (i != widget.currentIndex) {
                                HapticFeedback.selectionClick();
                                widget.onDestinationSelected(i);
                              }
                            },
                          ),
                        ),
                      ],
                      const Spacer(),
                    ],
                  ),
                ),
              ),
              Expanded(child: bodyContent),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      body: SafeArea(bottom: false, child: bodyContent),
      bottomNavigationBar: _ClassicM3NavigationBar(
        destinations: widget.destinations,
        currentIndex: widget.currentIndex,
        previousIndex: _previousIndex,
        onSelected: (i) {
          if (i != widget.currentIndex) {
            HapticFeedback.selectionClick();
            widget.onDestinationSelected(i);
          }
        },
      ),
    );
  }
}

class _ClassicM3NavigationBar extends StatelessWidget {
  const _ClassicM3NavigationBar({
    required this.destinations,
    required this.currentIndex,
    required this.previousIndex,
    required this.onSelected,
  });

  final List<ExpressiveNavDestination> destinations;
  final int currentIndex;
  final int previousIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return UiInspectTag(
      page: '导航框架',
      label: '窄屏底部导航栏',
      symbol: '_ClassicM3NavigationBar',
      file: 'lib/widgets/expressive_components.dart',
      line: 1981,
      layer: 10,
      child: Material(
        color: scheme.surfaceContainer,
        elevation: 0,
        child: Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: SizedBox(
            height: 62,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                children: [
                  for (var i = 0; i < destinations.length; i++)
                    Expanded(
                      child: _ClassicM3NavBarItem(
                        destination: destinations[i],
                        selected: i == currentIndex,
                        peerDirection: (i == currentIndex
                                ? previousIndex - currentIndex
                                : currentIndex - i)
                            .sign,
                        isVerticalAxis: false,
                        onTap: () => onSelected(i),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Video-matched M3 NavigationBar indicator item:
/// - Entering (~240ms): soft neutral mist ripple leads from the departing tab side,
///   then the translucent pill breathes outward (w: 0.50->1.0, h: 0.74->1.0) with
///   directional alpha wipe (0.06 -> 0.45 -> 0.75 -> 0.93 -> 1.00) while the filled
///   icon snaps to 0.80x and springs 0.80 -> 1.05 -> 1.00.
/// - Leaving (~110ms): icon switches to outlined immediately while the pill wipes
///   out from the edge facing the newly selected tab.
class _ClassicM3NavBarItem extends StatefulWidget {
  const _ClassicM3NavBarItem({
    required this.destination,
    required this.selected,
    required this.onTap,
    this.peerDirection = 0,
    this.isVerticalAxis = false,
  });

  final ExpressiveNavDestination destination;
  final bool selected;
  final VoidCallback onTap;
  /// Direction (-1, 0, +1) pointing toward the peer tab (previous tab when entering,
  /// next tab when leaving) so the wave sweeps smoothly across the navigation axis.
  final int peerDirection;
  final bool isVerticalAxis;

  @override
  State<_ClassicM3NavBarItem> createState() => _ClassicM3NavBarItemState();
}

class _ClassicM3NavBarItemState extends State<_ClassicM3NavBarItem>
    with TickerProviderStateMixin {
  static const Curve _pillExpandCurve = Cubic(0.16, 0.84, 0.24, 1.0);

  late final AnimationController _pillCtrl;
  late final AnimationController _pressCtrl;
  late final AnimationController _bounceCtrl;
  int _activeDirection = 0;
  int _bounceGen = 0;

  @override
  void initState() {
    super.initState();
    _activeDirection = widget.peerDirection;
    _pillCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
      reverseDuration: const Duration(milliseconds: 110),
      value: widget.selected ? 1.0 : 0.0,
    );
    _pressCtrl = AnimationController.unbounded(vsync: this, value: 1.0);
    _bounceCtrl = AnimationController.unbounded(vsync: this, value: 1.0);
  }

  Future<void> _playSelectBounce() async {
    final gen = ++_bounceGen;
    // Matches video icon bbox progression: 1.00 (f15) -> 0.80 (f16) -> 0.91 (f17)
    // -> 1.00 (f18) -> 1.04 (f19) -> 1.00 (f20).
    _bounceCtrl.value = 0.80;
    await _bounceCtrl.animateTo(
      1.045,
      duration: const Duration(milliseconds: 120),
      curve: const Cubic(0.22, 1.0, 0.36, 1.0),
    );
    if (!mounted || gen != _bounceGen) return;
    _runSpring(_bounceCtrl, 1.0, dampingRatio: 0.68, stiffness: 520);
  }

  @override
  void didUpdateWidget(covariant _ClassicM3NavBarItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) {
      _activeDirection = widget.peerDirection;
      if (widget.selected) {
        _pillCtrl.forward(from: 0.0);
        _playSelectBounce();
      } else {
        _pillCtrl.reverse();
        _bounceGen++;
        _bounceCtrl.value = 1.0;
      }
    }
  }

  @override
  void dispose() {
    _pillCtrl.dispose();
    _pressCtrl.dispose();
    _bounceCtrl.dispose();
    super.dispose();
  }

  void _setPressed(bool pressed) {
    _runSpring(
      _pressCtrl,
      pressed ? 0.92 : 1.0,
      dampingRatio: 1.0,
      stiffness: 1500,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final iconColor =
        widget.selected ? scheme.onSecondaryContainer : scheme.onSurfaceVariant;
    final labelColor =
        widget.selected ? scheme.onSurface : scheme.onSurfaceVariant;
    final mistColor = isDark ? scheme.onSurfaceVariant : Colors.black;

    final tabSymbol = switch (widget.destination.kind) {
      ExpressiveNavTabKind.courses => 'NavTab.courses (CoursesPage)',
      ExpressiveNavTabKind.review => 'NavTab.review (ReviewHubPage)',
      ExpressiveNavTabKind.stats => 'NavTab.stats (StatsPage)',
      ExpressiveNavTabKind.sync => 'NavTab.sync (SettingsSyncPage)',
    };
    return UiInspectTag(
      page: '导航框架',
      label: '导航·${widget.destination.label}',
      symbol: tabSymbol,
      file: 'lib/widgets/expressive_components.dart',
      line: 2029,
      layer: 10,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _setPressed(true),
          onTapUp: (_) => _setPressed(false),
          onTapCancel: () => _setPressed(false),
          onTap: widget.onTap,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedBuilder(
                  animation: Listenable.merge([
                    _pillCtrl,
                    _pressCtrl,
                    _bounceCtrl,
                  ]),
                  builder: (context, child) {
                    final rawT = _pillCtrl.value;
                    final isCollapsing =
                        _pillCtrl.status == AnimationStatus.reverse;
                    final scale = _pressCtrl.value * _bounceCtrl.value;

                    return SizedBox(
                      width: 56,
                      height: 30,
                      child: Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.center,
                        children: [
                          if (rawT > 0.004)
                            CustomPaint(
                              size: const Size(56, 30),
                              painter: _VideoMatchedNavPillPainter(
                                progress: rawT,
                                isCollapsing: isCollapsing,
                                expandCurve: _pillExpandCurve,
                                pillColor: scheme.secondaryContainer,
                                mistColor: mistColor,
                                isDark: isDark,
                                peerDirection: _activeDirection,
                                isVerticalAxis: widget.isVerticalAxis,
                              ),
                            ),
                          Transform.scale(scale: scale, child: child),
                        ],
                      ),
                    );
                  },
                  child: _AnimatedTabIcon(
                    kind: widget.destination.kind,
                    selected: widget.selected,
                    color: iconColor,
                    size: 22,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  widget.destination.label,
                  maxLines: 1,
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 14 / 11.5,
                    fontWeight:
                        widget.selected ? FontWeight.w700 : FontWeight.w500,
                    color: labelColor,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _VideoMatchedNavPillPainter extends CustomPainter {
  const _VideoMatchedNavPillPainter({
    required this.progress,
    required this.isCollapsing,
    required this.expandCurve,
    required this.pillColor,
    required this.mistColor,
    required this.isDark,
    required this.peerDirection,
    required this.isVerticalAxis,
  });

  final double progress;
  final bool isCollapsing;
  final Curve expandCurve;
  final Color pillColor;
  final Color mistColor;
  final bool isDark;
  final int peerDirection;
  final bool isVerticalAxis;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final t = progress.clamp(0.0, 1.0);
    final dir = peerDirection.toDouble();

    if (isCollapsing) {
      // Exact match to departing tab (f15 -> f18, ~100ms):
      // pill narrows modestly while wiping faster from the edge facing the new tab.
      final easeOut = Curves.easeOutCubic.transform(t);
      final pw = w * (0.56 + 0.44 * easeOut);
      final ph = h * (0.88 + 0.12 * t);
      final rect = Rect.fromCenter(
        center: Offset(w / 2, h / 2),
        width: pw,
        height: ph,
      );
      final rrect = RRect.fromRectAndRadius(
        rect,
        Radius.circular(math.min(pw, ph) / 2),
      );
      final nearAlpha = math.pow(t, 1.85).toDouble().clamp(0.0, 1.0);
      final farAlpha = math.pow(t, 1.12).toDouble().clamp(0.0, 1.0);
      if (farAlpha <= 0.004) return;

      final paint = Paint();
      if (dir != 0) {
        final (Alignment begin, Alignment end) = isVerticalAxis
            ? (
                dir > 0 ? Alignment.bottomCenter : Alignment.topCenter,
                dir > 0 ? Alignment.topCenter : Alignment.bottomCenter,
              )
            : (
                dir > 0 ? Alignment.centerRight : Alignment.centerLeft,
                dir > 0 ? Alignment.centerLeft : Alignment.centerRight,
              );
        paint.shader = LinearGradient(
          begin: begin,
          end: end,
          colors: [
            pillColor.withValues(alpha: nearAlpha),
            pillColor.withValues(alpha: farAlpha),
          ],
        ).createShader(rect);
      } else {
        paint.color = pillColor.withValues(alpha: (nearAlpha + farAlpha) * 0.5);
      }
      canvas.drawRRect(rrect, paint);
      return;
    }

    // Settled state: crisp solid 56x30 stadium pill with zero overhead.
    if (t >= 0.99) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(h / 2)),
        Paint()..color = pillColor,
      );
      return;
    }

    // --- ENTERING CHOREOGRAPHY (matched frame-by-frame to f16 -> f20) ---
    final shapeEase = expandCurve.transform(t).clamp(0.0, 1.0);

    // 1. Soft desaturated mist ripple leading on the departing-tab side (f16 -> f18).
    //    Video: f16 neutral gray [-18,-18,-18] (~7% black on light bg) at prev-tab side,
    //    dissolving smoothly as the tinted pill blooms across to full opacity.
    final mistIn = (t / 0.14).clamp(0.0, 1.0);
    final mistOut = t <= 0.22
        ? 1.0
        : (1.0 - Curves.easeOutCubic.transform((t - 0.22) / 0.58))
            .clamp(0.0, 1.0);
    final peakMistAlpha = isDark ? 0.14 : 0.085;
    final mistAlpha = (peakMistAlpha * mistIn * mistOut).clamp(0.0, 1.0);
    if (mistAlpha > 0.003) {
      final travel = Curves.easeOutCubic.transform((t / 0.68).clamp(0.0, 1.0));
      final shiftX = isVerticalAxis ? 0.0 : dir * w * 0.24 * (1.0 - travel);
      final shiftY = isVerticalAxis ? dir * h * 0.28 * (1.0 - travel) : 0.0;
      final mistW = w * (0.64 + 0.40 * travel);
      final mistH = h * (0.80 + 0.26 * travel);
      final mistCenter = Offset(w / 2 + shiftX, h / 2 + shiftY);
      final baseR = mistH / 2;
      final circleRect = Rect.fromCircle(center: Offset.zero, radius: baseR);
      final mistPaint = Paint()
        ..shader = RadialGradient(
          colors: [
            mistColor.withValues(alpha: mistAlpha),
            mistColor.withValues(alpha: mistAlpha * 0.68),
            mistColor.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.48, 1.0],
        ).createShader(circleRect);
      canvas.save();
      canvas.translate(mistCenter.dx, mistCenter.dy);
      canvas.scale(mistW / mistH, 1.0);
      canvas.drawCircle(Offset.zero, baseR, mistPaint);
      canvas.restore();
    }

    // 2. Translucent pill breathing outward in width & height (never hard opaque on frame 1!).
    //    Matches video: f16≈0.06, f17≈0.45, f18≈0.74, f19≈0.92, f20≈1.00.
    final alphaU = ((t - 0.12) / 0.62).clamp(0.0, 1.0);
    final baseAlpha = Curves.easeOutQuad.transform(alphaU);
    if (baseAlpha <= 0.004) return;

    final pw = w * (0.50 + 0.50 * shapeEase);
    final ph = h * (0.74 + 0.26 * shapeEase);
    final cx = w / 2 +
        (isVerticalAxis ? 0.0 : dir * w * 0.08 * (1.0 - shapeEase));
    final cy = h / 2 +
        (isVerticalAxis ? dir * h * 0.10 * (1.0 - shapeEase) : 0.0);
    final rect = Rect.fromCenter(
      center: Offset(cx, cy),
      width: pw,
      height: ph,
    );
    final radius = math.min(pw, ph) / 2;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius));

    // Soft feathered outer skirt while in motion (resolves cleanly to 0px at rest).
    final softness = (1.0 - Curves.easeOut.transform(t)).clamp(0.0, 1.0);
    if (softness > 0.05) {
      final skirtSpread = 3.2 * softness;
      final skirtRect = rect.inflate(skirtSpread);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          skirtRect,
          Radius.circular(math.min(skirtRect.width, skirtRect.height) / 2),
        ),
        Paint()..color = pillColor.withValues(alpha: baseAlpha * 0.26 * softness),
      );
    }

    // Directional opacity gradient so the leading (far) side locks into full saturation
    // slightly before the trailing (departing-tab) side finishes blending from mist -> blue.
    final leadAlpha = (baseAlpha * 1.18).clamp(0.0, 1.0);
    final trailAlpha =
        (baseAlpha * (0.60 + 0.40 * baseAlpha)).clamp(0.0, 1.0);
    final pillPaint = Paint();
    if (dir != 0 && baseAlpha < 0.98) {
      final (Alignment begin, Alignment end) = isVerticalAxis
          ? (
              dir > 0 ? Alignment.topCenter : Alignment.bottomCenter,
              dir > 0 ? Alignment.bottomCenter : Alignment.topCenter,
            )
          : (
              dir > 0 ? Alignment.centerLeft : Alignment.centerRight,
              dir > 0 ? Alignment.centerRight : Alignment.centerLeft,
            );
      pillPaint.shader = LinearGradient(
        begin: begin,
        end: end,
        colors: [
          pillColor.withValues(alpha: leadAlpha),
          pillColor.withValues(alpha: trailAlpha),
        ],
      ).createShader(rect);
    } else {
      pillPaint.color = pillColor.withValues(alpha: baseAlpha);
    }
    canvas.drawRRect(rrect, pillPaint);
  }

  @override
  bool shouldRepaint(covariant _VideoMatchedNavPillPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.isCollapsing != isCollapsing ||
      oldDelegate.pillColor != pillColor ||
      oldDelegate.mistColor != mistColor ||
      oldDelegate.isDark != isDark ||
      oldDelegate.peerDirection != peerDirection ||
      oldDelegate.isVerticalAxis != isVerticalAxis;
}

/// 1:1 port of ZeroInterruptClicker's AnimatedNavIcons.kt:
/// - courses: exact `drawAnimatedPresetsIcon` (9x7 stacked diamond layers + beveled occlusion drop, 780ms)
/// - review : exact `drawAnimatedLogsIcon` (rounded notebook + 3 sequential BlendMode.clear lines, 720ms)
/// - stats  : crisp symmetric 3-bar analytics chart with staggered spring growth (740ms)
/// - sync   : exact `drawAnimatedTuningIcon` (3 equalizer tracks gliding into solid vertical sliders, 740ms)
class _AnimatedTabIcon extends StatefulWidget {
  const _AnimatedTabIcon({
    required this.kind,
    required this.selected,
    required this.color,
    this.size = 22,
  });

  final ExpressiveNavTabKind kind;
  final bool selected;
  final Color color;
  final double size;

  @override
  State<_AnimatedTabIcon> createState() => _AnimatedTabIconState();
}

class _AnimatedTabIconState extends State<_AnimatedTabIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  Duration _durationFor(ExpressiveNavTabKind kind) {
    switch (kind) {
      case ExpressiveNavTabKind.courses:
        return const Duration(milliseconds: 780);
      case ExpressiveNavTabKind.review:
        return const Duration(milliseconds: 720);
      case ExpressiveNavTabKind.stats:
        return const Duration(milliseconds: 740);
      case ExpressiveNavTabKind.sync:
        return const Duration(milliseconds: 740);
    }
  }

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: _durationFor(widget.kind),
      value: widget.selected ? 1.0 : 0.0,
    );
  }

  @override
  void didUpdateWidget(covariant _AnimatedTabIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.kind != widget.kind) {
      _ctrl.duration = _durationFor(widget.kind);
    }
    if (widget.selected && !oldWidget.selected) {
      _ctrl.forward(from: 0.0);
    } else if (!widget.selected) {
      _ctrl.value = 0.0;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        return SizedBox(
          width: widget.size,
          height: widget.size,
          child: CustomPaint(
            painter: _AnimatedTabIconPainter(
              kind: widget.kind,
              selected: widget.selected,
              t: _ctrl.value,
              color: widget.color,
            ),
          ),
        );
      },
    );
  }
}

class _AnimatedTabIconPainter extends CustomPainter {
  const _AnimatedTabIconPainter({
    required this.kind,
    required this.selected,
    required this.t,
    required this.color,
  });

  static const Curve _easeOutBack = Cubic(0.34, 1.45, 0.64, 1.0);
  static const Curve _easeOutCubic = Cubic(0.22, 1.0, 0.36, 1.0);
  static const Curve _easeInOutCubic = Cubic(0.45, 0.0, 0.55, 1.0);

  final ExpressiveNavTabKind kind;
  final bool selected;
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.shortestSide / 24.0;
    canvas.saveLayer(Offset.zero & size, Paint());
    switch (kind) {
      case ExpressiveNavTabKind.courses:
        _drawPresetsLayers(canvas, u);
      case ExpressiveNavTabKind.review:
        _drawNotebookLogs(canvas, u);
      case ExpressiveNavTabKind.stats:
        _drawAnalyticsBars(canvas, u);
      case ExpressiveNavTabKind.sync:
        _drawTuningSliders(canvas, u);
    }
    canvas.restore();
  }

  /// Exact 1:1 port of `drawAnimatedPresetsIcon` from ZeroInterruptClicker.
  void _drawPresetsLayers(Canvas canvas, double u) {
    Path buildDiamondAt(
      double centerY, {
      double halfW = 9.0,
      double halfH = 7.0,
    }) {
      return Path()
        ..moveTo(12.0 * u, (centerY - halfH) * u)
        ..lineTo((12.0 + halfW) * u, centerY * u)
        ..lineTo(12.0 * u, (centerY + halfH) * u)
        ..lineTo((12.0 - halfW) * u, centerY * u)
        ..close();
    }

    if (!selected) {
      final stroke = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.75 * u
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(
        buildDiamondAt(9.0, halfW: 7.8, halfH: 6.0),
        stroke,
      );
      final bottomStroke = Path()
        ..moveTo(4.2 * u, 13.8 * u)
        ..lineTo(12.0 * u, 19.9 * u)
        ..lineTo(19.8 * u, 13.8 * u);
      canvas.drawPath(bottomStroke, stroke);
      return;
    }

    final pLowerIn = (t / 0.24).clamp(0.0, 1.0);
    final easeLower = _easeOutCubic.transform(pLowerIn);

    final pDrop = ((t - 0.22) / 0.78).clamp(0.0, 1.0);
    final easeDrop = _easeOutBack.transform(pDrop);

    final recoil = pDrop > 0.56
        ? math.sin(((pDrop - 0.56) / 0.44).clamp(0.0, 1.0) * math.pi) * 0.85
        : 0.0;

    final lowerCenterY = 15.27 - 1.20 * easeLower + recoil;
    final upperCenterY = 3.8 + (9.0 - 3.8) * easeDrop;
    final gapShift = 1.10 + (2.54 - 1.10) * _easeOutCubic.transform(pDrop);

    final fill = Paint()..color = color;

    // 1. Lower full 9x7 diamond sheet
    canvas.drawPath(buildDiamondAt(lowerCenterY), fill);

    // 2. Beveled occlusion cutout matching ic_layers.xml
    final clearBand = Path()
      ..moveTo(12.0 * u, (upperCenterY - 7.0) * u)
      ..lineTo(21.0 * u, upperCenterY * u)
      ..lineTo(21.0 * u, (upperCenterY + gapShift) * u)
      ..lineTo(12.0 * u, (upperCenterY + gapShift + 7.0) * u)
      ..lineTo(3.0 * u, (upperCenterY + gapShift) * u)
      ..lineTo(3.0 * u, upperCenterY * u)
      ..close();
    canvas.drawPath(clearBand, Paint()..blendMode = BlendMode.clear);

    // 3. Upper full 9x7 diamond sheet
    canvas.drawPath(buildDiamondAt(upperCenterY), fill);
  }

  /// Exact 1:1 port of `drawAnimatedLogsIcon` from ZeroInterruptClicker.
  void _drawNotebookLogs(Canvas canvas, double u) {
    final docRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(5.2 * u, 3.8 * u, 13.6 * u, 16.4 * u),
      Radius.circular(2.6 * u),
    );

    if (!selected) {
      final outline = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.9 * u
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawRRect(docRect, outline);

      final linePaint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8 * u
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(8.4 * u, 8.6 * u),
        Offset(15.6 * u, 8.6 * u),
        linePaint,
      );
      canvas.drawLine(
        Offset(8.4 * u, 12.0 * u),
        Offset(15.6 * u, 12.0 * u),
        linePaint,
      );
      canvas.drawLine(
        Offset(8.4 * u, 15.4 * u),
        Offset(13.2 * u, 15.4 * u),
        linePaint,
      );
      return;
    }

    canvas.drawRRect(docRect, Paint()..color = color);

    final p1 = _easeOutCubic.transform((t / 0.45).clamp(0.0, 1.0));
    final p2 = _easeOutCubic.transform(((t - 0.16) / 0.45).clamp(0.0, 1.0));
    final p3 = _easeOutCubic.transform(((t - 0.32) / 0.45).clamp(0.0, 1.0));
    final clearPaint = Paint()
      ..blendMode = BlendMode.clear
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9 * u
      ..strokeCap = StrokeCap.round;
    final xStart = 8.4 * u;

    if (p1 > 0.02) {
      canvas.drawLine(
        Offset(xStart, 8.6 * u),
        Offset(xStart + 7.2 * u * p1, 8.6 * u),
        clearPaint,
      );
    }
    if (p2 > 0.02) {
      canvas.drawLine(
        Offset(xStart, 12.0 * u),
        Offset(xStart + 7.2 * u * p2, 12.0 * u),
        clearPaint,
      );
    }
    if (p3 > 0.02) {
      canvas.drawLine(
        Offset(xStart, 15.4 * u),
        Offset(xStart + 4.8 * u * p3, 15.4 * u),
        clearPaint,
      );
    }
  }

  /// Crisp symmetric M3 3-bar chart with unified 1.75u weight & staggered spring rise.
  void _drawAnalyticsBars(Canvas canvas, double u) {
    const heights = [7.4, 14.2, 10.6];
    const xs = [4.6, 10.4, 16.2];
    final w = 3.2 * u;
    final bottom = 19.6 * u;

    if (!selected) {
      final stroke = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.75 * u
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      for (var i = 0; i < 3; i++) {
        final h = heights[i] * u;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(xs[i] * u, bottom - h, w, h),
            Radius.circular(1.25 * u),
          ),
          stroke,
        );
      }
      return;
    }

    const delays = [0.00, 0.12, 0.24];
    final fill = Paint()..color = color;
    for (var i = 0; i < 3; i++) {
      final localT = ((t - delays[i]) / (1.0 - delays[i])).clamp(0.0, 1.0);
      final ease = _easeOutBack.transform(localT);
      final h = (heights[i] * u * (0.28 + 0.72 * ease)).clamp(2.2 * u, 16.0 * u);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(xs[i] * u, bottom - h, w, h),
          Radius.circular(1.5 * u),
        ),
        fill,
      );
    }
  }

  /// Exact 1:1 port of `drawAnimatedTuningIcon` from ZeroInterruptClicker.
  void _drawTuningSliders(Canvas canvas, double u) {
    const rowsY = [6.0, 12.0, 18.0];
    final strokeW = 1.75 * u;

    if (!selected) {
      const knobXs = [15.5, 8.5, 13.5];
      final r = 2.25 * u;
      final stroke = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeW
        ..strokeCap = StrokeCap.round;

      for (var i = 0; i < 3; i++) {
        final y = rowsY[i] * u;
        final kx = knobXs[i] * u;
        if (kx - r > 3.5 * u) {
          canvas.drawLine(Offset(3.5 * u, y), Offset(kx - r, y), stroke);
        }
        if (kx + r < 20.5 * u) {
          canvas.drawLine(Offset(kx + r, y), Offset(20.5 * u, y), stroke);
        }
        canvas.drawCircle(Offset(kx, y), r, stroke);
      }
      return;
    }

    const startXs = [15.5, 8.5, 13.5];
    const midXs = [8.2, 16.0, 7.6];
    const endXs = [16.0, 8.0, 12.6];
    const delays = [0.00, 0.08, 0.16];

    final trackPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0 * u
      ..strokeCap = StrokeCap.round;
    final thumbPaint = Paint()..color = color;

    for (var i = 0; i < 3; i++) {
      final localT = ((t - delays[i]) / (1.0 - delays[i])).clamp(0.0, 1.0);
      final double posX;
      if (localT < 0.42) {
        final e = _easeInOutCubic.transform((localT / 0.42).clamp(0.0, 1.0));
        posX = startXs[i] + (midXs[i] - startXs[i]) * e;
      } else {
        final e =
            _easeOutBack.transform(((localT - 0.42) / 0.58).clamp(0.0, 1.0));
        posX = midXs[i] + (endXs[i] - midXs[i]) * e;
      }
      final kx = posX.clamp(5.0, 19.0) * u;
      final y = rowsY[i] * u;
      final gap = 2.6 * u;

      if (kx - gap > 3.2 * u) {
        canvas.drawLine(Offset(3.2 * u, y), Offset(kx - gap, y), trackPaint);
      }
      if (kx + gap < 20.8 * u) {
        canvas.drawLine(Offset(kx + gap, y), Offset(20.8 * u, y), trackPaint);
      }

      final thumbW = 2.35 * u;
      final thumbH = (4.6 + 1.2 * _easeOutCubic.transform(localT)) * u;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            kx - thumbW * 0.5,
            y - thumbH * 0.5,
            thumbW,
            thumbH,
          ),
          Radius.circular(thumbW * 0.5),
        ),
        thumbPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _AnimatedTabIconPainter oldDelegate) =>
      oldDelegate.selected != selected ||
      oldDelegate.t != t ||
      oldDelegate.color != color ||
      oldDelegate.kind != kind;
}

/// Compact tonal pill badge for error counters, locations, and status flags.
class TonalPillBadge extends StatelessWidget {
  const TonalPillBadge({
    super.key,
    required this.label,
    this.icon,
    this.backgroundColor,
    this.foregroundColor,
    this.compact = false,
  });

  final String label;
  final IconData? icon;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = backgroundColor ?? scheme.secondaryContainer;
    final fg = foregroundColor ?? scheme.onSecondaryContainer;

    return UiInspectTag(
      page: '共享组件',
      label: '药丸小徽章 ($label)',
      symbol: 'TonalPillBadge($label)',
      file: 'lib/widgets/expressive_components.dart',
      line: 2584,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 8 : 10,
          vertical: compact ? 3 : 4,
        ),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: compact ? 13 : 14, color: fg),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Formats Chinese vocabulary meanings with color-coded POS pills
/// and supports an interactive masked self-test state.
class MeaningFormattedText extends StatelessWidget {
  const MeaningFormattedText({
    super.key,
    required this.meaning,
    this.masked = false,
    this.onReveal,
    this.fontSize = 16,
    this.centered = false,
  });

  final String meaning;
  final bool masked;
  final VoidCallback? onReveal;
  final double fontSize;
  final bool centered;

  static final RegExp _posPattern = RegExp(
    r'(?:^|(?<=[\s；;]))((?:vi\.\/vt\.|vt\.\/vi\.|v\.t\.|v\.i\.|n\.|vt\.|vi\.|v\.|adj\.|adv\.|prep\.|conj\.|pron\.|int\.|num\.|art\.|aux\.|abbr\.|pl\.|a\.|ad\.))\s*',
    caseSensitive: false,
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    if (masked) {
      final shape = RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ExpressiveRadii.sm),
      );
      return Material(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.72),
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: shape,
          onTap: onReveal,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.visibility_outlined,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Text(
                  '点击查看释义',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final segments = _parseSegments(meaning);
    if (segments.isEmpty) {
      return Text(
        meaning,
        textAlign: centered ? TextAlign.center : TextAlign.start,
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
              fontSize: fontSize,
              height: 1.5,
              color: scheme.onSurface,
            ),
      );
    }

    return UiInspectTag(
      page: '共享组件',
      label: '彩色词性释义块',
      symbol: 'MeaningFormattedText',
      file: 'lib/widgets/expressive_components.dart',
      line: 2639,
      child: Column(
        crossAxisAlignment:
            centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < segments.length; i++) ...[
            if (i > 0) const SizedBox(height: 6),
            _MeaningSegmentRow(
              pos: segments[i].pos,
              definition: segments[i].definition,
              fontSize: fontSize,
              centered: centered,
            ),
          ],
        ],
      ),
    );
  }

  List<_MeaningSegment> _parseSegments(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return const [];

    final matches = _posPattern.allMatches(text).toList();
    if (matches.isEmpty) {
      return [_MeaningSegment(pos: null, definition: text)];
    }

    final segments = <_MeaningSegment>[];
    if (matches.first.start > 0) {
      final prefix = text.substring(0, matches.first.start).trim();
      if (prefix.isNotEmpty) {
        segments.add(_MeaningSegment(pos: null, definition: prefix));
      }
    }

    for (var i = 0; i < matches.length; i++) {
      final m = matches[i];
      final pos = m.group(1)!.toLowerCase();
      final end = (i + 1 < matches.length) ? matches[i + 1].start : text.length;
      final def = text
          .substring(m.end, end)
          .trim()
          .replaceFirst(RegExp(r'^[；;，,\s]+'), '')
          .replaceFirst(RegExp(r'[；;\s]+$'), '');
      if (def.isNotEmpty || pos.isNotEmpty) {
        segments.add(_MeaningSegment(pos: pos, definition: def));
      }
    }
    return segments;
  }
}

class _MeaningSegment {
  const _MeaningSegment({required this.pos, required this.definition});
  final String? pos;
  final String definition;
}

class _MeaningSegmentRow extends StatelessWidget {
  const _MeaningSegmentRow({
    required this.pos,
    required this.definition,
    required this.fontSize,
    required this.centered,
  });

  final String? pos;
  final String definition;
  final double fontSize;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = _posColors(scheme, pos);

    return Text.rich(
      TextSpan(
        children: [
          if (pos != null) ...[
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Container(
                margin: const EdgeInsets.only(right: 7),
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: colors.bg,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  pos!,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: colors.fg,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.2,
                      ),
                ),
              ),
            ),
          ],
          TextSpan(
            text: definition,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  fontSize: fontSize,
                  height: 1.5,
                  color: scheme.onSurface,
                ),
          ),
        ],
      ),
      textAlign: centered ? TextAlign.center : TextAlign.start,
    );
  }

  ({Color bg, Color fg}) _posColors(ColorScheme scheme, String? pos) {
    final p = (pos ?? '').toLowerCase();
    final isDark = scheme.brightness == Brightness.dark;
    if (p == 'n.' || p == 'pl.') {
      return (bg: scheme.primaryContainer, fg: scheme.onPrimaryContainer);
    }
    if (p.startsWith('v')) {
      return (bg: scheme.tertiaryContainer, fg: scheme.onTertiaryContainer);
    }
    if (p == 'adj.' || p == 'a.') {
      return isDark
          ? (bg: const Color(0xFF533912), fg: const Color(0xFFFFDEA8))
          : (bg: const Color(0xFFFFE5BC), fg: const Color(0xFF4A2F00));
    }
    if (p == 'adv.' || p == 'ad.') {
      return isDark
          ? (bg: const Color(0xFF42315E), fg: const Color(0xFFE7D6FF))
          : (bg: const Color(0xFFECE0FF), fg: const Color(0xFF2F1B52));
    }
    return (bg: scheme.secondaryContainer, fg: scheme.onSecondaryContainer);
  }
}
