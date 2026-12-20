"""Independent opt-in window source for the SL private viewer. No listener on import."""
import asyncio
import ctypes
from ctypes import wintypes
from dataclasses import dataclass
from pathlib import Path
import secrets
import time

from aiohttp import WSMsgType
import cv2
import numpy as np
import win32api
import win32con
import win32gui
import win32process
import win32ui

from sl_private_remote_view import MAX_FRAME, PrivateViewer


@dataclass(frozen=True)
class Window:
    handle: int
    pid: int
    app: str

    def describe(self):
        try:
            h = self.handle
            if (not win32gui.IsWindowVisible(h) or win32process.GetWindowThreadProcessId(h)[1] != self.pid
                    or win32gui.GetWindow(h, win32con.GW_OWNER)
                    or win32gui.GetWindowLong(h, win32con.GWL_EXSTYLE) & win32con.WS_EX_TOOLWINDOW):
                return None
            title = win32gui.GetWindowText(h).strip()
            if not title:
                return None
            return dict(app=self.app, title=title[:160], minimized=bool(win32gui.IsIconic(h)))
        except win32gui.error:
            return None

    def restore(self):
        info = self.describe()
        if not info:
            raise OSError("Window closed")
        if info["minimized"]:
            ctypes.windll.user32.ShowWindowAsync(wintypes.HWND(self.handle), win32con.SW_RESTORE)

    def frame(self):
        return _encode(self.pixels(), still=True)

    def pixels(self):
        info = self.describe()
        if not info or info["minimized"]:
            raise OSError("Window unavailable")
        h = self.handle
        left, top, right, bottom = win32gui.GetWindowRect(h)
        w, height = right - left, bottom - top
        if min(w, height) < 2 or w * height > 20_000_000:
            raise OSError("Unsupported window dimensions")
        # Print only this HWND. Falling back to a screen crop would expose overlapping windows.
        dc = win32ui.CreateDCFromHandle(win32gui.CreateDC("DISPLAY", None, None))
        memory = dc.CreateCompatibleDC()
        bitmap = win32ui.CreateBitmap()
        try:
            bitmap.CreateCompatibleBitmap(dc, w, height)
            memory.SelectObject(bitmap)
            memory.PatBlt((0, 0), (w, height), win32con.BLACKNESS)
            if not ctypes.windll.user32.PrintWindow(wintypes.HWND(h), wintypes.HDC(memory.GetSafeHdc()), 2):
                raise OSError("Window did not provide an image")
            pixels = np.frombuffer(bitmap.GetBitmapBits(True), np.uint8).reshape(height, w, 4)
        finally:
            memory.DeleteDC()
            dc.DeleteDC()
            if bitmap.GetHandle():
                win32gui.DeleteObject(bitmap.GetHandle())
        if not self.describe() or not (np.bitwise_or.reduce(pixels.view(np.uint32).ravel()) & 0xffffff):
            raise OSError("Window closed or protected")
        ratio = min(1, 1600 / max(w, height), (1_440_000 / (w * height)) ** 0.5)
        if ratio < 1:
            pixels = cv2.resize(pixels, (max(1, int(w * ratio)), max(1, int(height * ratio))))
        return pixels


def _encode(pixels, still):
    moving = (76, 54, 36) if max(pixels.shape[:2]) <= 1440 else (52, 36)
    for quality in ((90, 76, 54, 36) if still else moving):
        options = [cv2.IMWRITE_JPEG_QUALITY, quality]
        if quality == 90 and hasattr(cv2, "IMWRITE_JPEG_SAMPLING_FACTOR_444"):
            options.extend([cv2.IMWRITE_JPEG_SAMPLING_FACTOR, cv2.IMWRITE_JPEG_SAMPLING_FACTOR_444])
        ok, encoded = cv2.imencode(".jpg", pixels, options)
        if ok and encoded.size <= MAX_FRAME:
            return encoded.tobytes()
    raise OSError("Image too large")


class WindowStream:
    """One selected source, one outstanding JPEG, one refinement after motion stops."""
    def __init__(self, window):
        self.window = window
        self.previous = None
        self.still = None

    def frame(self):
        pixels = self.window.pixels()
        now = time.monotonic()
        if (self.previous is None or self.previous.shape != pixels.shape
                or cv2.norm(pixels, self.previous, cv2.NORM_INF) != 0):
            self.previous = pixels
            self.changed = now
            self.still = None
            return _encode(pixels, still=False)
        if self.still is None and now - self.changed >= .12:
            self.still = _encode(pixels, still=True)
            self.sent = now
            return self.still
        if self.still is not None and now - self.sent >= 1:
            self.sent = now
            return self.still
        return None


def available_windows():
    """Local picker only. The phone can see only windows explicitly passed to WindowViewer."""
    windows = []

    def visit(h, _):
        if not win32gui.IsWindowVisible(h) or not win32gui.GetWindowText(h).strip():
            return
        try:
            pid = win32process.GetWindowThreadProcessId(h)[1]
            process = win32api.OpenProcess(0x1000, False, pid)  # PROCESS_QUERY_LIMITED_INFORMATION
            try:
                name = ctypes.create_unicode_buffer(1024)
                size = wintypes.DWORD(len(name))
                if not ctypes.windll.kernel32.QueryFullProcessImageNameW(
                        wintypes.HANDLE(int(process)), 0, name, ctypes.byref(size)):
                    return
                window = Window(h, pid, Path(name.value).stem[:64])
            finally:
                process.Close()
            if window.describe():
                windows.append(window)
        except win32api.error:
            return

    win32gui.EnumWindows(visit, None)
    return windows


class WindowViewer(PrivateViewer):
    protocol = "sl.remote.windows.v1"
    frame_pause = 0.03

    def __init__(self, binding, identity, selected, windows, **options):
        super().__init__(binding, identity, selected, self._capture, **options)
        self.windows = tuple(windows)
        if not 1 <= len(self.windows) <= 64:
            raise ValueError("Select 1 to 64 windows on this computer")

    async def _source(self, ws):
        while self._selected() and not ws.closed:
            choices, rows = {}, []
            for window in self.windows:
                info = window.describe()
                if info:
                    key = secrets.token_hex(8)
                    choices[key] = window
                    rows.append(dict(id=key, **info))
            await ws.send_json(rows)
            reply = await ws.receive(timeout=120)
            if reply.type != WSMsgType.TEXT or not self._selected():
                return None
            if reply.data == "windows":
                continue
            target = choices.get(reply.data)
            if not target:
                return None
            if not target.describe():
                return None
            target.restore()
            for _ in range(20):
                info = target.describe()
                if not info or not self._selected():
                    break
                if not info["minimized"]:
                    return target
                await asyncio.sleep(0.04)
            return None

    async def _capture(self, target):
        try:
            return await asyncio.to_thread(target.frame)
        except (win32gui.error, win32ui.error, cv2.error) as error:
            raise OSError("Window capture failed") from error
