# Release notes — ODM 1.4.0 (Google Play, first release)

## What's new (Play Console field, max 500 characters)

The text to paste is in two plain `.txt` files in this same folder, so it
can be opened and copied without Markdown getting in the way:

- `release-notes-en.txt` — English (en-US), 339 characters
- `release-notes-bn.txt` — Bengali (bn-BD), 733 characters

Both are well under Play's 500-character limit for this field.

## Where this goes

Play Console → your release (Testing → Closed testing, or Production once
you get there) → **Release notes** field for the matching language. Paste
`release-notes-en.txt` under en-US; add bn-BD under "Manage translations"
with `release-notes-bn.txt`, the same way `listing.md`'s Bengali text goes
in.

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
