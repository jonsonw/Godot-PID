class_name GPReviewToolbox
extends PanelContainer
# Copyright © 2026 Jonson Wang
#
# The REVIEWER'S TOOLBOX (W15 follow-up / ADR-49 D3 UI-fit): the left dock REPLACEMENT for
# sessions without the sheet-edit capability. Judged by CAPABILITY, not by role —
# `gpCanEditProps()` (GP_CAP_SHEET_EDIT) is the single criterion, so admin-with-designer
# seeds and designer+reviewer duals keep the normal palette, while a pure reviewer (or a
# manager) gets this toolbox instead of a symbol library full of tools the gates would
# refuse anyway ("not shown at all" beats "shown but refused").
# **校审者工具箱**（W15 后续 / ADR-49 D3 的 UI 适配）：左侧栏在**无图纸编辑能力**的会话下的
# 替换面。判据按**能力**而非角色 —— `gpCanEditProps()`（GP_CAP_SHEET_EDIT）是唯一判据：admin
# 叠加 designer 的种子与「设计兼校审」保持正常图元库；纯校审者（或管理者）拿到的是这个工具箱
# 而不是一排闸门本来就会拒绝的工具（「根本不显示」胜过「显示但拒绝」）。
#
# One-blade wiring / 单刀接线: the static gpApply() is THE switch, called from
# GPIdentityCoordinator._gpSyncPermissionSession — the ONE place every session change
# (login / switch / logout / roster edit) already funnels through. Idempotent: calling it
# again with the same state is a no-op. Button actions route through
# gpMenuCoord.gpOnMenu(...) — the SAME code path as the menu bar (never a second dispatcher).
# **单刀接线**：静态 gpApply() 是**唯一开关**，由 GPIdentityCoordinator._gpSyncPermissionSession
# 调用 —— 那是每次会话变化（登录 / 切换 / 登出 / 名单编辑）早已汇聚的**唯一**咽喉。幂等：
# 同态重调是无操作。按钮动作经 gpMenuCoord.gpOnMenu(...) 路由 —— 与菜单栏**同一条代码路径**
#（绝无第二分发器）。
#
# Layering / 分层: ui/shell side; consumes the session review state (GPReviewCoordinator)
# and the core helpers (GPReviewComment.gpOpenCount). No lambda captures (R7); anchors via
# set_anchors_and_offsets_preset (R8). Coding rule: every variable declares its type.
# 分层：ui/shell 侧；消费会话校审状态（GPReviewCoordinator）与 core 助手
#（GPReviewComment.gpOpenCount）。无 lambda 捕获（R7）；锚点走 set_anchors_and_offsets_preset
#（R8）。编码规范：所有变量显式声明类型。

# The host shell contract. / 外壳契约。
var gpHost: GPShellHost = null

# Summary labels refreshed by gpRefresh(). / 由 gpRefresh() 刷新的摘要标签。
var _gpSheetLabel: Label = null
var _gpSummary: Label = null


# The DECISION (pure, testable): does the current session want the toolbox? True iff the
# session lacks the sheet-edit capability — by CAPABILITY, not role, so admin+designer
# seeds and designer-reviewer duals stay on the normal palette.
# **决策**（纯函数，可测）：当前会话是否需要工具箱？当且仅当会话缺图纸编辑能力 —— 按**能力**
# 而非角色：admin 叠加 designer 的种子与「设计兼校审」保持正常图元库。
static func gpWantsToolbox() -> bool:
	return not GPPermissions.gpCanEditProps()


# THE switch (idempotent). Swap the left dock for the toolbox when the session cannot edit
# sheets; restore it when it can. Safe before / after project load and on repeated calls.
# **唯一开关**（幂等）。会话无图纸编辑能力时把左栏换成工具箱；有能力时还原。项目载入前后
# 与重复调用均安全。
static func gpApply(gpHost: GPShellHost) -> void:
	if gpHost == null:
		return
	var gpEdit: bool = not gpWantsToolbox()
	var gpToolbox: GPReviewToolbox = null
	for gpChild in gpHost.gpBodySplit.get_children():
		var gpCand: GPReviewToolbox = gpChild as GPReviewToolbox
		if gpCand != null:
			gpToolbox = gpCand
	if gpEdit:
		# Restore the normal palette; the toolbox keeps existing hidden (cheap, avoids
		# rebuild churn on role flips). / 还原正常图元库；工具箱保留但隐藏（代价极小，
		# 避免角色翻转时的重建抖动）。
		gpHost.gpLeftDock.visible = true
		if gpToolbox != null:
			gpToolbox.visible = false
		return
	gpHost.gpLeftDock.visible = false
	if gpToolbox == null:
		gpToolbox = GPReviewToolbox.new()
		gpToolbox.gpHost = gpHost
		gpHost.gpBodySplit.add_child(gpToolbox)
		# Put the toolbox where the left dock sits (first slot of the body split).
		# 把工具箱放到左栏的位置（Body split 的第一槽位）。
		gpHost.gpBodySplit.move_child(gpToolbox, 0)
	gpToolbox.visible = true
	gpToolbox.gpRefresh()


func _ready() -> void:
	custom_minimum_size = Vector2(220, 0)
	var gpV: VBoxContainer = VBoxContainer.new()
	gpV.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(gpV)
	var gpTitle: Label = Label.new()
	gpTitle.text = I18n.gpTr("toolbox.title")
	gpV.add_child(gpTitle)
	_gpSheetLabel = Label.new()
	_gpSheetLabel.text = I18n.gpTr("toolbox.no_sheet")
	_gpSheetLabel.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	gpV.add_child(_gpSheetLabel)
	_gpSummary = Label.new()
	_gpSummary.text = I18n.gpTr("toolbox.no_sheet")
	_gpSummary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	gpV.add_child(_gpSummary)
	var gpBtnInbox: Button = Button.new()
	gpBtnInbox.text = I18n.gpTr("toolbox.btn_inbox")
	gpBtnInbox.pressed.connect(gpOpenInbox)
	gpV.add_child(gpBtnInbox)
	var gpBtnGate: Button = Button.new()
	gpBtnGate.text = I18n.gpTr("toolbox.btn_gate")
	gpBtnGate.pressed.connect(gpOpenGate)
	gpV.add_child(gpBtnGate)
	var gpBtnMarks: Button = Button.new()
	gpBtnMarks.text = I18n.gpTr("toolbox.btn_marks")
	gpBtnMarks.pressed.connect(gpToggleMarks)
	gpV.add_child(gpBtnMarks)
	# Chain setup stays manager-only (hidden for reviewers; the menu handler refuses
	# honestly anyway). / 链设置仍仅管理者（对校审者隐藏；菜单处理器本就如实拒绝）。
	if GPPermissions.gpCanRewriteMatrix():
		var gpBtnChain: Button = Button.new()
		gpBtnChain.text = I18n.gpTr("toolbox.btn_chain")
		gpBtnChain.pressed.connect(gpOpenChain)
		gpV.add_child(gpBtnChain)
	var gpSpacer: Control = Control.new()
	gpSpacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gpV.add_child(gpSpacer)
	# Summary follows the active sheet. / 摘要跟随活动图纸。
	if gpHost != null and gpHost.gpCenter != null:
		if not gpHost.gpCenter.gpActiveChanged.is_connected(gpRefresh):
			gpHost.gpCenter.gpActiveChanged.connect(gpRefresh)


# All four actions go through the menu dispatcher — ONE code path, zero duplication.
# 四个动作全部走菜单分发器 —— 一条代码路径，零重复。
func gpOpenInbox() -> void:
	gpHost.gpMenuCoord.gpOnMenu("review_inbox")


func gpOpenGate() -> void:
	gpHost.gpMenuCoord.gpOnMenu("review_gate")


func gpToggleMarks() -> void:
	gpHost.gpMenuCoord.gpOnMenu("review_marks")


func gpOpenChain() -> void:
	gpHost.gpMenuCoord.gpOnMenu("review_chain")


# Refresh the summary from the live review state. / 从实时校审状态刷新摘要。
func gpRefresh() -> void:
	if gpHost == null or gpHost.gpCenter == null:
		return
	var gpSheet: GPSheet = gpHost.gpCenter.gpActiveSheet()
	if gpSheet == null:
		_gpSheetLabel.text = I18n.gpTr("toolbox.no_sheet")
		_gpSummary.text = ""
		return
	_gpSheetLabel.text = I18n.gpTr("toolbox.sheet_of") % gpSheet.gpName
	var gpOpen: int = GPReviewComment.gpOpenCount(GPReviewCoordinator.gpCommentsAll(),
		gpSheet.gpId)
	var gpSigns: Array = GPReviewCoordinator.gpSignoffs()
	var gpSigned: String = I18n.gpTr("review.sign_none")
	for gpRawS in gpSigns:
		var gpS: Dictionary = gpRawS as Dictionary
		if str(gpS.get("sheet_id", "")) == gpSheet.gpId:
			gpSigned = str(gpS.get("result", ""))
	_gpSummary.text = "%s\n%s" % [
		I18n.gpTr("toolbox.open_count") % gpOpen,
		I18n.gpTr("toolbox.sign_state") % gpSigned,
	]
