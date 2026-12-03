"""Builds every Omni Den icon from the den door mark: the Android launcher,
adaptive, themed and notification icons, the iOS, macOS and Windows app icons,
the store icon and the in-app mark.

Run from the repository root with rsvg-convert on PATH and Pillow installed:

    python3 packages/omniden_app/tool/make_icons.py
"""

import json
import pathlib
import subprocess
import tempfile

from PIL import Image

ROOT = pathlib.Path.cwd()
APP = ROOT / "packages/omniden_app"
BRAND = ROOT / "docs/brand"
RES = APP / "android/app/src/main/res"

PLATE, INK, LIT = "#1A1C1F", "#F3F4F1", "#4FE0C9"
WHITE = "#FFFFFF"
LINE = 68

# The den door on its 1024 grid, without the plate. The glyph's box is
# x 162 to 862 and y 198 to 818, so its centre is (512, 508).
CENTRE = (512, 508)
HALF_DIAGONAL = 467


def glyph(ink: str, lit: str) -> str:
    stroke = f'fill="none" stroke="{ink}" stroke-width="{LINE}" stroke-linejoin="round"'
    return (
        f'<path d="M196 488 L512 232 L828 488" {stroke} stroke-linecap="round"/>'
        f'<path d="M292 410 V784 H732 V410" {stroke}/>'
        f'<path d="M432 750 V580 A80 80 0 0 1 592 580 V750 Z" fill="{lit}"/>'
    )


def svg(body: str, view: tuple[float, float, float, float], plate: str | None, rx: float) -> str:
    x, y, w, h = view
    back = ""
    if plate is not None:
        back = f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{rx}" fill="{plate}"/>'
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{x} {y} {w} {h}">{back}{body}</svg>'


def around_glyph(radius_share: float) -> tuple[float, float, float, float]:
    """A square view centred on the glyph, where the glyph's farthest corner
    is radius_share of the side away from the centre."""
    side = HALF_DIAGONAL / radius_share
    return (CENTRE[0] - side / 2, CENTRE[1] - side / 2, side, side)


def render(source: str, size: int, out: pathlib.Path) -> None:
    out.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile("w", suffix=".svg", delete=False) as f:
        f.write(source)
    subprocess.run(
        ["rsvg-convert", "-w", str(size), "-h", str(size), f.name, "-o", str(out)], check=True
    )
    pathlib.Path(f.name).unlink()


colour = glyph(INK, LIT)
white = glyph(WHITE, WHITE)
tile = svg(colour, (0, 0, 1024, 1024), PLATE, 232)
full_bleed = svg(colour, (0, 0, 1024, 1024), PLATE, 0)

# The mark the docs and the design doc show.
BRAND.mkdir(parents=True, exist_ok=True)
(BRAND / "omniden-mark.svg").write_text(tile + "\n")
render(tile, 1024, BRAND / "omniden-mark-1024.png")
render(tile, 512, BRAND / "play-store-icon-512.png")

# Android. Adaptive layers are 108dp and launchers keep a 66dp circle, so the
# glyph's farthest corner sits 30dp from the centre. Notification icons are
# 24dp, white on transparent, drawn to 22dp.
for name, f in {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}.items():
    mipmap = RES / f"mipmap-{name}"
    render(tile, round(48 * f), mipmap / "ic_launcher.png")
    render(
        svg(colour, around_glyph(30 / 108), None, 0),
        round(108 * f),
        mipmap / "ic_launcher_foreground.png",
    )
    render(
        svg(white, around_glyph(30 / 108), None, 0),
        round(108 * f),
        mipmap / "ic_launcher_monochrome.png",
    )
    render(
        svg(white, around_glyph(11 / 24), None, 0),
        round(24 * f),
        RES / f"drawable-{name}/ic_notification.png",
    )

# iOS applies its own mask and wants no transparency.
ios = APP / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
for image in json.loads((ios / "Contents.json").read_text())["images"]:
    points = float(image["size"].split("x")[0])
    render(full_bleed, round(points * int(image["scale"][0])), ios / image["filename"])

# macOS icons sit on a 824 tile inside the 1024 canvas.
mac_tile = svg(colour, (0, 0, 1024, 1024), PLATE, 232).replace(
    'viewBox="0 0 1024 1024"', 'viewBox="-100 -100 1224 1224"'
)
mac = APP / "macos/Runner/Assets.xcassets/AppIcon.appiconset"
for size in (16, 32, 64, 128, 256, 512, 1024):
    render(mac_tile, size, mac / f"app_icon_{size}.png")

# Windows takes one .ico holding every size.
with tempfile.TemporaryDirectory() as scratch:
    big = pathlib.Path(scratch) / "icon.png"
    render(tile, 256, big)
    ico = APP / "windows/runner/resources/app_icon.ico"
    Image.open(big).save(ico, sizes=[(s, s) for s in (16, 24, 32, 48, 64, 128, 256)])

# The mark the app draws in its own screens.
render(svg(colour, around_glyph(0.46), None, 0), 512, APP / "assets/brand/omniden_mark.png")
print("done")
