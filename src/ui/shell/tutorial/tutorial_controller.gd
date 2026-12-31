class_name GPTutorialController
extends Node

# Copyright © 2026 Jonson Wang
# Tutorial state machine (stage 1 MVP, design §3): owns the CURRENT step, subscribes the
# acceptance hooks on the sheet's GPEventBus, advances on completion, and persists
# breakpoints in Settings.gpHudUi["tutorial"]. ZERO canvas/UI knowledge: the camera moves,
# the demo planting and the overlay arrive as narrow Callables / a collaborator — the same
# seam discipline as GPCrossSheetController.gpStateSink.
# 教程状态机（阶段1 MVP，方案 §3）：**只**持有当前步骤、在图纸 GPEventBus 上订阅验收钩子、
# 完成即前进、断点持久化于 Settings.gpHudUi["tutorial"]。**零**画布/UI 认知：运镜、示例植入
# 与浮层都以窄 Callable / 协作者到来 —— 与 GPCrossSheetController.gpStateSink 同一缝口纪律。
#
# Registers in the "gp_tutorial_host" group so the ☰ help menu can reach it without any
# shell contract (GPBootRoot group precedent). D3 ruled A: skippable AND re-entrant —
# a skipped tutorial never nags again, a finished one never re-runs, a mid-way quitter
# resumes at the first non-done step.
# 自注册进 "gp_tutorial_host" 组，使 ☰ 帮助菜单无需外壳契约即可找到它（GPBootRoot 组先例）。
# D3 已裁定 A：可跳过且可重入 —— 跳过后绝不再打扰、毕业后绝不重跑、中途退出者从首个
# 未完成步骤续学。
# 警示② (design): the sheet bus dies with its sheet — the shell rebinds via gpBindBus()
# on every sheet switch (same rule as the review chain).
# 警示②（方案）：图纸总线随图纸消亡 —— 外壳在每次切图时经 gpBindBus() 重挂
#（与校审链同一规则）。
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

signal gpStepEntered(gpStep: Dictionary, gpIndex: int)
signal gpStepCompleted(gpStep: Dictionary, gpIndex: int)
signal gpFinished
signal gpSkipped

const GP_GROUP: String = "gp_tutorial_host"
const GP_KEY: String = "tutorial"

# The sheet's event bus (rebound on every sheet switch via gpBindBus / 警示②).
# 图纸事件总线（每次切图经 gpBindBus 重挂 / 警示②）。
var gpBus: GPEventBus = null
# Seams / 缝口: plant the demo cluster, fit the sheet, focus a world point.
var gpPlantFn: Callable = Callable()
var gpCamFit: Callable = Callable()
var gpCamFocus: Callable = Callable()
# Settings owner (injected for tests; falls back to the autoload / 测试可注入；回退 autoload)。
var gpSettingsNode: Object = null
var gpIndex: int = 0
var gpDone: Array[String] = []
var gpRunning: bool = false
# Node count at step entry — the "node_added" hook is a NET-INCREASE diff (design §5).
# 进入步骤时的节点数 —— "node_added" 钩子是**净增**差分（方案 §5）。
var _gpNodeCount: int = 0


func _ready() -> void:
	add_to_group(GP_GROUP)


# Start (or resume). Idempotent: a running tutorial is a no-op; skipped/graduate stay silent.
# 启动（或续学）。幂等：运行中即空操作；已跳过 / 已毕业保持沉默。
func gpStart() -> void:
	if gpRunning:
		return
	_gpLoad()
	var gpState: Dictionary = _gpState()
	if bool(gpState.get("skipped", false)):
		return
	if gpDone.size() >= GPTutorialSteps.gpCount():
		return
	gpIndex = 0
	while gpIndex < GPTutorialSteps.gpCount() and gpDone.has(_gpIdAt(gpIndex)):
		gpIndex += 1
	if gpIndex >= GPTutorialSteps.gpCount():
		return
	gpRunning = true
	gpBindBus(gpBus)
	gpEnterStep()


# Rebind the acceptance hooks to a (new) sheet's bus — 警示②.
# 把验收钩子重挂到（新）图纸的总线 —— 警示②。
func gpBindBus(gpBusIn: GPEventBus) -> void:
	if gpBus != null:
		if gpBus.gpSelectionChanged.is_connected(_gpOnSelection):
			gpBus.gpSelectionChanged.disconnect(_gpOnSelection)
		if gpBus.gpGraphChanged.is_connected(_gpOnGraph):
			gpBus.gpGraphChanged.disconnect(_gpOnGraph)
	gpBus = gpBusIn
	if gpBus == null:
		return
	gpBus.gpSelectionChanged.connect(_gpOnSelection)
	gpBus.gpGraphChanged.connect(_gpOnGraph)


func gpSkip() -> void:
	if not gpRunning:
		return
	gpRunning = false
	var gpState: Dictionary = _gpState()
	gpState["skipped"] = true
	_gpWrite(gpState)
	gpSkipped.emit()


# Step entry: rebase the node baseline, then plant + camera, THEN announce (so a view that
# reacts to gpStepEntered sees the planted sheet already).
# 步骤进入：先重定节点基线，再植入 + 运镜，**最后**宣布（使响应 gpStepEntered 的视图看到
# 的已是植入后的图面）。
func gpEnterStep() -> void:
	var gpStep: Dictionary = GPTutorialSteps.gpStepAt(gpIndex)
	if gpStep.is_empty():
		return
	_gpNodeCount = _gpGraphNodeCount()
	if bool(gpStep.get("plant", false)) and gpPlantFn.is_valid():
		gpPlantFn.call()
	if str(gpStep.get("camera", "")) == "fit" and gpCamFit.is_valid():
		gpCamFit.call()
	if gpCamFocus.is_valid():
		gpCamFocus.call(GPTutorialDemo.GP_FOCUS_POS)
	gpStepEntered.emit(gpStep, gpIndex)


func _gpOnSelection(_gpIds: Array[String]) -> void:
	_gpTryComplete("selection")


func _gpOnGraph(gpGraph: GPPIDGraph) -> void:
	if gpGraph == null:
		return
	var gpN: int = gpGraph.gpNodes.size()
	if gpN > _gpNodeCount:
		_gpNodeCount = gpN
		_gpTryComplete("node_added")


func _gpTryComplete(gpHook: String) -> void:
	if not gpRunning:
		return
	var gpStep: Dictionary = GPTutorialSteps.gpStepAt(gpIndex)
	if str(gpStep.get("hook", "")) != gpHook:
		return
	gpDone.append(_gpIdAt(gpIndex))
	var gpState: Dictionary = _gpState()
	gpState["done_steps"] = gpDone.duplicate()
	_gpWrite(gpState)
	gpStepCompleted.emit(gpStep, gpIndex)
	if gpDone.size() >= GPTutorialSteps.gpCount():
		gpRunning = false
		gpFinished.emit()
		return
	gpIndex += 1
	gpEnterStep()


func _gpIdAt(gpI: int) -> String:
	return str(GPTutorialSteps.gpStepAt(gpI).get("id", ""))


# The controller NEVER reaches the graph directly: the baseline is only what the bus last
# told it (0 before any signal = a fresh sheet), and every in-sheet edit rides the
# gpGraphChanged diff. / 控制器**绝不**直取图：基线只以总线最后告知的值为准
#（任何信号前为 0 = 全新图纸），图内编辑一律走 gpGraphChanged 差分。
func _gpGraphNodeCount() -> int:
	return _gpNodeCount


# The shell (which owns the canvas) rebases the node-count baseline whenever the graph is
# replaced wholesale (load / new) — an in-sheet edit rides the gpGraphChanged diff instead.
# 持有画布的外壳在图被**整体**替换（载入 / 新建）时重定节点基线 —— 图内编辑走
# gpGraphChanged 差分即可。
func gpRebaseCount(gpN: int) -> void:
	_gpNodeCount = gpN


func _gpSettings() -> Object:
	if gpSettingsNode != null:
		return gpSettingsNode
	return get_node_or_null("/root/Settings")


func _gpState() -> Dictionary:
	var gpS: Object = _gpSettings()
	if gpS == null:
		return {}
	return (gpS.gpHudUi as Dictionary).get(GP_KEY, {}) as Dictionary


func _gpLoad() -> void:
	var gpRaw: Array = _gpState().get("done_steps", []) as Array
	gpDone.clear()
	for gpId: String in gpRaw:
		gpDone.append(gpId)


func _gpWrite(gpState: Dictionary) -> void:
	var gpS: Object = _gpSettings()
	if gpS == null:
		return
	var gpUi: Dictionary = gpS.gpHudUi as Dictionary
	gpUi[GP_KEY] = gpState
	gpS.gpSave()
