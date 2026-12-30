import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Compact Movie / Series switch. Values are 'movie' and 'episode'.
class MediaTypeToggle extends StatelessWidget {
  final String value;
  final Color accentColor;
  final ValueChanged<String> onChanged;

  const MediaTypeToggle({
    super.key,
    required this.value,
    required this.accentColor,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => SegmentedButton<String>(
        segments: const [
          ButtonSegment(value: 'movie', label: Text('Movie')),
          ButtonSegment(value: 'episode', label: Text('Series')),
        ],
        selected: {value},
        showSelectedIcon: false,
        onSelectionChanged: (s) => onChanged(s.first),
        style: SegmentedButton.styleFrom(
          visualDensity: VisualDensity.compact,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          textStyle: const TextStyle(fontSize: 12),
          selectedBackgroundColor: accentColor.withAlpha(45),
          selectedForegroundColor: accentColor,
          side: BorderSide(color: AppColors.border(context)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        ),
      );
}

/// Shows on a file card whether it is treated as a movie or a series.
class MediaTypeChip extends StatelessWidget {
  final String type;
  final Color color;
  const MediaTypeChip({super.key, required this.type, required this.color});

  @override
  Widget build(BuildContext context) {
    final isSeries = type == 'episode';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(isSeries ? Icons.tv : Icons.movie_outlined,
            size: 13, color: color),
        const SizedBox(width: 4),
        Flexible(
          child: Text(isSeries ? 'Series' : 'Movie',
              maxLines: 1,
              overflow: TextOverflow.fade,
              softWrap: false,
              style: TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w600, color: color)),
        ),
      ],
    );
  }
}
