#!/usr/bin/env python3
"""Render Ani's launcher icons into assets/branding/ (requires Pillow).

The mark is an ani-cli prompt: a vermilion play triangle followed by an
off-white block cursor, on OLED black.
"""

from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets/branding"
BG = (0, 0, 0, 255)
ACCENT = (255, 59, 48, 255)
TEXT = (244, 244, 246, 255)


def master(size: int = 1024, scale: int = 4) -> Image.Image:
    s = size * scale
    img = Image.new("RGBA", (s, s), BG)
    d = ImageDraw.Draw(img)
    h = s * 0.34          # glyph height
    tri_w = h * 0.86      # play triangle width
    gap = s * 0.06
    cur_w = s * 0.11      # cursor block width
    total = tri_w + gap + cur_w
    x0 = (s - total) / 2
    y0 = (s - h) / 2
    d.polygon([(x0, y0), (x0 + tri_w, y0 + h / 2), (x0, y0 + h)], fill=ACCENT)
    cx = x0 + tri_w + gap
    d.rectangle([cx, y0, cx + cur_w, y0 + h], fill=TEXT)
    return img.resize((size, size), Image.LANCZOS)


def main() -> None:
    base = master()
    OUT.mkdir(parents=True, exist_ok=True)
    base.convert("RGB").save(OUT / "icon-1024.png")

    android = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
    for name, px in android.items():
        target = OUT / f"android/mipmap-{name}/ic_launcher.png"
        target.parent.mkdir(parents=True, exist_ok=True)
        base.resize((px, px), Image.LANCZOS).convert("RGB").save(target)

    ios = {
        "Icon-App-20x20@1x.png": 20, "Icon-App-20x20@2x.png": 40, "Icon-App-20x20@3x.png": 60,
        "Icon-App-29x29@1x.png": 29, "Icon-App-29x29@2x.png": 58, "Icon-App-29x29@3x.png": 87,
        "Icon-App-40x40@1x.png": 40, "Icon-App-40x40@2x.png": 80, "Icon-App-40x40@3x.png": 120,
        "Icon-App-60x60@2x.png": 120, "Icon-App-60x60@3x.png": 180,
        "Icon-App-76x76@1x.png": 76, "Icon-App-76x76@2x.png": 152,
        "Icon-App-83.5x83.5@2x.png": 167, "Icon-App-1024x1024@1x.png": 1024,
    }
    ios_dir = OUT / "ios/AppIcon.appiconset"
    ios_dir.mkdir(parents=True, exist_ok=True)
    for name, px in ios.items():
        # iOS icons must be opaque (no alpha channel).
        base.resize((px, px), Image.LANCZOS).convert("RGB").save(ios_dir / name)


if __name__ == "__main__":
    main()
