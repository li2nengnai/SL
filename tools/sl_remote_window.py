"""Visible, session-only sharing. Closing this window revokes access."""
import asyncio
import ctypes
import json
import subprocess
import tkinter as tk

import qrcode
from aiohttp import web
from PIL import ImageTk

from sl_device import SETTINGS, Notice
from sl_device_window import ACCENT, BG, FONT, INK, MUTED
from sl_remote import Desktop, PORT, Remote, network


async def window():
    root = tk.Tk()
    root.title("SL 远程电脑")
    root.configure(bg=BG, padx=24, pady=18)
    root.resizable(False, False)
    root.option_add("*Font", "{"+FONT+"} 10")
    enabled = tk.BooleanVar()
    closed = False
    requested = False
    remote = runner = None

    def toggle():
        nonlocal requested
        requested = not requested

    def close():
        nonlocal closed
        closed = True

    def permission():
        remote.control = enabled.get()

    async def stop():
        nonlocal remote, runner
        if remote:
            remote.active = remote.control = False
            if remote.socket:
                await remote.socket.close()
        if runner:
            await runner.cleanup()
        remote = runner = None

    tk.Label(root, text="SL  远程电脑", font=(FONT, 18, "bold"), bg=BG, fg=INK).pack(anchor="w")
    tk.Label(root, text="仅向原 iPhone 共享主屏幕。关闭此窗口即停止。", bg=BG, fg=MUTED).pack(pady=8)
    panel = tk.Frame(root, bg="white", padx=16, pady=14)
    panel.pack(fill="x")
    status = tk.Label(panel, bg="white", fg=ACCENT, font=(FONT, 11, "bold"), wraplength=380)
    status.pack()
    code = tk.Label(panel, bg="white")
    code.pack(pady=6)
    address = tk.Label(panel, bg="white", fg=INK)
    address.pack()
    allow = tk.Checkbutton(root, text="允许这台 iPhone 操控鼠标和键盘", variable=enabled,
                           command=permission, bg=BG, fg=INK, activebackground=BG)
    allow.pack(pady=12, anchor="w")
    btn = tk.Button(root, command=toggle, relief="flat", fg="white", cursor="hand2", pady=8)
    btn.pack(fill="x")
    root.protocol("WM_DELETE_WINDOW", close)

    def reset(message):
        status.configure(text=message)
        address.configure(text="两端打开 Tailscale，开启后用手机相机扫码。")
        code.configure(image="")
        enabled.set(False)
        allow.configure(state="disabled")
        btn.configure(text="开启共享", bg=ACCENT)

    reset("未共享")
    try:
        while not closed:
            root.update()
            if closed:
                break
            if requested and not remote:
                status.configure(text="正在核对原 iPhone…")
                root.update_idletasks()
                try:
                    settings = json.loads(SETTINGS.read_text("utf-8"))
                    local, peer, _ = await asyncio.to_thread(network, settings)
                    desktop = Desktop()
                    remote = Remote(local, peer, lambda: network(settings),
                                    desktop.capture, desktop.apply, desktop.cursor)
                    del desktop
                    runner = web.AppRunner(remote.app(), access_log=None, shutdown_timeout=1)
                    await runner.setup()
                    await web.TCPSite(runner, local, PORT).start()
                except (OSError, ValueError, KeyError, Notice, subprocess.SubprocessError) as error:
                    await stop()
                    requested = False
                    reset(str(error) if isinstance(error, Notice) else "启动失败，请检查私网、助手配置或重复窗口。")
                    continue
                url = "http://"+remote.host+"/"
                qr = ImageTk.PhotoImage(qrcode.make(url, box_size=6, border=4).get_image())
                code.configure(image=qr)
                address.configure(text=url)
                allow.configure(state="normal")
                btn.configure(text="停止共享", bg="#a23b30")
            if remote and not requested:
                await stop()
                reset("已停止共享")
            if remote:
                state = "允许操控" if remote.control else "仅查看"
                link = "iPhone 已连接  ·  "+remote.route if remote.socket else "等待原 iPhone 扫码"
                message = link+"  ·  "+state
                if status["text"] != message:
                    status.configure(text=message)
            await asyncio.sleep(.04)
    finally:
        await stop()
        root.destroy()


if __name__ == "__main__":
    ctypes.windll.shcore.SetProcessDpiAwareness(1)
    asyncio.run(window())
