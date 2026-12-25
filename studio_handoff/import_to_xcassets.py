#!/usr/bin/env python3
"""
One-click helper to import studio_bg.png + 25 character sprite PNGs
into an Xcode Assets.xcassets/Studio/ folder with valid Contents.json files.

Usage:
    python3 import_to_xcassets.py /path/to/Assets.xcassets
"""
import json
import os
import shutil
import sys


def write_json(path: str, data: dict):
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
        f.write("\n")


def main():
    if len(sys.argv) < 2:
        print("Usage: python3 import_to_xcassets.py /path/to/Assets.xcassets")
        sys.exit(1)

    xcassets_dir = os.path.abspath(sys.argv[1])
    if not os.path.isdir(xcassets_dir):
        print(f"Error: Assets.xcassets not found at {xcassets_dir}")
        sys.exit(1)

    script_dir = os.path.dirname(os.path.abspath(__file__))
    assets_root = os.path.join(script_dir, "assets")
    studio_group = os.path.join(xcassets_dir, "Studio")
    os.makedirs(studio_group, exist_ok=True)
    write_json(
        os.path.join(studio_group, "Contents.json"),
        {"info": {"author": "xcode", "version": 1}, "properties": {"provides-namespace": False}},
    )

    png_files = [os.path.join(assets_root, "studio_bg.png")]
    for agent in ("muse", "antigravity", "dsh", "doubao", "codex"):
        action = "nap" if agent == "doubao" else "work"
        for pose in ("idle", "walk_l", "walk_r", action, "messy"):
            png_files.append(os.path.join(assets_root, "sprites", f"{agent}_{pose}.png"))

    for src in png_files:
        fname = os.path.basename(src)
        stem = os.path.splitext(fname)[0]
        imageset_dir = os.path.join(studio_group, f"{stem}.imageset")
        os.makedirs(imageset_dir, exist_ok=True)
        shutil.copy2(src, os.path.join(imageset_dir, fname))
        write_json(
            os.path.join(imageset_dir, "Contents.json"),
            {
                "images": [{"filename": fname, "idiom": "universal", "scale": "3x"}],
                "info": {"author": "xcode", "version": 1},
            },
        )

    print(f"Imported {len(png_files)} imagesets into {studio_group}")


if __name__ == "__main__":
    main()
