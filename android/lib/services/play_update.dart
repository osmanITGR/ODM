/// Mandatory updates for the Google Play build.
///
/// When Play has a newer version of ODM, the app does not let the user carry
/// on with the old one: it starts Google Play's full-screen "immediate"
/// update, and if that is cancelled or fails, the app shows a screen with
/// only an Update button until the new version is installed.
///
/// The GitHub build has its own updater (services/updater.dart) and never
/// reaches this: Play's update service only answers for apps Play installed.
library;

import 'package:flutter/foundation.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:url_launcher/url_launcher.dart';

import '../store_build.dart';

enum PlayUpdateStatus {
  /// No newer version, or the check could not be made (offline, not
  /// installed from Play). The app runs normally.
  upToDate,

  /// A newer version exists and the user has not installed it. The app must
  /// stay blocked.
  required,
}

class PlayUpdate {
  PlayUpdate._();

  /// Whether this build enforces Play updates at all.
  static bool get enabled => storeBuild && kReleaseMode;

  /// Ask Play whether a newer version is available.
  ///
  /// A failed check counts as up to date. Blocking the app because Play was
  /// unreachable would lock out anyone who opened ODM offline, which is when
  /// a download manager is least able to fix anything.
  static Future<PlayUpdateStatus> check() async {
    if (!enabled) return PlayUpdateStatus.upToDate;
    try {
      final info = await InAppUpdate.checkForUpdate();
      final available =
          info.updateAvailability == UpdateAvailability.updateAvailable ||
          // An update the user already started and left half-way: Play
          // expects the app to bring the update screen back.
          info.updateAvailability ==
              UpdateAvailability.developerTriggeredUpdateInProgress;
      return available ? PlayUpdateStatus.required : PlayUpdateStatus.upToDate;
    } on Exception catch (error) {
      debugPrint('play update: check failed: $error');
      return PlayUpdateStatus.upToDate;
    }
  }

  /// Start Google Play's full-screen update. Returns true when the update was
  /// accepted; Play then installs it and restarts ODM by itself.
  static Future<bool> install() async {
    try {
      final info = await InAppUpdate.checkForUpdate();
      if (info.immediateUpdateAllowed) {
        final result = await InAppUpdate.performImmediateUpdate();
        return result == AppUpdateResult.success;
      }
    } on Exception catch (error) {
      debugPrint('play update: immediate update failed: $error');
    }
    // Play would not run the in-app flow (rare: e.g. not enough storage
    // for it). Its store page can still install the update.
    await openStorePage();
    return false;
  }

  static Future<void> openStorePage() async {
    final market = Uri.parse('market://details?id=com.osmanit.odm');
    final web = Uri.parse(
      'https://play.google.com/store/apps/details?id=com.osmanit.odm',
    );
    for (final target in [market, web]) {
      try {
        if (await launchUrl(target, mode: LaunchMode.externalApplication)) {
          return;
        }
      } on Exception catch (error) {
        debugPrint('play update: could not open $target: $error');
      }
    }
  }
}
