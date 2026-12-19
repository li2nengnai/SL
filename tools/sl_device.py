"""Local Windows companion for the existing private SL bridge and Taildrop."""
import hashlib
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
from zipfile import ZipFile

import sl_bridge_build8_focus as focus
import sl_bridge_build7_compat as legacy
import sl_content_release as content
import sl_private_ipa as strict

ROOT = Path(__file__).resolve().parents[1]
SETTINGS = ROOT / ".local/sl-device.json"
BUILD8 = "eb65d3f2784b8df69d550a79b701fea05bbaf498490fe3ca6dcf02a5e0f68cca"
PWSH = Path(r"C:\Program Files\PowerShell\7\pwsh.exe")
LOGIN = Path(r"E:\SL-Resident-RealCandidate-20261219-baa45ed6\SLLoginEntry.ps1")
LOGIN_SHA = "9f7495012f6203c5b9409281b2e72c81e6d31064ec10aecade62234c93ec814a"


class Notice(Exception):
    pass


def command(*args, timeout=10):
    return subprocess.run(args, capture_output=True, timeout=timeout, check=True,
                          creationflags=subprocess.CREATE_NO_WINDOW).stdout.decode("utf-8", "replace")


def phone_address(state, phone_id, *, require_online=True):
    me = state["Self"]
    if state["BackendState"] != "Running" or not me["Online"]:
        raise Notice("电脑的 Tailscale 未连接，请先打开它。")
    for peer in state["Peer"].values():
        if (peer["OS"] == "iOS" and me["UserID"] == peer["UserID"] and
                hashlib.sha256(peer["ID"].encode()).hexdigest() == phone_id):
            if peer.get("Expired") or (require_online and not peer["Online"]):
                raise Notice("这台 iPhone 离线，请打开手机的 Tailscale 并连接。")
            return next(ip for ip in peer["TailscaleIPs"] if ip.startswith("100."))
    raise Notice("未找到绑定的 iPhone。不会改配对或发往其他设备。")


def phone(settings):
    state = json.loads(command(settings["tailscale"], "status", "--json"))
    return phone_address(state, settings["phone"]), state["Self"]["TailscaleIPs"]


def check_link(settings, recover=False):
    addr, local = phone(settings)
    ps = r"""[Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners() |
        Where-Object Port -eq 18754 | ForEach-Object { $_.Address.ToString() }"""
    listeners = command(PWSH, "-NoProfile", "-Command", ps).splitlines()
    listening = bool(set(local).intersection(listeners))
    if recover and not listeners:
        if strict.hash_file(LOGIN) != LOGIN_SHA:
            raise Notice("原登录入口已变更，未启动。请核对 SL 电脑服务。")
        subprocess.Popen([PWSH, "-NoLogo", "-NoProfile", "-NonInteractive", "-WindowStyle",
                          "Hidden", "-File", LOGIN], creationflags=subprocess.CREATE_NO_WINDOW,
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        ping = command(settings["tailscale"], "ping", "--c=2", "--timeout=3s", addr)
    except subprocess.CalledProcessError as error:
        ping = error.stdout.decode("utf-8", "replace")
    replies = [s for s in ping.splitlines() if s.startswith("pong from ")]
    if not listening:
        return "电脑更新未监听。请稍候再检查，或点「恢复连接」。"
    if not replies:
        return "服务在监听，但手机未响应。请检查两端 Tailscale 或切换网络。"
    route = "中继" if "DERP" in replies[-1] or "peer-relay" in replies[-1] else "直连"
    latency = replies[-1].rsplit(" in ", 1)[-1] if " in " in replies[-1] else ""
    return f"电脑服务已监听   ·   手机{route}   {latency}\n可在 SL 点「从电脑更新」。"


def unpack(source):
    if source.suffix.lower() == ".ipa":
        raw = content.read_bytes(source, legacy.MAX_OUTPUT)
        sha = content.read_bytes(Path(str(source) + ".sha256"), 256)
    else:
        name = strict.IPA
        with ZipFile(source) as archive:
            if (sorted(archive.namelist()) != [name, name+".sha256"] or
                    archive.getinfo(name).file_size > legacy.MAX_OUTPUT or
                    archive.getinfo(name+".sha256").file_size > 256):
                raise Notice("请选择 SL 私有构建的原始 ZIP，内含 IPA 和 .sha256。")
            raw, sha = archive.read(name), archive.read(name+".sha256")
    digest = hashlib.sha256(raw).hexdigest()
    if not sha.split() or sha.split()[0] != digest.encode():
        raise Notice("IPA 的 SHA-256 不符，请重新下载原包。")
    return raw, digest


def prepare(source, settings):
    raw, digest = unpack(source)
    cache = Path(settings["cache"])
    with TemporaryDirectory(dir=cache) as temp:
        ipa = Path(temp) / strict.IPA
        ipa.write_bytes(raw)
        with ZipFile(ipa) as bundle:
            if bundle.getinfo(strict.PLIST).file_size > focus.MAX_PLIST:
                raise Notice("包内版本信息异常。")
            _, build = content.base_info(bundle.read(strict.PLIST))
        if build < 8 or (build == 8 and digest != BUILD8):
            raise Notice("仅接受已核验的 Build 8 或更新的 SL 包。")
        # Use the pinned LF bytes from Git even on CRLF Windows checkouts.
        config = Path(temp) / "SLContent.plist"
        config.write_bytes((ROOT / legacy.CONFIG).read_bytes().replace(b"\r\n", b"\n"))
        ssl = settings["openssl"]
        trust, packet = focus.checked_source(ROOT / legacy.SOURCE, config, ssl)
        focus.verified(ipa, trust, packet, ssl, digest, build=build)
        target = cache / f"SL-Build{build}-{digest[:12]}.ipa"
        if not target.exists():
            ipa.rename(target)
        if strict.hash_file(target) != digest:
            raise Notice("本地副本校验失败。原包未改。")
        receipt = Path(str(target) + ".sha256")
        if not receipt.exists():
            content.write_new(receipt, f"{digest}  {target.name}\n".encode("ascii"))
        return target, build, digest


def latest(settings):
    copies = Path(settings["cache"]).glob("SL-Build*-*.ipa")
    return max(copies, key=lambda p: int(p.name.split("-")[1][5:]), default=Path(settings["initial"]))


def send(package, settings):
    path, build, digest = package
    if strict.hash_file(path) != digest:
        raise Notice("文件已变化，请重新选包。")
    ts = settings["tailscale"]
    addr, _ = phone(settings)
    targets = command(ts, "file", "cp", "--targets")
    if not any(line.split()[:1] == [addr] for line in targets.splitlines()):
        raise Notice("这台手机暂不可接收。请打开 Tailscale，确认 Taildrop 可用。")
    command(ts, "file", "cp", "--update-interval=0", str(path), addr + ":", timeout=300)
    return f"Build {build} 已传送。请在 iPhone 的 Tailscale 接收，用原全能签覆盖安装。"
