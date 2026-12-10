#!/usr/bin/env python3
"""Installs Telltale's duotone icons from Nucleo, for builds made with a Nucleo licence.

Usage: NUCLEO_LICENSE_KEY=… python3 -I scripts/nucleo-icons.py

The icons are licensed to the person or team that holds the key; they are never committed. This script
installs `nucleo-ui-fill-duo-18` into a temporary folder, runs Nucleo's own licence check, takes only the
icons named in Telltale/Views/NucleoGlyph.swift, splits each into its two layers and writes them to
Telltale/Resources/Nucleo.xcassets (ignored by git). Without a key it writes nothing and exits 0:
the app then uses SF Symbols.
"""
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
PACKAGE = "nucleo-ui-fill-duo-18@1.5.1"
CATALOG = ROOT / "Telltale/Resources/Nucleo.xcassets"
LIMIT = 100  # Nucleo's limit for public projects; kept even though the files are not committed.

ELEMENT = re.compile(r'React\.createElement\("(path|circle|rect|ellipse|polygon|polyline|line)",\s*\{(.*?)\}\)', re.S)
PROP = re.compile(r'("?[\w-]+"?)\s*:\s*("([^"]*)"|[\w.]+)')
ATTRIBUTES = {
    "strokeWidth": "stroke-width", "strokeLinecap": "stroke-linecap", "strokeLinejoin": "stroke-linejoin",
    "fillRule": "fill-rule", "clipRule": "clip-rule", "strokeMiterlimit": "stroke-miterlimit",
}


def wanted_names() -> list[str]:
    source = (ROOT / "Telltale/Views/NucleoGlyph.swift").read_text()
    table = source.split("static let names", 1)[1].split("]\n", 1)[0]
    return sorted(set(re.findall(r':\s*"(\w+)"', table)))


def element_svg(tag: str, props: str) -> tuple[str, bool]:
    attributes, second = [], False
    for key, raw, quoted in PROP.findall(props):
        key = key.strip('"')
        value = quoted if raw.startswith('"') else ("1.5" if raw == "strokeWidth" else raw)
        if key == "data-color":
            second = value == "color-2"
            continue
        if key in ("opacity", "fillOpacity", "strokeOpacity"):
            continue  # the layer gets its own colour instead
        value = "#000000" if value == "currentColor" else value
        attributes.append(f'{ATTRIBUTES.get(key, key)}="{value}"')
    return f"<{tag} {' '.join(attributes)}/>", second


def write_image(name: str, elements: list[str]) -> None:
    folder = CATALOG / f"{name}.imageset"
    folder.mkdir()
    svg = ('<svg xmlns="http://www.w3.org/2000/svg" width="18" height="18" viewBox="0 0 18 18">'
           + "".join(elements) + "</svg>")
    (folder / f"{name}.svg").write_text(svg)
    (folder / "Contents.json").write_text(json.dumps({
        "images": [{"filename": f"{name}.svg", "idiom": "universal"}],
        "info": {"author": "xcode", "version": 1},
        "properties": {"preserves-vector-representation": True, "template-rendering-intent": "template"},
    }, indent=2) + "\n")


def main() -> int:
    key = os.environ.get("NUCLEO_LICENSE_KEY")
    if not key:
        print("NUCLEO_LICENSE_KEY is not set: building with SF Symbols.")
        return 0
    names = wanted_names()
    if len(names) > LIMIT:
        print(f"{len(names)} Nucleo icons named; the licence allows {LIMIT} in a public project.")
        return 1

    with tempfile.TemporaryDirectory() as work:
        (pathlib.Path(work) / "package.json").write_text('{"name": "nucleo-fetch", "private": true}')
        # Scripts off for the install; Nucleo's licence check is run on its own right after.
        subprocess.run(["npm", "install", "--no-audit", "--no-fund", "--no-package-lock", "--ignore-scripts", PACKAGE],
                       cwd=work, check=True, timeout=300, stdout=subprocess.DEVNULL)
        package = pathlib.Path(work) / "node_modules/nucleo-ui-fill-duo-18"
        check = subprocess.run(["node", "account-check.js"], cwd=package, timeout=60, capture_output=True, text=True)
        if check.returncode != 0:
            print("Nucleo could not verify the licence key.")
            return 1

        if CATALOG.exists():
            shutil.rmtree(CATALOG)
        CATALOG.mkdir(parents=True)
        (CATALOG / "Contents.json").write_text(json.dumps({"info": {"author": "xcode", "version": 1}}, indent=2) + "\n")
        missing = []
        for name in names:
            component = package / f"dist/components/Icon{name}FillDuo18.js"
            if not component.exists():
                missing.append(name)
                continue
            main_layer, second_layer = [], []
            for tag, props in ELEMENT.findall(component.read_text()):
                svg, second = element_svg(tag, props)
                (second_layer if second else main_layer).append(svg)
            write_image(f"nucleo-{name}-1", main_layer)
            if second_layer:
                write_image(f"nucleo-{name}-2", second_layer)
    if missing:
        print("Not in the package: " + ", ".join(missing))
        return 1
    print(f"{len(names)} Nucleo icons installed in {CATALOG.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
