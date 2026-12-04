#!/usr/bin/env python3
"""把导出的姿势复制进 Fisher Pose 的「我的姿势」目录。

用法:
    python tools/import_to_fisher.py output/VR_20261204_183000.json
    python tools/import_to_fisher.py output/*.json --list
    python tools/import_to_fisher.py output/VR_xxx.json --poses-dir "D:/ComfyUI/user/default/fisher_pose/poses"

poses 目录的查找顺序（找不到就报错，不会瞎猜）:
    1. --poses-dir 参数
    2. 环境变量 FISHER_POSES_DIR
    3. 从当前目录 / 脚本目录逐级往上找 <任意>/user/default/fisher_pose/poses
    4. 同上的 <任意>/ComfyUI/user/default/fisher_pose/poses

两种输入都支持：
  - Fisher 存档（顶层就有 doc）           → 直接用
  - 整份导出 JSON（顶层是 vrpuppet.pose） → 自动取 fisher_pose.record
"""
import argparse
import json
import os
import sys
from pathlib import Path


def find_poses_dir(explicit=None):
    """按 参数 → 环境变量 → 逐级向上搜索 的顺序定位 poses 目录。"""
    if explicit:
        p = Path(explicit).expanduser()
        return p if p.is_dir() else None

    env = os.environ.get("FISHER_POSES_DIR")
    if env:
        p = Path(env).expanduser()
        if p.is_dir():
            return p

    tail = Path("user") / "default" / "fisher_pose" / "poses"
    for base in {Path.cwd(), Path(__file__).resolve().parent}:
        for parent in [base, *base.parents]:
            for cand in (parent / tail, parent / "ComfyUI" / tail):
                if cand.is_dir():
                    return cand
    return None




def extract_record(data):
    """从整份导出里剥出 Fisher 存档；已经是存档就原样返回。"""
    if not isinstance(data, dict):
        return None, "顶层不是对象"
    if isinstance(data.get("doc"), dict):
        return data, None
    fp = data.get("fisher_pose")
    if isinstance(fp, dict) and isinstance(fp.get("record"), dict):
        rec = fp["record"]
        if isinstance(rec.get("doc"), dict):
            return rec, None
    return None, "找不到 doc（既不是 Fisher 存档，也不是本工程导出的 JSON）"


def safe_name(name, fallback):
    name = (name or fallback).strip()
    for ch in '\\/:*?"<>|':
        name = name.replace(ch, "_")
    return name or fallback


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("files", nargs="+")
    ap.add_argument("--poses-dir", default=None,
                    help="Fisher 的 poses 目录；不给就自动搜索，见文件头说明")
    ap.add_argument("--list", action="store_true", help="只列出将要写入的名字，不实际写入")
    args = ap.parse_args()

    poses_dir = find_poses_dir(args.poses_dir)
    if poses_dir is None:
        print("[错误] 没找到 Fisher 的 poses 目录。", file=sys.stderr)
        print("       手动指定：", file=sys.stderr)
        print('         python tools/import_to_fisher.py <文件> --poses-dir "<ComfyUI>/user/default/fisher_pose/poses"',
              file=sys.stderr)
        print("       或设置环境变量 FISHER_POSES_DIR 指向它。", file=sys.stderr)
        return 1
    print(f"目标目录: {poses_dir}")

    ok = 0
    for raw in args.files:
        src = Path(raw)
        if not src.is_file():
            print(f"[跳过] {src} 不存在")
            continue
        try:
            data = json.loads(src.read_text(encoding="utf-8"))
        except ValueError as exc:
            print(f"[失败] {src} 不是合法 JSON：{exc}")
            continue

        record, err = extract_record(data)
        if record is None:
            print(f"[失败] {src}：{err}")
            continue

        name = safe_name(record.get("name"), src.stem)
        dst = poses_dir / f"{name}.json"
        bones = record.get("doc", {}).get("pose", {}).get("bones", {})
        thumb = "有" if str(record.get("thumbnail", "")).startswith("data:image") else "无"

        if args.list:
            print(f"[预览] {src.name} → {dst.name}（{len(bones)} 根骨，缩略图{thumb}）")
            continue

        dst.write_text(json.dumps(record, ensure_ascii=False, indent=2), encoding="utf-8")
        print(f"[ OK ] {src.name} → {dst}（{len(bones)} 根骨，缩略图{thumb}）")
        ok += 1

    if not args.list:
        print(f"\n完成：{ok} 个。打开 Fisher Pose 编辑器 →「我的姿势」即可看到。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
