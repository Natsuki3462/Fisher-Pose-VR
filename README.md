# Fisher Pose VR

在 PCVR 里用双手直接抓住木偶的关节摆姿势，摆完一键导出 —— 结果直接喂给
**[ComfyUI-Fisher-Pose](https://github.com/Work-Fisher/ComfyUI-Fisher-Pose)**，
或者当 Qwen-Image 之类的姿势参考。

引擎是 **Godot 4.4 + 内置 OpenXR**，没有第三方插件，没有外部模型依赖，
开箱就是一个程序化生成的木质人偶。

---

## 为什么做这个

用鼠标在 3D 软件里摆人体姿势，本质上是在用二维输入解三维问题：转一个关节要切三个轴，
还看不见深度。VR 里双手直接抓关节，"手往哪走，关节就往哪去"，是身体记忆最直接的方式。

这个项目只做这一件事，并且把结果直接对接到 Fisher Pose 的工作流里。

---

## 特性

| 能力 | 说明 |
|---|---|
| **双手抓取** | 同一根骨可以被两只手同时握住，目标取两手平均，不会互相打架 |
| **两骨解析 IK** | 拖手腕 / 脚踝，肘膝自动弯曲，不会出现反关节 |
| **中关节可拖** | 抓肘 / 膝时转的是大臂 / 大腿，**关节本身跟着手走** |
| **任意关节可旋转** | 手 / 脚完全跟手柄朝向；肘 / 膝 / 胸 / 脊柱转手腕 = 绕骨轴扭 |
| **手指可掰** | 换成带手指骨的 VRM 后，每根手指的指尖都有抓取点 |
| **撤销 / 镜像 / 重置** | 面板一键操作，最多 30 步历史 |
| **导出即用** | Fisher Pose 的「我的姿势」存档 + 渲染好的人偶参考图，一次导出两个文件 |
| **可换模型** | `replace.bat` 在原版木质人偶和你的 VRM / GLB 之间一键切换 |

---

## 环境要求

- **Windows 10 / 11**
- **Godot 4.4 stable（win64）** —— 见下面「先装 Godot」
- **PCVR 头显 + OpenXR 运行时**：SteamVR，或 Virtual Desktop（VDXR）
- 没有头显也能跑桌面模式，只是没有双手抓取

---

## 快速开始

### 1. 先装 Godot

仓库**不含** Godot 可执行文件（约 100 MB）。二选一：

1. 下载 [Godot 4.4 stable · win64](https://godotengine.org/download)，
   把 `Godot_v4.4-stable_win64.exe` 放进本目录的 `.tools\` 文件夹
2. 或者把 `godot.exe` 加进系统 `PATH`

两个 `.bat` 会按 `.tools/Godot*.exe` → `PATH` 的顺序自己找，找不到会提示。

### 2. 双击 `openXR.bat`

会自动请求管理员权限（**非管理员时 OpenXR 拿不到头显**），然后让你选串流方式：

| 选项 | 场景 |
|---|---|
| `[1]` Virtual Desktop / VDXR | 不启动 SteamVR，用系统默认 OpenXR 运行时 |
| `[2]` SteamVR | 启动 SteamVR，并强制用它当 OpenXR 运行时 |
| `[3]` 直接启动 | 什么都不改 |

启动器会把 `%APPDATA%` 重定向到 `.tools\appdata`，**不往 C 盘写东西**。

### 3. 没有头显？直接开编辑器

用 Godot 打开本目录，按 F5，就是桌面模式：鼠标左键抓关节、右键按面板。

---

## 操作

### VR

| 操作 | 作用 |
|---|---|
| 左摇杆 | 平移（贴着你看的方向走，1.8 m/s） |
| 右摇杆左右 | 30° 步进转身 |
| 右摇杆前后 | 升降（-2.5 ~ 2.5 m，可降到地板以下看脚踝） |
| **Grip** | 抓住最近的关节 |
| 扳机 | 按面板按钮（导出 / 重置 / 镜像 / 撤销 / 退出） |
| 右手 A / 左手 X | 回到原点 |

**抓不同部位的行为不一样：**

| 抓的地方 | 拖动 | 转手腕 |
|---|---|---|
| 手腕 / 脚踝 | 两骨 IK，把手 / 脚拉到手上 | 完全跟手柄朝向（手掌、脚尖一起转） |
| 手肘 / 膝盖 | 转大臂 / 大腿，**肘 / 膝本身跟着手走** | 绕大臂轴扭 |
| 胸 / 脊柱 | 转动该段，带动上半身 | 绕骨轴扭 |
| 头 | — | 完全跟手柄朝向 |
| 指尖（需 VRM） | 两骨 IK 把整根手指掰弯 | — |

> 肘 / 膝只能落在大臂 / 大腿为半径的球面上 —— 骨头长度是固定的。
> 想弯肘请抓手腕。

### 桌面模式

`WASD` 移动 · `空格` 升 · `Shift` 降 · **左键**抓 · **右键**按面板 ·
`Tab` 换手 · `E` 导出 · `R` 重置 · `M` 镜像 · `Z` 撤销

---

## 导出

面板点「导出」，或桌面模式按 `E`。**一次导出两个文件**，都在 `output/`：

| 文件 | 内容 |
|---|---|
| `VR_<时间戳>.json` | **Fisher Pose「我的姿势」存档**，带 256 px 缩略图，`doc` 在顶层 |
| `VR_<时间戳>_image2.png` | **渲染好的人偶参考图**，直接当 Fisher 的 image2 |

只有这两个，文件名同主干，不会认错。

---

## 接到 Fisher Pose

### 路线 A：image2（最稳）

把 `VR_*_image2.png` 拖进 Fisher Pose 编辑器的 **image2（拍摄框人偶姿态参考）**。
这是插件官方消费的输入形式，零适配风险。

### 路线 B：进「我的姿势」列表

把 `VR_*.json` 整个文件复制进：

```
ComfyUI/user/default/fisher_pose/poses/
```

刷新 Fisher 页面就能在「我的姿势」里看到。也可以让脚本帮你复制：

```bash
python tools/import_to_fisher.py output/VR_20261204_220220.json
```

脚本会按 `--poses-dir` → 环境变量 `FISHER_POSES_DIR` → 逐级向上搜索的顺序
定位 poses 目录，找不到会提示怎么指定。

---

## 换成自己的模型

双击 **`replace.bat`**，三选项菜单：

```
[1] 更换为原版木偶
[2] 自定义模型样式   ← 弹文件选择框，挑 VRM / GLB
[3] 退出
```

选 2 会把模型**复制**一份到 `assets/puppet_custom.glb`，之后运行不再依赖你选的原始文件，
并自动让 Godot 重新导入。也支持命令行直达：

```bat
replace.bat classic    :: 切回原版
replace.bat custom     :: 弹选择框换模型
replace.bat status     :: 只看当前样式
```

- 只接受 **`.vrm` / `.glb`**（自包含单文件）。`.gltf` 引用外部 `.bin` 和贴图，单独复制必然缺资源
- 模型自带手指骨（VRoid 的 `J_Bip_*` 命名）时，会自动获得每根手指的指尖抓取点
- 想关掉手指抓取点（觉得挡手）：`data/style.cfg` 里 `fingers=0`

---

## 项目结构

```
├── openXR.bat              双击启动：提权 → 选串流方式 → 起 Godot
├── replace.bat             原版 / 自定义模型一键切换
├── project.godot           Godot 4.4 工程（OpenXR 内置）
├── scenes/                 Main.tscn + 烘焙好的木质人偶
├── scripts/
│   ├── puppet/             骨架定义、木偶构建、抓取状态机
│   ├── grab/               手柄射线、抓取点、两骨 IK
│   ├── pose/               JSON 导出、人偶图渲染
│   ├── vr/                 XR 移动、手柄可视化
│   └── ui/                 3D 面板
├── tools/                  烘焙 / 自检 / 导出校验 / Fisher 导入脚本
├── assets/                 放你自己的模型（不入库）
└── output/                 导出产物（不入库）
```

---

## 一些实现上的取舍

**为什么不用刚体物理抓取** —— 木偶是骨骼动画，物理抓取会让肢体乱甩、穿模。
这里走「手柄位置 → 骨骼朝向」的解析式驱动，手感是"手指捏着关节走"，稳定且可复现。

**为什么 IK 用解析解而不是迭代** —— 两骨 IK 有闭式解（余弦定理），
一帧算完、不会抖、不会不收敛，比 FABRIK / CCD 更适合这种小规模骨架。

**导出给 Fisher 为什么要做两次修正** —— 两套骨架的 rest 旋转都是 identity，
但**朝向**和**静止姿势**都不同（本工程面朝 -Z 的 T-pose，Fisher 面朝 +Z 的 A-pose）。
所以每根骨要做绕 Y 轴 180° 换轴 + 静止朝向对齐，否则腿会前后颠倒、手腕会歪。

---

## 常见问题

**进不去 VR？** 窗口左上角会显示原因，程序会自动重试 20 秒。检查：
是不是用管理员启动、OpenXR 运行时是否被别的程序占着（VDXR 模式下 SteamVR 会抢头显）。

**导入 Fisher 报 `"undefined" is not valid JSON`？** 放错文件了。
只能放 `VR_*.json`，它是顶层带 `doc` 的存档。

**换成 VRM 后姿势导进 Fisher 有偏差？** 两套骨架的体型比例不同（本工程 1.72 m，
Fisher 的木偶是另一套比例），关节朝向是一致的，轮廓会有出入。

---

## 开发

```bash
# 无头自检（抓取 / 双手同抓 / 镜像 / 导出 / 校验和）
.tools/Godot_v4.4-stable_win64_console.exe --headless --path . --script tools/selfcheck.gd

# 重新烘焙木质人偶
.tools/Godot_v4.4-stable_win64_console.exe --headless --path . --script tools/bake_puppet.gd

# 校验导出的 JSON
python tools/verify_pose.py output/VR_xxx.json
```

---

## 相关项目

- **[Work-Fisher/ComfyUI-Fisher-Pose](https://github.com/Work-Fisher/ComfyUI-Fisher-Pose)** ——
  本项目的导出格式就是照着它做的：`VR_*.json` 是它能直接加载的「我的姿势」存档，
  `VR_*_image2.png` 是它的 image2 输入。没有这个插件，这个项目就只是半个工具。

---

## 许可

[Apache License 2.0](LICENSE) © 2026 Natsuki3462
