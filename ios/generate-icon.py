"""Regenerate the opaque iOS icon with Pillow."""
from pathlib import Path
from PIL import Image, ImageDraw

image = Image.new("RGB", (1024, 1024))
draw = ImageDraw.Draw(image)
for y in range(1024):
    t = y / 1023
    draw.line((0, y, 1024, y), fill=tuple(round(a + (b-a)*t) for a, b in zip((60, 84, 137), (21, 33, 65))))

for x, top, width, color, tilt in [
    (186, 270, 138, "#fcf2d9", 0),
    (348, 181, 153, "#e8b579", 0),
    (525, 321, 116, "#a4d6cf", 0),
    (663, 238, 127, "#fcf2d9", 14),
]:
    book = Image.new("RGBA", image.size)
    pen = ImageDraw.Draw(book)
    pen.rounded_rectangle((x, top, x+width, 760), 20, color)
    for y in (top+54, top+78, 694):
        pen.rectangle((x, y, x+width, y+9), "#374e78")
    book = book.rotate(tilt, center=(x, 760), resample=Image.Resampling.BICUBIC)
    image.paste(book, mask=book.getchannel("A"))
draw.rounded_rectangle((120, 780, 904, 833), 24, "#faf2dc")
image.save(Path(__file__).parent / "App/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
