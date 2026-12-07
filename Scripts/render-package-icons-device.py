#!/usr/bin/env python3
"""Draw a package icon on the device, where Chrome is not.

`Scripts/render-package-icons.py` is the real thing: it writes the SVG sources
in `Documents/Icon/Packages/` and renders each one to a 512 px PNG in
`Documents/Site/icons/` with Chrome, which exists on a Mac and not on an
iPhone. This script draws the same icons with the ImageMagick the bootstrap
has, so a mark added there can still be rendered here.

The marks are not written twice: they are read from `MARKS` in
`render-package-icons.py`, and only the plate, the braces and the two green
gradients are written again, in MVG. The geometry is the same, scaled from
1024 to 512; the shadow under the mark and under the plate is the one thing
this leaves out.

    python3 Scripts/render-package-icons-device.py <name>…

<name> is a mark's key, e.g. wiki.qaq.apelin.agent-tools.images, or `--missing`
for every mark whose PNG is not in Documents/Site/icons yet. Run the Chrome
script again on a Mac when one is at hand, so both agree.
"""

import importlib.util
import pathlib
import re
import subprocess
import sys
import xml.etree.ElementTree as ElementTree

ROOT = pathlib.Path(__file__).resolve().parent.parent
ICONS = ROOT / "Documents/Site/icons"
SVG_NS = "http://www.w3.org/2000/svg"
SIDE = 512
SCALE = SIDE / 1024

# The braces, at 512 px: the same two paths as in render-package-icons.py.
BRACES = [
    ("M 163 150 C 136 150 131 165 131 190 L 131 228 C 131 247 124 256 105 256 "
     "C 124 256 131 265 131 284 L 131 322 C 131 347 136 362 163 362"),
    ("M 349 150 C 376 150 381 165 381 190 L 381 228 C 381 247 388 256 407 256 "
     "C 388 256 381 265 381 284 L 381 322 C 381 347 376 362 349 362"),
]


def marks() -> dict:
    spec = importlib.util.spec_from_file_location(
        "render_package_icons", ROOT / "Scripts/render-package-icons.py"
    )
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.MARKS


def scaled(number: str) -> str:
    return f"{round(float(number) * SCALE, 2):g}"


def scaled_path(data: str) -> str:
    return re.sub(r"-?\d+(?:\.\d+)?", lambda match: scaled(match.group()), data)


def elements(mark: str):
    """Every drawing element of a mark, with the paint it carries."""
    tree = ElementTree.fromstring(f'<svg xmlns="{SVG_NS}">{mark}</svg>')

    def walk(node, inherited):
        paint = dict(inherited)
        for name in ("fill", "stroke", "stroke-width", "stroke-linecap", "stroke-linejoin"):
            if name in node.attrib:
                paint[name] = node.attrib[name]
        if node.tag in (f"{{{SVG_NS}}}g", f"{{{SVG_NS}}}svg"):
            for child in node:
                yield from walk(child, paint)
            return
        if "transform" in node.attrib:
            raise SystemExit(f"error: a transform is not drawn here: {node.attrib['transform']}")
        yield node.tag.replace(f"{{{SVG_NS}}}", ""), node.attrib, paint

    yield from walk(tree, {})


def mvgs(mark: str):
    """One MVG draw command per element, painting the mark white."""
    for tag, attributes, paint in elements(mark):
        parts = []
        if paint.get("fill", "black") == "none":
            parts.append("fill none")
        else:
            parts.append("fill white")
        if paint.get("stroke") in (None, "none"):
            parts.append("stroke none")
        else:
            parts.append("stroke white")
            parts.append(f"stroke-width {scaled(paint.get('stroke-width', '1'))}")
            parts.append(f"stroke-linecap {paint.get('stroke-linecap', 'butt')}")
            parts.append(f"stroke-linejoin {paint.get('stroke-linejoin', 'miter')}")
        if tag == "rect":
            x, y = float(attributes["x"]), float(attributes["y"])
            w, h = float(attributes["width"]), float(attributes["height"])
            radius = float(attributes.get("rx", 0))
            if radius:
                parts.append(
                    f"roundrectangle {scaled(str(x))},{scaled(str(y))} "
                    f"{scaled(str(x + w))},{scaled(str(y + h))} "
                    f"{scaled(str(radius))},{scaled(str(radius))}"
                )
            else:
                parts.append(
                    f"rectangle {scaled(str(x))},{scaled(str(y))} "
                    f"{scaled(str(x + w))},{scaled(str(y + h))}"
                )
        elif tag == "circle":
            cx, cy, r = (scaled(attributes[k]) for k in ("cx", "cy", "r"))
            parts.append(f"circle {cx},{cy} {float(cx) + float(r)},{cy}")
        elif tag == "path":
            parts.append(f"path '{scaled_path(attributes['d'])}'")
        else:
            raise SystemExit(f"error: {tag} is not drawn here")
        yield " ".join(parts)


def run(*command):
    subprocess.run([str(part) for part in command], check=True)


def plate(scratch: pathlib.Path) -> pathlib.Path:
    gradient = scratch / "grad.png"
    mask = scratch / "mask.png"
    base = scratch / "base.png"
    run("magick", "-size", f"{SIDE}x{SIDE}", "gradient:#FFFFFF-#E9ECF1", gradient)
    run("magick", "-size", f"{SIDE}x{SIDE}", "xc:none", "-fill", "white",
        "-draw", f"roundrectangle 7,7 {SIDE - 7},{SIDE - 7} 111,111", mask)
    run("magick", gradient, mask, "-alpha", "off", "-compose", "CopyOpacity",
        "-composite", base)
    command = ["magick", base, "-fill", "none", "-stroke", "#D9DDE4", "-strokewidth", "2",
               "-draw", f"roundrectangle 7,7 {SIDE - 7},{SIDE - 7} 111,111",
               "-stroke", "#1F242E", "-strokewidth", str(56 * SCALE)]
    for path in BRACES:
        command += ["-draw", f"stroke-linecap round stroke-linejoin round path '{path}'"]
    run(*command, base)
    return base


def green(scratch: pathlib.Path) -> pathlib.Path:
    """The mark's colour: the leaf's green, lighter at the top."""
    canvas = scratch / "leaf.png"
    band = scratch / "band.png"
    run("magick", "-size", f"{SIDE}x{152}", "gradient:#5BE6A2-#22C474", band)
    run("magick", "-size", f"{SIDE}x{SIDE}", "xc:none", band, "-geometry", "+0+180",
        "-composite", canvas)
    return canvas


def render(name: str, mark: str, scratch: pathlib.Path, base: pathlib.Path,
           leaf: pathlib.Path) -> pathlib.Path:
    mask = scratch / f"{name}.mask.png"
    command = ["magick", "-size", f"{SIDE}x{SIDE}", "xc:none"]
    for draw in mvgs(mark):
        command += ["-draw", draw]
    run(*command, mask)
    filled = scratch / f"{name}.mark.png"
    run("magick", leaf, mask, "-alpha", "off", "-compose", "CopyOpacity", "-composite", filled)
    destination = ICONS / f"{name}.png"
    run("magick", base, filled, "-compose", "over", "-composite", destination)
    return destination


def main(argv) -> int:
    if not argv:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    every = marks()
    if argv == ["--missing"]:
        names = [name for name in every if not (ICONS / f"{name}.png").exists()]
    else:
        names = argv
    ICONS.mkdir(parents=True, exist_ok=True)
    scratch = pathlib.Path("/tmp/apelin-icons-device")
    scratch.mkdir(parents=True, exist_ok=True)
    base = plate(scratch)
    leaf = green(scratch)
    for name in names:
        if name not in every:
            print(f"error: no mark {name} in render-package-icons.py", file=sys.stderr)
            return 2
        print(render(name, every[name], scratch, base, leaf).relative_to(ROOT))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
