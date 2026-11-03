# ODM — Google Play-তে প্রকাশের গাইড

এই ফোল্ডারে Play Store-এর জন্য দরকারি সবকিছু আছে:

| ফাইল | কী কাজে |
|---|---|
| `listing.md` | স্টোরের নাম, ছোট ও বড় বর্ণনা (ইংরেজি + বাংলা) |
| `privacy.html` | প্রাইভেসি পলিসি (ওয়েবসাইটের জন্য কপি তৈরি আছে, নিচে দেখুন) |
| `graphics/icon-512.png` | স্টোর আইকন (512×512) |
| `graphics/feature-graphic.png` | ফিচার গ্রাফিক (1024×500) |
| `screenshots/` | ৪টা ফোন স্ক্রিনশট (1080×1920), Play build থেকে তোলা |
| `foreground-service-demo.mp4` | Foreground service ঘোষণার ভিডিও (২৮ সেকেন্ড) |

গ্রাফিক্স আবার বানাতে: `python tool/make_store_graphics.py`

স্ক্রিনশটে শুধু Blender Foundation-এর ফ্রি (Creative Commons) ফাইল আর Blender সফটওয়্যার
ব্যবহার করা হয়েছে, তাই কপিরাইটের সমস্যা নেই।

---

## ধাপ ০ — জমা দেওয়ার আগে: প্রাইভেসি পলিসি ওয়েবসাইটে তুলুন

অ্যাপের Settings → Privacy policy আর Play Console দুটোই এই ঠিকানা ব্যবহার করে:
**https://www.osmanit.online/privacy.html** — এখন এটা 404 দেয়, তাই আপলোড বাধ্যতামূলক।

ফাইল তৈরি আছে:
- ওয়েবসাইট ফোল্ডারে: `D:\1. My Apps\osmanit-website\osmanit-website\privacy.html`
  (সঙ্গে `sitemap.xml`-এ পেজটা যোগ করা হয়েছে)
- আপলোডের জন্য zip: `D:\1. My Apps\osmanit-website\odm-privacy-upload.zip`

cPanel-এ আপলোড:
1. cPanel → **File Manager** → `public_html`
2. **Upload** → `odm-privacy-upload.zip`
3. zip-এ রাইট ক্লিক → **Extract** → `public_html`-এ (এতে `odm/privacy.html` তৈরি হবে
   আর `sitemap.xml` আপডেট হবে)
4. ব্রাউজারে https://www.osmanit.online/privacy.html খুলে দেখুন

## ধাপ ১ — বিল্ড

```
cd android
.\tool\build_play.ps1
```

আপলোড করার ফাইল: `build\app\outputs\bundle\release\app-release.aab`

স্ক্রিপ্টটা নিজেই যাচাই করে যে bundle-এ `REQUEST_INSTALL_PACKAGES` নেই। GitHub-এর
APK আগের মতো `flutter build apk --release --split-per-abi` দিয়েই বানাবেন — দুটো আলাদা।

প্রতিবার নতুন আপডেট দেওয়ার আগে `pubspec.yaml`-এ `version: 1.4.0+3`-এর `+`-এর পরের
সংখ্যা বাড়াতে হবে (যেমন `+4`), না হলে Play আপলোড নেবে না।

## ধাপ ২ — Play Console-এ অ্যাপ তৈরি

1. https://play.google.com/console — ডেভেলপার অ্যাকাউন্ট ($25, একবারই)।
2. **Create app** → App name: `ODM - Osman Download Manager`, Default language:
   English (United States), App, Free।
3. ⚠️ **নতুন personal অ্যাকাউন্টের নিয়ম:** Production-এ যাওয়ার আগে **Closed testing**-এ
   কমপক্ষে **১২ জন টেস্টার টানা ১৪ দিন** অ্যাপটা ইনস্টল রাখতে হয়। তাই প্রথমে
   Testing → Closed testing-এ AAB আপলোড করে বন্ধুদের ইমেইল টেস্টার হিসেবে যোগ করুন।

## ধাপ ৩ — App signing (গুরুত্বপূর্ণ)

প্রথম AAB আপলোডের সময় Play জিজ্ঞেস করবে কোন key দিয়ে সাইন হবে।
**"Let Google manage and protect your app signing key" (ডিফল্ট) রাখুন।**

- আপনার `odm-release.jks` হবে *upload key* — প্রতিবার এটা দিয়েই সাইন করে আপলোড করবেন।
  এটা হারালে Play Console থেকে upload key রিসেট করা যায়, তবু ব্যাকআপ রাখুন।
- ফলাফল: Play থেকে ইনস্টল করা ODM আর GitHub-এর APK আলাদা key-তে সাইন হবে।
  যার ফোনে GitHub-এর ODM আছে, তাকে Play থেকে নিতে হলে আগে পুরনোটা আনইনস্টল করতে হবে।

## ধাপ ৪ — Store listing

**Grow users → Store presence → Main store listing**

- নাম, ছোট ও বড় বর্ণনা: `listing.md` থেকে কপি করুন
- App icon: `graphics/icon-512.png`
- Feature graphic: `graphics/feature-graphic.png`
- Phone screenshots: `screenshots/` ফোল্ডারের ৪টা ছবি (1-home, 2-add-download, 3-dark-theme, 4-settings)
- বাংলা যোগ করতে: **Manage translations → Add your own translations → Bengali (bn-BD)**,
  তারপর `listing.md`-এর বাংলা অংশ

**Store settings:**
- Category: **Tools**
- Contact details: Website `https://www.osmanit.online`, Phone `+8801625251930`,
  Email — Play-তে একটা ইমেইল দেওয়া বাধ্যতামূলক, এটা স্টোরে সবার কাছে দেখা যাবে

## ধাপ ৫ — App content (Policy → App content)

| প্রশ্ন | উত্তর |
|---|---|
| Privacy policy | `https://www.osmanit.online/privacy.html` |
| App access | All functionality is available without special access |
| Ads | No, my app does not contain ads |
| Content rating | নিচে দেখুন |
| Target audience | **18 and over** (কম বয়স বাছলে Families নীতির বাড়তি নিয়ম লাগে) |
| News app | No |
| Government app | No |
| Financial features | My app doesn't provide any financial features |
| Health | No |
| Data safety | নিচে দেখুন |
| Foreground service permissions | নিচে দেখুন |

### Content rating (IARC প্রশ্নাবলি)
- Email দিন, Category: **All Other App Types** (বা "Utility, Productivity, Communication, or Other")
- Violence, sexuality, language, drugs, gambling — সবগুলোতে **No**
- Users interact / share content with each other — **No**
- Shares user's location — **No**
- Allows purchase of digital goods — **No**
- Is it a web browser or search engine — **No**

### Data safety
- Does your app collect or share any of the required user data types? → **No**
- কারণ: অ্যাপ কোনো তথ্য আপনার সার্ভারে বা অন্য কাউকে পাঠায় না। লিংকের ওয়েবসাইটে সরাসরি
  যুক্ত হওয়া, আর ক্লিপবোর্ড ফোনের ভেতরে পড়া — Google-এর সংজ্ঞায় এগুলো "collection" নয়।
- ফলে স্টোরে দেখাবে: "No data collected · No data shared"

### Foreground service (dataSync)
**Foreground service permissions → FOREGROUND_SERVICE_DATA_SYNC** বেছে নিন:
- এই পেজের তালিকায় "Network transfer: Upload or download" নামে কোনো অপশন নেই — তালিকায় আছে
  Backing up/restoring, Media transcoding, Importing/exporting, আর প্রতিটা ভাগের **Other**।
  ODM-এর কাজ এগুলোর কোনোটাই না, তাই **Network processing → Other** বেছে নিন।
- "Other" বাছলে একটা টেক্সট বক্স আসবে — সেখানে এই বর্ণনা লিখুন (কপি করুন):
  ```
  ODM is a download manager. When the user starts a download, a dataSync
  foreground service keeps the transfer running after the user leaves the app
  or the screen turns off. A notification shows progress the whole time, and
  the service stops as soon as the download queue is empty. Stopping the
  service would interrupt large user-initiated downloads.
  ```
- Video link: `foreground-service-demo.mp4` তৈরি আছে (ডাউনলোড চলছে → অ্যাপ থেকে বের হওয়া →
  "ODM is downloading" নোটিফিকেশন → আবার অ্যাপে)। এটা YouTube-এ **Unlisted** করে আপলোড
  করে লিংকটা দিন।

## ধাপ ৬ — রিলিজ

1. Testing → Closed testing → Create release → AAB আপলোড
2. Release notes (বাংলা/ইংরেজি) লিখুন
3. Review → Start rollout
4. ১৪ দিন + ১২ জন টেস্টার পূর্ণ হলে **Production → Apply for production access**

রিভিউ সাধারণত কয়েক দিন থেকে এক সপ্তাহ লাগে।

## ঝুঁকি যা জেনে রাখা ভালো

- Play-র বিল্ডে YouTube থেকে ডাউনলোড বন্ধ, আর YouTube লিংকে "Open with ODM" আসে না।
  তবু ভিডিও-ডাউনলোডার অ্যাপ রিভিউতে বেশি খুঁটিয়ে দেখা হয়। স্টোরের লেখা ও স্ক্রিনশটে
  কোনো প্ল্যাটফর্মের নাম বা কপিরাইটযুক্ত কনটেন্ট রাখবেন না।
- রিজেক্ট হলে ইমেইলে কারণ জানাবে — সেটা পেলে কোড বা লিস্টিং ঠিক করে আবার জমা দেওয়া যায়।
