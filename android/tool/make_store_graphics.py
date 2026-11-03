"""Build the Google Play listing graphics from the launcher icon artwork.

Writes into play-store/graphics/:

- icon-512.png             the store icon: a full square, because Play applies
                           its own rounded mask and a pre-rounded icon would end
                           up with doubled corners
- feature-graphic.png      1024x500, no transparency (Play rejects alpha here)

Run from the android/ directory:  python tool/make_store_graphics.py
"""

from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
FOREGROUND = ROOT / "assets" / "icon" / "odm_foreground.png"
OUT = ROOT / "play-store" / "graphics"

# Sampled from odm_icon.png so the store art matches the launcher icon.
BLUE = (47, 111, 237)
DEEP_BLUE = (24, 64, 168)
WHITE = (255, 255, 255)

FONTS = Path("C:/Windows/Fonts")


def font(name: str, size: int) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(str(FONTS / name), size)


def store_icon() -> None:
    icon = Image.new("RGBA", (1024, 1024), BLUE + (255,))
    # The foreground is drawn near full-bleed for the adaptive icon; shrink it
    # to the proportions of odm_icon.png so it does not crowd the store mask.
    arrow = Image.open(FOREGROUND).convert("RGBA").resize((656, 656), Image.LANCZOS)
    icon.alpha_composite(arrow, ((1024 - 656) // 2, (1024 - 656) // 2))
    icon.resize((512, 512), Image.LANCZOS).save(OUT / "icon-512.png")


def feature_graphic() -> None:
    width, height = 1024, 500

    # A left-to-right gradient, lighter where the arrow sits.
    canvas = Image.new("RGB", (width, height))
    draw = ImageDraw.Draw(canvas)
    for x in range(width):
        t = x / (width - 1)
        colour = tuple(round(BLUE[i] + (DEEP_BLUE[i] - BLUE[i]) * t) for i in range(3))
        draw.line([(x, 0), (x, height)], fill=colour)

    arrow = Image.open(FOREGROUND).convert("RGBA")
    arrow = arrow.crop(arrow.getbbox())
    scale = 300 / arrow.height
    arrow = arrow.resize((round(arrow.width * scale), 300), Image.LANCZOS)
    canvas.paste(arrow, (110, (height - arrow.height) // 2), arrow)

    text_x = 430
    draw.text((text_x, 120), "ODM", font=font("segoeuib.ttf", 120), fill=WHITE)
    draw.text((text_x, 270), "Osman Download Manager", font=font("segoeui.ttf", 42), fill=WHITE)
    draw.text(
        (text_x, 330),
        "Fast  \u00b7  Resumable  \u00b7  Background downloads",
        font=font("segoeui.ttf", 28),
        fill=(220, 230, 255),
    )

    canvas.save(OUT / "feature-graphic.png")


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    store_icon()
    feature_graphic()
    print(f"Wrote {OUT}")
