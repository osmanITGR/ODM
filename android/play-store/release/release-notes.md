# Release notes — ODM 1.4.0 (Google Play, first release)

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
under its 500-character limit (English ~330, Bengali ~750).

## What this release actually contains

Everything already on `main` plus the fixes made while testing the Play
build on an emulator (see the git log — commits "Add a Google Play build of
the Android app" through "Add Play Store screenshots..."):

- The Play-only manifest removes `REQUEST_INSTALL_PACKAGES`, the
  self-updater, and YouTube downloading/links (`android/app/src/play/`)
- Several real bugs fixed, not just Play-specific ones: a shared file link
  (zip, image, installer) no longer throws a FormatException; a 404 is
  reported as "not found" instead of "a web page"; a link already
  downloading is no longer queued twice; a renamed re-download can no
  longer inherit another download's resume data and finish corrupt;
  notification icons are now monochrome; dark mode's system bars now match
  the theme

## File to upload

`android/play-store/release/ODM-1.4.0-playstore.aab` — a copy of
`android/build/app/outputs/bundle/release/app-release.aab`, built from the
`play-store` branch, jarsigner-verified, confirmed free of
`REQUEST_INSTALL_PACKAGES` and any `youtube` string in the manifest.

versionCode 3 / versionName 1.4.0 (from `pubspec.yaml`: `version: 1.4.0+3`).
If Play has already seen versionCode 3 from an earlier attempt, bump the
`+3` in `pubspec.yaml` before rebuilding — Play refuses to accept a
versionCode twice, even on a different track.
