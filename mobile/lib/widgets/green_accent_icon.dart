import 'package:flutter/material.dart';
import '../theme/design_tokens.dart';

/// Paints a decorative accent behind an existing icon in its assigned slot.
class GreenAccentIcon extends StatelessWidget {
  const GreenAccentIcon({
    super.key,
    required this.icon,
    required this.accent,
    required this.size,
    required this.glyphSize,
  });

  final IconData icon;
  final KaripaGreenAccent accent;
  final double size;
  final double glyphSize;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: accent.surface,
          borderRadius: BorderRadius.circular(
              size <= AppSizes.icon ? AppSpacing.xs : AppRadii.control),
        ),
        child: SizedBox.square(
          dimension: size,
          child: Icon(icon, size: glyphSize, color: accent.foreground),
        ),
      );
}
