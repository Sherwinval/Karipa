import 'package:flutter/material.dart';
import '../../theme/design_tokens.dart';

class HomeActivityIcon extends StatelessWidget {
  const HomeActivityIcon(
      {super.key, required this.icon, required this.background});

  final IconData icon;
  final Color background;

  @override
  Widget build(BuildContext context) {
    final accent = KaripaGreenAccent.activityIcon(
        background, Theme.of(context).brightness);
    const size = AppSizes.icon + AppSpacing.sm;
    return Ink(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: accent.surface,
        borderRadius: BorderRadius.circular(AppRadii.control),
      ),
      child: Icon(icon, size: AppSizes.icon, color: accent.foreground),
    );
  }
}
