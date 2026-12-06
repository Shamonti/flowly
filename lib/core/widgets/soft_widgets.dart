import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../theme/app_theme.dart';

/// Light comes from the top-left: a highlight shadow up-left, a shade
/// shadow down-right. Raised surfaces cast them outside, inset wells inside.
void _paintNeu(
  Canvas canvas,
  Rect rect,
  Path path, {
  required bool inset,
  required Color light,
  required Color shade,
  required double depth,
}) {
  final blur = MaskFilter.blur(BlurStyle.normal, depth);
  final lightPaint = Paint()
    ..color = light
    ..maskFilter = blur;
  final shadePaint = Paint()
    ..color = shade
    ..maskFilter = blur;
  final d = Offset(depth / 2, depth / 2);
  final far = Path()..addRect(rect.inflate(depth * 4));
  final outside = Path.combine(PathOperation.difference, far, path);

  canvas.save();
  if (inset) {
    canvas.clipPath(path);
    canvas.drawPath(outside.shift(d), shadePaint);
    canvas.drawPath(outside.shift(-d), lightPaint);
  } else {
    // Only paint outside the shape, so this is safe as a foreground border.
    canvas.clipPath(outside);
    canvas.drawPath(path.shift(-d), lightPaint);
    canvas.drawPath(path.shift(d), shadePaint);
  }
  canvas.restore();

  if (!inset) {
    // Thin bevel rim: bright on the lit edge, fading toward the shaded one.
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [light, light.withValues(alpha: 0)],
        ).createShader(rect),
    );
  }
}

/// Neumorphic rounded shape. Used by the theme for cards, buttons and
/// dialogs, and via [ShapeDecoration] for raised chips and inset wells.
/// A huge [radius] gives a stadium or circle.
class NeuBorder extends RoundedRectangleBorder {
  const NeuBorder({
    required this.light,
    required this.shade,
    this.radius = 24,
    this.depth = 12,
    this.inset = false,
    super.side,
  }) : super(borderRadius: const BorderRadius.all(Radius.zero));

  /// Picks the theme's highlight/shade pair for the current brightness.
  factory NeuBorder.of(
    BuildContext context, {
    double radius = 24,
    double depth = 12,
    bool inset = false,
  }) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return NeuBorder(
      light: dark ? NeuColors.darkLight : NeuColors.lightLight,
      shade: dark ? NeuColors.darkShade : NeuColors.lightShade,
      radius: radius,
      depth: depth,
      inset: inset,
    );
  }

  final Color light;
  final Color shade;
  final double radius;
  final double depth;
  final bool inset;

  @override
  BorderRadiusGeometry get borderRadius =>
      BorderRadius.all(Radius.circular(radius));

  @override
  NeuBorder copyWith({BorderSide? side, BorderRadiusGeometry? borderRadius}) =>
      NeuBorder(
        light: light,
        shade: shade,
        radius: radius,
        depth: depth,
        inset: inset,
        side: side ?? this.side,
      );

  @override
  ShapeBorder scale(double t) => this;

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) =>
      a is NeuBorder ? (t < 0.5 ? a : this) : super.lerpFrom(a, t);

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) =>
      b is NeuBorder ? (t < 0.5 ? this : b) : super.lerpTo(b, t);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    _paintNeu(
      canvas,
      rect,
      getOuterPath(rect, textDirection: textDirection),
      inset: inset,
      light: light,
      shade: shade,
      depth: depth,
    );
    super.paint(canvas, rect, textDirection: textDirection);
  }

  @override
  bool operator ==(Object other) =>
      other is NeuBorder &&
      other.light == light &&
      other.shade == shade &&
      other.radius == radius &&
      other.depth == depth &&
      other.inset == inset &&
      other.side == side;

  @override
  int get hashCode => Object.hash(light, shade, radius, depth, inset, side);
}

/// Pressed-in text field well; keeps the outline stroke for focus/error.
class NeuInputBorder extends OutlineInputBorder {
  const NeuInputBorder({
    required this.light,
    required this.shade,
    super.borderSide = BorderSide.none,
    super.borderRadius = const BorderRadius.all(Radius.circular(18)),
  });

  final Color light;
  final Color shade;

  @override
  NeuInputBorder copyWith({
    BorderSide? borderSide,
    BorderRadius? borderRadius,
    double? gapPadding,
  }) => NeuInputBorder(
    light: light,
    shade: shade,
    borderSide: borderSide ?? this.borderSide,
    borderRadius: borderRadius ?? this.borderRadius,
  );

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) =>
      a is NeuInputBorder ? (t < 0.5 ? a : this) : super.lerpFrom(a, t);

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) =>
      b is NeuInputBorder ? (t < 0.5 ? this : b) : super.lerpTo(b, t);

  @override
  void paint(
    Canvas canvas,
    Rect rect, {
    double? gapStart,
    double gapExtent = 0.0,
    double gapPercentage = 0.0,
    TextDirection? textDirection,
  }) {
    _paintNeu(
      canvas,
      rect,
      getOuterPath(rect),
      inset: true,
      light: light,
      shade: shade,
      depth: 6,
    );
    super.paint(
      canvas,
      rect,
      gapStart: gapStart,
      gapExtent: gapExtent,
      gapPercentage: gapPercentage,
      textDirection: textDirection,
    );
  }
}

/// Highlight/shade pairs for the two shadows. Surfaces match the canvas.
abstract final class NeuColors {
  static const lightLight = Color(0xFFFFFFFF);
  static const lightShade = Color(0x80A3B1C6);
  static const darkLight = Color(0x14FFFFFF);
  static const darkShade = Color(0x99000000);
}

/// Neumorphic progress ring: raised plate, recessed groove, gradient arc,
/// raised centre disc holding [child]. With [dotted], a halo of dots around
/// it lights up with progress (the design's project-details timer).
class ProgressRing extends StatelessWidget {
  const ProgressRing({
    super.key,
    required this.value,
    required this.size,
    this.strokeWidth = 12,
    this.dotted = false,
    this.child,
  });

  /// 0..1
  final double value;
  final double size;
  final double strokeWidth;
  final bool dotted;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final v = value.clamp(0.0, 1.0);
    final ring = dotted ? size * 0.8 : size;
    const plate = 6.0;
    final disc = ring - plate * 2 - strokeWidth * 2 - 8;
    final core = Container(
      width: ring,
      height: ring,
      padding: const EdgeInsets.all(plate),
      // Raised plate the whole ring sits on.
      decoration: ShapeDecoration(
        color: theme.scaffoldBackgroundColor,
        shape: NeuBorder.of(context, radius: ring, depth: 10),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Recessed groove the arc runs in.
          DecoratedBox(
            decoration: ShapeDecoration(
              shape: NeuBorder.of(context, radius: ring, depth: 6, inset: true),
            ),
            child: const SizedBox.expand(),
          ),
          SizedBox.expand(
            child: CustomPaint(
              painter: _ArcPainter(
                value: v,
                strokeWidth: strokeWidth,
                color: scheme.primary,
              ),
            ),
          ),
          // Raised centre disc holding the label.
          Container(
            width: disc,
            height: disc,
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              color: theme.scaffoldBackgroundColor,
              shape: NeuBorder.of(context, radius: disc, depth: 8),
            ),
            // Labels shrink rather than overflow on small rings.
            child: child == null
                ? null
                : Padding(
                    padding: EdgeInsets.all(disc * 0.1),
                    child: FittedBox(fit: BoxFit.scaleDown, child: child),
                  ),
          ),
        ],
      ),
    );
    if (!dotted) return core;
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _DotsPainter(
          value: v,
          on: scheme.primary,
          off: scheme.onSurfaceVariant.withValues(alpha: 0.35),
        ),
        child: Center(child: core),
      ),
    );
  }
}

class _ArcPainter extends CustomPainter {
  _ArcPainter({
    required this.value,
    required this.strokeWidth,
    required this.color,
  });

  final double value;
  final double strokeWidth;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (value <= 0) return;
    final rect = (Offset.zero & size).deflate(strokeWidth / 2);
    final sweep = math.pi * 2 * value;
    // Start the gradient one cap-width early so the round start cap is
    // light too, instead of picking up the end colour across the seam.
    final cap = (strokeWidth / 2) / (rect.width / 2) / (math.pi * 2);
    canvas.drawArc(
      rect,
      -math.pi / 2,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..shader = SweepGradient(
          colors: [Color.lerp(color, Colors.white, 0.45)!, color],
          stops: [0, (value + cap).clamp(0.05, 1.0)],
          transform: GradientRotation(-math.pi / 2 - cap * math.pi * 2),
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_ArcPainter old) =>
      old.value != value ||
      old.color != color ||
      old.strokeWidth != strokeWidth;
}

class _DotsPainter extends CustomPainter {
  _DotsPainter({required this.value, required this.on, required this.off});

  static const _count = 44;
  final double value;
  final Color on;
  final Color off;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 4;
    for (var i = 0; i < _count; i++) {
      final a = -math.pi / 2 + math.pi * 2 * i / _count;
      final lit = value > 0 && i / _count <= value;
      canvas.drawCircle(
        c + Offset(math.cos(a), math.sin(a)) * r,
        lit ? 3 : 1.8,
        Paint()..color = lit ? on : off,
      );
    }
  }

  @override
  bool shouldRepaint(_DotsPainter old) =>
      old.value != value || old.on != on || old.off != off;
}

/// Raised rounded-square icon button (the design's bell/back/more/calendar).
class NeuIconButton extends StatelessWidget {
  const NeuIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 48,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Card(
      shape: NeuBorder.of(context, radius: 16, depth: 8),
      child: SizedBox.square(
        dimension: size,
        child: IconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          icon: Icon(icon, size: 22),
        ),
      ),
    );
  }
}

/// Gradient filled icon button with a blue glow (filter / play actions).
class GradientIconButton extends StatelessWidget {
  const GradientIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 52,
    this.circle = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;
  final bool circle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ShapeBorder shape = circle
        ? const CircleBorder()
        : RoundedRectangleBorder(borderRadius: BorderRadius.circular(18));
    final enabled = onPressed != null;
    return Tooltip(
      message: tooltip,
      child: Material(
        shape: shape,
        color: enabled
            ? scheme.primary
            : scheme.onSurface.withValues(alpha: 0.12),
        elevation: enabled ? 8 : 0,
        shadowColor: scheme.primary.withValues(alpha: 0.55),
        child: InkWell(
          customBorder: shape,
          onTap: onPressed,
          child: Ink(
            decoration: ShapeDecoration(
              shape: shape,
              gradient: enabled
                  ? AppTheme.primaryGradient(scheme.primary)
                  : null,
            ),
            child: SizedBox.square(
              dimension: size,
              child: Icon(
                icon,
                size: size * 0.5,
                color: enabled
                    ? scheme.onPrimary
                    : scheme.onSurface.withValues(alpha: 0.38),
                semanticLabel: tooltip,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One option of a [NeuSegmented]; [count] renders after the label in
/// [countColor] (the design's "To do 5", "Late 1").
class NeuSegment<T> {
  const NeuSegment(this.value, this.label, {this.count, this.countColor});

  final T value;
  final String label;
  final int? count;
  final Color? countColor;
}

/// Recessed track with the selected option as a raised pill.
class NeuSegmented<T> extends StatelessWidget {
  const NeuSegmented({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
  });

  final List<NeuSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: theme.scaffoldBackgroundColor,
        shape: NeuBorder.of(context, radius: 999, depth: 6, inset: true),
      ),
      child: Padding(
        padding: const EdgeInsets.all(5),
        child: Row(
          children: [
            for (final s in segments)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: s.value == selected,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      if (s.value == selected) return;
                      HapticFeedback.selectionClick();
                      onChanged(s.value);
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      height: 42,
                      alignment: Alignment.center,
                      decoration: s.value == selected
                          ? ShapeDecoration(
                              color: theme.scaffoldBackgroundColor,
                              shape: NeuBorder.of(
                                context,
                                radius: 999,
                                depth: 6,
                              ),
                            )
                          : const ShapeDecoration(shape: StadiumBorder()),
                      child: Text.rich(
                        TextSpan(
                          text: s.label,
                          children: [
                            if (s.count != null)
                              TextSpan(
                                text: ' ${s.count}',
                                style: TextStyle(
                                  color: s.countColor ?? scheme.primary,
                                ),
                              ),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: s.value == selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: s.value == selected
                              ? scheme.onSurface
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Small tinted label pill ("Meeting", "Design").
class TagPill extends StatelessWidget {
  const TagPill({super.key, required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium
            ?.copyWith(color: color, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// Small raised tile: tinted icon chip, bold value, muted label. [inline]
/// puts icon and label on one row above the value (project-details style).
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.icon,
    required this.color,
    required this.value,
    required this.label,
    this.inline = false,
  });

  final IconData icon;
  final Color color;
  final String value;
  final String label;
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final valueText = Text(
      value,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
        child: inline
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(icon, size: 16, color: color),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  valueText,
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: ShapeDecoration(
                      color: Color.alphaBlend(
                        color.withValues(alpha: 0.12),
                        theme.scaffoldBackgroundColor,
                      ),
                      shape: NeuBorder.of(context, radius: 40, depth: 6),
                    ),
                    child: Icon(icon, size: 18, color: color),
                  ),
                  const SizedBox(height: 10),
                  valueText,
                  Text(
                    label,
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ],
              ),
      ),
    );
  }
}

/// Smooth line chart with a gradient fill, a highlighted point with a value
/// bubble, and weekday labels (the design's Progress card).
class SoftLineChart extends StatelessWidget {
  const SoftLineChart({
    super.key,
    required this.values,
    required this.labels,
    required this.highlight,
    required this.bubble,
    this.height = 150,
  });

  final List<double> values;
  final List<String> labels;
  final int highlight;
  final String bubble;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      children: [
        SizedBox(
          height: height,
          width: double.infinity,
          child: CustomPaint(
            painter: _LinePainter(
              values: values,
              highlight: highlight,
              color: scheme.primary,
              dot: theme.scaffoldBackgroundColor,
            ),
            child: LayoutBuilder(
              builder: (context, box) {
                final x = _LinePainter.xFor(values, highlight, box.maxWidth);
                final y = _LinePainter.yFor(values, highlight, box.maxHeight);
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: (x - 30).clamp(0.0, box.maxWidth - 60),
                      top: (y - 40).clamp(0.0, box.maxHeight),
                      width: 60,
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        alignment: Alignment.center,
                        decoration: ShapeDecoration(
                          shape: const StadiumBorder(),
                          gradient: AppTheme.primaryGradient(scheme.primary),
                          shadows: [
                            BoxShadow(
                              color: scheme.primary.withValues(alpha: 0.35),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Text(
                          bubble,
                          maxLines: 1,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: scheme.onPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (var i = 0; i < labels.length; i++)
              Text(
                labels[i],
                style: theme.textTheme.labelSmall?.copyWith(
                  color: i == highlight
                      ? scheme.onSurface
                      : scheme.onSurfaceVariant,
                  fontWeight: i == highlight ? FontWeight.w700 : null,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter({
    required this.values,
    required this.highlight,
    required this.color,
    required this.dot,
  });

  final List<double> values;
  final int highlight;
  final Color color;
  final Color dot;

  /// Points sit 10px in from each side so the end markers aren't clipped.
  static double xFor(List<double> values, int i, double width) =>
      values.length < 2
      ? width / 2
      : 10 + (width - 20) * i / (values.length - 1);

  /// Top 45px stays free for the value bubble.
  static double yFor(List<double> values, int i, double height) {
    final top = values.fold<double>(0, math.max);
    final v = top <= 0 ? 0.0 : values[i] / top;
    return height - 8 - v * (height - 53);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final n = values.length;
    final pts = [
      for (var i = 0; i < n; i++)
        Offset(xFor(values, i, size.width), yFor(values, i, size.height)),
    ];
    final line = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < n; i++) {
      final a = pts[i - 1];
      final b = pts[i];
      final mx = (a.dx + b.dx) / 2;
      line.cubicTo(mx, a.dy, mx, b.dy, b.dx, b.dy);
    }
    final area = Path.from(line)
      ..lineTo(pts.last.dx, size.height)
      ..lineTo(pts.first.dx, size.height)
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.22), color.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      line,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
    final p = pts[highlight];
    canvas.drawLine(
      p,
      Offset(p.dx, size.height),
      Paint()
        ..strokeWidth = 1.5
        ..color = color.withValues(alpha: 0.5),
    );
    canvas.drawCircle(p, 7, Paint()..color = color);
    canvas.drawCircle(p, 4, Paint()..color = dot);
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.values != values || old.highlight != highlight || old.color != color;
}
