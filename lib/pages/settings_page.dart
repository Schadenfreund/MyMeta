import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/app_paths.dart';
import '../services/settings_service.dart';
import '../theme/app_theme.dart';
import '../utils/log_access.dart';
import '../utils/snackbar_helper.dart';
import '../widgets/about_card.dart';
import '../widgets/accent_color_picker.dart';
import '../widgets/app_card.dart';
import '../widgets/tool_paths_card.dart';
import '../widgets/update_check_card.dart';

/// Settings, grouped by what the user is trying to do:
///   1. Metadata lookup  — API keys (needed to search)
///   2. When applying     — how files are changed
///   3. Tools             — FFmpeg / MKVToolNix / AtomicParsley
///   4. Help & logs       — troubleshooting
///   5. Appearance        — theme and colour (collapsed)
///   6. Updates, About
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<SettingsService>().checkToolAvailability();
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsService>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const gap = SizedBox(height: AppSpacing.md);

    return Scaffold(
      backgroundColor:
          isDark ? AppColors.darkBackground : AppColors.lightBackground,
      body: ListView(
        padding: const EdgeInsets.only(
          left: AppSpacing.lg,
          right: AppSpacing.lg,
          top: AppDimensions.tabBarHeight + AppSpacing.lg,
          bottom: AppSpacing.lg,
        ),
        children: [
          _LookupCard(settings: s),
          gap,
          _ApplyingCard(settings: s),
          gap,
          const ToolPathsCard(),
          gap,
          _HelpCard(settings: s),
          gap,
          _AppearanceCard(settings: s),
          gap,
          const UpdateCheckCard(),
          gap,
          const AboutCard(),
          const SizedBox(height: AppSpacing.lg),
          _SupportFooter(accent: s.accentColor),
          const SizedBox(height: AppSpacing.xl),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------

class _LookupCard extends StatelessWidget {
  final SettingsService settings;
  const _LookupCard({required this.settings});

  @override
  Widget build(BuildContext context) {
    final s = settings;
    final configured = [
      if (s.tmdbApiKey.isNotEmpty) 'TMDB',
      if (s.omdbApiKey.isNotEmpty) 'OMDb',
      if (s.anidbClientId.isNotEmpty) 'AniDB',
    ];
    return AppCard(
      title: 'Metadata Lookup',
      icon: Icons.travel_explore,
      description: 'Where MyMeta looks up titles, posters and details',
      accentColor: s.accentColor,
      collapsible: true,
      initiallyExpanded: configured.isEmpty,
      status: AppStatusChip(
        label: configured.isEmpty ? 'Add a key' : 'Ready',
        ok: configured.isNotEmpty,
      ),
      summary: configured.isEmpty
          ? 'No service set up yet.'
          : 'Using ${configured.join(', ')}.',
      children: [
        Text(
          'These services are free but need a personal key. One is enough — '
          'TMDB is recommended for movies and TV shows.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: AppSpacing.md),
        AppLabeledInput(
          label: 'TMDB',
          description: 'The Movie Database — movies and TV shows (recommended)',
          trailing: _KeyLink(
              url: 'https://www.themoviedb.org/settings/api', accent: s.accentColor),
          input: _SecretInput(value: s.tmdbApiKey, onChanged: s.setTmdbApiKey),
        ),
        const SizedBox(height: AppSpacing.md),
        AppLabeledInput(
          label: 'OMDb',
          description: 'IMDb-based data — a good second source',
          trailing: _KeyLink(
              url: 'https://www.omdbapi.com/apikey.aspx', accent: s.accentColor),
          input: _SecretInput(value: s.omdbApiKey, onChanged: s.setOmdbApiKey),
        ),
        const SizedBox(height: AppSpacing.md),
        AppLabeledInput(
          label: 'AniDB',
          description: 'Anime. Needs a registered client name, not a key',
          trailing: _KeyLink(
              url: 'https://wiki.anidb.net/API', accent: s.accentColor),
          input: _SecretInput(
              value: s.anidbClientId,
              onChanged: s.setAnidbClientId,
              hint: 'Client name'),
        ),
      ],
    );
  }
}

class _ApplyingCard extends StatelessWidget {
  final SettingsService settings;
  const _ApplyingCard({required this.settings});

  @override
  Widget build(BuildContext context) {
    final s = settings;
    return AppCard(
      title: 'When Applying',
      icon: Icons.tune,
      description: 'How MyMeta changes your files when you press Apply',
      accentColor: s.accentColor,
      children: [
        AppSettingRow(
          title: 'Season posters',
          description:
              'Use the poster of each season for TV episodes instead of the '
              'show poster, when TMDB has one.',
          control: Switch(
              value: s.useSeasonPoster,
              onChanged: s.setUseSeasonPoster,
              activeColor: s.accentColor),
        ),
        const AppCardDivider(),
        AppSettingRow(
          title: 'Replace all pictures in MKV files',
          description:
              'Off: only a previous cover is replaced. On: every picture '
              'attached to the file is removed first. Fonts and subtitles '
              'are never touched.',
          control: Switch(
              value: s.removeAllCoversBeforeEmbed,
              onChanged: s.setRemoveAllCoversBeforeEmbed,
              activeColor: s.accentColor),
        ),
        const AppCardDivider(),
        AppSettingRow(
          title: 'Keep a backup copy',
          description:
              'Save a copy of each file in the Backups folder before changing '
              'it. Uses extra disk space. MyMeta already checks every file '
              'before saving, so this is an extra safety net.',
          control: Switch(
              value: s.keepBackupBeforeModify,
              onChanged: s.setKeepBackupBeforeModify,
              activeColor: s.accentColor),
        ),
      ],
    );
  }
}

class _HelpCard extends StatelessWidget {
  final SettingsService settings;
  const _HelpCard({required this.settings});

  @override
  Widget build(BuildContext context) {
    final accent = settings.accentColor;
    return AppCard(
      title: 'Help & Logs',
      icon: Icons.support_outlined,
      description: 'When something doesn\'t work as expected',
      accentColor: accent,
      children: [
        AppSettingRow(
          title: 'Log',
          description:
              'A record of every rename and every change to your files, '
              'including technical details. Attach it when reporting a problem.',
          control: Row(mainAxisSize: MainAxisSize.min, children: [
            TextButton(
                onPressed: () => LogAccess.openLogFolder(context),
                style: TextButton.styleFrom(foregroundColor: accent),
                child: const Text('Open folder')),
            const SizedBox(width: AppSpacing.xs),
            FilledButton.icon(
              onPressed: () => LogAccess.openLog(context),
              icon: const Icon(Icons.description_outlined, size: 18),
              label: const Text('Open log'),
              style: FilledButton.styleFrom(backgroundColor: accent),
            ),
          ]),
        ),
        const AppCardDivider(),
        AppSettingRow(
          title: 'Report a problem',
          description: 'Open an issue on GitHub. Describe what you did and attach the log.',
          control: OutlinedButton.icon(
            onPressed: () => LogAccess.reportProblem(context),
            icon: const Icon(Icons.open_in_new, size: 16),
            label: const Text('GitHub issues'),
          ),
        ),
        const AppCardDivider(),
        AppSettingRow(
          title: 'Data folder',
          description:
              'Settings, tools, backups and logs live in the UserData folder '
              'next to MyMeta.exe. Copy it to keep your settings.',
          control: OutlinedButton.icon(
            onPressed: () async {
              final dir = AppPaths.ensure(AppPaths.userData);
              if (!await launchUrl(Uri.file(dir)) && context.mounted) {
                SnackbarHelper.showError(context, 'Could not open $dir');
              }
            },
            icon: const Icon(Icons.folder_open, size: 16),
            label: const Text('Open'),
          ),
        ),
      ],
    );
  }
}

class _AppearanceCard extends StatelessWidget {
  final SettingsService settings;
  const _AppearanceCard({required this.settings});

  @override
  Widget build(BuildContext context) {
    final s = settings;
    final dark = s.themeMode == ThemeMode.dark;
    return AppCard(
      title: 'Appearance',
      icon: Icons.palette_outlined,
      description: 'Theme and accent colour',
      accentColor: s.accentColor,
      collapsible: true,
      initiallyExpanded: false,
      summary: '${dark ? 'Dark' : 'Light'} theme · ${AccentColorPicker.nameOf(s.accentColor)}',
      children: [
        AppSettingRow(
          title: 'Theme',
          description: 'Also available from the moon/sun button in the title bar.',
          control: SegmentedButton<ThemeMode>(
            segments: const [
              ButtonSegment(value: ThemeMode.light, label: Text('Light'), icon: Icon(Icons.light_mode_outlined)),
              ButtonSegment(value: ThemeMode.dark, label: Text('Dark'), icon: Icon(Icons.dark_mode_outlined)),
            ],
            selected: {dark ? ThemeMode.dark : ThemeMode.light},
            onSelectionChanged: (v) => s.setThemeMode(v.first),
          ),
        ),
        const AppCardDivider(),
        Text('Accent colour',
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: AppSpacing.sm),
        const AccentColorPicker(),
      ],
    );
  }
}

class _SupportFooter extends StatelessWidget {
  final Color accent;
  const _SupportFooter({required this.accent});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Made with '),
              Icon(Icons.favorite, size: 16, color: accent),
              const Text(' — if MyMeta saves you time, consider supporting it.'),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          FilledButton(
            onPressed: () async {
              final ok = await launchUrl(
                  Uri.parse('https://www.paypal.com/paypalme/ivburic'),
                  mode: LaunchMode.externalApplication);
              if (!ok && context.mounted) {
                SnackbarHelper.showError(
                    context, 'Could not open PayPal. Visit paypal.me/ivburic');
              }
            },
            style: FilledButton.styleFrom(backgroundColor: accent),
            child: const Text('Support'),
          ),
        ],
      ),
    );
  }
}

class _KeyLink extends StatelessWidget {
  final String url;
  final Color accent;
  const _KeyLink({required this.url, required this.accent});

  @override
  Widget build(BuildContext context) => TextButton.icon(
        onPressed: () =>
            launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
        icon: const Icon(Icons.open_in_new, size: 14),
        label: const Text('Get a free key'),
        style: TextButton.styleFrom(foregroundColor: accent),
      );
}

class _SecretInput extends StatefulWidget {
  final String value;
  final Future<void> Function(String) onChanged;
  final String hint;

  const _SecretInput({
    required this.value,
    required this.onChanged,
    this.hint = 'Paste your key',
  });

  @override
  State<_SecretInput> createState() => _SecretInputState();
}

class _SecretInputState extends State<_SecretInput> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.value);
  bool _visible = false;

  @override
  void didUpdateWidget(_SecretInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != _controller.text) _controller.text = widget.value;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      obscureText: !_visible,
      onChanged: widget.onChanged,
      decoration: InputDecoration(
        hintText: widget.hint,
        isDense: true,
        suffixIcon: IconButton(
          tooltip: _visible ? 'Hide' : 'Show',
          icon: Icon(_visible ? Icons.visibility_off : Icons.visibility, size: 18),
          onPressed: () => setState(() => _visible = !_visible),
        ),
      ),
    );
  }
}
