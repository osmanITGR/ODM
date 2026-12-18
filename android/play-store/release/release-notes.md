# Release notes — ODM 1.5.0 (Google Play)

## What's new (Play Console field, max 500 characters per language)

Play's "Release notes" field is one box covering every language at once,
marked up with a tag pair per language — not a separate field per
language the way the main store listing is. `release-notes.txt` in this
folder is already in that format:

```
<en-US>
...English text...
</en-US>
<bn-BD>
...Bengali text...
</bn-BD>
```

Select the whole file's contents and paste it into that one box. Play
parses the tags itself; nothing else needs typing. Each language's text is
under its 500-character limit.

## What this release actually contains

Changes since 1.4.0, the first Play release:

- **Video links:** TikTok downloads work again (its CDN answered 403 because
  the page's session cookies were not sent with the video request). X
  (Twitter) posts are read through the public embed API. A "video" URL that
  actually serves a web page or an error is dropped, so a Vimeo player page
  is no longer saved as the file. Instagram, Reddit and Vimeo explain that
  they need a signed-in visitor or stream only in pieces. HTML entities in
  titles (`&#x27;`, `&#xb7;`) are decoded.
- **AdMob ads (Play build only):** a banner under the home screen, a native
  card in the download list, an interstitial after queuing a download (at
  most every 3 minutes), and an app open ad on returning after 30 seconds
  away. Consent through Google's UMP where required, with "Ad privacy
  choices" in Settings.
- **Mandatory updates (Play build only):** when Play has a newer version,
  the app starts Play's immediate update; if declined, it shows only an
  "Update required" screen until the update is installed.
- **Build:** Gradle 9.3.1 and AGP 9.1.1 for Flutter 3.50; Kotlin incremental
  compilation turned off.

## File to upload

`android/play-store/release/ODM-1.5.0-playstore.aab` — a copy of
`android/build/app/outputs/bundle/release/app-release.aab` built by
`tool\build_play.ps1`, signed with the release key, and confirmed free of
`REQUEST_INSTALL_PACKAGES` and of Google's test AdMob App ID.

versionCode 4 / versionName 1.5.0 (from `pubspec.yaml`: `version: 1.5.0+4`).
Play refuses to accept a versionCode twice, even on a different track, so
bump the `+4` before rebuilding if this one has already been uploaded.

## Play Console before rollout

- App content → Ads: "Yes, my app contains ads".
- Data safety: add what the Google Mobile Ads SDK collects (see Google's
  "Mobile Ads SDK data disclosure" page).
- The privacy policy and terms on osmanit.online must be the versions in
  this repo, which describe the ads and mandatory updates.
- `https://www.osmanit.online/app-ads.txt` must contain
  `google.com, pub-9074272156605285, DIRECT, f08c47fec0942fa0`.
