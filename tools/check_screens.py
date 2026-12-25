"""Stdlib-only screenshot regression gate for SL simulator captures."""
import math
from pathlib import Path
import struct
import sys
import zlib

EXPECTED_SIZE = (1179, 2556)


def _paeth(a: int, b: int, c: int) -> int:
    p = a + b - c
    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    return b if pb <= pc else c


def decode_png(path: Path):
    raw = path.read_bytes()
    if raw[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError(f"Not a PNG: {path}")
    pos = 8
    width = height = bit_depth = color_type = 0
    idat = bytearray()
    while pos < len(raw):
        length = struct.unpack(">I", raw[pos:pos + 4])[0]
        ctype = raw[pos + 4:pos + 8]
        chunk = raw[pos + 8:pos + 8 + length]
        pos += 12 + length
        if ctype == b"IHDR":
            width, height, bit_depth, color_type, _, _, _ = struct.unpack(">IIBBBBB", chunk)
        elif ctype == b"IDAT":
            idat.extend(chunk)
        elif ctype == b"IEND":
            break
    if bit_depth != 8 or color_type not in (2, 6):
        raise ValueError(f"Unsupported PNG format depth={bit_depth} color={color_type} in {path}")
    bpp = 3 if color_type == 2 else 4
    stride = width * bpp
    data = zlib.decompress(bytes(idat))
    out = bytearray(height * stride)
    for y in range(height):
        filt = data[y * (stride + 1)]
        row = bytearray(data[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
        prev_off = (y - 1) * stride
        cur_off = y * stride
        if filt == 1:
            for i in range(bpp, stride):
                row[i] = (row[i] + row[i - bpp]) & 0xFF
        elif filt == 2 and y > 0:
            for i in range(stride):
                row[i] = (row[i] + out[prev_off + i]) & 0xFF
        elif filt == 3:
            for i in range(stride):
                left = row[i - bpp] if i >= bpp else 0
                up = out[prev_off + i] if y > 0 else 0
                row[i] = (row[i] + ((left + up) >> 1)) & 0xFF
        elif filt == 4:
            for i in range(stride):
                left = row[i - bpp] if i >= bpp else 0
                up = out[prev_off + i] if y > 0 else 0
                ul = out[prev_off + i - bpp] if (y > 0 and i >= bpp) else 0
                row[i] = (row[i] + _paeth(left, up, ul)) & 0xFF
        out[cur_off:cur_off + stride] = row
    return width, height, bpp, out


def region_stats(width: int, bpp: int, buf: bytearray, box, step: int = 4):
    x0, y0, x1, y1 = box
    stride = width * bpp
    vals = []
    for y in range(y0, y1, step):
        row = y * stride
        for x in range(x0, x1, step):
            p = row + x * bpp
            vals.append(0.299 * buf[p] + 0.587 * buf[p + 1] + 0.114 * buf[p + 2])
    n = max(1, len(vals))
    mean = sum(vals) / n
    var = sum((v - mean) ** 2 for v in vals) / n
    return mean, math.sqrt(var)


def region_mad(width: int, bpp: int, a: bytearray, b: bytearray, box, step: int = 6) -> float:
    x0, y0, x1, y1 = box
    stride = width * bpp
    total = 0.0
    count = 0
    for y in range(y0, y1, step):
        row = y * stride
        for x in range(x0, x1, step):
            p = row + x * bpp
            la = 0.299 * a[p] + 0.587 * a[p + 1] + 0.114 * a[p + 2]
            lb = 0.299 * b[p] + 0.587 * b[p + 1] + 0.114 * b[p + 2]
            total += abs(la - lb)
            count += 1
    return total / max(1, count)


def check_panel_glass(width: int, height: int, bpp: int, buf: bytearray, label: str, detent: str = "medium"):
    """Reject both opaque solid-shell sheets and flat opaque solid cards."""
    if detent == "tall":
        # .fraction(0.84) sheet (options): upper card interior vs side clear-shell gutter
        card_box = (int(width * 0.14), int(height * 0.30), int(width * 0.86), int(height * 0.44))
        gap_box = (int(width * 0.01), int(height * 0.30), int(width * 0.04), int(height * 0.72))
    else:
        # .medium sheet (spaces): card interior vs lower clear-shell gap below cards
        card_box = (int(width * 0.14), int(height * 0.58), int(width * 0.86), int(height * 0.70))
        gap_box = (int(width * 0.14), int(height * 0.83), int(width * 0.86), int(height * 0.94))
    card_mean, card_std = region_stats(width, bpp, buf, card_box, step=3)
    gap_mean, gap_std = region_stats(width, bpp, buf, gap_box, step=3)
    if gap_std < 0.6:
        raise AssertionError(f"{label}: solid-shell regression detected (gap_std={gap_std:.2f} < 0.6)")
    if card_std < 0.6:
        raise AssertionError(f"{label}: solid-card regression detected (card_std={card_std:.2f} < 0.6)")
    return card_mean, card_std, gap_mean, gap_std


def content_stats(width, height, bpp, buf):
    # Exclude the status bar and home indicator even on a blank launch screen.
    return region_stats(width, bpp, buf, (40, 210, width - 40, height - 150), step=8)


def check_study_screen(width: int, height: int, bpp: int, buf: bytearray, home_buf: bytearray | None, label: str):
    """Reject blank captures and fallback-to-Home cloud captures on study routes."""
    mean, std = content_stats(width, height, bpp, buf)
    if std <= 2.0:
        raise AssertionError(f"{label}: blank or uniform capture (mean={mean:.1f}, std={std:.2f})")
    if mean < 210.0:
        raise AssertionError(f"{label}: expected bright paper study screen, got mean={mean:.1f} (< 210.0)")
    mad = None
    if home_buf is not None:
        mad = region_mad(width, bpp, buf, home_buf, (40, 210, width - 40, height - 150), step=8)
        if mad < 30.0:
            raise AssertionError(f"{label}: looks like Home cloud fallback (mad_vs_home={mad:.2f} < 30.0)")
    return mean, std, mad


def self_test():
    blank = bytearray([255]) * (240 * 600 * 3)
    blank[:150 * 240 * 3] = bytes(150 * 240 * 3)
    assert content_stats(240, 600, 3, blank)[1] == 0
    # Study screen gate: warm-paper study vs dark cloud Home fallback
    sw, sh, sbpp = 240, 600, 3
    home_sim = bytearray(sw * sh * sbpp)
    study_sim = bytearray(sw * sh * sbpp)
    for y in range(sh):
        for x in range(sw):
            p = (y * sw + x) * sbpp
            hv = int(178 + 45 * math.sin(x * 0.07) * math.cos(y * 0.05))
            hv = max(0, min(255, hv))
            home_sim[p:p + 3] = bytes((hv, hv, hv))
            if 260 <= y <= 290 and 60 <= x <= 180:
                study_sim[p:p + 3] = b"\x22\x22\x22"
            else:
                study_sim[p:p + 3] = b"\xfa\xf9\xf6"
    check_study_screen(sw, sh, sbpp, study_sim, home_sim, "synthetic-study-good")
    for label, bad in (("synthetic-study-blank", blank), ("synthetic-study-home-fallback", home_sim)):
        try:
            check_study_screen(sw, sh, sbpp, bad, home_sim, label)
            raise RuntimeError(f"Self-test failed: {label} was not rejected")
        except AssertionError:
            pass
    w, h, bpp = 120, 240, 3
    # 1) Textured glass shell + textured glass card -> PASS
    good = bytearray(w * h * bpp)
    for y in range(h):
        for x in range(w):
            p = (y * w + x) * bpp
            v = int(24 + 28 * math.sin(x * 0.12) * math.cos(y * 0.08) + (18 if 135 <= y <= 175 else 0))
            v = max(0, min(255, v))
            good[p:p + 3] = bytes((v, v, v))
    check_panel_glass(w, h, bpp, good, "synthetic-good", detent="medium")

    # 2) Solid shell (flat gap) -> MUST FAIL
    solid_shell = bytearray(good)
    for y in range(int(h * 0.80), h):
        for x in range(w):
            p = (y * w + x) * bpp
            solid_shell[p:p + 3] = b"\x22\x22\x22"
    try:
        check_panel_glass(w, h, bpp, solid_shell, "synthetic-solid-shell", detent="medium")
        raise RuntimeError("Self-test failed: solid-shell counterexample was not rejected")
    except AssertionError:
        pass

    # 3) Clear shell + flat solid card -> MUST FAIL
    solid_card = bytearray(good)
    for y in range(int(h * 0.56), int(h * 0.72)):
        for x in range(w):
            p = (y * w + x) * bpp
            solid_card[p:p + 3] = b"\x28\x28\x28"
    try:
        check_panel_glass(w, h, bpp, solid_card, "synthetic-solid-card", detent="medium")
        raise RuntimeError("Self-test failed: solid-card counterexample was not rejected")
    except AssertionError:
        pass
    print("Self-test PASS (good glass accepted; solid-shell and solid-card rejected)")


def main():
    if "--self-test" in sys.argv:
        self_test()
        return
    if sys.argv[1] == "--ready":
        w, h, bpp, buf = decode_png(Path(sys.argv[2]))
        if len(sys.argv) >= 4:
            hw, hh, hbpp, hbuf = decode_png(Path(sys.argv[3]))
            if (w, h, bpp) != (hw, hh, hbpp):
                sys.exit(1)
            try:
                check_study_screen(w, h, bpp, buf, hbuf, Path(sys.argv[2]).name)
            except AssertionError:
                sys.exit(1)
            sys.exit(0)
        _, std = content_stats(w, h, bpp, buf)
        sys.exit(0 if std > 2.0 else 1)
    root = Path(sys.argv[1])
    required = [
        "home.png", "cloud.png", "night.png",
        "practice.png", "cards.png", "exam.png", "knowledge.png",
        "panel-options-light.png", "panel-options-dark.png",
        "panel-library-light.png", "panel-library-dark.png",
        "panel-spaces-dark.png",
        "remote-workbench.png", "remote-orb.png", "remote-reduced-light.png",
        "widget-light.png", "widget-dark.png",
        "dispatch-light.png", "dispatch-dark.png", "remote-review.png", "remote-receipts.png",
    ]
    decoded = {}
    for name in required:
        p = root / name
        assert p.exists(), f"Missing screenshot: {p}"
        w, h, bpp, buf = decode_png(p)
        assert (w, h) == EXPECTED_SIZE, f"{name}: unexpected size {(w, h)} != {EXPECTED_SIZE}"
        mean, std = content_stats(w, h, bpp, buf)
        assert std > 2.0, f"{name}: blank or uniform capture (mean={mean:.1f}, std={std:.2f})"
        decoded[name] = (w, h, bpp, buf)
        print(f"OK {name}: {w}x{h} mean={mean:.1f} std={std:.1f}")

    w, h, bpp, home_buf = decoded["home.png"]
    _, _, _, cloud_buf = decoded["cloud.png"]
    mad = region_mad(w, bpp, home_buf, cloud_buf, (60, 700, w - 60, 1850), step=8)
    print(f"Cloud motion MAD (home vs cloud): {mad:.2f}")

    for study_name in ("practice.png", "cards.png", "exam.png", "knowledge.png"):
        sw, sh, sbpp, sbuf = decoded[study_name]
        sm, ss, smad = check_study_screen(sw, sh, sbpp, sbuf, home_buf, study_name)
        print(f"Study check {study_name}: mean={sm:.1f} std={ss:.1f} mad_vs_home={smad:.2f}")

    widget_box = (150, 1110, 1030, 1440)
    light, dark = (region_stats(w, decoded[name][2], decoded[name][3], widget_box)[0]
                   for name in ("widget-light.png", "widget-dark.png"))
    assert light - dark > 70, f"Widget appearance did not switch: {light:.1f} vs {dark:.1f}"
    print(f"Widget light/dark mean: {light:.1f}/{dark:.1f}")

    for panel_name, detent in (
        ("panel-options-light.png", "tall"),
        ("panel-options-dark.png", "tall"),
        ("panel-library-light.png", "tall"),
        ("panel-library-dark.png", "tall"),
        ("panel-spaces-dark.png", "medium"),
    ):
        pw, ph, pbpp, pbuf = decoded[panel_name]
        cm, cs, gm, gs = check_panel_glass(pw, ph, pbpp, pbuf, panel_name, detent=detent)
        print(f"Glass check {panel_name}: card(mean={cm:.1f},std={cs:.1f}) gap(mean={gm:.1f},std={gs:.1f})")

    print(f"Verified {len(required)} screenshots in {root}")


if __name__ == "__main__":
    main()
