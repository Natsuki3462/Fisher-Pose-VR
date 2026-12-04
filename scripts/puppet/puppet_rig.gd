class_name PuppetRig
extends Node3D
## 人偶摆姿核心：抓取状态机 + 三种驱动模式 + 双手同抓 + 撤销 / 重置 / 镜像。
##
## 关键设计（双手同抓的必要条件）：
##   BoneGrabber 的 _process 只把「想要的目标点/朝向」写进 _grabs，**不解算**；
##   PuppetRig 自己的 _process（process_priority = 100，跑在所有抓取器之后）
##   把同一根骨上的多只手**合并成一个目标**再统一解算一次。
##   如果每只手各自解算，后一只手会覆盖前一只，两只手会互相打架。
##
## 所有骨骼运算都在「骨架空间」里做，木偶整体被移动/旋转不影响解算。

signal pose_changed
signal grab_started(bone_name: String, hand_count: int)
signal grab_ended(bone_name: String)

const SMOOTH_SPEED := 22.0     # 目标点平滑速度，越大越跟手、越小越稳
const ORIENT_SMOOTH_SPEED := 18.0  # 手柄朝向平滑，压掉追踪噪声
const MAX_HISTORY := 30
const SERIALIZED_SCENE := "res://scenes/PuppetModel.tscn"
const CUSTOM_SCENE := "res://assets/puppet_custom.glb"
const STYLE_CFG := "res://data/style.cfg"

var skeleton: Skeleton3D
var handles: Dictionary = {}          # bone_name -> GrabHandle
var bone_index: Dictionary = {}       # bone_name -> int

# 当前使用的骨架样式：classic（原版木质人偶）/ custom（自定义 VRM 模型）
var style := "classic"        # classic / custom（给人看的样式名）
var bone_set := "classic"     # classic / vrm（查骨骼表用的键）
var fingers_enabled := false
var model_height := HumanoidDefinition.HEIGHT
var root_bone := HumanoidDefinition.ROOT_BONE
var grab_cfgs: Dictionary = {}        # bone_name -> 抓取配置（按当前样式解析后）

var _grabs: Dictionary = {}           # controller_id -> 抓取状态
var _bone_target: Dictionary = {}     # bone_name -> Vector3（合并后的平滑目标）
var _history: Array = []


func _ready() -> void:
	# 必须晚于所有 BoneGrabber 的 _process，否则本帧拿到的是上一帧的输入
	process_priority = 100
	_read_style_config()
	_load_model()
	grab_cfgs = HumanoidDefinition.grabs(bone_set, fingers_enabled)
	_ensure_handles()
	reset_pose()
	print("[PuppetRig] 样式=%s 骨骼=%d 抓取点=%d 手指=%s" % [
		style, skeleton.get_bone_count(), handles.size(), "开" if fingers_enabled else "关"])


## data/style.cfg 由 replace.bat 改写，切换样式不需要改代码
func _read_style_config() -> void:
	var cfg := {"style": "classic", "fingers": "0"}
	var f := FileAccess.open(STYLE_CFG, FileAccess.READ)
	if f != null:
		while not f.eof_reached():
			var line := f.get_line().strip_edges()
			if line == "" or line.begins_with("#"):
				continue
			var kv := line.split("=", true, 1)
			if kv.size() == 2:
				cfg[kv[0].strip_edges()] = kv[1].strip_edges()
	style = String(cfg.get("style", "classic"))
	if style != "custom":
		style = "classic"
	var fv := String(cfg.get("fingers", "0")).to_lower()
	fingers_enabled = fv in ["1", "true", "yes", "on"]
	bone_set = "vrm" if style == "custom" else "classic"
	model_height = 1.55 if style == "custom" else HumanoidDefinition.HEIGHT
	root_bone = HumanoidDefinition.bone("hips", bone_set)
	if root_bone == "":
		root_bone = HumanoidDefinition.ROOT_BONE


# ---------------------------------------------------------------- 模型加载

func _load_model() -> void:
	if style == "custom":
		_load_custom_model()
	else:
		_load_classic_model()

	bone_index.clear()
	for i in skeleton.get_bone_count():
		bone_index[skeleton.get_bone_name(i)] = i


## 原版：优先加载序列化场景（scenes/PuppetModel.tscn），没有就现场生成
func _load_classic_model() -> void:
	if ResourceLoader.exists(SERIALIZED_SCENE):
		var packed := load(SERIALIZED_SCENE) as PackedScene
		if packed != null:
			var inst := packed.instantiate()
			inst.name = "PuppetModel"
			add_child(inst)
			skeleton = inst.find_child("Skeleton", true, false) as Skeleton3D
			_collect_handles(inst)

	if skeleton == null:
		var built := PuppetBuilder.build(self)
		skeleton = built["skeleton"]
		handles = built["handles"]
		print("[PuppetRig] 程序化生成木质人偶")
	else:
		print("[PuppetRig] 已加载序列化木质人偶（抓取点 %d 个）" % handles.size())


## 自定义：直接加载 GLB（VRM 改名而来），骨架、蒙皮、手指骨都由引擎导入
func _load_custom_model() -> void:
	var packed := load(CUSTOM_SCENE) as PackedScene
	if packed == null:
		push_error("自定义模型加载失败: %s —— 回退到原版样式" % CUSTOM_SCENE)
		style = "classic"
		bone_set = "classic"
		model_height = HumanoidDefinition.HEIGHT
		root_bone = HumanoidDefinition.ROOT_BONE
		_load_classic_model()
		return

	var inst := packed.instantiate()
	inst.name = "PuppetModel"
	add_child(inst)

	var skels := inst.find_children("*", "Skeleton3D", true, false)
	if skels.is_empty():
		push_error("自定义模型里没有 Skeleton3D —— 回退到原版样式")
		inst.queue_free()
		style = "classic"
		bone_set = "classic"
		model_height = HumanoidDefinition.HEIGHT
		root_bone = HumanoidDefinition.ROOT_BONE
		_load_classic_model()
		return

	skeleton = skels[0] as Skeleton3D
	print("[PuppetRig] 已加载自定义模型 %s（骨骼 %d）" % [CUSTOM_SCENE, skeleton.get_bone_count()])


## 给当前骨架补上抓取点。原版人偶由 PuppetBuilder 建好；自定义模型这里按语义表建。
func _ensure_handles() -> void:
	for bone_name in grab_cfgs.keys():
		if handles.has(bone_name):
			continue
		var idx: int = bone_index.get(bone_name, -1)
		if idx < 0:
			continue
		var att := skeleton.get_node_or_null("Att_" + bone_name) as BoneAttachment3D
		if att == null:
			att = BoneAttachment3D.new()
			att.name = "Att_" + bone_name
			att.bone_name = bone_name
			skeleton.add_child(att)
		var h := GrabHandle.new()
		h.setup(bone_name, float(grab_cfgs[bone_name].get("radius", 0.06)))
		att.add_child(h)
		handles[bone_name] = h


func _collect_handles(node: Node) -> void:
	for child in node.get_children():
		var gh := child as GrabHandle
		if gh != null:
			handles[gh.bone_name] = gh
		_collect_handles(child)


# ---------------------------------------------------------------- 坐标换算

func to_skeleton_space(world_pos: Vector3) -> Vector3:
	return skeleton.global_transform.affine_inverse() * world_pos


func basis_to_skeleton(world_basis: Basis) -> Basis:
	return skeleton.global_transform.basis.orthonormalized().inverse() * world_basis.orthonormalized()


func bone_world_position(bone_name: String) -> Vector3:
	var i: int = bone_index.get(bone_name, -1)
	if i < 0:
		return global_position
	return skeleton.global_transform * skeleton.get_bone_global_pose(i).origin


# ---------------------------------------------------------------- 抓取：注册与输入

func begin_grab(controller_id: String, bone_name: String, world_pos: Vector3, world_basis: Basis) -> bool:
	if _grabs.has(controller_id):
		return false
	if not grab_cfgs.has(bone_name):
		return false
	if not bone_index.has(bone_name):
		return false

	var cfg: Dictionary = grab_cfgs[bone_name]
	var idx: int = bone_index[bone_name]
	var p := to_skeleton_space(world_pos)
	var bone_pos := skeleton.get_bone_global_pose(idx).origin
	var already := hand_count_for(bone_name)

	# 同一根骨只在「第一只手」抓上去时记一次撤销点
	if already == 0:
		push_history()

	var state := {
		"bone": bone_name,
		"idx": idx,
		"mode": cfg["mode"],
		"offset": bone_pos - p,      # 抓取时骨骼相对手柄的偏移，避免"吸"到手上
		"want": bone_pos,
		"ctrl_basis": basis_to_skeleton(world_basis),
		"q_ctrl": basis_to_skeleton(world_basis).get_rotation_quaternion(),
		"pole_dir": Vector3(0.0, 0.0, 1.0),
		"aim_child": -1,
		"chain": [],
		"terminal": false,
		"q_offset": Quaternion(),
		"ctrl_q_grab": basis_to_skeleton(world_basis).get_rotation_quaternion(),
		"twist_applied": 0.0,
	}

	match String(cfg["mode"]):
		"ik":
			var chain: Array = cfg["chain"]
			var i0: int = bone_index[chain[0]]
			var i1: int = bone_index[chain[1]]
			var i2: int = bone_index[chain[2]]
			state["chain"] = [i0, i1, i2]
			state["terminal"] = bool(cfg.get("terminal", false))
			# 弯曲平面在抓取瞬间锁定一次，之后整段抓取都用它 ——
			# 每帧用「当前中关节位置」重算的话，肢体接近伸直时极向量退化，
			# 肘/膝会在两个方向之间随机翻面（这就是"关节随机偏转"）
			var root_p := skeleton.get_bone_global_pose(i0).origin
			var mid_p := skeleton.get_bone_global_pose(i1).origin
			var end_p := skeleton.get_bone_global_pose(i2).origin
			var axis := (end_p - root_p).normalized()
			var pole: Vector3 = mid_p - root_p
			pole -= axis * pole.dot(axis)
			if pole.length() < 0.03:
				pole = cfg.get("pole", Vector3(0.0, 0.0, 1.0))
				pole -= axis * pole.dot(axis)
				if pole.length() < 0.03:
					pole = Vector3.RIGHT - axis * Vector3.RIGHT.dot(axis)
			state["pole_dir"] = pole.normalized()
		"aim":
			var child_i: int = bone_index[String(cfg["aim_child"])]
			state["aim_child"] = child_i
			# 抓中关节（肘/膝）时旋转的是上一级，关节才会跟着手走
			if cfg.has("drive"):
				var di: int = bone_index.get(String(cfg["drive"]), -1)
				if di >= 0:
					state["idx"] = di
			# 关键修复：aim 模式要让「子骨」跟手走，所以偏移必须按子骨位置算。
			# 之前按骨骼原点算，目标点正好落在骨骼自己身上，方向向量是零长度 →
			# 手一抖就变成一个几厘米的噪声方向 → 整根骨朝随机方向甩。
			state["offset"] = skeleton.get_bone_global_pose(child_i).origin - p

	# 需要跟手柄旋转的模式：记录「手柄基 → 骨骼基」的固定偏差
	if String(cfg["mode"]) == "rotate" or bool(state["terminal"]):
		var cur := skeleton.get_bone_global_pose(idx).basis.orthonormalized()
		state["q_offset"] = ((state["ctrl_basis"] as Basis).inverse() * cur).get_rotation_quaternion()

	_grabs[controller_id] = state
	if not _bone_target.has(bone_name):
		_bone_target[bone_name] = bone_pos

	grab_started.emit(bone_name, already + 1)
	return true


## 每帧由 BoneGrabber 调用：只写输入，不解算。
func set_grab_input(controller_id: String, world_pos: Vector3, world_basis: Basis) -> void:
	if not _grabs.has(controller_id):
		return
	var s: Dictionary = _grabs[controller_id]
	s["want"] = to_skeleton_space(world_pos) + (s["offset"] as Vector3)
	s["ctrl_basis"] = basis_to_skeleton(world_basis)


func end_grab(controller_id: String) -> void:
	if not _grabs.has(controller_id):
		return
	var bone_name: String = _grabs[controller_id]["bone"]
	_grabs.erase(controller_id)
	if hand_count_for(bone_name) == 0:
		_bone_target.erase(bone_name)
	grab_ended.emit(bone_name)


func is_grabbing(controller_id: String) -> bool:
	return _grabs.has(controller_id)


func grabbed_bone(controller_id: String) -> String:
	return String(_grabs[controller_id]["bone"]) if _grabs.has(controller_id) else ""


func active_grab_count() -> int:
	return _grabs.size()


## 某根骨当前被几只手抓着（0/1/2）
func hand_count_for(bone_name: String) -> int:
	var n := 0
	for cid in _grabs:
		if String(_grabs[cid]["bone"]) == bone_name:
			n += 1
	return n


func dual_grab_bones() -> Array:
	var out: Array = []
	for bone in _bone_target.keys():
		if hand_count_for(bone) >= 2:
			out.append(bone)
	return out


# ---------------------------------------------------------------- 统一解算

func _process(delta: float) -> void:
	if not _grabs.is_empty():
		_solve_all(delta)
		pose_changed.emit()
	# 高亮状态每帧刷新，松手后才能正确回到"无人抓"的样子
	_update_handle_states()


func _solve_all(delta: float) -> void:
	# 按骨分组
	var groups := {}
	for cid in _grabs:
		var s: Dictionary = _grabs[cid]
		var bone: String = s["bone"]
		if not groups.has(bone):
			groups[bone] = []
		groups[bone].append(s)

	# 根→末的顺序解算，父骨先动，子骨后修正
	var order: Array = groups.keys()
	order.sort_custom(func(a, b): return int(bone_index[a]) < int(bone_index[b]))

	for bone in order:
		_solve_bone(bone, groups[bone], delta)


func _solve_bone(bone: String, states: Array, delta: float) -> void:
	# ---- 多手目标合并：取各手期望位置的平均 ----
	var merged := Vector3.ZERO
	for s in states:
		merged += s["want"] as Vector3
	merged /= float(states.size())

	var w := TwoBoneIK.smooth_weight(SMOOTH_SPEED, delta)
	var cur: Vector3 = _bone_target.get(bone, merged)
	cur = cur.lerp(merged, w)
	_bone_target[bone] = cur

	# 手柄朝向也做一次平滑：追踪噪声直接灌进骨骼会让手腕/头一直轻微抖
	var wq := TwoBoneIK.smooth_weight(ORIENT_SMOOTH_SPEED, delta)
	for s in states:
		var tq := (s["ctrl_basis"] as Basis).get_rotation_quaternion()
		s["q_ctrl"] = (s["q_ctrl"] as Quaternion).slerp(tq, wq)

	var s0: Dictionary = states[0]
	var basis_avg := _average_basis(states)

	match String(s0["mode"]):
		"ik":
			var chain: Array = s0["chain"]
			var i0 := int(chain[0])
			var i1 := int(chain[1])
			var i2 := int(chain[2])
			TwoBoneIK.solve(skeleton, i0, i1, i2, cur, s0["pole_dir"] as Vector3)
			if bool(s0["terminal"]):
				TwoBoneIK.set_bone_global_orientation(skeleton, i2, basis_avg)
		"aim":
			var child := int(s0["aim_child"])
			if child >= 0:
				TwoBoneIK.aim_bone_at(skeleton, int(s0["idx"]), child, cur)
				# 方向由瞄准（位置）决定，扭转由手腕决定 —— 只取手柄旋转里绕骨轴的分量，
				# 这样既不会跟瞄准打架，又能让「转手腕」有效果
				_apply_twist(s0, int(s0["idx"]), child)
		"rotate":
			TwoBoneIK.set_bone_global_orientation(skeleton, int(s0["idx"]), basis_avg)


## aim 模式：把「手柄自抓取以来的旋转」中绕骨轴的那一部分加到骨头上。
## 只加差值（desired - applied），否则每帧累加会把骨头拧成麻花。
func _apply_twist(s: Dictionary, idx: int, child: int) -> void:
	var origin := skeleton.get_bone_global_pose(idx).origin
	var dir := skeleton.get_bone_global_pose(child).origin - origin
	if dir.length() < 0.001:
		return
	var axis := dir.normalized()

	var q_now: Quaternion = (s["ctrl_basis"] as Basis).get_rotation_quaternion()
	var dq: Quaternion = q_now * (s["ctrl_q_grab"] as Quaternion).inverse()
	if dq.w < 0.0:
		dq = Quaternion(-dq.x, -dq.y, -dq.z, -dq.w)
	var desired: float = dq.get_angle() * dq.get_axis().dot(axis)

	var delta: float = desired - float(s.get("twist_applied", 0.0))
	if absf(delta) < 0.0005:
		return
	# 绕骨轴转不会改变子骨方向，所以不会破坏瞄准结果
	TwoBoneIK.rotate_bone_global(skeleton, idx, Quaternion(axis, delta))
	s["twist_applied"] = desired


## 多手朝向合并：先统一半球，再逐分量相加归一化（等价于近似 slerp 平均）。
## 单手时就是它自己的目标朝向，不做任何额外处理。
func _average_basis(states: Array) -> Basis:
	if states.size() == 1:
		var s: Dictionary = states[0]
		return Basis(s["q_ctrl"] as Quaternion) * Basis(s["q_offset"] as Quaternion)

	var acc := Quaternion()
	var first := true
	for s in states:
		var q := (Basis(s["q_ctrl"] as Quaternion) * Basis(s["q_offset"] as Quaternion)).get_rotation_quaternion()
		if first:
			acc = q
			first = false
		else:
			if acc.dot(q) < 0.0:
				q = Quaternion(-q.x, -q.y, -q.z, -q.w)
			acc = Quaternion(acc.x + q.x, acc.y + q.y, acc.z + q.z, acc.w + q.w)

	if acc.length() < 0.001:
		return Basis()
	return Basis(acc.normalized())


## 被抓的关节环高亮：单手 = 青色，双手 = 金色
func _update_handle_states() -> void:
	for bone in handles.keys():
		var h: GrabHandle = handles[bone]
		if not is_instance_valid(h):
			continue
		var n := hand_count_for(bone)
		h.set_grabbed_count(n)


# ---------------------------------------------------------------- 重置 / 镜像 / 撤销

func reset_pose() -> void:
	push_history()
	for i in skeleton.get_bone_count():
		skeleton.set_bone_pose_rotation(i, Quaternion())
		skeleton.set_bone_pose_position(i, skeleton.get_bone_rest(i).origin)
		skeleton.set_bone_pose_scale(i, Vector3.ONE)
	pose_changed.emit()


func mirror_pose() -> void:
	push_history()
	var saved := {}
	for i in skeleton.get_bone_count():
		saved[skeleton.get_bone_name(i)] = skeleton.get_bone_pose(i)

	for pair in HumanoidDefinition.mirror_pairs(bone_set):
		var a: int = bone_index[pair[0]]
		var b: int = bone_index[pair[1]]
		skeleton.set_bone_pose(a, _mirrored(saved[pair[1]]))
		skeleton.set_bone_pose(b, _mirrored(saved[pair[0]]))

	for center in HumanoidDefinition.center_bones(bone_set):
		var i: int = bone_index[center]
		skeleton.set_bone_pose(i, _mirrored(saved[center]))

	pose_changed.emit()


func _mirrored(t: Transform3D) -> Transform3D:
	# 跨 YZ 平面镜像：R' = M·R·M，M = diag(-1, 1, 1)
	var m := Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1))
	return Transform3D(m * t.basis * m, Vector3(-t.origin.x, t.origin.y, t.origin.z))


func push_history() -> void:
	var snap: Array[Transform3D] = []
	for i in skeleton.get_bone_count():
		snap.append(skeleton.get_bone_pose(i))
	_history.append(snap)
	if _history.size() > MAX_HISTORY:
		_history.pop_front()


func undo() -> bool:
	if _history.is_empty():
		return false
	var snap: Array = _history.pop_back()
	for i in mini(snap.size(), skeleton.get_bone_count()):
		skeleton.set_bone_pose(i, snap[i])
	pose_changed.emit()
	return true


func can_undo() -> bool:
	return not _history.is_empty()
