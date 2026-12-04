import 'package:flutter/material.dart';
import '../../theme/design_tokens.dart';

Color homeBoundary(ColorScheme scheme) =>
    Color.alphaBlend(scheme.onSurface.withValues(alpha: 0.16), scheme.surface);

BoxDecoration homePanel(BuildContext context) {
  final theme = Theme.of(context);
  final scheme = theme.colorScheme;
  return BoxDecoration(
    color: theme.brightness == Brightness.light
        ? scheme.surface
        : scheme.surfaceContainer,
    border: Border.all(color: homeBoundary(scheme)),
    borderRadius: BorderRadius.circular(AppRadii.panel),
  );
}
