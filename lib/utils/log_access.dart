import 'dart:io';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/app_log.dart';
import '../core/app_paths.dart';
import 'snackbar_helper.dart';

/// One place for "show me the log" actions used across the UI.
class LogAccess {
  LogAccess._();

  static const issuesUrl = 'https://github.com/Schadenfreund/MyMeta/issues';

  /// Opens mymeta.log in the default text editor (falls back to the folder).
  static Future<void> openLog(BuildContext context) async {
    await AppLog.flush();
    final file = File(AppLog.logFile);
    final target = file.existsSync() ? file.path : AppPaths.ensure(AppPaths.logs);
    if (!await launchUrl(Uri.file(target)) && context.mounted) {
      SnackbarHelper.showError(context, 'Could not open $target');
    }
  }

  static Future<void> openLogFolder(BuildContext context) async {
    final dir = AppPaths.ensure(AppPaths.logs);
    if (!await launchUrl(Uri.file(dir)) && context.mounted) {
      SnackbarHelper.showError(context, 'Could not open $dir');
    }
  }

  static Future<void> reportProblem(BuildContext context) async {
    await launchUrl(Uri.parse(issuesUrl), mode: LaunchMode.externalApplication);
  }
}
