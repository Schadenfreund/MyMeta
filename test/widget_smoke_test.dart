import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymeta/backend/match_result.dart';
import 'package:mymeta/backend/media_record.dart';
import 'package:mymeta/core/app_paths.dart';
import 'package:mymeta/pages/renamer_page.dart';
import 'package:mymeta/pages/settings_page.dart';
import 'package:mymeta/services/file_state_service.dart';
import 'package:mymeta/services/settings_service.dart';
import 'package:mymeta/services/update_service.dart';
import 'package:mymeta/theme/app_theme.dart';
import 'package:mymeta/widgets/update_dialog.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

/// Renders the main pages at the default window size (1000×700) in light and
/// dark mode. Flutter reports layout overflows as test failures, so this
/// catches broken layouts without clicking through the app.
void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('mymeta_ui_');
    AppPaths.overrideRoot(root.path);
    PackageInfo.setMockInitialValues(
      appName: 'MyMeta',
      packageName: 'mymeta',
      version: '1.1.9',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  tearDown(() {
    AppPaths.overrideRoot(null);
    root.deleteSync(recursive: true);
  });

  Future<void> pump(WidgetTester tester, Widget page,
      {required SettingsService settings,
      FileStateService? files,
      bool dark = true}) async {
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: settings),
        ChangeNotifierProvider.value(value: files ?? FileStateService()),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme(AppColors.lightPrimary),
        darkTheme: AppTheme.darkTheme(AppColors.darkPrimary),
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        home: Scaffold(body: page),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 300));
  }

  for (final dark in [true, false]) {
    final mode = dark ? 'dark' : 'light';

    testWidgets('Settings page lays out with every card expanded ($mode)',
        (tester) async {
      final settings = SettingsService();
      await tester.runAsync(() => settings.setDoCover(true));
      await pump(tester, const SettingsPage(), settings: settings, dark: dark);

      final list = find.byType(Scrollable).first;
      // The list builds lazily: scroll to each card. Tools and Appearance
      // start folded here, so tap them open to lay out their content too.
      for (final title in ['Metadata Lookup', 'When Applying', 'Tools', 'Help & Logs', 'Appearance']) {
        await tester.scrollUntilVisible(find.text(title), 200, scrollable: list);
        expect(find.text(title), findsOneWidget, reason: title);
        if (title == 'Tools' || title == 'Appearance') {
          await tester.tap(find.text(title));
          await tester.pump(const Duration(milliseconds: 300));
        }
      }
      await tester.scrollUntilVisible(find.text('Keep a backup copy'), -200,
          scrollable: list);
      await tester.scrollUntilVisible(find.text('Open log'), 200, scrollable: list);
      expect(find.text('Open log'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Support'), 300, scrollable: list);
    });

    testWidgets('Renamer shows labelled actions and outcome lines ($mode)',
        (tester) async {
      final settings = SettingsService();
      final files = FileStateService();
      final media = Directory('${root.path}/media')..createSync();
      final a = File('${media.path}/a.mkv')..writeAsStringSync('x');
      final b = File('${media.path}/b.mkv')..writeAsStringSync('x');
      files.inputFiles
        ..add(MediaRecord(a.path)
          ..outcome = const ApplyOutcome(ApplyStatus.done,
              'Renamed · Info and cover saved'))
        ..add(MediaRecord(b.path)
          ..outcome = const ApplyOutcome(ApplyStatus.failed,
              'Not changed — the file is open in another program'));
      files.matchResults.addAll([
        MatchResult(newName: 'A Movie.mkv', title: 'A Movie', type: 'movie'),
        MatchResult(newName: 'B Movie.mkv', title: 'B Movie', type: 'movie'),
      ]);

      await pump(tester, const RenamerPage(),
          settings: settings, files: files, dark: dark);

      expect(find.text('Rename'), findsOneWidget);
      expect(find.text('Cover'), findsOneWidget);
      expect(find.text('Info'), findsOneWidget);
      expect(find.text('Apply all'), findsOneWidget);
      expect(find.textContaining('open in another program'), findsOneWidget);
    });
  }

  testWidgets('the update message is short and offers support', (tester) async {
    UpdateChoice? choice;
    await pump(
        tester,
        Builder(
            builder: (context) => TextButton(
                onPressed: () async => choice = await showDialog<UpdateChoice>(
                    context: context,
                    builder: (_) => UpdateDialog(
                          update: UpdateInfo(
                            version: '9.9.9',
                            downloadUrl: '',
                            sha256Url: null,
                            releaseNotes: [
                              for (var i = 1; i <= 40; i++)
                                '- **Change $i.** Details.'
                            ].join('\n'),
                            publishedAt: DateTime(2030),
                          ),
                          currentVersion: '1.0.0',
                          accentColor: Colors.pink,
                          canInstall: true,
                        )),
                child: const Text('open'))),
        settings: SettingsService());
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('MyMeta 9.9.9'), findsOneWidget);
    expect(find.textContaining('Change '), findsNWidgets(6));
    expect(find.text('Support'), findsOneWidget);
    await tester.tap(find.text('Update now'));
    await tester.pumpAndSettle();
    expect(choice, UpdateChoice.install);
  });

  testWidgets('a search keeps running when the user switches tabs',
      (tester) async {
    final settings = SettingsService();
    await tester.runAsync(() => settings.setTmdbApiKey('key'));
    final files = _SlowSearch();
    for (final name in ['A.2001.mkv', 'B.2002.mkv']) {
      files.inputFiles.add(MediaRecord('${root.path}/$name'));
      files.matchResults.add(MatchResult(newName: ''));
    }
    final tabs = TabController(length: 3, vsync: tester);
    addTearDown(tabs.dispose);
    await pump(
        tester,
        TabBarView(
            controller: tabs,
            children: const [RenamerPage(), Text('two'), Text('three')]),
        settings: settings,
        files: files);

    await tester.tap(find.text('Search all'));
    await tester.pumpAndSettle();
    expect(find.text('Movie'), findsWidgets);
    expect(find.text('Series'), findsWidgets);
    await tester.tap(find.text('Search 2 files'));
    await tester.pump(const Duration(seconds: 1));
    expect(files.requests, 2);

    tabs.index = 2;
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    files.done.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('2 of 2 found'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });
}

class _SlowSearch extends FileStateService {
  final done = Completer<void>();
  int requests = 0;

  @override
  Future<SearchSummary> searchAll(
      List<SearchRequest> requests, SettingsService settings,
      {String? source}) async {
    this.requests = requests.length;
    await done.future;
    return SearchSummary()..found = requests.length;
  }
}
