class_name ControllerVisual
extends Node3D
## 手柄的可视化替身：指尖球 + 半透明抓取范围球 + 短指向线。
##
## 为什么需要它：头显里看不到手柄实体时，玩家完全不知道自己手在哪、抓取范围多大。
## 这里把「抓取判定球」（BoneGrabber.DETECT_RADIUS = 0.045）原样画出来，
## 玩家看到的球有多大，能抓到的范围就有多大，不会出现"看着碰到了却没抓到"。
##
## 只保留球和射线，不画手柄杆 —— 杆会挡住木偶，摆姿势时碍事。
##
## 左右手用颜色区分：左手蓝、右手橙；捏 Grip / 扣扳机时整体变亮黄。

const COLOR_LEFT := Color(0.34, 0.70, 1.00)
const COLOR_RIGHT := Color(1.00, 0.56, 0.20)
const COLOR_ACTIVE := Color(1.00, 0.94, 0.42)
const GRAB_RADIUS := 0.045

var controller: XRController3D
var base_color := COLOR_RIGHT

var _mat: StandardMaterial3D
var _glow_mat: StandardMaterial3D


func setup(ctrl: XRController3D, is_left: bool) -> void:
	controller = ctrl
	base_color = COLOR_LEFT if is_left else COLOR_RIGHT
	name = "Visual"
	_build()


func _build() -> void:
	_mat = _solid_material(base_color)

	# ---- 指尖球 ----
	var tip := MeshInstance3D.new()
	var tip_mesh := SphereMesh.new()
	tip_mesh.radius = 0.019
	tip_mesh.height = 0.038
	tip_mesh.radial_segments = 14
	tip_mesh.rings = 7
	tip.mesh = tip_mesh
	tip.material_override = _mat
	tip.position = Vector3(0.0, 0.0, -0.082)
	add_child(tip)

	# ---- 抓取范围球（就是 BoneGrabber 的判定球，半径 0.045）----
	var grab := MeshInstance3D.new()
	var grab_mesh := SphereMesh.new()
	grab_mesh.radius = GRAB_RADIUS
	grab_mesh.height = GRAB_RADIUS * 2.0
	grab_mesh.radial_segments = 16
	grab_mesh.rings = 8
	grab.mesh = grab_mesh
	_glow_mat = _glow_material(base_color)
	grab.material_override = _glow_mat
	grab.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(grab)

	# ---- 指向线：帮着对准面板 ----
	var ray := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.0016
	cyl.bottom_radius = 0.0016
	cyl.height = 0.28
	cyl.radial_segments = 6
	ray.mesh = cyl
	ray.material_override = _glow_material(base_color, 0.30)
	ray.transform = Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0.0, 0.0, -0.24))
	ray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ray)


func _solid_material(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	m.roughness = 0.4
	return m


func _glow_material(c: Color, alpha := 0.13) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(c.r, c.g, c.b, alpha)
	return m


func _process(_delta: float) -> void:
	if controller == null or _mat == null:
		return
	# 捏住 Grip 或扣扳机时变亮黄，顺手确认按键真的按下去了
	var g: float = controller.get_float("grip")
	var t: float = controller.get_float("trigger")
	var hot := clampf(maxf(g, t), 0.0, 1.0)
	_mat.albedo_color = base_color.lerp(COLOR_ACTIVE, hot * 0.85)
