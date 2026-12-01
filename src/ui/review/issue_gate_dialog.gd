class_name GPReviewGateDialog
extends RefCounted
# Copyright © 2026 Jonson Wang
#
# Static facade for the ISSUE GATE UI (W15 B4 / ADR-49 D4/D5): evaluate one sheet or the
# whole project (DRC via GPExportGate — the SAME engine the DRC panel runs), build the
# per-item missing list, and open the ADR-48 dialog when items are missing. The dialog
# itself is window-shaped code living in gpOpenDialog; evaluation is pure enough to unit-
# test headless.
# **出图闸** UI 的静态门面（W15 B4 / ADR-49 D4/D5）：评估单张图纸或整个工程（DRC 经
# GPExportGate —— 与 DRC 面板**同一套**引擎），构建逐项缺项清单，缺项时打开 ADR-48 弹窗。
# 弹窗本体是 gpOpenDialog 里的窗口代码；评估部分纯到可以 headless 单测。
#
# D5 semantics / D5 语义: single-sheet PDF/DXF exports of a designer's OWN sheet never call
# this facade (always allowed); project-level atlas publication and DEXPI export MUST call
# gpProjectGatePass first.
# 设计者**己有单图**的 PDF/DXF 导出永不经过本门面（恒放行）；项目级图册出版与 DEXPI 导出
# 必须先过 gpProjectGatePass。
#
# Coding rule: every variable declares its type explicitly; every function is static.
# 编码规范：所有变量显式声明类型；函数全部静态。


# Evaluate ONE sheet. Returns the missing-item list (empty = pass).
# 评估**单张**图纸。返回缺项列表（空 = 放行）。
static func gpEvaluateSheet(gpHost: GPShellHost, gpSheet: GPSheet) -> Array[Dictionary]:
	if gpSheet == null:
		return [] as Array[Dictionary]
	var gpDefs: Array[GPSymbolDef] = gpDefsOf(gpHost)
	var gpDrc: Dictionary = GPExportGate.gpCheck([gpSheet] as Array, gpDefs, gpStdOf(gpSheet))
	var gpMissing: Array[Dictionary] = GPReviewChain.gpGate(
		GPReviewCoordinator.gpChain(), GPReviewCoordinator.gpSignoffs(),
		GPReviewCoordinator.gpCommentsAll(), gpSheet.gpId, gpSheet.gpOwner,
		not bool(gpDrc.get("blocked", true)), GPReviewCoordinator.gpHasRoster,
		GPWorkflowCoordinator.gpFlows())
	# Attach the sheet title so a project-wide dialog can name the offender.
	# 附上图纸标题，使全工程弹窗能点名问题图纸。
	for gpM in gpMissing:
		gpM["sheet"] = gpSheet.gpName
	return gpMissing


# Evaluate EVERY sheet; true only when all pass. The atlas/DEXPI gate input.
# 评估**每张**图纸；全部通过才为真。图册 / DEXPI 闸的输入。
static func gpProjectGatePass(gpHost: GPShellHost) -> bool:
	for gpSheet in gpSheetsOf(gpHost):
		if not gpEvaluateSheet(gpHost, gpSheet).is_empty():
			return false
	return true


# Run the gate over the project and open the report dialog when ANY sheet has missing
# items. Returns true when the caller may proceed (all pass).
# 对全工程跑闸，任一图纸有缺项即弹报告窗。返回 true 时调用方可继续（全部通过）。
static func gpGuardProject(gpHost: GPShellHost) -> bool:
	var gpAllMissing: Array[Dictionary] = []
	for gpSheet in gpSheetsOf(gpHost):
		gpAllMissing.append_array(gpEvaluateSheet(gpHost, gpSheet))
	if gpAllMissing.is_empty():
		return true
	gpOpenDialog(gpHost, gpAllMissing, true)
	return false


# Run the gate over the ACTIVE sheet and open the report dialog. Always opens (pass or
# fail) — the gate dialog is also the SIGNOFF surface, so a designer/reviewer can confirm
# levels from here.
# 对**当前**图纸跑闸并打开报告窗。无论通过与否都打开 —— 出图闸弹窗同时是**签出**界面，
# 设计者 / 校审者由此确认各级。
static func gpOpenForActive(gpHost: GPShellHost) -> void:
	var gpSheet: GPSheet = gpActiveOf(gpHost)
	var gpMissing: Array[Dictionary] = gpEvaluateSheet(gpHost, gpSheet)
	gpOpenDialog(gpHost, gpMissing, false)


# The ADR-48 dialog: resizable, draggable, popup_centered, full-rect content (R8), with a
# per-item missing list OR the pass banner, plus the per-level signoff rows.
# ADR-48 弹窗：可缩放、可拖拽、popup_centered、内容根 FULL_RECT（R8），含逐项缺项清单或
# 通过横幅，外加逐级签出行。
static func gpOpenDialog(gpHost: GPShellHost, gpMissing: Array[Dictionary],
		gpProjectScope: bool) -> void:
	var gpWin: Window = Window.new()
	gpWin.title = I18n.gpTr("review.gate_title")
	# X-close law (2026-11-29): Godot never auto-closes on the native X — wire it.
	# X 键铁律（2026-11-29）：Godot 原生 X 从不自动关窗 —— 必须接线。
	gpWin.close_requested.connect(gpWin.queue_free)
	gpWin.unresizable = false
	gpWin.visible = false
	gpWin.min_size = Vector2i(560, 380)
	var gpRoot: Control = Control.new()
	gpRoot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gpRoot.custom_minimum_size = Vector2(540, 340)
	gpWin.add_child(gpRoot)
	var gpV: VBoxContainer = VBoxContainer.new()
	gpV.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gpRoot.add_child(gpV)
	var gpHead: Label = Label.new()
	gpHead.text = I18n.gpTr("review.gate_scope_project") if gpProjectScope \
		else I18n.gpTr("review.gate_scope_sheet")
	gpV.add_child(gpHead)
	var gpList: ItemList = ItemList.new()
	gpList.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gpList.select_mode = ItemList.SELECT_SINGLE
	gpV.add_child(gpList)
	var gpClose: Button = Button.new()
	gpClose.text = I18n.gpTr("sl.close")
	gpClose.pressed.connect(gpWin.queue_free)
	gpV.add_child(gpClose)
	if gpMissing.is_empty():
		gpList.add_item(I18n.gpTr("review.gate_pass"))
	else:
		for gpM in gpMissing:
			gpList.add_item(gpItemText(gpM))
	# Signoff rows: every chain level, its assignee, its state, and a sign button ONLY
	# for the level the workflow currently pends at (W16 ADR-50: signing is the flow's
	# sign-and-advance; off-flow signing refuses in the core anyway).
	# 签出行：每个链级别、指派人、状态，签出按钮**只**出现在流程当前待审级
	#（W16 ADR-50：签出即流程的「签出推进」；越级签出在 core 里也会被拒）。
	var gpChain: Dictionary = GPReviewCoordinator.gpChain()
	if GPReviewChain.gpIsEnabled(gpChain) and not gpProjectScope:
		var gpPendingLvl: String = GPWorkflowCoordinator.gpPendingLevelId(
			gpActiveOf(gpHost).gpId)
		for gpRaw in gpChain.get("levels", []) as Array:
			var gpL: Dictionary = gpRaw as Dictionary
			var gpLvlId: String = str(gpL.get("id", ""))
			var gpResult: String = GPReviewChain.gpSignedResult(
				GPReviewCoordinator.gpSignoffs(), gpActiveOf(gpHost).gpId, gpLvlId)
			var gpStateKey: String = "review.sign_none"
			if gpResult == GPReviewChain.GP_RESULT_CONFIRMED:
				gpStateKey = "review.sign_confirmed"
			elif gpResult == GPReviewChain.GP_RESULT_COMMENTS_CLOSED:
				gpStateKey = "review.sign_closed"
			gpList.add_item(I18n.gpTr("review.sign_row") % [str(gpL.get("name", "")),
				(str(gpL.get("reviewer", "")) if not str(gpL.get("reviewer", "")).is_empty()
				else "-"), I18n.gpTr(gpStateKey)])
			if gpLvlId == gpPendingLvl and str(gpL.get("reviewer", "")) == gpHost.gpCurrentUser \
					and not str(gpL.get("reviewer", "")).is_empty():
				var gpSign: Button = Button.new()
				gpSign.text = I18n.gpTr("review.sign_btn") % str(gpL.get("name", ""))
				gpSign.pressed.connect(gpSignPressed.bind(gpHost, gpLvlId, gpWin))
				gpV.add_child(gpSign)
	gpHost.add_child(gpWin)
	gpWin.popup_centered()


# One signoff press: sign-off AND flow advance in ONE action (W16 ADR-50 — the gate
# dialog and the flow box share GPWorkflowCoordinator's single entry point).
# 一次签出：签出与流程推进在**同一个动作**里（W16 ADR-50 —— 出图闸弹窗与流程框共用
# GPWorkflowCoordinator 的唯一入口）。
static func gpSignPressed(gpHost: GPShellHost, gpLevelId: String, gpWin: Window) -> void:
	var gpSheet: GPSheet = gpActiveOf(gpHost)
	if gpSheet == null:
		return
	if not GPWorkflowCoordinator.gpSign(gpHost, gpSheet.gpId, gpSheet.gpName):
		return
	gpWin.queue_free()


# Machine item -> one human line (i18n at the edge). / 机器缺项 → 一行人话（i18n 在边缘）。
static func gpItemText(gpM: Dictionary) -> String:
	var gpCode: String = str(gpM.get("code", ""))
	var gpSheet: String = str(gpM.get("sheet", ""))
	var gpParams: Array = gpM.get("params", []) as Array
	match gpCode:
		GPReviewChain.GP_GATE_DRC:
			return I18n.gpTr("review.gate_drc") if gpSheet == "" \
				else I18n.gpTr("review.gate_drc_sheet") % gpSheet
		GPReviewChain.GP_GATE_LEVEL:
			return I18n.gpTr("review.gate_level") % str(gpParams[0]) if gpParams.size() > 0 \
				else I18n.gpTr("review.gate_level") % "-"
		GPReviewChain.GP_GATE_COMMENTS:
			return I18n.gpTr("review.gate_comments") % str(gpParams[0]) \
				if gpParams.size() > 0 else I18n.gpTr("review.gate_comments") % "0"
		GPReviewChain.GP_GATE_SELF:
			return I18n.gpTr("review.gate_self") % str(gpParams[0]) if gpParams.size() > 0 \
				else I18n.gpTr("review.gate_self") % "-"
		GPReviewChain.GP_GATE_FLOW:
			return I18n.gpTr("review.gate_flow") % _gpFlowStateText(str(gpParams[0])) \
				if gpParams.size() > 0 else I18n.gpTr("review.gate_flow") % "-"
	return gpCode


# A raw workflow state -> one human phrase. / 原始流程状态 → 一句人话。
static func _gpFlowStateText(gpState: String) -> String:
	match gpState:
		GPReviewWorkflow.GP_ST_DRAFT:
			return I18n.gpTr("flow.state_draft")
		GPReviewWorkflow.GP_ST_APPROVED:
			return I18n.gpTr("flow.state_approved")
	var gpLevelId: String = GPReviewWorkflow.gpPendingLevelId(gpState)
	if gpLevelId != "":
		return I18n.gpTr("flow.state_in") % [GPReviewWorkflow.gpLevelName(
			GPReviewCoordinator.gpChain(), gpLevelId)]
	return gpState


# ---- host accessors / 宿主访问器 ----
static func gpSheetsOf(gpHost: GPShellHost) -> Array:
	if gpHost == null or gpHost.gpCenter == null:
		return [] as Array
	return gpHost.gpCenter.gpToSheets()


static func gpActiveOf(gpHost: GPShellHost) -> GPSheet:
	if gpHost == null or gpHost.gpCenter == null:
		return null
	return gpHost.gpCenter.gpActiveSheet()


static func gpDefsOf(gpHost: GPShellHost) -> Array[GPSymbolDef]:
	var gpOut: Array[GPSymbolDef] = []
	if gpHost == null:
		return gpOut
	for gpDef in gpHost.gpDefsSnapshot():
		var gpD: GPSymbolDef = gpDef as GPSymbolDef
		if gpD != null:
			gpOut.append(gpD)
	return gpOut


static func gpStdOf(gpSheet: GPSheet) -> GPProjectStandard:
	if gpSheet != null and gpSheet.gpGraph != null:
		return gpSheet.gpGraph.gpStandard
	return null
