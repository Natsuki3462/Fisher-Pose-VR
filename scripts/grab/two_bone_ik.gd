class_name TwoBoneIK
extends RefCounted
## 骨骼朝向的底层算子 + 解析式两骨 IK。
##
## 所有运算都在「骨架空间」里做（Skeleton3D 自身的局部空间），
## 这样木偶整体被移动/旋转也不影响解算。
##
## 关键点：不假设骨骼的静止朝向。把「骨架空间的一次旋转 Q」共轭回骨骼局部空间：
##     new_pose = old_pose · (G⁻¹ · Q · G)      G = 该骨当前全局基
## 对任意 rest 朝向都成立，换成 Mixamo / GLB 也不用改。

const EPS := 0.0001


## 以骨架空间的一个旋转 Q 转动某根骨骼（绕该骨自身原点）。
static func rotate_bone_global(skel: Skeleton3D, idx: int, q: Quaternion) -> void:
	if q.w > 0.9999999 and absf(q.x) + absf(q.y) + absf(q.z) < EPS:
		return
	var pose := skel.get_bone_pose(idx)
	var g := skel.get_bone_global_pose(idx).basis.orthonormalized()
	var delta := g.inverse() * Basis(q) * g
	var nb := (pose.basis * delta).orthonormalized()
	skel.set_bone_pose_rotation(idx, nb.get_rotation_quaternion())


## 让骨骼 idx 的「子骨方向」指向骨架空间里的 target 点。
## target 与骨骼原点的距离必须够远，否则方向退化成噪声（这是关节"随机偏转"的根源），
## 所以这里设了最小距离保护：太近就跳过，而不是朝一个噪声方向甩。
static func aim_bone_at(skel: Skeleton3D, idx: int, child_idx: int, target: Vector3) -> void:
	var origin := skel.get_bone_global_pose(idx).origin
	var child := skel.get_bone_global_pose(child_idx).origin
	var cur := child - origin
	var des := target - origin
	if cur.length() < EPS:
		return
	# 目标点离骨骼原点不足 2cm 时，方向不可信，宁可不转
	if des.length() < 0.02:
		return
	rotate_bone_global(skel, idx, Quaternion(cur.normalized(), des.normalized()))


## 直接把骨骼摆成指定的骨架空间朝向。
static func set_bone_global_orientation(skel: Skeleton3D, idx: int, desired: Basis) -> void:
	var cur := skel.get_bone_global_pose(idx).basis.orthonormalized()
	var q := (desired.orthonormalized() * cur.inverse()).get_rotation_quaternion()
	rotate_bone_global(skel, idx, q)


## 解析式两骨 IK：把 i_end 拉到 target，i_mid 自动弯曲。
##
## pole_dir 是**抓取瞬间锁定**的弯曲平面方向（骨架空间的单位向量），不是每帧重算。
## 每帧用「当前中关节位置」当极向量的话，肢体一接近伸直，极向量就退化成一丁点噪声，
## 肘/膝会在两个方向之间随机翻面 —— 这是 VR 摆姿最典型的抖动来源。
static func solve(skel: Skeleton3D, i_root: int, i_mid: int, i_end: int,
		target: Vector3, pole_dir: Vector3) -> void:
	var a := skel.get_bone_global_pose(i_root).origin
	var b := skel.get_bone_global_pose(i_mid).origin
	var c := skel.get_bone_global_pose(i_end).origin

	var l1 := a.distance_to(b)
	var l2 := b.distance_to(c)
	if l1 < EPS or l2 < EPS:
		return

	var to_target := target - a
	var dist := clampf(to_target.length(), EPS, l1 + l2 - 0.0005)
	if to_target.length() < EPS:
		return
	var u := to_target.normalized()

	# 极向量：把锁定方向投影到 ⊥(AT) 平面
	var pole := pole_dir - u * pole_dir.dot(u)
	if pole.length() < 0.02:
		# 锁定的平面正好和肢体轴重合：换一个固定备用轴，绝不用噪声方向
		var alt := Vector3(0.0, 0.0, 1.0)
		if absf(alt.dot(u)) > 0.98:
			alt = Vector3.RIGHT
		pole = alt - u * alt.dot(u)
	pole = pole.normalized()

	# 余弦定理
	var cos_a := clampf((l1 * l1 + dist * dist - l2 * l2) / (2.0 * l1 * dist), -1.0, 1.0)
	var angle := acos(cos_a)
	var b_target := a + (u * cos(angle) + pole * sin(angle)) * l1

	# 第一步：上骨把 A→B 转到 A→B'
	rotate_bone_global(skel, i_root, Quaternion((b - a).normalized(), (b_target - a).normalized()))

	# 第二步：下骨把 B'→C' 转到 B'→target
	var b2 := skel.get_bone_global_pose(i_mid).origin
	var c2 := skel.get_bone_global_pose(i_end).origin
	var end_target := a + u * dist
	if (c2 - b2).length() > EPS:
		rotate_bone_global(skel, i_mid, Quaternion((c2 - b2).normalized(), (end_target - b2).normalized()))


## 指数平滑系数：与帧率无关的插值权重。
static func smooth_weight(speed: float, delta: float) -> float:
	return 1.0 - exp(-speed * delta)
