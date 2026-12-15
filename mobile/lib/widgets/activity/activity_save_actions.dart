import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';
import '../../theme/design_tokens.dart';

class ActivitySaveActions extends StatelessWidget {
  const ActivitySaveActions({
    super.key,
    required this.actionsKey,
    required this.saveError,
    required this.isSaved,
    required this.savedLocally,
    this.pendingSync = false,
    required this.isSaving,
    required this.onSave,
    required this.onDiscard,
  });

  final GlobalKey actionsKey;
  final String? saveError;
  final bool isSaved;
  final bool savedLocally;
  final bool pendingSync;
  final bool isSaving;
  final VoidCallback onSave;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final error = saveError;
    final primaryStyle = FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(AppSizes.buttonHeight),
    );
    final secondaryStyle = TextButton.styleFrom(
      minimumSize: const Size.fromHeight(AppSizes.touchTarget),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
    );
    return Column(
      key: actionsKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (error != null) ...[
          Semantics(
            liveRegion: true,
            child: Text(
              'Could not save this activity.\n$error',
              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.error),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        if (isSaved) ...[
          Semantics(
            liveRegion: true,
            child: Text(
              pendingSync
                  ? 'Saved offline ? Will sync automatically when online'
                  : savedLocally
                      ? 'Saved on this device'
                      : 'Saved to your account',
              style: theme.textTheme.titleMedium
                  ?.copyWith(color: KaripaColors.of(context).success),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          FilledButton(
            onPressed: () => Navigator.pushNamedAndRemoveUntil(
              context,
              '/home',
              (route) => false,
            ),
            style: primaryStyle,
            child: const Text('Back to Home', textAlign: TextAlign.center),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextButton(
            onPressed: () => Navigator.pushNamedAndRemoveUntil(
              context,
              '/activity_history',
              (route) => false,
            ),
            style: secondaryStyle,
            child: const Text('View Activity History',
                textAlign: TextAlign.center),
          ),
        ] else ...[
          FilledButton(
            onPressed: isSaving ? null : onSave,
            style: primaryStyle,
            child: Semantics(
              liveRegion: isSaving,
              child: Text(
                isSaving
                    ? 'Saving…'
                    : error == null
                        ? 'Save activity'
                        : 'Retry save',
                textAlign: TextAlign.center,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextButton(
            onPressed: isSaving ? null : onDiscard,
            style: secondaryStyle,
            child: const Text('Discard activity', textAlign: TextAlign.center),
          ),
        ],
      ],
    );
  }
}
