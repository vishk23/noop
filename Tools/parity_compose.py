#!/usr/bin/env python3
"""Put two PNG screenshots side by side (left: iOS, right: Android) into one PNG.

Standard library only. Reads 8-bit grey, RGB, RGBA and palette-free non-interlaced PNGs, scales both to the
same height with nearest-neighbour sampling and writes an RGB PNG with a thin gap between them.

Usage: parity_compose.py LEFT.png RIGHT.png OUT.png [HEIGHT]
"""
import struct
import sys
import zlib

GAP = 24
GAP_COLOUR = (128, 128, 128)


def read_png(path):
    data = open(path, "rb").read()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError(f"{path}: not a PNG")
    pos, idat, header = 8, [], None
    while pos < len(data):
        length, kind = struct.unpack(">I4s", data[pos:pos + 8])
        body = data[pos + 8:pos + 8 + length]
        pos += 12 + length
        if kind == b"IHDR":
            header = struct.unpack(">IIBBBBB", body)
        elif kind == b"IDAT":
            idat.append(body)
        elif kind == b"IEND":
            break
    width, height, depth, ctype, _, _, interlace = header
    if depth != 8 or interlace != 0 or ctype not in (0, 2, 6):
        raise ValueError(f"{path}: unsupported PNG (depth {depth}, type {ctype}, interlace {interlace})")
    channels = {0: 1, 2: 3, 6: 4}[ctype]
    stride = width * channels
    raw = zlib.decompress(b"".join(idat))
    rows, prev = [], bytearray(stride)
    for y in range(height):
        base = y * (stride + 1)
        ftype = raw[base]
        line = bytearray(raw[base + 1:base + 1 + stride])
        if ftype == 1:
            for i in range(channels, stride):
                line[i] = (line[i] + line[i - channels]) & 255
        elif ftype == 2:
            for i in range(stride):
                line[i] = (line[i] + prev[i]) & 255
        elif ftype == 3:
            for i in range(stride):
                left = line[i - channels] if i >= channels else 0
                line[i] = (line[i] + ((left + prev[i]) >> 1)) & 255
        elif ftype == 4:
            for i in range(stride):
                a = line[i - channels] if i >= channels else 0
                b = prev[i]
                c = prev[i - channels] if i >= channels else 0
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pred = a if pa <= pb and pa <= pc else (b if pb <= pc else c)
                line[i] = (line[i] + pred) & 255
        elif ftype != 0:
            raise ValueError(f"{path}: bad filter {ftype}")
        rows.append(line)
        prev = line
    return width, height, channels, rows


def to_rgb_row(line, channels, xs):
    out = bytearray()
    for x in xs:
        i = x * channels
        if channels == 1:
            v = line[i]
            out += bytes((v, v, v))
        else:
            out += line[i:i + 3]
    return out


def scaled(png, height):
    width, h, channels, rows = png
    new_w = max(1, round(width * height / h))
    xs = [min(width - 1, x * width // new_w) for x in range(new_w)]
    ys = [min(h - 1, y * h // height) for y in range(height)]
    cache = {}
    out = []
    for y in ys:
        if y not in cache:
            cache[y] = to_rgb_row(rows[y], channels, xs)
        out.append(cache[y])
    return new_w, out


def write_png(path, width, rows):
    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body) & 0xFFFFFFFF)
    raw = b"".join(b"\x00" + bytes(r) for r in rows)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n")
        f.write(chunk(b"IHDR", struct.pack(">IIBBBBB", width, len(rows), 8, 2, 0, 0, 0)))
        f.write(chunk(b"IDAT", zlib.compress(raw, 6)))
        f.write(chunk(b"IEND", b""))


def compose(left, right, out, height=1200):
    lw, lrows = scaled(read_png(left), height)
    rw, rrows = scaled(read_png(right), height)
    gap = bytes(GAP_COLOUR) * GAP
    rows = [a + gap + b for a, b in zip(lrows, rrows)]
    write_png(out, lw + GAP + rw, rows)


if __name__ == "__main__":
    if len(sys.argv) not in (4, 5):
        sys.exit(__doc__)
    compose(sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4]) if len(sys.argv) == 5 else 1200)
