extends SceneTree
## 窗口模式下的渲染自检：摆姿势 → 导出 JSON → 渲染人偶图 → 存 output/。
## 必须带窗口跑（--headless 的 dummy 渲染器拿不到图）：
##   ./.tools/Godot_v4.4-stable_win64_console.exe --path . --script tools/render_test.gd

var _rig: PuppetRig
var _frame := 0
var _rendered := false


func _process(_delta: float) -> bool:
	_frame += 1

	if _frame == 1:
		var host := Node3D.new()
		root.add_child(host)
		_rig = PuppetRig.new()
		host.add_child(_rig)
		return false

	if _frame == 2:
		# 摆一个一眼能认出来的姿势：左臂抬起、右肘弯、右腿前迈
		# 骨名按当前样式解析，两套骨架都能跑
		var wrist := HumanoidDefinition.bone("l_wrist", _rig.bone_set)
		var elbow := HumanoidDefinition.bone("r_elbow", _rig.bone_set)
		var knee := HumanoidDefinition.bone("r_knee", _rig.bone_set)

		var lh := _rig.bone_world_position(wrist)
		_rig.begin_grab("right_hand", wrist, lh, Basis())
		_rig.set_grab_input("right_hand", lh + Vector3(0.38, 0.50, 0.05), Basis())

		var re := _rig.bone_world_position(elbow)
		_rig.begin_grab("left_hand", elbow, re, Basis())
		_rig.set_grab_input("left_hand", re + Vector3(-0.28, 0.10, -0.18), Basis())
		return false

	if _frame == 26:
		_rig.end_grab("right_hand")
		_rig.end_grab("left_hand")

		var knee := HumanoidDefinition.bone("r_knee", _rig.bone_set)
		var rl := _rig.bone_world_position(knee)
		_rig.begin_grab("right_hand", knee, rl, Basis())
		_rig.set_grab_input("right_hand", rl + Vector3(0.05, -0.02, 0.22), Basis())
		return false

	if _frame == 34:
		_rig.end_grab("right_hand")
		var built := PoseExporter.build(_rig, "render_test")
		if not built.is_empty():
			_render(built)
		return false

	if _frame == 70:
		return true

	return false


func _render(built: Dictionary) -> void:
	var stem: String = built["stem"]
	var dir: String = built["dir"]
	var path := dir.path_join(stem + "_image2.png")
	var ok: bool = await PoseRenderer.capture(_rig, path)
	_rendered = ok
	print("[render_test] 人偶图渲染 %s → %s" % ["成功" if ok else "失败", path])
	if ok:
		var img := Image.load_from_file(path)
		print("[render_test] 尺寸 %s，非空 %s" % [img.get_size(), not img.is_empty()])

	# 和面板里一样的第三步：写 Fisher 可直接加载的存档
	var record: Dictionary = built["record"]
	record["image2"] = stem + "_image2.png"
	var written := PoseExporter.write_fisher(record, dir, stem, path if ok else "")
	print("[render_test] 导出 → ", written if written != "" else "写入失败")
