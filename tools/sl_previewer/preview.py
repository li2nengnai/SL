#!/usr/bin/env python3
"""SL 模式 B：纯 Python 标准库启动真实素材预览，绑定 0.0.0.0:8765。

直接加载仓库真实素材：
  Media/Cloud.mp4、Media/Still.jpg
  studio_handoff/assets/studio_bg.png
  studio_handoff/assets/sprites/ 下 5 套共 25 张真实小动物 PNG（禁止 emoji 凑数）
页面按 393×852 pt 1:1 排版，手机浏览器（Tailscale 100.91.5.8:8765）可直接全屏查看。
"""
import argparse
import mimetypes
import os
import re
import socket
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import unquote, urlsplit

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
SPRITE_DIR = ROOT / "studio_handoff" / "assets" / "sprites"

CORE_ASSETS = {
    "/": HERE / "index.html",
    "/index.html": HERE / "index.html",
    "/Media/Cloud.mp4": ROOT / "Media" / "Cloud.mp4",
    "/Media/Still.jpg": ROOT / "Media" / "Still.jpg",
    "/studio_handoff/assets/studio_bg.png": ROOT / "studio_handoff" / "assets" / "studio_bg.png",
}

# 5 套真实小动物 PNG（与盘点清单逐一对应，缺图在启动检查时明确报出，不伪造）
SPRITES = {
    "muse": ["idle", "messy", "walk_l", "walk_r", "work"],
    "codex": ["idle", "messy", "walk_l", "walk_r", "work"],
    "dsh": ["idle", "messy", "walk_l", "walk_r", "work"],
    "doubao": ["idle", "messy", "nap", "walk_l", "walk_r"],
    "antigravity": ["idle", "messy", "walk_l", "walk_r", "work"],
}


def asset_map() -> dict:
    allowed = dict(CORE_ASSETS)
    # 以目录实际 PNG 为准，同时校验预期 25 张清单，避免悄悄漏图。
    if SPRITE_DIR.is_dir():
        for path in sorted(SPRITE_DIR.glob("*.png")):
            allowed["/studio_handoff/assets/sprites/" + path.name] = path
    return allowed


def check_assets(verbose: bool = True) -> list:
    missing = []
    for url, path in CORE_ASSETS.items():
        if url in ("/", "/index.html"):
            continue
        if not path.is_file():
            missing.append(f"{url} -> {path}")
    for agent, poses in SPRITES.items():
        for pose in poses:
            path = SPRITE_DIR / f"{agent}_{pose}.png"
            if not path.is_file():
                missing.append(f"/studio_handoff/assets/sprites/{agent}_{pose}.png -> {path}")
    expected = {f"{a}_{p}.png" for a, poses in SPRITES.items() for p in poses}
    if SPRITE_DIR.is_dir():
        actual = {p.name for p in SPRITE_DIR.glob("*.png")}
        extra = sorted(actual - expected)
    else:
        extra = []
    if verbose:
        if missing:
            print("缺少真实素材（页面会标注缺图，不伪造）：", file=sys.stderr)
            for item in missing:
                print("  - " + item, file=sys.stderr)
        else:
            print(f"真实素材检查通过：Cloud.mp4 + Still.jpg + studio_bg.png + {len(expected)} 张小动物 PNG（5 套）")
        if extra:
            print("提示：目录中另有未列入盘点的 PNG：" + "、".join(extra), file=sys.stderr)
    return missing


def detect_urls(port: int) -> list:
    urls = [f"http://127.0.0.1:{port}/"]
    ips = set()
    try:
        for info in socket.getaddrinfo(socket.gethostname(), None, socket.AF_INET):
            ip = info[4][0]
            if not ip.startswith("127."):
                ips.add(ip)
    except OSError:
        pass
    for probe in ("100.100.100.100", "8.8.8.8"):
        try:
            s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
            try:
                s.connect((probe, 80))
                ip = s.getsockname()[0]
                if not ip.startswith("127."):
                    ips.add(ip)
            finally:
                s.close()
        except OSError:
            pass
    for ip in sorted(ips):
        urls.append(f"http://{ip}:{port}/")
    return urls


class PreviewHandler(BaseHTTPRequestHandler):
    server_version = "SLPreview/1.0"

    def log_message(self, fmt, *args):
        sys.stderr.write("[sl-preview] " + (fmt % args) + "\n")

    def _resolve(self):
        path = unquote(urlsplit(self.path).path)
        allowed = asset_map()
        return path, allowed.get(path)

    def _send(self, include_body: bool):
        path, file_path = self._resolve()
        if file_path is None or not file_path.is_file():
            self.send_error(404, "Not Found")
            return
        data = file_path.read_bytes()
        total = len(data)
        ctype = mimetypes.guess_type(file_path.name)[0] or "application/octet-stream"
        if file_path.suffix.lower() == ".mp4":
            ctype = "video/mp4"
        elif file_path.suffix.lower() == ".html":
            ctype = "text/html; charset=utf-8"
        start, end = 0, total - 1
        status = 200
        range_header = self.headers.get("Range")
        if range_header and total > 0:
            match = re.fullmatch(r"bytes=(\d*)-(\d*)", range_header.strip())
            if match:
                a, b = match.group(1), match.group(2)
                if a == "" and b != "":
                    start = max(0, total - int(b))
                elif a != "":
                    start = int(a)
                    end = int(b) if b else total - 1
                if 0 <= start <= end < total:
                    status = 206
                else:
                    self.send_response(416)
                    self.send_header("Content-Range", f"bytes */{total}")
                    self.end_headers()
                    return
        payload = data[start:end + 1]
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(payload)))
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Cache-Control", "no-store" if path == "/" else "public, max-age=60")
        if status == 206:
            self.send_header("Content-Range", f"bytes {start}-{end}/{total}")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.end_headers()
        if include_body:
            self.wfile.write(payload)

    def do_GET(self):
        self._send(True)

    def do_HEAD(self):
        self._send(False)


def make_server(host: str, port: int) -> ThreadingHTTPServer:
    server = ThreadingHTTPServer((host, port), PreviewHandler)
    server.daemon_threads = True
    return server


def serve(host: str, port: int) -> int:
    missing = check_assets()
    if missing:
        print("警告：上述素材缺失，相关位置会显示缺图占位。", file=sys.stderr)
    try:
        server = make_server(host, port)
    except OSError as exc:
        print(f"无法监听 {host}:{port}：{exc}", file=sys.stderr)
        return 1
    print(f"SL 模式 B 真实素材预览已启动，监听 {host}:{port}（Ctrl+C 停止）", flush=True)
    print("  本机： " + f"http://127.0.0.1:{port}/", flush=True)
    for url in detect_urls(port)[1:]:
        print("  手机： " + url, flush=True)
    print("  提示：手机浏览器访问 http://100.91.5.8:8765/ 即可（Tailscale 在线时），页面按 393×852 pt 1:1。", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\n已停止。", flush=True)
    finally:
        server.server_close()
    return 0


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--host", default=os.environ.get("SL_PREVIEW_HOST", "0.0.0.0"), help="监听地址（默认 0.0.0.0）")
    parser.add_argument("--port", type=int, default=int(os.environ.get("SL_PREVIEW_PORT", "8765")), help="监听端口（默认 8765）")
    parser.add_argument("--check", action="store_true", help="只检查真实素材是否齐全，不启动服务")
    args = parser.parse_args(argv)
    if args.check:
        return 1 if check_assets() else 0
    return serve(args.host, args.port)


if __name__ == "__main__":
    raise SystemExit(main())
