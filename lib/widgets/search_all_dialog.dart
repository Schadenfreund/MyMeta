import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../backend/media_record.dart';
import '../services/file_state_service.dart';
import '../services/settings_service.dart';
import 'cover_picker_modal.dart';
import 'file_badge.dart';
import '../theme/app_theme.dart';
import 'media_type_toggle.dart';

typedef SearchAllChoice = ({List<SearchRequest> requests, String source});

/// A group of files that share the same normalised title.
/// The user edits one shared field for the whole group, or expands it to
/// override each file individually.
class _TitleGroup {
  final List<int> unmatchedIndices;
  final TextEditingController sharedController;
  final List<TextEditingController> perFileControllers;
  bool expanded = false;
  String type;

  _TitleGroup({
    required this.unmatchedIndices,
    required this.type,
    required this.sharedController,
    required this.perFileControllers,
  });

  void dispose() {
    sharedController.dispose();
    for (final c in perFileControllers) {
      c.dispose();
    }
  }

  /// Returns the effective search title for the file at [localIndex].
  String titleFor(int localIndex) => expanded
      ? perFileControllers[localIndex].text.trim()
      : sharedController.text.trim();
}

/// Confirms titles, movie/series and provider before searching every file.
/// Pops with a [SearchAllChoice], or `null` when cancelled.
class SearchAllDialog extends StatefulWidget {
  final List<MediaRecord> unmatched;

  /// 'movie' or 'episode' for each file in [unmatched].
  final List<String> types;
  final String initialSource;

  const SearchAllDialog({
    super.key,
    required this.unmatched,
    required this.types,
    required this.initialSource,
  });

  @override
  State<SearchAllDialog> createState() =>
      _SearchAllDialogState();
}

class _SearchAllDialogState
    extends State<SearchAllDialog> {
  late String _source;
  late List<_TitleGroup> _groups;

  @override
  void initState() {
    super.initState();
    _groups = _buildGroups(widget.unmatched, widget.types);
    // Resolve initialSource to a provider that actually has a key configured.
    _source = SettingsService.resolveMetadataSource(
      widget.initialSource,
      context.read<SettingsService>(),
    );
  }

  @override
  void dispose() {
    for (final g in _groups) {
      g.dispose();
    }
    super.dispose();
  }

  /// Groups [unmatched] files by their normalised title (lowercase,
  /// letters and digits only) and type, so duplicates share one field.
  static List<_TitleGroup> _buildGroups(
      List<MediaRecord> unmatched, List<String> types) {
    final Map<String, List<int>> byKey = {};
    for (int i = 0; i < unmatched.length; i++) {
      final raw = unmatched[i].title ?? unmatched[i].fileName;
      final name =
          raw.toLowerCase().replaceAll(RegExp(r'[\s\p{P}\p{S}]', unicode: true), '');
      final key = '${types[i]}:$name';
      byKey.putIfAbsent(key, () => []).add(i);
    }
    return byKey.entries.map((e) {
      final indices = e.value;
      final displayTitle =
          unmatched[indices.first].title ?? unmatched[indices.first].fileName;
      return _TitleGroup(
        unmatchedIndices: indices,
        type: types[indices.first],
        sharedController: TextEditingController(text: displayTitle),
        perFileControllers: indices
            .map((i) => TextEditingController(
                  text: unmatched[i].title ?? unmatched[i].fileName,
                ))
            .toList(),
      );
    }).toList();
  }

  /// One request per file, in list order.
  List<SearchRequest> _buildRequests() {
    final result = <int, SearchRequest>{};
    for (final group in _groups) {
      for (var j = 0; j < group.unmatchedIndices.length; j++) {
        final i = group.unmatchedIndices[j];
        final title = group.titleFor(j);
        result[i] = SearchRequest(
          widget.unmatched[i],
          title: title.isEmpty ? null : title,
          type: group.type,
        );
      }
    }
    return [for (var i = 0; i < widget.unmatched.length; i++) result[i]!];
  }

  /// Expands a group: seeds each per-file controller from the current shared
  /// value so the user only needs to edit the files that differ.
  void _expandGroup(int gi) {
    final group = _groups[gi];
    final sharedValue = group.sharedController.text;
    for (final c in group.perFileControllers) {
      c.text = sharedValue;
    }
    setState(() => group.expanded = true);
  }

  void _submit() => Navigator.pop(
        context,
        (requests: _buildRequests(), source: _source),
      );

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final fileCount = widget.unmatched.length;
    final groupCount = _groups.length;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 580, maxHeight: 680),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── Header ──────────────────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.cloud_download_outlined,
                          color: settings.accentColor, size: 24),
                      const SizedBox(width: 10),
                      const Text(
                        'Search all files',
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // Provider picker + summary
                  Row(
                    children: [
                      if (settings.hasAnyMetadataKey) ...[
                        ProviderDropdown(
                          value: _source,
                          settings: settings,
                          onChanged: (v) => setState(() => _source = v),
                        ),
                        const SizedBox(width: 12),
                      ],
                      Text(
                        groupCount < fileCount
                            ? '$groupCount group${groupCount == 1 ? '' : 's'} · $fileCount file${fileCount == 1 ? '' : 's'}'
                            : '$fileCount file${fileCount == 1 ? '' : 's'}',
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurface
                                  .withAlpha(160),
                            ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            // ── Groups list ──────────────────────────────────────────────────
            Flexible(
              child: ListView.separated(
                padding: const EdgeInsets.all(12),
                shrinkWrap: true,
                itemCount: _groups.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, gi) =>
                    _buildGroupTile(context, gi, settings),
              ),
            ),
            // ── Footer ───────────────────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton.icon(
                    onPressed: _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: settings.accentColor,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 24, vertical: 12),
                    ),
                    icon: const Icon(Icons.search, size: 18),
                    label: Text(
                        'Search $fileCount file${fileCount == 1 ? '' : 's'}'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGroupTile(
      BuildContext context, int gi, SettingsService settings) {
    final group = _groups[gi];
    final isMulti = group.unmatchedIndices.length > 1;

    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context)
            .colorScheme
            .surfaceContainerHighest
            .withAlpha(80),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: AppColors.border(context),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Shared title row
          Row(
            children: [
              MediaTypeToggle(
                value: group.type,
                accentColor: settings.accentColor,
                onChanged: (type) => setState(() => group.type = type),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: group.sharedController,
                  enabled: !group.expanded,
                  style: Theme.of(context).textTheme.bodySmall,
                  decoration: _inputDecoration(
                    context,
                    settings,
                    hint: widget
                        .unmatched[group.unmatchedIndices.first].fileName,
                  ),
                ),
              ),
              if (isMulti) ...[
                const SizedBox(width: 8),
                FileBadge(
                  count: group.unmatchedIndices.length,
                  accentColor: settings.accentColor,
                ),
                IconButton(
                  icon: Icon(
                    group.expanded
                        ? Icons.expand_less
                        : Icons.expand_more,
                    size: 18,
                  ),
                  onPressed: () => group.expanded
                      ? setState(() => group.expanded = false)
                      : _expandGroup(gi),
                  tooltip: group.expanded
                      ? 'Use shared title'
                      : 'Edit individually',
                  padding: const EdgeInsets.all(4),
                  constraints: const BoxConstraints(),
                ),
              ],
            ],
          ),
          // Per-file overrides (visible only when expanded)
          if (isMulti && group.expanded)
            ...List.generate(group.unmatchedIndices.length, (j) {
              final fileIdx = group.unmatchedIndices[j];
              return Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    const SizedBox(width: 20),
                    Icon(
                      Icons.subdirectory_arrow_right,
                      size: 14,
                      color: Theme.of(context)
                          .colorScheme
                          .onSurface
                          .withAlpha(100),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: TextField(
                        controller: group.perFileControllers[j],
                        style: Theme.of(context).textTheme.bodySmall,
                        decoration: _inputDecoration(
                          context,
                          settings,
                          hint: widget.unmatched[fileIdx].fileName,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  InputDecoration _inputDecoration(
    BuildContext context,
    SettingsService settings, {
    required String hint,
  }) =>
      InputDecoration(
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        hintText: hint,
        hintStyle: TextStyle(
          fontSize: 11,
          color: Theme.of(context).colorScheme.onSurface.withAlpha(80),
        ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: BorderSide(color: settings.accentColor, width: 1.5),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: BorderSide(
            color: Theme.of(context).colorScheme.outline.withAlpha(60),
          ),
        ),
      );
}
