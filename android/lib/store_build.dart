/// Whether this is the Google Play build.
///
/// Set once at startup from the native side, which reads it from the manifest
/// overlay that only the Play build includes. Left false everywhere else —
/// including in tests — so the GitHub build behaves as it always has.
///
/// In the Play build the self-updater is off (Play forbids updating outside
/// Play) and YouTube links are declined (Play's policy and YouTube's terms
/// both prohibit apps that download from YouTube).
library;

import 'package:flutter/services.dart';

bool storeBuild = false;

Future<void> loadStoreBuild() async {
  try {
    storeBuild =
        await const MethodChannel(
          'com.osmanit.odm/muxer',
        ).invokeMethod<bool>('isStoreBuild') ??
        false;
  } on PlatformException {
    storeBuild = false;
  } on MissingPluginException {
    storeBuild = false;
  }
}
