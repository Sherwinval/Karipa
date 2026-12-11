import 'package:flutter/material.dart';

class RouteMapAttribution extends StatelessWidget {
  const RouteMapAttribution({super.key});

  static const _text = '© OpenStreetMap contributors';
  static const _padding = EdgeInsets.symmetric(horizontal: 4, vertical: 2);

  static TextStyle _style(BuildContext context) =>
      Theme.of(context).textTheme.labelSmall!.copyWith(
            color: Theme.of(context).colorScheme.onSurface,
            fontWeight: FontWeight.w500,
            fontSize: 10,
            height: 1.1,
            letterSpacing: 0,
          );

  static Size measure(BuildContext context, double maxWidth) {
    final painter = TextPainter(
      text: TextSpan(text: _text, style: _style(context)),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(
        maxWidth: (maxWidth - _padding.horizontal).clamp(1, double.infinity));
    final result = Size(
      painter.width.ceilToDouble() + _padding.horizontal,
      painter.height + _padding.vertical,
    );
    painter.dispose();
    return result;
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: Theme.of(context).colorScheme.surface,
        child: Padding(
          padding: _padding,
          child: Text(_text, style: _style(context)),
        ),
      );
}
