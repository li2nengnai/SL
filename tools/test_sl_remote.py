"""Private phone stream tests. The test host uses only an in-memory test card."""
import asyncio
import io
import unittest
import numpy as np

from aiohttp.test_utils import AioHTTPTestCase
from PIL import Image

from sl_remote import Remote, encode_screen, parse_input


class Controls(unittest.TestCase):
    def test_input_boundaries(self):
        self.assertEqual(parse_input('["text","你好"]'), ["text", "你好"])
        for raw in ['["text","a\\rb"]', '["key","unknown"]', '["tap",0.4,NaN]',
                    '["tap",2,0]', '["move",true,1]', '["wheel",100]', '["left",1]', '{}']:
            self.assertRaises(ValueError, parse_input, raw)

    def test_quality(self):
        src = np.zeros((1600, 2560, 4), dtype=np.uint8)
        src[:800,:,2] = 255
        light = Image.open(io.BytesIO(encode_screen(src, "light")))
        detail = Image.open(io.BytesIO(encode_screen(src, "detail")))
        self.assertLess(light.width, detail.width)
        self.assertGreater(light.getpixel((10,10))[0], 240)
        self.assertLess(light.getpixel((10,light.height-10))[0], 10)
        self.assertAlmostEqual(light.width * 5/8, light.height, delta=0.5)


class Phone(AioHTTPTestCase):
    async def get_application(self):
        self.calls = []
        self.peer = "127.0.0.1"
        self.remote = Remote("127.0.0.1", self.peer, lambda: ("127.0.0.1", self.peer, "直连"),
                             lambda mode: encode_screen(np.zeros((50, 80, 4), dtype=np.uint8), mode),
                             self.calls.append, lambda: (0.5, 0.5))
        return self.remote.app()

    async def test_backpressure_and_resume(self):
        host = self.remote.host
        headers = {"Host":host, "Origin":"http://"+host}
        captured = []
        def capture(mode):
            captured.append(mode)
            return str(len(captured)).encode()
        self.remote.capture = capture
        ws = await self.client.ws_connect("/live", headers=headers)
        await ws.receive_json()
        self.assertEqual(await ws.receive_bytes(timeout=2), b"1")
        self.assertEqual(await ws.receive_bytes(timeout=2), b"2")
        with self.assertRaises(asyncio.TimeoutError):
            await ws.receive(timeout=.18)
        await ws.send_json(["ack"])
        status = await ws.receive_json(timeout=2)
        self.assertGreaterEqual(status["delay"], 150)
        self.assertEqual(status["quality"], "light")
        with self.assertRaises(asyncio.TimeoutError):
            await ws.receive(timeout=.12)
        await ws.send_json(["ack"])
        await ws.receive_json(timeout=2)
        self.assertEqual(await ws.receive_bytes(timeout=2), b"3")
        self.assertEqual(captured, ["auto", "auto", "light"])
        await ws.close()

    async def test_origin_peer_and_view_only(self):
        host = self.remote.host
        self.assertEqual((await self.client.get("/")).status, 403)
        self.assertEqual((await self.client.get("/", headers={"Host":host})).status, 200)
        self.assertEqual((await self.client.get("/live", headers={"Host":host, "Origin":"http://other"})).status, 403)
        self.peer = "127.0.0.2"
        headers = {"Host":host, "Origin":"http://"+host}
        self.assertEqual((await self.client.get("/live", headers=headers)).status, 403)
        self.peer = "127.0.0.1"
        ws = await self.client.ws_connect("/live", headers=headers)
        self.assertFalse((await ws.receive_json())["control"])
        jpeg = await ws.receive_bytes(timeout=2)
        self.assertEqual(Image.open(io.BytesIO(jpeg)).size, (80, 50))
        await ws.send_json(["ack"])
        await ws.send_json(["tap",0.3,0.5])
        await asyncio.sleep(.08)
        self.assertFalse(self.calls)
        self.remote.control = True
        await ws.send_json(["tap",0.4,0.6])
        await asyncio.sleep(.08)
        self.assertEqual(self.calls, [["tap",0.4,0.6]])
        self.remote.control = False
        await ws.send_json(["key","Enter"])
        await asyncio.sleep(.08)
        self.assertEqual(len(self.calls),1)
        await ws.close()


if __name__ == "__main__":
    unittest.main()
