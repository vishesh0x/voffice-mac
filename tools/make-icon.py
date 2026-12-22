#!/usr/bin/env python3
"""Draws the macOS app icon (macOS 14 and 15 style) from the brand mark paths in docs/brand/voffice-mark.svg:
a paper squircle (tile gradient #FBF9F4 to #EFEBE3, 824 pt body on the 1024 pt canvas) with the ink and vermilion
arms of the folded-paper V. Writes App/Resources/Assets.xcassets/AppIcon.appiconset. Needs Pillow.
usage: tools/make-icon.py docs/brand/voffice-mark.svg App/Resources/Assets.xcassets/AppIcon.appiconset"""
import json, re, sys
from PIL import Image, ImageDraw, ImageFilter

svg, out = sys.argv[1], sys.argv[2]
text = open(svg).read()
vb = [float(v) for v in re.search(r'viewBox="([^"]+)"', text).group(1).split()]
paths = re.findall(r'<path fill="(#[0-9A-Fa-f]{6})" d="([^"]+)"', text)

S = 1024
def render():
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    body, radius = 824, 185
    x0 = (S - body) // 2
    # Shadow under the tile (the standard macOS icon shadow, soft and low).
    shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle([x0, x0 + 12, x0 + body, x0 + body + 12], radius, fill=(0, 0, 0, 70))
    img = Image.alpha_composite(img, shadow.filter(ImageFilter.GaussianBlur(14)))
    # The paper tile, top to bottom gradient.
    tile = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    grad = Image.new("RGBA", (S, S))
    top, bottom = (0xFB, 0xF9, 0xF4), (0xEF, 0xEB, 0xE3)
    gd = ImageDraw.Draw(grad)
    for y in range(S):
        t = min(max((y - x0) / body, 0), 1)
        gd.line([(0, y), (S, y)], fill=tuple(int(a + (b - a) * t) for a, b in zip(top, bottom)) + (255,))
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle([x0, x0, x0 + body, x0 + body], radius, fill=255)
    tile.paste(grad, (0, 0), mask)
    img = Image.alpha_composite(img, tile)
    # The mark, fitted in 62 % of the body, centred.
    d = ImageDraw.Draw(img)
    scale = body * 0.62 / max(vb[2], vb[3])
    ox = S / 2 - (vb[0] + vb[2] / 2) * scale
    oy = S / 2 - (vb[1] + vb[3] / 2) * scale
    for colour, data in paths:
        pts = [(float(a) * scale + ox, float(b) * scale + oy) for a, b in re.findall(r'(-?[\d.]+),(-?[\d.]+)', data)]
        d.polygon(pts, fill=colour)
    return img

big = render()
images = []
for pt in (16, 32, 128, 256, 512):
    for scale in (1, 2):
        px = pt * scale
        name = f"icon_{pt}x{pt}{'@2x' if scale == 2 else ''}.png"
        big.resize((px, px), Image.LANCZOS).save(f"{out}/{name}")
        images.append({"idiom": "mac", "size": f"{pt}x{pt}", "scale": f"{scale}x", "filename": name})
json.dump({"images": images, "info": {"author": "xcode", "version": 1}}, open(f"{out}/Contents.json", "w"), indent=2)
print("icon written to", out)
