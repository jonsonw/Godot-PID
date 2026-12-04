class_name GPFlowBox
extends VBoxContainer
# Copyright © 2026 Jonson Wang
#
# The per-sheet WORKFLOW strip in the review panel (W16 / ADR-50): the current state,
# the designer's ONE "submit to next step" button (the engineer never needs to know how
# the chain is configured), and the current level reviewer's two-way decision
# (sign-and-advance OR return-to-designer). Chain disabled = the whole strip hides
# (the open-source default stays untouched).
# 校审面板里的逐图纸**流程**条（W16 / ADR-50）：当前状态、设计者的**唯一**「提交下一级」
# 按钮（工程师无需知道链如何配置），以及当前级校审者的双向决定（签出推进 或 退回设计人）。
# 链未启用时整条隐藏（开源默认体验零打扰）。
#
# Rebuild-free: fixed widgets toggled per refresh (R7: member-Callable binds only).
# 免重建：固定控件按刷新切换（R7：只用成员 Callable 绑定）。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# The host shell contract. / 外壳契约。
var gpHost: GPShellHost = null

var _gpChainLbl: Label = null
var _gpStateLbl: Label = null
var _gpSubmitBtn: Button = null
var _gpSignBtn: Button = null
var _gpReturnBtn: Button = null


func _ready() -> void:
	var gpHead: Label = Label.new()
	gpHead.text = I18n.gpTr("flow.box_title")
	add_child(gpHead)
	# W16q: the WHOLE chain, legible to designer and reviewer alike — they may not open
	# the manager-only chain dialog, but the chain they are walking must still be seen.
	# W16q：**整条**链，设计者与校审者同读 —— 他们无权打开管理者专属的链设置，但正走着
	# 的校审链必须看得见。
	_gpChainLbl = Label.new()
	_gpChainLbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_gpChainLbl)
	_gpStateLbl = Label.new()
	_gpStateLbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_gpStateLbl)
	# The designer's ONE button (the whole point of ADR-50: an engineer submits to
	# "the next step", not to a named stage).
	# 设计者的**唯一**按钮（ADR-50 的本意：工程师提交给「下一步」，而不是某个具名阶段）。
	_gpSubmitBtn = Button.new()
	_gpSubmitBtn.pressed.connect(gpSubmitPressed)
	add_child(_gpSubmitBtn)
	# The reviewer's two-way row. / 校审者的双向决定行。
	_gpSignBtn = Button.new()
	_gpSignBtn.pressed.connect(gpSignPressed)
	add_child(_gpSignBtn)
	_gpReturnBtn = Button.new()
	_gpReturnBtn.pressed.connect(gpReturnPressed)
	add_child(_gpReturnBtn)
	visible = false
	if gpHost != null and gpHost.gpCenter != null:
		if not gpHost.gpCenter.gpActiveChanged.is_connected(gpRefresh):
			gpHost.gpCenter.gpActiveChanged.connect(gpRefresh)
	GPReviewListeners.gpListen(gpRefresh)
	tree_exited.connect(_gpOnExited)


# Refresh from the live state; every widget's visibility IS the permission surface
# (the core re-checks on press — the UI disables are UX, the core is the law).
# 从实时状态刷新；每个控件的可见性**就是**权限面（按下时 core 复核 —— UI 禁用只是
# 体验，core 才是法律）。
func gpRefresh() -> void:
	if gpHost == null or gpHost.gpCenter == null:
		visible = false
		return
	var gpSheet: GPSheet = gpHost.gpCenter.gpActiveSheet()
	var gpChain: Dictionary = GPReviewCoordinator.gpChain()
	if gpSheet == null or not GPReviewChain.gpIsEnabled(gpChain):
		visible = false
		return
	visible = true
	var gpUser: String = gpHost.gpCurrentUser
	var gpOwner: String = gpSheet.gpOwner
	var gpRoles: Array = GPPermissions.gpSessionRoles()
	var gpState: String = GPWorkflowCoordinator.gpFlowState(gpSheet.gpId)
	var gpPendingLvl: String = GPReviewWorkflow.gpPendingLevelId(gpState)
	var gpChainOn: Dictionary = gpChain
	# W16q: the chain line comes from the PURE builder (same authority the manager
	# dialog edits). / W16q：链行出自**纯**构造器（与管理器弹窗编辑的同一权威）。
	_gpChainLbl.text = gpChainLine(gpChainOn)
	# The state line (i18n at the edge). / 状态行（i18n 在边缘）。
	var gpOpen: int = GPReviewComment.gpOpenCount(
		GPReviewCoordinator.gpCommentsAll(), gpSheet.gpId)
	match gpState:
		GPReviewWorkflow.GP_ST_DRAFT:
			_gpStateLbl.text = I18n.gpTr("flow.state_draft")
		GPReviewWorkflow.GP_ST_APPROVED:
			# W16m honesty: approved but the loop not finished = the gate WILL refuse.
			# W16m 诚实化：审定完成但闭环未走完 —— 出图闸**必然**拦截。
			_gpStateLbl.text = I18n.gpTr("flow.state_approved_open") % [gpOpen] \
				if gpOpen > 0 else I18n.gpTr("flow.state_approved")
		_:
			_gpStateLbl.text = I18n.gpTr("flow.state_in") % [
				GPReviewWorkflow.gpLevelName(gpChainOn, gpPendingLvl)]
			if gpOpen > 0:
				_gpStateLbl.text += "\n" + I18n.gpTr("flow.hint_open") % [gpOpen]
	# SUBMIT: draft + the owner (an unowned sheet admits any designer, T-6).
	# 提交：draft + 归属者（无主图接纳任何设计者，T-6）。
	var gpCanSubmit: bool = gpState == GPReviewWorkflow.GP_ST_DRAFT \
		and ((not gpOwner.is_empty() and gpOwner == gpUser)
			or (gpOwner.is_empty() and gpRoles.has("designer")))
	_gpSubmitBtn.visible = gpCanSubmit
	if gpCanSubmit:
		_gpSubmitBtn.text = I18n.gpTr("flow.btn_submit") % [
			GPReviewWorkflow.gpLevelName(gpChainOn,
				GPReviewWorkflow.gpPendingLevelId(
					GPReviewWorkflow.gpFirstState(gpChainOn)))]
	# SIGN AND ADVANCE: pending + the assigned reviewer (or any non-owner reviewer on
	# an unassigned level) + W16m: NO open comment — the loop finishes before the sign
	# (the core re-checks; the UI hiding is the same law made visible).
	# 签出推进：待审 + 被指派者（未指派级别接纳任何非归属者校审者）+ W16m：**无**未闭环
	# 意见 —— 闭环先走完再签出（core 复核；UI 隐藏是同一条法则的可见形态）。
	var gpAssigned: String = GPReviewWorkflow.gpLevelReviewer(gpChainOn, gpPendingLvl)
	var gpCanSign: bool = gpPendingLvl != "" \
		and gpOpen == 0 \
		and not (not gpOwner.is_empty() and gpOwner == gpUser) \
		and ((not gpAssigned.is_empty() and gpAssigned == gpUser)
			or (gpAssigned.is_empty() and gpRoles.has("reviewer")
				and not gpUser.is_empty()))
	_gpSignBtn.visible = gpCanSign
	if gpCanSign:
		var gpNext: String = GPReviewWorkflow.gpNextState(gpChainOn, gpPendingLvl)
		var gpNextName: String = I18n.gpTr("flow.approve_done") if gpNext \
			== GPReviewWorkflow.GP_ST_APPROVED else GPReviewWorkflow.gpLevelName(
			gpChainOn, GPReviewWorkflow.gpPendingLevelId(gpNext))
		_gpSignBtn.text = I18n.gpTr("flow.btn_sign") % gpNextName
	# RETURN: the same surface as sign, plus the manager override.
	# 退回：与签出同一界面，外加管理者代行。
	var gpCanReturn: bool = gpPendingLvl != "" \
		and not (not gpOwner.is_empty() and gpOwner == gpUser) \
		and (gpCanSign or gpRoles.has("manager"))
	_gpReturnBtn.visible = gpCanReturn


# W16q: the chain line as a PURE, testable string — per level "name (reviewer)",
# arrows between levels; an unassigned level says so honestly. The data comes from the
# chain dict itself (the same authority the manager dialog edits).
# W16q：链行是**纯**可测字符串 —— 每级「名称（校审者）」，级间箭头；未指派的级别如实
# 言明。数据取自链字典本体（与管理器弹窗编辑的同一权威）。
static func gpChainLine(gpChain: Dictionary) -> String:
	var gpParts: Array[String] = []
	for gpRawL in gpChain.get("levels", []) as Array:
		var gpL: Dictionary = gpRawL as Dictionary
		var gpRev: String = str(gpL.get("reviewer", ""))
		gpParts.append(str(gpL.get("name", "")) + "（"
			+ (gpRev if not gpRev.is_empty()
				else I18n.gpTr("flow.chain_unassigned")) + "）")
	return I18n.gpTr("flow.chain_line") % [I18n.gpTr("flow.chain_sep").join(gpParts)]


func gpSubmitPressed() -> void:
	if GPWorkflowCoordinator.gpSubmit(gpHost):
		gpRefresh()


func gpSignPressed() -> void:
	var gpSheet: GPSheet = _gpActiveSheet()
	if gpSheet == null:
		return
	if GPWorkflowCoordinator.gpSign(gpHost, gpSheet.gpId, gpSheet.gpName):
		gpRefresh()


func gpReturnPressed() -> void:
	var gpSheet: GPSheet = _gpActiveSheet()
	if gpSheet == null:
		return
	if GPWorkflowCoordinator.gpReturn(gpHost, gpSheet.gpId, gpSheet.gpName):
		gpRefresh()


func _gpActiveSheet() -> GPSheet:
	if gpHost == null or gpHost.gpCenter == null:
		return null
	return gpHost.gpCenter.gpActiveSheet()


# The unsubscribe hook (R7: a named method, not a lambda). / 退订钩子（R7：命名方法而非 lambda）。
func _gpOnExited() -> void:
	GPReviewListeners.gpUnlisten(gpRefresh)
