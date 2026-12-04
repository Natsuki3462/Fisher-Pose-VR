class_name XRPlayer
extends XROrigin3D
## 玩家移动：左摇杆平移（贴着看的方向走），右摇杆 30° 步进转身。
##
## 为什么用步进转身而不是平滑转身：平滑转在所有 VR 里都是晕动症第一杀手，
## 步进（snap turn）是行业默认。要改成平滑把 SNAP_ANGLE_DEG 调小 + 每帧转即可。
##
## 移动是把 XROrigin3D 整体挪走，木偶留在世界坐标里不动 —— 所以你是"走过去"看它，
## 而不是它跟着你走。

const MOVE_SPEED := 1.8          # m/s，正常步行速度
const RISE_SPEED := 1.1          # m/s，右摇杆前后 = 升降
const MIN_HEIGHT := -2.5         # 允许降到地板以下（从下方看木偶的脚/腿）
const MAX_HEIGHT := 2.5          # 最高升到 2.5 米，够俯视整具木偶
const DEADZONE := 0.22
const SNAP_ANGLE_DEG := 30.0
const SNAP_THRESHOLD := 0.72     # 摇杆推过这个值触发一次转身
const SNAP_RELEASE := 0.32       # 回到这个值以下才允许下一次
const INVERT_STICK_Y := false    # 走路前后反了就改 true
const RISE_FORWARD_UP := true    # 右摇杆前推 = 上升；反了就改 false
const BOUND := 5.5               # 可走范围（米），防止走出地板

var camera: XRCamera3D
var left_controller: XRController3D
var right_controller: XRController3D

var _turn_latched := false
var _recenter_latched := false


func setup(cam: XRCamera3D, left: XRController3D, right: XRController3D) -> void:
	camera = cam
	left_controller = left
	right_controller = right


func _process(delta: float) -> void:
	if camera == null:
		return
	_move(delta)
	_turn()
	_rise(delta)
	_recenter_check()


## 右手 A/X 键：把玩家送回木偶正前方。走丢了或者朝向乱了按一下就好。
func _recenter_check() -> void:
	if right_controller == null:
		return
	var pressed := right_controller.is_button_pressed("ax_button")
	if pressed and not _recenter_latched:
		_recenter_latched = true
		global_transform = Transform3D(Basis(), Vector3(0.0, 0.0, 0.35))
		print("[XRPlayer] 已回到原点")
	elif not pressed:
		_recenter_latched = false


# ---------------------------------------------------------------- 平移

func _move(delta: float) -> void:
	if left_controller == null:
		return
	apply_move(left_controller.get_vector2("primary"), delta)


## 摇杆值 → 位移。单独抽出来是为了能脱离手柄做数值验证。
func apply_move(stick: Vector2, delta: float) -> void:
	if stick.length() < DEADZONE:
		return

	var forward_amount := stick.y if INVERT_STICK_Y else -stick.y
	var dir := _horizontal_basis() * Vector3(stick.x, 0.0, forward_amount)
	dir.y = 0.0
	if dir.length() < 0.001:
		return

	var next := global_position + dir.normalized() * MOVE_SPEED * stick.length() * delta
	next.x = clampf(next.x, -BOUND, BOUND)
	next.z = clampf(next.z, -BOUND, BOUND)
	global_position = next


## 取相机朝向在水平面上的投影，保证"往前推 = 往你看的方向走"，低头抬头不影响速度
func _horizontal_basis() -> Basis:
	var b := camera.global_transform.basis
	var fwd := -b.z
	fwd.y = 0.0
	if fwd.length() < 0.001:
		fwd = Vector3.FORWARD
	fwd = fwd.normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	return Basis(right, Vector3.UP, -fwd)


# ---------------------------------------------------------------- 转身

func _turn() -> void:
	if right_controller == null:
		return
	apply_turn(right_controller.get_vector2("primary").x)


## 右摇杆横向值 → 步进转身。同样抽出来方便验证。
func apply_turn(x: float) -> void:
	if absf(x) < SNAP_RELEASE:
		_turn_latched = false
		return
	if absf(x) < SNAP_THRESHOLD or _turn_latched:
		return

	_turn_latched = true
	# 绕「头的位置」转，而不是绕原点转 —— 否则人在场景里会被甩出去一段
	var pivot := camera.global_position
	var angle := -signf(x) * deg_to_rad(SNAP_ANGLE_DEG)
	var rot := Basis(Vector3.UP, angle)
	global_transform = Transform3D(
		rot * global_transform.basis,
		pivot + rot * (global_position - pivot))


# ---------------------------------------------------------------- 升降

## 右摇杆前后 = 升降。低头弯腰摆脚踝的时候，蹲着够不着就把自己升起来。
## 允许降到地板以下（MIN_HEIGHT 是负数）：地板是单面网格，从下方看不见，
## 所以钻到地板底下能直接仰视木偶的腿脚，不会被地板挡住。
func _rise(delta: float) -> void:
	if right_controller == null:
		return
	apply_rise(right_controller.get_vector2("primary").y, delta)


func apply_rise(y: float, delta: float) -> void:
	if absf(y) < DEADZONE:
		return
	# 注意：这里不能沿用走路的 -y。走路的"前"对应世界 -Z，升降的"前"应该对应 +Y（上升），
	# 符号是反的 —— 之前直接抄了 walk 的写法，导致前推反而下降。
	var amount := y if RISE_FORWARD_UP else -y
	var next := global_position
	next.y = clampf(next.y + amount * RISE_SPEED * absf(y) * delta, MIN_HEIGHT, MAX_HEIGHT)
	global_position = next
