"""One-shot editing on a selected window. No foreground activation or clipboard."""
import ctypes as c
from ctypes import wintypes as wt
from hashlib import sha256
import secrets
import time

import win32con as key
import win32gui as gui
import win32process


class ThreadInfo(c.Structure):
    _fields_ = [("size", wt.DWORD), ("flags", wt.DWORD), ("active", wt.HWND),
                ("focus", wt.HWND), ("other", wt.HWND * 4), ("rect", wt.RECT)]


def _message(hwnd, msg, w=0, l=0):
    result = c.c_size_t()
    if not c.windll.user32.SendMessageTimeoutW(wt.HWND(hwnd), msg, w, l,
                                               0x23, 200, c.byref(result)):
        raise OSError("Editor response unknown")
    return result.value


def _contents(hwnd):
    size = _message(hwnd, key.WM_GETTEXTLENGTH)
    if size > 60_000:
        raise ValueError("Editor too large to verify selection")
    buf = c.create_unicode_buffer(size + 1)
    _message(hwnd, key.WM_GETTEXT, size + 1, buf)
    return buf.value.replace("\r\n", "\n").replace("\r", "\n")


class WindowInput:
    def __init__(self, target, authorized):
        self.target = target
        self.authorized = authorized
        self.focus = None
        self.ticket = ""
        self.expected = None
        self.last_seen = 0

    def _editor(self):
        root = self.target.handle
        info = self.target.describe()
        if not info or info["minimized"] or gui.GetForegroundWindow() != root:
            return None
        thread, pid = win32process.GetWindowThreadProcessId(root)
        current = ThreadInfo(c.sizeof(ThreadInfo))
        if not c.windll.user32.GetGUIThreadInfo(thread, c.byref(current)):
            return None
        child = current.focus
        if (current.active != root or current.flags & 0x1e or not child
                or not gui.IsChild(root, child) or not gui.IsWindowEnabled(child)
                or not gui.IsWindowVisible(child) or pid != self.target.pid
                or win32process.GetWindowThreadProcessId(child)[1] != pid):
            return None
        name = gui.GetClassName(child).lower()
        if name not in ("edit", "richedit20w", "richedit50w", "richeditd2dpt"):
            return None
        style = gui.GetWindowLong(child, key.GWL_STYLE)
        if style & (key.ES_PASSWORD | key.ES_READONLY):
            return None
        return child, name, style

    def poll(self, force=False):
        try:
            editor = self._editor() if self.authorized() else None
        except gui.error:
            editor = None
        now = time.monotonic()
        changed = self.focus != editor or now - self.last_seen > 2
        self.last_seen = now
        if not force and not changed:
            return None
        if changed:
            self.expected = None
        self.focus = editor
        self.ticket = secrets.token_hex(16) if editor else ""
        return dict(editor=self.ticket, result="ready" if editor else "unavailable", receipt="")

    def perform(self, request):
        match request:
            case ["fill", str(ticket), str(text)]:
                if not (0 < len(text) <= 512 and all(
                        ch in "\n\t" or ch.isprintable() or ch == "\u200d" for ch in text)):
                    return None
            case ["submit", str(ticket)]:
                text = None
            case _:
                return None
        if not ticket or ticket != self.ticket:
            return None
        self.ticket = ""
        expected, self.expected = self.expected, None
        result = "changed"
        try:
            if self._current():
                hwnd, name, style = self.focus
                if text is None:
                    if (expected is not None and sha256(_contents(hwnd).encode()).digest() == expected
                            and self._current()):
                        gui.PostMessage(hwnd, key.WM_KEYDOWN, key.VK_RETURN, 0x001c0001)
                        gui.PostMessage(hwnd, key.WM_KEYUP, key.VK_RETURN, 0xc01c0001)
                        result = "enter"
                elif "\n" in text and not style & key.ES_MULTILINE:
                    result = "singleLine"
                else:
                    before = _contents(hwnd)
                    # EM_GETSEL counts UTF-16 units. Standard Edit stores CRLF, RichEdit stores CR.
                    eol = "\r\n" if name == "edit" else "\r"
                    raw = before.replace("\n", eol).encode("utf-16-le")
                    selection = _message(hwnd, key.EM_GETSEL)
                    start, end = selection & 65535, (selection >> 16) & 65535
                    if start <= end <= len(raw) // 2 and self._current():
                        new = raw[:start*2] + text.replace("\n", eol).encode("utf-16-le") + raw[end*2:]
                        predicted = new.decode("utf-16-le").replace(eol, "\n")
                        _message(hwnd, key.EM_REPLACESEL, 1, c.c_wchar_p(text.replace("\n", eol)))
                        result = "unknown"
                        if _contents(hwnd) == predicted and self._current():
                            self.expected = sha256(predicted.encode()).digest()
                            result = "filled"
        except (OSError, gui.error, ValueError):
            result = "unknown"
        reply = self.poll(force=True)
        return dict(reply, receipt=ticket, result=result)

    def _current(self):
        return (self.authorized() and time.monotonic() - self.last_seen <= 2
                and self.focus is not None and self._editor() == self.focus)
