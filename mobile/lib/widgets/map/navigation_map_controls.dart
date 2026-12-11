import 'dart:math' as math;

import 'package:flutter/material.dart';

class NavigationMapControls extends StatelessWidget {
  const NavigationMapControls({
    super.key,
    required this.mapRotation,
    required this.headingUp,
    required this.showRecenter,
    required this.overview,
    required this.compact,
    required this.bottomInset,
    required this.recenterIconOnly,
    required this.onCompass,
    required this.onOverview,
    required this.onRecenter,
  });

  final double mapRotation;
  final bool headingUp;
  final bool showRecenter;
  final bool overview;
  final bool compact;
  final double bottomInset;
  final bool recenterIconOnly;
  final VoidCallback onCompass;
  final VoidCallback? onOverview;
  final VoidCallback onRecenter;

  @override
  Widget build(BuildContext context) => Stack(
        children: [
          PositionedDirectional(
            end: 8,
            bottom: bottomInset,
            child: Flex(
              direction: compact ? Axis.horizontal : Axis.vertical,
              spacing: 6,
              children: [
                _button(
                  headingUp ? 'Switch to North-up' : 'Switch to Heading-up',
                  onCompass,
                  Transform.rotate(
                    angle: mapRotation * math.pi / 180,
                    child: const Icon(Icons.explore, color: Color(0xFF9A332A)),
                  ),
                ),
                if (onOverview != null)
                  _button(overview ? 'Follow route' : 'Route overview',
                      onOverview!, const Icon(Icons.route)),
              ],
            ),
          ),
          if (showRecenter)
            PositionedDirectional(
              start: 8,
              bottom: bottomInset,
              child: recenterIconOnly
                  ? _button(
                      'Re-center', onRecenter, const Icon(Icons.navigation))
                  : ElevatedButton.icon(
                      onPressed: onRecenter,
                      icon: const Icon(Icons.navigation,
                          color: Color(0xFF0D7377)),
                      label: const Text('Re-center'),
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        foregroundColor: const Color(0xFF203238),
                        backgroundColor: Colors.white,
                        shape: const StadiumBorder(),
                        elevation: 3,
                      ),
                    ),
            ),
        ],
      );

  Widget _button(String tooltip, VoidCallback action, Widget icon) => Material(
        shape: const CircleBorder(),
        elevation: 3,
        color: Colors.white,
        child: IconButton(
          constraints: const BoxConstraints.tightFor(width: 48, height: 48),
          tooltip: tooltip,
          onPressed: action,
          color: const Color(0xFF203238),
          icon: icon,
        ),
      );
}
