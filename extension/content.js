// A "Download with ODM" button over the video playing on the page, the way
// IDM shows one. Clicking it sends the page address to ODM, which reads the
// video with yt-dlp and asks which quality to save.
(() => {
  if (window.__odmVideoButton) return;
  window.__odmVideoButton = true;

  const MIN_WIDTH = 240;
  const MIN_HEIGHT = 135;

  // Some sites play muted previews in their feeds; on those, only a page
  // that names one video gets the button.
  function pageNamesOneVideo() {
    const { hostname, pathname } = location;
    // store:omit-start
    if (/(^|\.)youtube\.com$/.test(hostname)) {
      return /^\/(watch|shorts\/|live\/|embed\/)/.test(pathname);
    }
    // store:omit-end
    return !!(hostname && pathname);
  }

  const host = document.createElement("div");
  host.style.cssText = "all:initial;position:fixed;z-index:2147483647;top:0;left:0;display:none;";
  const shadow = host.attachShadow({ mode: "closed" });
  shadow.innerHTML = `
    <style>
      button {
        all: initial;
        display: inline-flex;
        align-items: center;
        gap: 6px;
        padding: 6px 11px 6px 9px;
        border-radius: 999px;
        background: #16a34a;
        color: #fff;
        font: 600 12px/1 "Segoe UI", system-ui, sans-serif;
        box-shadow: 0 2px 8px rgba(0, 0, 0, 0.35);
        cursor: pointer;
        opacity: 0.88;
        transition: opacity 0.15s, background 0.15s;
        white-space: nowrap;
      }
      button:hover { opacity: 1; background: #15803d; }
      button.err { background: #b42318; }
      svg { width: 14px; height: 14px; fill: currentColor; }
    </style>
    <button type="button" title="Send this video to ODM">
      <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M11 4h2v9.17l3.59-3.58L18 11l-6 6-6-6 1.41-1.41L11 13.17zM5 18h14v2H5z"/></svg>
      <span>Download with ODM</span>
    </button>`;
  const button = shadow.querySelector("button");
  const label = shadow.querySelector("span");

  let enabled = true;
  let busy = false;

  function alive() {
    // After the extension is reloaded or updated, this old copy of the
    // script can no longer reach it.
    try {
      return !!chrome.runtime && !!chrome.runtime.id;
    } catch {
      return false;
    }
  }

  function biggestVideo() {
    let best = null;
    let bestArea = 0;
    for (const video of document.querySelectorAll("video")) {
      const r = video.getBoundingClientRect();
      if (r.width < MIN_WIDTH || r.height < MIN_HEIGHT) continue;
      if (r.bottom < 40 || r.top > innerHeight - 40 || r.right < 0 || r.left > innerWidth) continue;
      const area = r.width * r.height;
      if (area > bestArea) {
        best = r;
        bestArea = area;
      }
    }
    return best;
  }

  function place() {
    if (!alive()) {
      host.remove();
      clearInterval(timer);
      return;
    }
    const parent = document.fullscreenElement || document.documentElement;
    if (host.parentNode !== parent) parent.appendChild(host);

    const rect = enabled && pageNamesOneVideo() ? biggestVideo() : null;
    if (!rect) {
      if (!busy) host.style.display = "none";
      return;
    }
    host.style.display = "block";
    const width = button.offsetWidth || 160;
    const top = Math.max(rect.top + 10, 8);
    const left = Math.min(Math.max(rect.right - width - 10, 8), innerWidth - width - 8);
    host.style.transform = `translate(${Math.round(left)}px, ${Math.round(top)}px)`;
  }

  function flash(text, isError) {
    label.textContent = text;
    button.classList.toggle("err", !!isError);
    setTimeout(() => {
      label.textContent = "Download with ODM";
      button.classList.remove("err");
      busy = false;
      place();
    }, isError ? 4000 : 2500);
  }

  button.addEventListener("click", (event) => {
    event.preventDefault();
    event.stopPropagation();
    if (busy || !alive()) return;
    busy = true;
    label.textContent = "Sending...";
    chrome.runtime.sendMessage({ type: "video", url: location.href }, (reply) => {
      if (chrome.runtime.lastError) {
        flash("Extension error - reload the page", true);
      } else if (reply && reply.ok) {
        flash("Sent to ODM - pick the quality there");
      } else {
        flash((reply && reply.error) || "ODM did not answer", true);
      }
    });
  });

  chrome.storage.local.get({ videoButton: true }, (stored) => {
    enabled = stored.videoButton;
    place();
  });
  chrome.storage.onChanged.addListener((changes) => {
    if (changes.videoButton) {
      enabled = changes.videoButton.newValue !== false;
      place();
    }
  });

  let queued = false;
  function schedule() {
    if (queued) return;
    queued = true;
    requestAnimationFrame(() => {
      queued = false;
      place();
    });
  }
  addEventListener("scroll", schedule, { passive: true, capture: true });
  addEventListener("resize", schedule, { passive: true });
  document.addEventListener("fullscreenchange", schedule);
  // Single-page sites swap videos without a reload, and players resize.
  const timer = setInterval(place, 800);
})();
