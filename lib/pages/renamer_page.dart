import 'dart:async';
import 'package:flutter/material.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:cross_file/cross_file.dart';
import 'package:provider/provider.dart';
import '../services/settings_service.dart';
import '../services/file_state_service.dart';
import '../backend/media_record.dart';
import '../backend/match_result.dart';
import '../backend/core_backend.dart';
import '../widgets/inline_metadata_editor.dart';
import '../widgets/cover_picker_modal.dart';
import '../widgets/media_type_toggle.dart';
import '../widgets/search_all_dialog.dart';
import '../widgets/season_cover_dialog.dart';
import '../theme/app_theme.dart';
import '../utils/http_client.dart';
import '../utils/snackbar_helper.dart';
import 'package:path/path.dart' as p;

class RenamerPage extends StatefulWidget {
  const RenamerPage({super.key});

  @override
  State<RenamerPage> createState() => _RenamerPageState();
}

class _RenamerPageState extends State<RenamerPage>
    with AutomaticKeepAliveClientMixin {
  // Files are tracked by record, not by position, so removing one never moves
  // the state of another.
  MediaRecord? _expanded;
  final Set<MediaRecord> _applying = {};

  /// Keeps the list, scroll position and open editor when switching tabs.
  @override
  bool get wantKeepAlive => true;

  Future<void> _pickFiles(BuildContext context) async {
    final result = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (result == null || !context.mounted) return;
    await _addFiles(context,
        [for (final path in result.paths) if (path != null) XFile(path)]);
  }

  /// Adds picked or dropped files and says what happened.
  Future<void> _addFiles(BuildContext context, List<XFile> files) async {
    final fileState = context.read<FileStateService>();
    final settings = context.read<SettingsService>();
    if (fileState.isLoading) {
      SnackbarHelper.showWarning(
          context, 'Please wait until the current task is finished.');
      return;
    }
    final result = await fileState.addFiles(files, settings: settings);
    if (result.added > 0) {
      unawaited(fileState.extractCoversInBackground(settings: settings));
    }
    if (!context.mounted || result.added == 0) return;
    final known = result.withMetadata > 0
        ? ' (${result.withMetadata} with existing info)'
        : '';
    SnackbarHelper.showSuccess(context,
        'Added ${result.added} file${result.added == 1 ? '' : 's'}$known');
  }

  void _toggleExpanded(MediaRecord record) =>
      setState(() => _expanded = _expanded == record ? null : record);

  Future<void> _searchAll(BuildContext context) async {
    final fileState = context.read<FileStateService>();
    final settings = context.read<SettingsService>();
    if (!settings.hasAnyMetadataKey) {
      SnackbarHelper.showWarning(context, _needsKeyText);
      return;
    }
    final files = fileState.inputFiles;
    final open = [
      for (var i = 0; i < files.length; i++)
        if (!files[i].isRenamed) i,
    ];
    if (open.isEmpty) {
      SnackbarHelper.showInfo(context, 'Every file has already been applied.');
      return;
    }

    final choice = await showDialog<SearchAllChoice>(
      context: context,
      builder: (_) => SearchAllDialog(
        unmatched: [for (final i in open) files[i]],
        types: [for (final i in open) fileState.typeOf(i)],
        initialSource: settings.metadataSource,
      ),
    );
    if (choice == null || !mounted) return;

    setState(() => _expanded = null);
    final summary = await fileState.searchAll(choice.requests, settings,
        source: choice.source);
    if (!context.mounted || summary.total == 0) return;
    if (summary.failed > 0) {
      SnackbarHelper.showFailure(context,
          '${summary.describe()}. Check your internet connection and API key.');
    } else if (summary.notFound > 0) {
      SnackbarHelper.showWarning(context,
          '${summary.describe()}. Try another title, or switch between Movie and Series.');
    } else {
      SnackbarHelper.showSuccess(context, summary.describe());
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final fileState = context.watch<FileStateService>();
    final settings = context.watch<SettingsService>();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final hasFiles = fileState.inputFiles.isNotEmpty;
    final hasUnrenamedFiles = fileState.inputFiles.any((f) => !f.isRenamed);
    final canRename =
        hasFiles && fileState.matchResults.isNotEmpty && hasUnrenamedFiles;

    return Stack(
      children: [
        // Main content - Full screen list
        DropTarget(
          onDragDone: (detail) => _addFiles(context, detail.files),
          child: ListView.builder(
            padding: const EdgeInsets.only(
              left: AppSpacing.md,
              right: AppSpacing.md,
              // Increased top padding to avoid intersection with the retractable tab bar
              top: AppDimensions.tabBarHeight + AppSpacing.md,
              bottom: 80, // Extra padding for floating buttons
            ),
            itemCount: fileState.inputFiles.length + 1, // +1 for add button
            itemBuilder: (context, index) {
              // Add Files Card (Inline)
              if (index == fileState.inputFiles.length) {
                return _buildAddFilesCard(context, isDark);
              }

              final input = fileState.inputFiles[index];
              MatchResult? output;
              if (index < fileState.matchResults.length) {
                output = fileState.matchResults[index];
              }

              bool isRenamed = input.isRenamed;
              bool isExpanded = _expanded == input;

              return Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: _buildFileCard(
                  context,
                  index,
                  input,
                  output,
                  isRenamed,
                  isExpanded,
                  fileState,
                ),
              );
            },
          ),
        ),

        // Floating Action Buttons (bottom right) - only when files exist
        if ((hasFiles || fileState.canUndo) &&
            !fileState.isLoading)
          Positioned(
            right: AppSpacing.md,
            bottom: AppSpacing.md,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Search All Button - only if there are files without metadata
                if (hasFiles) ...[
                  _buildMinimalIconButton(
                    context,
                    icon: Icons.cloud_download_outlined,
                    label: 'Search all',
                    tooltip: 'Look up every file that is not done yet',
                    onPressed: () => _searchAll(context),
                    isDark: isDark,
                    iconColor: settings.accentColor,
                  ),
                  const SizedBox(width: 8),
                ],

                // Season Covers Button — shown when episode files with season data are loaded
                if (hasFiles && _hasSeasonGroups(fileState)) ...[
                  _buildMinimalIconButton(
                    context,
                    icon: Icons.photo_album_outlined,
                    tooltip: 'Season Covers',
                    onPressed: () =>
                        _showSeasonCoverDialog(context, fileState, settings),
                    isDark: isDark,
                    iconColor: settings.accentColor,
                  ),
                  const SizedBox(width: 8),
                ],

                // Apply-mode toggles: Rename / Cover / Info
                if (hasFiles) ...[
                  _groupDivider(isDark),
                  _buildApplyToggle(
                    context,
                    icon: Icons.drive_file_rename_outline,
                    label: 'Rename',
                    isActive: settings.doRename,
                    activeTooltip: 'Files get their new names. Click to keep the current names.',
                    inactiveTooltip: 'File names stay as they are. Click to rename files.',
                    onTap: () => settings.setDoRename(!settings.doRename),
                    isDark: isDark,
                    accentColor: settings.accentColor,
                  ),
                  const SizedBox(width: 8),
                  _buildApplyToggle(
                    context,
                    icon: Icons.image_outlined,
                    label: 'Cover',
                    isActive: settings.doCover,
                    activeTooltip: 'The poster is saved into each file. Click to keep existing covers.',
                    inactiveTooltip: 'Existing covers are kept. Click to save the poster into each file.',
                    onTap: () => settings.setDoCover(!settings.doCover),
                    isDark: isDark,
                    accentColor: settings.accentColor,
                  ),
                  const SizedBox(width: 8),
                  _buildApplyToggle(
                    context,
                    icon: Icons.sell_outlined,
                    label: 'Info',
                    isActive: settings.doEmbedFields,
                    activeTooltip: 'Title, year, genres, cast and description are saved into each file. Click to leave them unchanged.',
                    inactiveTooltip: 'Info inside the files is left unchanged. Click to save title, genres, cast and more.',
                    onTap: () => settings.setDoEmbedFields(!settings.doEmbedFields),
                    isDark: isDark,
                    accentColor: settings.accentColor,
                  ),
                  const SizedBox(width: 8),
                ],

                // Apply All Button - only if there are files to apply
                if (canRename) ...[
                  _buildMinimalIconButton(
                    context,
                    icon: Icons.check,
                    label: 'Apply all',
                    tooltip: _applyTooltip(settings),
                    onPressed: () async {
                      setState(() => _expanded = null);
                      final settings = context.read<SettingsService>();
                      final summary =
                          await fileState.renameFiles(settings: settings);
                      // Count only files that were actually applied.
                      if (summary.episodesApplied > 0) {
                        unawaited(settings
                            .incrementTvShowMatches(summary.episodesApplied));
                      }
                      if (summary.moviesApplied > 0) {
                        unawaited(settings
                            .incrementMovieMatches(summary.moviesApplied));
                      }
                      if (!context.mounted) return;
                      final text = summary.describe();
                      if (summary.failed > 0) {
                        SnackbarHelper.showFailure(context,
                            '${summary.failed} of ${summary.total} file(s) could not be processed. Each file shows why.');
                      } else if (summary.warnings > 0 || summary.skipped > 0) {
                        SnackbarHelper.showWarning(context, text);
                      } else if (summary.total > 0) {
                        SnackbarHelper.showSuccess(context, text);
                      }
                    },
                    isDark: isDark,
                    isPrimary: true,
                    accentColor: settings.accentColor,
                  ),
                  const SizedBox(width: 8),
                ],

                if (hasFiles) _groupDivider(isDark),

                // Undo last rename batch (survives restarts)
                if (fileState.canUndo) ...[
                  _buildMinimalIconButton(
                    context,
                    icon: Icons.undo,
                    tooltip: 'Undo last rename (file names only)',
                    onPressed: () async {
                      final confirmed = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('Undo last rename?'),
                          content: const Text(
                              'Files from the last Apply get their previous names back. '
                              'Metadata and covers that were written stay in the files.'),
                          actions: [
                            TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: const Text('Cancel')),
                            FilledButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: const Text('Undo')),
                          ],
                        ),
                      );
                      if (confirmed != true || !context.mounted) return;
                      setState(() => _expanded = null);
                      final r = fileState.undo();
                      if (r.failed > 0) {
                        SnackbarHelper.showFailure(context,
                            'Restored ${r.restored} name(s). ${r.failed} file(s) could not be restored — they were moved, deleted or are open in another program.');
                      } else {
                        SnackbarHelper.showSuccess(
                            context, 'Restored ${r.restored} file name(s)');
                      }
                    },
                    isDark: isDark,
                    iconColor: settings.accentColor,
                  ),
                  const SizedBox(width: 8),
                ],

                // Clear All Button
                if (hasFiles)
                  _buildMinimalIconButton(
                    context,
                    icon: Icons.close,
                    tooltip: 'Clear All',
                    onPressed: () {
                      setState(() => _expanded = null);
                      fileState.clearAll();
                    },
                    isDark: isDark,
                    isDestructive: false, // Make it grey instead of red
                  ),
              ],
            ),
          ),

        // Progress indicator — replaces the corner spinner
        if (fileState.isLoading)
          Positioned(
            left: AppSpacing.md,
            right: AppSpacing.md,
            bottom: AppSpacing.md,
            child: _buildProgressBar(context, fileState, settings, isDark),
          ),

        // Loading Overlay when adding files
        if (fileState.isAddingFiles)
          Positioned.fill(
            child: Container(
              color: (isDark
                      ? AppColors.darkBackground
                      : AppColors.lightBackground)
                  .withAlpha(200),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 32,
                    vertical: 24,
                  ),
                  decoration: BoxDecoration(
                    color:
                        isDark ? AppColors.darkSurface : AppColors.lightSurface,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: isDark
                        ? AppTheme.darkCardShadow
                        : AppTheme.lightCardShadow,
                    border: Border.all(
                      color: settings.accentColor.withAlpha(75),
                      width: 1.5,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 40,
                        height: 40,
                        child: CircularProgressIndicator(
                          strokeWidth: 3,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            settings.accentColor,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Loading files...',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Reading metadata',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: isDark
                                  ? AppColors.darkTextSecondary
                                  : AppColors.lightTextSecondary,
                            ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildProgressBar(
    BuildContext context,
    FileStateService fileState,
    SettingsService settings,
    bool isDark,
  ) {
    final isApplying = fileState.applyTotal > 0;
    final double? progress;
    final String label;

    if (fileState.isSearching) {
      label = 'Searching '
          '(${fileState.searchProgress} / ${fileState.searchTotal})';
      progress = fileState.searchProgress / fileState.searchTotal;
    } else if (isApplying) {
      label = 'Applying '
          '(${fileState.applyProgress} / ${fileState.applyTotal})';
      progress = fileState.applyProgress / fileState.applyTotal;
    } else {
      label = 'Loading…';
      progress = null;
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: settings.accentColor.withAlpha(80)),
        boxShadow: isDark ? AppTheme.darkCardShadow : AppTheme.lightCardShadow,
      ),
      child: Row(
        children: [
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation<Color>(settings.accentColor),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 5),
                LinearProgressIndicator(
                  value: progress,
                  backgroundColor: Theme.of(context)
                      .colorScheme
                      .surfaceContainerHighest,
                  valueColor:
                      AlwaysStoppedAnimation<Color>(settings.accentColor),
                  borderRadius: BorderRadius.circular(2),
                  minHeight: 3,
                ),
              ],
            ),
          ),
          if (progress != null) ...[
            const SizedBox(width: 12),
            Text(
              '${(progress * 100).round()}%',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: settings.accentColor,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Builds a minimal icon button for the floating action area
  Widget _buildMinimalIconButton(
    BuildContext context, {
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
    required bool isDark,
    bool isPrimary = false,
    bool isDestructive = false,
    Color? accentColor,
    Color? iconColor,
    String? label,
  }) {
    final Color buttonColor = isPrimary
        ? (accentColor ?? Theme.of(context).colorScheme.primary)
        : (isDestructive
            ? AppColors.lightDanger
            : (isDark
                ? AppColors.darkTextSecondary
                : AppColors.lightTextSecondary));

    final Color effectiveIconColor =
        iconColor ?? (isPrimary ? Colors.white : buttonColor);

    final Color bgColor = isPrimary
        ? buttonColor
        : (isDark ? AppColors.darkSurface : AppColors.lightSurface);

    return Tooltip(
      message: tooltip,
      child: Material(
        color: bgColor,
        borderRadius: BorderRadius.circular(10),
        elevation: isPrimary ? 2 : 1,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            width: label == null ? 40 : null,
            height: 40,
            padding: label == null
                ? null
                : const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: isPrimary
                  ? null
                  : Border.all(
                      color:
                          isDark ? AppColors.darkBorder : AppColors.lightBorder,
                    ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 20, color: effectiveIconColor),
                if (label != null) ...[
                  const SizedBox(width: 6),
                  Text(label,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: effectiveIconColor)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Reusable toggle button for apply-mode flags (rename / cover / fields).
  Widget _buildApplyToggle(
    BuildContext context, {
    required IconData icon,
    required String label,
    required bool isActive,
    required String activeTooltip,
    required String inactiveTooltip,
    required VoidCallback onTap,
    required bool isDark,
    required Color accentColor,
  }) {
    final bgColor = isActive ? accentColor.withOpacity(0.15) : (isDark ? AppColors.darkSurface : AppColors.lightSurface);
    final fgColor = isActive ? accentColor : (isDark ? AppColors.darkTextTertiary : AppColors.lightTextTertiary);

    return Tooltip(
      message: isActive ? activeTooltip : inactiveTooltip,
      child: Material(
        color: bgColor,
        borderRadius: BorderRadius.circular(10),
        elevation: 1,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                  color: isActive
                      ? accentColor.withOpacity(0.5)
                      : (isDark ? AppColors.darkBorder : AppColors.lightBorder)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(isActive ? Icons.check_box : Icons.check_box_outline_blank,
                    size: 16, color: fgColor),
                const SizedBox(width: 6),
                Icon(icon, size: 16, color: fgColor),
                const SizedBox(width: 4),
                Text(label,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: fgColor,
                        decoration: isActive ? null : TextDecoration.lineThrough)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _groupDivider(bool isDark) => Container(
        width: 1,
        height: 24,
        margin: const EdgeInsets.only(right: 8),
        color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
      );

  /// Builds the Apply All button tooltip summarising which operations are enabled.
  String _applyTooltip(SettingsService settings) {
    final ops = [
      if (settings.doRename) 'rename',
      if (settings.doCover) 'cover',
      if (settings.doEmbedFields) 'info',
    ];
    if (ops.isEmpty) return 'Nothing is selected — turn on Rename, Cover or Info first';
    return 'Apply to every file that is not done yet: ${ops.join(', ')}';
  }

  // Inline Add Files Card
  Widget _buildAddFilesCard(BuildContext context, bool isDark) {
    return Card(
      elevation: 0,
      color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimensions.cardBorderRadius),
        side: BorderSide(
          color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
          width: 1,
          style: BorderStyle.solid,
        ),
      ),
      child: InkWell(
        onTap: () => _pickFiles(context),
        borderRadius: BorderRadius.circular(AppDimensions.cardBorderRadius),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.add_circle_outline,
                size: 24,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: AppSpacing.sm),
              Text(
                "Add Files",
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Text(
                "or drop here",
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: isDark
                          ? AppColors.darkTextTertiary
                          : AppColors.lightTextTertiary,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFileCard(
    BuildContext context,
    int index,
    MediaRecord input,
    MatchResult? output,
    bool isRenamed,
    bool isExpanded,
    FileStateService fileState,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final settings = context.read<SettingsService>();

    return Card(
      elevation: isExpanded ? 2 : 0,
      color: isRenamed
          ? AppColors.lightSuccess.withOpacity(0.1)
          : (isDark ? AppColors.darkSurface : AppColors.lightSurface),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimensions.cardBorderRadius),
        side: BorderSide(
          color: isRenamed
              ? AppColors.lightSuccess.withOpacity(0.3)
              : (isDark ? AppColors.darkBorder : AppColors.lightBorder),
          width: 1,
        ),
      ),
      child: Column(
        children: [
          // Main Row
          InkWell(
            onTap: () => _toggleExpanded(input),
            borderRadius: BorderRadius.circular(AppDimensions.cardBorderRadius),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  _CoverThumb(
                      match: output,
                      // A new poster is only a preview while Cover is off.
                      previewOnly: !isRenamed &&
                          !settings.doCover &&
                          (output?.posterUrl?.isNotEmpty ?? false),
                    ),

                  // File Info (Left side)
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          input.fileName,
                          style:
                              Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: isRenamed
                                        ? (isDark
                                            ? AppColors.darkTextTertiary
                                            : AppColors.lightTextTertiary)
                                        : (isDark
                                            ? AppColors.darkTextPrimary
                                            : AppColors.lightTextPrimary),
                                  ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        if (output != null &&
                            output.title != null &&
                            output.title!.isNotEmpty)
                          Text(
                            _buildMetadataPreview(output, seasonDigits: settings.seasonDigits, episodeDigits: settings.episodeDigits),
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      fontSize: 12,
                                      color: isDark
                                          ? AppColors.darkTextSecondary
                                          : AppColors.lightTextSecondary,
                                    ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          )
                        else
                          Text(
                            "No info yet • Search online or click to edit",
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      fontSize: 12,
                                      color: isDark
                                          ? AppColors.darkTextTertiary
                                          : AppColors.lightTextTertiary,
                                      fontStyle: FontStyle.italic,
                                    ),
                          ),
                      ],
                    ),
                  ),

                  const SizedBox(width: AppSpacing.sm),
                  SizedBox(
                    width: 62,
                    child: MediaTypeChip(
                      type: fileState.typeOf(index),
                      color: isDark
                          ? AppColors.darkTextSecondary
                          : AppColors.lightTextSecondary,
                    ),
                  ),

                  // Arrow Icon - always forward arrow for consistency
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8.0),
                    child: Icon(
                      Icons.arrow_forward,
                      size: 20,
                      color: isDark
                          ? AppColors.darkTextTertiary
                          : AppColors.lightTextTertiary,
                    ),
                  ),

                  const SizedBox(width: AppSpacing.sm),

                  // Output Name (Right side)
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          isRenamed
                              ? p.basename(input.renamedPath!)
                              : (output != null && output.newName.isNotEmpty
                                  ? output.newName
                                  : 'No new name yet'),
                          style:
                              Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: isRenamed
                                        ? AppColors.lightSuccess
                                        : (output?.newName.isNotEmpty ?? false)
                                            ? Theme.of(context)
                                                .colorScheme
                                                .primary
                                            : (isDark
                                                ? AppColors.darkTextSecondary
                                                : AppColors.lightTextSecondary),
                                  ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        // Subheader with metadata preview
                        if (output != null &&
                            output.title != null &&
                            output.title!.isNotEmpty)
                          Text(
                            _buildMetadataPreview(output, seasonDigits: settings.seasonDigits, episodeDigits: settings.episodeDigits),
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
                                  fontSize: 12,
                                  color: isRenamed
                                      ? AppColors.lightSuccess.withOpacity(0.7)
                                      : (isDark
                                          ? AppColors.darkTextSecondary
                                          : AppColors.lightTextSecondary),
                                ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          )
                        else
                          Text(
                            isRenamed ? "Completed" : "Search for this file first",
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      fontSize: 12,
                                      color: isDark
                                          ? AppColors.darkTextTertiary
                                          : AppColors.lightTextTertiary,
                                      fontStyle: FontStyle.italic,
                                    ),
                          ),
                        if (input.outcome != null)
                          _OutcomeLine(outcome: input.outcome!, isDark: isDark),
                      ],
                    ),
                  ),

                  // Search/Fix Match Button - shows different icon for auto-matched files
                  IconButton(
                    icon: Icon(
                      input.autoMatched
                          ? Icons.change_circle_outlined
                          : Icons.cloud_download_outlined,
                      size: 20,
                    ),
                    color: settings.accentColor,
                    onPressed: () =>
                        _showSearchModal(context, index, fileState, settings),
                    tooltip: input.autoMatched
                        ? "Fix Match - Select different result"
                        : "Search online metadata",
                  ),

                  // Apply Button (checkmark - shows spinner when processing, green when done)
                  _buildApplyButton(context, index, input, fileState),

                  // Delete Button
                  IconButton(
                    icon: const Icon(Icons.close, size: 20),
                    color: isDark
                        ? AppColors.darkTextSecondary
                        : AppColors.lightTextSecondary,
                    onPressed: () {
                      if (isExpanded) _toggleExpanded(input);
                      fileState.removeFileAt(index);
                    },
                    tooltip: "Remove",
                  ),
                ],
              ),
            ),
          ),

          // Expanded Metadata Editor
          if (isExpanded)
            InlineMetadataEditor(
              key: ObjectKey(input),
              originalName: input.fileName,
              initialResult: output ?? MatchResult(newName: input.fileName),
              onSave: (newResult) {
                fileState.updateManualMatch(index, newResult);
              },
              onCancel: () => _toggleExpanded(input),
              onRename: (MatchResult result) async {
                fileState.updateManualMatch(index, result);
                final settings = context.read<SettingsService>();
                final success =
                    await fileState.renameSingleFile(index, settings: settings);
                if (!context.mounted) return;
                setState(() => _expanded = null);
                if (success) {
                  if (result.type == 'episode') {
                    unawaited(settings.incrementTvShowMatches(1));
                  } else if (result.type == 'movie') {
                    unawaited(settings.incrementMovieMatches(1));
                  }
                }
                _showOutcomeSnackbar(context, fileState, index);
              },
            ),
        ],
      ),
    );
  }

  static const _needsKeyText =
      'To search, add a free API key in Settings › Metadata Lookup.';

  /// Snackbar for a single-file Apply, using that file's outcome message.
  void _showOutcomeSnackbar(
      BuildContext context, FileStateService fileState, int index) {
    final outcome = index < fileState.inputFiles.length
        ? fileState.inputFiles[index].outcome
        : null;
    if (outcome == null) {
      SnackbarHelper.showFailure(context, 'This file could not be processed.');
      return;
    }
    switch (outcome.status) {
      case ApplyStatus.done:
        SnackbarHelper.showSuccess(context, outcome.message);
      case ApplyStatus.warning:
      case ApplyStatus.skipped:
        SnackbarHelper.showWarning(context, outcome.message);
      case ApplyStatus.failed:
        SnackbarHelper.showFailure(context, outcome.message);
    }
  }

  String _buildMetadataPreview(MatchResult output, {int seasonDigits = 2, int episodeDigits = 2}) {
    if (output.type == 'episode') {
      String season = output.season != null
          ? 'S${output.season.toString().padLeft(seasonDigits, '0')}'
          : 'S??';
      String episode = output.episode != null
          ? 'E${output.episode.toString().padLeft(episodeDigits, '0')}'
          : 'E??';
      String year = output.year != null ? ' • ${output.year}' : '';
      return "${output.title ?? 'Unknown'} • $season$episode$year";
    } else {
      String year = output.year != null ? ' • ${output.year}' : '';
      String genres = output.genres != null && output.genres!.isNotEmpty
          ? ' • ${output.genres!.take(2).join(', ')}'
          : '';
      return "${output.title ?? 'Unknown Movie'}$year$genres";
    }
  }

  /// Builds the apply button (checkmark icon)
  /// Shows spinner when processing, green checkmark when done
  Widget _buildApplyButton(
    BuildContext context,
    int index,
    MediaRecord input,
    FileStateService fileState,
  ) {
    final isRenamed = input.isRenamed;
    final settings = context.read<SettingsService>();

    // Show green checkmark when successfully renamed
    if (isRenamed) {
      return IconButton(
        icon: const Icon(Icons.check_circle, size: 20),
        color: AppColors.lightSuccess,
        onPressed: null,
        tooltip: "Applied successfully",
      );
    }

    // Show spinner when processing
    if (_applying.contains(input)) {
      return SizedBox(
        width: 40,
        height: 40,
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation<Color>(
                Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
        ),
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final Color iconColor =
        isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;

    // Show checkmark to apply
    return IconButton(
      icon: const Icon(Icons.check, size: 20),
      color: iconColor,
      onPressed: () async {
        setState(() => _applying.add(input));

        final success =
            await fileState.renameSingleFile(index, settings: settings);

        if (!context.mounted) return;

        setState(() => _applying.remove(input));

        if (success && index < fileState.matchResults.length) {
          // Increment statistics for successfully applied files
          final output = fileState.matchResults[index];
          if (output.type == 'episode') {
            unawaited(settings.incrementTvShowMatches(1));
          } else if (output.type == 'movie') {
            unawaited(settings.incrementMovieMatches(1));
          }
        }
        _showOutcomeSnackbar(context, fileState, index);
      },
      tooltip: "Apply metadata to file",
    );
  }

  /// Search or "Fix match" for one file.
  Future<void> _showSearchModal(BuildContext context, int index,
      FileStateService fileState, SettingsService settings) async {
    if (!settings.hasAnyMetadataKey) {
      SnackbarHelper.showWarning(context, _needsKeyText);
      return;
    }
    final input = fileState.inputFiles[index];
    final current = index < fileState.matchResults.length
        ? fileState.matchResults[index]
        : null;

    await showDialog(
      context: context,
      builder: (_) => SearchResultsPickerModal(
        searchResults: current?.searchResults ?? const [],
        currentResult: current,
        initialQuery: input.title ?? input.fileName,
        type: fileState.typeOf(index),
        season: current?.season ?? input.season,
        episode: current?.episode ?? input.episode,
        year: input.year,
        onSelected: (selected, results) => _applySelectedMatch(
            input, selected, results, fileState, settings),
      ),
    );
  }

  /// Uses [selected] for [input]: downloads its poster and builds the name.
  Future<void> _applySelectedMatch(
    MediaRecord input,
    MatchResult selected,
    List<MatchResult> results,
    FileStateService fileState,
    SettingsService settings,
  ) async {
    final cover = await ApiClient.getImageBytes(selected.posterUrl ?? '');
    final index = fileState.inputFiles.indexOf(input);
    if (index < 0) return; // removed while the poster was loading
    if (input.isRenamed) fileState.resetRenamedStatus(index);
    fileState.inputFiles[index]
      ..autoMatched = false
      ..outcome = null;
    fileState.updateManualMatch(
      index,
      selected.copyWith(
        coverBytes: cover,
        newName: CoreBackend.formatFileName(
          selected,
          extension: input.container,
          seriesFormat: settings.seriesFormat,
          movieFormat: settings.movieFormat,
          seasonDigits: settings.seasonDigits,
          episodeDigits: settings.episodeDigits,
        ),
        searchResults: results,
      ),
    );
  }

  bool _hasSeasonGroups(FileStateService fileState) =>
      fileState.matchResults
          .any((r) => r.type == 'episode' && r.season != null && r.title != null);

  void _showSeasonCoverDialog(
    BuildContext context,
    FileStateService fileState,
    SettingsService settings,
  ) {
    // Group episode files by normalised (series title, season) key
    final Map<String, SeasonGroup> groupMap = {};
    for (int i = 0; i < fileState.matchResults.length; i++) {
      final r = fileState.matchResults[i];
      if (r.type != 'episode' || r.title == null) continue;
      final key = '${r.title!.toLowerCase().trim()}___${r.season ?? -1}';
      groupMap.putIfAbsent(
        key,
        () => SeasonGroup(
          seriesTitle: r.title!,
          season: r.season,
          tmdbId: r.tmdbId,
          fileIndices: [],
          episode: r.episode,
          currentCoverBytes: r.coverBytes,
          currentPosterUrl: r.posterUrl,
        ),
      );
      groupMap[key]!.fileIndices.add(i);
      // Capture a tmdbId from any file in the group if the first didn't have one
      if (groupMap[key]!.tmdbId == null && r.tmdbId != null) {
        groupMap[key]!.tmdbId = r.tmdbId;
      }
    }

    if (groupMap.isEmpty) return;

    final groups = groupMap.values.toList()
      ..sort((a, b) {
        final t = a.seriesTitle.compareTo(b.seriesTitle);
        return t != 0 ? t : (a.season ?? 0).compareTo(b.season ?? 0);
      });

    showDialog(
      context: context,
      builder: (_) => SeasonCoverDialog(
        groups: groups,
        onApply: (updated) {
          for (final group in updated) {
            if (group.pendingCoverBytes == null) continue;
            for (final idx in group.fileIndices) {
              if (idx < fileState.matchResults.length) {
                fileState.updateManualMatch(
                  idx,
                  fileState.matchResults[idx].copyWith(
                    coverBytes: group.pendingCoverBytes,
                  ),
                );
              }
            }
          }
        },
      ),
    );
  }
}

/// One-line result of the last Apply for a file (icon + message).
class _OutcomeLine extends StatelessWidget {
  final ApplyOutcome outcome;
  final bool isDark;
  const _OutcomeLine({required this.outcome, required this.isDark});

  @override
  Widget build(BuildContext context) {
    final (IconData icon, Color color) = switch (outcome.status) {
      ApplyStatus.done => (Icons.check_circle_outline, AppColors.lightSuccess),
      ApplyStatus.warning => (Icons.info_outline,
          isDark ? AppColors.darkWarning : const Color(0xFFB7791F)),
      ApplyStatus.failed => (Icons.error_outline, AppColors.lightDanger),
      ApplyStatus.skipped => (Icons.remove_circle_outline,
          isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary),
    };
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Tooltip(
        message: outcome.message,
        waitDuration: const Duration(milliseconds: 400),
        child: Row(
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                outcome.message,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(fontSize: 12, color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Small poster on a file card.
class _CoverThumb extends StatelessWidget {
  final MatchResult? match;

  /// The poster is shown but won't be saved (the Cover switch is off).
  final bool previewOnly;
  const _CoverThumb({required this.match, required this.previewOnly});

  @override
  Widget build(BuildContext context) {
    final cover = match?.coverBytes;
    final url = match?.posterUrl ?? '';
    final colors = Theme.of(context).colorScheme;
    Widget broken(BuildContext _, Object __, StackTrace? ___) =>
        const Icon(Icons.broken_image, size: 20);
    // Decoded at thumbnail size: full posters add up in a long list.
    final height = (60 * MediaQuery.devicePixelRatioOf(context)).round();
    final image = cover != null
        ? Image.memory(cover,
            fit: BoxFit.cover,
            cacheHeight: height,
            gaplessPlayback: true,
            errorBuilder: broken)
        : url.startsWith('http')
            ? Image.network(url,
                fit: BoxFit.cover, cacheHeight: height, errorBuilder: broken)
            // Same size without a cover, so the rows line up.
            : ColoredBox(
                color: colors.onSurface.withAlpha(12),
                child: Icon(Icons.image_outlined,
                    size: 18, color: colors.onSurface.withAlpha(70)));
    final thumb = ClipRRect(
      borderRadius: BorderRadius.circular(AppDimensions.inputBorderRadius),
      child: SizedBox(
        width: 40,
        height: 60,
        child: !previewOnly
            ? image
            : Stack(
                fit: StackFit.expand,
                children: [
                  Opacity(opacity: 0.35, child: image),
                  const Icon(Icons.hide_image_outlined, size: 20),
                ],
              ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(right: AppSpacing.sm),
      child: previewOnly
          ? Tooltip(
              message: 'Cover is off: the file keeps the cover it has now',
              child: thumb)
          : thumb,
    );
  }
}
