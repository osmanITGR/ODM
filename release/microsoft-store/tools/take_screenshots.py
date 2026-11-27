"""Take the Store screenshots from the real app.

    python release/microsoft-store/tools/take_screenshots.py

Runs ODM in Store mode against a small server on this machine, so the
downloads in the pictures are real ones with free-to-show names. Only ODM's
own windows are captured, never the screen, and the user profile is pointed at
a temporary folder so no personal path or pairing token appears.
"""

from __future__ import annotations

import ctypes
import os
import re
import sys
import tempfile
import threading
import time
from ctypes import wintypes
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = Path(__file__).resolve().parent.parent
ROOT = HERE.parent.parent
OUT = HERE / "screenshots"

SANDBOX = Path(tempfile.mkdtemp(prefix="odm-shots-"))
os.environ["ODM_STORE"] = "1"
os.environ["LOCALAPPDATA"] = str(SANDBOX / "local")
os.environ["USERPROFILE"] = str(SANDBOX / "user")
sys.path.insert(0, str(ROOT))

import customtkinter as ctk  # noqa: E402

from odm import gui, video  # noqa: E402

MB = 1024 * 1024

# name -> (size, bytes per second for each connection)
FILES = {
    "blender-4.2-windows-x64.zip": (310 * MB, 600 * 1024),
    "big-buck-bunny-1080p.mp4": (262 * MB, 420 * 1024),
    "sintel-open-movie-soundtrack.flac": (48 * MB, 64 * MB),
    "blender-manual-offline.pdf": (96 * MB, 260 * 1024),
}


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def do_GET(self):
        size, rate = FILES[self.path.lstrip("/")]
        match = re.match(r"bytes=(\d+)-(\d*)", self.headers.get("Range", ""))
        start, end = 0, size - 1
        if match:
            start = int(match.group(1))
            end = int(match.group(2)) if match.group(2) else size - 1
        self.send_response(206 if match else 200)
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Length", str(end - start + 1))
        if match:
            self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
        self.end_headers()
        left = end - start + 1
        block = bytes(32 * 1024)
        try:
            while left > 0:
                piece = block[: min(left, len(block))]
                self.wfile.write(piece)
                left -= len(piece)
                time.sleep(len(piece) / rate)
        except OSError:
            pass


# capture ----------------------------------------------------------------


class BITMAPINFOHEADER(ctypes.Structure):
    _fields_ = [
        ("biSize", wintypes.DWORD), ("biWidth", wintypes.LONG),
        ("biHeight", wintypes.LONG), ("biPlanes", wintypes.WORD),
        ("biBitCount", wintypes.WORD), ("biCompression", wintypes.DWORD),
        ("biSizeImage", wintypes.DWORD), ("biXPelsPerMeter", wintypes.LONG),
        ("biYPelsPerMeter", wintypes.LONG), ("biClrUsed", wintypes.DWORD),
        ("biClrImportant", wintypes.DWORD),
    ]


def grab(window) -> Image.Image:
    """The picture of one Tk window, title bar included."""
    user32, gdi32 = ctypes.windll.user32, ctypes.windll.gdi32
    dwm = ctypes.windll.dwmapi
    for func in (user32.GetParent, user32.GetWindowDC, gdi32.CreateCompatibleDC,
                 gdi32.CreateCompatibleBitmap, gdi32.SelectObject):
        func.restype = ctypes.c_void_p
    hwnd = ctypes.c_void_p(user32.GetParent(wintypes.HWND(window.winfo_id())))

    outer = wintypes.RECT()
    user32.GetWindowRect(hwnd, ctypes.byref(outer))
    width, height = outer.right - outer.left, outer.bottom - outer.top

    screen = ctypes.c_void_p(user32.GetWindowDC(hwnd))
    memory = ctypes.c_void_p(gdi32.CreateCompatibleDC(screen))
    bitmap = ctypes.c_void_p(gdi32.CreateCompatibleBitmap(screen, width, height))
    gdi32.SelectObject(memory, bitmap)
    user32.PrintWindow(hwnd, memory, 2)  # PW_RENDERFULLCONTENT

    header = BITMAPINFOHEADER(ctypes.sizeof(BITMAPINFOHEADER), width, -height, 1, 32)
    pixels = ctypes.create_string_buffer(width * height * 4)
    gdi32.GetDIBits(memory, bitmap, 0, height, pixels, ctypes.byref(header), 0)
    gdi32.DeleteObject(bitmap)
    gdi32.DeleteDC(memory)
    user32.ReleaseDC(hwnd, screen)
    image = Image.frombuffer("RGB", (width, height), pixels, "raw", "BGRX", 0, 1)

    # Trim the invisible resize border Windows includes around a window.
    visible = wintypes.RECT()
    dwm.DwmGetWindowAttribute(hwnd, 9, ctypes.byref(visible), ctypes.sizeof(visible))
    box = (
        max(0, visible.left - outer.left), max(0, visible.top - outer.top),
        min(width, visible.right - outer.left), min(height, visible.bottom - outer.top),
    )
    return image.crop(box)


def compose(shot: Image.Image, headline: str, subline: str, name: str) -> None:
    """Place a window on a 1920x1080 backdrop under a caption."""
    canvas = Image.new("RGB", (1920, 1080), (17, 24, 39))
    draw = ImageDraw.Draw(canvas)
    bold = ImageFont.truetype("C:/Windows/Fonts/segoeuib.ttf", 54)
    plain = ImageFont.truetype("C:/Windows/Fonts/segoeui.ttf", 28)
    draw.text((960, 66), headline, font=bold, fill="white", anchor="mm")
    draw.text((960, 124), subline, font=plain, fill=(169, 180, 200), anchor="mm")

    scale = min(1500 / shot.width, 860 / shot.height, 1.7)
    shot = shot.resize((round(shot.width * scale), round(shot.height * scale)), Image.LANCZOS)
    x, y = (1920 - shot.width) // 2, 170 + (880 - shot.height) // 2

    shadow = Image.new("L", canvas.size, 0)
    ImageDraw.Draw(shadow).rounded_rectangle(
        (x, y + 14, x + shot.width, y + shot.height + 14), 14, fill=170
    )
    canvas.paste((0, 0, 0), (0, 0), shadow.filter(ImageFilter.GaussianBlur(24)))
    mask = Image.new("L", shot.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, *shot.size), 12, fill=255)
    canvas.paste(shot, (x, y), mask)
    canvas.save(OUT / name)
    print("saved", name)


# script -----------------------------------------------------------------


def wait(app, seconds: float) -> None:
    deadline = time.time() + seconds
    while time.time() < deadline:
        app.update()
        time.sleep(0.03)


def newest_dialog(app):
    return [w for w in app.winfo_children() if isinstance(w, ctk.CTkToplevel)][-1]


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    server.daemon_threads = True
    threading.Thread(target=server.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{server.server_port}/"

    downloads = SANDBOX / "downloads"
    downloads.mkdir()
    gui.DEFAULT_DIR = downloads

    app = gui.App()
    app.dest_var.set(r"C:\Users\You\Downloads")
    app.geometry("860x660+20+20")
    wait(app, 2)

    compose(grab(app), "Paste a link, press Download",
            "A clean, simple download manager with no ads", "1-home.png")

    music = app.manager.add(base + "sintel-open-movie-soundtrack.flac")
    paused = app.manager.add(base + "blender-manual-offline.pdf")
    wait(app, 2.5)
    app.manager.pause(paused.id)
    app.manager.add(base + "blender-4.2-windows-x64.zip")
    app.manager.add(base + "big-buck-bunny-1080p.mp4")
    wait(app, 9)
    print("states", [(t.name, t.state.name) for t in app.manager.tasks()], music.state.name)
    compose(grab(app), "Faster, segmented downloads",
            "Several connections per file, with pause and resume", "2-downloads.png")

    formats = [
        video.MediaFormat(str(h), base, "mp4", f"{h}p (mp4)", size * MB, h, "avc1", "mp4a")
        for h, size in ((1080, 262), (720, 150), (480, 82), (360, 55))
    ]
    info = video.MediaInfo("Big Buck Bunny - Blender open movie",
                           "https://example.org/", 596, None, formats)
    app._choose_quality(info)
    wait(app, 2)
    compose(grab(newest_dialog(app)), "Choose the video quality",
            "On supported video pages, pick the size that suits you", "3-quality.png")
    newest_dialog(app).destroy()

    app.manager.pause_all()
    app._open_settings()
    wait(app, 6)
    compose(grab(newest_dialog(app)), "Browser integration and scheduling",
            "Send downloads from your browser, or run them overnight", "4-settings.png")

    app._on_close()
    server.shutdown()


if __name__ == "__main__":
    main()
