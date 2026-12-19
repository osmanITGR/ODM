# Microsoft Edge Add-ons (ঐচ্ছিক, আলাদা submission)

ODM অ্যাপ Store-এ দিতে এটা **লাগে না**। এক্সটেনশনটা Edge-এর add-on store-এও দিতে চাইলে:
https://partner.microsoft.com/dashboard/microsoftedge

- Package: `odm-extension.zip`
- Logo: `logo-300x300.png`
- Category: Productivity
- Privacy policy: অ্যাপেরটাই (`policy/privacy.html`-এর ওয়েব ঠিকানা)

## Description
```
Send downloads and videos from your browser to ODM (Osman Download Manager) for Windows. When you download a common file type, the extension hands the link to the ODM app running on the same computer, which downloads it in several parts with pause and resume. On supported video sites a "Download with ODM" button appears over the video, and the right-click menu can send any link, video or page to ODM.

Requires the free ODM app for Windows. To connect: open ODM → Settings, copy the pairing token, paste it into this extension's popup and press Save.

The extension talks only to ODM on your own computer (127.0.0.1). No ads, no tracking, nothing sent over the internet.
```

## Permission justifications
| Permission | Reason |
|---|---|
| downloads | To notice a new download and cancel the browser's copy after ODM has accepted it |
| storage | To keep the pairing token and the extension's settings |
| notifications | To say whether a download was sent to ODM |
| contextMenus | To add "Download link / video / page with ODM" to the right-click menu |
| cookies | When the user presses "Download with ODM" on a video, to pass that page's cookies to the ODM app on the same computer, so a video the user can watch while signed in can be read. Sent only to 127.0.0.1, never over the internet; ODM deletes them right after use. Can be switched off in the popup |
| http://127.0.0.1/* | To talk to the ODM app on the same computer |
| Video sites (facebook.com, instagram.com, x.com, twitter.com, tiktok.com, vimeo.com, dailymotion.com, reddit.com, twitch.tv, bilibili.com) | To show the "Download with ODM" button over the video on these sites and read that page's cookies when the user presses it |

## Package
`odm-extension.zip` is made from the same Store-safe copy as the app package (no YouTube):
```
python -c "from odm.store import make_store_extension as m; m('extension', 'build/edge-ext')"
```
then zip the contents of `build/edge-ext` (manifest.json at the top of the zip).
