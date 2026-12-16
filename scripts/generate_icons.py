#!/usr/bin/env python3
"""Generate custom geometric tech-minimalist SVG + Android adaptive + Web PWA icons."""

from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
APP = ROOT / "kaoyan_vocab"

# Geometry in normalized 108x108 adaptive icon canvas (safe zone centered 24..84)
# Stylized folded flashcard "K" inspired by Flutter/Google geometric ribbon aesthetic:
# - Left pillar: crisp vertical bar with 45-deg top-left chamfer
# - Upper diagonal ribbon: sky-cyan folded card arm sweeping top-right to center
# - Lower diagonal ribbon: ocean-blue / emerald-teal folded card arm sweeping center to bottom-right
# - Intersection fold shadow triangle for crisp geometric depth

SVG_MASTER = """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 108 108" width="512" height="512">
  <defs>
    <linearGradient id="bgGrad" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0%" stop-color="#F7FAFE"/>
      <stop offset="100%" stop-color="#E6F1FA"/>
    </linearGradient>
    <linearGradient id="pillarGrad" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0%" stop-color="#0077B6"/>
      <stop offset="100%" stop-color="#00527A"/>
    </linearGradient>
    <linearGradient id="topArmGrad" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0%" stop-color="#4FC3F7"/>
      <stop offset="100%" stop-color="#0288D1"/>
    </linearGradient>
    <linearGradient id="botArmGrad" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0%" stop-color="#26C6A5"/>
      <stop offset="100%" stop-color="#006B58"/>
    </linearGradient>
  </defs>
  <rect x="0" y="0" width="108" height="108" rx="26" fill="url(#bgGrad)"/>
  <!-- Left vertical card spine -->
  <polygon points="30,30 43,23 43,85 30,78" fill="url(#pillarGrad)"/>
  <!-- Bottom-right emerald folded ribbon -->
  <polygon points="43,54 57,54 81,82 64,82" fill="url(#botArmGrad)"/>
  <!-- Intersection fold shadow -->
  <polygon points="43,54 57,54 63,61 49,61" fill="#003E33" fill-opacity="0.28"/>
  <!-- Top-right sky-blue folded ribbon -->
  <polygon points="64,26 81,26 57,54 43,54" fill="url(#topArmGrad)"/>
  <!-- Minimal floating accent card diamond -->
  <polygon points="75,54 81,48 87,54 81,60" fill="#006494" fill-opacity="0.22"/>
</svg>
"""

ANDROID_BG_XML = """<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <path
        android:fillColor="#EFF5FB"
        android:pathData="M0,0h108v108h-108z" />
</vector>
"""

ANDROID_FG_XML = """<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <!-- Left vertical card spine -->
    <path
        android:fillColor="#006494"
        android:pathData="M30,30 L43,23 L43,85 L30,78 Z" />
    <!-- Bottom-right emerald folded ribbon -->
    <path
        android:fillColor="#008970"
        android:pathData="M43,54 L57,54 L81,82 L64,82 Z" />
    <!-- Intersection fold shadow -->
    <path
        android:fillColor="#47003E33"
        android:pathData="M43,54 L57,54 L63,61 L49,61 Z" />
    <!-- Top-right sky-blue folded ribbon -->
    <path
        android:fillColor="#29B6F6"
        android:pathData="M64,26 L81,26 L57,54 L43,54 Z" />
    <!-- Minimal geometric accent diamond -->
    <path
        android:fillColor="#38006494"
        android:pathData="M75,54 L81,48 L87,54 L81,60 Z" />
</vector>
"""

ANDROID_MONO_XML = """<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <path
        android:fillColor="#FF000000"
        android:pathData="M30,30 L43,23 L43,85 L30,78 Z" />
    <path
        android:fillColor="#FF000000"
        android:pathData="M64,26 L81,26 L57,54 L81,82 L64,82 L43,54 Z" />
</vector>
"""

ANDROID_ADAPTIVE_XML = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@drawable/ic_launcher_background" />
    <foreground android:drawable="@drawable/ic_launcher_foreground" />
    <monochrome android:drawable="@drawable/ic_launcher_monochrome" />
</adaptive-icon>
"""


def render_icon_png(size: int, rounded: bool = True, maskable: bool = False) -> Image.Image:
    """Render super-sampled anti-aliased geometric icon at requested pixel size."""
    ss = 4
    w = size * ss
    img = Image.new("RGBA", (w, w), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img, "RGBA")

    # Background
    if rounded and not maskable:
        radius = int(w * 0.24)
        draw.rounded_rectangle([0, 0, w - 1, w - 1], radius=radius, fill=(239, 245, 251, 255))
    else:
        draw.rectangle([0, 0, w - 1, w - 1], fill=(239, 245, 251, 255))

    def pt(x: float, y: float) -> tuple[float, float]:
        if maskable:
            # Slightly inset for maskable safe area
            scale = 0.86
            off = (1.0 - scale) * 54.0
            nx = off + x * scale
            ny = off + y * scale
            return (nx / 108.0 * w, ny / 108.0 * w)
        return (x / 108.0 * w, y / 108.0 * w)

    # Subtle bottom-right ambient wash
    draw.polygon([pt(0, 108), pt(108, 108), pt(108, 36)], fill=(203, 230, 255, 65))

    # Left vertical card spine (deep ocean blue)
    draw.polygon([pt(30, 30), pt(43, 23), pt(43, 85), pt(30, 78)], fill=(0, 100, 148, 255))

    # Bottom-right emerald-teal folded ribbon
    draw.polygon([pt(43, 54), pt(57, 54), pt(81, 82), pt(64, 82)], fill=(0, 137, 112, 255))

    # Intersection fold shadow
    draw.polygon([pt(43, 54), pt(57, 54), pt(63, 61), pt(49, 61)], fill=(0, 56, 45, 72))

    # Top-right vibrant sky-blue folded ribbon
    draw.polygon([pt(64, 26), pt(81, 26), pt(57, 54), pt(43, 54)], fill=(41, 182, 246, 255))

    # Crisp highlight edge on top ribbon
    draw.polygon([pt(64, 26), pt(81, 26), pt(77, 30.5), pt(60.5, 30.5)], fill=(255, 255, 255, 48))

    # Minimal geometric accent diamond
    draw.polygon([pt(75, 54), pt(81, 48), pt(87, 54), pt(81, 60)], fill=(0, 100, 148, 58))

    return img.resize((size, size), Image.Resampling.LANCZOS)


def main() -> None:
    # 1. Master SVG asset
    svg_path = APP / "assets" / "app_icon.svg"
    svg_path.write_text(SVG_MASTER, encoding="utf-8")

    # 2. Android Adaptive Vector Drawables
    res = APP / "android" / "app" / "src" / "main" / "res"
    drawable_dir = res / "drawable"
    drawable_dir.mkdir(parents=True, exist_ok=True)
    (drawable_dir / "ic_launcher_background.xml").write_text(ANDROID_BG_XML, encoding="utf-8")
    (drawable_dir / "ic_launcher_foreground.xml").write_text(ANDROID_FG_XML, encoding="utf-8")
    (drawable_dir / "ic_launcher_monochrome.xml").write_text(ANDROID_MONO_XML, encoding="utf-8")

    anydpi = res / "mipmap-anydpi-v26"
    anydpi.mkdir(parents=True, exist_ok=True)
    (anydpi / "ic_launcher.xml").write_text(ANDROID_ADAPTIVE_XML, encoding="utf-8")

    # 3. Android fallback mipmap PNGs
    for folder, px in [
        ("mipmap-mdpi", 48),
        ("mipmap-hdpi", 72),
        ("mipmap-xhdpi", 96),
        ("mipmap-xxhdpi", 144),
        ("mipmap-xxxhdpi", 192),
    ]:
        out_dir = res / folder
        out_dir.mkdir(parents=True, exist_ok=True)
        render_icon_png(px, rounded=True).save(out_dir / "ic_launcher.png")

    # 4. Web favicon & PWA icons
    web_dir = APP / "web"
    web_icons = web_dir / "icons"
    web_icons.mkdir(parents=True, exist_ok=True)
    render_icon_png(64, rounded=True).save(web_dir / "favicon.png")
    render_icon_png(192, rounded=True).save(web_icons / "Icon-192.png")
    render_icon_png(512, rounded=True).save(web_icons / "Icon-512.png")
    render_icon_png(192, rounded=False, maskable=True).save(web_icons / "Icon-maskable-192.png")
    render_icon_png(512, rounded=False, maskable=True).save(web_icons / "Icon-maskable-512.png")

    print("Successfully generated SVG, Android adaptive + mipmap icons, and Web PWA icons!")


if __name__ == "__main__":
    main()
