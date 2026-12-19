"""Draw the package icons and the Store listing logos from the app icon.

    python release/microsoft-store/tools/make_assets.py
"""

from __future__ import annotations

import shutil
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).resolve().parent.parent
ROOT = HERE.parent.parent
ASSETS = HERE / "assets"
GRAPHICS = HERE / "graphics"

GREEN = (22, 163, 74, 255)
DARK = (17, 24, 39, 255)

ICON = Image.open(ROOT / "android" / "assets" / "icon" / "odm_icon.png").convert("RGBA")

SCALES = (100, 125, 150, 200, 400)


def canvas(width: int, height: int, icon_share: float, background=(0, 0, 0, 0)):
    """The icon centred on a canvas, filling icon_share of the shorter side."""
    image = Image.new("RGBA", (width, height), background)
    side = max(1, round(min(width, height) * icon_share))
    icon = ICON.resize((side, side), Image.LANCZOS)
    image.alpha_composite(icon, ((width - side) // 2, (height - side) // 2))
    return image


def package_assets() -> None:
    ASSETS.mkdir(parents=True, exist_ok=True)
    # name, base width, base height, share of the tile the icon fills
    tiles = (
        ("Square44x44Logo", 44, 44, 1.0),
        ("StoreLogo", 50, 50, 1.0),
        ("SmallTile", 71, 71, 0.75),
        ("Square150x150Logo", 150, 150, 0.66),
        ("Wide310x150Logo", 310, 150, 0.66),
        ("LargeTile", 310, 310, 0.66),
    )
    for name, width, height, share in tiles:
        for scale in SCALES:
            size = (round(width * scale / 100), round(height * scale / 100))
            canvas(*size, share).save(ASSETS / f"{name}.scale-{scale}.png")
    # Exact pixel sizes for the taskbar and Start list, with no backing plate.
    for target in (16, 24, 32, 48, 256):
        image = canvas(target, target, 1.0)
        for suffix in ("", "_altform-unplated", "_altform-lightunplated"):
            image.save(ASSETS / f"Square44x44Logo.targetsize-{target}{suffix}.png")


def font(size: int, bold: bool = False):
    name = "segoeuib.ttf" if bold else "segoeui.ttf"
    return ImageFont.truetype(f"C:/Windows/Fonts/{name}", size)


def poster(width: int, height: int) -> Image.Image:
    image = Image.new("RGBA", (width, height), DARK)
    draw = ImageDraw.Draw(image)
    side = round(width * 0.46)
    top = round(height * 0.22)
    image.alpha_composite(
        ICON.resize((side, side), Image.LANCZOS), ((width - side) // 2, top)
    )
    y = top + side + round(height * 0.09)
    for text, size, bold, colour in (
        ("ODM", round(width * 0.15), True, "white"),
        ("Osman Download Manager", round(width * 0.056), False, "#a9b4c8"),
    ):
        face = font(size, bold)
        draw.text((width / 2, y), text, font=face, fill=colour, anchor="mm")
        y += round(size * 1.15)
    return image


def store_graphics() -> None:
    GRAPHICS.mkdir(parents=True, exist_ok=True)
    # Store logos on the listing page ("Store logos" in Partner Center).
    canvas(300, 300, 1.0).save(GRAPHICS / "app-tile-icon-300x300.png")
    canvas(150, 150, 1.0).save(GRAPHICS / "app-tile-icon-150x150.png")
    canvas(71, 71, 1.0).save(GRAPHICS / "app-tile-icon-71x71.png")
    canvas(1080, 1080, 0.72, DARK).convert("RGB").save(GRAPHICS / "box-art-1080x1080.png")
    canvas(2160, 2160, 0.72, DARK).convert("RGB").save(GRAPHICS / "box-art-2160x2160.png")
    poster(720, 1080).convert("RGB").save(GRAPHICS / "poster-art-720x1080.png")
    poster(1440, 2160).convert("RGB").save(GRAPHICS / "poster-art-1440x2160.png")


def edge_addon() -> None:
    folder = HERE / "edge-addon"
    folder.mkdir(parents=True, exist_ok=True)
    canvas(300, 300, 1.0).save(folder / "logo-300x300.png")
    # The same YouTube-free copy the app package carries; see
    # odm.store.make_store_extension.
    import sys
    import tempfile

    sys.path.insert(0, str(ROOT))
    from odm.store import make_store_extension

    with tempfile.TemporaryDirectory() as tmp:
        copy = make_store_extension(ROOT / "extension", Path(tmp) / "extension")
        shutil.make_archive(str(folder / "odm-extension"), "zip", copy)


if __name__ == "__main__":
    package_assets()
    store_graphics()
    edge_addon()
    print("assets:", len(list(ASSETS.glob("*.png"))), "graphics:", len(list(GRAPHICS.glob("*.png"))))
