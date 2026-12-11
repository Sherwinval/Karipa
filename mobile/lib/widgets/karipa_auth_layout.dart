import 'package:flutter/material.dart';
import '../theme/design_tokens.dart';
import 'karipa_logo.dart';

/// Shared presentation shell; screens retain their forms and callbacks.
class KaripaAuthLayout extends StatelessWidget {
  const KaripaAuthLayout({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(AppRadii.card),
                  ),
                  child: const Center(
                    child: KaripaLogo(
                        width: 240, horizontal: true, blendBackground: true),
                  ),
                ),
                const SizedBox(height: AppSpacing.xxl),
                child,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
