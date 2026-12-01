"""Render the original Dictate microphone at macOS icon sizes (requires Pillow)."""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter

size = 1024
resources = Path(__file__).resolve().parents[1] / "Resources"
canvas = Image.new("RGBA", (size, size))
tile = Image.new("L", canvas.size)
ImageDraw.Draw(tile).rounded_rectangle((67, 58, 957, 948), radius=205, fill=255)
shadow = Image.new("L", canvas.size)
ImageDraw.Draw(shadow).rounded_rectangle((70, 75, 954, 961), radius=206, fill=55)
canvas.putalpha(shadow.filter(ImageFilter.GaussianBlur(11)))

silver = Image.new("RGBA", canvas.size)
paint = ImageDraw.Draw(silver)
for y in range(size):
    t = max(0, min(1, (y - 58) / 890))
    paint.line((0, y, size, y), fill=tuple(round(a + (b - a) * t) for a, b in zip((251, 251, 252), (213, 216, 220))))
# A capsule, a U-shaped cradle and an integral foot. All parts share the same ink.
ink = (45, 49, 56)
paint.rounded_rectangle((428, 260, 596, 540), radius=84, fill=ink)
paint.arc((370, 344, 654, 621), start=0, end=180, fill=ink, width=30)
for x in (385, 639):
    paint.rounded_rectangle((x-15, 441, x+15, 491), radius=15, fill=ink)
paint.rounded_rectangle((496, 603, 528, 710), radius=14, fill=ink)
paint.rounded_rectangle((427, 690, 597, 721), radius=16, fill=ink)
silver.putalpha(tile)
canvas.alpha_composite(silver)
canvas.save(resources / "Dictate.png", optimize=True)
canvas.save(resources / "Dictate.icns", format="ICNS")
