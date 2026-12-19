"""The Microsoft Store build of ODM.

The Store installs, updates and removes the app itself, so the packaged build
differs from the GitHub ODM.exe in a few ways: no self-installer, no
self-updater, no downloads from YouTube (the same choice as the Google Play
build), and the browser extension unpacked somewhere a browser can read it.
"""

from __future__ import annotations

import json
import os
import re
import shutil
import sys
from pathlib import Path
from urllib.parse import urlparse

# What GetCurrentPackageFullName answers for a process that has no package.
_NO_PACKAGE = 15700

_BLOCKED_HOSTS = ("youtube.com", "youtu.be", "youtube-nocookie.com", "googlevideo.com")

UNSUPPORTED_MESSAGE = "This site is not supported in the Microsoft Store version of ODM."


def _has_package_identity() -> bool:
    if os.name != "nt":
        return False
    import ctypes

    length = ctypes.c_uint32(0)
    result = ctypes.windll.kernel32.GetCurrentPackageFullName(ctypes.byref(length), None)
    return result != _NO_PACKAGE


def is_store_build() -> bool:
    """True inside the MSIX package. ODM_STORE=1 forces it, for testing."""
    if os.environ.get("ODM_STORE") == "1":
        return True
    # A source run is never the Store build, even under a Python that was
    # itself installed from the Store and so has a package identity.
    return getattr(sys, "frozen", False) and _has_package_identity()


def is_blocked(url: str) -> bool:
    """Whether the Store build must decline this link."""
    if not is_store_build():
        return False
    try:
        host = (urlparse(url.strip()).hostname or "").lower().rstrip(".")
    except ValueError:
        return False
    return any(host == h or host.endswith("." + h) for h in _BLOCKED_HOSTS)


def shared_dir() -> Path:
    """A folder both ODM and the browser see.

    Windows redirects what a packaged app writes under AppData into a private
    per-package store, so an extension unpacked there would be invisible to
    Chrome's "Load unpacked". The user profile itself is not redirected.
    """
    return Path(os.environ.get("USERPROFILE", Path.home())) / "ODM"


# Lines between these markers in the extension's scripts are left out of the
# Store copy.
_OMIT_BLOCK = re.compile(r"[ \t]*// store:omit-start.*?// store:omit-end[^\n]*\n", re.S)
_PATTERN_HOST = re.compile(r"^[^:]+://(?:\*\.)?([^/:]+)")


def _pattern_is_blocked(pattern: str) -> bool:
    match = _PATTERN_HOST.match(pattern)
    if not match:
        return False
    host = match.group(1).lower()
    return any(host == h or host.endswith("." + h) for h in _BLOCKED_HOSTS)


def make_store_extension(source: Path, dest: Path) -> Path:
    """Copy the browser extension with the sites the Store build declines removed.

    The Store build would refuse a YouTube link anyway, but an extension that
    asks for YouTube access and cookies reads as a YouTube downloader to a
    reviewer. So the Store copy does not ask: those sites leave the manifest's
    permissions and content-script matches, and site-specific code marked
    "store:omit" leaves the scripts. Fails if any blocked host is still named.
    """
    source, dest = Path(source), Path(dest)
    if dest.exists():
        shutil.rmtree(dest)
    shutil.copytree(source, dest)

    manifest_path = dest / "manifest.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    manifest["host_permissions"] = [
        p for p in manifest.get("host_permissions", []) if not _pattern_is_blocked(p)
    ]
    for script in manifest.get("content_scripts", []):
        script["matches"] = [m for m in script.get("matches", []) if not _pattern_is_blocked(m)]
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

    for path in dest.rglob("*"):
        if path.suffix.lower() not in (".js", ".html", ".json"):
            continue
        text = path.read_text(encoding="utf-8")
        stripped = _OMIT_BLOCK.sub("", text)
        if stripped != text:
            path.write_text(stripped, encoding="utf-8")
        lowered = stripped.lower()
        for host in _BLOCKED_HOSTS:
            if host in lowered:
                raise RuntimeError(f"{path.name} still mentions {host}")
    return dest
