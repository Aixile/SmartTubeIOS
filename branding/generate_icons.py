#!/usr/bin/env python3
"""Regenerates every app-icon PNG from the BrightTube "b" mark.

Usage: python3 branding/generate_icons.py   (needs `rsvg-convert` and Pillow)

The mark and colours are defined once here; the SVG masters in this folder
and all PNGs in the asset catalogs are outputs of this script.
"""

from __future__ import annotations

import io
import subprocess
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
BRANDING = ROOT / "branding"
IOS_SET = ROOT / "SmartTubeApp/SmartTubeApp/Assets.xcassets/AppIcon.appiconset"
TV_BRAND = ROOT / "SmartTubeApp/Smart Tube/Assets.xcassets/App Icon & Top Shelf Image.brandassets"
TV_LOGO = ROOT / "SmartTubeApp/Smart Tube/Assets.xcassets/BrightTubeLogo.imageset"

INK = "#0E0E12"
PAPER_TOP = "#FFFFFF"
PAPER_BOTTOM = "#D5CEC0"

# The mark, drawn on a 1024 grid. Its bounding box is centred on GLYPH_CENTRE.
GLYPH_CENTRE = (530, 512)
GLYPH_HEIGHT = 552
GLYPH = (
    '<path d="M324 286 A50 50 0 0 1 424 286 L424 700 L388 788 L360 788 A36 36 0 0 1 324 752 Z"/>'
    '<path d="M388 472 L388 752 L700 612 Z" stroke="{c}" stroke-width="72" stroke-linejoin="round"/>'
)

IOS_SIZES = [16, 20, 29, 32, 40, 58, 60, 64, 76, 80, 87, 120, 128, 152, 167, 180, 256, 512, 1024]


def glyph(cx: float, cy: float, height: float, colour: str, opacity: float = 1.0) -> str:
    scale = height / GLYPH_HEIGHT
    gx, gy = GLYPH_CENTRE
    return (
        f'<g fill="{colour}" opacity="{opacity}" '
        f'transform="translate({cx} {cy}) scale({scale}) translate({-gx} {-gy})">'
        + GLYPH.format(c=colour)
        + "</g>"
    )


def gradient_background(width: int, height: int) -> str:
    return (
        '<defs><linearGradient id="bg" x1="0" y1="0" x2="0" y2="1">'
        f'<stop offset="0" stop-color="{PAPER_TOP}"/><stop offset="1" stop-color="{PAPER_BOTTOM}"/>'
        "</linearGradient></defs>"
        f'<rect width="{width}" height="{height}" fill="url(#bg)"/>'
    )


def svg(width: int, height: int, body: str) -> str:
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} {height}" '
        f'width="{width}" height="{height}">{body}</svg>\n'
    )


def render(svg_text: str, out: Path, width: int, opaque: bool) -> None:
    png = subprocess.run(
        ["rsvg-convert", "-w", str(width), "-f", "png"],
        input=svg_text.encode(),
        capture_output=True,
        check=True,
    ).stdout
    image = Image.open(io.BytesIO(png))
    image = image.convert("RGB" if opaque else "RGBA")
    out.parent.mkdir(parents=True, exist_ok=True)
    image.save(out, optimize=True)


def ios_light() -> str:
    return svg(1024, 1024, gradient_background(1024, 1024) + glyph(512, 512, 720, INK))


def tv_layers(width: int, height: int) -> dict[str, str]:
    mark = height * 0.66
    cx, cy = width / 2, height / 2
    blur = height * 0.035
    shadow = (
        f'<defs><filter id="soft" x="-50%" y="-50%" width="200%" height="200%">'
        f'<feGaussianBlur stdDeviation="{blur}"/></filter></defs>'
        f'<g filter="url(#soft)">{glyph(cx, cy + height * 0.03, mark, INK, 0.22)}</g>'
    )
    return {
        "Back": svg(width, height, gradient_background(width, height)),
        "Middle": svg(width, height, shadow),
        "Front": svg(width, height, glyph(cx, cy, mark, INK)),
    }


def top_shelf(width: int, height: int) -> str:
    return svg(width, height, gradient_background(width, height) + glyph(width / 2, height / 2, height * 0.66, INK))


def main() -> None:
    light = ios_light()
    (BRANDING / "brighttube-icon.svg").write_text(light)
    render(light, TV_LOGO / "brighttube-logo.png", 512, opaque=True)

    for size in IOS_SIZES:
        render(light, IOS_SET / f"icon-{size}.png", size, opaque=True)
    # The dark-mode slot deliberately uses the same ink-on-paper artwork.
    render(light, IOS_SET / "icon-dark-1024.png", 1024, opaque=True)

    stacks = {
        "App Icon.imagestack": [(400, 240, "icon-tv-400x240.png"), (800, 480, "icon-tv-800x480.png")],
        "App Icon - App Store.imagestack": [(1280, 768, "icon-tv-appstore-1280x768.png")],
    }
    for stack, outputs in stacks.items():
        for width, height, name in outputs:
            for layer, text in tv_layers(width, height).items():
                out = TV_BRAND / stack / f"{layer}.imagestacklayer/Content.imageset" / name
                render(text, out, width, opaque=(layer == "Back"))

    shelves = [
        ("Top Shelf Image.imageset", 1920, 720, "icon-tv-topshelf-1920x720.png"),
        ("Top Shelf Image Wide.imageset", 2320, 720, "icon-tv-topshelf-wide-2320x720.png"),
        ("Top Shelf Image Wide.imageset", 4640, 1440, "icon-tv-topshelf-wide-4640x1440.png"),
    ]
    for folder, width, height, name in shelves:
        render(top_shelf(width, height), TV_BRAND / folder / name, width, opaque=True)


if __name__ == "__main__":
    main()
