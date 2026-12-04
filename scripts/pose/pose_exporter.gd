class_name PoseExporter
extends RefCounted
## 姿势采集与导出。
##
## 产物 = 一份 JSON，含四块：
##   meta / rig        元信息
##   bones[]           每根骨骼的 rest / pose / local / global 旋转与位置
##   joints[]          语义关键点（米 + 归一化），供姿势模型消费
##   fisher_pose       可直接落进 ComfyUI/user/default/fisher_pose/poses/ 的记录
##
## 2D 投影的公式与 Fisher Pose 前端 projectPoint() 完全一致（37° FOV、等距居中），
## 所以导出的 2D 点可以直接画成"拍摄框人偶图"当 image2 用。

const SCHEMA := "vrpuppet.pose/1.0"
const APP := "Godot 4.4 / OpenXR Puppet Studio"
const APP_VERSION := "1.0.0"

# 与 Fisher Pose 前端一致的取景参数
const FOV_DEG := 37.0
const AZIMUTH_DEG := 0.0        # 0 = 正面
const ELEVATION_DEG := 6.0
const DISTANCE_FACTOR := 1.9    # 相机距离 = 身高 × 该系数
const IMAGE_W := 768
const IMAGE_H := 1024


static func default_dir() -> String:
	if OS.has_feature("editor"):
		return ProjectSettings.globalize_path("res://output")
	return OS.get_user_data_dir().path_join("output")


## 生成一次导出的文件名主干（json 和 png 共用）：VR_20261204_220000
static func new_stem() -> String:
	var stamp := Time.get_datetime_string_from_system().replace("T", "_").replace(":", "").replace("-", "")
	return "VR_" + stamp


## 只生成数据、不落盘。落盘的是 write_fisher()（唯一一个 json）。
## 自检直接拿这个返回值做结构校验。
static func build(rig: PuppetRig, source := "pcvr", stem := "") -> Dictionary:
	var data := capture(rig, source)
	var s := stem if stem != "" else new_stem()
	var rec: Dictionary = data["fisher_pose"]["record"]
	rec["name"] = s
	rec["image2"] = s + "_image2.png"
	data["fisher_pose"]["image2"] = s + "_image2.png"
	return {"data": data, "stem": s, "record": rec, "dir": default_dir()}


static func stringify(data: Dictionary) -> String:
	var copy := data.duplicate(true)
	copy.erase("checksum")
	copy["checksum"] = "sha256:" + canonical(copy).sha256_text()
	return JSON.stringify(copy, "  ", false, true)


## 确定性序列化，用于算校验和。
## 不能用 JSON.stringify 直接算：JSON 解析回来之后 `0` 会变成 `0.0`，
## 重新序列化就跟原文件对不上。这里把所有数字统一成一种写法：
##   - 整数值（含 1.0 这种）→ 整数写法
##   - 其他浮点 → 固定 10 位小数
##   - 键按字典序排序
## tools/verify_pose.py 里有逐条等价的 Python 实现。
static func canonical(value: Variant) -> String:
	match typeof(value):
		TYPE_NIL:
			return "null"
		TYPE_BOOL:
			return "true" if value else "false"
		TYPE_INT:
			return str(value)
		TYPE_FLOAT:
			var f: float = value
			if is_finite(f) and f == floor(f) and absf(f) < 1e15:
				return str(int(f))
			return String.num(f, 10)
		TYPE_STRING, TYPE_STRING_NAME, TYPE_NODE_PATH:
			return JSON.stringify(String(value))
		TYPE_ARRAY:
			var parts := PackedStringArray()
			for item in value:
				parts.append(canonical(item))
			return "[" + ",".join(parts) + "]"
		TYPE_DICTIONARY:
			var keys: Array = []
			for k in value.keys():
				keys.append(String(k))
			keys.sort()
			var pairs := PackedStringArray()
			for k in keys:
				pairs.append(JSON.stringify(k) + ":" + canonical(value[k]))
			return "{" + ",".join(pairs) + "}"
		_:
			return JSON.stringify(str(value))


# ---------------------------------------------------------------- 采集

static func capture(rig: PuppetRig, source := "pcvr") -> Dictionary:
	var skel := rig.skeleton
	var height := rig.model_height
	var count := skel.get_bone_count()
	var root_idx: int = rig.bone_index[rig.root_bone]
	var root_pos := skel.get_bone_global_pose(root_idx).origin

	var bones: Array = []
	for i in count:
		var rest := skel.get_bone_rest(i)
		# get_bone_pose() 返回的就是「相对父骨的当前局部变换」（绝对量，不是相对 rest 的增量）。
		# 之前写成 rest * pose，位置会被叠加两次（Hips 的 1.0 变成 2.0），换任何消费方都会错位。
		var local := skel.get_bone_pose(i)
		var glob := skel.get_bone_global_pose(i)
		var parent_idx := skel.get_bone_parent(i)
		bones.append({
			"name": skel.get_bone_name(i),
			"index": i,
			"parent": (skel.get_bone_name(parent_idx) if parent_idx >= 0 else null),
			"rest": {
				"position": _v(rest.origin),
				"rotation_quat": _q(rest.basis.get_rotation_quaternion()),
			},
			"rest_delta": {
				# 相对静止姿态的增量：rest⁻¹ · local，重定向用
				"rotation_quat": _q((rest.basis.inverse() * local.basis).get_rotation_quaternion()),
			},
			"local": {
				"position": _v(local.origin),
				"rotation_quat": _q(local.basis.get_rotation_quaternion()),
				"rotation_euler_deg": _e(local.basis),
			},
			"global": {
				"position": _v(glob.origin),
				"rotation_quat": _q(glob.basis.get_rotation_quaternion()),
			},
		})

	var joints: Array = []
	for j in HumanoidDefinition.joints(rig.bone_set):
		var idx: int = rig.bone_index[j["bone"]]
		var p := skel.get_bone_global_pose(idx).origin - root_pos
		joints.append({
			"name": j["name"],
			"bone": j["bone"],
			"position": _v(p),
			"position_norm": _v(p / height),
			"visible": true,
		})

	var cam := _camera(height)
	var pose2d := _project_all(joints, cam, root_pos)

	return {
		"schema": SCHEMA,
		"meta": {
			"app": APP,
			"version": APP_VERSION,
			"created_utc": Time.get_datetime_string_from_system(true) + "Z",
			"source": source,
			"rig": "procedural_humanoid",
			"active_grabs": rig.active_grab_count(),
		},
		"rig": {
			"height_m": height,
			"unit": "meter",
			"up": "+Y",
			"forward": "-Z",
			"handedness": "right",
			"root_bone": rig.root_bone,
			"bone_count": count,
		},
		"bones": bones,
		"joints": joints,
		"pose2d": {
			"width": IMAGE_W,
			"height": IMAGE_H,
			"camera": cam,
			"joints": pose2d,
			"bones": HumanoidDefinition.BONES_2D,
		},
		"fisher_pose": _fisher(rig, joints, root_pos),
	}


# ---------------------------------------------------------------- Fisher 适配

static func _fisher(rig: PuppetRig, joints: Array, root_pos: Vector3) -> Dictionary:
	var skel := rig.skeleton
	var fisher_map := HumanoidDefinition.fisher_map(rig.bone_set)
	# 本工程面朝 -Z，Fisher 木偶面朝 +Z，换轴用
	var flip := Basis(Vector3.UP, PI)
	var flip_inv := flip.inverse()
	var bones := {}
	var rest_frames := {}

	# ---- 静止朝向对齐量 A（每根骨一个四元数）----
	# A_i 把「Fisher 这根骨的静止指向」转到「我们这根骨的静止指向（换到 Fisher 空间）」。
	# 为什么需要：两套骨架 rest 旋转都是 identity，但骨头指向差很多
	# （我们是 T-pose、Fisher 是 A-pose，前臂差 58°）。不做的话手臂/手腕一导入就歪，
	# 腿因为两边都朝下所以看不出来。
	var align := {}
	for i in skel.get_bone_count():
		var n := skel.get_bone_name(i)
		if not fisher_map.has(n):
			continue
		var d_f: Vector3 = HumanoidDefinition.FISHER_REST_DIR.get(fisher_map[n], Vector3.ZERO)
		var d_o := _rest_direction(skel, i, fisher_map)
		align[i] = Quaternion(d_f, flip * d_o) if (d_f != Vector3.ZERO and d_o != Vector3.ZERO) else Quaternion()

	# 链根（骨盆）不做对齐：它的旋转会带动整具身体所有子骨的**挂点位置**
	# （实测会让左膝 x 从 1.58 偏到 1.10）。
	# 但必须从表里**剔除**，不能只在用到时跳过 —— 否则子骨仍会减掉一个不存在的 A_root⁻¹，
	# 差出 41°，整条腿就被甩到身后去了。
	var roots: Array = []
	for i in align.keys():
		if not align.has(skel.get_bone_parent(i)):
			roots.append(i)
	for i in roots:
		align.erase(i)

	for i in skel.get_bone_count():
		var ours := skel.get_bone_name(i)
		if not fisher_map.has(ours):
			continue
		var target: String = fisher_map[ours]
		# Fisher 的骨骼也是「identity rest + 位置偏移」，所以它要的是绝对局部旋转。
		#
		# 两道修正：
		# 1) 换轴：本工程面朝 -Z、Fisher 木偶面朝 +Z（body pack 里脚趾在 +Z 侧），
		#    同一组局部旋转放到朝向相反的身体上会前后颠倒 → Ry(π) 共轭。
		# 2) 静止朝向对齐：见上面 align 的说明。
		#
		# 组合式（推导要点）：设 W_i^F = Ry·W_i^O·Ry⁻¹·A_i，代入父子关系可得
		#     R_i^F = A_parent⁻¹ · (Ry · R_i^O · Ry⁻¹) · A_i
		# 注意 A_parent 那一步不能省 —— 每根骨各自对齐而不修正父级，会直接破坏父子链。
		var a_self: Quaternion = align.get(i, Quaternion())
		var a_parent: Quaternion = align.get(skel.get_bone_parent(i), Quaternion())
		var b := Basis(a_parent.inverse()) * (flip * skel.get_bone_pose(i).basis * flip_inv) * Basis(a_self)
		var e := _e(b)
		if e.length() > 0.01:
			bones[target] = [snappedf(e.x, 0.01), snappedf(e.y, 0.01), snappedf(e.z, 0.01)]
		rest_frames[target] = {
			"rest_euler_deg": _e(skel.get_bone_rest(i).basis),
			"rest_quat": _q(skel.get_bone_rest(i).basis.get_rotation_quaternion()),
		}

	var joint_pos := {}
	for j in joints:
		joint_pos[j["name"]] = j["position"]

	var record := {
		"version": 1,
		"kind": "fisher-saved-pose",
		"name": "VR_" + Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "_"),
		"savedAt": int(Time.get_unix_time_from_system() * 1000.0),
		"thumbnail": "",
		"doc": {
			"mesh": {
				"age": 25, "gender": 0.5, "weight": 0.5, "muscle": 0.5,
				"height": 0.5, "breast_size": 0, "firmness": 0.5, "show_genitals": false,
			},
			"proportions": {
				"head": 1, "neck": 1, "shoulder": 1, "spine": 1,
				"upper_arm": 1, "forearm": 1, "thigh": 1, "shin": 1,
			},
			"pose": {
				"bones": bones,
				"bonePositions": {},
				"modelRotation": [0, 0, 0],
				"ikEffectorPositions": {},
				"poleTargetPositions": {},
				# 注意：绝对不能填 hipBonePosition。setPose 会拿它直接 set 骨盆的 position，
				# 而 Fisher 骨架的单位不是米（骨盆在 ~7.4 单位高度），塞我们的 [0,1,0] 会把整具人偶搬走。
				"hipBonePosition": {},
			},
			"transform": {"x": 0, "y": 0, "z": 0, "zoom": 2.7},
			"width": IMAGE_W,
			"height": IMAGE_H,
			"openpose": null,
			"referenceMode": "group",
			"swapPeople": false,
			"outputSkeleton": true,
			"autoFit": true,
		},
		"grips": {"l": 0, "r": 0},
		"includeShape": true,
	}

	return {
		"format": "fisher-saved-pose",
		"target_path": "ComfyUI/user/default/fisher_pose/poses/<record.name>.json",
		"record": record,
		"bone_map": fisher_map,
		"rest_frames": rest_frames,
		"joint_positions": joint_pos,
		"caveat": "Fisher 的骨骼是 new THREE.Bone() 直接建的，rest 旋转全是 identity，和本工程一致，所以 bones 里的欧拉角可以 1:1 用。导出的 VR_*.json 就是完整存档，直接放进 poses 目录即可。",
	}


## 唯一落盘的 json：Fisher「我的姿势」存档，直接写到 output/ 下，
## 附带 256px 缩略图（data URL），列表里能看到姿势预览而不是裂图。
## 不再自动投递到 Fisher 的 poses 目录 —— 需要的话自己复制这一个文件。
static func write_fisher(record: Dictionary, dir_path: String, stem: String, png_path := "") -> String:
	var rec := record.duplicate(true)
	if png_path != "" and FileAccess.file_exists(png_path):
		var img := Image.load_from_file(png_path)
		if img != null and not img.is_empty():
			var scale := 256.0 / float(maxi(img.get_width(), img.get_height()))
			if scale < 1.0:
				img.resize(maxi(1, int(img.get_width() * scale)),
					maxi(1, int(img.get_height() * scale)), Image.INTERPOLATE_BILINEAR)
			rec["thumbnail"] = "data:image/png;base64," + Marshalls.raw_to_base64(img.save_png_to_buffer())

	DirAccess.make_dir_recursive_absolute(dir_path)
	var path := dir_path.path_join(stem + ".json")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("无法写入: %s" % path)
		return ""
	f.store_string(JSON.stringify(rec, "  ", false, true))
	f.close()
	print("[PoseExporter] 已导出 → ", path)
	return path



# ---------------------------------------------------------------- 2D 投影（与 Fisher 前端同公式）

## 一根骨在静止姿势下的指向（骨架空间）。
##
## 优先用「第一个**已映射**的子骨」的静止偏移 —— get_bone_rest(child).origin 本身就是
## 相对本骨的局部偏移，不能再减本骨的偏移（减两次会把「髋→脊柱」算成朝下）。
## 没有已映射的子骨（头、脚尖、手指末节）就退回「父骨→本骨」的方向。
static func _rest_direction(skel: Skeleton3D, i: int, mapped: Dictionary) -> Vector3:
	for c in skel.get_bone_count():
		if skel.get_bone_parent(c) == i and mapped.has(skel.get_bone_name(c)):
			var d := skel.get_bone_rest(c).origin
			if d.length() > 0.0001:
				return d.normalized()
	var d2 := skel.get_bone_rest(i).origin
	if d2.length() > 0.0001:
		return d2.normalized()
	return Vector3.ZERO


static func _camera(height: float) -> Dictionary:
	return {
		"fov_deg": FOV_DEG,
		"azimuth_deg": AZIMUTH_DEG,
		"elevation_deg": ELEVATION_DEG,
		"distance": height * DISTANCE_FACTOR,
		"target": [0.0, height * 0.5 - 0.02, 0.0],
	}


## joints[].position 是「相对 Hips」的，投影前要加回 Hips 的骨架空间位置。
static func _project_all(joints: Array, cam: Dictionary, root_pos: Vector3) -> Array:
	var out: Array = []
	for j in joints:
		var arr: Array = j["position"]
		var p := Vector3(arr[0], arr[1], arr[2]) + root_pos
		var uv := _project(p, cam)
		out.append({
			"name": j["name"],
			"x": uv.x,
			"y": uv.y,
			"c": 1.0 if uv.z > 0.0 else 0.0,
		})
	return out


## 返回 (px, py, depth)；depth <= 0 表示在相机背后。
static func _project(p: Vector3, cam: Dictionary) -> Vector3:
	var rad := PI / 180.0
	var a: float = cam["azimuth_deg"] * rad
	var e: float = cam["elevation_deg"] * rad
	var tgt := Vector3(cam["target"][0], cam["target"][1], cam["target"][2])
	var dist: float = cam["distance"]

	var d := p - tgt
	var dir := Vector3(sin(a) * cos(e), sin(e), cos(a) * cos(e))
	var right := Vector3(cos(a), 0.0, -sin(a))
	var up := Vector3(-sin(a) * sin(e), cos(e), -cos(a) * sin(e))

	var depth := dist - d.dot(dir)
	if depth <= 0.05:
		return Vector3(-1.0, -1.0, depth)

	var t := tan(FOV_DEG * rad * 0.5)
	var sx := IMAGE_W * 0.5 + d.dot(right) / (2.0 * depth * t) * IMAGE_H
	var sy := IMAGE_H * 0.5 - d.dot(up) / (2.0 * depth * t) * IMAGE_H
	return Vector3(sx, sy, depth)


# ---------------------------------------------------------------- 序列化工具

## Three.js / Fisher 的欧拉顺序：R = Rx·Ry·Rz（度）
static func _e(basis: Basis) -> Vector3:
	var m := basis.orthonormalized()
	var sy := clampf(m.z.x, -1.0, 1.0)
	var ry := asin(sy)
	var rx: float
	var rz: float
	if absf(sy) < 0.99999:
		rx = atan2(-m.z.y, m.z.z)
		rz = atan2(-m.y.x, m.x.x)
	else:
		rx = atan2(m.y.z, m.y.y)
		rz = 0.0
	return Vector3(rad_to_deg(rx), rad_to_deg(ry), rad_to_deg(rz))


static func _v(v: Vector3) -> Array:
	return [snappedf(v.x, 0.00001), snappedf(v.y, 0.00001), snappedf(v.z, 0.00001)]


static func _q(q: Quaternion) -> Array:
	return [snappedf(q.x, 0.00001), snappedf(q.y, 0.00001), snappedf(q.z, 0.00001), snappedf(q.w, 0.00001)]
