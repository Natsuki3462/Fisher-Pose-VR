@tool
class_name GrabHandle
extends Area3D
## 关节抓取点：跟着骨骼走，负责「被手柄检测到」和「状态高亮」。
##
## 三种视觉状态：
##   悬停     青色半透明环（可以抓）
##   单手抓   青绿实心环
##   双手抓   金色大环（提示"这根骨被两只手同时握着"）
##
## 本身不处理抓取逻辑，逻辑在 BoneGrabber / PuppetRig 里。

const LAYER_HANDLE := 1 << 3          # 第 4 层：抓取点

const COLOR_HOVER := Color(0.35, 0.85, 1.00, 0.45)
const COLOR_SINGLE := Color(0.28, 1.00, 0.82, 0.75)
const COLOR_DUAL := Color(1.00, 0.74, 0.20, 0.88)

## 这两个必须是 @export：序列化成 scenes/PuppetModel.tscn 后，
## 普通成员变量不会被保存，加载回来 bone_name 就空了（所有抓取点会撞到同一个空键）。
@export var bone_name := ""
@export var radius := 0.07

var _ring: MeshInstance3D
var _mat: StandardMaterial3D
var _hovered := false
var _hands := 0


func setup(p_bone: String, p_radius: float) -> void:
	bone_name = p_bone
	radius = p_radius
	name = "Handle_" + p_bone
	collision_layer = LAYER_HANDLE
	collision_mask = 0
	monitorable = true
	monitoring = false

	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = radius
	shape.shape = sphere
	add_child(shape)

	_ring = MeshInstance3D.new()
	_ring.name = "Ring"
	var mesh := SphereMesh.new()
	mesh.radius = radius * 1.32
	mesh.height = radius * 2.64
	mesh.radial_segments = 18
	mesh.rings = 10
	_ring.mesh = mesh

	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_mat.albedo_color = COLOR_HOVER
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ring.material_override = _mat
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.visible = false
	add_child(_ring)


func set_hover(on: bool) -> void:
	_resolve_refs()
	_hovered = on
	_refresh()


## 0 = 没人抓，1 = 单手，2 = 双手（双手时环会变大变金）
func set_grabbed_count(n: int) -> void:
	_resolve_refs()
	_hands = n
	_refresh()


## 从序列化场景（scenes/PuppetModel.tscn）实例化时，_ring / _mat 不会被保存，
## 需要按名字重新取回来，否则高亮会失效。
func _resolve_refs() -> void:
	if bone_name == "" and name.begins_with("Handle_"):
		bone_name = String(name).substr(7)   # 老场景没有 @export 时的兜底
	if _ring == null:
		_ring = get_node_or_null("Ring") as MeshInstance3D
	if _mat == null and _ring != null:
		_mat = _ring.material_override as StandardMaterial3D


func _ready() -> void:
	_resolve_refs()


func is_hovered() -> bool:
	return _hovered


func _refresh() -> void:
	if _ring == null or _mat == null:
		return
	if _hands >= 2:
		_ring.visible = true
		_mat.albedo_color = COLOR_DUAL
		_ring.scale = Vector3.ONE * 1.18
	elif _hands == 1:
		_ring.visible = true
		_mat.albedo_color = COLOR_SINGLE
		_ring.scale = Vector3.ONE * 1.05
	else:
		_ring.visible = _hovered
		_mat.albedo_color = COLOR_HOVER
		_ring.scale = Vector3.ONE
