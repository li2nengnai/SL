"""Foreground-only SL window picker host. Requires existing private viewing credentials."""
import argparse
import asyncio
import ctypes
import json
from pathlib import Path
import socket
import ssl

from aiohttp import web
from cryptography import x509
from cryptography.hazmat.primitives.serialization import Encoding
import psutil

from sl_device import command, phone_address
from sl_private_remote_view import ApprovedPhone, Binding, PORT, public_pair
from sl_window_picker import WindowViewer, available_windows


def choose_locally():
    choices = available_windows()
    if not choices:
        raise SystemExit("未找到可共享的窗口。")
    for n, window in enumerate(choices, 1):
        info = window.describe()
        if info:
            print(f"{n:3}  {info['app']}  {info['title']}")
    answer = input("仅向原 iPhone 共享所选窗口（只读）。输入窗口序号，空格分隔，直接回车取消：")
    ids = list(dict.fromkeys(answer.split()))
    if not 1 <= len(ids) <= 64 or not all(x.isdecimal() and 1 <= int(x) <= len(choices) for x in ids):
        raise SystemExit("没有开启共享。")
    return [choices[int(x) - 1] for x in ids]


def main():
    parser = argparse.ArgumentParser(description="SL 单窗口查看候选。只读取现有设置和独立远程证书。")
    for field in ("settings", "root", "chain", "key"):
        parser.add_argument("--" + field, type=Path, required=True)
    args = parser.parse_args()
    settings = json.loads(args.settings.read_text("utf-8"))
    ts = settings["tailscale"]
    state = json.loads(command(ts, "status", "--json"))
    phone = phone_address(state, settings["phone"])
    local = next(ip for ip in state["Self"]["TailscaleIPs"] if ip.startswith("100."))
    approval = ApprovedPhone(settings["phone"], state["Self"]["UserID"])
    binding = Binding(local, PORT, phone, "local-window-selection")
    root = x509.load_pem_x509_certificate(args.root.read_bytes())
    leaf = x509.load_pem_x509_certificate(args.chain.read_bytes())
    public_pair(local, root.public_bytes(Encoding.DER), leaf.public_bytes(Encoding.DER))
    tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    tls.minimum_version = ssl.TLSVersion.TLSv1_2
    tls.load_cert_chain(args.chain, args.key)

    def evidence():
        status = json.loads(command(ts, "status", "--json", timeout=2))
        who = json.loads(command(ts, "whois", "--json", phone, timeout=2))
        adapter = next((a.address for a in psutil.net_if_addrs().get("Tailscale", [])
                        if a.family == socket.AF_INET and a.address == local), None)
        return status, who, adapter

    async def verify():
        return await asyncio.to_thread(evidence)

    if not approval.recognizes(binding, *evidence()):
        raise SystemExit("请检查原 iPhone 和电脑的私网连接。")
    ctypes.windll.user32.SetProcessDPIAware()
    windows = choose_locally()
    if input("点选可能还原最小化窗口。输入 SL 开始，只在此窗口运行期间有效：").strip() != "SL":
        raise SystemExit("已取消。")

    def selected(source):
        # Stop on lock or a secure desktop, even if the process remains running.
        desktop = ctypes.windll.user32.OpenInputDesktop
        desktop.restype = ctypes.c_void_p
        handle = desktop(0, False, 0x0100)
        if not handle:
            return False
        ctypes.windll.user32.CloseDesktop(ctypes.c_void_p(handle))
        return source == binding.source_id and any(w.describe() for w in windows)

    viewer = WindowViewer(binding, verify, selected, windows, approved_phone=approval)
    viewer.open_for_viewing()
    print("仅限所选窗口。按 Ctrl+C 或关闭此终端停止。")
    try:
        web.run_app(viewer.app(), host=local, port=PORT, ssl_context=tls,
                    print=None, access_log=None, shutdown_timeout=1)
    finally:
        viewer.stop()


if __name__ == "__main__":
    main()
