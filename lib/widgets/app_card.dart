import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// The card used for every section of the Settings page.
///
/// * Header: icon, title, one-line description, optional [status] chip.
/// * [collapsible] cards show a chevron; when collapsed only the header and
///   the optional [summary] line are visible.
class AppCard extends StatefulWidget {
  final String title;
  final IconData icon;
  final String? description;
  final List<Widget> children;
  final Color? accentColor;
  final bool collapsible;
  final bool initiallyExpanded;

  /// Small chip on the right of the header, e.g. [AppStatusChip].
  final Widget? status;

  /// Shown under the header while the card is collapsed.
  final String? summary;

  const AppCard({
    super.key,
    required this.title,
    required this.icon,
    this.description,
    required this.children,
    this.accentColor,
    this.collapsible = false,
    this.initiallyExpanded = true,
    this.status,
    this.summary,
  });

  @override
  State<AppCard> createState() => _AppCardState();
}

class _AppCardState extends State<AppCard> {
  late bool _expanded = !widget.collapsible || widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = widget.accentColor ?? Theme.of(context).colorScheme.primary;
    final secondary =
        isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;

    final header = Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Row(
        children: [
          Icon(widget.icon, size: 24, color: accent),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.title,
                    style: Theme.of(context)
                        .textTheme
                        .displaySmall
                        ?.copyWith(fontWeight: FontWeight.w600)),
                if (widget.description != null) ...[
                  const SizedBox(height: 2),
                  Text(widget.description!,
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: secondary, fontSize: 13)),
                ],
              ],
            ),
          ),
          if (widget.status != null) ...[
            const SizedBox(width: AppSpacing.sm),
            widget.status!,
          ],
          if (widget.collapsible) ...[
            const SizedBox(width: AppSpacing.xs),
            AnimatedRotation(
              turns: _expanded ? 0.5 : 0,
              duration: const Duration(milliseconds: 200),
              child: Icon(Icons.keyboard_arrow_down, color: secondary),
            ),
          ],
        ],
      ),
    );

    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(AppDimensions.cardBorderRadius),
        border: Border.all(
          color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
        ),
        boxShadow: isDark ? AppTheme.darkCardShadow : AppTheme.lightCardShadow,
      ),
      // Transparent Material so ink effects (InkWell, ListTile, ExpansionTile)
      // inside the card paint on top of the card's background.
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.collapsible)
              InkWell(
                borderRadius:
                    BorderRadius.circular(AppDimensions.cardBorderRadius),
                onTap: () => setState(() => _expanded = !_expanded),
                child: header,
              )
            else
              header,
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeInOut,
              alignment: Alignment.topCenter,
              child: _expanded
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(
                          AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.lg),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: widget.children,
                      ),
                    )
                  : (widget.summary == null
                      ? const SizedBox(width: double.infinity)
                      : Padding(
                          padding: const EdgeInsets.fromLTRB(AppSpacing.lg + 32,
                              0, AppSpacing.lg, AppSpacing.lg),
                          child: Text(widget.summary!,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: secondary)),
                        )),
            ),
          ],
        ),
      ),
    );
  }
}

/// Small coloured status chip for card headers ("Ready", "Needs setup").
class AppStatusChip extends StatelessWidget {
  final String label;
  final bool ok;
  const AppStatusChip({super.key, required this.label, required this.ok});

  @override
  Widget build(BuildContext context) {
    final color = ok ? AppColors.lightSuccess : const Color(0xFFE6A23C);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(ok ? Icons.check_circle : Icons.warning_amber_rounded,
              size: 12, color: color),
          const SizedBox(width: 4),
          Text(label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: color, fontSize: 11, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

/// A setting with a title, a wrapping explanation below it, and a control
/// (switch, button) on the right.
class AppSettingRow extends StatelessWidget {
  final String title;
  final String description;
  final Widget control;

  const AppSettingRow({
    super.key,
    required this.title,
    required this.description,
    required this.control,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: _TitleAndText(title: title, description: description)),
        const SizedBox(width: AppSpacing.md),
        control,
      ],
    );
  }
}

/// A labelled input: title, wrapping explanation, then the field.
class AppLabeledInput extends StatelessWidget {
  final String label;
  final String description;
  final Widget input;

  /// Optional widget next to the label, e.g. a "Get a key" link.
  final Widget? trailing;

  const AppLabeledInput({
    super.key,
    required this.label,
    required this.description,
    required this.input,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
                child: _TitleAndText(title: label, description: description)),
            if (trailing != null) trailing!,
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        input,
      ],
    );
  }
}

/// Thin divider between groups inside a card.
class AppCardDivider extends StatelessWidget {
  const AppCardDivider({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
      child: Divider(
          height: 1,
          color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
    );
  }
}

class _TitleAndText extends StatelessWidget {
  final String title;
  final String description;
  const _TitleAndText({required this.title, required this.description});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title,
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 2),
        Text(description,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: isDark
                      ? AppColors.darkTextSecondary
                      : AppColors.lightTextSecondary,
                  fontSize: 12,
                  height: 1.35,
                )),
      ],
    );
  }
}
