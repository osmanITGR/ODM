# Microsoft Edge Add-ons (ঐচ্ছিক, আলাদা submission)

ODM অ্যাপ Store-এ দিতে এটা **লাগে না**। এক্সটেনশনটা Edge-এর add-on store-এও দিতে চাইলে:
https://partner.microsoft.com/dashboard/microsoftedge

- Package: `odm-extension.zip`
- Logo: `logo-300x300.png`
- Category: Productivity
- Privacy policy: অ্যাপেরটাই (`policy/privacy-windows.html`-এর ওয়েব ঠিকানা)

## Description
```
Send downloads from your browser to ODM (Osman Download Manager) for Windows. When you download a common file type, the extension hands the link to the ODM app running on the same computer, which downloads it in several parts with pause and resume.

Requires the free ODM app for Windows. To connect: open ODM → Settings, copy the pairing token, paste it into this extension's popup and press Save.

The extension talks only to ODM on your own computer (127.0.0.1). No ads, no tracking, nothing sent over the internet.
```

## Permission justifications
| Permission | Reason |
|---|---|
| downloads | To notice a new download and cancel the browser's copy after ODM has accepted it |
| storage | To keep the pairing token and the on/off setting |
| notifications | To say whether a download was sent to ODM |
| http://127.0.0.1/* | To talk to the ODM app on the same computer |
