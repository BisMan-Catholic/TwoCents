#!/usr/bin/env python3
"""Render the Google Play icon and feature graphic from the app's own launcher icon."""

import argparse
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
# The launcher icon's background (app/src/main/res/drawable/ic_launcher_background.xml).
TOP = (42, 75, 168)
BOTTOM = (14, 31, 85)
GOLD = (242, 193, 78)
WHITE = (255, 255, 255)
# Arial or a font with Arial's widths first, so the title fits the same on every machine; DejaVu Sans is wider.
FONT_CANDIDATES = {
    False: (
        Path("/System/Library/Fonts/Supplemental/Arial.ttf"),
        Path("/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf"),
        Path("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"),
    ),
    True: (
        Path("/System/Library/Fonts/Supplemental/Arial Bold.ttf"),
        Path("/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf"),
        Path("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"),
    ),
}


def load_font(size: int, bold: bool = False) -> ImageFont.FreeTypeFont:
    for candidate in FONT_CANDIDATES[bold]:
        if candidate.is_file():
            return ImageFont.truetype(str(candidate), size=size)
    raise FileNotFoundError("Install Liberation Sans, Arial or DejaVu Sans to render Play graphics.")


def gradient(size: tuple[int, int]) -> Image.Image:
    """The icon's top-to-bottom blue, with the soft glow near the top."""
    width, height = size
    image = Image.new("RGB", size)
    draw = ImageDraw.Draw(image)
    for y in range(height):
        t = y / max(height - 1, 1)
        color = tuple(round(TOP[i] + (BOTTOM[i] - TOP[i]) * t) for i in range(3))
        draw.line(((0, y), (width, y)), fill=color)
    glow = Image.new("L", size, 0)
    radius = int(min(width, height) * 0.6)
    center = (width // 2, int(height * 0.42))
    glow_draw = ImageDraw.Draw(glow)
    for step in range(radius, 0, -4):
        alpha = int(46 * (1 - step / radius))
        glow_draw.ellipse(
            (center[0] - step, center[1] - step, center[0] + step, center[1] + step),
            fill=alpha,
        )
    image.paste(Image.new("RGB", size, WHITE), (0, 0), glow)
    return image


def load_foreground(path: Path, size: tuple[int, int]) -> Image.Image:
    return Image.open(path).convert("RGBA").resize(size, Image.Resampling.LANCZOS)


def save_png(image: Image.Image, path: Path, size: tuple[int, int], max_bytes: int) -> None:
    if image.size != size:
        raise ValueError(f"{path.name} must be {size[0]}x{size[1]}.")
    image.save(path, format="PNG", optimize=True)
    if path.stat().st_size > max_bytes:
        raise ValueError(f"{path.name} exceeds the {max_bytes}-byte limit.")


def make_icon(foreground_path: Path, output_path: Path) -> None:
    icon = gradient((512, 512)).convert("RGBA")
    # The launcher foreground keeps its art inside Android's small safe zone; Play shows the
    # whole square, so the art is drawn larger.
    size = 672
    offset = (512 - size) // 2
    layer = Image.new("RGBA", (512, 512))
    layer.paste(load_foreground(foreground_path, (size, size)), (offset, offset))
    icon.alpha_composite(layer)
    save_png(icon.convert("RGB"), output_path, (512, 512), 1_000_000)


def make_feature_graphic(foreground_path: Path, output_path: Path) -> None:
    graphic = gradient((1024, 500))
    foreground = load_foreground(foreground_path, (500, 500))
    graphic.paste(foreground, (0, 0), foreground)

    draw = ImageDraw.Draw(graphic)
    draw.rectangle((492, 72, 495, 428), fill=GOLD)
    draw.text((548, 150), "Two Cents", font=load_font(56, bold=True), fill=WHITE)
    draw.text((551, 228), "The couples budget, on Android", font=load_font(25, bold=True), fill=GOLD)
    draw.rectangle((551, 273, 960, 274), fill=GOLD)
    draw.text((551, 296), "What's left  •  Who spent what  •  Log expenses", font=load_font(19), fill=WHITE)
    draw.text((551, 334), "Synced with iPhone and Mac through iCloud", font=load_font(19), fill=WHITE)
    save_png(graphic, output_path, (1024, 500), 15_000_000)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--output-dir", type=Path, default=ROOT / "play-store-assets")
    args = parser.parse_args()
    args.output_dir.mkdir(parents=True, exist_ok=True)

    foreground = ROOT / "app/src/main/res/mipmap-xxxhdpi/ic_launcher_foreground.png"
    make_icon(foreground, args.output_dir / "app-icon-512.png")
    make_feature_graphic(foreground, args.output_dir / "feature-graphic-1024x500.png")


if __name__ == "__main__":
    main()
