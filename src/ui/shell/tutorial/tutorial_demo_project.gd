class_name GPTutorialDemo
extends RefCounted

# Copyright © 2026 Jonson Wang
# The tutorial's BUILTIN DEMO CONTENT (stage 1 MVP; D1 ruled A 2026-12-30): a W20-style
# process row — pump -> heat exchanger -> tank — planted through the NORMAL edit path
# (GPEditService.gpPlaceNode => commands + events, undoable one by one). It is practice
# material on the user's own sheet, not a document swap: the full sandbox (memory copy +
# save blocking, design 警示①) is deferred to stage 2.
# 教程的内置示例内容（阶段1 MVP；D1 已于 2026-12-30 裁定为 A）：一行 W20 风格工艺 ——
# 泵 -> 换热器 -> 储罐 —— 经**正规**编辑路径植入（GPEditService.gpPlaceNode => 命令 + 事件，
# 逐个可撤销）。它是用户自己图纸上的练习素材，而非文档替换：完整沙箱（内存副本 + 阻断
# 保存覆盖，方案 警示①）延至阶段 2。
# Symbol ids MUST exist in the builtin palette (pinned in GUT against GPDexpiMapping.GP_SYMBOLS)
# so the canvas resolves defs and renders real glyphs. Positions in world mm, one process row.
# 符号 id 必须存在于内置图元库（GUT 对照 GPDexpiMapping.GP_SYMBOLS 钉死），使画布能解析
# 定义并渲染真实字形。坐标为世界毫米，一行工艺流向。
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

const GP_PUMP: String = "L-PUMP-001"
const GP_HEAT: String = "L-HEAT-001"
const GP_TANK: String = "L-TANK-001"

# The T0 spotlight target: the pump's world position (the leftmost symbol of the row).
# T0 聚光目标：泵的世界坐标（整行的最左侧图元）。
const GP_FOCUS_POS: Vector2 = Vector2(150.0, 90.0)
const GP_FOCUS_TAG: String = "P-101"


# The plan is PURE so it is pinnable headlessly; gpPlant() is the only side-effecting call.
# 计划是**纯**的以便 headless 钉住；gpPlant() 是唯一有副作用的调用。
static func gpPlan() -> Array[Dictionary]:
	return [
		{"symbol_id": GP_PUMP, "tag": "P-101", "pos": Vector2(150.0, 90.0)},
		{"symbol_id": GP_HEAT, "tag": "E-101", "pos": Vector2(240.0, 90.0)},
		{"symbol_id": GP_TANK, "tag": "T-101", "pos": Vector2(330.0, 90.0)},
	]


# Plant the cluster through the edit service. Refused entries come back as "" and are
# skipped silently — a half-planted demo still serves the lesson.
# 经编辑服务植入图元簇。被拒条目返回空串并静默跳过 —— 半成的示例也足以支撑课程。
static func gpPlant(gpActions: GPEditService) -> Array[String]:
	var gpOut: Array[String] = []
	for gpItem: Dictionary in gpPlan():
		gpOut.append(gpActions.gpPlaceNode(str(gpItem.get("symbol_id", "")),
			gpItem.get("pos", Vector2.ZERO) as Vector2, str(gpItem.get("tag", ""))))
	return gpOut
