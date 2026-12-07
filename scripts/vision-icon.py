#!/usr/bin/env python3
"""visionOS layered app icon (PLAN-visionos §3.4, risk R10): the iOS C1 "Nine Beads" icon as a Solid Image Stack.

  scripts/vision-icon.py generate          rasterize the three 1024x1024 layer PNGs into
                                           Vision/VisionIcon.xcassets/AppIcon.solidimagestack/*/Content.imageset/
  scripts/vision-icon.py check [<outdir>]  validate the checked-in layers and write composited previews to <outdir>
                                           (default: icon-preview); exits 1 if a check fails

Source of truth (read only, never edited here): the bead geometry in design/icon/fg1.svg and fg2.svg, and the light
appearance colours in App/AppIcon.icon/icon.json (background gradient, fg1 translucency, layer fills).

  Front  = fg2, the three small beads, solid (translucency off in icon.json); transparent elsewhere.
  Middle = fg1, the three large and three medium beads, at opacity 1 - translucency (0.5); transparent elsewhere.
  Back   = the light vertical background gradient, fully opaque (an RGB PNG, no alpha channel).

visionOS applies its own circular mask, glass, specular and parallax; the layers carry no mask. Needs Pillow.
"""
import json
import os
import sys
import xml.etree.ElementTree as ET

from PIL import Image, ImageChops, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
STACK = os.path.join(ROOT, "Vision", "VisionIcon.xcassets", "AppIcon.solidimagestack")
LAYERS = ("Front", "Middle", "Back")
SIZE = 1024
SUPERSAMPLE = 4


def layer_png(name):
    return os.path.join(STACK, f"{name}.solidimagestacklayer", "Content.imageset", f"{name}.png")


def srgb(value):
    # "srgb:r,g,b,a" with 0-1 components (icon.json).
    assert value.startswith("srgb:"), value
    r, g, b, a = (float(c) for c in value[5:].split(","))
    return tuple(round(c * 255) for c in (r, g, b)), a


def light(specs):
    # The default (light) appearance is the fill specialization without an "appearance" key.
    return next(s["value"] for s in specs if "appearance" not in s)


def circles(svg_name):
    tree = ET.parse(os.path.join(ROOT, "design", "icon", svg_name))
    out = []
    for el in tree.iter():
        if el.tag.endswith("circle"):
            out.append((float(el.get("cx")), float(el.get("cy")), float(el.get("r"))))
    assert out, f"no circles in {svg_name}"
    return out


def load_icon_json():
    with open(os.path.join(ROOT, "App", "AppIcon.icon", "icon.json")) as f:
        icon = json.load(f)
    gradient = light(icon["fill-specializations"])
    assert gradient["orientation"] == {"start": {"x": 0.5, "y": 0}, "stop": {"x": 0.5, "y": 1}}, gradient
    top, bottom = (srgb(c)[0] for c in gradient["linear-gradient"])
    layers = {}
    for group in icon["groups"]:
        translucency = group.get("translucency", {})
        opacity = 1.0 - translucency["value"] if translucency.get("enabled") else 1.0
        for layer in group["layers"]:
            rgb, a = srgb(light(layer["fill-specializations"])["solid"])
            layers[layer["image-name"]] = (rgb, a * opacity)
    return top, bottom, layers


def beads(svg_name, rgb, opacity):
    big = SIZE * SUPERSAMPLE
    mask = Image.new("L", (big, big), 0)
    draw = ImageDraw.Draw(mask)
    for cx, cy, r in circles(svg_name):
        s = SUPERSAMPLE
        draw.ellipse(((cx - r) * s, (cy - r) * s, (cx + r) * s, (cy + r) * s), fill=255)
    mask = mask.resize((SIZE, SIZE), Image.LANCZOS)
    alpha = mask.point(lambda v: round(v * opacity))
    img = Image.new("RGBA", (SIZE, SIZE), rgb + (0,))
    img.putalpha(alpha)
    return img


def gradient(top, bottom):
    img = Image.new("RGB", (SIZE, SIZE))
    draw = ImageDraw.Draw(img)
    for y in range(SIZE):
        t = (y + 0.5) / SIZE
        draw.line(((0, y), (SIZE - 1, y)), fill=tuple(round(a + (b - a) * t) for a, b in zip(top, bottom)))
    return img


def generate():
    top, bottom, fills = load_icon_json()
    images = {
        "Front": beads("fg2.svg", *fills["fg2.svg"]),
        "Middle": beads("fg1.svg", *fills["fg1.svg"]),
        "Back": gradient(top, bottom),
    }
    for name, img in images.items():
        img.save(layer_png(name), optimize=True)
        print(f"wrote {os.path.relpath(layer_png(name), ROOT)} ({img.mode} {img.size[0]}x{img.size[1]})")


def check(outdir):
    failures = []

    def require(cond, msg):
        print(("PASS  " if cond else "FAIL  ") + msg)
        if not cond:
            failures.append(msg)

    imgs = {}
    for name in LAYERS:
        path = layer_png(name)
        rel = os.path.relpath(path, ROOT)
        if not os.path.isfile(path):
            require(False, f"{rel} exists")
            continue
        img = Image.open(path)
        img.load()
        require(img.format == "PNG", f"{rel} is a PNG (format {img.format})")
        require(img.size == (SIZE, SIZE), f"{rel} is {SIZE}x{SIZE} (is {img.size[0]}x{img.size[1]})")
        imgs[name] = img.convert("RGBA")
    if len(imgs) == len(LAYERS):
        back_alpha = imgs["Back"].getchannel("A").getextrema()
        require(back_alpha == (255, 255), f"Back is fully opaque (alpha range {back_alpha})")
        for name in ("Front", "Middle"):
            a = imgs[name].getchannel("A")
            corners = [a.getpixel(p) for p in ((0, 0), (SIZE - 1, 0), (0, SIZE - 1), (SIZE - 1, SIZE - 1))]
            require(corners == [0, 0, 0, 0], f"{name} is transparent at the corners ({corners})")
            require(a.getextrema()[1] > 0, f"{name} has visible content (max alpha {a.getextrema()[1]})")
            # visionOS crops the icon to a circle: nothing visible may lie outside the inscribed circle.
            outside = Image.new("L", (SIZE, SIZE), 255)
            ImageDraw.Draw(outside).ellipse((0, 0, SIZE - 1, SIZE - 1), fill=0)
            spill = ImageChops.multiply(a, outside).getextrema()[1]
            require(spill == 0, f"{name} has no content outside the circular mask (max alpha there {spill})")
        mid_max = imgs["Middle"].getchannel("A").getextrema()[1]
        require(120 <= mid_max <= 136, f"Middle is translucent glass, max alpha about 128 (is {mid_max})")
        front_max = imgs["Front"].getchannel("A").getextrema()[1]
        require(front_max == 255, f"Front is solid (max alpha {front_max})")

        os.makedirs(outdir, exist_ok=True)
        flat = imgs["Back"].copy()
        flat.alpha_composite(imgs["Middle"])
        flat.alpha_composite(imgs["Front"])
        flat.convert("RGB").save(os.path.join(outdir, "vision-icon-composite.png"))
        round_mask = Image.new("L", (SIZE * SUPERSAMPLE,) * 2, 0)
        ImageDraw.Draw(round_mask).ellipse((0, 0, SIZE * SUPERSAMPLE - 1, SIZE * SUPERSAMPLE - 1), fill=255)
        circle = flat.copy()
        circle.putalpha(round_mask.resize((SIZE, SIZE), Image.LANCZOS))
        circle.save(os.path.join(outdir, "vision-icon-circle.png"))
        for name in LAYERS:
            imgs[name].save(os.path.join(outdir, f"vision-icon-layer-{name.lower()}.png"))
        with open(os.path.join(outdir, "README.txt"), "w") as f:
            f.write(
                "Flat Pillow composite of the visionOS AppIcon Solid Image Stack (Back, then Middle, then Front),\n"
                "square and with the circular visionOS mask. An approximation: visionOS adds glass, specular,\n"
                "shadows and parallax between the layers. Layers: Vision/VisionIcon.xcassets/AppIcon.solidimagestack.\n"
            )
        print(f"previews written to {outdir}/")
    if failures:
        print(f"{len(failures)} check(s) failed")
        return 1
    return 0


def main(argv):
    if len(argv) >= 2 and argv[1] == "generate":
        generate()
        return 0
    if len(argv) >= 2 and argv[1] == "check":
        return check(argv[2] if len(argv) > 2 else "icon-preview")
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
