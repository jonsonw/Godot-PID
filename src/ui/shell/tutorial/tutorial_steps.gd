class_name GPTutorialSteps
extends RefCounted

# Copyright © 2026 Jonson Wang
# The tutorial's COURSE TABLE (stage 1 MVP, design §4/§6): pure data — one Dictionary per
# step, adding a lesson = adding a record (the symbol_naming data-driven precedent). The
# controller never hardcodes step semantics; it reads only these keys.
# 教程课程表（阶段1 MVP，方案 §4/§6）：纯数据 —— 一步一条记录，加一课 = 加一条
#（symbol_naming 数据驱动先例）。控制器绝不硬编码步骤语义，只读这些键。
#
# Schema (forward-compatible, ADR-54 style) / Schema（前向兼容，ADR-54 风格）:
#   id        unique persisted key / 唯一持久化键
#   title     i18n key of the task-bar heading / 任务条标题 i18n 键
#   body      i18n key of the instruction text / 指导文字 i18n 键
#   plant     true = put the W20-style demo cluster on the sheet first / 先放置示例图元簇
#   camera    "fit" = fit the sheet first / 先适配图幅
#   focus     tag of the demo symbol to spotlight (world pos from GPTutorialDemo)
#             要聚光的示例图元位号（世界坐标取自 GPTutorialDemo）
#   highlight "library" = spotlight the palette dock / 聚光图元库栏
#   hook      acceptance contract: "selection" | "node_added" / 验收契约
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

const GP_HOOKS: Array[String] = ["selection", "node_added"]

const GP_STEPS: Array[Dictionary] = [
	{
		"id": "t0_roam",
		"title": "tutorial.t0.title",
		"body": "tutorial.t0.body",
		"plant": true,
		"camera": "fit",
		"focus": "P-101",
		"hook": "selection",
	},
	{
		"id": "t1_place",
		"title": "tutorial.t1.title",
		"body": "tutorial.t1.body",
		"highlight": "library",
		"hook": "node_added",
	},
]


static func gpCount() -> int:
	return GP_STEPS.size()


static func gpStepAt(gpI: int) -> Dictionary:
	if gpI < 0 or gpI >= GP_STEPS.size():
		return {}
	return GP_STEPS[gpI]


static func gpIndexOf(gpId: String) -> int:
	for gpI: int in GP_STEPS.size():
		if str(GP_STEPS[gpI].get("id", "")) == gpId:
			return gpI
	return -1
