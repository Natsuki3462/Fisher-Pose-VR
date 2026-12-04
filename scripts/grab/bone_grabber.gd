class_name BoneGrabber
extends Area3D
## 手柄侧抓取器：一个球形检测区，负责
##   1) 找出最近的关节抓取点并高亮
##   2) grip 按下 → 交给 PuppetRig 开始抓取；松开 → 结束
##   3) trigger 按下 → 触发面板按钮
##   4) 抓到瞬间给一次震动反馈
##
## 双手同抓：两只手可以抓同一根骨，这里不做互斥。
## 本类每帧只把「手柄位姿」上报给 PuppetRig，真正的解算由它在帧末统一做一次，
## 否则后一只手会覆盖前一只手。
##
## 也支持"虚拟驱动"：没有手柄时（桌面调试）由 main.gd 每帧写入 virtual_transform。

const LAYER_CONTROLLER := 1 << 2
const LAYER_UI := 1 << 4
const DETECT_RADIUS := 0.045
const GRIP_THRESHOLD := 0.55
const TRIGGER_THRESHOLD := 0.6

var rig: PuppetRig
var controller: XRController3D
var controller_id := "right_hand"

var virtual_driven := false
var virtual_transform := Transform3D.IDENTITY
var virtual_grip := false
var virtual_trigger := false

var _hover: GrabHandle = null
var _hover_ui: Node = null
var _held: String = ""
var _trigger_latch := false


func _ready() -> void:
	collision_layer = LAYER_CONTROLLER
	collision_mask = GrabHandle.LAYER_HANDLE | LAYER_UI
	monitoring = true
	monitorable = false

	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = DETECT_RADIUS
	shape.shape = sphere
	add_child(shape)


func _process(delta: float) -> void:
	if rig == null:
		return

	_update_hover()
	_handle_ui()
	_handle_grab(delta)


# ---------------------------------------------------------------- 位姿来源

func current_transform() -> Transform3D:
	if virtual_driven:
		return virtual_transform
	return controller.global_transform if controller != null else global_transform


func _grip_value() -> float:
	if virtual_driven:
		return 1.0 if virtual_grip else 0.0
	return controller.get_float("grip") if controller != null else 0.0


func _trigger_pressed() -> bool:
	if virtual_driven:
		return virtual_trigger
	return controller.get_float("trigger") > TRIGGER_THRESHOLD if controller != null else false


# ---------------------------------------------------------------- 悬停

func _update_hover() -> void:
	var best: GrabHandle = null
	var best_d := INF
	for area in get_overlapping_areas():
		if area is GrabHandle:
			var d: float = (area.global_position - global_position).length()
			if d < best_d:
				best_d = d
				best = area as GrabHandle

	if best != _hover:
		if _hover != null and is_instance_valid(_hover):
			_hover.set_hover(false)
		_hover = best
		if _hover != null:
			_hover.set_hover(true)


func _handle_ui() -> void:
	var found: Node = null
	for area in get_overlapping_areas():
		if area.is_in_group("pose_ui"):
			found = area
			break
	if found != _hover_ui:
		if _hover_ui != null and is_instance_valid(_hover_ui) and _hover_ui.has_method("set_hover"):
			_hover_ui.set_hover(false)
		_hover_ui = found
		if _hover_ui != null and _hover_ui.has_method("set_hover"):
			_hover_ui.set_hover(true)

	var pressed := _trigger_pressed()
	if pressed and not _trigger_latch and _hover_ui != null and _hover_ui.has_method("press"):
		_hover_ui.press()
		_pulse(0.35, 0.05)
	_trigger_latch = pressed


# ---------------------------------------------------------------- 抓取

func _handle_grab(_delta: float) -> void:
	var grip := _grip_value() > GRIP_THRESHOLD

	if _held == "" and grip:
		var target := _hover
		# 悬停空时退而求其次：直接找最近的关节（避免手抖漏抓）
		if target == null:
			target = _nearest_handle()
		# 同一根骨允许被两只手同时抓：这里不再做互斥判断
		if target != null:
			var xf := current_transform()
			if rig.begin_grab(controller_id, target.bone_name, xf.origin, xf.basis):
				_held = target.bone_name
				_pulse(0.55, 0.08)
	elif _held != "" and not grip:
		rig.end_grab(controller_id)
		_held = ""

	if _held != "":
		var xf2 := current_transform()
		# 只上报输入，真正的解算由 PuppetRig 在帧末统一做（双手合并）
		rig.set_grab_input(controller_id, xf2.origin, xf2.basis)


func _nearest_handle() -> GrabHandle:
	var best: GrabHandle = null
	var best_d := 0.11
	for bone_name in rig.handles.keys():
		var h: GrabHandle = rig.handles[bone_name]
		if not is_instance_valid(h):
			continue
		var d: float = (h.global_position - global_position).length()
		if d < best_d:
			best_d = d
			best = h
	return best


func _pulse(amplitude: float, duration: float) -> void:
	if virtual_driven or controller == null:
		return
	controller.trigger_haptic_pulse("haptic", 0.0, amplitude, duration, 0.0)


func set_virtual_driven(on: bool) -> void:
	virtual_driven = on


func held_bone() -> String:
	return _held
