/// Hand a finished file to whichever app on the phone can open it.
///
/// Done natively rather than through a plugin: the plugin that used to do this
/// declared the READ_MEDIA_* permissions, which Google Play restricts, and it
/// asked for them at runtime just to open a video the app had itself saved.
/// A content:// link granted to the viewer needs no permission at all.
library;

import 'package:flutter/services.dart';

const MethodChannel _channel = MethodChannel('com.osmanit.odm/muxer');

/// Open [path] in another app. Returns false when nothing can handle it, the
/// file is missing, or the platform call fails.
Future<bool> openFile(String path) async {
  try {
    return await _channel.invokeMethod<bool>('openFile', {'path': path}) ??
        false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}

/// Offer [path] to other apps through the system share sheet. Returns false
/// when the file is missing or the platform call fails.
Future<bool> shareFile(String path) async {
  try {
    return await _channel.invokeMethod<bool>('shareFile', {'path': path}) ??
        false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}
