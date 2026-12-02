import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

import 'core/app_log.dart';
import 'core/app_paths.dart';
import 'pages/home_page.dart';
import 'services/file_state_service.dart';
import 'services/settings_service.dart';
import 'theme/app_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await windowManager.ensureInitialized();

  // MyMeta is portable: everything lives in UserData next to MyMeta.exe.
  // Refuse to start half-working if that folder can't be written.
  final writeProblem = AppPaths.checkWritable();
  if (writeProblem == null) _installLogging();

  WindowOptions windowOptions = const WindowOptions(
    size: Size(1000, 700),
    center: true,
    backgroundColor: Colors.transparent,
    skipTaskbar: false,
    titleBarStyle: TitleBarStyle.hidden, // Hide system titlebar for custom one
  );

  windowManager.waitUntilReadyToShow(windowOptions, () async {
    await windowManager.show();
    await windowManager.focus();
  });

  if (writeProblem != null) {
    runApp(_StartupErrorApp(message: writeProblem));
    return;
  }

  final settingsService = SettingsService();
  await settingsService.loadSettings();

  // Validate and fix tool paths (critical for portable app)
  await settingsService.validateAndFixToolPaths();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => settingsService),
        ChangeNotifierProvider(create: (_) => FileStateService()),
      ],
      child: const MyApp(),
    ),
  );
}

/// Routes every `debugPrint` and uncaught error into UserData/logs/mymeta.log.
void _installLogging() {
  AppLog.enableFile();
  AppLog.info('MyMeta starting — data folder: ${AppPaths.userData}');
  debugPrint = (String? message, {int? wrapWidth}) {
    if (message != null) AppLog.debug(message);
  };
  FlutterError.onError = (details) {
    AppLog.error('Flutter error', details.exception, details.stack);
    FlutterError.presentError(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    AppLog.error('Uncaught error', error, stack);
    return true;
  };
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final primaryColor = settings.accentColor;

    return MaterialApp(
      title: 'MyMeta',
      themeMode: settings.themeMode,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme(primaryColor),
      darkTheme: AppTheme.darkTheme(primaryColor),
      home: const HomePage(),
    );
  }
}

/// Shown instead of the app when UserData can't be written.
class _StartupErrorApp extends StatelessWidget {
  final String message;
  const _StartupErrorApp({required this.message});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme(AppColors.darkPrimary),
      home: Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.folder_off_outlined,
                      size: 48, color: AppColors.darkWarning),
                  const SizedBox(height: 16),
                  Text('MyMeta can\'t start here',
                      style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 12),
                  SelectableText(message),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: () => windowManager.close(),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
