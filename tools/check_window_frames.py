"""Local A/B only: the same private test HWND, code text and scroll offset. Never opens a socket."""
import os
import statistics
import subprocess
import time
import types

import cv2
import numpy as np
import win32con as key
import win32gui as gui

from sl_window_picker import Window, WindowStream, MAX_FRAME


def sample(capture):
    start = time.perf_counter()
    frame = capture()
    assert frame and len(frame) <= MAX_FRAME
    image = cv2.imdecode(np.frombuffer(frame, np.uint8), cv2.IMREAD_GRAYSCALE)
    elapsed = (time.perf_counter() - start) * 1000
    return image, len(frame), elapsed


def compare(root, edit):
    baseline = types.ModuleType("baseline")
    source = subprocess.check_output(["git", "show", "4e432ebb402d5b8c3bbf90585a1aaff3916d0558:tools/sl_window_picker.py"])
    exec(compile(source, "baseline", "exec"), baseline.__dict__)
    old = baseline.Window(root, os.getpid(), "SL test")
    current = Window(root, os.getpid(), "SL test")
    stream = WindowStream(current)
    sample(old.frame)
    sample(stream.frame)
    rows = {}
    for mode, count in (("first", 10), ("scroll", 20), ("still", 1)):
        for index in range(count):
            if mode == "first":
                stream = WindowStream(current)
            if mode == "scroll":
                gui.SendMessage(edit, key.EM_LINESCROLL, 0, 1)
                gui.UpdateWindow(edit)
            if mode == "still":
                time.sleep(.15)
            pairs = [("old", old.frame), ("new", stream.frame)]
            if index % 2:
                pairs.reverse()
            results = [(version, sample(fn)) for version, fn in pairs]
            ref = cv2.cvtColor(current.pixels(), cv2.COLOR_BGRA2GRAY)
            # Compare only text edges inside the test editor, not empty white margins.
            roi = np.s_[70:730, 45:1000]
            edges = cv2.Canny(ref[roi], 60, 120) > 0
            assert edges.sum() > 5000
            for version, (image, size, ms) in results:
                h, w = image.shape
                assert w <= 1600 and h <= 1600 and h*w <= 1_440_000
                scaled = cv2.resize(image, (ref.shape[1], ref.shape[0]))
                error = cv2.absdiff(scaled[roi], ref[roi])[edges].mean()
                rows.setdefault((mode, version, w, h), []).append((ms, size, error))
    assert stream.frame() is None, "idle frame was re-sent"
    for label, data in rows.items():
        ms, size, error = map(statistics.median, zip(*data))
        print(*label, f"n={len(data)} median capture+JPEG+decode={ms:.2f}ms {size:.0f}B edgeMAE={error:.2f}")


if __name__ == "__main__":
    root = gui.CreateWindow("STATIC", "SL · 本地画质对照", key.WS_OVERLAPPEDWINDOW,
                            0, 0, 1600, 900, 0, 0, 0, None)
    try:
        text = "\r\n".join(
            f"{i:04d}    if (index < 1024) {{ print('SL · 中文 / path: {i * 17} | 0O1Il [] ()'); }}   // status = OK"
            for i in range(140))
        edit = gui.CreateWindow("EDIT", text, key.WS_CHILD | key.WS_VISIBLE | key.ES_MULTILINE,
                                20, 10, 1520, 790, root, 1, 0, None)
        gui.SendMessage(edit, key.WM_SETFONT, gui.GetStockObject(key.ANSI_FIXED_FONT), 1)
        gui.ShowWindow(root, key.SW_SHOWNOACTIVATE)
        gui.UpdateWindow(root)
        gui.PumpWaitingMessages()
        compare(root, edit)
    finally:
        gui.DestroyWindow(root)
