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
import 'package:mymeta/theme/app_theme.dart';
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
}
