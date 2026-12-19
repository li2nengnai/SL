"""Desktop entry. Keep the original user session and private bridge intact."""
import ctypes
import json
from pathlib import Path
from queue import Empty, Queue
import subprocess
import threading
import tkinter as tk
from tkinter import filedialog, messagebox
import webbrowser

from sl_device import SETTINGS, Notice, check_link, latest, prepare, send

INK, MUTED, BG = "#1c292d", "#516467", "#f5f4ef"
ACCENT = "#126457"
FONT = "Microsoft YaHei UI"


def window(settings):
    root = tk.Tk()
    root.title("SL 开发助手")
    root.configure(bg=BG, padx=24, pady=18)
    root.resizable(False, False)
    package = None
    queue = Queue()
    busy = False
    keep = tk.BooleanVar(value=True)
    awake = tk.BooleanVar()
    link = tk.StringVar(value="正在检查 Tailscale 和电脑服务…")
    file = tk.StringVar(value="正在核验本地 IPA…")
    receipt = tk.StringVar(value="手机收到后用原全能签覆盖，保留 Widget。")

    def label(parent, text, size=10, color=INK, bold=False, **extra):
        value = dict(textvariable=text) if isinstance(text, tk.StringVar) else dict(text=text)
        widget = tk.Label(parent, **value, font=(FONT, size, "bold" if bold else "normal"),
                          anchor="w", justify="left", bg=parent["bg"], fg=color, **extra)
        widget.pack(fill="x", pady=3)
        return widget

    def panel(title):
        frame = tk.Frame(root, bg="white", padx=18, pady=12)
        frame.pack(fill="x", pady=(10, 0))
        label(frame, title, 12, bold=True)
        return frame

    def button(parent, title, action, primary=False):
        btn = tk.Button(parent, text=title, command=action, relief="flat", cursor="hand2",
                        bg=ACCENT if primary else "#e9efec", fg="white" if primary else INK,
                        font=(FONT, 10, "bold"), padx=14, pady=6, bd=0)
        btn.pack(side="left", padx=(0, 9))
        return btn

    def run(kind, action):
        nonlocal busy
        if busy:
            return
        busy = True
        for b in controls:
            b.configure(state="disabled")
        if kind == "link":
            link.set("正在检查私网连接…")
        else:
            receipt.set("正在核验原包…" if kind == "load" else "正在发送，请保持两端 Tailscale 在线…")

        def worker():
            try:
                queue.put((kind, action(), None))
            except Notice as exc:
                queue.put((kind, None, str(exc)))
            except (subprocess.TimeoutExpired, subprocess.CalledProcessError):
                queue.put((kind, None, "操作未确认完成。请检查两端 Tailscale，再重试。"))
            except Exception:
                queue.put((kind, None, "请检查 ZIP 或 IPA 和同名 .sha256，确认来自 SL 私有构建。"
                           if kind == "load" else "未能连接，请检查电脑的 Tailscale 和 SL 登录服务。"))
        threading.Thread(target=worker, daemon=True).start()

    def poll():
        nonlocal busy, package
        try:
            kind, result, error = queue.get_nowait()
        except Empty:
            root.after(150, poll)
            return
        busy = False
        if kind == "load":
            package = result
            file.set(f"SL  ·  Build {result[1]}    /    SHA-256  {result[2][:12]}…" if result else "未选中可用的包")
            receipt.set(error or "已核对摘要、主程序和 Widget。只发送到原 iPhone。")
        elif kind == "link":
            link.set(error or result)
        else:
            receipt.set(error or result)
        for b in controls:
            b.configure(state="normal")
        if not package:
            transfer.configure(state="disabled")
        if kind == "load":
            run("link", lambda: check_link(settings))
        root.after(150, poll)

    def pick():
        name = filedialog.askopenfilename(initialdir=Path.home() / "Downloads",
                        title="选择私有构建 ZIP，或附带 .sha256 的 IPA",
                        filetypes=[("SL 私有构建", "*.zip *.ipa")])
        if name:
            run("load", lambda: prepare(Path(name), settings))

    def deliver():
        if messagebox.askyesno("发到本人的 iPhone", f"用 Taildrop 发送 Build {package[1]}？\n不会自动安装或卸载应用。"):
            run("send", lambda: send(package, settings))

    def maintain():
        if keep.get() and not busy:
            run("link", lambda: check_link(settings))
        root.after(30000, maintain)

    def prevent_sleep():
        if not ctypes.windll.kernel32.SetThreadExecutionState(0x80000001 if awake.get() else 0x80000000):
            awake.set(False)
            messagebox.showwarning("保持唤醒", "Windows 未接受请求，请确认电脑电源状态。")

    def close():
        awake.set(False)
        prevent_sleep()
        root.destroy()

    label(root, "SL  开发助手", 18, bold=True)
    label(root, "同一 Wi-Fi 或外出时，两端都保持 Tailscale 在线。", color=MUTED)
    top = panel("电脑更新")
    label(top, link, 10, ACCENT, height=2, wraplength=440)
    row = tk.Frame(top, bg="white")
    row.pack(fill="x", pady=6)
    controls = [button(row, "检查连接", lambda: run("link", lambda: check_link(settings))),
                button(row, "恢复连接", lambda: run("link", lambda: check_link(settings, recover=True)))]
    for title, flag, action in [("窗口打开时，每 30 秒检查一次私网", keep, None),
                                ("临时阻止电脑自动睡眠，关闭窗口即恢复", awake, prevent_sleep)]:
        tk.Checkbutton(top, text=title, variable=flag, command=action, font=(FONT, 10), fg=MUTED,
                       bg="white", activebackground="white", anchor="w").pack(fill="x")
    bottom = panel("发送安装包")
    label(bottom, file, 11, ACCENT, True)
    label(bottom, receipt, 10, MUTED, height=2, wraplength=440)
    row = tk.Frame(bottom, bg="white")
    row.pack(fill="x", pady=6)
    button(row, "私有构建", lambda: webbrowser.open("https://github.com/li2nengnai/SL/actions"))
    controls.append(button(row, "选择 ZIP / IPA", pick))
    transfer = button(row, "发到 iPhone", deliver, True)
    controls.append(transfer)
    label(root, "电脑更新只同步内容。换 App 版本需用原签名覆盖安装。", 9, MUTED)
    root.protocol("WM_DELETE_WINDOW", close)
    root.after(150, poll)
    root.after(30000, maintain)
    run("load", lambda: prepare(latest(settings), settings))
    return root


if __name__ == "__main__":
    ctypes.windll.shcore.SetProcessDpiAwareness(1)
    window(json.loads(SETTINGS.read_text("utf-8"))).mainloop()
