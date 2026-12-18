/// AdMob: consent, then the four ad formats ODM shows.
///
/// Where each one appears:
///  * Banner — pinned under the download list on the home screen.
///  * Native — one card inside the download list.
///  * Interstitial — after a download is queued, at most once every few
///    minutes, so adding several links in a row is not interrupted each time.
///  * App open — when the user comes back to ODM after a while away. Never
///    on top of a link being shared into the app: the user came to download,
///    and an ad over the add sheet would hide what they asked for.
///
/// Ads run only in the Google Play build. The GitHub build downloads from
/// YouTube, and AdMob does not allow ads in apps that do that; showing them
/// there would put the whole AdMob account at risk. Debug builds show
/// Google's test ads so the placements can be checked without ever touching
/// the real ad units (clicking your own live ads gets an account suspended).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../store_build.dart';

/// The ad unit IDs from AdMob → Apps → ODM → Ad units.
class AdUnits {
  const AdUnits({
    required this.banner,
    required this.appOpen,
    required this.interstitial,
    required this.native,
  });

  final String banner;
  final String appOpen;
  final String interstitial;
  final String native;
}

const AdUnits _liveUnits = AdUnits(
  banner: 'ca-app-pub-9074272156605285/2432277437', // ads 1
  appOpen: 'ca-app-pub-9074272156605285/8806114096', // ads 2
  interstitial: 'ca-app-pub-9074272156605285/5549395368', // ads 3
  native: 'ca-app-pub-9074272156605285/4226247394', // ads 4
);

/// Google's published test units: always fill, never pay, safe to tap.
const AdUnits _testUnits = AdUnits(
  banner: 'ca-app-pub-3940256099942544/9214589741',
  appOpen: 'ca-app-pub-3940256099942544/9257395921',
  interstitial: 'ca-app-pub-3940256099942544/1033173712',
  native: 'ca-app-pub-3940256099942544/2247696110',
);

class Ads extends ChangeNotifier {
  Ads._();

  static final Ads instance = Ads._();

  /// Whether this build shows ads at all. See the library comment.
  static bool get enabled => kDebugMode || (kReleaseMode && storeBuild);

  AdUnits get units => kReleaseMode && !_forceTestAds ? _liveUnits : _testUnits;

  /// `--dart-define=ODM_TEST_ADS=true`: test ads in a release build, for
  /// smoke-testing a shrunk build on a phone (Gradle's -Prtest also swaps in
  /// the test App ID). Never set for a bundle that goes to Play.
  static const bool _forceTestAds = bool.fromEnvironment('ODM_TEST_ADS');

  /// Minimum gap between two interstitials.
  static const Duration _interstitialGap = Duration(minutes: 3);

  /// How long the user must have been away before an app open ad greets
  /// them. Shorter absences are mostly ODM's own detours — opening a finished
  /// file in a player, a permission screen — and an ad on return from those
  /// feels like a penalty for using the app.
  static const Duration _awayBeforeAppOpen = Duration(seconds: 30);

  /// An app open ad is only valid for four hours after it loads.
  static const Duration _appOpenLifetime = Duration(hours: 4);

  bool _ready = false;
  bool _starting = false;
  bool _privacyOptionsRequired = false;

  InterstitialAd? _interstitial;
  bool _loadingInterstitial = false;
  DateTime? _lastInterstitial;

  AppOpenAd? _appOpen;
  DateTime? _appOpenLoadedAt;
  bool _loadingAppOpen = false;

  bool _fullScreenShowing = false;
  DateTime? _fullScreenClosedAt;
  DateTime? _wentAway;
  DateTime? _linkArrivedAt;

  /// True once consent allows ads and the SDK is initialised. The banner and
  /// native widgets listen for this.
  bool get ready => _ready;

  /// Whether Settings must offer a way to change the ad consent choice.
  /// AdMob's consent rules require one for users in the EEA and UK.
  bool get privacyOptionsRequired => _privacyOptionsRequired;

  /// Ask for consent where the law requires it, then start the SDK.
  ///
  /// Safe to call more than once; only the first call does anything.
  Future<void> start() async {
    if (!enabled || _starting) return;
    _starting = true;

    final consent = ConsentInformation.instance;
    consent.requestConsentInfoUpdate(
      ConsentRequestParameters(),
      () async {
        await ConsentForm.loadAndShowConsentFormIfRequired((error) async {
          if (error != null) {
            debugPrint('ads: consent form failed: ${error.message}');
          }
          await _refreshPrivacyStatus();
          if (await consent.canRequestAds()) await _initialise();
        });
      },
      (error) async {
        // Offline, most likely. A choice made on an earlier launch still
        // stands, so ads can run if that choice allowed them.
        debugPrint('ads: consent update failed: ${error.message}');
        if (await consent.canRequestAds()) await _initialise();
      },
    );

    // A returning user's earlier choice already allows ads: start now rather
    // than waiting for the consent round trip above.
    if (await consent.canRequestAds()) await _initialise();
  }

  Future<void> _refreshPrivacyStatus() async {
    final status = await ConsentInformation.instance
        .getPrivacyOptionsRequirementStatus();
    final required = status == PrivacyOptionsRequirementStatus.required;
    if (required != _privacyOptionsRequired) {
      _privacyOptionsRequired = required;
      notifyListeners();
    }
  }

  Future<void>? _initialising;

  /// Start the SDK once, however many paths ask for it at the same moment:
  /// the consent callback and the returning-user check often race.
  Future<void> _initialise() => _initialising ??= _doInitialise();

  Future<void> _doInitialise() async {
    try {
      await MobileAds.instance.initialize();
    } on Exception catch (error) {
      debugPrint('ads: initialise failed: $error');
      _initialising = null; // let a later call try again
      return;
    }
    _ready = true;
    notifyListeners();
    _loadInterstitial();
    _loadAppOpen();
  }

  /// Let the user change their consent choice (Settings → Privacy options).
  Future<void> showPrivacyOptions() async {
    await ConsentForm.showPrivacyOptionsForm((error) {
      if (error != null) {
        debugPrint('ads: privacy options failed: ${error.message}');
      }
    });
    await _refreshPrivacyStatus();
  }

  // ---------------------------------------------------------------------
  // Interstitial
  // ---------------------------------------------------------------------

  void _loadInterstitial() {
    if (!_ready || _interstitial != null || _loadingInterstitial) return;
    _loadingInterstitial = true;
    InterstitialAd.load(
      adUnitId: units.interstitial,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          _loadingInterstitial = false;
          _interstitial = ad;
        },
        onAdFailedToLoad: (error) {
          _loadingInterstitial = false;
          debugPrint('ads: interstitial failed to load: ${error.message}');
        },
      ),
    );
  }

  /// Show an interstitial after a download was queued, if one is loaded and
  /// the last one was long enough ago.
  void afterDownloadQueued() {
    final ad = _interstitial;
    if (!_ready || ad == null || _fullScreenShowing) return;
    final last = _lastInterstitial;
    if (last != null && DateTime.now().difference(last) < _interstitialGap) {
      return;
    }

    _interstitial = null;
    _lastInterstitial = DateTime.now();
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdShowedFullScreenContent: (_) => _fullScreenShowing = true,
      onAdDismissedFullScreenContent: (ad) {
        _closedFullScreen();
        ad.dispose();
        _loadInterstitial();
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        _closedFullScreen();
        ad.dispose();
        _loadInterstitial();
      },
    );
    unawaited(ad.show());
  }

  // ---------------------------------------------------------------------
  // App open
  // ---------------------------------------------------------------------

  void _loadAppOpen() {
    if (!_ready || _appOpen != null || _loadingAppOpen) return;
    _loadingAppOpen = true;
    AppOpenAd.load(
      adUnitId: units.appOpen,
      request: const AdRequest(),
      adLoadCallback: AppOpenAdLoadCallback(
        onAdLoaded: (ad) {
          _loadingAppOpen = false;
          _appOpen = ad;
          _appOpenLoadedAt = DateTime.now();
        },
        onAdFailedToLoad: (error) {
          _loadingAppOpen = false;
          debugPrint('ads: app open failed to load: ${error.message}');
        },
      ),
    );
  }

  /// A link was shared into ODM. The app open ad that would otherwise greet
  /// this return to the app is skipped.
  void noteLinkArrived() => _linkArrivedAt = DateTime.now();

  /// The app left the screen.
  void onBackground() {
    // A full-screen ad is itself an activity on top of ODM, so showing one
    // sends the app "to the background". That is not the user leaving.
    if (_fullScreenShowing) return;
    _wentAway = DateTime.now();
  }

  /// The app is back on screen.
  Future<void> onForeground() async {
    final away = _wentAway;
    _wentAway = null;
    if (!_ready || away == null || _fullScreenShowing) return;
    if (DateTime.now().difference(away) < _awayBeforeAppOpen) return;

    // The share intent's link reaches Dart just after the activity resumes;
    // wait a moment so a share is recognised before an ad is put up.
    await Future<void>.delayed(const Duration(milliseconds: 700));
    final link = _linkArrivedAt;
    if (link != null && DateTime.now().difference(link) < _recent) return;
    final closed = _fullScreenClosedAt;
    if (closed != null && DateTime.now().difference(closed) < _recent) return;
    if (_fullScreenShowing) return;

    final ad = _appOpen;
    final loadedAt = _appOpenLoadedAt;
    if (ad == null || loadedAt == null) {
      _loadAppOpen();
      return;
    }
    if (DateTime.now().difference(loadedAt) > _appOpenLifetime) {
      _appOpen = null;
      unawaited(ad.dispose());
      _loadAppOpen();
      return;
    }

    _appOpen = null;
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdShowedFullScreenContent: (_) => _fullScreenShowing = true,
      onAdDismissedFullScreenContent: (ad) {
        _closedFullScreen();
        ad.dispose();
        _loadAppOpen();
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        _closedFullScreen();
        ad.dispose();
        _loadAppOpen();
      },
    );
    unawaited(ad.show());
  }

  static const Duration _recent = Duration(seconds: 3);

  void _closedFullScreen() {
    _fullScreenShowing = false;
    _fullScreenClosedAt = DateTime.now();
  }
}
