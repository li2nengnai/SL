"""Synthetic local evidence; generates its own certificates and streams only in-memory art."""
import asyncio
from hashlib import sha256
import io
import ipaddress
import json
from pathlib import Path
import socket
import ssl
import tempfile
import unittest

from aiohttp import ClientSession, ClientWSTimeout, WSServerHandshakeError, WSMsgType, web
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.x509.oid import ExtendedKeyUsageOID, NameOID
from PIL import Image

from sl_private_remote_view import (
    ACK, MAX_FRAME, PATH, PORT, PROTOCOL, ROOT_NAME, ApprovedPhone, Binding, PrivateViewer,
    computer_confirmation_code, public_pair,
)


def synthetic_certs(host="127.0.0.1", name=ROOT_NAME):
    from datetime import datetime, timedelta, timezone
    ca_key, leaf_key = ec.generate_private_key(ec.SECP256R1()), ec.generate_private_key(ec.SECP256R1())
    ca_name = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, name)])
    leaf_name = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "Synthetic Remote Leaf")])
    now = datetime.now(timezone.utc)
    def request(subject, issuer, key):
        return (x509.CertificateBuilder().subject_name(subject).issuer_name(issuer)
                .public_key(key.public_key()).serial_number(x509.random_serial_number())
                .not_valid_before(now-timedelta(minutes=2)).not_valid_after(now+timedelta(minutes=20)))
    root = (request(ca_name, ca_name, ca_key)
            .add_extension(x509.BasicConstraints(ca=True, path_length=0), True)
            .add_extension(x509.KeyUsage(False, False, False, False, False, True, True, False, False), True)
            .sign(ca_key, hashes.SHA256()))
    leaf = (request(leaf_name, ca_name, leaf_key)
            .add_extension(x509.BasicConstraints(ca=False, path_length=None), True)
            .add_extension(x509.SubjectAlternativeName([x509.IPAddress(ipaddress.IPv4Address(host))]), False)
            .add_extension(x509.ExtendedKeyUsage([ExtendedKeyUsageOID.SERVER_AUTH]), False)
            .sign(ca_key, hashes.SHA256()))
    return root, leaf, leaf_key


def jpeg(pixels):
    stream = io.BytesIO()
    Image.new("RGB", (64, 48), pixels).save(stream, "JPEG")
    return stream.getvalue()


class ProjectionTests(unittest.TestCase):
    def test_public_fields_canonical_code_and_address(self):
        root, leaf, _ = synthetic_certs("100.64.0.8")
        bytes_ = public_pair("100.64.0.8", root.public_bytes(serialization.Encoding.DER),
                             leaf.public_bytes(serialization.Encoding.DER))
        obj = json.loads(bytes_)
        self.assertEqual(set(obj), {"host", "leafSHA256", "port", "purpose", "rootDER", "version"})
        self.assertEqual(obj["purpose"], "sl.remote.view")
        self.assertEqual(obj["port"], PORT)
        self.assertEqual(bytes_, json.dumps(obj, separators=(",", ":"), sort_keys=True).encode("ascii"))
        self.assertEqual(computer_confirmation_code(bytes_), sha256(bytes_).hexdigest()[:12])
        self.assertNotIn(b"PRIVATE KEY", bytes_)

    def test_reject_wrong_actual_san_and_other_purpose_ca(self):
        for named, advertised in ((ROOT_NAME, "100.64.0.9"), ("SL Content Update Root", "100.64.0.8")):
            root, leaf, _ = synthetic_certs("100.64.0.8", named)
            with self.assertRaises(ValueError):
                public_pair(advertised, root.public_bytes(serialization.Encoding.DER), leaf.public_bytes(serialization.Encoding.DER))
        root, leaf, _ = synthetic_certs("127.0.0.1")
        with self.assertRaises(ValueError):
            public_pair("127.0.0.1", root.public_bytes(serialization.Encoding.DER), leaf.public_bytes(serialization.Encoding.DER))
        other_root, _, _ = synthetic_certs("100.64.0.8")
        _, right_leaf, _ = synthetic_certs("100.64.0.8")
        with self.assertRaises(ValueError):
            public_pair("100.64.0.8", other_root.public_bytes(serialization.Encoding.DER), right_leaf.public_bytes(serialization.Encoding.DER))

    def test_recheck_binds_existing_phone_owner_device_and_actual_adapter(self):
        local, phone, stable = "100.64.0.8", "100.64.0.9", "synthetic-owned-phone"
        binding = Binding(local, PORT, phone, "sample")
        approved = ApprovedPhone(sha256(stable.encode()).hexdigest(), 999)
        device = dict(OS="iOS", UserID=999, ID=stable, Online=True, TailscaleIPs=[phone])
        status = dict(BackendState="Running", Self=dict(Online=True, UserID=999, TailscaleIPs=[local]),
                      Peer={"fake":device})
        node = dict(StableID=stable, User=999, Addresses=[phone+"/32"])
        self.assertTrue(approved.recognizes(binding, status, {"Node":node}, local))
        self.assertFalse(approved.recognizes(binding, status, {"Node":node}, "100.64.0.10"))
        for fields in [dict(User=1000), dict(StableID="other"), dict(Addresses=["100.64.0.10/32"])]:
            self.assertFalse(approved.recognizes(binding, status, {"Node":node|fields}, local))
        device["Online"] = False
        self.assertFalse(approved.recognizes(binding, status, {"Node":node}, local))
        device["Online"] = True
        device["OS"] = "linux"
        self.assertFalse(approved.recognizes(binding, status, {"Node":node}, local))
        with self.assertRaises(ValueError):
            PrivateViewer(binding, lambda: True, lambda _: True, lambda _: b"None")

    def test_live_ctor_rejects_lan_loopback_and_content_update_port(self):
        for b in [Binding("0.0.0.0", PORT, "100.70.0.8", "fake"),
                  Binding("100.70.0.1", 18754, "100.70.0.8", "fake"),
                  Binding("100.70.0.1", PORT, "100.70.0.1", "fake"),
                  Binding("100.70.0.1", PORT, "192.168.0.2", "fake")]:
            with self.assertRaises(ValueError):
                PrivateViewer(b, lambda: True, lambda _: True, lambda _: b"None")


class StreamTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="SL-Wss-v1-")
        self.addCleanup(self.temp.cleanup)
        p = Path(self.temp.name)
        root, leaf, key = synthetic_certs()
        root_pem = root.public_bytes(serialization.Encoding.PEM)
        (p / "chain.pem").write_bytes(leaf.public_bytes(serialization.Encoding.PEM) + root_pem)
        (p / "key.pem").write_bytes(key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8,
                                                     serialization.NoEncryption()))
        self.server_tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        self.server_tls.minimum_version = ssl.TLSVersion.TLSv1_2
        self.server_tls.load_cert_chain(p / "chain.pem", p / "key.pem")
        self.client_tls = ssl.create_default_context(cadata=root_pem.decode("ascii"))
        self.client = ClientSession()
        self.addAsyncCleanup(self.client.close)
        self.frames = []
        self.identity = True
        self.selection = True
        self.oversize = False

    async def open(self, *, enabled=True, phone="127.0.0.1", use_tls=True, windows=None):
        bound = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        bound.bind(("127.0.0.1", 0))
        self.addCleanup(bound.close)
        port = bound.getsockname()[1]
        if port < 30000:
            self.skipTest("platform did not choose a high port")
        async def identity():
            return self.identity
        def selected(source):
            return self.selection and source == "fixture-one"
        async def next_frame(source):
            self.frames.append(source)
            if self.oversize:
                return b"\xff\xd8" + bytes(MAX_FRAME) + b"\xff\xd9"
            return jpeg((len(self.frames)*13 % 250, 89, 131))
        binding = Binding("127.0.0.1", port, phone, "fixture-one")
        if windows is None:
            service = PrivateViewer(binding, identity, selected, next_frame, fixture=True)
        else:
            from sl_window_picker import WindowViewer
            service = WindowViewer(binding, identity, selected, windows, fixture=True)
        if enabled:
            service.open_for_viewing()
        runner = web.AppRunner(service.app(), shutdown_timeout=0.5)
        await runner.setup()
        self.addAsyncCleanup(runner.cleanup)
        await web.SockSite(runner, bound, ssl_context=self.server_tls if use_tls else None).start()
        self.url = f"{'wss' if use_tls else 'ws'}://127.0.0.1:{port}"
        return service

    def connect(self, *, path=PATH, headers=None, subprotocols=(PROTOCOL,), context=None):
        return self.client.ws_connect(self.url + path, headers=headers, protocols=subprotocols,
                                      ssl=self.client_tls if context is None else context,
                                      timeout=ClientWSTimeout(ws_receive=3, ws_close=1))

    async def test_three_changing_frames_exact_ack_only_and_no_buffer_ahead(self):
        await self.open()
        out = []
        async with self.connect() as ws:
            self.assertEqual(ws.protocol, PROTOCOL)
            for i in range(3):
                event = await ws.receive()
                self.assertEqual(event.type, WSMsgType.BINARY)
                with Image.open(io.BytesIO(event.data)) as image:
                    self.assertEqual(image.size, (64, 48))
                out.append(event.data)
                await asyncio.sleep(.14)
                self.assertEqual(len(self.frames), i + 1)
                if i < 2:
                    await ws.send_str(ACK)
            await ws.close()
        self.assertEqual(len(set(out)), 3)
        self.assertEqual(set(self.frames), {"fixture-one"})

    async def test_window_catalog_select_refresh_switch_and_revoke(self):
        class Art:
            def __init__(self, title, color):
                self.title, self.color = title, color
                self.minimized = True

            def describe(self):
                return dict(title=self.title, app="Example", minimized=self.minimized)

            def restore(self):
                self.minimized = False

            def frame(self):
                return jpeg(self.color)

        red, blue = Art("红", "red"), Art("蓝", "blue")
        service = await self.open(windows=[red, blue])
        with self.assertRaises(WSServerHandshakeError):
            async with self.connect():
                pass
        async with self.connect(subprotocols=(service.protocol,)) as ws:
            rows = await ws.receive_json()
            self.assertEqual([r["title"] for r in rows], ["红", "蓝"])
            self.assertTrue(red.minimized and blue.minimized)
            await ws.send_str("windows")
            updated = await ws.receive_json()
            self.assertNotEqual(rows[0]["id"], updated[0]["id"])
            await ws.send_str(updated[1]["id"])
            self.assertEqual(await ws.receive_bytes(), blue.frame())
            self.assertTrue(red.minimized and not blue.minimized)
            await ws.send_str(ACK)
            self.assertEqual(await ws.receive_bytes(), blue.frame())
            await ws.send_str("windows")
            updated = await ws.receive_json()
            await ws.send_str(updated[0]["id"])
            self.assertEqual(await ws.receive_bytes(), red.frame())
            self.selection = False
            await ws.send_str("windows")
            self.assertIn((await ws.receive()).type, (WSMsgType.CLOSED, WSMsgType.CLOSE, WSMsgType.CLOSING))

    async def test_window_catalog_rejects_unlisted_handle(self):
        from sl_window_picker import Window
        service = await self.open(windows=[Window(0, 0, "Closed")])
        async with self.connect(subprotocols=(service.protocol,)) as ws:
            self.assertEqual(await ws.receive_json(), [])
            await ws.send_str("257")
            self.assertIn((await ws.receive()).type, (WSMsgType.CLOSED, WSMsgType.CLOSE))

    async def test_default_off_and_denies_fake_forwarding(self):
        await self.open(enabled=False)
        with self.assertRaises(WSServerHandshakeError) as ctx:
            async with self.connect(headers={"X-Forwarded-For": "127.0.0.1"}):
                pass
        self.assertEqual(ctx.exception.status, 403)
        self.assertEqual(self.frames, [])

    async def test_socket_peer_not_request_claim(self):
        await self.open(phone="127.0.0.2")
        with self.assertRaises(WSServerHandshakeError) as ctx:
            async with self.connect(headers={"X-Forwarded-For": "127.0.0.2"}):
                pass
        self.assertEqual(ctx.exception.status, 403)
        self.assertEqual(self.frames, [])

    async def test_identity_denied_even_over_valid_tls(self):
        self.identity = False
        await self.open()
        with self.assertRaises(WSServerHandshakeError) as ctx:
            async with self.connect():
                pass
        self.assertEqual(ctx.exception.status, 403)
        self.assertEqual(self.frames, [])

    async def test_wrong_origin_route_protocol_and_host_get_no_frame(self):
        await self.open()
        variants = [(PATH, {"Origin":"https://outside.invalid"}, (PROTOCOL,), 403),
                    (PATH, {"Host":"127.0.0.1:18754"}, (PROTOCOL,), 403),
                    (PATH + '?p=test', None, (PROTOCOL,), 403),
                    (PATH, None, (), 403), ("/live", None, (PROTOCOL,), 404)]
        for path, headers, subprotocols, result in variants:
            with self.assertRaises(WSServerHandshakeError) as ctx:
                async with self.connect(path=path, headers=headers, subprotocols=subprotocols):
                    pass
            self.assertEqual(ctx.exception.status, result)
        self.assertEqual(self.frames, [])

    async def test_wrong_manual_event_closes_instead_of_processing_input(self):
        await self.open()
        async with self.connect() as ws:
            self.assertEqual((await ws.receive()).type, WSMsgType.BINARY)
            await ws.send_str('["tap",0.5,0.5]')
            self.assertIn((await ws.receive()).type, (WSMsgType.CLOSED, WSMsgType.CLOSE))
        self.assertEqual(len(self.frames), 1)

    async def test_revoke_while_waiting_for_ack_and_no_silent_reenable(self):
        service = await self.open()
        async with self.connect() as ws:
            self.assertEqual((await ws.receive()).type, WSMsgType.BINARY)
            self.identity = False
            self.assertIn((await ws.receive()).type, (WSMsgType.CLOSED, WSMsgType.CLOSE, WSMsgType.ERROR))
        self.identity = True
        self.assertTrue(service.retired)
        self.assertFalse(service.active)
        with self.assertRaises(RuntimeError):
            service.open_for_viewing()

    async def test_manual_stop_and_concurrent_session_denied(self):
        service = await self.open()
        async with self.connect() as ws:
            self.assertEqual((await ws.receive()).type, WSMsgType.BINARY)
            with self.assertRaises(WSServerHandshakeError) as ctx:
                async with self.connect():
                    pass
            self.assertEqual(ctx.exception.status, 409)
            service.stop()
            self.assertIn((await ws.receive()).type, (WSMsgType.CLOSED, WSMsgType.CLOSE, WSMsgType.ERROR))

    async def test_selection_lost_between_frames_never_falls_back_to_other_source(self):
        await self.open()
        async with self.connect() as ws:
            self.assertEqual((await ws.receive()).type, WSMsgType.BINARY)
            self.selection = False
            await ws.send_str(ACK)
            self.assertIn((await ws.receive()).type, (WSMsgType.CLOSED, WSMsgType.CLOSE, WSMsgType.ERROR))
        self.assertEqual(self.frames, ["fixture-one"])

    async def test_oversize_frame_is_not_forwarded(self):
        self.oversize = True
        await self.open()
        async with self.connect() as ws:
            self.assertIn((await ws.receive()).type, (WSMsgType.CLOSED, WSMsgType.CLOSE))

    async def test_unknown_certificate_not_trusted_and_no_frame(self):
        await self.open()
        with self.assertRaises(ssl.SSLCertVerificationError):
            async with self.connect(context=ssl.create_default_context()):
                pass
        self.assertEqual(self.frames, [])

    async def test_ws_without_encryption_denied(self):
        await self.open(use_tls=False)
        with self.assertRaises(WSServerHandshakeError) as ctx:
            async with self.connect():
                pass
        self.assertEqual(ctx.exception.status, 403)
        self.assertEqual(self.frames, [])


if __name__ == "__main__":
    unittest.main(verbosity=2)
