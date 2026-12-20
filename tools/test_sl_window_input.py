"""Real Win32 controls created only by this test. No network, keyboard injection or external HWND."""
import os
from multiprocessing import get_context
import time
import unittest
import win32con as key
import win32gui as gui

from sl_window_input import WindowInput
from sl_window_picker import Window


def cross_process(window, pipe):
    session = WindowInput(window, lambda: True)
    reply = session.perform(["fill", session.poll(True)["editor"], "测试🙂\nnext"])
    if reply["result"] == "filled":
        reply = session.perform(["submit", reply["editor"]])
    pipe.send(reply["result"])


@unittest.skipUnless(__name__ == "__main__", "Run directly in an interactive Windows session")
class WindowInputTest(unittest.TestCase):
    @classmethod
    def setUpClass(self):
        self.root = gui.CreateWindow("STATIC", "SL · 专用输入测试", key.WS_OVERLAPPEDWINDOW,
                                     20, 20, 600, 260, 0, 0, 0, None)
        self.addClassCleanup(gui.DestroyWindow, self.root)
        self.edit = gui.CreateWindow("EDIT", "", key.WS_CHILD | key.WS_VISIBLE | key.ES_MULTILINE,
                                     10, 10, 550, 135, self.root, 1, 0, None)
        self.other = gui.CreateWindow("EDIT", "", key.WS_CHILD | key.WS_VISIBLE,
                                      10, 150, 550, 35, self.root, 2, 0, None)
        self.enter = []
        def observe(h, msg, w, l):
            if msg == key.WM_KEYDOWN and w == key.VK_RETURN:
                self.enter.append(gui.GetWindowText(h))
                return 0
            return gui.CallWindowProc(original, h, msg, w, l)
        original = gui.SetWindowLong(self.edit, key.GWL_WNDPROC, observe)
        gui.ShowWindow(self.root, key.SW_SHOW)
        deadline = time.monotonic() + 300
        gui.SetWindowPos(self.root, key.HWND_TOPMOST, 30, 35, 600, 260, key.SWP_NOACTIVATE)
        while gui.GetForegroundWindow() != self.root:
            gui.PumpWaitingMessages()
            if time.monotonic() >= deadline:
                raise RuntimeError("Bring the SL test window to the foreground")
            time.sleep(.02)

    def setUp(self):
        self.enter.clear()
        gui.SetWindowText(self.edit, "")
        gui.SetWindowText(self.other, "")
        gui.SetFocus(self.edit)
        gui.PumpWaitingMessages()
        self.allowed = True
        self.window = Window(self.root, os.getpid(), "SL test")
        self.session = WindowInput(self.window, lambda: self.allowed)
        self.ticket = self.session.poll(True)["editor"]
        self.assertTrue(self.ticket)

    def test_fill_verify_and_single_enter(self):
        value = "中文🙂\n下一行\tCode"
        fill = ["fill", self.ticket, value]
        result = self.session.perform(fill)
        self.assertEqual(result["result"], "filled")
        self.assertIsNone(self.session.perform(fill))
        gui.PumpWaitingMessages()
        self.assertEqual(self.enter, [])
        self.assertEqual(gui.GetWindowText(self.edit), value.replace("\n", "\r\n"))
        submit = ["submit", result["editor"]]
        self.assertEqual(self.session.perform(submit)["result"], "enter")
        self.assertIsNone(self.session.perform(submit))
        gui.PumpWaitingMessages()
        self.assertEqual(self.enter, [value.replace("\n", "\r\n")])

    def test_focus_switch_and_single_line(self):
        gui.SetFocus(self.other)
        result = self.session.perform(["fill", self.ticket, "X"])
        self.assertEqual(result["result"], "changed")
        self.assertEqual(self.session.perform(["fill", result["editor"], "A\nB"])["result"], "singleLine")
        self.assertEqual(gui.GetWindowText(self.other), "")
        self.assertEqual(gui.GetWindowText(self.edit), "")

    def test_modified_before_submit(self):
        result = self.session.perform(["fill", self.ticket, "A"])
        gui.SetWindowText(self.edit, "B")
        self.assertEqual(self.session.perform(["submit", result["editor"]])["result"], "changed")
        gui.PumpWaitingMessages()
        self.assertEqual(self.enter, [])

    def test_separate_process(self):
        context = get_context("spawn")
        read, write = context.Pipe(duplex=False)
        worker = context.Process(target=cross_process, args=(self.window, write))
        worker.start()
        deadline = time.monotonic() + 10
        while worker.is_alive() and time.monotonic() < deadline:
            gui.PumpWaitingMessages()
            time.sleep(.002)
        gui.PumpWaitingMessages()
        self.assertEqual(worker.exitcode, 0)
        self.assertEqual(read.recv(), "enter")
        self.assertEqual(self.enter, ["测试🙂\r\nnext"])

    def test_switched_window(self):
        root = gui.CreateWindow("STATIC", "SL · 第二测试窗口", key.WS_OVERLAPPEDWINDOW,
                                35, 35, 300, 150, 0, 0, 0, None)
        try:
            gui.ShowWindow(root, key.SW_SHOW)
            gui.SetActiveWindow(root)
            self.assertEqual(gui.GetForegroundWindow(), root)
            self.assertEqual(self.session.perform(["fill", self.ticket, "X"])["result"], "changed")
            self.assertEqual(gui.GetWindowText(self.edit), "")
        finally:
            gui.DestroyWindow(root)

    def test_expired_revoked_or_foreign(self):
        self.assertIsNone(self.session.perform(["fill", "foreign", "A"]))
        self.assertIsNone(self.session.perform(["fill", self.ticket, "\0"]))
        self.session.last_seen -= 3
        result = self.session.perform(["fill", self.ticket, "X"])
        self.assertEqual(result["result"], "changed")
        self.allowed = False
        self.assertEqual(self.session.perform(["fill", result["editor"], "X"])["result"], "changed")
        self.assertEqual(gui.GetWindowText(self.edit), "")


if __name__ == "__main__":
    unittest.main()
