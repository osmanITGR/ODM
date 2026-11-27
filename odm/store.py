"""The Microsoft Store build of ODM.

The Store installs, updates and removes the app itself, so the packaged build
differs from the GitHub ODM.exe in a few ways: no self-installer, no
self-updater, no downloads from YouTube (the same choice as the Google Play
build), and the browser extension unpacked somewhere a browser can read it.
"""

from __future__ import annotations

import os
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
