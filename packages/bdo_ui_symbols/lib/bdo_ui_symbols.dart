import 'package:flutter/material.dart';

/// Shared outline pin, matching the embedded Fishing location controls.
class BdoLocationPinIcon extends StatelessWidget {
  const BdoLocationPinIcon({this.size, this.color, super.key});
  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context), extent = size ?? theme.size ?? 24;
    final ink = color ?? theme.color ?? Theme.of(context).colorScheme.onSurface;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: extent,
        child: CustomPaint(
          painter: _PinPainter(
            ink.withValues(alpha: ink.a * (theme.opacity ?? 1)),
          ),
        ),
      ),
    );
  }
}

class _PinPainter extends CustomPainter {
  const _PinPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final outline = Path()
      ..moveTo(20, 10)
      ..cubicTo(20, 16, 12, 22, 12, 22)
      ..cubicTo(12, 22, 4, 16, 4, 10)
      ..arcToPoint(
        const Offset(20, 10),
        radius: const Radius.circular(8),
        largeArc: true,
      )
      ..close();
    canvas.drawPath(outline, paint);
    canvas.drawCircle(const Offset(12, 10), 3, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PinPainter oldDelegate) => oldDelegate.color != color;
}
