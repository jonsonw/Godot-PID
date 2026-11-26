class_name GPCommentInbox
extends RefCounted
# Copyright © 2026 Jonson Wang
#
# The review COMMENT INBOX dialog (W15 B4 / ADR-49 D3): one ADR-48 window listing the
# ACTIVE sheet's comments with role-aware actions —
#   raise        = reviewer only;
#   reply        = the sheet's owner (or any designer on an unowned sheet); replies append,
#                  nobody ever edits anybody's words;
#   close/reopen = reviewer ONLY — the trust anchor: a designer can never certify their own
#                  loop shut (ADR-49 D3).
# 校审**意见收件箱**弹窗（W15 B4 / ADR-49 D3）：一个 ADR-48 窗口列出**当前**图纸的意见，
# 动作按角色执法 —— 提出 = 仅校审者；回复 = 图纸归属者（无主图上任一设计者）；回复只增
# 不改，任何人不改对方文字；关闭 / 重开 = **仅校审者** —— 流程信任锚点：设计者永远不能
# 自证闭环（ADR-49 D3）。
#
# The dialog is rebuilt per open; no state survives it beyond GPReviewCoordinator (R7: no
# lambda captures — member Callables / bind only).
# 弹窗按次重建；除 GPReviewCoordinator 外无状态存活（R7：不用 lambda 捕获 —— 成员
# Callable / bind only）。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量显式声明类型。

# Open the inbox for the active sheet. Opening the inbox IS the reading act: every
# notification addressed to the session user is marked read here (2026-11-26).
# 打开当前图纸的收件箱。打开收件箱**就是**阅读动作：发给会话用户的全部通知在此标为已读
#（2026-11-26）。
static func gpOpen(gpHost: GPShellHost) -> void:
	GPReviewCoordinator.gpMarkNotificationsRead(gpHost.gpCurrentUser)
	var gpWin: Window = Window.new()
	gpWin.title = I18n.gpTr("review.inbox_title")
	gpWin.unresizable = false
	gpWin.visible = false
	gpWin.min_size = Vector2i(620, 460)
	var gpRoot: Control = Control.new()
	gpRoot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gpRoot.custom_minimum_size = Vector2(600, 420)
	gpWin.add_child(gpRoot)
	var gpV: VBoxContainer = VBoxContainer.new()
	gpV.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gpRoot.add_child(gpV)
	var gpSheet: GPSheet = gpActiveOf(gpHost)
	var gpHead: Label = Label.new()
	gpHead.text = I18n.gpTr("review.inbox_of") % (gpSheet.gpName if gpSheet != null else "-")
	gpV.add_child(gpHead)
	# The comment list. / 意见列表。
	var gpList: ItemList = ItemList.new()
	gpList.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gpList.select_mode = ItemList.SELECT_SINGLE
	gpV.add_child(gpList)
	for gpC in gpCommentsOf(gpHost):
		gpList.add_item(gpRowText(gpC as Dictionary))
		gpList.set_item_metadata(gpList.item_count - 1, str((gpC as Dictionary).get("id", "")))
	# The raise row (reviewer only). / 提出意见行（仅校审者）。
	var gpRoles: Array[String] = GPPermissions.gpSessionRoles()
	if gpRoles.has("reviewer"):
		var gpRaiseRow: HBoxContainer = HBoxContainer.new()
		gpV.add_child(gpRaiseRow)
		var gpRaise: LineEdit = LineEdit.new()
		gpRaise.placeholder_text = I18n.gpTr("review.raise_hint")
		gpRaise.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		gpRaiseRow.add_child(gpRaise)
		var gpRaiseBtn: Button = Button.new()
		gpRaiseBtn.text = I18n.gpTr("review.raise_btn")
		gpRaiseBtn.pressed.connect(gpRaisePressed.bind(gpHost, gpRaise, gpWin))
		gpRaiseRow.add_child(gpRaiseBtn)
	# The reply row (the sheet owner / any designer on an unowned sheet).
	# 回复行（图纸归属者 / 无主图上任一设计者）。
	if gpRoles.has("designer") and gpSheet != null \
			and (gpSheet.gpOwner == "" or gpSheet.gpOwner == gpHost.gpCurrentUser):
		var gpReplyRow: HBoxContainer = HBoxContainer.new()
		gpV.add_child(gpReplyRow)
		var gpReply: LineEdit = LineEdit.new()
		gpReply.placeholder_text = I18n.gpTr("review.reply_hint")
		gpReply.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		gpReplyRow.add_child(gpReply)
		var gpReplyBtn: Button = Button.new()
		gpReplyBtn.text = I18n.gpTr("review.reply_btn")
		gpReplyBtn.pressed.connect(gpReplyPressed.bind(gpHost, gpReply, gpWin))
		gpReplyRow.add_child(gpReplyBtn)
	# The reviewer decision row: accept (close) / reject (reopen) on the SELECTED comment.
	# 校审者裁决行：对**选中**意见接受（关闭）/ 驳回（重开）。
	if gpRoles.has("reviewer"):
		var gpDecisionRow: HBoxContainer = HBoxContainer.new()
		gpV.add_child(gpDecisionRow)
		var gpCloseBtn: Button = Button.new()
		gpCloseBtn.text = I18n.gpTr("review.close_btn")
		gpCloseBtn.pressed.connect(gpDecisionPressed.bind(gpHost, gpWin, "close"))
		gpDecisionRow.add_child(gpCloseBtn)
		var gpReopenBtn: Button = Button.new()
		gpReopenBtn.text = I18n.gpTr("review.reopen_btn")
		gpReopenBtn.pressed.connect(gpDecisionPressed.bind(gpHost, gpWin, "reopen"))
		gpDecisionRow.add_child(gpReopenBtn)
	# The designer decision row (2026-11-26 v2 ruling): accept / reject (reason required) /
	# report-done on the SELECTED comment. Gated by the sheet-edit capability.
	# 设计者决定行（2026-11-26 v2 拍板）：对**选中**意见接受 / 拒绝（必须原因）/ 通知完成。
	# 由图纸编辑能力执法。
	if GPPermissions.gpCanEditProps():
		var gpDesRow: HBoxContainer = HBoxContainer.new()
		gpV.add_child(gpDesRow)
		var gpAccBtn: Button = Button.new()
		gpAccBtn.text = I18n.gpTr("review.accept_btn")
		gpAccBtn.pressed.connect(gpDesignerPressed.bind(gpHost, gpWin, "accept"))
		gpDesRow.add_child(gpAccBtn)
		var gpRejBtn: Button = Button.new()
		gpRejBtn.text = I18n.gpTr("review.reject_btn")
		gpRejBtn.pressed.connect(_gpRejectFromInbox.bind(gpHost, gpWin))
		gpDesRow.add_child(gpRejBtn)
		var gpDoneBtn: Button = Button.new()
		gpDoneBtn.text = I18n.gpTr("review.done_btn")
		gpDoneBtn.pressed.connect(gpDesignerPressed.bind(gpHost, gpWin, "done"))
		gpDesRow.add_child(gpDoneBtn)
	var gpCloseWin: Button = Button.new()
	gpCloseWin.text = I18n.gpTr("sl.close")
	gpCloseWin.pressed.connect(gpWin.queue_free)
	gpV.add_child(gpCloseWin)
	gpHost.add_child(gpWin)
	gpWin.popup_centered()


# Raise: a new open comment by the session reviewer. / 提出：会话校审者的一条新 open 意见。
static func gpRaisePressed(gpHost: GPShellHost, gpEdit: LineEdit, gpWin: Window) -> void:
	var gpSheet: GPSheet = gpActiveOf(gpHost)
	var gpText: String = gpEdit.text.strip_edges()
	if gpSheet == null or gpText == "":
		return
	var gpComments: Array = (GPReviewCoordinator.gpCommentsAll() as Array).duplicate(true)
	# Anchor the comment to the LAST red-pen stroke on this sheet (2026-11-26 user ruling:
	# clicking a comment in the design view must locate it — a comment raised after
	# circling points AT the circle; empty when the sheet has no marks).
	# 把意见锚定到本图纸**最后一笔**红笔（2026-11-26 用户拍板：设计视图点击意见必须能定位
	# —— 圈画后提出的意见指向那个圈；图纸无红笔时为空）。
	var gpAnchor: Array = GPReviewMark.gpLastStrokeCenter(
		GPReviewCoordinator.gpCommentsMarkups(), gpSheet.gpId)
	gpComments.append(GPReviewComment.gpNew(_gpNextCommentId(gpComments), gpSheet.gpId,
		gpHost.gpCurrentUser, gpText, Time.get_datetime_string_from_system(), "", gpAnchor))
	GPReviewCoordinator.gpSetComments(gpComments)
	if gpHost.gpDocManager != null:
		gpHost.gpDocManager.gpMarkDirty()
	GPAuditWriter.gpRecord(gpHost.gpCurrentUser, "review.raise", gpSheet.gpId, gpText)
	gpHost.gpSetState("status.review_raised", [])
	gpWin.queue_free()
	gpOpen(gpHost)


# Reply: append to the SELECTED comment; the model refuses illegal states as {}.
# 回复：追加到**选中**的意见；模型以 {} 拒绝非法状态。
static func gpReplyPressed(gpHost: GPShellHost, gpEdit: LineEdit, gpWin: Window) -> void:
	var gpText: String = gpEdit.text.strip_edges()
	if gpText == "":
		return
	var gpTarget: String = gpSelectedId(gpWin)
	if gpTarget == "":
		gpHost.gpSetState("review.err_select", [])
		return
	var gpComments: Array = (GPReviewCoordinator.gpCommentsAll() as Array).duplicate(true)
	var gpIdx: int = 0
	for gpRaw in gpComments:
		var gpC: Dictionary = gpRaw as Dictionary
		if str(gpC.get("id", "")) == gpTarget:
			var gpOut: Dictionary = GPReviewComment.gpReply(gpC, gpHost.gpCurrentUser,
				gpText, Time.get_datetime_string_from_system())
			if gpOut.is_empty():
				gpHost.gpSetState("review.err_state", [])
				return
			gpComments[gpIdx] = gpOut
			break
		gpIdx += 1
	GPReviewCoordinator.gpSetComments(gpComments)
	if gpHost.gpDocManager != null:
		gpHost.gpDocManager.gpMarkDirty()
	GPAuditWriter.gpRecord(gpHost.gpCurrentUser, "review.reply", gpTarget, gpText)
	gpHost.gpSetState("status.review_replied", [])
	gpWin.queue_free()
	gpOpen(gpHost)


# THE decision executor (shared by the inbox AND the design-view review panel): applies one
# designer action to one comment, appends the decision to the ledger, notifies the comment
# author (reject reason / done cue), audits and marks dirty. Returns true when applied.
# **决定执行器**（收件箱与设计视图校审面板共用）：对一条意见执行一个设计者动作，把决定追加
# 进台账，通知意见提出人（拒绝原因 / 完成提示），审计并标脏。执行成功返回 true。
static func gpApplyDecision(gpHost: GPShellHost, gpCommentId: String, gpAct: String,
		gpReason: String) -> bool:
	if gpCommentId == "":
		gpHost.gpSetState("review.err_select", [])
		return false
	var gpComments: Array = (GPReviewCoordinator.gpCommentsAll() as Array).duplicate(true)
	var gpIdx: int = 0
	for gpRaw in gpComments:
		var gpC: Dictionary = gpRaw as Dictionary
		if str(gpC.get("id", "")) != gpCommentId:
			gpIdx += 1
			continue
		var gpNow: String = Time.get_datetime_string_from_system()
		var gpOut: Dictionary = {}
		match gpAct:
			"accept":
				gpOut = GPReviewComment.gpAccept(gpC, gpHost.gpCurrentUser, gpNow)
			"done":
				gpOut = GPReviewComment.gpDone(gpC, gpHost.gpCurrentUser, gpNow)
			"reject":
				gpOut = GPReviewComment.gpReject(gpC, gpHost.gpCurrentUser, gpReason, gpNow)
		if gpOut.is_empty():
			gpHost.gpSetState("review.err_state", [])
			return false
		gpComments[gpIdx] = gpOut
		GPReviewCoordinator.gpSetComments(gpComments)
		if gpHost.gpDocManager != null:
			gpHost.gpDocManager.gpMarkDirty()
		GPAuditWriter.gpRecord(gpHost.gpCurrentUser, "review." + gpAct, gpCommentId,
			gpReason)
		# Hand-off notifications to the comment AUTHOR (cross-machine via the archive).
		# 面向意见**提出人**的交接通知（随存档跨机可见）。
		if gpAct == "reject" or gpAct == "done":
			GPReviewCoordinator.gpAddNotification({
				"to": str(gpC.get("author", "")),
				"sheet_id": str(gpC.get("sheet_id", "")),
				"at": gpNow,
				"text": (I18n.gpTr("review.notify_rejected") % gpReason) if gpAct == "reject"
					else I18n.gpTr("review.notify_done"),
				"read_at": "",
			} as Dictionary)
		gpHost.gpSetState("status.review_decided", [gpAct])
		return true
	gpHost.gpSetState("review.err_select", [])
	return false


# The inbox's reject entry: resolve the selection, then the shared reason window.
# 收件箱的拒绝入口：先解析选中项，再进共用原因小窗。
static func _gpRejectFromInbox(gpHost: GPShellHost, gpWin: Window) -> void:
	if not GPPermissions.gpCanEditProps():
		gpHost.gpSetState("review.err_role", [])
		return
	gpRejectWindow(gpHost, gpSelectedId(gpWin), gpRejectDoneInbox.bind(gpHost, gpWin))


# The designer decision buttons (accept / done). / 设计者决定按钮（接受 / 完成通知）。
static func gpDesignerPressed(gpHost: GPShellHost, gpWin: Window, gpAct: String) -> void:
	if not GPPermissions.gpCanEditProps():
		gpHost.gpSetState("review.err_role", [])
		return
	if gpApplyDecision(gpHost, gpSelectedId(gpWin), gpAct, ""):
		gpWin.queue_free()
		gpOpen(gpHost)


# Reject REQUIRES a reason (2026-11-26 ruling): a small ADR-48 window collects it, then
# hands off to the shared executor. gpOnDone runs AFTER a successful apply (bound method
# Callables only — R7), so the inbox reopens while the review panel just refreshes itself.
# 拒绝**必须原因**（2026-11-26 拍板）：一个 ADR-48 小窗收集原因，随后交给共用执行器。
# gpOnDone 在成功执行后调用（只用绑定了参数的成员 Callable —— R7），收件箱据此重开，
# 校审面板据此就地刷新。
static func gpRejectWindow(gpHost: GPShellHost, gpTarget: String, gpOnDone: Callable) -> void:
	if not GPPermissions.gpCanEditProps():
		gpHost.gpSetState("review.err_role", [])
		return
	if gpTarget == "":
		gpHost.gpSetState("review.err_select", [])
		return
	var gpRWin: Window = Window.new()
	gpRWin.title = I18n.gpTr("review.reject_win_title")
	gpRWin.unresizable = false
	gpRWin.visible = false
	gpRWin.min_size = Vector2i(380, 120)
	var gpV: VBoxContainer = VBoxContainer.new()
	gpV.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gpRWin.add_child(gpV)
	var gpEdit: LineEdit = LineEdit.new()
	gpEdit.placeholder_text = I18n.gpTr("review.reject_reason_hint")
	gpV.add_child(gpEdit)
	var gpBtn: Button = Button.new()
	gpBtn.text = I18n.gpTr("review.reject_btn")
	gpBtn.pressed.connect(_gpRejectConfirmed.bind(gpHost, gpRWin, gpEdit, gpTarget, gpOnDone))
	gpV.add_child(gpBtn)
	gpHost.add_child(gpRWin)
	gpRWin.popup_centered()
	gpEdit.grab_focus()


# The inbox's done-hook: close + reopen (the list rebuild IS the refresh).
# 收件箱的收尾钩子：关闭并重开（列表重建即刷新）。
static func gpRejectDoneInbox(gpHost: GPShellHost, gpWin: Window) -> void:
	gpWin.queue_free()
	gpOpen(gpHost)


static func _gpRejectConfirmed(gpHost: GPShellHost, gpRWin: Window, gpEdit: LineEdit,
		gpTarget: String, gpOnDone: Callable) -> void:
	if gpApplyDecision(gpHost, gpTarget, "reject", gpEdit.text.strip_edges()):
		gpRWin.queue_free()
		gpOnDone.call()


# Close / reopen the SELECTED comment — reviewer only (enforced by the row's existence,
# re-checked here for honesty). / 关闭 / 重开**选中**意见 —— 仅校审者（行的存在即执法，
# 此处复核以诚实）。
static func gpDecisionPressed(gpHost: GPShellHost, gpWin: Window, gpAct: String) -> void:
	if not GPPermissions.gpSessionRoles().has("reviewer"):
		gpHost.gpSetState("review.err_role", [])
		return
	var gpTarget: String = gpSelectedId(gpWin)
	if gpTarget == "":
		gpHost.gpSetState("review.err_select", [])
		return
	var gpComments: Array = (GPReviewCoordinator.gpCommentsAll() as Array).duplicate(true)
	var gpIdx: int = 0
	for gpRaw in gpComments:
		var gpC: Dictionary = gpRaw as Dictionary
		if str(gpC.get("id", "")) == gpTarget:
			var gpOut: Dictionary = (GPReviewComment.gpClose(gpC,
				Time.get_datetime_string_from_system()) if gpAct == "close"
				else GPReviewComment.gpReopen(gpC, Time.get_datetime_string_from_system()))
			if gpOut.is_empty():
				gpHost.gpSetState("review.err_state", [])
				return
			gpComments[gpIdx] = gpOut
			break
		gpIdx += 1
	GPReviewCoordinator.gpSetComments(gpComments)
	if gpHost.gpDocManager != null:
		gpHost.gpDocManager.gpMarkDirty()
	GPAuditWriter.gpRecord(gpHost.gpCurrentUser, "review." + gpAct, gpTarget, "")
	gpHost.gpSetState("status.review_decided", [gpAct])
	gpWin.queue_free()
	gpOpen(gpHost)


# The id of the selected comment row ("" when none). / 选中意见行的 id（无则 ""）。
static func gpSelectedId(gpWin: Window) -> String:
	var gpList: ItemList = gpWin.find_children("*", "ItemList", true, false)[0] as ItemList \
		if gpWin.find_children("*", "ItemList", true, false).size() > 0 else null
	if gpList == null or gpList.get_selected_items().size() == 0:
		return ""
	return str(gpList.get_item_metadata(gpList.get_selected_items()[0]))


# One list row: [state] author: text (n replies). / 一行：[状态] 作者：文本（n 条回复）。
static func gpRowText(gpC: Dictionary) -> String:
	var gpStateKey: String = "review.state_open"
	match str(gpC.get("state", "")):
		GPReviewComment.GP_STATE_REPLIED:
			gpStateKey = "review.state_replied"
		GPReviewComment.GP_STATE_ACCEPTED:
			gpStateKey = "review.state_accepted"
		GPReviewComment.GP_STATE_DONE:
			gpStateKey = "review.state_done"
		GPReviewComment.GP_STATE_CLOSED:
			gpStateKey = "review.state_closed"
		GPReviewComment.GP_STATE_REJECTED:
			gpStateKey = "review.state_rejected"
	return "[%s] %s: %s (%d)" % [I18n.gpTr(gpStateKey), str(gpC.get("author", "")),
		str(gpC.get("text", "")), (gpC.get("replies", []) as Array).size()]


# A collision-free comment id (timestamp + count). / 无碰撞的意见 id（时间戳 + 计数）。
static func _gpNextCommentId(gpComments: Array) -> String:
	return "c%d-%d" % [Time.get_ticks_usec(), gpComments.size()]


static func gpCommentsOf(gpHost: GPShellHost) -> Array:
	var gpSheet: GPSheet = gpActiveOf(gpHost)
	if gpSheet == null:
		return [] as Array
	var gpOut: Array = []
	for gpRaw in GPReviewCoordinator.gpCommentsAll():
		var gpC: Dictionary = gpRaw as Dictionary
		if str(gpC.get("sheet_id", "")) == gpSheet.gpId:
			gpOut.append(gpC)
	return gpOut


static func gpActiveOf(gpHost: GPShellHost) -> GPSheet:
	if gpHost == null or gpHost.gpCenter == null:
		return null
	return gpHost.gpCenter.gpActiveSheet()
