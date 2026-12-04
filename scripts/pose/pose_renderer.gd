class_name PoseRenderer
extends RefCounted
## 把当前姿势渲染成「拍摄框人偶图」，直接当 Fisher Pose 的 image2 用。
##
## 取景参数与 PoseExporter._project() 完全一致：
##   垂直 FOV 37° / 方位 0°（正面）/ 俯仰 6° / 相机距离 = 身高 × 1.9
## 所以 JSON 里的 pose2d 关键点和这张图严格对得上，想叠骨架线做校对也行。
##
## 实现：临时建一个 SubViewport（自己的 World3D），把人偶的**副本**摆进去、
## 复制当前骨骼 pose，渲染两帧后取图存 PNG，最后销毁 SubViewport。
## 不碰主场景里的那个人偶，导出过程对玩家完全无感。
##
## ⚠️ 踩过的坑：BoneAttachment3D 只在骨骼**变脏**（Skeleton3D 发 skeleton_updated）时才跟随。
##    如果在模型入树**之前**就 set_bone_pose，骨架一进来就是"干净的"，附件永远停在原点，
##    渲染出来就是一堆塌在 (0,0,0) 的球。所以必须「先入树 → 再复制 pose → 手动补一次信号」。

const FOV_DEG := 37.0
const AZIMUTH_DEG := 0.0
const ELEVATION_DEG := 6.0
const DISTANCE_FACTOR := 1.9
const BG_COLOR := Color(0.93, 0.93, 0.94)


## 返回是否成功。无头模式（--headless，dummy 渲染器）会返回 false。
static func capture(rig: PuppetRig, path: String, height := -1.0, w := 768, h := 1024) -> bool:
	if rig == null or rig.skeleton == null:
		return false
	var skel := rig.skeleton
	if height <= 0.0:
		height = rig.model_height
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return false

	var vp := SubViewport.new()
	vp.size = Vector2i(w, h)
	vp.own_world_3d = true
	vp.transparent_bg = false
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	tree.root.add_child(vp)

	# ---- 灯光：均匀打光，只为看清姿势，不做氛围 ----
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = BG_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1, 1, 1)
	env.ambient_light_energy = 0.9
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)

	var key := DirectionalLight3D.new()
	key.light_energy = 0.9
	key.rotation = Vector3(deg_to_rad(-35.0), deg_to_rad(22.0), 0.0)
	vp.add_child(key)

	var rim := DirectionalLight3D.new()
	rim.light_energy = 0.45
	rim.rotation = Vector3(deg_to_rad(-18.0), deg_to_rad(-145.0), 0.0)
	vp.add_child(rim)

	# ---- 人偶副本：必须和当前摆的是同一个模型，否则姿势张冠李戴 ----
	var model := _instantiate_model(rig.style)
	vp.add_child(model)
	var dst := _find_skeleton(model)
	if dst != null:
		_copy_pose_by_name(skel, dst)
		# 兜底：即使上面没把骨架标脏，也强制让 BoneAttachment3D 重新贴一次
		dst.emit_signal("skeleton_updated")
	_hide_handles(model)

	# ---- 相机（与 JSON 的 2D 投影同参数）----
	var rad := PI / 180.0
	var target := Vector3(0.0, height * 0.5 - 0.02, 0.0)
	var dir := Vector3(
		sin(AZIMUTH_DEG * rad) * cos(ELEVATION_DEG * rad),
		sin(ELEVATION_DEG * rad),
		cos(AZIMUTH_DEG * rad) * cos(ELEVATION_DEG * rad))

	var cam := Camera3D.new()
	cam.fov = FOV_DEG
	cam.keep_aspect = Camera3D.KEEP_HEIGHT
	cam.near = 0.05
	cam.far = 30.0
	cam.position = target - dir * (height * DISTANCE_FACTOR)
	vp.add_child(cam)
	cam.look_at(target, Vector3.UP)
	cam.current = true

	# ---- 取图 ----
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw

	var ok := false
	var img: Image = vp.get_texture().get_image() if vp.get_texture() != null else null
	if img != null and not img.is_empty():
		# 相机朝 +Z 看（角色正面朝 -Z），Godot 算出的 X 基是 -X，成图会左右镜像；
		# JSON 的 2D 投影是 +X → 屏幕右，所以这里翻回来，两者才能叠在一起核对。
		img.flip_x()
		ok = img.save_png(path) == OK

	vp.queue_free()
	return ok


## 按当前样式实例化一份同款模型。
## 之前这里永远加载原版木质人偶，导致用自定义模型时把 165 根骨的姿势按索引塞给 21 根骨的木偶，
## 导出的 image2 完全是一团乱 —— 这就是「自定义外形导出动作异样」的真正原因。
static func _instantiate_model(style: String) -> Node3D:
	var scene_path := PuppetRig.CUSTOM_SCENE if style == "custom" else PuppetRig.SERIALIZED_SCENE
	if ResourceLoader.exists(scene_path):
		var packed := load(scene_path) as PackedScene
		if packed != null:
			var inst := packed.instantiate() as Node3D
			if inst != null:
				return inst
	if style == "custom":
		# 自定义模型没导入成功：退回原版，至少还能出图
		return _instantiate_model("classic")
	var built_root := Node3D.new()
	PuppetBuilder.build(built_root)
	return built_root


static func _find_skeleton(model: Node) -> Skeleton3D:
	var list: Array = model.find_children("*", "Skeleton3D", true, false)
	return list[0] as Skeleton3D if not list.is_empty() else null


## 按骨骼名字拷姿势。两套骨架的骨骼顺序完全不同，绝不能按索引对齐。
static func _copy_pose_by_name(src: Skeleton3D, dst: Skeleton3D) -> void:
	for i in src.get_bone_count():
		var idx := dst.find_bone(src.get_bone_name(i))
		if idx >= 0:
			dst.set_bone_pose(idx, src.get_bone_pose(i))


## 抓取点的高亮球不能出现在参考图里
static func _hide_handles(model: Node) -> void:
	for child in model.find_children("*", "MeshInstance3D", true, false):
		if child.get_parent() is GrabHandle:
			(child as MeshInstance3D).visible = false
