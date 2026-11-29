class_name GPMarkTextEd
extends RefCounted
# Copyright © 2026 Jonson Wang
#
# The IN-PLACE text editor for red-pen TEXT marks (2026-11-26 ruling: double-click edits
# IN PLACE via a LineEdit overlay — NO popup window). Extracted from GPMarkLayer (2026-11-29)
# so the layer stays inside its ADR-47 line budget. The editor owns: the overlay LineEdit
# (a child of the LAYER, so it rides the canvas), the id / world anchor being edited, the
# commit (update = same id new text; create = one new text mark) and the keyboard
# swallow (typing "b" must never reach the app shortcut layer — the reported backpack bug).
# 红笔**文字标注**的就地编辑器（2026-11-26 拍板：双击**就地**改字 —— LineEdit 覆盖层，
# 不弹窗）。2026-11-29 自 GPMarkLayer 抽出，使层保持 ADR-47 行预算内。编辑器持有：覆盖层
# LineEdit（挂在**层**下，随画布走）、被编辑的 id / 世界锚点、提交（编辑 = 同 id 改字；
# 新建 = 一条文字标注）与**吞键**（输入 b 绝不能漏进应用快捷键层 —— 用户报告的背包问题）。
#
# R7: no lambda captures — member Callables only. / R7：不用 lambda 捕获 —— 仅成员 Callable。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

const GP_ED_W: float = 220.0
const GP_ED_H: float = 26.0
const GP_ED_LIFT: float = 13.0

# The host layer (owns the LineEdit child, the canvas and the sheet id).
# 宿主层（持有 LineEdit 子节点、画布与图纸 id）。
var _gpLayer: GPMarkLayer = null
var _gpEd: LineEdit = null
var _gpEditId: String = ""
var _gpPt: Vector2 = Vector2.ZERO


func _init(gpLayer: GPMarkLayer) -> void:
	_gpLayer = gpLayer


# Whether the overlay is open right now. / 覆盖层当前是否打开。
func gpIsOpen() -> bool:
	return _gpEd != null and _gpEd.visible


# Open the overlay: gpMark non-empty = edit that mark; empty = create at gpNewWorld.
# 打开覆盖层：gpMark 非空 = 编辑该标注；空 = 在 gpNewWorld 新建。
func gpOpen(gpMark: Dictionary, gpNewWorld: Vector2 = Vector2.ZERO) -> void:
	gpClose()
	if _gpLayer.gpCanvas == null:
		return
	if gpMark.is_empty():
		_gpEditId = ""
		_gpPt = gpNewWorld
		_gpEnsure().text = ""
	else:
		var gpNorm: Dictionary = GPReviewMark.gpNormalize(gpMark)
		if gpNorm.is_empty():
			return
		_gpEditId = str(gpNorm.get("id", ""))
		var gpP: Array = (gpNorm.get("pts", []) as Array)[0] as Array
		_gpPt = Vector2(float(gpP[0]), float(gpP[1]))
		_gpEnsure().text = str(gpNorm.get("text", ""))
	var gpScr: Vector2 = _gpLayer.gpCanvas.gpScreenFromWorld(_gpPt)
	_gpEd.position = gpScr + Vector2(0.0, -GP_ED_LIFT)
	_gpEd.size = Vector2(GP_ED_W, GP_ED_H)
	_gpEd.visible = true
	_gpEd.grab_focus()
	_gpEd.caret_column = _gpEd.text.length()


# Closing COMMITS the pending text (never silently discards what was typed). The commit's
# own visibility guard keeps the re-entry (focus_exited after hide) out.
# 关闭即**提交**未决文字（绝不静默丢弃已输入内容）。提交自身的可见性守卫挡住重入
#（隐藏后的 focus_exited）。
func gpClose() -> void:
	_gpCommit()


# Focus self-heal: an open editor must KEEP keyboard focus — a stray focus loss would let
# typed letters fall through to the app shortcut layer.
# 焦点自愈：打开的编辑器必须**保住键盘焦点** —— 焦点意外丢失会让输入漏进应用快捷键层。
func gpHealFocus() -> void:
	if gpIsOpen() and not _gpEd.has_focus():
		_gpEd.grab_focus()


# Swallow EVERY key while open (ESC closes); true = handled. / 打开期间**吞掉一切按键**
#（ESC 关闭）；返回 true = 已处理。
func gpSwallowKey(gpEvent: InputEvent) -> bool:
	if not gpIsOpen() or not (gpEvent is InputEventKey):
		return false
	var gpKey: InputEventKey = gpEvent as InputEventKey
	if gpKey.pressed and gpKey.keycode == KEY_ESCAPE:
		gpClose()
	return true


func _gpEnsure() -> LineEdit:
	if _gpEd == null:
		_gpEd = LineEdit.new()
		_gpEd.visible = false
		_gpEd.text_submitted.connect(_gpCommit)
		_gpEd.focus_exited.connect(_gpCommit)
		_gpLayer.add_child(_gpEd)
	return _gpEd


# The commit (the old GPMarkLayer._gpCommitTextEd, verbatim law): edit = same id new text;
# create = one text mark at the anchor. Both ride the dedicated mark stack (undoable).
# 提交（原 GPMarkLayer._gpCommitTextEd，法则原样）：编辑 = 同 id 改字；新建 = 锚点处一条
# 文字标注。两者都走专属标注栈（可撤销）。
func _gpCommit(_gpT: String = "") -> void:
	if not gpIsOpen():
		return
	var gpText: String = _gpEd.text.strip_edges()
	var gpEditingId: String = _gpEditId
	var gpPt: Vector2 = _gpPt
	_gpEd.visible = false
	_gpEditId = ""
	_gpPt = Vector2.ZERO
	if gpText == "":
		return
	if gpEditingId != "":
		# Edit: same id, new text (undoable). / 编辑：同 id 改字（可撤销）。
		var gpBefore: Dictionary = _gpMarkById(gpEditingId)
		if gpBefore.is_empty() or str(gpBefore.get("text", "")) == gpText:
			return
		var gpAfter: Dictionary = gpBefore.duplicate(true)
		gpAfter["text"] = gpText
		GPReviewCoordinator.gpUpdateMark(gpBefore, gpAfter)
		_gpSyncBoundComment(gpEditingId, gpText, str(gpBefore.get("text", "")))
		return
	# Create: one text mark at the anchor. / 新建：锚点处一条文字标注。
	var gpMark: Dictionary = {
		"sheet_id": _gpLayer.gpSheetId(),
		"author": GPPermissions.gpSessionUser,
		"at": Time.get_datetime_string_from_system(),
		"kind": GPReviewMark.GP_KIND_TEXT,
		"pts": GPReviewMark.gpSerializePts([gpPt]),
		"text": gpText,
	}
	var gpNorm: Dictionary = GPReviewMark.gpNormalize(gpMark)
	if not gpNorm.is_empty():
		GPReviewCoordinator.gpAddMarkup(gpNorm)


func _gpMarkById(gpId: String) -> Dictionary:
	if gpId == "":
		return {}
	for gpRaw in GPReviewCoordinator.gpCommentsMarkups():
		var gpM: Dictionary = gpRaw as Dictionary
		if str(gpM.get("id", "")) == gpId:
			return gpM
	return {}


# A converted text mark re-edited while its comment is still OPEN (2026-11-29 user
# ruling): the comment text follows the ink (id / number unchanged — R-02 stays R-02)
# and the sheet's designer is RE-NOTIFIED via the archive's notifications. Past open the
# comment is frozen (gpSyncCommentText refuses) and nothing else happens — the ink itself
# remains the reviewer's to draw.
# 已转意见的文字标注在意见仍处 **open** 时被再编辑（2026-11-29 用户拍板）：意见文字跟随
# 墨水（id / 编号不变 —— R-02 仍是 R-02），并经存档通知**重新通知**图纸设计人。open 之后
# 意见冻结（gpSyncCommentText 拒绝），其余不发生 —— 墨水本身仍是校审者可画的。
func _gpSyncBoundComment(gpMarkId: String, gpText: String, gpOldText: String) -> void:
	var gpComments: Array = GPReviewCoordinator.gpCommentsAll()
	var gpCid: String = GPReviewComment.gpCommentIdForMark(gpComments, gpMarkId)
	if gpCid == "":
		return
	var gpSynced: Array = GPReviewComment.gpSyncText(gpComments, gpCid, gpText)
	if gpSynced == gpComments:
		return
	GPReviewCoordinator.gpSetComments(gpSynced)
	var gpSheet: GPSheet = _gpLayer.gpCanvas.gpSheet if _gpLayer.gpCanvas != null else null
	if gpSheet != null and gpSheet.gpOwner != "":
		GPReviewCoordinator.gpAddNotification({
			"to": gpSheet.gpOwner,
			"sheet_id": gpSheet.gpId,
			"at": Time.get_datetime_string_from_system(),
			"text": I18n.gpTr("review.notify_comment_updated")
				% GPReviewComment.gpNoLabel(GPReviewCoordinator.gpCommentById(gpCid)
					.get("no", 0)),
			"read_at": "",
		} as Dictionary)
	GPAuditWriter.gpRecord(GPPermissions.gpSessionUser, "review.comment_resync",
		gpCid, gpOldText + " -> " + gpText)
