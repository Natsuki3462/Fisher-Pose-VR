extends SceneTree
## 无头自检：建人偶 → 双手同抓同一根骨 → 摆姿 → 导出 JSON → 校验产物。
## 运行： ./.tools/Godot_v4.4-stable_win64_console.exe --headless --path . --script tools/selfcheck.gd

const STYLE_CFG := "res://data/style.cfg"

var _rig: PuppetRig
var _host: Node3D
var _frame := 0
var _fail := 0
var _saved_cfg := ""


func _process(_delta: float) -> bool:
	_frame += 1

	if _frame == 1:
		# 本脚本只测原版木质人偶：临时把配置改成 classic，跑完还原
		_saved_cfg = FileAccess.get_file_as_string(STYLE_CFG)
		var f := FileAccess.open(STYLE_CFG, FileAccess.WRITE)
		f.store_string("style=classic\nfingers=0\n")
		f.close()
		_host = Node3D.new()
		root.add_child(_host)
		_rig = PuppetRig.new()
		_host.add_child(_rig)
		return false

	if _frame == 2:
		_check("骨骼数 21", _rig.skeleton.get_bone_count(), 21)
		_check("抓取点 11", _rig.handles.size(), 11)
		return false

	if _frame == 3:
		# 双手同时抓同一根骨（左手腕）
		var p := _rig.bone_world_position("L_Hand")
		var ok1 := _rig.begin_grab("right_hand", "L_Hand", p, Basis())
		var ok2 := _rig.begin_grab("left_hand", "L_Hand", p + Vector3(0.06, 0, 0), Basis())
		_check("右手抓取成功", ok1, true)
		_check("左手抓同一根骨成功", ok2, true)
		_check("该骨手数 = 2", _rig.hand_count_for("L_Hand"), 2)
		_check("双手列表非空", _rig.dual_grab_bones().size(), 1)
		return false

	if _frame == 4:
		# 两只手一起把左手腕抬到斜上方，目标取平均
		var p := _rig.bone_world_position("L_Hand")
		_rig.set_grab_input("right_hand", p + Vector3(0.20, 0.35, 0.0), Basis())
		_rig.set_grab_input("left_hand", p + Vector3(0.30, 0.45, 0.0), Basis())
		return false

	if _frame == 12:
		var p2 := _rig.bone_world_position("L_Hand")
		var rest := 0.92   # 静止时左手腕高度约 0.92m
		_check("手腕被抬高（>1.1m）", p2.y > 1.1, true)
		print("  左手腕世界坐标 = ", p2)

		# 再抓右肘做一次 aim，确认混合模式不打架
		var e := _rig.bone_world_position("R_LowerArm")
		_rig.begin_grab("right_hand", "R_LowerArm", e, Basis())
		_rig.set_grab_input("right_hand", e + Vector3(-0.25, 0.1, -0.2), Basis())
		return false

	if _frame == 20:
		_rig.end_grab("left_hand")
		_check("松开左手后手数 = 1", _rig.hand_count_for("L_Hand"), 1)
		_rig.end_grab("right_hand")
		_check("全松后无双手骨", _rig.dual_grab_bones().size(), 0)

		# 镜像 + 撤销
		_rig.mirror_pose()
		_check("镜像后可撤销", _rig.can_undo(), true)

		# 现在只落一个 VR_*.json（Fisher 存档），完整数据在内存里校验
		var built := PoseExporter.build(_rig, "selfcheck")
		if built.is_empty():
			_fail += 1
			print("  [FAIL] 构建导出数据失败")
			return false
		var written := PoseExporter.write_fisher(built["record"], "res://output", built["stem"])
		if written == "":
			_fail += 1
			print("  [FAIL] 写 VR_*.json 失败")
		else:
			print("  导出成功 → ", written)
			_verify_json(built["data"], written)
			DirAccess.remove_absolute(ProjectSettings.globalize_path(written))
		return false

	if _frame == 22:
		_restore_cfg()
		print("\n=== 自检结束：%s（失败 %d 项）===" % ["通过" if _fail == 0 else "有失败", _fail])
		return true

	return false


func _check(label: String, actual, expected) -> void:
	if typeof(actual) == TYPE_INT and typeof(expected) == TYPE_INT:
		if actual != expected:
			_fail += 1
			print("  [FAIL] %s: 实际 %s / 期望 %s" % [label, actual, expected])
			return
	elif actual != expected:
		_fail += 1
		print("  [FAIL] %s: 实际 %s / 期望 %s" % [label, actual, expected])
		return
	print("  [ OK ] %s" % label)


func _verify_json(built_data: Dictionary, written_path: String) -> void:
	# 序列化 → 反序列化，验证 stringify() 的输出确实是合法 JSON
	var data = JSON.parse_string(PoseExporter.stringify(built_data))
	if data == null:
		_fail += 1
		print("  [FAIL] 序列化后的 JSON 解析失败")
		return
	print("  [ OK ] 数据可序列化，顶层键 = ", data.keys())

	for key in ["schema", "meta", "rig", "bones", "joints", "pose2d", "fisher_pose", "checksum"]:
		if not data.has(key):
			_fail += 1
			print("  [FAIL] 缺少顶层键 ", key)

	_check("骨骼条目数", data["bones"].size(), 21)
	_check("关键点数", data["joints"].size(), 19)
	_check("2D 点数", data["pose2d"]["joints"].size(), 19)

	var fisher_bones: Dictionary = data["fisher_pose"]["record"]["doc"]["pose"]["bones"]
	if fisher_bones.is_empty():
		_fail += 1
		print("  [FAIL] fisher_pose.bones 为空")
	else:
		print("  [ OK ] fisher_pose.bones = ", fisher_bones.keys())

	if not data["fisher_pose"].has("image2"):
		_fail += 1
		print("  [FAIL] fisher_pose.image2 缺失")
	else:
		print("  [ OK ] fisher_pose.image2 = ", data["fisher_pose"]["image2"])

	# 校验和自洽性
	var copy: Dictionary = data.duplicate(true)
	copy.erase("checksum")
	var expect := "sha256:" + PoseExporter.canonical(copy).sha256_text()
	if data["checksum"] != expect:
		_fail += 1
		print("  [FAIL] checksum 不自洽")
	else:
		print("  [ OK ] checksum 自洽")

	# 唯一落盘的那个文件必须是 Fisher 能直接加载的存档（doc 在顶层）
	if written_path == "":
		return
	var rec = JSON.parse_string(FileAccess.get_file_as_string(written_path))
	if rec == null or not (rec is Dictionary) or not rec.has("doc"):
		_fail += 1
		print("  [FAIL] 落盘的 VR_*.json 不是合法 Fisher 存档")
	elif not rec["doc"].has("pose") or rec["doc"]["pose"].get("bones", {}).is_empty():
		_fail += 1
		print("  [FAIL] VR_*.json 的 doc.pose.bones 为空")
	else:
		print("  [ OK ] VR_*.json 是 Fisher 存档（doc 在顶层，bones %d 根）" % rec["doc"]["pose"]["bones"].size())


func _restore_cfg() -> void:
	# 原本没有 style.cfg 就别造一个空的出来（那是 replace.bat 的职责）
	if _saved_cfg == "":
		DirAccess.remove_absolute(ProjectSettings.globalize_path(STYLE_CFG))
		return
	var f := FileAccess.open(STYLE_CFG, FileAccess.WRITE)
	if f != null:
		f.store_string(_saved_cfg)
		f.close()
