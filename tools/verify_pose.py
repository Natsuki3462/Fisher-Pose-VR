#!/usr/bin/env python3
"""校验导出的姿势 JSON：结构完整性 + checksum 自洽。

用法:
    python tools/verify_pose.py poses/pose_xxx.json

checksum 的算法（与 scripts/pose/pose_exporter.gd 的 canonical() 逐条等价）：
  去掉 checksum 字段 → 递归生成确定性字符串 → sha256
  数字统一写法：整数值（含 1.0）写成整数，其他浮点固定 10 位小数后去掉尾随 0；键按字典序排序
"""
import hashlib
import json
import math
import sys
from pathlib import Path

REQUIRED = ["schema", "meta", "rig", "bones", "joints", "pose2d", "fisher_pose", "checksum"]


def canonical(value):
    if value is None:
        return "null"
    if value is True:
        return "true"
    if value is False:
        return "false"
    if isinstance(value, int):
        return str(value)
    if isinstance(value, float):
        if math.isfinite(value) and value == math.floor(value) and abs(value) < 1e15:
            return str(int(value))
        # 对应 Godot 的 String.num(f, 10)：定长 10 位小数后去掉尾随的 0
        return f"{value:.10f}".rstrip("0").rstrip(".")
    if isinstance(value, str):
        return json.dumps(value, ensure_ascii=False)
    if isinstance(value, (list, tuple)):
        return "[" + ",".join(canonical(v) for v in value) + "]"
    if isinstance(value, dict):
        return "{" + ",".join(
            json.dumps(str(k), ensure_ascii=False) + ":" + canonical(value[k])
            for k in sorted(value.keys(), key=str)
        ) + "}"
    return json.dumps(str(value), ensure_ascii=False)


def verify(path):
    doc = json.loads(Path(path).read_text(encoding="utf-8"))

    # Fisher 的「我的姿势」存档（顶层就是 doc）不归这里管
    if isinstance(doc.get("doc"), dict) and "schema" not in doc:
        return ["SKIP:这是 Fisher 姿势存档，不是本工程的完整导出"]

    problems = []

    for key in REQUIRED:
        if key not in doc:
            problems.append(f"缺少顶层键 {key}")
    if problems:
        return problems

    if doc["schema"] != "vrpuppet.pose/1.0":
        problems.append(f"schema 非预期: {doc['schema']}")

    if len(doc["bones"]) != doc["rig"].get("bone_count", len(doc["bones"])):
        problems.append("bones 数量与 rig.bone_count 不一致")

    for j in doc["joints"]:
        if len(j.get("position", [])) != 3:
            problems.append(f"关键点 {j.get('name')} 坐标不完整")

    if not doc["pose2d"]["joints"]:
        problems.append("pose2d.joints 为空")

    fp = doc["fisher_pose"]
    if fp.get("format") != "fisher-saved-pose":
        problems.append("fisher_pose.format 非预期")
    if not fp.get("record", {}).get("doc", {}).get("pose", {}).get("bones"):
        problems.append("fisher_pose.record.doc.pose.bones 为空（姿势可能是静止姿态）")

    body = {k: v for k, v in doc.items() if k != "checksum"}
    expect = "sha256:" + hashlib.sha256(canonical(body).encode("utf-8")).hexdigest()
    if doc["checksum"] != expect:
        problems.append(f"checksum 不匹配\n  文件: {doc['checksum']}\n  重算: {expect}")

    return problems


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return 1
    ok = True
    for p in sys.argv[1:]:
        problems = verify(p)
        if len(problems) == 1 and problems[0].startswith("SKIP:"):
            print(f"[SKIP] {p}  {problems[0][5:]}")
            continue
        if problems:
            ok = False
            print(f"[FAIL] {p}")
            for msg in problems:
                print("   -", msg)
        else:
            doc = json.loads(Path(p).read_text(encoding="utf-8"))
            print(f"[ OK ] {p}  骨骼 {len(doc['bones'])} / 关键点 {len(doc['joints'])} / "
                  f"Fisher 骨 {len(doc['fisher_pose']['record']['doc']['pose']['bones'])}")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
