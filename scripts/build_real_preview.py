#!/usr/bin/env python3
"""SL 模式 A：把 CI 模拟器真实截图打包为单文件 SL-Real-Preview.html。

用法：
  python scripts/build_real_preview.py --screens build/checks \
      --attachments build/preview-capture --output build/real-preview/SL-Real-Preview.html \
      --revision ab12cd3 --strict
  # 本地没有真截图时，用占位/空目录也能跑通，并打印缺图报错清单（HTML 里显示缺图占位，不伪造）：
  python scripts/build_real_preview.py --screens build/empty-placeholder --output out/SL-Real-Preview.html
  # 桌面兜底：无真截图时生成模式 B 自包含素材版并在页面标注（嵌入仓库真实 Cloud/Still/底图/25 张 PNG）：
  python scripts/build_real_preview.py --materials-fallback \
      --output C:\\Users\\Administrator\\Desktop\\SL-Real-Preview.html

输入支持：
  - build/checks 经典文件名：home.png、night.png、panel-options-light.png、panel-library-dark.png 等
  - 任意目录/导出附件中的 preview-<page>-<light|dark>-<portrait|landscape>.png
    （可递归扫描 xcresulttool export attachments 导出的 manifest.json）
"""
import argparse
import base64
import json
import mimetypes
import re
import sys
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
HERE = ROOT / "tools" / "sl_previewer"
REAL_TEMPLATE = HERE / "real.html"
MATERIAL_TEMPLATE = HERE / "index.html"
SPRITE_DIR = ROOT / "studio_handoff" / "assets" / "sprites"

KEY_RE = re.compile(r"preview-((?:home|options(?:-scroll[123])?|library|studio|spaces|recent))-(light|dark)-(portrait|landscape)")
PLAIN_KEY_RE = re.compile(r"(?:^|[-_])((?:home|options(?:-scroll[123])?|library|studio|spaces|recent))-(light|dark)-(portrait|landscape)")
IMAGE_SUFFIXES = {".png", ".jpg", ".jpeg"}

LEGACY = {
    "home.png": "home-light-portrait",
    "cloud.png": "home-light-portrait",
    "night.png": "home-dark-portrait",
    "panel-options-light.png": "options-light-portrait",
    "panel-options-dark.png": "options-dark-portrait",
    "panel-library-light.png": "library-light-portrait",
    "panel-library-dark.png": "library-dark-portrait",
    "panel-spaces-dark.png": "spaces-dark-portrait",
}

REQUIRED_KEYS = [
    "home-light-portrait", "home-dark-portrait",
    "options-light-portrait", "options-dark-portrait",
    "library-light-portrait", "library-dark-portrait",
    "studio-light-portrait", "studio-dark-portrait",
    "studio-light-landscape", "studio-dark-landscape",
]
OPTIONAL_KEYS = [
    "options-scroll1-light-portrait", "options-scroll1-dark-portrait",
    "options-scroll2-light-portrait", "options-scroll2-dark-portrait",
    "options-scroll3-light-portrait", "options-scroll3-dark-portrait",
    "spaces-light-portrait", "spaces-dark-portrait",
]

# 预览器内建只读热区（归一化坐标，仅用于预览跳转，不改变 App 入口）；可用导出的 hotspots JSON 覆盖。
HOTSPOTS = {
    ("home", "portrait"): [
        {"page": "options", "label": "空间设置", "x": 0.83, "y": 0.035, "w": 0.15, "h": 0.075},
        {"page": "library", "label": "资料库", "x": 0.80, "y": 0.885, "w": 0.19, "h": 0.105},
        {"page": "studio", "label": "SL 工作室", "x": 0.25, "y": 0.83, "w": 0.5, "h": 0.09},
        {"page": "spaces", "label": "空间列表", "x": 0.05, "y": 0.035, "w": 0.22, "h": 0.075},
    ],
    ("options", "portrait"): [{"page": "home", "label": "完成关闭", "x": 0.78, "y": 0.19, "w": 0.20, "h": 0.08}],
    ("options-scroll1", "portrait"): [{"page": "home", "label": "完成关闭", "x": 0.78, "y": 0.19, "w": 0.20, "h": 0.08}],
    ("options-scroll2", "portrait"): [{"page": "home", "label": "完成关闭", "x": 0.78, "y": 0.19, "w": 0.20, "h": 0.08}],
    ("options-scroll3", "portrait"): [{"page": "home", "label": "完成关闭", "x": 0.78, "y": 0.19, "w": 0.20, "h": 0.08}],
    ("library", "portrait"): [{"page": "home", "label": "完成关闭", "x": 0.78, "y": 0.19, "w": 0.20, "h": 0.08}],
    ("spaces", "portrait"): [{"page": "home", "label": "日常（当前）", "x": 0.08, "y": 0.50, "w": 0.84, "h": 0.12}],
    ("studio", "portrait"): [
        {"page": "home", "label": "返回", "x": 0.02, "y": 0.04, "w": 0.18, "h": 0.08},
        {"page": "remote", "label": "连接电脑", "x": 0.66, "y": 0.04, "w": 0.32, "h": 0.08},
    ],
    ("studio", "landscape"): [
        {"page": "home", "label": "返回", "x": 0.02, "y": 0.06, "w": 0.10, "h": 0.16},
        {"page": "remote", "label": "连接电脑", "x": 0.78, "y": 0.06, "w": 0.20, "h": 0.16},
    ],
}

SPRITE_POSES = {
    "muse": ["idle", "messy", "walk_l", "walk_r", "work"],
    "codex": ["idle", "messy", "walk_l", "walk_r", "work"],
    "dsh": ["idle", "messy", "walk_l", "walk_r", "work"],
    "doubao": ["idle", "messy", "nap", "walk_l", "walk_r"],
    "antigravity": ["idle", "messy", "walk_l", "walk_r", "work"],
}


def data_url(path: Path) -> str:
    mime = mimetypes.guess_type(path.name)[0] or "application/octet-stream"
    if path.suffix.lower() == ".mp4":
        mime = "video/mp4"
    return f"data:{mime};base64," + base64.b64encode(path.read_bytes()).decode("ascii")


def match_key(name: str):
    if not isinstance(name, str):
        return None
    m = KEY_RE.search(name)
    if m:
        return "-".join(m.groups())
    m = PLAIN_KEY_RE.search(name)
    if m:
        return "-".join(m.groups())
    return None


def _walk_manifest(node, base: Path, out: dict, hotspots: dict):
    if isinstance(node, list):
        for item in node:
            _walk_manifest(item, base, out, hotspots)
        return
    if not isinstance(node, dict):
        return
    exported = node.get("exportedFileName")
    names = [node.get("suggestedHumanReadableName"), node.get("name"), node.get("attachmentName"), node.get("title")]
    key = None
    label = ""
    for value in names:
        key = match_key(value)
        if key:
            label = value or ""
            break
    if key and exported:
        candidate = base / exported
        if not candidate.is_file():
            matches = list(base.rglob(Path(exported).name))
            candidate = matches[0] if matches else candidate
        if candidate.is_file():
            if candidate.suffix.lower() in IMAGE_SUFFIXES and key not in out:
                out[key] = candidate
            elif "hotspot" in label.lower():
                try:
                    parsed = json.loads(candidate.read_text(encoding="utf-8-sig"))
                    if isinstance(parsed, dict):
                        parsed = parsed.get("hotspots") or parsed.get("items") or []
                    if isinstance(parsed, list):
                        hotspots[key] = parsed
                except (OSError, ValueError):
                    pass
    for value in node.values():
        if isinstance(value, (list, dict)):
            _walk_manifest(value, base, out, hotspots)


def scan_screens(folder: Path, recursive: bool = True):
    """返回 (key -> image Path, key -> external hotspots list)。"""
    found = {}
    hotspots = {}
    if folder is None or not folder.exists():
        return found, hotspots
    if folder.is_file():
        files = [folder]
    else:
        files = list(folder.rglob("*")) if recursive else list(folder.glob("*"))
    # 1) 经典文件名 / 直接带 key 的文件
    files = [p for p in files if p.is_file()]
    for path in sorted(files):
        if path.name == "manifest.json" or path.suffix.lower() not in IMAGE_SUFFIXES:
            continue
        key = match_key(path.name)
        if key is None and path.name in LEGACY:
            key = LEGACY[path.name]
        if key and key not in found:
            found[key] = path
    # 2) xcresulttool export attachments 的 manifest.json
    manifests = [p for p in files if p.name == "manifest.json"]
    for manifest in sorted(manifests, key=lambda p: len(p.parts), reverse=True):
        try:
            payload = json.loads(manifest.read_text(encoding="utf-8-sig"))
        except (OSError, ValueError):
            continue
        _walk_manifest(payload, manifest.parent, found, hotspots)
    # 3) 经典文件名兜底（按目录名匹配）
    if folder.is_dir():
        for legacy_name, key in LEGACY.items():
            if key not in found:
                for path in folder.rglob(legacy_name):
                    if path.is_file():
                        found[key] = path
                        break
    return found, hotspots


def expected_hint(key: str) -> str:
    legacy = [name for name, value in LEGACY.items() if value == key]
    hint = f"preview-{key}.png"
    if legacy:
        hint += "（或 " + " / ".join(sorted(set(legacy))) + "）"
    return hint


def add_screens(screens: dict, found: dict, ext_hotspots: dict, include_optional: bool):
    keys = list(REQUIRED_KEYS) + (list(OPTIONAL_KEYS) if include_optional else [])
    for key in keys:
        page, theme, orientation = key.rsplit("-", 2)
        entry = {"key": key, "page": page, "theme": theme, "orientation": orientation}
        path = found.get(key)
        if path and path.is_file():
            entry["image"] = data_url(path)
            entry["source"] = path.name
        else:
            entry["image"] = None
            entry["missing"] = True
            entry["expected"] = expected_hint(key)
        hotspots = ext_hotspots.get(key)
        if not hotspots:
            hotspots = HOTSPOTS.get((page, orientation), [])
        entry["hotspots"] = hotspots
        screens[key] = entry


def build_real(screens_dir: Path, attachment_dirs: list, before_dir, output: Path, revision: str, strict: bool) -> int:
    found, ext_hotspots = scan_screens(screens_dir, recursive=True)
    for folder in attachment_dirs or []:
        f2, h2 = scan_screens(folder, recursive=True)
        for key, path in f2.items():
            found.setdefault(key, path)
        for key, value in h2.items():
            ext_hotspots.setdefault(key, value)
    if not screens_dir.exists():
        print(f"提示：截图目录不存在或为空：{screens_dir}（按占位目录处理）", file=sys.stderr)

    missing_required = [key for key in REQUIRED_KEYS if key not in found]
    missing_optional = [key for key in OPTIONAL_KEYS if key not in found]

    screens = {}
    add_screens(screens, found, ext_hotspots, include_optional=True)
    for key, entry in screens.items():
        if not entry.get("image"):
            entry["image"] = None

    before = {}
    if before_dir:
        bfound, bhot = scan_screens(Path(before_dir), recursive=True)
        if bfound:
            add_screens(before, bfound, bhot, include_optional=True)
        else:
            print(f"提示：改前基线目录无可用截图：{before_dir}", file=sys.stderr)

    payload = {
        "screens": screens,
        "before": before,
        "revision": revision,
        "generatedAt": datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
        "missing": missing_required,
        "missingOptional": missing_optional,
        "source": "ci" if screens_dir != Path("") and found else "placeholder",
    }
    template = REAL_TEMPLATE.read_text(encoding="utf-8")
    if "__PREVIEW_DATA__" not in template:
        raise RuntimeError(f"模板缺少 __PREVIEW_DATA__ 占位：{REAL_TEMPLATE}")
    payload_json = json.dumps(payload, ensure_ascii=False).replace("<", "\\u003c")
    html = template.replace("__PREVIEW_DATA__", payload_json, 1)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(html, encoding="utf-8")

    total_required = len(REQUIRED_KEYS)
    got_required = total_required - len(missing_required)
    got_optional = len(OPTIONAL_KEYS) - len(missing_optional)
    print(f"模式 A 打包：{output}（{output.stat().st_size:,} bytes）")
    print(f"  截图来源：{screens_dir}" + ("" if not attachment_dirs else f" + 附件目录 {', '.join(str(x) for x in attachment_dirs)}"))
    print(f"  必选截图：{got_required}/{total_required}，可选截图：{got_optional}/{len(OPTIONAL_KEYS)}")
    if missing_required:
        print(f"缺图报错清单（必选 {len(missing_required)} 张，已用占位卡片标注，未伪造）：", file=sys.stderr)
        for key in missing_required:
            print(f"  - {key}  期望 {expected_hint(key)}", file=sys.stderr)
    if missing_optional:
        print(f"缺图提示（可选 {len(missing_optional)} 张）：", file=sys.stderr)
        for key in missing_optional:
            print(f"  - {key}  期望 {expected_hint(key)}", file=sys.stderr)
    if not missing_required and not missing_optional:
        print("  全部截图齐全。")
    if before:
        print(f"  改前基线：{len([v for v in before.values() if v.get('image')])} 张")
    if strict and missing_required:
        print("严格模式：存在必选缺图，退出码 1。", file=sys.stderr)
        return 1
    return 0


def build_materials(output: Path, revision: str, label: str) -> int:
    template = MATERIAL_TEMPLATE.read_text(encoding="utf-8")
    token = "/*__SL_EMBED__*/"
    if token not in template:
        raise RuntimeError(f"素材模板缺少 {token} 占位：{MATERIAL_TEMPLATE}")
    embed = {
        "/Media/Cloud.mp4": ROOT / "Media" / "Cloud.mp4",
        "/Media/Still.jpg": ROOT / "Media" / "Still.jpg",
        "/studio_handoff/assets/studio_bg.png": ROOT / "studio_handoff" / "assets" / "studio_bg.png",
    }
    missing = []
    for url, path in list(embed.items()):
        if not path.is_file():
            missing.append(f"{url} -> {path}")
    for agent, poses in SPRITE_POSES.items():
        for pose in poses:
            path = SPRITE_DIR / f"{agent}_{pose}.png"
            url = f"/studio_handoff/assets/sprites/{agent}_{pose}.png"
            if path.is_file():
                embed[url] = path
            else:
                missing.append(f"{url} -> {path}")
    encoded = {url: data_url(Path(path)) for url, path in embed.items() if Path(path).is_file()}
    banner = label or "本地无 CI 原生截图 · 模式 B 真实素材单文件版（非原生渲染，按 393×852 pt 1:1）"
    if revision and revision != "local":
        banner += f" · 源提交 {revision}"
    js = (
        "window.SL_EMBED = " + json.dumps(encoded, ensure_ascii=False).replace("<", "\\u003c") + ";\n"
        + "window.SL_BANNER = " + json.dumps(banner, ensure_ascii=False).replace("<", "\\u003c") + ";\n"
    )
    html = template.replace(token, js, 1)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(html, encoding="utf-8")
    print(f"模式 B 自包含素材版：{output}（{output.stat().st_size:,} bytes）")
    print(f"  已嵌入真实素材 {len(encoded)} 个（Cloud.mp4 / Still.jpg / studio_bg.png / 5 套小动物 PNG）")
    if missing:
        print(f"  缺少素材 {len(missing)} 个（页面已显示缺图回退，不伪造）：", file=sys.stderr)
        for item in missing:
            print("  - " + item, file=sys.stderr)
        return 1
    print("  素材齐全，桌面双击即可离线打开；页面已标注“模式 B 素材版”。")
    return 0


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--screens", type=Path, default=ROOT / "build" / "checks", help="CI 截图目录（默认 build/checks）")
    parser.add_argument("--attachments", type=Path, action="append", default=[], help="xcresulttool 导出的附件目录，可多次指定")
    parser.add_argument("--before", type=Path, help="改前基线截图目录（可选，用于对比滑块）")
    parser.add_argument("--output", type=Path, default=Path("SL-Real-Preview.html"), help="输出单文件 HTML 路径")
    parser.add_argument("--revision", default="local", help="提交号/标识，写入页面")
    parser.add_argument("--strict", action="store_true", help="必选截图缺失时退出码 1（仍会写出带占位的 HTML）")
    parser.add_argument("--materials-fallback", action="store_true", help="生成模式 B 真实素材自包含单文件（嵌入全部真实素材并在页面标注）")
    parser.add_argument("--materials-label", default="", help="模式 B 自包含页面的标注文案")
    args = parser.parse_args(argv)
    if args.materials_fallback:
        return build_materials(args.output, args.revision, args.materials_label)
    return build_real(args.screens, args.attachments, args.before, args.output, args.revision, args.strict)


if __name__ == "__main__":
    raise SystemExit(main())
