import 'package:flutter/material.dart';

/// Small accent-coloured badge showing the number of files in a group.
class FileBadge extends StatelessWidget {
  final int count;
  final Color accentColor;

  const FileBadge({super.key, required this.count, required this.accentColor});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(right: 4),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: accentColor.withAlpha(30),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: accentColor.withAlpha(80)),
        ),
        child: Text(
          count == 1 ? '1 file' : '$count files',
          style: TextStyle(
            fontSize: 11,
            color: accentColor,
            fontWeight: FontWeight.w500,
          ),
        ),
      );
}
