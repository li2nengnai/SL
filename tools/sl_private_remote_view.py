"""View-only private WSS application component. No startup, capture, input, or discovery."""
from __future__ import annotations

import asyncio
import datetime as dt
import ipaddress
import json
from base64 import b64encode
from collections.abc import Awaitable, Callable
from dataclasses import dataclass
from hashlib import sha256

from aiohttp import WSMsgType, web
from cryptography import x509
from cryptography.exceptions import InvalidSignature
from cryptography.x509.oid import ExtendedKeyUsageOID, NameOID

PATH = "/sl-remote/view/v1"
PROTOCOL = "sl.remote.view.v1"
PURPOSE = "sl.remote.view"
PORT = 18756
ROOT_NAME = "SL Private Remote Viewing Root"
MAX_FRAME = 512 * 1024
ACK = '["ack"]'
TAILNET = ipaddress.IPv4Network("100.64.0.0/10")


def tailnet_ip(text: str) -> bool:
    try:
        return isinstance(text, str) and ipaddress.IPv4Address(text) in TAILNET
    except ValueError:
        return False


def public_pair(host: str, root_der: bytes, leaf_der: bytes) -> bytes:
    """No keys are accepted. This neither binds a listener nor sends pairing data."""
    if not tailnet_ip(host) or not 128 <= len(root_der) <= 2500 or not 128 <= len(leaf_der) <= 2500:
        raise ValueError("invalid remote public material")
    root = x509.load_der_x509_certificate(root_der)
    leaf = x509.load_der_x509_certificate(leaf_der)
    name = root.subject.get_attributes_for_oid(NameOID.COMMON_NAME)
    now = dt.datetime.now(dt.timezone.utc)
    if len(name) != 1 or name[0].value != ROOT_NAME or not all(
        c.not_valid_before_utc <= now < c.not_valid_after_utc for c in (root, leaf)
    ):
        raise ValueError("incorrect or expired remote certificates")
    if not root.extensions.get_extension_for_class(x509.BasicConstraints).value.ca:
        raise ValueError("remote root is not an anchor")
    if leaf.extensions.get_extension_for_class(x509.BasicConstraints).value.ca:
        raise ValueError("remote leaf cannot be an anchor")
    if not root.extensions.get_extension_for_class(x509.KeyUsage).value.key_cert_sign:
        raise ValueError("remote root is not approved to issue certificates")
    names = leaf.extensions.get_extension_for_class(x509.SubjectAlternativeName).value
    if list(names) != [x509.IPAddress(ipaddress.IPv4Address(host))]:
        raise ValueError("leaf must identify only the approved Tailnet IP")
    if list(leaf.extensions.get_extension_for_class(x509.ExtendedKeyUsage).value) != [ExtendedKeyUsageOID.SERVER_AUTH]:
        raise ValueError("leaf is not dedicated to the TLS server")
    try:
        root.verify_directly_issued_by(root)
        leaf.verify_directly_issued_by(root)
    except InvalidSignature:
        raise ValueError("remote certificate chain does not match") from None
    projection = dict(host=host, leafSHA256=sha256(leaf_der).hexdigest(), port=PORT, purpose=PURPOSE,
                      rootDER=b64encode(root_der).decode("ascii"), version=1)
    return json.dumps(projection, ensure_ascii=True, separators=(",", ":"), sort_keys=True).encode("ascii")


def computer_confirmation_code(public_bytes: bytes) -> str:
    """Only the trusted local UI should display this, independently of the file."""
    return sha256(public_bytes).hexdigest()[:12]


@dataclass(frozen=True)
class Binding:
    local: str
    port: int
    phone: str
    source_id: str


@dataclass(frozen=True)
class ApprovedPhone:
    """Immutable ticket derived locally from the already verified sharing configuration."""
    stable_id_sha256: str
    owner_id: int

    def recognizes(self, binding: Binding, status: dict, whois: dict, interface_ipv4: str) -> bool:
        if (len(self.stable_id_sha256) != 64
            or any(c not in "0123456789abcdef" for c in self.stable_id_sha256)
            or type(self.owner_id) is not int or self.owner_id <= 0):
            return False
        try:
            me = status["Self"]
            if (status["BackendState"] != "Running" or me["Online"] is not True
                or me["UserID"] != self.owner_id or interface_ipv4 != binding.local
                or binding.local not in me["TailscaleIPs"]):
                return False
            same_phone = [
                peer for peer in status["Peer"].values()
                if peer["OS"] == "iOS" and peer["UserID"] == self.owner_id
                and sha256(peer["ID"].encode("utf-8")).hexdigest() == self.stable_id_sha256
            ]
            if len(same_phone) != 1:
                return False
            phone = same_phone[0]
            node = whois["Node"]
            return (
                phone["Online"] is True and not phone.get("Expired")
                and binding.phone in phone["TailscaleIPs"]
                and node["StableID"] == phone["ID"] and node["User"] == self.owner_id
                and binding.phone + "/32" in node["Addresses"]
            )
        except (KeyError, AttributeError, TypeError, ValueError):
            return False


class PrivateViewer:
    """The caller must own the verified binding, local consent and one selected source.

    The live profile cannot be constructed with another port, LAN, wildcard or loopback.
    Explicit fixture mode allows only a loopback bind and a loopback peer.
    """
    protocol = PROTOCOL
    frame_pause = 0.10

    def __init__(self, binding: Binding, identity: Callable[[], Awaitable[bool | tuple[dict, dict, str]]],
                 selected: Callable[[str], bool], capture: Callable[[str], Awaitable[bytes]],
                 *, fixture: bool = False, approved_phone: ApprovedPhone | None = None):
        if fixture:
            if binding.local != "127.0.0.1" or binding.phone not in ("127.0.0.1", "127.0.0.2") or not 30000 <= binding.port <= 65535:
                raise ValueError("fixture only supports high loopback ports")
        elif not tailnet_ip(binding.local) or not tailnet_ip(binding.phone) or binding.local == binding.phone or binding.port != PORT:
            raise ValueError("expected the dedicated private binding")
        if not fixture and not isinstance(approved_phone, ApprovedPhone):
            raise ValueError("the locally verified original phone is required")
        if fixture and approved_phone is not None:
            raise ValueError("fixtures cannot be passed real approval material")
        if not binding.source_id or len(binding.source_id) > 128:
            raise ValueError("expected one explicit source")
        self.binding = binding
        self.identity = identity
        self.approved_phone = approved_phone
        self.selected = selected
        self.capture = capture
        self.active = False
        self.retired = False
        self.transport = None

    def app(self) -> web.Application:
        result = web.Application(client_max_size=1024)
        result.router.add_get(PATH, self.view, allow_head=False)
        result.on_shutdown.append(self._shutdown)
        return result

    def open_for_viewing(self) -> None:
        """Only an explicit action on this computer may invoke this."""
        if self.active or self.retired:
            raise RuntimeError("a new local sharing approval is required")
        self.active = True

    def stop(self) -> None:
        self.active = False
        self.retired = True
        self._abort()

    async def _shutdown(self, _app) -> None:
        self.stop()

    def _selected(self) -> bool:
        if not self.active:
            return False
        try:
            return self.selected(self.binding.source_id) is True
        except Exception:
            return False

    def _abort(self) -> None:
        if self.transport is not None:
            self.transport.abort()

    async def _identity_ok(self) -> bool:
        try:
            if not self._selected():
                return False
            evidence = await asyncio.wait_for(self.identity(), 2.5)
            if not self._selected():
                return False
            if self.approved_phone is None:
                return evidence is True
            return (
                isinstance(evidence, tuple) and len(evidence) == 3
                and self.approved_phone.recognizes(self.binding, *evidence)
            )
        except Exception:
            return False

    async def _source(self, ws):
        return self.binding.source_id

    async def view(self, request: web.Request) -> web.StreamResponse:
        transport = request.transport
        peer = transport.get_extra_info("peername") if transport else None
        local = transport.get_extra_info("sockname") if transport else None
        authority = f"{self.binding.local}:{self.binding.port}"
        if (request.raw_path != PATH or not transport or not transport.get_extra_info("ssl_object")
                or not peer or peer[0] != self.binding.phone or not local or local[:2] != (self.binding.local, self.binding.port)
                or request.headers.getall("Host", []) != [authority]
                or request.headers.getall("Origin", []) not in ([], [f"https://{authority}"])
                or request.headers.getall("Sec-WebSocket-Protocol", []) != [self.protocol]
                or not await self._identity_ok()):
            raise web.HTTPForbidden()
        if self.transport is not None:
            raise web.HTTPConflict()
        self.transport = transport
        ws = web.WebSocketResponse(protocols=(self.protocol,), compress=False, max_msg_size=32,
                                   timeout=1, heartbeat=None)
        guard = None
        try:
            await asyncio.wait_for(ws.prepare(request), 2)
            guard = asyncio.create_task(self._guard())
            source = await self._source(ws)
            while source is not None and self._selected() and not ws.closed and not transport.is_closing():
                frame = await asyncio.wait_for(self.capture(source), 2)
                if not self._selected() or transport.is_closing():
                    break
                if (type(frame) is not bytes or not 4 <= len(frame) <= MAX_FRAME
                    or not frame.startswith(b"\xff\xd8") or not frame.endswith(b"\xff\xd9")):
                    break
                await asyncio.wait_for(ws.send_bytes(frame), 2)
                reply = await ws.receive(timeout=2)
                if self.protocol != PROTOCOL and reply.type == WSMsgType.TEXT and reply.data == "windows":
                    source = await self._source(ws)
                    continue
                if reply.type != WSMsgType.TEXT or reply.data != ACK:
                    break
                await asyncio.sleep(self.frame_pause)
        except (TimeoutError, OSError, RuntimeError):
            pass
        finally:
            if not self._selected():
                self.stop()
            if guard:
                guard.cancel()
                await asyncio.gather(guard, return_exceptions=True)
            try:
                await ws.close()
            finally:
                if self.transport is transport:
                    self.transport = None
        return ws

    async def _guard(self) -> None:
        while self.transport is not None:
            await asyncio.sleep(1)
            if not await self._identity_ok():
                # Require a new explicit local approval, even if identity later recovers.
                self.stop()
                return
