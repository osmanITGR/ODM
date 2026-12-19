/// ODM — Osman Download Manager for Android.
///
/// The Android companion to the Windows build: the same segmented engine,
/// the same work-stealing speed boost, the same resume-across-restarts.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'services/ads.dart';
import 'services/app_controller.dart';
import 'services/incoming_links.dart';
import 'services/play_update.dart';
import 'services/storage.dart';
import 'store_build.dart';
import 'ui/force_update_screen.dart';
import 'ui/home_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadStoreBuild();
  await Storage.ensurePermissions();
  final controller = await AppController.create();
  runApp(OdmApp(controller: controller));
}

class OdmApp extends StatefulWidget {
  const OdmApp({super.key, required this.controller});

  final AppController controller;

  @override
  State<OdmApp> createState() => _OdmAppState();
}

class _OdmAppState extends State<OdmApp> with WidgetsBindingObserver {
  final _homeKey = GlobalKey<HomeScreenState>();
  StreamSubscription<String>? _sharing;

  /// True while Play has a newer version that is not installed yet. The app
  /// then shows only the update screen; see services/play_update.dart.
  bool _updateRequired = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.settings.addListener(_onSettingsChanged);
    _listenForSharedLinks();
    // After the first frame, so Play's update screen or a consent form
    // (EEA/UK only) opens over the app rather than over a blank launch
    // screen. The update comes first: no point asking about ads in a version
    // the user is about to replace.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _enforcePlayUpdate();
      if (!_updateRequired) unawaited(Ads.instance.start());
    });
  }

  /// Block the app if Google Play has a newer version, and start Play's
  /// update straight away.
  Future<void> _enforcePlayUpdate() async {
    if (!PlayUpdate.enabled) return;
    final required = await PlayUpdate.check() == PlayUpdateStatus.required;
    if (!mounted) return;
    if (required != _updateRequired) setState(() => _updateRequired = required);
    if (!required) return;

    // Play restarts the app to install; save the queue first so unfinished
    // downloads pick up again in the new version.
    await widget.controller.manager.persist();
    await PlayUpdate.install();
  }

  void _onSettingsChanged() {
    // The theme lives in settings, so a change there has to repaint the root.
    if (mounted) setState(() {});
  }

  /// Links handed to ODM from anywhere on the phone — the share sheet, a
  /// tapped video link, or selected text. This is the mobile answer to the
  /// desktop build's browser extension.
  void _listenForSharedLinks() {
    final links = IncomingLinks.instance..start();

    // While the app is already open.
    _sharing = links.stream.listen(
      _handleLink,
      onError: (Object error) => debugPrint('link stream failed: $error'),
    );

    // The link that launched the app in the first place.
    links.initialLink().then((url) {
      if (url != null) _handleLink(url);
    });
  }

  void _handleLink(String url) {
    Ads.instance.noteLinkArrived();
    // The home screen may not be mounted yet on a cold share-launch.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _homeKey.currentState?.openWithUrl(url);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Persist on the way out: Android may kill the process without warning
    // once the app is no longer visible.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(widget.controller.manager.persist());
    }
    if (state == AppLifecycleState.paused) Ads.instance.onBackground();
    if (state == AppLifecycleState.resumed) unawaited(_onResumed());
  }

  Future<void> _onResumed() async {
    // Re-checked on every return: an update published while ODM sat in the
    // background, or a Play update screen the user backed out of, is caught
    // here and not only at the next cold start.
    if (_updateRequired || PlayUpdate.enabled) {
      final wasRequired = _updateRequired;
      final required = await PlayUpdate.check() == PlayUpdateStatus.required;
      if (!mounted) return;
      if (required != _updateRequired) {
        setState(() => _updateRequired = required);
      }
      if (required) return; // no ads over the update screen
      if (wasRequired) unawaited(Ads.instance.start());
    }
    await Ads.instance.onForeground();
  }

  @override
  void dispose() {
    _sharing?.cancel();
    widget.controller.settings.removeListener(_onSettingsChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mode = switch (widget.controller.settings.themeMode) {
      1 => ThemeMode.light,
      2 => ThemeMode.dark,
      _ => ThemeMode.system,
    };

    return MaterialApp(
      title: 'ODM',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: mode,
      // Without this Android keeps the light-theme system bars in dark mode,
      // leaving a pale strip under the app's dark navigation area.
      builder: (context, child) {
        final dark = Theme.of(context).brightness == Brightness.dark;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
              .copyWith(
                statusBarColor: Colors.transparent,
                systemNavigationBarColor: Colors.transparent,
                // With 3-button navigation Android lays a pale scrim over a
                // transparent bar "for contrast", a white strip under the
                // green page. The icons already follow the theme.
                systemNavigationBarContrastEnforced: false,
              ),
          child: child!,
        );
      },
      home: _updateRequired
          ? const ForceUpdateScreen()
          : HomeScreen(key: _homeKey, controller: widget.controller),
    );
  }
}
