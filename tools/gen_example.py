#!/usr/bin/env python3
"""生成一份示例姿势 JSON（结构与 Godot 导出完全一致），用于格式说明与离线验证。

用法:
    python tools/gen_example.py [-o poses/pose_example.json]

它按 HumanoidDefinition 的骨架表做前向运动学，套上几个示例旋转，
再按 PoseExporter 的同一套公式算全局位置、语义关键点、2D 投影和 Fisher 记录。
改 SAMPLE_POSE 就能造别的例子。
"""
import argparse
import hashlib
import json
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from verify_pose import canonical  # noqa: E402  与 Godot 端同一套校验和算法

HEIGHT = 1.72
ROOT = "Hips"
FOV = 37.0
AZIMUTH = 0.0
ELEV = 6.0
DIST_FACTOR = 1.9
W, H = 768, 1024

BONES = [
    ("Hips", "", (0.0, 1.0, 0.0)),
    ("Spine", "Hips", (0.0, 0.12, 0.0)),
    ("Chest", "Spine", (0.0, 0.18, 0.0)),
    ("Neck", "Chest", (0.0, 0.20, 0.0)),
    ("Head", "Neck", (0.0, 0.10, 0.0)),
    ("L_Clavicle", "Chest", (0.06, 0.14, 0.0)),
    ("L_UpperArm", "L_Clavicle", (0.12, 0.02, 0.0)),
    ("L_LowerArm", "L_UpperArm", (0.0, -0.28, 0.0)),
    ("L_Hand", "L_LowerArm", (0.0, -0.26, 0.0)),
    ("R_Clavicle", "Chest", (-0.06, 0.14, 0.0)),
    ("R_UpperArm", "R_Clavicle", (-0.12, 0.02, 0.0)),
    ("R_LowerArm", "R_UpperArm", (0.0, -0.28, 0.0)),
    ("R_Hand", "R_LowerArm", (0.0, -0.26, 0.0)),
    ("L_UpperLeg", "Hips", (0.09, -0.06, 0.0)),
    ("L_LowerLeg", "L_UpperLeg", (0.0, -0.44, 0.0)),
    ("L_Foot", "L_LowerLeg", (0.0, -0.44, 0.0)),
    ("L_Toes", "L_Foot", (0.0, -0.06, -0.13)),
    ("R_UpperLeg", "Hips", (-0.09, -0.06, 0.0)),
    ("R_LowerLeg", "R_UpperLeg", (0.0, -0.44, 0.0)),
    ("R_Foot", "R_LowerLeg", (0.0, -0.44, 0.0)),
    ("R_Toes", "R_Foot", (0.0, -0.06, -0.13)),
]

# 示例姿势：度，绕局部 X/Y/Z（等价于 Godot 里 pose 的四元数）
# 只摆手臂（Z 轴旋转在正面视角里不会被透视压扁），腿保持自然站立，便于看清结构
SAMPLE_POSE = {
    "Spine": (0, 6, 0),
    "Head": (0, 10, 0),
    "L_UpperArm": (0, 0, 58),
    "L_LowerArm": (0, 0, 40),
    "R_UpperArm": (0, 0, -18),
    "R_LowerArm": (0, 0, -48),
}

JOINTS = [
    ("hips", "Hips"), ("spine", "Spine"), ("chest", "Chest"),
    ("neck", "Neck"), ("head", "Head"),
    ("l_shoulder", "L_UpperArm"), ("l_elbow", "L_LowerArm"), ("l_wrist", "L_Hand"),
    ("r_shoulder", "R_UpperArm"), ("r_elbow", "R_LowerArm"), ("r_wrist", "R_Hand"),
    ("l_hip", "L_UpperLeg"), ("l_knee", "L_LowerLeg"), ("l_ankle", "L_Foot"), ("l_toe", "L_Toes"),
    ("r_hip", "R_UpperLeg"), ("r_knee", "R_LowerLeg"), ("r_ankle", "R_Foot"), ("r_toe", "R_Toes"),
]

BONES_2D = [
    ["hips", "spine"], ["spine", "chest"], ["chest", "neck"], ["neck", "head"],
    ["neck", "l_shoulder"], ["l_shoulder", "l_elbow"], ["l_elbow", "l_wrist"],
    ["neck", "r_shoulder"], ["r_shoulder", "r_elbow"], ["r_elbow", "r_wrist"],
    ["hips", "l_hip"], ["l_hip", "l_knee"], ["l_knee", "l_ankle"], ["l_ankle", "l_toe"],
    ["hips", "r_hip"], ["r_hip", "r_knee"], ["r_knee", "r_ankle"], ["r_ankle", "r_toe"],
]

FISHER_MAP = {
    "Hips": "pelvis", "Spine": "spine_01", "Chest": "spine_03", "Neck": "neck_01", "Head": "head",
    "L_Clavicle": "clavicle_l", "L_UpperArm": "upperarm_l", "L_LowerArm": "lowerarm_l", "L_Hand": "hand_l",
    "R_Clavicle": "clavicle_r", "R_UpperArm": "upperarm_r", "R_LowerArm": "lowerarm_r", "R_Hand": "hand_r",
    "L_UpperLeg": "thigh_l", "L_LowerLeg": "calf_l", "L_Foot": "foot_l", "L_Toes": "ball_l",
    "R_UpperLeg": "thigh_r", "R_LowerLeg": "calf_r", "R_Foot": "foot_r", "R_Toes": "ball_r",
}


# ---------- 3x3 / 向量工具 ----------
def mat_mul(a, b):
    return [[sum(a[i][k] * b[k][j] for k in range(3)) for j in range(3)] for i in range(3)]


def mat_vec(m, v):
    return tuple(sum(m[i][k] * v[k] for k in range(3)) for i in range(3))


def rot(axis, deg):
    r = math.radians(deg)
    c, s = math.cos(r), math.sin(r)
    if axis == 0:
        return [[1, 0, 0], [0, c, -s], [0, s, c]]
    if axis == 1:
        return [[c, 0, s], [0, 1, 0], [-s, 0, c]]
    return [[c, -s, 0], [s, c, 0], [0, 0, 1]]


def euler_xyz_deg(m):
    """Three.js / Fisher 的 R = Rx·Ry·Rz 分解，单位度。"""
    sy = max(-1.0, min(1.0, m[0][2]))
    ry = math.asin(sy)
    if abs(sy) < 0.99999:
        rx = math.atan2(-m[1][2], m[2][2])
        rz = math.atan2(-m[0][1], m[0][0])
    else:
        rx = math.atan2(m[1][0], m[1][1])
        rz = 0.0
    return [round(math.degrees(rx), 5), round(math.degrees(ry), 5), round(math.degrees(rz), 5)]


def rnd(v):
    return [round(x, 5) for x in v]


def build():
    idx = {name: i for i, (name, _, _) in enumerate(BONES)}
    glob = []
    for name, parent, off in BONES:
        rot_deg = SAMPLE_POSE.get(name, (0, 0, 0))
        local = mat_mul(mat_mul(rot(0, rot_deg[0]), rot(1, rot_deg[1])), rot(2, rot_deg[2]))
        if parent:
            pg = glob[idx[parent]]
            pos = tuple(pg[0][k] + mat_vec(pg[1], off)[k] for k in range(3))
            basis = mat_mul(pg[1], local)
        else:
            pos, basis = off, local
        glob.append((pos, basis, local))

    root_pos = glob[idx[ROOT]][0]

    bones_out = []
    fisher_bones = {}
    for i, (name, parent, off) in enumerate(BONES):
        pos, basis, local = glob[i]
        e = euler_xyz_deg(local)
        bones_out.append({
            "name": name, "index": i, "parent": parent or None,
            "rest": {"position": rnd(off), "rotation_quat": [0, 0, 0, 1]},
            "rest_delta": {"rotation_quat": [0, 0, 0, 1]},
            "local": {"position": rnd(off), "rotation_quat": [0, 0, 0, 1], "rotation_euler_deg": e},
            "global": {"position": rnd(pos), "rotation_quat": [0, 0, 0, 1]},
        })
        if name in FISHER_MAP and max(abs(x) for x in e) > 0.01:
            fisher_bones[FISHER_MAP[name]] = e

    joints_out = []
    for jname, bname in JOINTS:
        p = glob[idx[bname]][0]
        rel = tuple(p[k] - root_pos[k] for k in range(3))
        joints_out.append({
            "name": jname, "bone": bname,
            "position": rnd(rel),
            "position_norm": rnd([x / HEIGHT for x in rel]),
            "visible": True,
        })

    cam = {
        "fov_deg": FOV, "azimuth_deg": AZIMUTH, "elevation_deg": ELEV,
        "distance": round(HEIGHT * DIST_FACTOR, 5),
        "target": [0.0, round(HEIGHT * 0.5 - 0.02, 5), 0.0],
    }
    pose2d = []
    for j in joints_out:
        absolute = [j["position"][k] + root_pos[k] for k in range(3)]
        x, y, ok = project(absolute, cam)
        pose2d.append({"name": j["name"], "x": round(x, 2), "y": round(y, 2), "c": 1.0 if ok else 0.0})

    doc = {
        "schema": "vrpuppet.pose/1.0",
        "meta": {
            "app": "Godot 4.4 / OpenXR Puppet Studio", "version": "1.0.0",
            "created_utc": "2026-12-04T08:37:00Z", "source": "pcvr",
            "rig": "procedural_humanoid", "active_grabs": 0,
            "note": "示例文件：由 tools/gen_example.py 生成，用于说明格式",
        },
        "rig": {"height_m": HEIGHT, "unit": "meter", "up": "+Y", "forward": "-Z",
                "handedness": "right", "root_bone": ROOT, "bone_count": len(BONES)},
        "bones": bones_out,
        "joints": joints_out,
        "pose2d": {"width": W, "height": H, "camera": cam, "joints": pose2d, "bones": BONES_2D},
        "fisher_pose": {
            "format": "fisher-saved-pose",
            "target_path": "ComfyUI/user/default/fisher_pose/poses/<name>.json",
            "image2": "pose_example.png",
            "record": {
                "version": 1, "kind": "fisher-saved-pose", "name": "VR_example",
                "savedAt": 1794000000000, "thumbnail": "",
                "doc": {
                    "mesh": {"age": 25, "gender": 0.5, "weight": 0.5, "muscle": 0.5,
                             "height": 0.5, "breast_size": 0, "firmness": 0.5, "show_genitals": False},
                    "proportions": {"head": 1, "neck": 1, "shoulder": 1, "spine": 1,
                                    "upper_arm": 1, "forearm": 1, "thigh": 1, "shin": 1},
                    "pose": {"bones": fisher_bones, "bonePositions": {"Root": [0, 0, 0]},
                             "modelRotation": [0, 0, 0], "ikEffectorPositions": {},
                             "poleTargetPositions": {},
                             "hipBonePosition": {"hips": rnd(root_pos)}},
                    "transform": {"x": 0, "y": 0, "z": 0, "zoom": 2.7},
                    "width": W, "height": H, "openpose": None,
                    "referenceMode": "group", "swapPeople": False,
                    "outputSkeleton": True, "autoFit": True,
                },
                "grips": {"l": 0, "r": 0}, "includeShape": True,
            },
            "bone_map": FISHER_MAP,
            "caveat": "Fisher 骨架各骨静止朝向与本工程不同，直接导入需 rest 补偿；"
                      "更稳妥的做法是用 tools/pose_preview.py 渲染人偶图作为 image2。",
        },
    }
    body = {k: v for k, v in doc.items() if k != "checksum"}
    doc["checksum"] = "sha256:" + hashlib.sha256(canonical(body).encode("utf-8")).hexdigest()
    return doc


def project(p, cam):
    rad = math.pi / 180.0
    a, e = cam["azimuth_deg"] * rad, cam["elevation_deg"] * rad
    tgt = cam["target"]
    d = [p[i] - tgt[i] for i in range(3)]
    dirv = (math.sin(a) * math.cos(e), math.sin(e), math.cos(a) * math.cos(e))
    right = (math.cos(a), 0.0, -math.sin(a))
    up = (-math.sin(a) * math.sin(e), math.cos(e), -math.cos(a) * math.sin(e))
    depth = cam["distance"] - sum(d[i] * dirv[i] for i in range(3))
    if depth <= 0.05:
        return -1.0, -1.0, False
    t = math.tan(FOV * rad * 0.5)
    sx = W * 0.5 + sum(d[i] * right[i] for i in range(3)) / (2 * depth * t) * H
    sy = H * 0.5 - sum(d[i] * up[i] for i in range(3)) / (2 * depth * t) * H
    return sx, sy, True


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("-o", "--out", default=str(Path(__file__).resolve().parent.parent / "output" / "pose_example.json"))
    args = ap.parse_args()
    doc = build()
    Path(args.out).parent.mkdir(parents=True, exist_ok=True)
    Path(args.out).write_text(json.dumps(doc, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"已生成示例: {args.out}")


if __name__ == "__main__":
    main()
