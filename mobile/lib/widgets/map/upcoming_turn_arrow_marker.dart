import 'dart:math' as math;

import 'package:flutter/material.dart';

class UpcomingTurnArrowMarker extends StatelessWidget {
  const UpcomingTurnArrowMarker({super.key, required this.bearing});

  final double bearing;

  @override
  Widget build(BuildContext context) => Transform.rotate(
        angle: bearing * math.pi / 180,
        child: const Center(
          child: CustomPaint(size: Size(30, 28), painter: _TurnArrow()),
        ),
      );
}

class _TurnArrow extends CustomPainter {
  const _TurnArrow();

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(15, 2)
      ..lineTo(27, 15)
      ..lineTo(20, 15)
      ..lineTo(20, 25)
      ..lineTo(10, 25)
      ..lineTo(10, 15)
      ..lineTo(3, 15)
      ..close();
    canvas.drawPath(path, Paint()..color = Colors.white);
    canvas.drawPath(
        path,
        Paint()
          ..color = const Color(0xFF203238)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round);
  }

  @override
  bool shouldRepaint(_TurnArrow oldDelegate) => false;
}
