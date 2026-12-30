import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/app_theme.dart';
import '../utils/snackbar_helper.dart';

/// "Made with ♥ — consider supporting it", with a button to PayPal.
/// Used at the bottom of Settings and, [compact], in the update message.
class SupportMessage extends StatelessWidget {
  final Color accentColor;

  /// One quiet box instead of a centred block with a filled button.
  final bool compact;

  const SupportMessage(
      {super.key, required this.accentColor, this.compact = false});

  Future<void> _open(BuildContext context) async {
    final ok = await launchUrl(
        Uri.parse('https://www.paypal.com/paypalme/ivburic'),
        mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      SnackbarHelper.showError(
          context, 'Could not open PayPal. Visit paypal.me/ivburic');
    }
  }

  @override
  Widget build(BuildContext context) {
    final message = Text.rich(
      TextSpan(children: [
        const TextSpan(text: 'Made with '),
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Icon(Icons.favorite,
              size: compact ? 14 : 16, color: accentColor),
        ),
        const TextSpan(
            text: ' — if MyMeta saves you time, consider supporting it.'),
      ]),
      style: compact
          ? Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 13)
          : null,
    );

    if (!compact) {
      return Center(
        child: Column(
          children: [
            message,
            const SizedBox(height: AppSpacing.md),
            FilledButton(
              onPressed: () => _open(context),
              style: FilledButton.styleFrom(
                  backgroundColor: accentColor,
                  foregroundColor: Colors.white),
              child: const Text('Support'),
            ),
          ],
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: accentColor.withAlpha(20),
        borderRadius: BorderRadius.circular(AppDimensions.inputBorderRadius),
      ),
      child: Row(
        children: [
          Expanded(child: message),
          const SizedBox(width: AppSpacing.xs),
          TextButton(
            onPressed: () => _open(context),
            style: TextButton.styleFrom(foregroundColor: accentColor),
            child: const Text('Support'),
          ),
        ],
      ),
    );
  }
}
