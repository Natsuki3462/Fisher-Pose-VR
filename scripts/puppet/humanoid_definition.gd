@tool
class_name HumanoidDefinition
extends RefCounted
## 人形骨架定义（纯数据，无节点）。
##
## 坐标约定：+Y 向上，-Z 为角色正面，**-X 为角色自身左侧**（面朝 -Z 时，左手在 -X）。
## 所有骨骼的静止旋转都是 identity —— 骨骼朝向完全由「到子骨的位移」决定，
## 因此抓取算法不依赖任何 rest 朝向，换成 VRM / Mixamo / GLB 也能直接用。
##
## 两套骨架共用一张「语义 → 骨骼名」表：
##   classic —— 程序化木质人偶（21 骨，无手指）
##   vrm     —— VRM 0.x 模型（165 骨，含 30 根手指骨），骨骼名是 VRoid 的 J_Bip_* 命名

const HEIGHT := 1.72
const ROOT_BONE := "Hips"

# ================================================================ 原版木质人偶骨架

## 顺序即骨骼索引顺序：父骨必须排在子骨之前。
const BONES := [
	{"name": "Hips",       "parent": "",           "offset": Vector3( 0.000,  1.000,  0.000)},
	{"name": "Spine",      "parent": "Hips",       "offset": Vector3( 0.000,  0.120,  0.000)},
	{"name": "Chest",      "parent": "Spine",      "offset": Vector3( 0.000,  0.180,  0.000)},
	{"name": "Neck",       "parent": "Chest",      "offset": Vector3( 0.000,  0.200,  0.000)},
	{"name": "Head",       "parent": "Neck",       "offset": Vector3( 0.000,  0.100,  0.000)},

	{"name": "L_Clavicle", "parent": "Chest",      "offset": Vector3(-0.060,  0.140,  0.000)},
	{"name": "L_UpperArm", "parent": "L_Clavicle", "offset": Vector3(-0.120,  0.020,  0.000)},
	{"name": "L_LowerArm", "parent": "L_UpperArm", "offset": Vector3( 0.000, -0.280,  0.000)},
	{"name": "L_Hand",     "parent": "L_LowerArm", "offset": Vector3( 0.000, -0.260,  0.000)},

	{"name": "R_Clavicle", "parent": "Chest",      "offset": Vector3( 0.060,  0.140,  0.000)},
	{"name": "R_UpperArm", "parent": "R_Clavicle", "offset": Vector3( 0.120,  0.020,  0.000)},
	{"name": "R_LowerArm", "parent": "R_UpperArm", "offset": Vector3( 0.000, -0.280,  0.000)},
	{"name": "R_Hand",     "parent": "R_LowerArm", "offset": Vector3( 0.000, -0.260,  0.000)},

	{"name": "L_UpperLeg", "parent": "Hips",       "offset": Vector3(-0.090, -0.060,  0.000)},
	{"name": "L_LowerLeg", "parent": "L_UpperLeg", "offset": Vector3( 0.000, -0.440,  0.000)},
	{"name": "L_Foot",     "parent": "L_LowerLeg", "offset": Vector3( 0.000, -0.440,  0.000)},
	{"name": "L_Toes",     "parent": "L_Foot",     "offset": Vector3( 0.000, -0.060, -0.130)},

	{"name": "R_UpperLeg", "parent": "Hips",       "offset": Vector3( 0.090, -0.060,  0.000)},
	{"name": "R_LowerLeg", "parent": "R_UpperLeg", "offset": Vector3( 0.000, -0.440,  0.000)},
	{"name": "R_Foot",     "parent": "R_LowerLeg", "offset": Vector3( 0.000, -0.440,  0.000)},
	{"name": "R_Toes",     "parent": "R_Foot",     "offset": Vector3( 0.000, -0.060, -0.130)},
]

# ================================================================ 语义映射

## semantic → {classic, vrm, fisher}
##   classic : 木质人偶的骨骼名
##   vrm     : VRM 0.x（VRoid）骨骼名
##   fisher  : Fisher Pose 的 MakeHuman 骨骼名（导出用）
const SEMANTIC := {
	"hips":       {"classic": "Hips",       "vrm": "J_Bip_C_Hips",       "fisher": "pelvis"},
	"spine":      {"classic": "Spine",      "vrm": "J_Bip_C_Spine",      "fisher": "spine_01"},
	"chest":      {"classic": "Chest",      "vrm": "J_Bip_C_Chest",      "fisher": "spine_03"},
	"neck":       {"classic": "Neck",       "vrm": "J_Bip_C_Neck",       "fisher": "neck_01"},
	"head":       {"classic": "Head",       "vrm": "J_Bip_C_Head",       "fisher": "head"},

	"l_clavicle": {"classic": "L_Clavicle", "vrm": "J_Bip_L_Shoulder",   "fisher": "clavicle_l"},
	"l_shoulder": {"classic": "L_UpperArm", "vrm": "J_Bip_L_UpperArm",   "fisher": "upperarm_l"},
	"l_elbow":    {"classic": "L_LowerArm", "vrm": "J_Bip_L_LowerArm",   "fisher": "lowerarm_l"},
	"l_wrist":    {"classic": "L_Hand",     "vrm": "J_Bip_L_Hand",       "fisher": "hand_l"},

	"r_clavicle": {"classic": "R_Clavicle", "vrm": "J_Bip_R_Shoulder",   "fisher": "clavicle_r"},
	"r_shoulder": {"classic": "R_UpperArm", "vrm": "J_Bip_R_UpperArm",   "fisher": "upperarm_r"},
	"r_elbow":    {"classic": "R_LowerArm", "vrm": "J_Bip_R_LowerArm",   "fisher": "lowerarm_r"},
	"r_wrist":    {"classic": "R_Hand",     "vrm": "J_Bip_R_Hand",       "fisher": "hand_r"},

	"l_hip":      {"classic": "L_UpperLeg", "vrm": "J_Bip_L_UpperLeg",   "fisher": "thigh_l"},
	"l_knee":     {"classic": "L_LowerLeg", "vrm": "J_Bip_L_LowerLeg",   "fisher": "calf_l"},
	"l_ankle":    {"classic": "L_Foot",     "vrm": "J_Bip_L_Foot",       "fisher": "foot_l"},
	"l_toe":      {"classic": "L_Toes",     "vrm": "J_Bip_L_ToeBase",    "fisher": "ball_l"},

	"r_hip":      {"classic": "R_UpperLeg", "vrm": "J_Bip_R_UpperLeg",   "fisher": "thigh_r"},
	"r_knee":     {"classic": "R_LowerLeg", "vrm": "J_Bip_R_LowerLeg",   "fisher": "calf_r"},
	"r_ankle":    {"classic": "R_Foot",     "vrm": "J_Bip_R_Foot",       "fisher": "foot_r"},
	"r_toe":      {"classic": "R_Toes",     "vrm": "J_Bip_R_ToeBase",    "fisher": "ball_r"},
}

## 手指（只有 VRM 有）。VRoid 命名：J_Bip_L_Index1 / 2 / 3
const FINGERS := ["thumb", "index", "middle", "ring", "little"]
const FINGER_VRM_NAME := {
	"thumb": "Thumb", "index": "Index", "middle": "Middle", "ring": "Ring", "little": "Little",
}


static func finger_bone(side: String, finger: String, index: int) -> String:
	## side: "L" / "R"；index: 1(近节) 2(中节) 3(远节)
	return "J_Bip_%s_%s%d" % [side, FINGER_VRM_NAME[finger], index]


## 语义 → 指定骨架里的骨骼名；该骨架没有这根骨就返回 ""
static func bone(semantic: String, style: String) -> String:
	if not SEMANTIC.has(semantic):
		return ""
	return String(SEMANTIC[semantic].get(style, ""))


# ================================================================ 抓取配置（按语义）

## mode:
##   ik     —— 两骨解析 IK（chain = [根, 中, 末]），拖末端让中关节自然弯曲
##   aim    —— 把该骨朝向手柄旋转（子骨刚性跟随），适合拨肘/膝/胸
##   rotate —— 骨骼姿态直接跟随手柄 6DoF 旋转（头）
##
## pole 是「弯曲平面的兜底方向」：抓取瞬间如果肢体几乎是直的，中关节在轴线上，
## 极向量退化，就用这个方向决定肘/膝往哪边弯（胳膊向后弯、腿向前弯）。
## radius_<style> 可以按骨架单独调抓取半径。
const GRABS_SEM := {
	"l_wrist": {"mode": "ik",  "chain": ["l_shoulder", "l_elbow", "l_wrist"], "radius": 0.080, "radius_vrm": 0.075, "terminal": true,  "pole": Vector3(0, 0, 1)},
	"r_wrist": {"mode": "ik",  "chain": ["r_shoulder", "r_elbow", "r_wrist"], "radius": 0.080, "radius_vrm": 0.075, "terminal": true,  "pole": Vector3(0, 0, 1)},
	"l_ankle": {"mode": "ik",  "chain": ["l_hip", "l_knee", "l_ankle"],      "radius": 0.090, "radius_vrm": 0.085, "terminal": true,  "pole": Vector3(0, 0, -1)},
	"r_ankle": {"mode": "ik",  "chain": ["r_hip", "r_knee", "r_ankle"],      "radius": 0.090, "radius_vrm": 0.085, "terminal": true,  "pole": Vector3(0, 0, -1)},

	# 肘/膝：抓的是中关节，但真正要转的是**上一级**（大臂/大腿），
	# 这样拖动手柄时移动的是肘/膝本身。转自己只会让小臂/小腿甩动、关节原地不动。
	"l_elbow": {"mode": "aim", "drive": "l_shoulder", "aim_child": "l_elbow", "radius": 0.062, "radius_vrm": 0.055},
	"r_elbow": {"mode": "aim", "drive": "r_shoulder", "aim_child": "r_elbow", "radius": 0.062, "radius_vrm": 0.055},
	"l_knee":  {"mode": "aim", "drive": "l_hip",      "aim_child": "l_knee",  "radius": 0.072, "radius_vrm": 0.070},
	"r_knee":  {"mode": "aim", "drive": "r_hip",      "aim_child": "r_knee",  "radius": 0.072, "radius_vrm": 0.070},

	"chest":   {"mode": "aim", "aim_child": "neck",  "radius": 0.110, "radius_vrm": 0.130},
	"spine":   {"mode": "aim", "aim_child": "chest", "radius": 0.100, "radius_vrm": 0.115},
	"head":    {"mode": "rotate",                    "radius": 0.105, "radius_vrm": 0.120},
}

## 手指抓取点：抓住「远节」把整根手指拉弯（两骨 IK：近节 → 中节 → 远节）
const FINGER_GRAB_RADIUS := 0.011


## 生成指定骨架的抓取表：骨骼名 → 配置
static func grabs(style: String, fingers_enabled := false) -> Dictionary:
	var out := {}
	for sem in GRABS_SEM:
		var cfg: Dictionary = GRABS_SEM[sem]
		var b := bone(sem, style)
		if b == "":
			continue
		var c := cfg.duplicate(true)
		c["radius"] = float(cfg.get("radius_" + style, cfg.get("radius", 0.07)))

		if cfg.has("chain"):
			var chain: Array = []
			for s in cfg["chain"]:
				var cb := bone(String(s), style)
				if cb == "":
					chain.clear()
					break
				chain.append(cb)
			if chain.size() != 3:
				continue
			c["chain"] = chain

		if cfg.has("aim_child"):
			var ab := bone(String(cfg["aim_child"]), style)
			if ab == "":
				continue
			c["aim_child"] = ab
		if cfg.has("drive"):
			var db := bone(String(cfg["drive"]), style)
			if db == "":
				continue
			c["drive"] = db

		out[b] = c

	if fingers_enabled and style == "vrm":
		for side in ["L", "R"]:
			for f in FINGERS:
				var p3 := finger_bone(side, f, 3)
				out[p3] = {
					"mode": "ik",
					"chain": [finger_bone(side, f, 1), finger_bone(side, f, 2), p3],
					"radius": FINGER_GRAB_RADIUS,
					"terminal": false,
					"pole": Vector3(0, 1, 0),
					"finger": true,
				}
	return out


## 镜像时成对的骨骼（左↔右）
static func mirror_pairs(style: String) -> Array:
	var out: Array = []
	for sem in ["clavicle", "shoulder", "elbow", "wrist", "hip", "knee", "ankle", "toe"]:
		var a := bone("l_" + sem, style)
		var b := bone("r_" + sem, style)
		if a != "" and b != "":
			out.append([a, b])
	return out


## 镜像时保持中线、只做左右翻转的骨骼
static func center_bones(style: String) -> Array:
	var out: Array = []
	for sem in ["hips", "spine", "chest", "neck", "head"]:
		var b := bone(sem, style)
		if b != "":
			out.append(b)
	return out


## 导出用的语义关键点：[显示名, 语义]
const JOINT_SEM := [
	["hips", "hips"], ["spine", "spine"], ["chest", "chest"], ["neck", "neck"], ["head", "head"],
	["l_shoulder", "l_shoulder"], ["l_elbow", "l_elbow"], ["l_wrist", "l_wrist"],
	["r_shoulder", "r_shoulder"], ["r_elbow", "r_elbow"], ["r_wrist", "r_wrist"],
	["l_hip", "l_hip"], ["l_knee", "l_knee"], ["l_ankle", "l_ankle"], ["l_toe", "l_toe"],
	["r_hip", "r_hip"], ["r_knee", "r_knee"], ["r_ankle", "r_ankle"], ["r_toe", "r_toe"],
]


static func joints(style: String) -> Array:
	var out: Array = []
	for j in JOINT_SEM:
		var b := bone(String(j[1]), style)
		if b != "":
			out.append({"name": String(j[0]), "bone": b})
	return out


## 骨骼名 → Fisher 骨骼名（只包含该骨架里存在的）
static func fisher_map(style: String) -> Dictionary:
	var out := {}
	for sem in SEMANTIC:
		var e: Dictionary = SEMANTIC[sem]
		var b := String(e.get(style, ""))
		if b != "" and e.has("fisher"):
			out[b] = e["fisher"]
	# 手指：VRM 有 30 根，Fisher 也有 30 根（index/middle/ring/pinky/thumb × 01..03 × l/r）
	if style == "vrm":
		for side in ["L", "R"]:
			for f in FINGERS:
				for k in [1, 2, 3]:
					out[finger_bone(side, f, k)] = finger_fisher(side, f, k)
	return out


## Fisher 的手指骨命名：index_01_l / middle_02_r / pinky_03_l ...
## 注意 Fisher 把「小指」叫 pinky，VRM 叫 Little —— 名字对不上就会整根丢掉
const FISHER_FINGER_NAME := {
	"thumb": "thumb", "index": "index", "middle": "middle", "ring": "ring", "little": "pinky",
}


static func finger_fisher(side: String, finger: String, index: int) -> String:
	return "%s_%02d_%s" % [FISHER_FINGER_NAME[finger], index, side.to_lower()]


## Fisher 木偶各骨的「静止朝向」（head→tail 单位向量，Fisher 自己的骨架空间）。
## 从 body pack 的顶点质心算出。用途：两套骨架的 rest **旋转**都是 identity，但骨头的
## **指向**差很多（我们是 T-pose、Fisher 是 A-pose，前臂差 58°），不补偿的话手臂/手腕
## 一导入就歪。导出时用它做静止朝向对齐：R_target = R_flipped · Quaternion(d_fisher, d_ours)
const FISHER_REST_DIR := {
	"pelvis": Vector3(0.0000, 0.8860, -0.4637),
	"spine_01": Vector3(0.0000, 0.9409, 0.3388),
	"spine_03": Vector3(0.0000, 0.9775, -0.2110),
	"neck_01": Vector3(0.0000, 0.9964, 0.0852),
	"head": Vector3(0.0000, 0.9985, -0.0547),
	"clavicle_l": Vector3(0.9316, 0.0359, -0.3618),
	"clavicle_r": Vector3(-0.9316, 0.0359, -0.3618),
	"upperarm_l": Vector3(0.6380, -0.7700, -0.0062),
	"upperarm_r": Vector3(-0.6380, -0.7700, -0.0062),
	"lowerarm_l": Vector3(0.5225, -0.4601, 0.7178),
	"lowerarm_r": Vector3(-0.5225, -0.4601, 0.7178),
	"hand_l": Vector3(-0.0667, -0.7270, 0.6834),
	"hand_r": Vector3(0.0667, -0.7270, 0.6834),
	"thigh_l": Vector3(0.1133, -0.9925, 0.0468),
	"thigh_r": Vector3(-0.1133, -0.9925, 0.0468),
	"calf_l": Vector3(0.1611, -0.9832, -0.0863),
	"calf_r": Vector3(-0.1611, -0.9832, -0.0863),
	"foot_l": Vector3(0.0017, -0.4730, 0.8811),
	"foot_r": Vector3(-0.0017, -0.4730, 0.8811),
	"ball_l": Vector3(-0.0485, 0.1375, 0.9893),
	"ball_r": Vector3(0.0485, 0.1375, 0.9893),
	"index_01_l": Vector3(0.1428, -0.5363, 0.8319),
	"index_01_r": Vector3(-0.1428, -0.5363, 0.8319),
	"index_02_l": Vector3(0.0102, -0.6615, 0.7499),
	"index_02_r": Vector3(-0.0102, -0.6615, 0.7499),
	"index_03_l": Vector3(-0.0180, -0.6751, 0.7375),
	"index_03_r": Vector3(0.0180, -0.6751, 0.7375),
	"middle_01_l": Vector3(0.3271, -0.6713, 0.6652),
	"middle_01_r": Vector3(-0.3271, -0.6713, 0.6652),
	"middle_02_l": Vector3(0.1373, -0.7377, 0.6611),
	"middle_02_r": Vector3(-0.1373, -0.7377, 0.6611),
	"middle_03_l": Vector3(0.1514, -0.7507, 0.6430),
	"middle_03_r": Vector3(-0.1514, -0.7507, 0.6430),
	"ring_01_l": Vector3(0.4083, -0.7370, 0.5386),
	"ring_01_r": Vector3(-0.4083, -0.7370, 0.5386),
	"ring_02_l": Vector3(0.2016, -0.8092, 0.5518),
	"ring_02_r": Vector3(-0.2016, -0.8092, 0.5518),
	"ring_03_l": Vector3(0.2299, -0.8289, 0.5099),
	"ring_03_r": Vector3(-0.2299, -0.8289, 0.5099),
	"pinky_01_l": Vector3(0.2864, -0.8445, 0.4524),
	"pinky_01_r": Vector3(-0.2864, -0.8445, 0.4524),
	"pinky_02_l": Vector3(0.1611, -0.8916, 0.4232),
	"pinky_02_r": Vector3(-0.1611, -0.8916, 0.4232),
	"pinky_03_l": Vector3(0.1473, -0.9086, 0.3908),
	"pinky_03_r": Vector3(-0.1473, -0.9086, 0.3908),
	"thumb_01_l": Vector3(-0.3798, -0.1901, 0.9053),
	"thumb_01_r": Vector3(0.3798, -0.1901, 0.9053),
	"thumb_02_l": Vector3(-0.3089, -0.4065, 0.8598),
	"thumb_02_r": Vector3(0.3089, -0.4065, 0.8598),
	"thumb_03_l": Vector3(-0.2884, -0.4711, 0.8336),
	"thumb_03_r": Vector3(0.2884, -0.4711, 0.8336),
}

## 2D 火柴人连线（按语义名，两套骨架通用）
const BONES_2D := [
	["hips", "spine"], ["spine", "chest"], ["chest", "neck"], ["neck", "head"],
	["neck", "l_shoulder"], ["l_shoulder", "l_elbow"], ["l_elbow", "l_wrist"],
	["neck", "r_shoulder"], ["r_shoulder", "r_elbow"], ["r_elbow", "r_wrist"],
	["hips", "l_hip"], ["l_hip", "l_knee"], ["l_knee", "l_ankle"], ["l_ankle", "l_toe"],
	["hips", "r_hip"], ["r_hip", "r_knee"], ["r_knee", "r_ankle"], ["r_ankle", "r_toe"],
]
