class_name PuppetBuilder
extends RefCounted
## 由 HumanoidDefinition 生成木质人偶：胶囊体肢体 + 关节球 + 黄铜关节环。
##
## 两条使用路径：
##   1. 运行时直接 build()（不落盘，改代码就生效）
##   2. 编辑器里跑 scripts/puppet/serialize_puppet.gd → 烘焙成 scenes/PuppetModel.tscn
##      PuppetRig 检测到该文件就加载它，而不是重新生成。
##
## 美术取向：美术用木质人偶（artist's mannequin）——光滑榉木 + 深胡桃关节 + 黄铜销钉环。
## 不用贴图（NoiseTexture2D 是异步生成的，序列化/无头环境下可能拿到空图），
## 只用材质参数表达木质感，结果确定、可复现。

const WOOD_CENTER := Color(0.862, 0.700, 0.470)
const WOOD_LEFT := Color(0.876, 0.694, 0.442)
const WOOD_RIGHT := Color(0.820, 0.662, 0.462)
const JOINT_COLOR := Color(0.372, 0.238, 0.140)
const BRASS_COLOR := Color(0.720, 0.575, 0.300)

static var _mat_cache: Dictionary = {}


static func build(rig: Node3D) -> Dictionary:
	var skel := Skeleton3D.new()
	skel.name = "Skeleton"
	rig.add_child(skel)

	# ---- 1. 建骨 ----
	var index := {}
	var defs := HumanoidDefinition.BONES
	for i in defs.size():
		var d: Dictionary = defs[i]
		var idx := skel.add_bone(d["name"])
		index[d["name"]] = idx
		skel.set_bone_rest(idx, Transform3D(Basis.IDENTITY, d["offset"]))
		var parent_name: String = d["parent"]
		if parent_name != "":
			skel.set_bone_parent(idx, index[parent_name])

	var count := skel.get_bone_count()

	# ---- 2. 静止全局位置（只用于算网格尺寸与朝向，不影响 pose）----
	var rest_global: Array[Transform3D] = []
	rest_global.resize(count)
	for i in count:
		var local := skel.get_bone_rest(i)
		var p := skel.get_bone_parent(i)
		rest_global[i] = (rest_global[p] * local) if p >= 0 else local

	# ---- 3. 每根骨的首个子骨（决定肢体段画到哪）----
	var first_child := {}
	for i in count:
		var p := skel.get_bone_parent(i)
		if p >= 0 and not first_child.has(p):
			first_child[p] = i

	# ---- 4. 网格 ----
	var attachments := {}
	for i in count:
		var bname := skel.get_bone_name(i)
		var att := BoneAttachment3D.new()
		att.name = "Att_" + bname
		att.bone_name = bname
		skel.add_child(att)
		attachments[bname] = att

		var has_child := first_child.has(i)
		if has_child:
			_add_limb(att, rest_global[i], rest_global[first_child[i]], bname)

		if bname == "Head":
			_add_head(att)
		elif has_child and _wants_joint(bname):
			_add_joint_ball(att, _joint_radius(bname))
			_add_joint_ring(att, _joint_radius(bname), rest_global[i], rest_global[first_child[i]])
		elif not has_child:
			_add_joint_ball(att, _tip_radius(bname))

	# ---- 5. 抓取点 ----
	var handles := {}
	var grab_cfgs := HumanoidDefinition.grabs("classic", false)
	for bname in grab_cfgs.keys():
		if not index.has(bname):
			continue
		var cfg: Dictionary = grab_cfgs[bname]
		var h := GrabHandle.new()
		h.setup(bname, float(cfg.get("radius", 0.07)))
		attachments[bname].add_child(h)
		handles[bname] = h

	return {"skeleton": skel, "handles": handles, "index": index}


# ---------------------------------------------------------------- 材质

static func _mat(key: String) -> StandardMaterial3D:
	if _mat_cache.has(key):
		return _mat_cache[key]

	var m := StandardMaterial3D.new()
	m.roughness = 0.66
	m.metallic = 0.0
	m.rim_enabled = true
	m.rim = 0.35
	m.rim_tint = 0.45

	match key:
		"wood_l":
			m.albedo_color = WOOD_LEFT
		"wood_r":
			m.albedo_color = WOOD_RIGHT
		"joint":
			m.albedo_color = JOINT_COLOR
			m.roughness = 0.5
			m.rim = 0.25
		"brass":
			m.albedo_color = BRASS_COLOR
			m.roughness = 0.34
			m.metallic = 0.85
			m.rim = 0.15
		_:
			m.albedo_color = WOOD_CENTER

	_mat_cache[key] = m
	return m


static func _wood_for(bone_name: String) -> StandardMaterial3D:
	if bone_name.begins_with("L_"):
		return _mat("wood_l")
	if bone_name.begins_with("R_"):
		return _mat("wood_r")
	return _mat("wood_c")


# ---------------------------------------------------------------- 网格件

## 肢体段：胶囊从「本骨原点」拉到「首个子骨原点」
static func _add_limb(att: Node3D, from: Transform3D, to: Transform3D, bone_name: String) -> void:
	var offset := to.origin - from.origin
	var length := offset.length()
	if length < 0.005:
		return
	var dir := offset.normalized()

	var mi := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	var radius := _limb_radius(bone_name)
	# 胶囊总高必须 >= 2×半径，短骨（脖子）按比例让位
	cap.radius = minf(radius, length * 0.48)
	cap.height = maxf(length, cap.radius * 2.05)
	cap.radial_segments = 16
	cap.rings = 6
	mi.mesh = cap
	mi.material_override = _wood_for(bone_name)
	# CapsuleMesh 默认沿 +Y，转到「本骨 → 子骨」方向，放在中点
	mi.transform = Transform3D(Basis(Quaternion(Vector3.UP, dir)), offset * 0.5)
	att.add_child(mi)


## 按骨名定粗细 —— 只按段长算会让躯干比胳膊还细，比例不像人
static func _limb_radius(bone_name: String) -> float:
	match bone_name:
		"Spine": return 0.062
		"Chest": return 0.070
		"Neck": return 0.030
		"L_Clavicle", "R_Clavicle": return 0.038
		"L_UpperArm", "R_UpperArm": return 0.047
		"L_LowerArm", "R_LowerArm": return 0.040
		"L_UpperLeg", "R_UpperLeg": return 0.062
		"L_LowerLeg", "R_LowerLeg": return 0.052
		"L_Foot", "R_Foot": return 0.040
		_: return clampf(0.185 * 0.28, 0.024, 0.050)


## 关节球：略大一圈，深色胡桃木，负责"看得出这是可转的关节"
static func _add_joint_ball(att: Node3D, radius: float) -> void:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = 18
	sm.rings = 10
	mi.mesh = sm
	mi.material_override = _mat("joint")
	att.add_child(mi)


## 黄铜销钉环：垂直于肢体方向套在关节上，木质人偶的标志性细节
static func _add_joint_ring(att: Node3D, radius: float, from: Transform3D, to: Transform3D) -> void:
	var offset := to.origin - from.origin
	if offset.length() < 0.01:
		return
	var dir := offset.normalized()

	var mi := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = radius * 0.92
	torus.outer_radius = radius * 1.18
	torus.rings = 20
	torus.ring_segments = 8
	mi.mesh = torus
	mi.material_override = _mat("brass")
	# TorusMesh 绕 +Y 轴展开，把 +Y 转到肢体方向
	mi.transform = Transform3D(Basis(Quaternion(Vector3.UP, dir)), Vector3.ZERO)
	att.add_child(mi)


static func _add_head(att: Node3D) -> void:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.094
	sm.height = 0.188
	sm.radial_segments = 24
	sm.rings = 14
	mi.mesh = sm
	mi.material_override = _mat("wood_c")
	# 稍微压扁一点更像头，同时底部与脖子胶囊重叠，不留缝
	mi.position = Vector3(0.0, 0.078, 0.0)
	mi.scale = Vector3(1.0, 1.06, 1.0)
	att.add_child(mi)

	# 脖子处一个黄铜环
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.028
	torus.outer_radius = 0.040
	torus.rings = 20
	torus.ring_segments = 8
	ring.mesh = torus
	ring.material_override = _mat("brass")
	ring.position = Vector3(0.0, -0.014, 0.0)
	att.add_child(ring)


# ---------------------------------------------------------------- 尺寸表

static func _wants_joint(bone_name: String) -> bool:
	return bone_name in ["Hips", "Chest", "Neck", "L_Clavicle", "R_Clavicle",
		"L_UpperArm", "R_UpperArm", "L_LowerArm", "R_LowerArm",
		"L_UpperLeg", "R_UpperLeg", "L_LowerLeg", "R_LowerLeg"]


static func _joint_radius(bone_name: String) -> float:
	match bone_name:
		"Hips": return 0.075
		"Chest": return 0.070
		"Neck": return 0.050
		"L_UpperArm", "R_UpperArm": return 0.058
		"L_UpperLeg", "R_UpperLeg": return 0.065
		"L_LowerArm", "R_LowerArm": return 0.048
		"L_LowerLeg", "R_LowerLeg": return 0.052
		_: return 0.045


static func _tip_radius(bone_name: String) -> float:
	match bone_name:
		"L_Hand", "R_Hand": return 0.046
		"L_Toes", "R_Toes": return 0.038
		"Head": return 0.098
		_: return 0.040
