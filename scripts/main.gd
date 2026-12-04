extends Node3D
## 场景装配：环境 / 木偶 / 面板 / XR rig / 桌面降级。
## 整个场景只有一个节点（Main.tscn 里的 Node3D），其余全部代码生成，
## 好处是工程完全可 diff、可复制、换机器不用重连节点。
##
## XR 是「可重试」的：Godot 只在引擎启动那一瞬间试一次 OpenXR，
## 失败就永久退回桌面模式 —— 但串流软件/SteamVR 往往比游戏起得慢，
## 所以这里自己每 0.8 秒重试一次（最多 25 次），随时可按 F5 手动重试，
## 并在桌面模式的左上角显示失败原因。

const PUPPET_POS := Vector3(0.0, 0.0, -0.85)
const PANEL_POS := Vector3(0.0, 1.30, -0.52)

const XR_AUTO_RETRY := 25
const XR_RETRY_INTERVAL := 0.8

var rig: PuppetRig
var panel: PosePanel
var xr_origin: XRPlayer
var xr_camera: XRCamera3D
var grabbers: Array[BoneGrabber] = []
var xr_active := false

# 桌面调试
var _desk_cam: Camera3D
var _desk_grabbers: Array[BoneGrabber] = []
var _desk_active := 0
var _yaw := 0.0
var _pitch := -0.12

# XR 重试状态
var _xr_timer: Timer
var _xr_attempt := 0
var _xr_reason := ""
var _hud_layer: CanvasLayer
var _hud: Label


func _ready() -> void:
	_setup_environment()
	_setup_puppet()
	_setup_panel()
	_build_hud()

	if _try_enter_xr():
		_on_xr_ready()
	else:
		_setup_desktop()
		_start_xr_retry()

	print("[Main] XR: %s | 骨骼数: %d | 可抓关节: %d" % [
		"已启用" if xr_active else "未启用（桌面模式，持续重试中）",
		rig.skeleton.get_bone_count(), rig.handles.size()])


# ---------------------------------------------------------------- XR 进入 / 重试

func _try_enter_xr() -> bool:
	_xr_attempt += 1
	var xr := XRServer.find_interface("OpenXR")
	if xr == null:
		_xr_reason = "找不到 OpenXR 接口（project.godot 的 xr/openxr/enabled 没开？）"
		return false
	if xr.is_initialized():
		return true
	if not xr.initialize():
		_xr_reason = "OpenXR 初始化失败：当前运行时看不到头显"
		return false
	return true


func _start_xr_retry() -> void:
	if _xr_timer == null:
		_xr_timer = Timer.new()
		_xr_timer.wait_time = XR_RETRY_INTERVAL
		_xr_timer.timeout.connect(_retry_tick)
		add_child(_xr_timer)
	_xr_timer.start()
	_update_hud()


func _retry_tick() -> void:
	if xr_active:
		_xr_timer.stop()
		return
	if _try_enter_xr():
		_on_xr_ready()
		return
	_update_hud()
	print("[Main] XR 重试 %d/%d：%s" % [mini(_xr_attempt, XR_AUTO_RETRY), XR_AUTO_RETRY, _xr_reason])
	if _xr_attempt >= XR_AUTO_RETRY:
		_xr_timer.stop()
		print("[Main] OpenXR 自动重试 %d 次均失败，已停止；按 F5 可手动重试" % XR_AUTO_RETRY)


func _manual_retry() -> void:
	if xr_active:
		return
	_xr_attempt = 0
	_xr_reason = "手动重试中…"
	_update_hud()
	if _try_enter_xr():
		_on_xr_ready()
		return
	if _xr_timer:
		_xr_timer.start()


func _on_xr_ready() -> void:
	xr_active = true
	get_viewport().use_xr = true
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.physics_ticks_per_second = 90
	Engine.max_physics_steps_per_frame = 4
	_build_xr_rig()
	_teardown_desktop()
	_hide_hud()
	if _xr_timer:
		_xr_timer.stop()
	print("[Main] 已进入 VR（第 %d 次尝试）" % _xr_attempt)


func _build_xr_rig() -> void:
	xr_origin = XRPlayer.new()
	xr_origin.name = "XROrigin"
	xr_origin.position = Vector3(0.0, 0.0, 0.35)
	add_child(xr_origin)

	xr_camera = XRCamera3D.new()
	xr_camera.name = "XRCamera"
	xr_origin.add_child(xr_camera)

	var left_ctrl: XRController3D = null
	var right_ctrl: XRController3D = null

	for side in ["left_hand", "right_hand"]:
		var c := XRController3D.new()
		c.name = side
		c.tracker = side
		xr_origin.add_child(c)

		# 手柄可视化替身：没有它玩家完全不知道手在哪
		var vis := ControllerVisual.new()
		vis.setup(c, side == "left_hand")
		c.add_child(vis)

		var g := BoneGrabber.new()
		g.name = "Grabber"
		g.rig = rig
		g.controller = c
		g.controller_id = side
		c.add_child(g)
		grabbers.append(g)

		if side == "left_hand":
			left_ctrl = c
		else:
			right_ctrl = c

	# 左摇杆平移 / 右摇杆转身
	xr_origin.setup(xr_camera, left_ctrl, right_ctrl)
	print("[Main] 移动：左摇杆平移，右摇杆 30° 步进转身")


func _teardown_desktop() -> void:
	for g in _desk_grabbers:
		if is_instance_valid(g):
			g.queue_free()
	_desk_grabbers.clear()
	if is_instance_valid(_desk_cam):
		_desk_cam.queue_free()
	_desk_cam = null
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


# ---------------------------------------------------------------- 桌面 HUD

func _build_hud() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.layer = 10
	add_child(_hud_layer)

	_hud = Label.new()
	_hud.position = Vector2(18, 14)
	_hud.add_theme_font_size_override("font_size", 17)
	_hud.add_theme_color_override("font_color", Color(1.0, 0.86, 0.42))
	_hud.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_hud.add_theme_constant_override("outline_size", 5)
	_hud.visible = false
	_hud_layer.add_child(_hud)


func _update_hud() -> void:
	if _hud == null or xr_active:
		return
	_hud.visible = true
	var state := "重试中 %d/%d" % [mini(_xr_attempt, XR_AUTO_RETRY), XR_AUTO_RETRY]
	if _xr_timer != null and _xr_timer.is_stopped():
		state = "自动重试已停止"
	_hud.text = "未进入 VR（%s）\n原因：%s\n\n排查顺序：\n" % [state, _xr_reason] \
		+ "  1) 先看控制台那行「OpenXR: Running on OpenXR runtime: XXX」\n" \
		+ "     - 显示 VirtualDesktopXR = 走的是 VD 的运行时\n" \
		+ "     - 显示 SteamVR            = 走的是 SteamVR 运行时\n" \
		+ "  2) 走 VDXR 时：SteamVR 会占住头显，先完全退出 SteamVR 再跑\n" \
		+ "     走 SteamVR 时：SteamVR 里必须能看到头显和手柄\n" \
		+ "  3) 重跑 openXR.bat 换模式：1 = VDXR（不启动 SteamVR）/ 2 = SteamVR\n\n" \
		+ "按 F5 手动重试"


func _hide_hud() -> void:
	if _hud != null:
		_hud.visible = false


# ---------------------------------------------------------------- 场景

func _setup_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.055, 0.065, 0.085)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.52, 0.58, 0.70)
	env.ambient_light_energy = 0.75
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.25
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var key := DirectionalLight3D.new()
	key.light_energy = 1.5
	key.light_color = Color(1.0, 0.96, 0.90)
	key.shadow_enabled = true
	key.rotation = Vector3(deg_to_rad(-42.0), deg_to_rad(35.0), 0.0)
	add_child(key)

	var fill := OmniLight3D.new()
	fill.light_energy = 1.2
	fill.light_color = Color(0.55, 0.72, 1.0)
	fill.omni_range = 3.5
	fill.position = Vector3(-1.1, 1.9, -1.4)
	add_child(fill)

	var floor_mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(12.0, 12.0)
	floor_mi.mesh = plane
	floor_mi.material_override = _floor_material()
	add_child(floor_mi)


## 1 米一格的棋盘地板 —— 没有参照物的话，人在 VR 里移动是"感觉不到"的
func _floor_material() -> StandardMaterial3D:
	var img := Image.create_empty(64, 64, false, Image.FORMAT_RGB8)
	for y in 64:
		for x in 64:
			var dark := ((x / 32) + (y / 32)) % 2 == 0
			img.set_pixel(x, y, Color(0.105, 0.115, 0.140) if dark else Color(0.145, 0.155, 0.185))
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.uv1_scale = Vector3(12.0, 12.0, 1.0)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	m.roughness = 0.92
	return m


func _setup_puppet() -> void:
	rig = PuppetRig.new()
	rig.name = "Puppet"
	rig.position = PUPPET_POS
	rig.rotation.y = PI          # 木偶正面(-Z)转向玩家
	add_child(rig)


func _setup_panel() -> void:
	panel = PosePanel.new()
	panel.name = "PosePanel"
	panel.position = PANEL_POS
	panel.setup(rig)
	add_child(panel)


# ---------------------------------------------------------------- 桌面降级

func _setup_desktop() -> void:
	_desk_cam = Camera3D.new()
	_desk_cam.name = "DesktopCamera"
	_desk_cam.position = Vector3(0.0, 1.45, 1.15)
	_desk_cam.rotation = Vector3(_pitch, _yaw, 0.0)
	add_child(_desk_cam)
	_desk_cam.make_current()

	# 两只虚拟手：Tab 切换当前控制哪一只，切走的那只保持握紧
	# → 没有头显也能测「双手同抓一根骨骼」
	for side in ["right_hand", "left_hand"]:
		var g := BoneGrabber.new()
		g.name = "DesktopGrabber_" + side
		g.rig = rig
		g.controller_id = side
		g.virtual_driven = true
		g.virtual_transform = Transform3D(Basis(), Vector3(0.0, 1.40, -1.0))
		add_child(g)
		_desk_grabbers.append(g)

	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	print("[Main] 桌面模式：WASD 移动 / 空格升 Shift 降 / 左键抓取 / 右键按面板 / Tab 换手 / E 导出 / R 重置 / M 镜像 / Z 撤销")


func _process(delta: float) -> void:
	if xr_active or _desk_cam == null:
		return
	_desk_cam.rotation = Vector3(_pitch, _yaw, 0.0)
	var speed := 2.2
	var move := Vector3.ZERO
	var yaw_basis := Basis(Vector3.UP, _yaw)
	if Input.is_key_pressed(KEY_W):
		move -= yaw_basis.z
	if Input.is_key_pressed(KEY_S):
		move += yaw_basis.z
	if Input.is_key_pressed(KEY_A):
		move -= yaw_basis.x
	if Input.is_key_pressed(KEY_D):
		move += yaw_basis.x
	if Input.is_key_pressed(KEY_SPACE):
		move += Vector3.UP
	if Input.is_key_pressed(KEY_SHIFT):
		move += Vector3.DOWN
	if move.length() > 0.001:
		_desk_cam.position += move.normalized() * speed * delta

	# 鼠标"手"：从相机打一条射线，命中关节/按钮就把抓取球放在命中点
	var b := _desk_cam.global_transform.basis
	var hand_pos := _desk_cam.global_position - b.z * 1.6
	var from := _desk_cam.global_position
	var query := PhysicsRayQueryParameters3D.create(from, from - b.z * 3.0)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	query.collision_mask = GrabHandle.LAYER_HANDLE | PosePanel.UI_LAYER
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		hand_pos = hit["position"] + b.z * 0.02
	var hand_xf := Transform3D(b, hand_pos)

	for i in _desk_grabbers.size():
		var g := _desk_grabbers[i]
		if i == _desk_active:
			g.virtual_transform = hand_xf
			g.virtual_grip = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
			g.virtual_trigger = Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
		else:
			# 切走的手停在原地并保持握紧，这样两只手能同时抓同一根骨
			g.virtual_trigger = false
			g.virtual_grip = g.held_bone() != ""


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F5:
			_manual_retry()
			return
		if event.keycode == KEY_F1:
			_update_hud()
			_hud.visible = not xr_active and not _hud.visible
			return
	if xr_active:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_yaw -= event.relative.x * 0.0032
		_pitch = clampf(_pitch - event.relative.y * 0.0032, -1.35, 1.35)
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_E:
				panel.run("export")
			KEY_R:
				panel.run("reset")
			KEY_M:
				panel.run("mirror")
			KEY_Z:
				panel.run("undo")
			KEY_TAB:
				_desk_active = 1 - _desk_active
				print("[Main] 当前控制：", _desk_grabbers[_desk_active].controller_id)
			KEY_ESCAPE:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
