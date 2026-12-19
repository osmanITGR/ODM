const BRIDGE = "http://127.0.0.1:47653";

// File types worth intercepting. Everything else goes to the browser as usual.
const INTERESTING = /\.(zip|rar|7z|tar|gz|bz2|xz|iso|img|exe|msi|apk|dmg|deb|rpm|appimage|pdf|epub|mobi|mp3|flac|wav|m4a|ogg|opus|mp4|mkv|avi|mov|webm|flv|m4v|wmv|doc|docx|xls|xlsx|ppt|pptx|csv|bin|pkg|jar|whl)$/i;

// Sites where "Download this video" is offered. Keep in step with the
// content_scripts matches in manifest.json.
const VIDEO_SITES = [
  "*://*.youtube.com/*",
  "*://*.facebook.com/*",
  "*://*.instagram.com/*",
  "*://*.x.com/*",
  "*://*.twitter.com/*",
  "*://*.tiktok.com/*",
  "*://*.vimeo.com/*",
  "*://*.dailymotion.com/*",
  "*://*.reddit.com/*",
  "*://*.twitch.tv/*",
  "*://*.bilibili.com/*",
];

async function settings() {
  return chrome.storage.local.get({
    token: "",
    enabled: true,
    minSize: 0,
    videoButton: true,
    shareLogin: true,
  });
}

function isInteresting(item) {
  try {
    const path = new URL(item.url).pathname;
    return INTERESTING.test(path);
  } catch {
    return false;
  }
}

// The browser's own cookies for one page: exactly what it would send if the
// page were opened, nothing for other sites. With them ODM reads a video the
// way the signed-in user sees it, which is how IDM gets past "sign in to
// confirm your age" and similar. Only sent to ODM on this computer.
async function cookiesFor(url) {
  const { shareLogin } = await settings();
  if (!shareLogin || !chrome.cookies) return null;
  try {
    const found = await chrome.cookies.getAll({ url });
    return found.map((c) => ({
      name: c.name,
      value: c.value,
      domain: c.domain,
      path: c.path,
      secure: c.secure,
      httpOnly: c.httpOnly,
      hostOnly: c.hostOnly,
      expirationDate: c.expirationDate,
    }));
  } catch {
    // No host permission for this site: send the link without a login.
    return null;
  }
}

async function sendToOdm(url, filename, cookies = null) {
  const { token } = await settings();
  if (!token) throw new Error("ODM is not paired yet - open the ODM extension popup");

  const body = { url, filename };
  if (cookies && cookies.length) body.cookies = cookies;

  let response;
  try {
    response = await fetch(`${BRIDGE}/add`, {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-ODM-Token": token },
      body: JSON.stringify(body),
    });
  } catch {
    throw new Error("ODM is not running");
  }

  if (!response.ok) {
    const detail = await response.json().catch(() => ({}));
    throw new Error(detail.error || `bridge returned ${response.status}`);
  }
}

async function sendVideo(pageUrl) {
  await sendToOdm(pageUrl, null, await cookiesFor(pageUrl));
}

function notify(title, message) {
  chrome.notifications.create({
    type: "basic",
    iconUrl: "icon48.png",
    title,
    message,
  });
}

// context menus -------------------------------------------------------

chrome.runtime.onInstalled.addListener(() => {
  chrome.contextMenus.removeAll(() => {
    chrome.contextMenus.create({
      id: "odm-link",
      title: "Download link with ODM",
      contexts: ["link"],
    });
    chrome.contextMenus.create({
      id: "odm-media",
      title: "Download this video with ODM",
      contexts: ["video", "audio"],
    });
    chrome.contextMenus.create({
      id: "odm-page",
      title: "Download video on this page with ODM",
      contexts: ["page"],
      documentUrlPatterns: VIDEO_SITES,
    });
  });
});

chrome.contextMenus.onClicked.addListener(async (info) => {
  try {
    if (info.menuItemId === "odm-link") {
      await sendToOdm(info.linkUrl, null);
    } else if (info.menuItemId === "odm-media") {
      const src = info.srcUrl || "";
      // A plain <video src="...mp4"> is a file; a blob: or MediaSource
      // stream is not, so the page goes to ODM's video reader instead.
      if (/^https?:/i.test(src) && INTERESTING.test(new URL(src).pathname)) {
        await sendToOdm(src, null);
      } else {
        await sendVideo(info.pageUrl);
      }
    } else if (info.menuItemId === "odm-page") {
      await sendVideo(info.pageUrl);
    } else {
      return;
    }
    notify("Sent to ODM", "Pick the quality in ODM.");
  } catch (error) {
    notify("Could not send to ODM", error.message);
  }
});

// download interception -----------------------------------------------

chrome.downloads.onCreated.addListener(async (item) => {
  const { enabled, minSize } = await settings();
  if (!enabled) return;
  if (!item.url || item.url.startsWith("blob:") || item.url.startsWith("data:")) return;
  if (!isInteresting(item)) return;
  if (minSize && item.fileSize > 0 && item.fileSize < minSize) return;

  try {
    await sendToOdm(item.url, item.filename ? item.filename.split(/[\\/]/).pop() : null);
    // Handed off successfully, so stop the browser's own copy.
    await chrome.downloads.cancel(item.id);
    await chrome.downloads.erase({ id: item.id });
    notify("Sent to ODM", item.filename || item.url);
  } catch (error) {
    notify("ODM unavailable", `${error.message} - the browser will download it instead.`);
  }
});

// messages from the popup and the video button ------------------------

chrome.runtime.onMessage.addListener((message, sender, reply) => {
  if (message.type === "ping") {
    fetch(`${BRIDGE}/ping`)
      .then((r) => r.json())
      .then((data) => reply({ ok: true, data }))
      .catch((e) => reply({ ok: false, error: e.message }));
    return true;
  }
  if (message.type === "send") {
    sendVideo(message.url)
      .then(() => reply({ ok: true }))
      .catch((e) => reply({ ok: false, error: e.message }));
    return true;
  }
  if (message.type === "video") {
    // Only a page the button sits on may ask, and only for its own address.
    const page = sender.tab && sender.tab.url;
    if (!page || message.url !== page) {
      reply({ ok: false, error: "page changed - try again" });
      return false;
    }
    sendVideo(page)
      .then(() => reply({ ok: true }))
      .catch((e) => reply({ ok: false, error: e.message }));
    return true;
  }
});
