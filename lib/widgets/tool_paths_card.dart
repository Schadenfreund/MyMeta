import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../core/app_log.dart';
import '../services/settings_service.dart';
import '../services/tool_downloader_service.dart';
import '../theme/app_theme.dart';
import '../utils/snackbar_helper.dart';
import 'app_card.dart';

/// Settings card for the external tools: status, one-click install, and
/// optional custom folders.
class ToolPathsCard extends StatefulWidget {
  const ToolPathsCard({super.key});

  @override
  State<ToolPathsCard> createState() => _ToolPathsCardState();
}

class _ToolInfo {
  final String key; // downloader key
  final String name;
  final String purpose;
  final bool required;
  const _ToolInfo(this.key, this.name, this.purpose, {this.required = false});
}

const _tools = [
  _ToolInfo('ffmpeg', 'FFmpeg',
      'Required. Reads your files and checks every result before it is saved.',
      required: true),
  _ToolInfo('mkvpropedit', 'MKVToolNix',
      'Recommended for MKV files — edits them in seconds without copying.'),
  _ToolInfo('atomicparsley', 'AtomicParsley',
      'Recommended for MP4 files — writes artwork, genres and cast.'),
];

class _ToolPathsCardState extends State<ToolPathsCard> {
  bool _installing = false;
  String? _installError;
  bool _installDone = false;
  final Map<String, double> _progress = {};
  final Map<String, String> _status = {};

  bool _available(SettingsService s, String key) => switch (key) {
        'ffmpeg' => s.isFFmpegAvailable,
        'mkvpropedit' => s.isMkvpropeditAvailable,
        _ => s.isAtomicParsleyAvailable,
      };

  String _customPath(SettingsService s, String key) => switch (key) {
        'ffmpeg' => s.ffmpegPath,
        'mkvpropedit' => s.mkvpropeditPath,
        _ => s.atomicparsleyPath,
      };

  Future<void> _setPath(SettingsService s, String key, String path) => switch (key) {
        'ffmpeg' => s.setFFmpegPath(path),
        'mkvpropedit' => s.setMkvpropeditPath(path),
        _ => s.setAtomicParsleyPath(path),
      };

  String _url(SettingsService s, String key) => switch (key) {
        'ffmpeg' => s.ffmpegUrl,
        'mkvpropedit' => s.mkvtoolnixUrl,
        _ => s.atomicParsleyUrl,
      };

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsService>();
    final ffmpegOk = s.isFFmpegAvailable;
    final missing = _tools.where((t) => !_available(s, t.key)).toList();

    final summary = _tools
        .map((t) => '${t.name} ${_available(s, t.key) ? '✓' : '—'}')
        .join('   ·   ');

    return AppCard(
      title: 'Tools',
      icon: Icons.build_outlined,
      description: 'Free programs MyMeta uses to write into your video files',
      accentColor: s.accentColor,
      collapsible: true,
      initiallyExpanded: !ffmpegOk,
      summary: summary,
      status: AppStatusChip(
        label: !ffmpegOk
            ? 'Setup needed'
            : (missing.isEmpty ? 'All installed' : 'Ready'),
        ok: ffmpegOk,
      ),
      children: [
        if (missing.isNotEmpty || _installing || _installDone || _installError != null) ...[
          _InstallBanner(
            missingNames: missing.map((t) => t.name).toList(),
            installing: _installing,
            done: _installDone,
            error: _installError,
            progress: _progress,
            status: _status,
            accent: s.accentColor,
            onInstall: () => _install(s, missing),
            onDismiss: () => setState(() {
              _installDone = false;
              _installError = null;
            }),
          ),
          const AppCardDivider(),
        ],
        for (final t in _tools) ...[
          _ToolRow(
            info: t,
            available: _available(s, t.key),
            customPath: _customPath(s, t.key),
            accent: s.accentColor,
            onChoose: () async {
              final dir = await FilePicker.platform.getDirectoryPath(
                  dialogTitle: 'Choose the folder that contains ${t.name}');
              if (dir != null) await _setPath(s, t.key, dir);
            },
            onClear: () => _setPath(s, t.key, ''),
          ),
          if (t != _tools.last) const SizedBox(height: AppSpacing.md),
        ],
        const AppCardDivider(),
        _AdvancedSources(settings: s),
      ],
    );
  }

  Future<void> _install(SettingsService s, List<_ToolInfo> tools) async {
    setState(() {
      _installing = true;
      _installDone = false;
      _installError = null;
      _progress.clear();
      _status.clear();
    });
    final failed = <String>[];
    for (final t in tools) {
      setState(() {
        _status[t.key] = 'Starting…';
        _progress[t.key] = 0;
      });
      try {
        final ok = await ToolDownloaderService.downloadTool(
            t.key, _url(s, t.key), progressCallback: (done, total, status) {
          if (!mounted) return;
          setState(() {
            _progress[t.key] = total > 0 ? done / total : 0;
            _status[t.key] = status;
          });
        });
        if (!ok) throw StateError('downloader reported failure');
        final exe = await ToolDownloaderService.getToolPath(t.key);
        if (exe != null) await _setPath(s, t.key, p.dirname(exe));
        if (mounted) {
          setState(() {
            _progress[t.key] = 1;
            _status[t.key] = 'Installed';
          });
        }
      } catch (e, st) {
        AppLog.error('Installing ${t.name} failed', e, st);
        failed.add(t.name);
        if (mounted) setState(() => _status[t.key] = 'Failed');
      }
    }
    await s.checkToolAvailability();
    if (!mounted) return;
    setState(() {
      _installing = false;
      if (failed.isEmpty) {
        _installDone = true;
      } else {
        _installError = 'Could not install ${failed.join(' and ')}. '
            'Check your internet connection and try again.';
      }
    });
    if (failed.isNotEmpty) {
      SnackbarHelper.showFailure(
          context, 'Could not install ${failed.join(' and ')}.');
    }
  }
}

class _InstallBanner extends StatelessWidget {
  final List<String> missingNames;
  final bool installing;
  final bool done;
  final String? error;
  final Map<String, double> progress;
  final Map<String, String> status;
  final Color accent;
  final VoidCallback onInstall;
  final VoidCallback onDismiss;

  const _InstallBanner({
    required this.missingNames,
    required this.installing,
    required this.done,
    required this.error,
    required this.progress,
    required this.status,
    required this.accent,
    required this.onInstall,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final Color color = error != null
        ? AppColors.lightDanger
        : (done ? AppColors.lightSuccess : accent);

    Widget body;
    if (installing) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Installing…',
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: AppSpacing.sm),
          for (final key in progress.keys) ...[
            Text('${_tools.firstWhere((t) => t.key == key).name} — ${status[key] ?? ''}',
                style: theme.textTheme.bodySmall),
            const SizedBox(height: 4),
            LinearProgressIndicator(
              value: progress[key],
              minHeight: 5,
              borderRadius: BorderRadius.circular(3),
              valueColor: AlwaysStoppedAnimation(accent),
              backgroundColor: accent.withOpacity(0.15),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
        ],
      );
    } else if (error != null || done) {
      body = Row(
        children: [
          Icon(error != null ? Icons.error_outline : Icons.check_circle, color: color),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(error ?? 'Tools installed. You are ready to go.',
                style: theme.textTheme.bodyMedium),
          ),
          IconButton(
              onPressed: onDismiss,
              icon: const Icon(Icons.close, size: 18),
              tooltip: 'Dismiss'),
        ],
      );
    } else {
      body = Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Install ${missingNames.join(', ')}',
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(
                  'One click downloads them into MyMeta\'s own folder. '
                  'Nothing is installed on Windows itself.',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          FilledButton.icon(
            onPressed: onInstall,
            icon: const Icon(Icons.download, size: 18),
            label: const Text('Install'),
            style: FilledButton.styleFrom(backgroundColor: accent),
          ),
        ],
      );
    }

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: color.withOpacity(0.07),
        borderRadius: BorderRadius.circular(AppDimensions.inputBorderRadius),
        border: Border.all(color: color.withOpacity(0.25)),
      ),
      child: body,
    );
  }
}

class _ToolRow extends StatelessWidget {
  final _ToolInfo info;
  final bool available;
  final String customPath;
  final Color accent;
  final VoidCallback onChoose;
  final VoidCallback onClear;

  const _ToolRow({
    required this.info,
    required this.available,
    required this.customPath,
    required this.accent,
    required this.onChoose,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final secondary =
        isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;

    final String location;
    if (customPath.isNotEmpty) {
      location = available ? customPath : 'Not found in $customPath';
    } else {
      location = available ? 'Installed in MyMeta\'s folder' : 'Not installed';
    }
    final statusColor = available
        ? AppColors.lightSuccess
        : (info.required ? AppColors.lightDanger : secondary);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(
            available ? Icons.check_circle : Icons.radio_button_unchecked,
            size: 18,
            color: statusColor,
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(info.name,
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(info.purpose,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: secondary, fontSize: 12)),
              const SizedBox(height: 2),
              Text(location,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                      color: statusColor, fontSize: 11.5)),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        TextButton(
          onPressed: onChoose,
          style: TextButton.styleFrom(foregroundColor: accent),
          child: const Text('Choose folder…'),
        ),
        if (customPath.isNotEmpty)
          IconButton(
            onPressed: onClear,
            icon: const Icon(Icons.close, size: 18),
            tooltip: 'Use the default location again',
          ),
      ],
    );
  }
}

/// Download sources — rarely needed, so tucked away.
class _AdvancedSources extends StatelessWidget {
  final SettingsService settings;
  const _AdvancedSources({required this.settings});

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: AppSpacing.sm),
        title: Text('Advanced: download sources',
            style: Theme.of(context).textTheme.titleSmall),
        subtitle: Text(
          'Only change these if a download link stops working.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        children: [
          _UrlField(label: 'FFmpeg', value: settings.ffmpegUrl, onChanged: settings.setFFmpegUrl),
          _UrlField(label: 'MKVToolNix', value: settings.mkvtoolnixUrl, onChanged: settings.setMkvtoolnixUrl),
          _UrlField(label: 'AtomicParsley', value: settings.atomicParsleyUrl, onChanged: settings.setAtomicParsleyUrl),
        ],
      ),
    );
  }
}

class _UrlField extends StatefulWidget {
  final String label;
  final String value;
  final Future<void> Function(String) onChanged;
  const _UrlField({required this.label, required this.value, required this.onChanged});

  @override
  State<_UrlField> createState() => _UrlFieldState();
}

class _UrlFieldState extends State<_UrlField> {
  late final _controller = TextEditingController(text: widget.value);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: TextField(
        controller: _controller,
        onChanged: widget.onChanged,
        style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
        decoration: InputDecoration(labelText: widget.label, isDense: true),
      ),
    );
  }
}
