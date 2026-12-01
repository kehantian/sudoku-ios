#!/usr/bin/env python3
"""Writes a ladder of AppIcon.icon variants (one icon.json key family added per step) so that an actool or
ictool failure points at the key that broke it. Usage: make_variants.py <committed AppIcon.icon> <out dir>.
Every variant is <out>/<name>/AppIcon.icon. Stdlib only."""
import copy, json, os, shutil, sys

src, out = sys.argv[1], sys.argv[2]
with open(os.path.join(src, "icon.json")) as f:
    full = json.load(f)

def col(h, prefix="srgb"):
    h = h.lstrip("#")
    r, g, b = (int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))
    return f"{prefix}:{r:.5f},{g:.5f},{b:.5f},1.00000"

ORIENT = {"start": {"x": 0.5, "y": 0}, "stop": {"x": 0.5, "y": 1}}
LIGHT = ["#5290FB", "#2861E2"]
DARK = ["#18213B", "#080B16"]
SMALL = {"name": "fg2", "image-name": "fg2.svg"}
SHARED = {"squares": "shared"}

def grad(c, prefix="srgb"):
    return {"linear-gradient": [col(x, prefix) for x in c], "orientation": ORIENT}

def recolour(obj, prefix):
    if isinstance(obj, dict):
        return {k: recolour(v, prefix) for k, v in obj.items()}
    if isinstance(obj, list):
        return [recolour(v, prefix) for v in obj]
    if isinstance(obj, str) and obj.startswith("srgb:"):
        return prefix + ":" + obj[len("srgb:"):]
    return obj

def strip_layer_fills(obj):
    o = copy.deepcopy(obj)
    for g in o["groups"]:
        for l in g["layers"]:
            l.pop("fill-specializations", None)
            l.pop("fill", None)
    return o

def drop_appearance(obj, appearance):
    if isinstance(obj, dict):
        return {k: drop_appearance(v, appearance) for k, v in obj.items()}
    if isinstance(obj, list):
        return [drop_appearance(v, appearance) for v in obj
                if not (isinstance(v, dict) and v.get("appearance") == appearance)]
    return obj

TWO_TONE = """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">
  <g fill="#7EA6F4"><circle cx="512" cy="282" r="96"/><circle cx="742" cy="512" r="96"/><circle cx="282" cy="742" r="96"/></g>
  <g fill="#BED2FA" fill-opacity="0.9"><circle cx="282" cy="282" r="74"/><circle cx="512" cy="512" r="74"/><circle cx="742" cy="742" r="74"/></g>
</svg>
"""

variants = {
    "v01-min": {"groups": [{"layers": [dict(SMALL)]}], "supported-platforms": SHARED},
    "v02-solid-fill": {"fill": {"solid": col(LIGHT[0])}, "groups": [{"layers": [dict(SMALL)]}],
                       "supported-platforms": SHARED},
    "v03-gradient-fill": {"fill": grad(LIGHT), "groups": [{"layers": [dict(SMALL)]}],
                          "supported-platforms": SHARED},
    "v04-automatic-gradient": {"fill": {"automatic-gradient": col(LIGHT[0])}, "groups": [{"layers": [dict(SMALL)]}],
                               "supported-platforms": SHARED},
    "v05-fill-specializations": {"fill-specializations": [{"value": grad(LIGHT)},
                                                          {"appearance": "dark", "value": grad(DARK)}],
                                 "groups": [{"layers": [dict(SMALL)]}], "supported-platforms": SHARED},
    "v06-layer-fills-no-group-props": {
        "fill-specializations": full["fill-specializations"],
        "groups": [{"name": g["name"], "layers": g["layers"]} for g in full["groups"]],
        "supported-platforms": SHARED},
    "v07-full": full,
    "v07a-full-no-tinted": drop_appearance(full, "tinted"),
    "v08-extended-srgb": recolour(full, "extended-srgb"),
    "v09-display-p3": recolour(full, "display-p3"),
    "v10-squares-ios": dict(full, **{"supported-platforms": {"squares": ["iOS"]}}),
    "v11-svg-colours": strip_layer_fills(full),
}

for name, doc in variants.items():
    d = os.path.join(out, name, "AppIcon.icon")
    shutil.rmtree(os.path.join(out, name), ignore_errors=True)
    shutil.copytree(os.path.join(src, "Assets"), os.path.join(d, "Assets"))
    if name == "v11-svg-colours":
        with open(os.path.join(d, "Assets", "fg1.svg"), "w") as f:
            f.write(TWO_TONE)
    used = {l["image-name"] for g in doc["groups"] for l in g["layers"]}
    for a in os.listdir(os.path.join(d, "Assets")):
        if a not in used:
            os.remove(os.path.join(d, "Assets", a))
    with open(os.path.join(d, "icon.json"), "w") as f:
        json.dump(doc, f, indent=2)
        f.write("\n")
    print(name)
