"""Capture only two windows created by this test, without starting a listener."""
import asyncio
import io
import os
import tkinter as tk
import unittest

from PIL import Image
import win32gui
from sl_window_picker import Window


class WindowCaptureTests(unittest.IsolatedAsyncioTestCase):
    async def test_overlap_never_returns_cover_and_closed_source_fails(self):
        root = tk.Tk()
        self.addCleanup(root.destroy)
        targets = []
        for color in ("#cc3030", "#3040cc"):
            widget = tk.Toplevel(root) if targets else root
            widget.title("SL synthetic " + color)
            widget.geometry("300x210+30+30")
            widget.configure(background=color)
            for _ in range(5):
                root.update()
                await asyncio.sleep(0.03)
            handle = win32gui.GetAncestor(widget.winfo_id(), 2)
            targets.append(Window(handle, os.getpid(), "SL"))
        self.assertEqual(*(win32gui.GetWindowRect(t.handle) for t in targets))
        for index, target in enumerate(targets):
            frame = asyncio.create_task(asyncio.to_thread(target.frame))
            while not frame.done():
                root.update()
                await asyncio.sleep(0.01)
            with Image.open(io.BytesIO(await frame)) as shot:
                self.assertLessEqual(shot.width * shot.height, 1_440_000)
                r, g, b = shot.getpixel((shot.width // 2, shot.height // 2))
                self.assertGreater((r - b) if index == 0 else (b - r), 100)
        widget.iconify()
        root.update()
        self.assertTrue(targets[1].describe()["minimized"])
        targets[1].restore()
        for _ in range(20):
            root.update()
            if not targets[1].describe()["minimized"]:
                break
            await asyncio.sleep(0.04)
        self.assertFalse(targets[1].describe()["minimized"])
        widget.destroy()
        root.update()
        self.assertIsNone(targets[1].describe())
        with self.assertRaises(OSError):
            targets[1].frame()
