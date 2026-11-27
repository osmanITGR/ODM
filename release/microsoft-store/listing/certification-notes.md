# Text for certification

## Submission options → "Why do you need the runFullTrust capability?"
```
ODM is a Win32 desktop application (Python, packaged with PyInstaller) delivered as MSIX. runFullTrust is required to run the desktop executable. The app uses it to save downloaded files to folders the user chooses, to listen on 127.0.0.1 so the user's browser extension can hand over downloads, to open a browser the user selects, and to run a user-installed FFmpeg when video and audio need to be joined.
```

## Submission options → Notes for certification (also "Additional Testing Information")
```
No account or sign-in is needed.

Basic test:
1. Launch ODM.
2. Paste a direct file link, for example https://download.blender.org/durian/trailer/sintel_trailer-480p.mp4
3. Press Download. The file is saved to the Downloads folder. Pause and Resume work during the download.

Browser integration (optional): ODM listens only on 127.0.0.1:47653 and requires a pairing token shown in Settings. The extension files are written to %USERPROFILE%\ODM\extension and are loaded manually by the user from the browser's extensions page. ODM does not install anything into any browser.

FFmpeg (optional, not included): only needed to join separate video and audio on some video pages. This is disclosed in the description.

Updates are delivered only through Microsoft Store; the app's own updater is disabled in this package. The app does not download from YouTube.
```
