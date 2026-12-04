@tool
extends EditorScript
## 把程序化生成的木质人偶**烘焙成序列化场景** res://scenes/PuppetModel.tscn
##
## 用法：Godot 编辑器里打开本文件 → 菜单「文件 → 运行」(Ctrl+Shift+X)
## 产物：scenes/PuppetModel.tscn —— 可以在场景面板里展开、单独调材质、换网格，
##       也可以被 PuppetRig 直接加载（检测到该文件就不再程序化生成）。
##
## 注意：脚本里用 owner 串起整棵树，否则 PackedScene 只会存下根节点。

const OUTPUT := "res://scenes/PuppetModel.tscn"


func _run() -> void:
	var root := Node3D.new()
	root.name = "PuppetModel"

	var built := PuppetBuilder.build(root)
	var bone_count: int = built["skeleton"].get_bone_count()
	var handle_count: int = built["handles"].size()

	_set_owner_recursive(root, root)

	var packed := PackedScene.new()
	var err := packed.pack(root)
	if err != OK:
		push_error("[Serialize] pack 失败，错误码 %d" % err)
		root.free()
		return

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://scenes"))
	err = ResourceSaver.save(packed, OUTPUT)
	root.free()

	if err != OK:
		push_error("[Serialize] 保存失败，错误码 %d" % err)
		return

	print("[Serialize] 已生成 %s（骨骼 %d 根 / 抓取点 %d 个）" % [OUTPUT, bone_count, handle_count])
	EditorInterface.get_resource_filesystem().scan()


func _set_owner_recursive(node: Node, owner_root: Node) -> void:
	for child in node.get_children():
		child.owner = owner_root
		_set_owner_recursive(child, owner_root)
