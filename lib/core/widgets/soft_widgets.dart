import 'package:flutter/material.dart';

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

/// Circular progress with a soft track and rounded cap; [child] sits centred.
class ProgressRing extends StatelessWidget {
  const ProgressRing({
    super.key,
    required this.value,
    required this.size,
    this.strokeWidth = 12,
    this.child,
  });

  /// 0..1
  final double value;
  final double size;
  final double strokeWidth;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    const plate = 6.0;
    final disc = size - plate * 2 - strokeWidth * 2 - 8;
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(plate),
      // Raised plate the whole ring sits on.
      decoration: ShapeDecoration(
        color: theme.scaffoldBackgroundColor,
        shape: NeuBorder.of(context, radius: size, depth: 10),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Recessed groove the arc runs in.
          DecoratedBox(
            decoration: ShapeDecoration(
              shape: NeuBorder.of(context, radius: size, depth: 6, inset: true),
            ),
            child: const SizedBox.expand(),
          ),
          SizedBox.expand(
            child: CircularProgressIndicator(
              value: value.clamp(0.0, 1.0),
              strokeWidth: strokeWidth,
              strokeCap: StrokeCap.round,
              color: scheme.primary,
              backgroundColor: Colors.transparent,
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
            child: child,
          ),
        ],
      ),
    );
  }
}

/// Small raised tile: tinted icon chip, bold value, muted label.
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.icon,
    required this.color,
    required this.value,
    required this.label,
  });

  final IconData icon;
  final Color color;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
        child: Column(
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
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
