# ODM — Microsoft Store রিলিজ ফোল্ডার

Partner Center product: **ODM** (Store ID `9NF20ZRNLN9Z`)

| ফোল্ডার / ফাইল | কী আছে |
|---|---|
| `package/ODM-1.5.0-x64.msix` | আপলোড করার package |
| `identity.json` | Partner Center-এর তিনটা পরিচয় মান (**আগে পূরণ করতে হবে**) |
| `build-msix.ps1` | package বানানোর স্ক্রিপ্ট |
| `listing/listing-en.md`, `listing-bn.md` | নাম, বর্ণনা, ফিচার, search terms, ক্যাপশন |
| `listing/certification-notes.md` | runFullTrust-এর কারণ ও testing notes |
| `screenshots/` | ৪টা ডেস্কটপ স্ক্রিনশট (1920×1080) |
| `graphics/` | Store logo: tile icon, box art, poster art |
| `policy/privacy.html` | Android + Windows + extension-এর privacy policy (ওয়েবসাইটে তুলতে হবে) |
| `assets/` | package-এর ভেতরের আইকন (স্ক্রিপ্ট ব্যবহার করে) |
| `edge-addon/` | ঐচ্ছিক: ব্রাউজার এক্সটেনশন Edge Add-ons-এ দেওয়ার ফাইল |
| `tools/` | manifest, PyInstaller spec, আইকন ও স্ক্রিনশট বানানোর স্ক্রিপ্ট |

---

## ধাপ ০ — জমা দেওয়ার আগে (বাধ্যতামূলক)

### ক) পরিচয় মান বসিয়ে package আবার বানান
Partner Center → **Product management → Product Identity**। তিনটা মান হুবহু `identity.json`-এ বসান:

| Partner Center | identity.json |
|---|---|
| Package/Identity/Name | `Name` |
| Package/Identity/Publisher | `Publisher` |
| Package/Properties/PublisherDisplayName | `PublisherDisplayName` |

`DisplayName` = `ODM` রাখুন (reserved নামের সাথে মিলতে হবে)। তারপর project-এর মূল ফোল্ডার থেকে:

```powershell
powershell -ExecutionPolicy Bypass -File release\microsoft-store\build-msix.ps1 -SkipExe
```

`REPLACE` warning না এলে package তৈরি। কোড বদলালে `-SkipExe` ছাড়া চালাবেন।
Package **unsigned** — এটাই ঠিক, Store নিজে sign করে। তাই ডাবল-ক্লিকে ইনস্টল হবে না।

### খ) Privacy policy ওয়েবসাইটে তুলুন
`policy/privacy.html` → cPanel → File Manager → `public_html`-এর পুরনো `privacy.html`-এর
জায়গায় আপলোড করুন (আগে পুরনোটা `privacy-old.html` নামে কপি করে রাখুন)। ঠিকানা:
`https://www.osmanit.online/privacy.html` — Play আর Microsoft Store দুই জায়গায় এটাই।
ব্রাউজারে খুলে দেখুন "ODM for Windows" অংশ দেখাচ্ছে কি না।
`android/play-store/privacy.html` এই ফাইলেরই কপি; বদলালে দুটোই বদলাবেন।

---

## Partner Center-এর ছয়টা ধাপ

### ১. Pricing and availability
- Markets: সব (default)
- Visibility: **Public audience**
- Price: **Free**

### ২. Properties
- Category: **Utilities & tools**
- "Does this product access, collect, or transmit personal information?" → **Yes** দিয়ে privacy policy URL দিন
- Website: `https://www.osmanit.online`
- Support contact info: ইমেইল বা `https://wa.me/8801625251930` (স্টোরে সবাই দেখবে)
- Product declarations: যা আগে থেকে টিক দেওয়া থাকে তা-ই রাখুন; ড্রাইভার/NT service সংক্রান্ত কিছু টিক দেবেন না
- System requirements: ফাঁকা রাখলেও চলে

### ৩. Age ratings (IARC প্রশ্নাবলি)
- Category: utility / productivity ধরনের অ্যাপ
- Violence, sexuality, language, drugs, gambling → **No**
- ব্যবহারকারীরা একে অপরের সাথে যোগাযোগ/কনটেন্ট শেয়ার করে → **No**
- Location শেয়ার → **No** · Digital purchase → **No**
- Web browser বা search engine → **No**
- বাকি প্রশ্ন পড়ে যা সত্যি তা-ই দিন

### ৪. Packages
- `package/ODM-1.5.0-x64.msix` আপলোড করুন
- Device family: শুধু **Windows 10/11 Desktop**
- runFullTrust নিয়ে সতর্কবার্তা আসা স্বাভাবিক — ধাপ ৬-এ কারণ লিখবেন

### ৫. Store listings
- English (United States): `listing/listing-en.md` থেকে কপি করুন
- Screenshots (Desktop): `screenshots/`-এর ৪টা
- Store logos: `graphics/`-এর `box-art-*`, `poster-art-*`, `app-tile-icon-*`
- বাংলা (ঐচ্ছিক): `listing/listing-bn.md`

### ৬. Submission options
- Publishing hold: "as soon as it passes certification" (বা নিজের পছন্দমতো)
- **runFullTrust**-এর কারণ ও **Notes for certification**: `listing/certification-notes.md` থেকে

সব ধাপ **Complete** হলে **Submit for certification**। রিভিউতে সাধারণত কয়েক কর্মদিবস লাগে।

---

## Store build GitHub-এর ODM.exe থেকে যেভাবে আলাদা
- নিজে-নিজে install হয় না, নিজে update খোঁজে না (Store করে)
- YouTube থেকে ডাউনলোড বন্ধ (Play build-এর মতো)
- এক্সটেনশন ফোল্ডার `%USERPROFILE%\ODM\extension`-এ থাকে
- প্যাকেজের এক্সটেনশনে YouTube-এর অনুমতি, বোতাম বা কোড নেই: build-এর সময়
  `odm.store.make_store_extension` সেটা বাদ দেয় (`// store:omit-start … end` দাগ দেওয়া অংশও)
- FFmpeg সাথে নেই — না থাকলে আলাদা video+audio কোয়ালিটি নামবে না

## ঝুঁকি
- ভিডিও ডাউনলোড ফিচার থাকায় রিভিউ বেশি খুঁটিয়ে হতে পারে। লিস্টিং বা স্ক্রিনশটে কোনো
  ভিডিও প্ল্যাটফর্মের নাম যোগ করবেন না। রিজেক্ট হলে ইমেইলের কারণ দেখে ঠিক করা যাবে।
- জমা দেওয়ার আগে চাইলে **Windows App Certification Kit** চালান (Start menu থেকে,
  admin লাগে)। এই ফোল্ডার বানানোর সময় এটা চালানো হয়নি।

## পরের আপডেটে
1. `odm/__init__.py` আর `version_info.txt`-এ version বাড়ান (যেমন 1.5.1)
2. `build-msix.ps1` চালান (`-SkipExe` ছাড়া)
3. UI বদলালে: `python release\microsoft-store\tools\take_screenshots.py`
4. নতুন submission-এ package আপলোড করে "What's new" লিখুন
