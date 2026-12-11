import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../services/navigation_heading_tracker.dart';

class NavigationPuckMarker extends StatefulWidget {
  const NavigationPuckMarker({
    super.key,
    required this.heading,
    required this.mapRotation,
    required this.haloDiameter,
  });

  final double heading;
  final double mapRotation;
  final double haloDiameter;

  @override
  State<NavigationPuckMarker> createState() => _NavigationPuckMarkerState();
}

class _NavigationPuckMarkerState extends State<NavigationPuckMarker> {
  late double _heading = widget.heading;

  @override
  void didUpdateWidget(covariant NavigationPuckMarker oldWidget) {
    super.didUpdateWidget(oldWidget);
    _heading +=
        NavigationHeadingTracker.shortestDelta(_heading, widget.heading);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Current position',
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: widget.haloDiameter,
            height: widget.haloDiameter,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Color(0x221A73E8),
            ),
          ),
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
              border: Border.all(color: const Color(0xFFE2E8F0)),
              boxShadow: const [
                BoxShadow(
                    color: Colors.black26, blurRadius: 8, offset: Offset(0, 2)),
              ],
            ),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: _heading, end: _heading),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 275),
              curve: Curves.easeOutCubic,
              builder: (_, angle, child) => Transform.rotate(
                angle: (angle + widget.mapRotation) * math.pi / 180,
                child: child,
              ),
              child: const Center(
                  child:
                      CustomPaint(size: Size(28, 28), painter: _PuckArrow())),
            ),
          ),
        ],
      ),
    );
  }
}

class _PuckArrow extends CustomPainter {
  const _PuckArrow();

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.width / 2;
    final arrow = Path()
      ..moveTo(middle, 1)
      ..lineTo(size.width - 3, size.height - 2)
      ..lineTo(middle, size.height * 0.72)
      ..lineTo(3, size.height - 2)
      ..close();
    canvas.drawPath(arrow, Paint()..color = const Color(0xFF1A73E8));
  }

  @override
  bool shouldRepaint(_PuckArrow oldDelegate) => false;
}
