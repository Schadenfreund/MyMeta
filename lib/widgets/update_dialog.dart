import 'package:flutter/material.dart';

import '../services/update_service.dart';
import '../theme/app_theme.dart';
import '../utils/release_highlights.dart';
import 'support_message.dart';

enum UpdateChoice { install, skip, showNotes }

/// "A new version is available": what's new at a glance.
/// Pops with an [UpdateChoice], or `null` for "Later".
class UpdateDialog extends StatelessWidget {
  final UpdateInfo update;
  final String currentVersion;
  final Color accentColor;

  /// False where the user updates by hand on GitHub.
  final bool canInstall;

  const UpdateDialog({
    super.key,
    required this.update,
    required this.currentVersion,
    required this.accentColor,
    required this.canInstall,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final secondary =
        isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
    final highlights = ReleaseHighlights.parse(update.releaseNotes);
    void close(UpdateChoice? choice) => Navigator.pop(context, choice);

    return Dialog(
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppDimensions.cardBorderRadius)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: accentColor.withAlpha(35),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.system_update, color: accentColor),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('MyMeta ${update.version}',
                            style: text.displaySmall
                                ?.copyWith(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text('You have $currentVersion',
                            style: text.bodySmall
                                ?.copyWith(color: secondary, fontSize: 13)),
                      ],
                    ),
                  ),
                ],
              ),
              if (highlights.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.lg),
                Text('What\'s new',
                    style: text.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: AppSpacing.xs),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        for (final line in highlights)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Icon(Icons.check,
                                      size: 16, color: accentColor),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(line,
                                      style: text.bodyMedium?.copyWith(
                                          fontSize: 14, height: 1.4)),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.xs),
              TextButton.icon(
                onPressed: () => close(UpdateChoice.showNotes),
                icon: const Icon(Icons.open_in_new, size: 14),
                label: const Text('All changes'),
                style: TextButton.styleFrom(
                  foregroundColor: secondary,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  visualDensity: VisualDensity.compact,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              SupportMessage(accentColor: accentColor, compact: true),
              const SizedBox(height: AppSpacing.md),
              // Wraps onto two lines when the text is large.
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: AppSpacing.xs,
                  children: [
                    TextButton(
                      onPressed: () => close(UpdateChoice.skip),
                      style: TextButton.styleFrom(foregroundColor: secondary),
                      child: const Text('Skip this version'),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextButton(
                          onPressed: () => close(null),
                          child: const Text('Later'),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        FilledButton(
                          onPressed: () => close(UpdateChoice.install),
                          style: FilledButton.styleFrom(
                              backgroundColor: accentColor,
                              foregroundColor: Colors.white),
                          child: Text(canInstall ? 'Update now' : 'Download'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
