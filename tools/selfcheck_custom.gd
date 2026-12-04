extends SceneTree
## 自定义模型（VRM）样式自检：
##   1. 切换样式 → 加载 GLB，检查骨架 / 手指骨 / 抓取点
##   2. 抓手腕 → 验证手指**跟着手走**（绑定正确）
##   3. 抓指尖 → 验证手指**能单独掰弯**（手指 IK）
##   4. 导出 → 验证 JSON 里带了全部骨骼与 Fisher 映射
##   5. 切回原版 → 验证完全恢复
##
## 运行：
##   ./.tools/Godot_v4.4-stable_win64_console.exe --headless --path . --script tools/selfcheck_custom.gd

const CFG := "res://data/style.cfg"
const OUTPUT := "res://output"

var _rig: PuppetRig
var _host: Node3D
var _frame := 0
var _fail := 0

var _finger_start := Vector3()
var _hand_start := Vector3()
var _index_tip := "J_Bip_L_Index3"
var _index_bones := ["J_Bip_L_Index1", "J_Bip_L_Index2", "J_Bip_L_Index3"]
var _hand_bone := "J_Bip_L_Hand"
var _saved_cfg := ""


func _process(_delta: float) -> bool:
	_frame += 1

	if _frame == 1:
		# 仓库里不含自定义模型（版权原因），没有就跳过，不算失败
		if not ResourceLoader.exists(PuppetRig.CUSTOM_SCENE):
			print("\n=== 跳过：没有 %s ===" % PuppetRig.CUSTOM_SCENE)
			print("    想跑这个自检，先放一个 VRM/GLB 进去（见 assets/README.md）")
			return true
		_saved_cfg = FileAccess.get_file_as_string(CFG)
		_write_style("custom", true)
		_spawn()
		return false

	if _frame == 8:
		_phase_1_structure()
		return false

	if _frame == 10:
		# 记录初始位置
		_finger_start = _rig.bone_world_position(_index_tip)
		_hand_start = _rig.bone_world_position(_hand_bone)
		# 抓手腕，把手抬高 15cm
		var p := _rig.bone_world_position(_hand_bone)
		if not _rig.begin_grab("right_hand", _hand_bone, p, Basis()):
			_fail += 1
			print("  [FAIL] 抓取手腕失败")
		_rig.set_grab_input("right_hand", p + Vector3(0.0, 0.15, 0.0), Basis())
		return false

	if _frame == 60:
		var finger_now := _rig.bone_world_position(_index_tip)
		var hand_now := _rig.bone_world_position(_hand_bone)
		var hand_moved := hand_now.distance_to(_hand_start)
		var finger_moved := finger_now.distance_to(_finger_start)
		_check("手腕被抬动", hand_moved > 0.05, true)
		# 手指跟手走的距离应该和手腕接近（刚性跟随）
		_check("手指跟随手腕移动", finger_moved > 0.05, true)
		print("    手腕位移 %.3f m / 食指指尖位移 %.3f m" % [hand_moved, finger_moved])
		_rig.end_grab("right_hand")
		return false

	if _frame == 70:
		# 抓食指指尖，往回掰
		_finger_start = _rig.bone_world_position(_index_tip)
		var tip := _rig.bone_world_position(_index_tip)
		if not _rig.begin_grab("left_hand", _index_tip, tip, Basis()):
			_fail += 1
			print("  [FAIL] 抓取指尖失败（手指抓取点没建出来？）")
			return false
		# 往掌心方向拉：-X 是手指方向，往 +X 收
		_rig.set_grab_input("left_hand", tip + Vector3(0.045, -0.02, 0.0), Basis())
		return false

	if _frame == 120:
		var tip_now := _rig.bone_world_position(_index_tip)
		var moved := tip_now.distance_to(_finger_start)
		_check("指尖被掰动", moved > 0.01, true)
		print("    食指指尖位移 %.3f m" % moved)
		# 中节骨必须跟着转（说明是整根手指在弯，不是只有末端）
		var mid_rot := _rig.skeleton.get_bone_pose(_rig.bone_index["J_Bip_L_Index2"]).basis.get_rotation_quaternion()
		_check("中节骨参与弯曲", rad_to_deg(mid_rot.get_angle()) > 1.0, true)
		print("    中节骨旋转 %.2f°" % rad_to_deg(mid_rot.get_angle()))
		_rig.end_grab("left_hand")
		return false

	if _frame == 130:
		_phase_4_export()
		return false

	if _frame == 140:
		# 切回原版
		_write_style("classic", false)
		_spawn()
		return false

	if _frame == 150:
		_check("切回后样式", _rig.style, "classic")
		_check("切回后骨骼数", _rig.skeleton.get_bone_count(), 21)
		_check("切回后抓取点", _rig.handles.size(), 11)
		var has_finger := false
		for b in _rig.handles.keys():
			if String(b).contains("Index"):
				has_finger = true
		_check("原版无手指抓取点", has_finger, false)
		if _saved_cfg == "":
			DirAccess.remove_absolute(ProjectSettings.globalize_path(CFG))
		else:
			var f := FileAccess.open(CFG, FileAccess.WRITE)
			f.store_string(_saved_cfg)
			f.close()
		print("\n=== 自定义样式自检结束：%s（失败 %d 项）===" % ["通过" if _fail == 0 else "有失败", _fail])
		return true

	return false


func _spawn() -> void:
	if _host != null and is_instance_valid(_host):
		_host.queue_free()
	_host = Node3D.new()
	root.add_child(_host)
	_rig = PuppetRig.new()
	_host.add_child(_rig)


func _write_style(style: String, fingers: bool) -> void:
	var f := FileAccess.open(CFG, FileAccess.WRITE)
	f.store_string("# 自检临时写入\nstyle=%s\nfingers=%d\n" % [style, 1 if fingers else 0])
	f.close()


func _phase_1_structure() -> void:
	_check("样式", _rig.style, "custom")
	_check("骨骼表", _rig.bone_set, "vrm")
	_check("骨骼数 165", _rig.skeleton.get_bone_count(), 165)

	var fingers := 0
	for i in _rig.skeleton.get_bone_count():
		var n := _rig.skeleton.get_bone_name(i)
		if "Index" in n or "Middle" in n or "Ring" in n or "Little" in n or "Thumb" in n:
			fingers += 1
	_check("手指骨 30 根", fingers, 30)

	# 11 个身体抓取点 + 10 个指尖
	_check("抓取点 21 个", _rig.handles.size(), 21)
	var finger_handles := 0
	for b in _rig.handles.keys():
		if String(b).ends_with("3") and String(b).contains("_Bip_"):
			finger_handles += 1
	_check("指尖抓取点 10 个", finger_handles, 10)

	# 语义映射抽查
	for pair in [["hips", "J_Bip_C_Hips"], ["l_shoulder", "J_Bip_L_UpperArm"],
			["l_wrist", "J_Bip_L_Hand"], ["l_ankle", "J_Bip_L_Foot"]]:
		var got := HumanoidDefinition.bone(String(pair[0]), "vrm")
		_check("语义 %s" % pair[0], got, pair[1])

	# 关键点解析
	_check("语义关键点 19 个", HumanoidDefinition.joints("vrm").size(), 19)
	# Fisher 映射
	var fm := HumanoidDefinition.fisher_map("vrm")
	_check("Fisher 映射含 pelvis", fm.get("J_Bip_C_Hips", ""), "pelvis")
	_check("Fisher 映射含 upperarm_l", fm.get("J_Bip_L_UpperArm", ""), "upperarm_l")


func _phase_4_export() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	var built := PoseExporter.build(_rig, "custom_test")
	if built.is_empty():
		_fail += 1
		print("  [FAIL] 构建导出数据失败")
		return
	var data: Dictionary = built["data"]
	_check("导出骨骼数 165", data["bones"].size(), 165)
	_check("导出关键点 19", data["joints"].size(), 19)
	var fb: Dictionary = data["fisher_pose"]["record"]["doc"]["pose"]["bones"]
	if fb.is_empty():
		_fail += 1
		print("  [FAIL] fisher bones 为空")
	else:
		print("  [ OK ] fisher bones %d 根，例: %s" % [fb.size(), fb.keys().slice(0, 4)])
	var written := PoseExporter.write_fisher(built["record"], OUTPUT, built["stem"])
	print("  导出 → ", written if written != "" else "(写入失败)")
	if written != "":
		DirAccess.remove_absolute(ProjectSettings.globalize_path(written))


func _check(label: String, actual, expected) -> void:
	var ok := false
	if typeof(actual) == TYPE_INT and typeof(expected) == TYPE_INT:
		ok = int(actual) == int(expected)
	else:
		ok = actual == expected
	if ok:
		print("  [ OK ] %s" % label)
	else:
		_fail += 1
		print("  [FAIL] %s: 实际 %s / 期望 %s" % [label, actual, expected])
