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

# The comment rows. / 意见行列表。
var _gpList: ItemList = null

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
	for gpRaw in GPReviewCoordinator.gpCommentsAll():
		var gpC: Dictionary = gpRaw as Dictionary
		var gpSheetName: String = str(_gpSheetNames.get(str(gpC.get("sheet_id", "")),
			str(gpC.get("sheet_id", ""))))
		_gpList.add_item(I18n.gpTr("rpanel.row") % [
			gpSheetName, str(gpC.get("author", "")), _gpStateText(gpC),
			str(gpC.get("text", ""))])
		var gpMeta: Dictionary = {
			"sheet_id": str(gpC.get("sheet_id", "")),
			"anchor": gpC.get("anchor", []) as Array,
		}
		_gpList.set_item_metadata(_gpList.item_count - 1, gpMeta)


func _gpStateText(gpC: Dictionary) -> String:
	match str(gpC.get("state", "")):
		GPReviewComment.GP_STATE_REPLIED:
			return I18n.gpTr("review.state_replied")
		GPReviewComment.GP_STATE_CLOSED:
			return I18n.gpTr("review.state_closed")
	return I18n.gpTr("review.state_open")


# THE locate (DRC-mechanism twin): switch sheet, then focus the anchored world position.
# **定位**（DRC 机制孪生）：先切图纸，再聚焦锚点世界坐标。
func gpOnRowSelected(gpIndex: int) -> void:
	if gpHost == null or gpHost.gpCenter == null:
		return
	var gpMeta: Dictionary = _gpList.get_item_metadata(gpIndex) as Dictionary
	var gpSheetId: String = str(gpMeta.get("sheet_id", ""))
	if gpSheetId == "" or not gpHost.gpCenter.gpActivateSheet(gpSheetId):
		return
	var gpAnchor: Array = gpMeta.get("anchor", []) as Array
	if gpAnchor.size() == 2:
		var gpCanvas: GPCanvas2D = gpHost.gpActiveCanvas()
		if gpCanvas != null:
			gpCanvas.gpFocusWorld(Vector2(float(gpAnchor[0]), float(gpAnchor[1])))
