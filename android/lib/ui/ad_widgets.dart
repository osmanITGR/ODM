/// The two ads that live inside the home screen: the bottom banner and the
/// native card in the download list. Both take no space until an ad has
/// actually loaded, so a failed or blocked request leaves no empty gap.
library;

import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:material_ui/material_ui.dart';

import '../services/ads.dart';

/// An anchored adaptive banner, sized to the screen width.
class BottomBannerAd extends StatefulWidget {
  const BottomBannerAd({super.key});

  @override
  State<BottomBannerAd> createState() => _BottomBannerAdState();
}

class _BottomBannerAdState extends State<BottomBannerAd> {
  BannerAd? _ad;
  bool _loaded = false;
  int? _loadedWidth;

  @override
  void initState() {
    super.initState();
    Ads.instance.addListener(_maybeLoad);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _maybeLoad();
  }

  Future<void> _maybeLoad() async {
    if (!mounted || !Ads.instance.ready) return;
    final width = MediaQuery.sizeOf(context).width.truncate();
    // Rotating the phone changes the width; the banner is re-sized to fit.
    if (_loadedWidth == width) return;
    _loadedWidth = width;

    final size = await AdSize.getLargeAnchoredAdaptiveBannerAdSize(width);
    if (!mounted || size == null) return;

    final old = _ad;
    final ad = BannerAd(
      adUnitId: Ads.instance.units.banner,
      size: size,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (_) {
          if (mounted) setState(() => _loaded = true);
        },
        onAdFailedToLoad: (ad, error) {
          debugPrint('ads: banner failed to load: ${error.message}');
          ad.dispose();
          if (mounted && identical(_ad, ad)) {
            setState(() {
              _ad = null;
              _loaded = false;
              _loadedWidth = null;
            });
          }
        },
      ),
    );
    setState(() {
      _ad = ad;
      _loaded = false;
    });
    await old?.dispose();
    await ad.load();
  }

  @override
  void dispose() {
    Ads.instance.removeListener(_maybeLoad);
    _ad?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ad = _ad;
    if (ad == null || !_loaded) return const SizedBox.shrink();
    return SafeArea(
      top: false,
      child: SizedBox(
        width: double.infinity,
        height: ad.size.height.toDouble(),
        child: Center(
          child: SizedBox(
            width: ad.size.width.toDouble(),
            height: ad.size.height.toDouble(),
            child: AdWidget(ad: ad),
          ),
        ),
      ),
    );
  }
}

/// A native ad drawn with Google's small template, styled to sit among the
/// download tiles.
class NativeAdCard extends StatefulWidget {
  const NativeAdCard({super.key});

  @override
  State<NativeAdCard> createState() => _NativeAdCardState();
}

class _NativeAdCardState extends State<NativeAdCard>
    with AutomaticKeepAliveClientMixin {
  NativeAd? _ad;
  bool _loaded = false;
  Brightness? _builtFor;

  @override
  void initState() {
    super.initState();
    Ads.instance.addListener(_maybeLoad);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _maybeLoad();
  }

  void _maybeLoad() {
    if (!mounted || !Ads.instance.ready) return;
    final theme = Theme.of(context);
    // The template's colours are fixed when it loads, so a theme switch
    // needs a fresh ad to match.
    if (_builtFor == theme.brightness) return;
    _builtFor = theme.brightness;

    final scheme = theme.colorScheme;
    final old = _ad;
    final ad = NativeAd(
      adUnitId: Ads.instance.units.native,
      request: const AdRequest(),
      nativeTemplateStyle: NativeTemplateStyle(
        templateType: TemplateType.small,
        mainBackgroundColor: scheme.surfaceContainerLow,
        cornerRadius: 16,
        callToActionTextStyle: NativeTemplateTextStyle(
          textColor: scheme.onPrimary,
          backgroundColor: scheme.primary,
          size: 14,
        ),
        primaryTextStyle: NativeTemplateTextStyle(
          textColor: scheme.onSurface,
          size: 15,
        ),
        secondaryTextStyle: NativeTemplateTextStyle(
          textColor: scheme.onSurfaceVariant,
          size: 13,
        ),
        tertiaryTextStyle: NativeTemplateTextStyle(
          textColor: scheme.onSurfaceVariant,
          size: 13,
        ),
      ),
      listener: NativeAdListener(
        onAdLoaded: (_) {
          if (mounted) setState(() => _loaded = true);
        },
        onAdFailedToLoad: (ad, error) {
          debugPrint('ads: native failed to load: ${error.message}');
          ad.dispose();
          if (mounted && identical(_ad, ad)) {
            setState(() {
              _ad = null;
              _loaded = false;
            });
          }
        },
      ),
    );
    setState(() {
      _ad = ad;
      _loaded = false;
    });
    old?.dispose();
    ad.load();
  }

  @override
  void dispose() {
    Ads.instance.removeListener(_maybeLoad);
    _ad?.dispose();
    super.dispose();
  }

  // Kept while scrolled out of view: otherwise every scroll past the card
  // would throw the ad away and request a new one.
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final ad = _ad;
    if (ad == null || !_loaded) return const SizedBox.shrink();
    // Google's guidance for the small template: at least 320 x 90.
    return ConstrainedBox(
      constraints: const BoxConstraints(
        minWidth: 320,
        minHeight: 90,
        maxHeight: 120,
      ),
      child: AdWidget(ad: ad),
    );
  }
}
