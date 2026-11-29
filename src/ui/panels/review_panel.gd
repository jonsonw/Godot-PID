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
# refresh rides gpActiveChanged + each gpApply. Comment mutations do NOT push-refresh this
# list (v1 boundary: switch sheet / re-enter to refresh).
# 接线：由 GPReviewToolbox.gpApply 惰性装配（会话唯一咽喉）；刷新挂在 gpActiveChanged 与
# 每次 gpApply。意见变更**不**推送刷新本列表（v1 边界：切换图纸 / 重新进入会话后刷新）。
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

# sheet_id -> display name, rebuilt on each refresh. / sheet_id → 显示名，每次刷新重建。
var _gpSheetNames: Dictionary = {}


func _ready() -> void:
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


# Rebuild the list: one row per comment across ALL sheets, order = sheets then raise order.
# 重建列表：全部图纸每条意见一行，顺序＝图纸序再提出序。
func gpRefresh() -> void:
	if gpHost == null or gpHost.gpCenter == null:
		return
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
