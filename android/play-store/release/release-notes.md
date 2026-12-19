# Release notes — ODM 1.5.3 (Google Play)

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
under its 500-character limit (English 447, Bengali 413).

## What this release actually contains

Changes since 1.5.1:

- **Green look:** the theme seed, the adaptive launcher icon, the legacy
  icon, and the Play icon and feature graphic move from blue `#2F6FED` to
  green `#16A34A`. The store screenshots are retaken from the new build.
- **Share file:** "Share file" in a finished download's long-press menu
  opens the system share sheet (a FileProvider content:// link, so no
  storage permission is needed).
- **Long-press menu:** "Copy link" (the page the user shared, not the CDN
  address) and "Try again" for a failed download.
- **Wi-Fi only fixed:** on mobile data nothing starts, including new and
  queued downloads, where before only the downloads running at the moment
  of the switch were paused. The connection the app launches on is read
  too. Back on Wi-Fi, only the downloads the rule paused resume; ones the
  user paused stay paused.
- **No repeat notifications:** finished and failed downloads restored at
  launch are no longer announced again (and re-scanned) on the first
  queue change.
- **Restart behaviour:** downloads that were queued or running when the
  process died come back held until the user resumes them, as the code
  always intended; before, the next queue change restarted them silently.
- **Add sheet:** editing the link after "Check link" drops the old result,
  so the old video can no longer be queued under the new link, and a late
  answer for an earlier link is ignored.
- **Smaller fixes:** a message when a finished file cannot be opened,
  screen-reader labels and a ripple on the filter chips, a tooltip on the
  link field's clear button.

1.5.1 (already in production) fixed the launch crash in 1.5.0: R8 full
mode stripped the constructor WorkManager's Room database is created
through. 1.5.0 must never be promoted.

## File to upload

`android/play-store/release/ODM-1.5.3-playstore.aab` — a copy of
`android/build/app/outputs/bundle/release/app-release.aab` built by
`tool\build_play.ps1`, signed with the release key, and confirmed free of
`REQUEST_INSTALL_PACKAGES` and of Google's test AdMob App ID.

versionCode 7 / versionName 1.5.3 (from `pubspec.yaml`: `version: 1.5.3+7`).
Play refuses to accept a versionCode twice, even on a different track, so
bump the `+7` before rebuilding if this one has already been uploaded.

Publishing 1.5.3 to production makes every 1.5.1 user update before they
can carry on (the mandatory update added in 1.5.0).

## Testing a release build before upload

Debug builds skip R8, so they cannot show what R8 breaks. To run the real
shrunk build on a phone beside the installed app, with Google's test ads:

```
flutter build apk --release -Pplay=true -Prtest=true --dart-define=ODM_TEST_ADS=true
```

It installs as `com.osmanit.odm.rtest`.
