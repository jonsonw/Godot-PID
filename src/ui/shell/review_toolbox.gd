class_name GPReviewToolbox
extends PanelContainer
# Copyright © 2026 Jonson Wang
#
# The REVIEWER'S TOOLBOX (W15 follow-up / ADR-49 D3 UI-fit; tools-in-panel ruling
# 2026-11-26): the left dock REPLACEMENT for sessions without the sheet-edit capability.
# Judged by CAPABILITY, not by role — gpCanEditProps() (GP_CAP_SHEET_EDIT) is the single
# criterion. Contents:
#   1. summary (active sheet / DESIGNER / open comments / signoff state);
#   2. the red-pen TOOLS THEMSELVES — freehand / line / arrow / text + clear + exit, one
#      click arms the tool on the active canvas (no second click, no canvas-top toolbar);
#   3. notify-the-designer button (enabled once the sheet's comments are all closed).
# gpApply is THE switch, also lazily assembles the GPReviewPanel right-dock tab (design
# view) and keeps the mark layer attached so red ink is ALWAYS visible.
# **校审者工具箱**（W15 后续 / ADR-49 D3 的 UI 适配；2026-11-26 拍板「工具直接进面板」）：
# 左侧栏在**无图纸编辑能力**的会话下的替换面。判据按**能力**而非角色 —— gpCanEditProps()
#（GP_CAP_SHEET_EDIT）是唯一判据。内容：
#   1. 摘要（当前图纸 / **设计人** / 未闭环意见 / 签出状态）；
#   2. 红笔**工具本体** —— 自由笔 / 直线 / 箭头 / 文字 + 清除本图 + 退出标注，一键即在
#      活动画布上膛（无二次点击，无画布顶部浮条）；
#   3. 「通知设计人」按钮（图纸意见全部闭环后可点）。
# gpApply 是唯一开关，同时惰性装配 GPReviewPanel 右栏标签页（设计视图）并保持标注层挂载，
# 使红笔**永远可见**。
#
# One-blade wiring / 单刀接线: gpApply is called from
# GPIdentityCoordinator._gpSyncPermissionSession — the ONE place every session change
# (login / switch / logout / roster edit) already funnels through. Idempotent. Button
# actions that are NOT direct toolbox operations ride gpMenuCoord.gpOnMenu(...) — the SAME
# code path as the menu bar.
# 单刀接线：gpApply 由 GPIdentityCoordinator._gpSyncPermissionSession 调用 —— 每次会话
# 变化（登录 / 切换 / 登出 / 名单编辑）早已汇聚的唯一咽喉。幂等。非工具箱直接操作的动作
# 经 gpMenuCoord.gpOnMenu(...) 路由 —— 与菜单栏同一条代码路径。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# The host shell contract. / 外壳契约。
var gpHost: GPShellHost = null

# Summary labels refreshed by gpRefresh(). / 由 gpRefresh() 刷新的摘要标签。
var _gpSheetLabel: Label = null
var _gpSummary: Label = null

# The red-pen tools block. Built ONCE (not gated at build time); its VISIBILITY follows
# the LIVE session on every refresh — a capability granted later (roster edit, session
# switch, project matrix) shows the tools the same instant (W16l fix: a toolbox created
# before the annotate grant used to stay tool-less forever, because gpApply reuses the
# instance idempotently and never rebuilds).
# 红笔工具块。只建**一次**（建时不作能力门控）；可见性在每次刷新时跟随**实时**会话 ——
# 后到的能力（名单改派 / 切换会话 / 项目矩阵）同一瞬间亮出工具（W16l 修复：工具箱若在
# 批注能力授予**之前**创建，因 gpApply 幂等复用、永不重建而永远缺工具）。
var _gpToolsBlock: VBoxContainer = null

# The designer line + the notify button. / 设计人行 + 通知按钮。
var _gpOwnerLabel: Label = null
var _gpNotifyBtn: Button = null


# The DECISION (pure, testable): does the current session want the toolbox? True iff the
# session lacks the sheet-edit capability — by CAPABILITY, not role, so admin+designer
# seeds and designer-reviewer duals stay on the normal palette.
# **决策**（纯函数，可测）：当前会话是否需要工具箱？当且仅当会话缺图纸编辑能力 —— 按**能力**
# 而非角色：admin 叠加 designer 的种子与「设计兼校审」保持正常图元库。
static func gpWantsToolbox() -> bool:
	return not GPPermissions.gpCanEditProps()


# THE switch (idempotent). Three duties in one funnel: (a) swap the left dock for the
# toolbox per capability; (b) lazily assemble the review panel right-dock tab (ALL
# sessions — the design view needs the comment list); (c) keep the mark layer attached to
# the active canvas so red ink is ALWAYS visible, and announce unread notifications.
# **唯一开关**（幂等）。一个咽喉三件事：(a) 按能力换左栏；(b) 惰性装配校审面板右栏标签
#（**所有**会话 —— 设计视图需要意见列表）；(c) 保持标注层挂载使红笔永远可见，并播报未读通知。
static func gpApply(gpHost: GPShellHost) -> void:
	if gpHost == null:
		return
	gpEnsurePanel(gpHost)
	# Session change = the mark EDIT session dies (2026-11-26 ruling: only the reviewer
	# mutates marks). The armed edit mode MUST NOT survive a user switch — force-exit it
	# on every canvas, silently and before anything else.
	# 会话变化 = 标注**编辑会话**终止（2026-11-26 拍板：仅校审者可变更标注）。进入编辑态
	# 绝不能跨用户切换存活 —— 先在**所有**画布上强制退出。
	for gpCv in gpHost.gpCenter.gpAllCanvases():
		var gpLayer: GPMarkLayer = GPMarkLayer.gpOf(gpCv)
		if gpLayer != null:
			gpLayer.gpSetEditMode(false)
	var gpToolbox: GPReviewToolbox = null
	for gpChild in gpHost.gpBodySplit.get_children():
		var gpCand: GPReviewToolbox = gpChild as GPReviewToolbox
		if gpCand != null:
			gpToolbox = gpCand
	if not gpWantsToolbox():
		# Restore the normal palette; the toolbox keeps existing hidden (cheap, avoids
		# rebuild churn on role flips). / 还原正常图元库；工具箱保留但隐藏（代价极小，
		# 避免角色翻转时的重建抖动）。
		gpHost.gpLeftDock.visible = true
		if gpToolbox != null:
			gpToolbox.visible = false
	else:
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
	# W16l: the reviewer's sheet filter follows EVERY session change (and resets to
	# all-visible on non-reviewer sessions — the same call is the reset path).
	# W16l：校审者的图纸过滤跟随**每一次**会话变化（非校审会话全部恢复显示 —— 同一调用
	# 即复位路径）。
	GPReviewSheetFilter.gpApply(gpHost)
	# Red ink is ALWAYS visible: attach the mark layer to the active canvas (idempotent).
	# 红笔永远可见：把标注层幂等挂到活动画布。
	GPMarkLayer.gpAttach(gpHost.gpActiveCanvas())
	# Announce unread notifications addressed to the session user (designer hand-off).
	# 播报发给会话用户的未读通知（设计人交接）。
	var gpUnread: int = GPReviewCoordinator.gpUnreadCount(gpHost.gpCurrentUser)
	if gpUnread > 0:
		gpHost.gpSetState("status.review_notified", [gpUnread])


# Lazily assemble the review panel tab in the right dock (idempotent). Public so tests and
# future callers can force it. / 在右栏惰性装配校审面板标签（幂等）。公开以便测试与未来
# 调用方强制装配。
static func gpEnsurePanel(gpHost: GPShellHost) -> void:
	if gpHost == null or gpHost.gpTabs == null:
		return
	for gpChild in gpHost.gpTabs.get_children():
		if gpChild is GPReviewPanel:
			(gpChild as GPReviewPanel).gpRefresh()
			return
	var gpPanel: GPReviewPanel = GPReviewPanel.new()
	gpPanel.gpHost = gpHost
	gpPanel.name = I18n.gpTr("rpanel.title")
	gpHost.gpTabs.add_child(gpPanel)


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
	_gpOwnerLabel = Label.new()
	_gpOwnerLabel.text = I18n.gpTr("toolbox.owner_none")
	_gpOwnerLabel.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	gpV.add_child(_gpOwnerLabel)
	_gpSummary = Label.new()
	_gpSummary.text = I18n.gpTr("toolbox.no_sheet")
	_gpSummary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	gpV.add_child(_gpSummary)
	# W16q: the "show ALL sheets" escape hatch — reviewing often references other
	# sheets; the widget self-decides its visibility (pure-review sessions only).
	# W16q：「显示全部图纸」逃生口 —— 校审时常需参考其他图纸；可见性由控件自判
	#（仅纯校审会话）。
	var gpFilterToggle: GPReviewFilterToggle = GPReviewFilterToggle.new()
	gpFilterToggle.gpHost = gpHost
	gpV.add_child(gpFilterToggle)
	# The red-pen TOOLS THEMSELVES (2026-11-26 ruling: one click, no second step).
	# Built UNCONDITIONALLY into a dedicated block; visibility follows the live session
	# in gpRefresh (the W16l fix — the old build-time gate froze the _ready snapshot).
	# 红笔**工具本体**（2026-11-26 拍板：一键上膛，无第二步）。**无条件**建进专属块；
	# 可见性在 gpRefresh 跟随实时会话（W16l 修复 —— 旧的建时门控把 _ready 快照冻结了）。
	_gpToolsBlock = VBoxContainer.new()
	gpV.add_child(_gpToolsBlock)
	var gpToolsHead: Label = Label.new()
	gpToolsHead.text = I18n.gpTr("toolbox.marks_head")
	_gpToolsBlock.add_child(gpToolsHead)
	var gpTools: Array = [
		["select", "review.marks_tool_select"],
		[GPReviewMark.GP_KIND_FREEHAND, "review.marks_tool_freehand"],
		[GPReviewMark.GP_KIND_LINE, "review.marks_tool_line"],
		[GPReviewMark.GP_KIND_ARROW, "review.marks_tool_arrow"],
		[GPReviewMark.GP_KIND_TEXT, "review.marks_tool_text"],
	] as Array
	for gpRawT in gpTools:
		var gpT: Array = gpRawT as Array
		var gpBtn: Button = Button.new()
		gpBtn.text = I18n.gpTr(str(gpT[1]))
		gpBtn.pressed.connect(gpArmTool.bind(str(gpT[0])))
		_gpToolsBlock.add_child(gpBtn)
	var gpClear: Button = Button.new()
	gpClear.text = I18n.gpTr("review.marks_clear")
	gpClear.pressed.connect(gpClearSheet)
	_gpToolsBlock.add_child(gpClear)
	# The mark stack controls: undo / redo / delete-selected. All ride the dedicated
	# review mark stack (NOT the main GPCommandStack).
	# 标注栈控制键：撤销 / 重做 / 删除所选。全部走**专属**校审标注栈（非主 GPCommandStack）。
	var gpUndoBtn: Button = Button.new()
	gpUndoBtn.text = I18n.gpTr("review.marks_undo")
	gpUndoBtn.pressed.connect(gpUndoMarks)
	_gpToolsBlock.add_child(gpUndoBtn)
	var gpRedoBtn: Button = Button.new()
	gpRedoBtn.text = I18n.gpTr("review.marks_redo")
	gpRedoBtn.pressed.connect(gpRedoMarks)
	_gpToolsBlock.add_child(gpRedoBtn)
	var gpDelBtn: Button = Button.new()
	gpDelBtn.text = I18n.gpTr("review.marks_del")
	gpDelBtn.pressed.connect(gpDeleteSelected)
	_gpToolsBlock.add_child(gpDelBtn)
	# The BINDING buttons (2026-11-29 ruling): raise a comment FROM the multi
	# selection; a text mark converts to a comment with its text prefilled.
	# **挂靠**按钮（2026-11-29 拍板）：从**多选**选区生成意见；文字标注一键转意见
	#（文字预填）。
	var gpMakeBtn: Button = Button.new()
	gpMakeBtn.text = I18n.gpTr("review.marks_make_comment")
	gpMakeBtn.pressed.connect(gpMakeComment)
	_gpToolsBlock.add_child(gpMakeBtn)
	var gpToCmtBtn: Button = Button.new()
	gpToCmtBtn.text = I18n.gpTr("review.marks_to_comment")
	gpToCmtBtn.pressed.connect(gpTextToComment)
	_gpToolsBlock.add_child(gpToCmtBtn)
	var gpExit: Button = Button.new()
	gpExit.text = I18n.gpTr("review.marks_exit")
	gpExit.pressed.connect(gpExitMarks)
	_gpToolsBlock.add_child(gpExit)
	# The INITIAL visibility answers the CURRENT session (gpRefresh keeps it live).
	# 初始可见性即**当前**会话的答案（gpRefresh 持续保鲜）。
	_gpToolsBlock.visible = GPPermissions.gpCanAnnotate()
	# The designer hand-off. / 设计人交接。
	_gpNotifyBtn = Button.new()
	_gpNotifyBtn.text = I18n.gpTr("toolbox.btn_notify")
	_gpNotifyBtn.pressed.connect(gpNotifyDesigner)
	_gpNotifyBtn.disabled = true
	gpV.add_child(_gpNotifyBtn)
	var gpBtnInbox: Button = Button.new()
	gpBtnInbox.text = I18n.gpTr("toolbox.btn_inbox")
	gpBtnInbox.pressed.connect(gpOpenInbox)
	gpV.add_child(gpBtnInbox)
	var gpBtnGate: Button = Button.new()
	gpBtnGate.text = I18n.gpTr("toolbox.btn_gate")
	gpBtnGate.pressed.connect(gpOpenGate)
	gpV.add_child(gpBtnGate)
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
	# W16l: comment / chain / flow changes re-apply the reviewer's sheet filter (the
	# submit / sign / return of a sheet moves the tab set).
	# W16l：意见 / 链 / 流程变更即重套校审者的图纸过滤（图纸的提交 / 签出 / 退回会移动
	# 标签集合）。
	GPReviewListeners.gpListen(_gpOnReviewChanged)
	tree_exited.connect(_gpOnExited)


# The listener hook (R7: a named method, not a lambda). / 监听钩子（R7：命名方法而非 lambda）。
func _gpOnReviewChanged() -> void:
	GPReviewSheetFilter.gpApply(gpHost)


# The unsubscribe hook. / 退订钩子。
func _gpOnExited() -> void:
	GPReviewListeners.gpUnlisten(_gpOnReviewChanged)


# Arm a red-pen tool in ONE click: attach the layer to the active canvas, enter edit mode
# (capability re-enforced inside), select the kind. / 一键上膛红笔工具：把标注层挂到活动
# 画布、进入编辑模式（内部复核能力位）、选中笔型。
func gpArmTool(gpKind: String) -> void:
	if gpHost == null:
		return
	var gpLayer: GPMarkLayer = GPMarkLayer.gpAttach(gpHost.gpActiveCanvas())
	if gpLayer == null:
		return
	gpLayer.gpSetEditMode(true)
	if not gpLayer.gpEditMode:
		return
	gpLayer.gpTool = gpKind
	gpHost.gpSetState("status.marks_armed", [I18n.gpTr("review.marks_tool_" + gpKind)])


func gpExitMarks() -> void:
	if gpHost == null:
		return
	var gpLayer: GPMarkLayer = GPMarkLayer.gpAttach(gpHost.gpActiveCanvas())
	if gpLayer != null:
		gpLayer.gpSetEditMode(false)


# Clear THIS sheet's marks as ONE batch op (undoable). The old code called a nonexistent
# GPMarkLayer.gpClearSheet (the crash of 2026-11-26 15:52) — the clear lives at the
# COORDINATOR level now, like every other mark mutation.
# 把**本图**标注作为一个批量 op 清除（可撤销）。旧代码调用了不存在的 GPMarkLayer.gpClearSheet
#（2026-11-26 15:52 的崩溃）—— 清除如今与其它标注变更一样住在**协调器**层。
func gpClearSheet() -> void:
	var gpSheet: GPSheet = _gpRequireSheet()
	if gpSheet == null:
		return
	var gpN: int = GPReviewCoordinator.gpClearSheetMarks(gpSheet.gpId)
	if gpN > 0:
		_gpMarkDirty()
		gpHost.gpSetState("status.marks_cleared", [gpN])
	gpRefresh()


func gpUndoMarks() -> void:
	if gpHost == null:
		return
	if GPReviewCoordinator.gpUndo():
		_gpMarkDirty()
		gpHost.gpSetState("status.marks_undone", [])


func gpRedoMarks() -> void:
	if gpHost == null:
		return
	if GPReviewCoordinator.gpRedo():
		_gpMarkDirty()
		gpHost.gpSetState("status.marks_redone", [])


func gpDeleteSelected() -> void:
	if gpHost == null:
		return
	var gpLayer: GPMarkLayer = GPMarkLayer.gpAttach(gpHost.gpActiveCanvas())
	if gpLayer == null:
		return
	if gpLayer.gpDeleteSelected():
		_gpMarkDirty()
		gpHost.gpSetState("status.marks_deleted", [])
	else:
		# The binding gate refused (2026-11-29 ruling: comment-bound ink leaves only via
		# the inbox's comment delete) — or the selection was empty. Say WHICH honestly.
		# 挂靠闸拒绝（2026-11-29 拍板：属于意见的墨水只能经收件箱删意见离开）—— 或选区
		# 为空。如实告知是哪一种。
		var gpBound: bool = false
		for gpRawId in gpLayer.gpSelectionIds():
			if GPReviewComment.gpCommentIdForMark(
					GPReviewCoordinator.gpCommentsAll(), str(gpRawId)) != "":
				gpBound = true
				break
		if gpBound:
			gpHost.gpSetState("review.err_bound", [])


# Raise a comment FROM the multi selection: the new comment binds every selected mark
# (1 comment : N marks). Empty / stale selection refuses honestly.
# 从**多选**选区生成意见：新意见绑定全部选中标注（1 意见 : N 标注）。空 / 失效选区如实拒绝。
func gpMakeComment() -> void:
	if gpHost == null:
		return
	var gpLayer: GPMarkLayer = GPMarkLayer.gpAttach(gpHost.gpActiveCanvas())
	if gpLayer == null:
		return
	var gpIds: Array = gpLayer.gpSelectionIds()
	if gpIds.is_empty():
		gpHost.gpSetState("review.err_no_sel", [])
		return
	GPCommentInbox.gpRaiseWindow(gpHost, gpIds, "")


# A TEXT mark converts to a comment in one click: the comment text is prefilled with the
# mark's text and the mark itself binds to the comment (the fast lane of the 2026-11-29
# scheme C). Requires EXACTLY one selected text mark.
# 文字标注一键**转为意见**：意见文字以标注文字预填，该标注自身挂靠到意见（2026-11-29
# 方案 C 的快车道）。须**恰好**选中一条文字标注。
func gpTextToComment() -> void:
	if gpHost == null:
		return
	var gpLayer: GPMarkLayer = GPMarkLayer.gpAttach(gpHost.gpActiveCanvas())
	if gpLayer == null:
		return
	var gpIds: Array = gpLayer.gpSelectionIds()
	if gpIds.size() != 1:
		gpHost.gpSetState("review.err_text_sel", [])
		return
	var gpMark: Dictionary = {}
	for gpRaw in GPReviewCoordinator.gpCommentsMarkups():
		var gpM: Dictionary = gpRaw as Dictionary
		if str(gpM.get("id", "")) == str(gpIds[0]):
			gpMark = gpM
			break
	if gpMark.is_empty() or str(gpMark.get("kind", "")) != GPReviewMark.GP_KIND_TEXT:
		gpHost.gpSetState("review.err_text_sel", [])
		return
	GPCommentInbox.gpRaiseWindow(gpHost, gpIds, str(gpMark.get("text", "")))


func _gpMarkDirty() -> void:
	if gpHost != null and gpHost.gpDocManager != null:
		gpHost.gpDocManager.gpMarkDirty()


# The active sheet or null (with an honest status). / 活动图纸或 null（附如实状态）。
func _gpRequireSheet() -> GPSheet:
	if gpHost == null or gpHost.gpCenter == null:
		return null
	var gpSheet: GPSheet = gpHost.gpCenter.gpActiveSheet()
	if gpSheet == null:
		gpHost.gpSetState("status.no_sheet", [])
	return gpSheet


# Notify the sheet's designer: allowed only when the sheet's comments are ALL closed
# (2026-11-26 ruling: 通知发生在意见完成之后). The record rides the archive
# (review.notifications), so the designer sees it on ANY machine after loading.
# 通知图纸设计人：仅当该图纸意见**全部闭环**后可点（2026-11-26 拍板：通知发生在意见完成
# 之后）。记录随存档走（review.notifications），设计人在**任何机器**载入后都能看到。
func gpNotifyDesigner() -> void:
	if gpHost == null or gpHost.gpCenter == null:
		return
	var gpSheet: GPSheet = gpHost.gpCenter.gpActiveSheet()
	if gpSheet == null:
		gpHost.gpSetState("status.no_sheet", [])
		return
	if gpSheet.gpOwner == "":
		gpHost.gpSetState("toolbox.err_no_owner", [])
		return
	var gpOpen: int = GPReviewComment.gpOpenCount(GPReviewCoordinator.gpCommentsAll(),
		gpSheet.gpId)
	if gpOpen > 0:
		gpHost.gpSetState("toolbox.err_open", [gpOpen])
		return
	GPReviewCoordinator.gpAddNotification({
		"to": gpSheet.gpOwner,
		"sheet_id": gpSheet.gpId,
		"at": Time.get_datetime_string_from_system(),
		"text": I18n.gpTr("toolbox.notify_text") % gpSheet.gpName,
		"read_at": "",
	} as Dictionary)
	if gpHost.gpDocManager != null:
		gpHost.gpDocManager.gpMarkDirty()
	GPAuditWriter.gpRecord(gpHost.gpCurrentUser, "review.notify", gpSheet.gpId,
		gpSheet.gpOwner)
	gpHost.gpSetState("status.review_notified_ok", [gpSheet.gpOwner])


func gpOpenInbox() -> void:
	gpHost.gpMenuCoord.gpOnMenu("review_inbox")


func gpOpenGate() -> void:
	gpHost.gpMenuCoord.gpOnMenu("review_gate")


func gpOpenChain() -> void:
	gpHost.gpMenuCoord.gpOnMenu("review_chain")


# Refresh the summary from the live review state. / 从实时校审状态刷新摘要。
func gpRefresh() -> void:
	# The tools' visibility IS the live session's answer (W16l fix).
	# 工具的可见性就是实时会话的答案（W16l 修复）。
	if _gpToolsBlock != null:
		_gpToolsBlock.visible = GPPermissions.gpCanAnnotate()
	if gpHost == null or gpHost.gpCenter == null:
		return
	var gpSheet: GPSheet = gpHost.gpCenter.gpActiveSheet()
	if gpSheet == null:
		_gpSheetLabel.text = I18n.gpTr("toolbox.no_sheet")
		_gpOwnerLabel.text = ""
		_gpSummary.text = ""
		if _gpNotifyBtn != null:
			_gpNotifyBtn.disabled = true
		return
	_gpSheetLabel.text = I18n.gpTr("toolbox.sheet_of") % gpSheet.gpName
	_gpOwnerLabel.text = (I18n.gpTr("toolbox.owner_none") if gpSheet.gpOwner == ""
		else I18n.gpTr("toolbox.owner_of") % gpSheet.gpOwner)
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
	# The notify button unlocks only when the sheet's loop is fully closed AND owned.
	# 通知按钮仅在该图纸闭环全清**且有归属人**时解锁。
	if _gpNotifyBtn != null:
		_gpNotifyBtn.disabled = gpOpen > 0 or gpSheet.gpOwner == ""
