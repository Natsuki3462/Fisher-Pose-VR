extends SceneTree
## 无头烘焙：把程序化木质人偶存成 scenes/PuppetModel.tscn（不需要打开编辑器）。
##
## 运行：
##   ./.tools/Godot_v4.4-stable_win64_console.exe --headless --path . --script tools/bake_puppet.gd
##
## 与 scripts/puppet/serialize_puppet.gd（编辑器里「文件 → 运行」那条路）产物完全一致，
## 区别只是这条能在命令行/CI 里跑。
##
## 关键：程序化 add_child 的节点 owner 是空的，PackedScene.pack() 会丢掉它们，
## 所以要先把整棵树的 owner 串到根节点。

const OUTPUT := "res://scenes/PuppetModel.tscn"


func _process(_delta: float) -> bool:
	var root := Node3D.new()
	root.name = "PuppetModel"

	var built := PuppetBuilder.build(root)
	var bone_count: int = built["skeleton"].get_bone_count()
	var handle_count: int = built["handles"].size()

	_set_owner_recursive(root, root)

	var packed := PackedScene.new()
	var err := packed.pack(root)
	if err != OK:
		printerr("pack 失败，错误码 ", err)
		root.free()
		return true

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://scenes"))
	err = ResourceSaver.save(packed, OUTPUT)
	root.free()

	if err != OK:
		printerr("保存失败，错误码 ", err)
	else:
		print("[bake_puppet] 已生成 %s（骨骼 %d 根 / 抓取点 %d 个）" % [OUTPUT, bone_count, handle_count])
	return true


func _set_owner_recursive(node: Node, owner_root: Node) -> void:
	for child in node.get_children():
		child.owner = owner_root
		_set_owner_recursive(child, owner_root)
