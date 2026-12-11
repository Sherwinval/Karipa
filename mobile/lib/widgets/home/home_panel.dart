import 'package:flutter/material.dart';
import '../../theme/design_tokens.dart';

BoxDecoration homePanel(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  return BoxDecoration(
    color: scheme.surfaceContainerLow,
    border: Border.all(
      color: scheme.brightness == Brightness.light
          ? KaripaLightSurfaces.supportingBorder
          : scheme.outlineVariant,
    ),
    borderRadius: BorderRadius.circular(AppRadii.panel),
  );
}
