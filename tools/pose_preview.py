#!/usr/bin/env python3
"""把导出的姿势 JSON 画成黑底人偶图（Fisher Pose 的 image2 用）。

用法:
    python pose_preview.py poses/pose_example.json
    python pose_preview.py poses/pose_example.json -o out.png --size 768x1024

零依赖：只用标准库（zlib）直接写 PNG，不需要 Pillow / numpy。
画的是关节球 + 连线，和 Fisher 的"拍摄框人偶"视觉接近，可直接当姿势参考图上传。
"""
import argparse
import json
import math
import struct
import sys
import zlib
from pathlib import Path

JOINT_R = 0.017    # 关节球半径（相对画面短边）
LINE_W = 0.011     # 连线粗细（相对画面短边）
JOINT_RGB = (235, 235, 235)
LINE_RGB = (200, 200, 200)
BG_RGB = (0, 0, 0)
KEY_JOINTS = ("head", "neck", "hips")


# ---------------------------------------------------------------- 极简光栅器

class Canvas:
    def __init__(self, w, h, bg=BG_RGB):
        self.w, self.h = w, h
        self.buf = bytearray(bytes(bg) * (w * h))

    def _put(self, x, y, rgb):
        if 0 <= x < self.w and 0 <= y < self.h:
            i = (y * self.w + x) * 3
            self.buf[i:i + 3] = bytes(rgb)

    def disc(self, cx, cy, r, rgb):
        r = max(1, int(r))
        r2 = r * r
        for dy in range(-r, r + 1):
            for dx in range(-r, r + 1):
                if dx * dx + dy * dy <= r2:
                    self._put(int(cx) + dx, int(cy) + dy, rgb)

    def line(self, x0, y0, x1, y1, width, rgb):
        steps = int(max(abs(x1 - x0), abs(y1 - y0))) + 1
        rad = max(1.0, width * 0.5)
        for s in range(steps + 1):
            t = s / steps
            self.disc(x0 + (x1 - x0) * t, y0 + (y1 - y0) * t, rad, rgb)

    def to_png(self, path):
        raw = bytearray()
        stride = self.w * 3
        for y in range(self.h):
            raw.append(0)                      # filter: None
            raw += self.buf[y * stride:(y + 1) * stride]

        def chunk(tag, data):
            body = tag + data
            return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

        png = b"\x89PNG\r\n\x1a\n"
        png += chunk(b"IHDR", struct.pack(">IIBBBBB", self.w, self.h, 8, 2, 0, 0, 0))
        png += chunk(b"IDAT", zlib.compress(bytes(raw), 9))
        png += chunk(b"IEND", b"")
        Path(path).write_bytes(png)


# ---------------------------------------------------------------- 绘制

def render(doc, out_path, size):
    w, h = size
    src_w = doc["pose2d"]["width"]
    src_h = doc["pose2d"]["height"]
    sx, sy = w / src_w, h / src_h

    pts = {}
    for j in doc["pose2d"]["joints"]:
        if j.get("c", 1.0) <= 0.0:
            continue
        pts[j["name"]] = (j["x"] * sx, j["y"] * sy)

    c = Canvas(w, h)
    line_w = min(w, h) * LINE_W
    for a, b in doc["pose2d"]["bones"]:
        if a in pts and b in pts:
            c.line(pts[a][0], pts[a][1], pts[b][0], pts[b][1], line_w, LINE_RGB)

    r = min(w, h) * JOINT_R
    for name, (x, y) in pts.items():
        c.disc(x, y, r * (1.35 if name in KEY_JOINTS else 1.0), JOINT_RGB)

    c.to_png(out_path)
    return out_path


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("pose_json")
    ap.add_argument("-o", "--out", default=None)
    ap.add_argument("--size", default=None, help="默认沿用 JSON 里的 width x height")
    args = ap.parse_args()

    doc = json.loads(Path(args.pose_json).read_text(encoding="utf-8"))
    if doc.get("schema") != "vrpuppet.pose/1.0":
        print(f"警告: schema = {doc.get('schema')}，仍尝试解析", file=sys.stderr)

    if args.size:
        w, h = (int(v) for v in args.size.lower().split("x"))
    else:
        w = int(doc["pose2d"]["width"])
        h = int(doc["pose2d"]["height"])

    out = args.out or str(Path(args.pose_json).with_suffix(".png"))
    render(doc, out, (w, h))
    print(f"已生成: {out}  ({w}x{h})")


if __name__ == "__main__":
    main()
