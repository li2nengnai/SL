"""Foreground-only Windows desktop sharing to the SL iPhone over Tailscale."""
import asyncio
from collections import deque
import ctypes
import hashlib
import json
from pathlib import Path
import subprocess
import time

from aiohttp import web, WSMsgType
import av
import cv2
import numpy as np

from sl_device import Notice, command, phone_address

PORT = 18755
PAGE = Path(__file__).with_name("sl_remote.html")
KEYS = {"Enter":13, "Backspace":8, "Tab":9, "Escape":27, "Left":37, "Up":38, "Right":39, "Down":40}


def network(settings):
    try:
        return paired_route(settings)
    except StopIteration:
        raise Notice("找不到两端的 Tailscale IPv4 地址。") from None


def paired_route(settings):
    ts = settings["tailscale"]
    status = json.loads(command(ts, "status", "--json", timeout=3))
    addr = phone_address(status, settings["phone"], require_online=False)
    local = next(ip for ip in status["Self"]["TailscaleIPs"] if ip.startswith("100."))
    device = json.loads(command(ts, "whois", "--json", addr, timeout=3))["Node"]
    if (hashlib.sha256(device["StableID"].encode()).hexdigest() != settings["phone"]
            or device["User"] != status["Self"]["UserID"] or addr+"/32" not in device["Addresses"]):
        raise Notice("原 iPhone 的身份未通过核对。")
    peer = next(p for p in status["Peer"].values() if addr in p["TailscaleIPs"])
    route = "直连" if peer.get("CurAddr") else "中继" if peer.get("Active") else "私网"
    return local, addr, route


def parse_input(raw):
    message = json.loads(raw)
    match message:
        case ["ack"] | ["click"] | ["right"]:
            return message
        case ["quality", "auto" | "light" | "detail"]:
            return message
        case ["key", str(key)] if key in KEYS:
            return message
        case ["text", str(text)] if 0 < len(text) <= 512 and text.isprintable():
            return message
        case ["wheel", step] if type(step) is int and -8 <= step <= 8:
            return message
        case [op, x, y] if op in ("tap", "context", "move"):
            bounds = (-500, 500) if op == "move" else (0, 1)
            if all(type(v) in (int, float) and bounds[0] <= v <= bounds[1] for v in (x, y)):
                return message
    raise ValueError("unsupported input")


def encode_screen(image, mode):
    width, quality = {"light": (800, 50), "auto": (1280, 65), "detail": (2048, 85)}[mode]
    h, w = image.shape[:2]
    if w > width:
        image = cv2.resize(image, (width, round(width*h/w)))
    return cv2.imencode(".jpg", image, [cv2.IMWRITE_JPEG_QUALITY, quality])[1].tobytes()


class Remote:
    def __init__(self, local, peer, identity, capture, apply, cursor):
        self.local, self.peer, self.identity = local, peer, identity
        self.host = f"{local}:{PORT}"
        self.capture, self.apply, self.cursor = capture, apply, cursor
        self.control = False
        self.socket = None
        self.route = "私网"
        self.active = True

    def app(self):
        app = web.Application()
        app.router.add_get("/", self.page)
        app.router.add_get("/live", self.live)
        return app

    def allowed(self, request):
        return self.active and request.remote == self.peer and request.host == self.host

    async def page(self, request):
        if not self.allowed(request):
            raise web.HTTPForbidden()
        return web.Response(body=PAGE.read_bytes(), content_type="text/html", charset="utf-8", headers={
            "Cache-Control":"no-store", "Referrer-Policy":"no-referrer",
            "Content-Security-Policy":"default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; "
                                      f"img-src blob:; connect-src ws://{self.host}; frame-ancestors 'none'; base-uri 'none'"
        })

    async def verified(self):
        try:
            local, peer, self.route = await asyncio.to_thread(self.identity)
            return self.active and (local, peer) == (self.local, self.peer)
        except (Notice, OSError, subprocess.SubprocessError, KeyError, ValueError):
            return False

    async def live(self, request):
        if (not self.allowed(request) or request.headers.get("Origin") != "http://"+self.host
                or not await self.verified()):
            raise web.HTTPForbidden()
        if self.socket is not None:
            raise web.HTTPConflict()
        ws = web.WebSocketResponse(heartbeat=12, compress=False, max_msg_size=4096, timeout=1)
        self.socket = ws
        self.mode = "auto"
        self.pending = deque()
        self.delay = 0
        self.slow_until = 0
        self.changed = True
        jobs = []
        try:
            await ws.prepare(request)
            jobs = [asyncio.create_task(self.stream(ws)), asyncio.create_task(self.guard(ws))]
            async for msg in ws:
                if msg.type != WSMsgType.TEXT or not self.active:
                    break
                try:
                    event = parse_input(msg.data)
                except ValueError:
                    break
                if event[0] == "ack":
                    if self.pending:
                        now = time.monotonic()
                        self.delay = round((now-self.pending.popleft())*1000)
                        if self.delay >= 100:
                            self.slow_until = now + 3
                elif event[0] == "quality":
                    self.mode = event[1]
                    self.changed = True
                elif self.control:
                    self.apply(event)
                    self.changed = True
        finally:
            for job in jobs:
                job.cancel()
            await asyncio.gather(*jobs, return_exceptions=True)
            await ws.close()
            self.socket = None
        return ws

    async def guard(self, ws):
        while not ws.closed:
            await asyncio.sleep(6)
            if not await self.verified():
                await ws.close()
                break

    async def stream(self, ws):
        last_frame = last_info = None
        unchanged = 0
        last_at = 0
        try:
            while self.active and not ws.closed:
                now = time.monotonic()
                mode = self.mode
                if mode == "auto" and (self.route == "中继" or now < self.slow_until):
                    mode = "light"
                info = (self.control, self.route, self.cursor(), mode, self.delay)
                if info != last_info:
                    await ws.send_json(dict(control=self.control, route=self.route, cursor=info[2],
                                            quality=mode, delay=self.delay))
                    last_info = info
                # Bound outstanding frames by what the phone actually painted.
                interval = .12 if unchanged >= 6 and not self.changed else .04
                limit = 1 if self.delay >= 140 else 2
                if len(self.pending) < limit and now-last_at >= interval:
                    last_at = now
                    self.changed = False
                    frame = await asyncio.to_thread(self.capture, mode)
                    if not self.active or ws.closed:
                        break
                    if frame != last_frame:
                        self.pending.append(time.monotonic())
                        await ws.send_bytes(frame)
                        last_frame = frame
                        unchanged = 0
                    else:
                        unchanged += 1
                    continue
                await asyncio.sleep(.006)
        finally:
            if not ws.closed:
                await ws.close()


def type_text(text):
    # KEYEVENTF_UNICODE uses UTF-16 code units, including surrogate pairs.
    from ctypes import wintypes as wt
    class Keyboard(ctypes.Structure):
        _fields_ = [("vk", wt.WORD), ("scan", wt.WORD), ("flags", wt.DWORD),
                    ("time", wt.DWORD), ("extra", ctypes.c_size_t)]
    class Input(ctypes.Structure):
        _fields_ = [("kind", wt.DWORD), ("key", Keyboard), ("pad", ctypes.c_byte * 8)]
    events = [Input(1, Keyboard(0, unit, flags)) for unit in memoryview(text.encode("utf-16-le")).cast("H")
              for flags in (4, 6)]
    array = (Input * len(events))(*events)
    ctypes.windll.user32.SendInput(len(events), array, ctypes.sizeof(Input))


class Desktop:
    def __init__(self):
        import win32api
        self.api = win32api
        self.graph = None
        self.use_dxgi = True

    def size(self):
        return self.api.GetSystemMetrics(0), self.api.GetSystemMetrics(1)

    def cursor(self):
        x, y = self.api.GetCursorPos()
        w, h = self.size()
        return (x / w, y / h, w, h)

    def capture(self, mode):
        if self.use_dxgi:
            try:
                if self.graph is None:
                    graph = av.filter.Graph()
                    source = graph.add("ddagrab", "framerate=60:draw_mouse=0:dup_frames=1")
                    graph.link_nodes(source, graph.add("hwdownload"), graph.add("format", "pix_fmts=bgra"),
                                     graph.add("buffersink"))
                    graph.configure()
                    self.graph = graph
                pixels = self.graph.pull().to_ndarray(format="bgra")
                return encode_screen(pixels, mode)
            except (av.FFmpegError, ValueError):
                # Desktop Duplication can be unavailable on some display drivers.
                self.graph = None
                self.use_dxgi = False
        return self.capture_gdi(mode)

    def capture_gdi(self, mode):
        import win32con
        import win32gui
        import win32ui
        w, h = self.size()
        src = win32ui.CreateDCFromHandle(win32gui.CreateDC("DISPLAY", None, None))
        dc = src.CreateCompatibleDC()
        bitmap = win32ui.CreateBitmap()
        try:
            bitmap.CreateCompatibleBitmap(src, w, h)
            old = dc.SelectObject(bitmap)
            dc.BitBlt((0, 0), (w, h), src, (0, 0), win32con.SRCCOPY)
            pixels = bitmap.GetBitmapBits(True)
            dc.SelectObject(old)
        finally:
            dc.DeleteDC()
            src.DeleteDC()
            if bitmap.GetHandle():
                win32gui.DeleteObject(bitmap.GetHandle())
        # GDI gives top-down BGRA. OpenCV encodes it without a full-screen RGB copy.
        return encode_screen(np.frombuffer(pixels, np.uint8).reshape(h, w, 4), mode)

    def apply(self, event):
        op, *data = event
        if op == "text":
            type_text(data[0])
        elif op == "key":
            self.api.keybd_event(KEYS[data[0]], 0, 0)
            self.api.keybd_event(KEYS[data[0]], 0, 2)
        elif op == "wheel":
            self.api.mouse_event(0x0800, 0, 0, data[0]*120)
        else:
            w, h = self.size()
            if op == "move":
                x, y = self.api.GetCursorPos()
                self.api.SetCursorPos((max(0, min(w-1, round(x+data[0]))),
                                       max(0, min(h-1, round(y+data[1])))))
                return
            if op in ("tap", "context"):
                self.api.SetCursorPos((round(data[0]*(w-1)), round(data[1]*(h-1))))
            down, up = (8, 16) if op in ("right","context") else (2, 4)
            self.api.mouse_event(down, 0, 0)
            self.api.mouse_event(up, 0, 0)
