"""Run standard WSS over genuine synthetic TLS on Windows loopback only."""
from contextlib import asynccontextmanager
import hashlib
import io
from pathlib import Path
import socket
import ssl
import subprocess
import tempfile
import unittest

import aiohttp
from aiohttp import web, WSMsgType
from PIL import Image, ImageDraw

LOCAL = "127.0.0.1"
FRAME_LIMIT = 512 * 1024
ACK = '["ack"]'


def synthetic_jpeg():
    image = Image.new("RGB", (360, 200), "#24323a")
    ink = ImageDraw.Draw(image)
    ink.rectangle((16, 25, 344, 171), fill="#17252f")
    ink.text((31, 61), "SL  /  SYNTHETIC ONLY", fill="#a4e0ca")
    ink.text((31, 102), "No capture or control", fill="#efe5d0")
    stream = io.BytesIO()
    image.save(stream, "JPEG", quality=88)
    return stream.getvalue()


class PinMismatch(ValueError):
    """A valid TLS chain alone cannot identify the paired leaf."""


class Fixture:
    def __init__(self, frames=None):
        self.frames = [synthetic_jpeg()] if frames is None else frames
        self.consented = True
        self.fake_peer_allowed = True
        self.active = None
        self.acks = 0
        self.upgrades = 0

    async def connection(self, request):
        # Synthetic Boolean is a test seam, not a replacement for device identity.
        if request.remote != LOCAL or not self.consented or not self.fake_peer_allowed:
            raise web.HTTPForbidden()
        if self.active is not None:
            raise web.HTTPConflict()
        ws = web.WebSocketResponse(compress=False, max_msg_size=32)
        self.active = ws
        try:
            await ws.prepare(request)
            self.upgrades += 1
            for frame in self.frames:
                if not self.consented or not self.fake_peer_allowed:
                    break
                await ws.send_bytes(frame)
                message = await ws.receive(timeout=3)
                if not self.consented or not self.fake_peer_allowed:
                    break
                if message.type != WSMsgType.TEXT or message.data != ACK:
                    break
                self.acks += 1
            return ws
        finally:
            # Also release ownership if the handshake/client disappears.
            try:
                if ws.prepared:
                    await ws.close()
            finally:
                self.active = None


class PrivateRemoteLoopbackTests(unittest.IsolatedAsyncioTestCase):
    @classmethod
    def setUpClass(cls):
        base = Path(tempfile.gettempdir()).resolve(strict=True)
        cls.tmp = tempfile.TemporaryDirectory(dir=base, prefix="SL-Wss-Loopback-")
        cls.addClassCleanup(cls.tmp.cleanup)
        cls.path = Path(cls.tmp.name).resolve(strict=True)
        assert cls.path.parent == base and cls.path.name.startswith("SL-Wss-Loopback-")
        shell = Path(r"C:\Program Files\PowerShell\7\pwsh.exe")
        if not shell.is_file():
            raise RuntimeError("Official local PowerShell 7 is required for fake certificate fixtures")
        generator = Path(__file__).resolve().with_name("sl-private-remote-test-certs.ps1")
        subprocess.run([str(shell), "-NoProfile", "-File", str(generator), str(cls.path)],
                       check=True, timeout=25)
        cls.pin = hashlib.sha256((cls.path / "correct.der").read_bytes()).hexdigest()

    def client_tls(self, *, trusted=True):
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        ctx.minimum_version = ssl.TLSVersion.TLSv1_2
        if trusted:
            ctx.load_verify_locations(cafile=self.path / "test-ca.pem")
        return ctx

    @asynccontextmanager
    async def listener(self, fixture, *, cert="correct"):
        tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        tls.minimum_version = ssl.TLSVersion.TLSv1_2
        tls.load_cert_chain(self.path / f"{cert}.pem", self.path / f"{cert}.key")
        app = web.Application()
        app.router.add_get("/live", fixture.connection)
        runner = web.AppRunner(app, access_log=None, shutdown_timeout=1)
        await runner.setup()
        sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        try:
            sock.bind((LOCAL, 0))
            host, port = sock.getsockname()
            assert host == LOCAL and port >= 30_000
            await web.SockSite(runner, sock, ssl_context=tls).start()
            async with aiohttp.ClientSession(timeout=aiohttp.ClientTimeout(total=7)) as session:
                yield session, f"wss://{LOCAL}:{port}/live"
        finally:
            await runner.cleanup()
            sock.close()

    @asynccontextmanager
    async def dial(self, session, url, *, trusted=True, headers=None):
        async with session.ws_connect(url, ssl=self.client_tls(trusted=trusted), headers=headers,
                                      max_msg_size=FRAME_LIMIT) as ws:
            tls = ws.get_extra_info("ssl_object")
            self.assertIsNotNone(tls)
            if hashlib.sha256(tls.getpeercert(binary_form=True)).hexdigest() != self.pin:
                raise PinMismatch("wrong leaf for this fixture")
            yield ws

    async def test_verified_loopback_synthetic_frame_and_single_ack(self):
        fixture = Fixture()
        async with self.listener(fixture) as (session, url):
            async with self.dial(session, url) as live:
                msg = await live.receive(timeout=2)
                self.assertEqual(msg.type, WSMsgType.BINARY)
                with Image.open(io.BytesIO(msg.data)) as example:
                    self.assertEqual(example.format, "JPEG")
                    self.assertEqual(example.size, (360, 200))
                    example.load()
                await live.send_str(ACK)
                self.assertIn((await live.receive(timeout=2)).type,
                              (WSMsgType.CLOSE, WSMsgType.CLOSING, WSMsgType.CLOSED))
        self.assertEqual((fixture.upgrades, fixture.acks, fixture.active), (1, 1, None))

    async def test_wrong_ca_cannot_upgrade(self):
        fixture = Fixture()
        async with self.listener(fixture) as (session, url):
            with self.assertRaises(aiohttp.ClientConnectorCertificateError):
                async with self.dial(session, url, trusted=False):
                    self.fail("untrusted CA reached the frame stream")
        self.assertEqual(fixture.upgrades, 0)

    async def test_same_ca_with_wrong_san_cannot_upgrade(self):
        fixture = Fixture()
        async with self.listener(fixture, cert="wrong-name") as (session, url):
            with self.assertRaises(aiohttp.ClientConnectorCertificateError):
                async with self.dial(session, url):
                    self.fail("wrong SAN reached the frame stream")
        self.assertEqual(fixture.upgrades, 0)

    async def test_valid_chain_with_wrong_leaf_never_displays(self):
        fixture = Fixture()
        async with self.listener(fixture, cert="different-leaf") as (session, url):
            with self.assertRaises(PinMismatch):
                async with self.dial(session, url):
                    self.fail("different leaf was allowed to render")
        self.assertEqual(fixture.acks, 0)
        self.assertIsNone(fixture.active)

    async def test_peer_and_sharing_false_cannot_be_promoted_by_headers(self):
        for peer, shared in [(False, True), (True, False)]:
            fixture = Fixture()
            fixture.fake_peer_allowed, fixture.consented = peer, shared
            async with self.listener(fixture) as (session, url):
                with self.assertRaises(aiohttp.WSServerHandshakeError) as received:
                    async with self.dial(session, url, headers={"X-SL-Fixture-Peer": "true"}):
                        self.fail("unauthorized fixture opened")
                self.assertEqual(received.exception.status, 403)
            self.assertEqual(fixture.upgrades, 0)

    async def test_no_plain_ws_fallback(self):
        fixture = Fixture()
        async with self.listener(fixture) as (session, url):
            with self.assertRaises(aiohttp.ClientConnectionError):
                async with session.ws_connect(url.replace("wss:", "ws:", 1)):
                    self.fail("plain connection bypassed TLS")
        self.assertEqual(fixture.upgrades, 0)

    async def test_unexpected_message_closes_without_the_next_frame(self):
        fixture = Fixture([synthetic_jpeg(), synthetic_jpeg()])
        async with self.listener(fixture) as (session, url):
            async with self.dial(session, url) as live:
                self.assertEqual((await live.receive(timeout=2)).type, WSMsgType.BINARY)
                await live.send_str("fixture-unknown")
                self.assertIn((await live.receive(timeout=2)).type,
                              (WSMsgType.CLOSE, WSMsgType.CLOSING, WSMsgType.CLOSED))
        self.assertEqual(fixture.acks, 0)
        self.assertIsNone(fixture.active)

    async def test_closing_during_first_frame_ends_fixture_without_resume(self):
        fixture = Fixture([synthetic_jpeg(), synthetic_jpeg()])
        async with self.listener(fixture) as (session, url):
            async with self.dial(session, url) as live:
                self.assertEqual((await live.receive(timeout=2)).type, WSMsgType.BINARY)
                await live.close()
        self.assertEqual((fixture.upgrades, fixture.acks, fixture.active), (1, 0, None))

    async def test_oversize_frame_is_never_a_displayable_message(self):
        fixture = Fixture([b"\x00" * (FRAME_LIMIT + 1)])
        async with self.listener(fixture) as (session, url):
            async with self.dial(session, url) as live:
                self.assertIsNot((await live.receive(timeout=2)).type, WSMsgType.BINARY)
        self.assertEqual(fixture.acks, 0)


if __name__ == "__main__":
    unittest.main(verbosity=2)
