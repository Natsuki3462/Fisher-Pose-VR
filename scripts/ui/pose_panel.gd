class_name PosePanel
extends Node3D
## 悬浮 3D 面板：导出 / 重置 / 镜像 / 撤销。
## 按钮是 Area3D（第 5 层），由 BoneGrabber 用扳机触发，不需要射线。

const UI_LAYER := 1 << 4
const PANEL_W := 0.36
const PANEL_H := 0.285
const BTN_W := 0.158
const BTN_H := 0.044

const BG_COLOR := Color(0.07, 0.08, 0.10, 0.94)
const BTN_COLOR := Color(0.16, 0.19, 0.24)
const BTN_HOVER := Color(0.24, 0.62, 0.86)
const BTN_QUIT := Color(0.34, 0.13, 0.14)


class PanelButton:
	extends Area3D

	var action := ""
	var panel: PosePanel
	var base_color := PosePanel.BTN_COLOR
	var _mesh: MeshInstance3D
	var _mat_res: StandardMaterial3D

	func setup(p_action: String, p_panel: PosePanel, size: Vector2, pos: Vector3, text: String,
			accent := PosePanel.BTN_COLOR) -> void:
		action = p_action
		panel = p_panel
		base_color = accent
		position = pos
		collision_layer = PosePanel.UI_LAYER
		collision_mask = 0
		monitorable = true
		monitoring = false
		add_to_group("pose_ui")

		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(size.x, size.y, 0.02)
		shape.shape = box
		shape.position = Vector3(0, 0, -0.01)
		add_child(shape)

		_mesh = MeshInstance3D.new()
		var quad := QuadMesh.new()
		quad.size = size
		_mesh.mesh = quad
		_mat_res = _mat(base_color)
		_mesh.material_override = _mat_res
		add_child(_mesh)

		var label := Label3D.new()
		label.text = text
		label.font_size = 48
		label.pixel_size = 0.00042
		label.modulate = Color(0.92, 0.95, 1.0)
		label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		label.no_depth_test = false
		label.position = Vector3(0, 0, 0.002)
		label.outline_size = 0
		add_child(label)

	func _mat(c: Color) -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = c
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		return m

	func set_hover(on: bool) -> void:
		if _mat_res:
			_mat_res.albedo_color = PosePanel.BTN_HOVER if on else base_color

	func press() -> void:
		if panel:
			panel.run(action)


var rig: PuppetRig
var _status: Label3D
var _hint: Label3D
var _built := false


func setup(p_rig: PuppetRig) -> void:
	rig = p_rig
	if not _built:
		_build()
		_built = true


func _build() -> void:
	var bg := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(PANEL_W, PANEL_H)
	bg.mesh = quad
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = BG_COLOR
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	bg.material_override = m
	bg.position = Vector3(0, 0, -0.004)
	add_child(bg)

	var title := Label3D.new()
	title.text = "木偶摆姿台"
	title.font_size = 56
	title.pixel_size = 0.00042
	title.modulate = Color(1, 1, 1)
	title.position = Vector3(0, PANEL_H * 0.5 - 0.032, 0.002)
	add_child(title)

	# 双手同抓提示（平时隐藏）
	_hint = Label3D.new()
	_hint.text = ""
	_hint.font_size = 36
	_hint.pixel_size = 0.00034
	_hint.modulate = Color(1.0, 0.78, 0.28)
	_hint.position = Vector3(0, PANEL_H * 0.5 - 0.062, 0.002)
	add_child(_hint)

	var items := [
		["export", "导出 JSON", Vector3(-BTN_W * 0.5 - 0.008, 0.030, 0), BTN_COLOR],
		["reset", "重置姿势", Vector3(BTN_W * 0.5 + 0.008, 0.030, 0), BTN_COLOR],
		["mirror", "左右镜像", Vector3(-BTN_W * 0.5 - 0.008, -0.028, 0), BTN_COLOR],
		["undo", "撤销", Vector3(BTN_W * 0.5 + 0.008, -0.028, 0), BTN_COLOR],
		["quit", "退出", Vector3(0.0, -0.086, 0), BTN_QUIT],
	]
	for it in items:
		var b := PanelButton.new()
		var w: float = 0.108 if String(it[0]) == "quit" else BTN_W
		b.setup(it[0], self, Vector2(w, BTN_H), it[2], it[1], it[3])
		add_child(b)

	_status = Label3D.new()
	_status.text = "左摇杆移动 · 右摇杆转身 · A/X 回原点 · Grip 抓关节"
	_status.font_size = 40
	_status.pixel_size = 0.00036
	_status.modulate = Color(0.65, 0.72, 0.82)
	_status.position = Vector3(0, -PANEL_H * 0.5 + 0.026, 0.002)
	add_child(_status)


func run(action: String) -> void:
	if rig == null:
		return
	match action:
		"export":
			_export()
		"reset":
			rig.reset_pose()
			_set_status("姿势已重置")
		"mirror":
			rig.mirror_pose()
			_set_status("已左右镜像")
		"undo":
			_set_status("已撤销" if rig.undo() else "没有可撤销的操作")
		"quit":
			_set_status("正在退出…")
			get_tree().quit()


## 导出 = 一个 VR_<时间戳>.json + 一张 VR_<时间戳>_image2.png。渲染要等两帧，所以这里是协程。
func _export() -> void:
	var built := PoseExporter.build(rig, "pcvr")
	if built.is_empty():
		_set_status("导出失败，看控制台")
		return

	var stem: String = built["stem"]
	var dir: String = built["dir"]
	var img_path: String = dir.path_join(stem + "_image2.png")
	_set_status("正在渲染人偶图…")

	var ok: bool = await PoseRenderer.capture(rig, img_path)

	var record: Dictionary = built["record"]
	record["image2"] = stem + "_image2.png"
	var path := PoseExporter.write_fisher(record, dir, stem, img_path if ok else "")

	if path != "" and ok:
		_set_status("已导出 %s.json + _image2.png" % stem)
	elif path != "":
		_set_status("已导出 %s.json（人偶图渲染失败）" % stem)
	else:
		_set_status("导出失败，看控制台")


func _process(_delta: float) -> void:
	if rig == null or _hint == null:
		return
	var dual := rig.dual_grab_bones()
	if dual.is_empty():
		if _hint.text != "":
			_hint.text = ""
	else:
		var text := "双手同抓：%s" % String(dual[0])
		if _hint.text != text:
			_hint.text = text


func _set_status(text: String) -> void:
	if _status:
		_status.text = text
	print("[PosePanel] ", text)
