import 'package:flutter/material.dart';

/// Custom stroke icon matching the Open Conversation indicator:
/// an outer circle with a rounded inner arc in the bottom-right quadrant.
class OpenConversationIcon extends StatelessWidget {
  final double size;
  final Color color;
  final double? strokeWidth;

  const OpenConversationIcon({
    super.key,
    this.size = 20,
    required this.color,
    this.strokeWidth,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _OpenConversationPainter(
          color: color,
          strokeWidth: strokeWidth ?? (size * 0.095).clamp(1.4, 2.5),
        ),
      ),
    );
  }
}

class _OpenConversationPainter extends CustomPainter {
  final Color color;
  final double strokeWidth;

  _OpenConversationPainter({
    required this.color,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.shortestSide - strokeWidth) / 2;

    // Outer circle
    canvas.drawCircle(center, radius, paint);

    // Inner bottom-right rounded corner / arc
    final innerPath = Path()
      ..moveTo(center.dx, center.dy + radius)
      ..lineTo(center.dx, center.dy + radius * 0.35)
      ..quadraticBezierTo(
        center.dx,
        center.dy,
        center.dx + radius * 0.35,
        center.dy,
      )
      ..lineTo(center.dx + radius, center.dy);

    canvas.drawPath(innerPath, paint);
  }

  @override
  bool shouldRepaint(covariant _OpenConversationPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.strokeWidth != strokeWidth;
}
