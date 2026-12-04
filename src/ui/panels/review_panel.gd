class_name GPReviewPanel
extends VBoxContainer
# Copyright © 2026 Jonson Wang
#
# The DESIGN-VIEW comment list dock (2026-11-26 user ruling): a right-dock tab that lists
# the review comments of ALL sheets and LOCATES on click — the review twin of the DRC
# list. Click = switch to the comment's sheet (gpActivateSheet, the DRC mechanism) and,
# when the comment carries an anchor (captured from the last red-pen stroke at raise
# time), focus the camera on that world position (gpFocusWorld). Who reviewed it is on
# every row (author / state / date).
# **设计视图**的意见列表 dock（2026-11-26 用户拍板）：右栏一个标签页，列出**全部图纸**的
# 校审意见并在点击时**定位** —— DRC 列表的校审孪生体。点击＝切到该意见所在图纸
#（gpActivateSheet，与 DRC 同一机制），且当意见带锚点（提出时从最后一笔红笔捕获）时相机
# 聚焦到该世界坐标（gpFocusWorld）。每行都带「谁校审的」（作者 / 状态 / 日期）。
#
# Wiring / 接线: assembled lazily by GPReviewToolbox.gpApply (the single session funnel);
# refresh rides gpActiveChanged + each gpApply + a LIVE subscription to comment changes
# (2026-11-29 ruling: the inbox's actions update this list in place, no sheet switch).
# 接线：由 GPReviewToolbox.gpApply 惰性装配（会话唯一咽喉）；刷新挂 gpActiveChanged、
# 每次 gpApply，并**实时订阅**意见变更（2026-11-29 拍板：收件箱动作就地更新本列表，
# 无需切图纸）。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# The host shell contract. / 外壳契约。
var gpHost: GPShellHost = null

# The comment rows + the red-pen mark rows. / 意见行列表 + 红笔标注行列表。
var _gpList: ItemList = null
var _gpMarkList: ItemList = null

# The designer decision row buttons. / 设计者决定行按钮。
var _gpAccBtn: Button = null
var _gpRejBtn: Button = null
var _gpDoneBtn: Button = null
# The row CONTAINERS (W16k: visibility follows the active sheet's pending comments).
# 行**容器**（W16k：可见性跟随活动图纸的待处理意见）。
var _gpDesRow: HBoxContainer = null
var _gpRevRow: HBoxContainer = null
# The reviewer decision row buttons. / 校审者决定行按钮。
var _gpCloseBtn: Button = null
var _gpReopenBtn: Button = null
var _gpDelBtn: Button = null

# sheet_id -> display name, rebuilt on each refresh. / sheet_id → 显示名，每次刷新重建。
var _gpSheetNames: Dictionary = {}


func _ready() -> void:
	# W16 (ADR-50): the per-sheet workflow strip rides at the TOP of this panel — the
	# designer's one "submit to next step" button and the reviewer's decision row.
	# W16（ADR-50）：逐图纸流程条挂在本面板**顶部** —— 设计者的唯一「提交下一级」按钮
	# 与校审者的决定行。
	var gpFlow: GPFlowBox = GPFlowBox.new()
	gpFlow.gpHost = gpHost
	add_child(gpFlow)
	var gpHead: Label = Label.new()
	gpHead.text = I18n.gpTr("rpanel.title")
	add_child(gpHead)
	_gpList = ItemList.new()
	_gpList.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_gpList.select_mode = ItemList.SELECT_SINGLE
	_gpList.item_selected.connect(gpOnRowSelected)
	add_child(_gpList)
	# The DESIGNER decision row (2026-11-26 v2 ruling): accept / reject / report-done on
	# the selected comment — the same shared executor the inbox uses.
	# **设计者**决定行（2026-11-26 v2 拍板）：对选中意见接受 / 拒绝 / 通知完成 —— 与收件箱
	# 共用同一执行器。
	if GPPermissions.gpCanEditProps():
		var gpDesRow: HBoxContainer = HBoxContainer.new()
		add_child(gpDesRow)
		_gpDesRow = gpDesRow
		# W16k: the row appears only when the active sheet HAS pending comments — the
		# no-comments design view shows just the workflow strip's submit button.
		# W16k：本行只在活动图纸**有**待处理意见时出现 —— 无意见的设计视图只剩流程条的
		# 提交按钮。
		gpDesRow.visible = false
		_gpAccBtn = Button.new()
		_gpAccBtn.text = I18n.gpTr("review.accept_btn")
		_gpAccBtn.pressed.connect(gpDesignerPressed.bind("accept"))
		gpDesRow.add_child(_gpAccBtn)
		_gpRejBtn = Button.new()
		_gpRejBtn.text = I18n.gpTr("review.reject_btn")
		_gpRejBtn.pressed.connect(gpRejectPressed)
		gpDesRow.add_child(_gpRejBtn)
		_gpDoneBtn = Button.new()
		_gpDoneBtn.text = I18n.gpTr("review.done_btn")
		_gpDoneBtn.pressed.connect(gpDesignerPressed.bind("done"))
		gpDesRow.add_child(_gpDoneBtn)
	# The REVIEWER decision row (2026-11-29 ruling: close the loop / reopen / withdraw
	# directly here — no inbox detour). Same shared core laws as the inbox.
	# **校审者**决定行（2026-11-29 拍板：关闭闭环 / 重开 / 撤回就在此处 —— 不必绕收件箱）。
	# 与收件箱共用同一套 core 法则。
	if GPPermissions.gpSessionRoles().has("reviewer"):
		var gpRevRow: HBoxContainer = HBoxContainer.new()
		add_child(gpRevRow)
		_gpRevRow = gpRevRow
		# Same context law as the designer row (W16k). / 与设计者行同一上下文法则（W16k）。
		gpRevRow.visible = false
		_gpCloseBtn = Button.new()
		_gpCloseBtn.text = I18n.gpTr("review.close_btn")
		_gpCloseBtn.pressed.connect(gpReviewerPressed.bind("close"))
		gpRevRow.add_child(_gpCloseBtn)
		_gpReopenBtn = Button.new()
		_gpReopenBtn.text = I18n.gpTr("review.reopen_btn")
		_gpReopenBtn.pressed.connect(gpReviewerPressed.bind("reopen"))
		gpRevRow.add_child(_gpReopenBtn)
		_gpDelBtn = Button.new()
		_gpDelBtn.text = I18n.gpTr("review.del_btn")
		_gpDelBtn.pressed.connect(gpWithdrawPressed)
		gpRevRow.add_child(_gpDelBtn)
	# The RED-PEN MARK list (2026-11-26 user feedback: the designer could not see the
	# reviewer's on-canvas annotations listed anywhere — a text MARK is not a COMMENT, so
	# the list must show both). Clicking locates exactly like a comment.
	# **红笔标注**列表（2026-11-26 用户反馈：设计者在任何列表里都看不到校审者画在画布上的
	# 标注 —— 文字**标注**不是文字**意见**，所以两者都要列出）。点击定位与意见一致。
	var gpMarkHead: Label = Label.new()
	gpMarkHead.text = I18n.gpTr("rpanel.marks_title")
	add_child(gpMarkHead)
	_gpMarkList = ItemList.new()
	_gpMarkList.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_gpMarkList.select_mode = ItemList.SELECT_SINGLE
	_gpMarkList.item_selected.connect(gpOnMarkSelected)
	add_child(_gpMarkList)
	var gpHint: Label = Label.new()
	gpHint.text = I18n.gpTr("rpanel.hint")
	gpHint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(gpHint)
	if gpHost != null and gpHost.gpCenter != null:
		if not gpHost.gpCenter.gpActiveChanged.is_connected(gpRefresh):
			gpHost.gpCenter.gpActiveChanged.connect(gpRefresh)
	# LIVE comment-change subscription (2026-11-29): the coordinator pushes every
	# mutation here; the callable dies with this node, pruned at emit time.
	# **实时**意见变更订阅（2026-11-29）：协调器推送一切变更；Callable 随本节点消亡，
	# 发射时失效即剔除。
	GPReviewListeners.gpListen(gpRefresh)
	tree_exited.connect(_gpOnExited)


# Rebuild the list: one row per comment across ALL sheets, order = sheets then raise order.
# 重建列表：全部图纸每条意见一行，顺序＝图纸序再提出序。
func gpRefresh() -> void:
	if gpHost == null or gpHost.gpCenter == null:
		return
	# W16j: keep the SELECTION across rebuilds. Any activation of a sheet (including the
	# panel's own row-click locate) emits gpActiveChanged, which lands HERE and used to
	# wipe the selection the user had just made — every decision button then refused with
	# err_select and looked dead. Remember the id, rebuild, re-select.
	# W16j：重建**保持选中**。任何图纸激活（包括本面板自己的点行定位）都会发射
	# gpActiveChanged，落在本函数把用户刚建立的选中清掉 —— 此后每个决定按钮都以
	# err_select 拒绝，看起来像坏了。记住 id、重建、复选。
	var gpKeepId: String = _gpSelectedCommentId()
	_gpSheetNames = {}
	for gpSheet in gpHost.gpCenter.gpToSheets():
		var gpS: GPSheet = gpSheet as GPSheet
		if gpS != null:
			_gpSheetNames[gpS.gpId] = gpS.gpName
	_gpList.clear()
	# The REVIEW LAYER rule (2026-11-26): a loop-closed sheet's comments hide by default;
	# the layer toggle forces them visible (temporary look).
	# **校审图层**规则（2026-11-26）：闭环图纸的意见默认隐藏；图层开关可临时强制显示。
	var gpLayerOn: bool = GPReviewCoordinator.gpReviewLayerOn
	var gpBind: Dictionary = GPReviewCoordinator.gpBindingMap()
	for gpRaw in GPReviewCoordinator.gpCommentsAll():
		var gpC: Dictionary = gpRaw as Dictionary
		var gpSid: String = str(gpC.get("sheet_id", ""))
		if not gpLayerOn and GPReviewCoordinator.gpSheetLoopClosed(gpSid):
			continue
		var gpSheetName: String = str(_gpSheetNames.get(gpSid, gpSid))
		var gpRow: String = I18n.gpTr("rpanel.row") % [
			gpSheetName, str(gpC.get("author", "")), _gpStateText(gpC),
			str(gpC.get("text", ""))]
		# The balloon number prefixes; the bound-mark count suffixes (2026-11-29 binding).
		# 气泡号前置；挂靠标注数后缀（2026-11-29 挂靠）。
		var gpNo: String = GPReviewComment.gpNoLabel(int(gpC.get("no", 0)))
		if gpNo != "":
			gpRow = "%s %s" % [gpNo, gpRow]
		var gpBound: int = (gpC.get("mark_ids", []) as Array).size()
		if gpBound > 0:
			gpRow += I18n.gpTr("rpanel.bound") % gpBound
		_gpList.add_item(gpRow)
		var gpMeta: Dictionary = {
			"id": str(gpC.get("id", "")),
			"sheet_id": gpSid,
			"anchor": gpC.get("anchor", []) as Array,
		}
		_gpList.set_item_metadata(_gpList.item_count - 1, gpMeta)
	# W16j: restore the selection the rebuild was about to wipe (select() does NOT emit
	# item_selected — no locate loop).
	# W16j：恢复即将被重建抹掉的选中（select() **不**发射 item_selected —— 无定位循环）。
	_gpReselect(gpKeepId)
	_gpMarkList.clear()
	for gpRaw in GPReviewCoordinator.gpCommentsMarkups():
		var gpM: Dictionary = gpRaw as Dictionary
		var gpSheetName2: String = str(_gpSheetNames.get(str(gpM.get("sheet_id", "")),
			str(gpM.get("sheet_id", ""))))
		var gpRow2: String = I18n.gpTr("rpanel.mark_row") % [
			gpSheetName2, str(gpM.get("author", "")), _gpMarkKindText(gpM),
			str(gpM.get("text", ""))]
		# A bound mark names its comment (the mark->comment answer at a glance).
		# 已挂靠标注**报出**所属意见（一眼回答「这笔属于哪条意见」）。
		var gpMid: String = str(gpM.get("id", ""))
		if gpBind.has(gpMid):
			var gpNo2: int = int((gpBind[gpMid] as Dictionary).get("no", 0))
			var gpLabel: String = GPReviewComment.gpNoLabel(gpNo2)
			if gpLabel != "":
				gpRow2 += " [%s]" % gpLabel
		_gpMarkList.add_item(gpRow2)
		var gpMeta2: Dictionary = {
			"sheet_id": str(gpM.get("sheet_id", "")),
			"anchor": GPReviewMark.gpStrokeCenter(gpM),
		}
		_gpMarkList.set_item_metadata(_gpMarkList.item_count - 1, gpMeta2)
	# W16k: the decision rows exist only when the ACTIVE sheet has PENDING comments —
	# the no-comments design view shows just the workflow strip's submit button (the
	# user's ruling: one button before comments, the decision rows after).
	# Design pending = open / replied / accepted (accept / reject / fix-done are legal
	# there); reviewer pending = open / replied / done / rejected (W16m: a rejected
	# comment WAITS for the reviewer's close = accepting the rejection).
	# W16k：决定行只在活动图纸有**待处理**意见时存在 —— 无意见的设计视图只剩流程条的
	# 提交按钮（用户拍板：意见前一个按钮，意见后决定行）。设计者待处理 = open / replied /
	# accepted；校审者待处理 = open / replied / done / rejected（W16m：rejected 在**等待**
	# 校审者关闭 = 接受该拒绝）。
	var gpActive: GPSheet = gpHost.gpCenter.gpActiveSheet()
	var gpActiveId: String = "" if gpActive == null else gpActive.gpId
	var gpDesPending: bool = false
	var gpRevPending: bool = false
	if gpActiveId != "":
		for gpRawC in GPReviewCoordinator.gpCommentsAll():
			var gpC: Dictionary = gpRawC as Dictionary
			if str(gpC.get("sheet_id", "")) != gpActiveId:
				continue
			var gpSt: String = str(gpC.get("state", ""))
			if gpSt == GPReviewComment.GP_STATE_OPEN \
					or gpSt == GPReviewComment.GP_STATE_REPLIED \
					or gpSt == GPReviewComment.GP_STATE_ACCEPTED:
				gpDesPending = true
			if gpSt == GPReviewComment.GP_STATE_OPEN \
					or gpSt == GPReviewComment.GP_STATE_REPLIED \
					or gpSt == GPReviewComment.GP_STATE_DONE \
					or gpSt == GPReviewComment.GP_STATE_REJECTED:
				gpRevPending = true
	if _gpDesRow != null:
		_gpDesRow.visible = gpDesPending
	if _gpRevRow != null:
		_gpRevRow.visible = gpRevPending


func _gpStateText(gpC: Dictionary) -> String:
	match str(gpC.get("state", "")):
		GPReviewComment.GP_STATE_REPLIED:
			return I18n.gpTr("review.state_replied")
		GPReviewComment.GP_STATE_ACCEPTED:
			return I18n.gpTr("review.state_accepted")
		GPReviewComment.GP_STATE_DONE:
			return I18n.gpTr("review.state_done")
		GPReviewComment.GP_STATE_CLOSED:
			return I18n.gpTr("review.state_closed")
		GPReviewComment.GP_STATE_REJECTED:
			return I18n.gpTr("review.state_rejected")
	return I18n.gpTr("review.state_open")


func _gpMarkKindText(gpM: Dictionary) -> String:
	match str(gpM.get("kind", "")):
		GPReviewMark.GP_KIND_LINE:
			return I18n.gpTr("review.marks_tool_line")
		GPReviewMark.GP_KIND_ARROW:
			return I18n.gpTr("review.marks_tool_arrow")
		GPReviewMark.GP_KIND_TEXT:
			return I18n.gpTr("review.marks_tool_text")
	return I18n.gpTr("review.marks_tool_freehand")


# The designer decision buttons — the shared executor, then a local refresh.
# 设计者决定按钮 —— 共用执行器，随后本面板就地刷新。
func gpDesignerPressed(gpAct: String) -> void:
	var gpId: String = _gpSelectedCommentId()
	if GPCommentInbox.gpApplyDecision(gpHost, gpId, gpAct, ""):
		gpRefresh()


# Reject REQUIRES a reason: the shared ADR-48 reason window; a success refreshes the panel.
# 拒绝**必须原因**：共用 ADR-48 原因小窗；成功后本面板就地刷新。
func gpRejectPressed() -> void:
	GPCommentInbox.gpRejectWindow(gpHost, _gpSelectedCommentId(), gpRefresh)


# The REVIEWER decision buttons (2026-11-29 ruling: close / reopen right here — the same
# core laws as the inbox; the live subscription refreshes the list).
# **校审者**决定按钮（2026-11-29 拍板：关闭 / 重开就在此处 —— 与收件箱同一套 core 法则；
# 实时订阅自动刷新列表）。
func gpReviewerPressed(gpAct: String) -> void:
	var gpId: String = _gpSelectedCommentId()
	if gpId == "":
		if gpHost != null:
			gpHost.gpSetState("review.err_select", [])
		return
	var gpComments: Array = (GPReviewCoordinator.gpCommentsAll() as Array).duplicate(true)
	for gpI in range(gpComments.size()):
		var gpC: Dictionary = gpComments[gpI] as Dictionary
		if str(gpC.get("id", "")) != gpId:
			continue
		var gpNow: String = Time.get_datetime_string_from_system()
		var gpOut: Dictionary = (GPReviewComment.gpClose(gpC, gpNow) if gpAct == "close"
			else GPReviewComment.gpReopen(gpC, gpNow))
		if gpOut.is_empty():
			if gpHost != null:
				gpHost.gpSetState("review.err_state", [])
			return
		gpComments[gpI] = gpOut
		GPReviewCoordinator.gpSetComments(gpComments)
		if gpHost != null and gpHost.gpDocManager != null:
			gpHost.gpDocManager.gpMarkDirty()
		GPAuditWriter.gpRecord(gpHost.gpCurrentUser, "review." + gpAct, gpId, "")
		if gpHost != null:
			gpHost.gpSetState("status.review_decided", [gpAct])
		return
	if gpHost != null:
		gpHost.gpSetState("review.err_select", [])


# Withdraw the SELECTED OWN comment (2026-11-29: open / replied ONLY — past that the
# comment is frozen); the bound ink goes with it via the forced mark delete.
# 撤回**选中**的本人意见（2026-11-29：仅 open / replied —— 之后意见冻结）；挂靠墨水经
# 强制标注删除一并移除。
func gpWithdrawPressed() -> void:
	var gpId: String = _gpSelectedCommentId()
	var gpOut: Dictionary = GPReviewComment.gpWithdraw(
		GPReviewCoordinator.gpCommentsAll(), gpId, gpHost.gpCurrentUser)
	if gpOut.is_empty():
		gpHost.gpSetState("review.err_del_author", [])
		return
	GPReviewCoordinator.gpSetComments(gpOut.get("comments", []) as Array)
	GPReviewCoordinator.gpDeleteMarksByIds(gpOut.get("mark_ids", []) as Array, true)
	if gpHost.gpDocManager != null:
		gpHost.gpDocManager.gpMarkDirty()
	GPAuditWriter.gpRecord(gpHost.gpCurrentUser, "review.delete_comment", gpId, "")
	gpHost.gpSetState("status.review_deleted", [])


# The unsubscribe hook (R7: a named method, not a lambda). / 退订钩子（R7：命名方法而非 lambda）。
func _gpOnExited() -> void:
	GPReviewListeners.gpUnlisten(gpRefresh)


func _gpSelectedCommentId() -> String:
	if _gpList == null or _gpList.get_selected_items().is_empty():
		return ""
	# The metadata IS a dict carrying the comment id (the old str() of the whole dict
	# could never match — fixed 2026-11-29).
	# 元数据**就是**携带意见 id 的字典（旧代码对整个字典 str() 永远匹配不上 —— 2026-11-29
	# 修复）。
	var gpMeta: Dictionary = _gpList.get_item_metadata(
		_gpList.get_selected_items()[0]) as Dictionary
	return str(gpMeta.get("id", ""))


# W16j: re-select the row carrying this comment id after a rebuild (no-op when the row
# is gone — filtered out by the closed-loop rule or deleted).
# W16j：重建后复选携带该意见 id 的行（行已消失——被闭环规则过滤或删除——则无操作）。
func _gpReselect(gpCommentId: String) -> void:
	if gpCommentId == "" or _gpList == null:
		return
	for gpI in range(_gpList.item_count):
		var gpMeta: Dictionary = _gpList.get_item_metadata(gpI) as Dictionary
		if gpMeta != null and str(gpMeta.get("id", "")) == gpCommentId:
			_gpList.select(gpI)
			return


# THE locate (DRC-mechanism twin): switch sheet, focus the anchored world position, and
# FLASH the comment's bound marks on the canvas (2026-11-29 binding ruling).
# **定位**（DRC 机制孪生）：切图纸、聚焦锚点世界坐标，并让画布**闪烁**该意见的挂靠标注
#（2026-11-29 挂靠拍板）。
func gpOnRowSelected(gpIndex: int) -> void:
	if gpHost == null or gpHost.gpCenter == null:
		return
	var gpMeta: Dictionary = _gpList.get_item_metadata(gpIndex) as Dictionary
	var gpSheetId: String = str(gpMeta.get("sheet_id", ""))
	if gpSheetId == "" or not gpHost.gpCenter.gpActivateSheet(gpSheetId):
		return
	GPReviewCoordinator.gpHighlightComment(str(gpMeta.get("id", "")))
	var gpAnchor: Array = gpMeta.get("anchor", []) as Array
	if gpAnchor.size() == 2:
		var gpCanvas: GPCanvas2D = gpHost.gpActiveCanvas()
		if gpCanvas != null:
			gpCanvas.gpFocusWorld(Vector2(float(gpAnchor[0]), float(gpAnchor[1])))


# Locate a red-pen mark: same switch-sheet + focus mechanism, anchored at the stroke's
# bounding-box center. / 定位一条红笔标注：同一套切图纸 + 聚焦机制，锚点取笔迹包围盒中心。
func gpOnMarkSelected(gpIndex: int) -> void:
	if gpHost == null or gpHost.gpCenter == null:
		return
	var gpMeta: Dictionary = _gpMarkList.get_item_metadata(gpIndex) as Dictionary
	var gpSheetId: String = str(gpMeta.get("sheet_id", ""))
	if gpSheetId == "" or not gpHost.gpCenter.gpActivateSheet(gpSheetId):
		return
	var gpAnchor: Array = gpMeta.get("anchor", []) as Array
	if gpAnchor.size() == 2:
		var gpCanvas: GPCanvas2D = gpHost.gpActiveCanvas()
		if gpCanvas != null:
			gpCanvas.gpFocusWorld(Vector2(float(gpAnchor[0]), float(gpAnchor[1])))
