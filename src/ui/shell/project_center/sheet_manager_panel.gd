# Copyright 2026 G-PID Contributors. MIT License. See LICENSE.
class_name GPSheetManagerPanel
extends Control

# The sheet manager panel (W13 T5 / ADR-47: new logic lives in a new file): the sheet list on
# the left, the preview + major-equipment panel on the right, and CRUD on the list — add via
# the center's existing gpAddTab, rename via the model + gpSyncTabTitles, open via
# gpActivateSheet, delete via THE ONE real-deletion blade (GPSheetLifecycle) — plan, confirm,
# apply, refresh in the confirmed callback so the list can never show a ghost.
# 图纸管理面板（W13 T5 / ADR-47：新逻辑住新文件）：左侧图纸列表、右侧预览 + 主要设备面板、
# 列表上的增删改查 —— 增走 center 既有 gpAddTab；改走模型 + gpSyncTabTitles；打开走
# gpActivateSheet；删走真删除**唯一一把刀**（GPSheetLifecycle）—— 计划、确认、执行，
# 在确认回调里刷新，列表永远不显示幽灵行。
#
# Contract holder per the shell rule: a ui/shell class reaching the host declares it.
# 按外壳规则：触达宿主的 ui/shell 类显式声明契约持有者。
var gpHost: GPShellHost = null

# ============================ injected furniture / 注入的陈设 ============================
var gpList: ItemList
var gpPreview: GPSheetPreview
# Rename dialog state: the sheet id being renamed ("" = none). The dialog is rebuilt per
# request — a member var, not a lambda capture (R7). W13 fix: it now edits NAME *and* NUMBER
# (the number had no editing surface anywhere — user feedback 2026-11-11).
# 重命名弹窗状态：正在改名的图纸 id（"" = 无）。弹窗按次重建 —— 用成员变量而非 lambda
# 捕获（R7）。W13 修复：现在同时编辑**名称与编号**（此前编号在任何界面都无从编辑 ——
# 用户反馈 2026-11-11）。
var _gpRenameId: String = ""
var _gpRenameEdit: LineEdit
var _gpNumberEdit: LineEdit
# Atlas export: the dir picker is created lazily and only PICKS a directory (ui may);
# the writing belongs to the io layer (GPAtlasExporter, W13 T3).
# 图册导出：目录选择器惰性创建、只负责**选目录**（ui 允许）；写盘归 io 层
#（GPAtlasExporter，W13 T3）。
var gpAtlasDialog: FileDialog
# Transfer-ownership dialog state (W15 B2 / ADR-49 D2: manager-only). Member vars, not
# lambda captures (R7); the dialog is rebuilt per request like the rename dialog.
# 转移归属弹窗状态（W15 B2 / ADR-49 D2：仅管理者）。成员变量而非 lambda 捕获（R7）；
# 弹窗按次重建，与重命名弹窗同一惯例。
var _gpTransferId: String = ""
var gpBTransfer: Button
var _gpTransferPick: OptionButton
# Create / delete buttons (2026-11-26 ruling: create = designer, delete = manager).
# Their disabled state follows the SESSION capability on every refresh.
# 新建 / 删除按钮（2026-11-26 拍板：新建＝设计者、删除＝管理者）。禁用态随每次刷新
# 按**会话**能力更新。
var gpBNew: Button
var gpBDel: Button


# ============================ pure row model (testable) ============================
# ============================ 纯行模型（可测） ============================
# One list row per sheet: text = name (+ number when present), uid = sheet id. Null sheets are
# skipped; order follows gpToSheets().
# 每张图纸一行：text = 名称（有编号时附上），uid = 图纸 id。null 图纸被跳过；顺序跟随
# gpToSheets()。
static func gpBuildRows(gpSheets: Array) -> Array[Dictionary]:
	var gpRows: Array[Dictionary] = []
	for gpSheet in gpSheets:
		var gpS: GPSheet = gpSheet as GPSheet
		if gpS == null:
			continue
		var gpText: String = gpS.gpName
		if not gpS.gpNumber.is_empty():
			gpText += "  ·  " + gpS.gpNumber
		gpRows.append({"uid": gpS.gpId, "text": gpText})
	return gpRows


# ============================ build / 构建 ============================
func _ready() -> void:
	# Full-rect from the start: set_anchors_preset alone would NOT reset offsets (R8).
	# 一开始就撑满：裸 set_anchors_preset 不会重设偏移（R8）。
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var gpSplit: HSplitContainer = HSplitContainer.new()
	gpSplit.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gpSplit.split_offset = 260
	add_child(gpSplit)
	# Left: list + action row. / 左：列表 + 动作行。
	var gpLeft: VBoxContainer = VBoxContainer.new()
	gpLeft.custom_minimum_size = Vector2(230, 0)
	gpSplit.add_child(gpLeft)
	gpList = ItemList.new()
	gpList.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gpList.select_mode = ItemList.SELECT_SINGLE
	gpLeft.add_child(gpList)
	gpList.item_selected.connect(_gpOnSelected)
	gpList.item_activated.connect(_gpOnActivated)
	var gpBtnRow: HBoxContainer = HBoxContainer.new()
	gpLeft.add_child(gpBtnRow)
	gpBNew = Button.new()
	gpBNew.text = I18n.gpTr("sm.new")
	gpBNew.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpBtnRow.add_child(gpBNew)
	gpBNew.pressed.connect(gpOnAddPressed)
	gpBNew.disabled = not GPPermissions.gpCanCreateSheet()
	gpBNew.tooltip_text = I18n.gpTr("status.err_create_sheet")
	var gpBRename: Button = Button.new()
	gpBRename.text = I18n.gpTr("sm.rename")
	gpBRename.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpBtnRow.add_child(gpBRename)
	gpBRename.pressed.connect(_gpOnRenamePressed)
	var gpBtnRow2: HBoxContainer = HBoxContainer.new()
	gpLeft.add_child(gpBtnRow2)
	var gpBOpen: Button = Button.new()
	gpBOpen.text = I18n.gpTr("sm.open")
	gpBOpen.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpBtnRow2.add_child(gpBOpen)
	gpBOpen.pressed.connect(_gpOnOpenPressed)
	gpBDel = Button.new()
	gpBDel.text = I18n.gpTr("sm.delete")
	gpBDel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpBtnRow2.add_child(gpBDel)
	gpBDel.pressed.connect(gpOnDeletePressed)
	gpBDel.disabled = not GPPermissions.gpCanDeleteSheet()
	gpBDel.tooltip_text = I18n.gpTr("status.err_delete_sheet")
	var gpBtnRow3: HBoxContainer = HBoxContainer.new()
	gpLeft.add_child(gpBtnRow3)
	var gpBAtlas: Button = Button.new()
	gpBAtlas.text = I18n.gpTr("sm.export_atlas")
	gpBAtlas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpBtnRow3.add_child(gpBAtlas)
	gpBAtlas.pressed.connect(_gpOnAtlasPressed)
	var gpBtnRow4: HBoxContainer = HBoxContainer.new()
	gpLeft.add_child(gpBtnRow4)
	gpBTransfer = Button.new()
	gpBTransfer.text = I18n.gpTr("sm.transfer")
	gpBTransfer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpBtnRow4.add_child(gpBTransfer)
	gpBTransfer.pressed.connect(_gpOnTransferPressed)
	# Manager-only (ADR-49 D2): visibility follows the SESSION roles on every refresh.
	# 仅管理者（ADR-49 D2）：可见性随每次刷新按**会话**角色更新。
	gpBTransfer.visible = GPPermissions.gpSessionRoles().has("manager")
	# Right: preview. / 右：预览。
	gpPreview = GPSheetPreview.new()
	gpPreview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpPreview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# The thumbnail eats the print-model geometry, so it needs the LIVE defs: a member-Callable
	# relay (no lambda, R7) — the same snapshot the cross-sheet controller and DRC consume.
	# 缩略图吃打印模型几何，因此需要**实时** defs：成员 Callable 中继（无 lambda，R7）——
	# 与跨图纸控制器、DRC 消费的同一份快照。
	if gpHost != null:
		gpPreview.gpDefsProvider = Callable(gpHost, "gpDefsSnapshot")
	gpSplit.add_child(gpPreview)


# Rebuild the list from the live sheets, keeping the current selection when possible.
# 从实时图纸重建列表；尽量保持当前选中。
func gpRefresh() -> void:
	if gpHost == null or gpHost.gpCenter == null or gpList == null:
		return
	var gpRows: Array[Dictionary] = gpBuildRows(gpHost.gpCenter.gpToSheets())
	if gpBTransfer != null:
		gpBTransfer.visible = GPPermissions.gpSessionRoles().has("manager")
		gpBTransfer.disabled = _gpSelectedId().is_empty()
	# Session-capability gates (2026-11-26 ruling): create = designer, delete = manager.
	# 会话能力闸（2026-11-26 拍板）：新建＝设计者、删除＝管理者。
	if gpBNew != null:
		gpBNew.disabled = not GPPermissions.gpCanCreateSheet()
	if gpBDel != null:
		gpBDel.disabled = not GPPermissions.gpCanDeleteSheet()
	var gpKeepId: String = _gpSelectedId()
	gpList.clear()
	for gpRow in gpRows:
		gpList.add_item(str(gpRow.get("text", "")), null, true)
		gpList.set_item_metadata(gpList.item_count - 1, str(gpRow.get("uid", "")))
	if not gpKeepId.is_empty():
		for gpI: int in gpList.item_count:
			if str(gpList.get_item_metadata(gpI)) == gpKeepId:
				gpList.select(gpI)
				break
	gpSyncPreview()


# The id of the currently selected row; "" if none. / 当前选中行的 id；无则 ""。
func _gpSelectedId() -> String:
	if gpList == null or gpList.get_selected_items().is_empty():
		return ""
	return str(gpList.get_item_metadata(gpList.get_selected_items()[0]))


# Push the selected sheet into the preview; nothing selected -> empty state.
# 把选中的图纸推进预览；无选中 -> 空态。
func gpSyncPreview() -> void:
	if gpHost == null or gpHost.gpCenter == null or gpPreview == null:
		return
	var gpId: String = _gpSelectedId()
	for gpSheet in gpHost.gpCenter.gpToSheets():
		var gpS: GPSheet = gpSheet as GPSheet
		if gpS != null and gpS.gpId == gpId:
			gpPreview.gpShowSheet(gpS)
			return
	gpPreview.gpClear()


# ============================ CRUD / 增删改查 ============================

# ADD: the center's own add path (fresh sheet + tab + activate), then dirty + refresh.
# 增：走 center 自己的新建路径（新图纸 + 新标签 + 激活），随后置脏 + 刷新。
func gpOnAddPressed() -> void:
	if gpHost == null or gpHost.gpCenter == null:
		return
	# Hard re-check (honesty: the button disable is UX, THIS is the law).
	# 硬复核（诚实：按钮禁用是体验，**此处才是执法**）。
	if not GPPermissions.gpCanCreateSheet():
		gpHost.gpSetState("status.err_create_sheet")
		return
	gpHost.gpCenter.gpAddTab()
	if gpHost.gpDocManager != null:
		gpHost.gpDocManager.gpMarkDirty()
	gpRefresh()


# OPEN: activate the selected sheet in the editor. / 打开：在编辑器中激活选中的图纸。
func _gpOnOpenPressed() -> void:
	if gpHost == null or gpHost.gpCenter == null:
		return
	var gpId: String = _gpSelectedId()
	if not gpId.is_empty():
		gpHost.gpCenter.gpActivateSheet(gpId)


func _gpOnSelected(_gpIndex: int) -> void:
	gpSyncPreview()


# Double-click opens too. / 双击同样打开。
func _gpOnActivated(_gpIndex: int) -> void:
	_gpOnOpenPressed()


# RENAME: rebuild the dialog per request; confirmed lands in _gpOnRenameConfirmed.
# 改名：按次重建弹窗；确认落在 _gpOnRenameConfirmed。
func _gpOnRenamePressed() -> void:
	if gpHost == null or gpHost.gpCenter == null:
		return
	var gpId: String = _gpSelectedId()
	if gpId.is_empty():
		return
	for gpSheet in gpHost.gpCenter.gpToSheets():
		var gpS: GPSheet = gpSheet as GPSheet
		if gpS != null and gpS.gpId == gpId:
			_gpRenameId = gpId
			var gpDlg: ConfirmationDialog = ConfirmationDialog.new()
			gpDlg.title = I18n.gpTr("sm.rename_title")
			gpDlg.ok_button_text = I18n.gpTr("sl.ok")
			gpDlg.cancel_button_text = I18n.gpTr("sl.cancel")
			# Name + NUMBER fields. Number writes go through gpAssignNumber so the ADR-38
			# hand-edit-survival semantics and the title-block drawing_no cell stay consistent.
			# 名称 + **编号**两个字段。编号写入经 gpAssignNumber，与 ADR-38 手改存活语义
			# 及图签「图号」单元格保持一致。
			var gpForm: VBoxContainer = VBoxContainer.new()
			var gpNameLbl: Label = Label.new()
			gpNameLbl.text = I18n.gpTr("sm.field_name")
			gpForm.add_child(gpNameLbl)
			_gpRenameEdit = LineEdit.new()
			_gpRenameEdit.text = gpS.gpName
			gpForm.add_child(_gpRenameEdit)
			var gpNumLbl: Label = Label.new()
			gpNumLbl.text = I18n.gpTr("sm.field_number")
			gpForm.add_child(gpNumLbl)
			_gpNumberEdit = LineEdit.new()
			_gpNumberEdit.text = gpS.gpNumber
			gpForm.add_child(_gpNumberEdit)
			gpDlg.add_child(gpForm)
			add_child(gpDlg)
			gpDlg.confirmed.connect(_gpOnRenameConfirmed)
			gpDlg.confirmed.connect(gpDlg.queue_free)
			gpDlg.canceled.connect(gpDlg.queue_free)
			gpDlg.popup_centered(Vector2i(420, 220))
			return


func _gpOnRenameConfirmed() -> void:
	if gpHost == null or gpHost.gpCenter == null or _gpRenameId.is_empty():
		return
	var gpNewName: String = _gpRenameEdit.text.strip_edges()
	var gpNewNumber: String = _gpNumberEdit.text.strip_edges()
	if gpNewName.is_empty():
		return
	for gpSheet in gpHost.gpCenter.gpToSheets():
		var gpS: GPSheet = gpSheet as GPSheet
		if gpS != null and gpS.gpId == _gpRenameId:
			gpS.gpName = gpNewName
			gpHost.gpSetState("status.sheet_renamed", [gpNewName])
			# Empty input = a deliberate CLEAR (an honest no-number state; the list row
			# then shows the bare name). gpAssignNumber keeps block and field in step.
			# 空输入＝刻意清号（诚实的无号状态；列表行退回裸名）。gpAssignNumber 使
			# 图签单元格与字段同步。
			if gpNewNumber != gpS.gpNumber:
				gpS.gpAssignNumber(gpNewNumber)
				gpHost.gpSetState("status.sheet_number_set",
					[gpNewNumber if not gpNewNumber.is_empty() else I18n.gpTr("sm.number_cleared")])
			gpHost.gpCenter.gpSyncTabTitles()
			gpHost.gpCenter.gpRefreshOffPageContext()
			if gpHost.gpDocManager != null:
				gpHost.gpDocManager.gpMarkDirty()
			break
	_gpRenameId = ""
	gpRefresh()


# TRANSFER OWNERSHIP (W15 B2 / ADR-49 D2): manager-only. Builds a confirm dialog with the
# enabled-member picker; the apply writes GPSheet.gpOwner and marks the project dirty. The
# guard objects hold GPSheet REFERENCES, so the very next command sees the new owner.
# 转移归属（W15 B2 / ADR-49 D2）：仅管理者。构建带启用成员选择器的确认弹窗；应用侧写
# GPSheet.gpOwner 并置脏。守卫对象持 GPSheet **引用**，故下一条命令立即看到新归属。
func _gpOnTransferPressed() -> void:
	if gpHost == null or gpHost.gpCenter == null or gpHost.gpIdentity == null:
		return
	var gpId: String = _gpSelectedId()
	if gpId.is_empty():
		return
	for gpSheet in gpHost.gpCenter.gpToSheets():
		var gpS: GPSheet = gpSheet as GPSheet
		if gpS == null or gpS.gpId != gpId:
			continue
		_gpTransferId = gpId
		var gpDlg: ConfirmationDialog = ConfirmationDialog.new()
		gpDlg.title = I18n.gpTr("sm.transfer_title")
		gpDlg.ok_button_text = I18n.gpTr("sl.ok")
		gpDlg.cancel_button_text = I18n.gpTr("sl.cancel")
		var gpForm: VBoxContainer = VBoxContainer.new()
		var gpLbl: Label = Label.new()
		gpLbl.text = I18n.gpTr("sm.transfer_to")
		gpForm.add_child(gpLbl)
		_gpTransferPick = OptionButton.new()
		var gpAny: bool = false
		for gpMember in gpHost.gpIdentity.gpMembers:
			var gpM: Dictionary = gpMember as Dictionary
			if gpM.is_empty() or bool(gpM.get("enabled", true)) == false:
				continue
			var gpUser: String = str(gpM.get("user", ""))
			if gpUser.is_empty():
				continue
			var gpLabel: String = gpUser
			var gpDisplay: String = str(gpM.get("display_name", ""))
			if not gpDisplay.is_empty():
				gpLabel += " · " + gpDisplay
			_gpTransferPick.add_item(gpLabel)
			_gpTransferPick.set_item_metadata(_gpTransferPick.item_count - 1, gpUser)
			gpAny = true
		gpForm.add_child(_gpTransferPick)
		gpDlg.add_child(gpForm)
		add_child(gpDlg)
		if not gpAny:
			# An empty roster is not a hard block: keep the dialog usable so a manager can
			# still CLEAR ownership back to the public "" state via the empty pick.
			# 空名单不是硬闸：弹窗仍可用，管理者可经空选择把归属**清回**公共 "" 状态。
			_gpTransferPick.add_item(I18n.gpTr("sm.transfer_none"))
		gpDlg.confirmed.connect(_gpOnTransferConfirmed)
		gpDlg.confirmed.connect(gpDlg.queue_free)
		gpDlg.canceled.connect(gpDlg.queue_free)
		gpDlg.popup_centered(Vector2i(420, 180))
		return


func _gpOnTransferConfirmed() -> void:
	if gpHost == null or gpHost.gpCenter == null or _gpTransferId.is_empty():
		return
	var gpNewOwner: String = ""
	if _gpTransferPick != null and _gpTransferPick.selected >= 0:
		gpNewOwner = str(_gpTransferPick.get_item_metadata(_gpTransferPick.selected))
	for gpSheet in gpHost.gpCenter.gpToSheets():
		var gpS: GPSheet = gpSheet as GPSheet
		if gpS != null and gpS.gpId == _gpTransferId:
			var gpPrevOwner: String = gpS.gpOwner
			gpS.gpOwner = gpNewOwner
			# W16c: the 设计 cell follows the transfer (empty-or-previous-auto law,
			# ADR-50 D8). The chain is unchanged, so the reviewer cells keep their law.
			# W16c：「设计」格跟随转移（空格或上一个自动值法则，ADR-50 D8）。链未变，
			# 校审格法则照旧。
			GPAutoRoles.gpFillSheet(gpS, GPReviewCoordinator.gpChain(), gpPrevOwner,
				GPReviewCoordinator.gpChain())
			gpHost.gpSetState("status.sheet_owner_set",
				[gpNewOwner if not gpNewOwner.is_empty() else I18n.gpTr("sm.transfer_public")])
			if gpHost.gpDocManager != null:
				gpHost.gpDocManager.gpMarkDirty()
			break
	_gpTransferId = ""
	gpRefresh()


# DELETE: the ONE blade — plan, confirm, apply via GPSheetLifecycle, then refresh INSIDE the
# confirmed callback so the list never shows a ghost row.
# 删除：唯一一把刀 —— 经 GPSheetLifecycle 计划、确认、执行，并在确认回调**内部**刷新，
# 列表永不显示幽灵行。
func gpOnDeletePressed() -> void:
	if gpHost == null or gpHost.gpCenter == null:
		return
	# Hard re-check (manager-only, 2026-11-26 ruling). / 硬复核（仅管理者，2026-11-26 拍板）。
	if not GPPermissions.gpCanDeleteSheet():
		gpHost.gpSetState("status.err_delete_sheet")
		return
	var gpId: String = _gpSelectedId()
	if gpId.is_empty():
		return
	var gpLifecycle: GPSheetLifecycle = gpHost.gpSheetLifecycleEnsure()
	var gpPlan: Dictionary = GPSheetLifecycle.gpPlanDelete(gpHost.gpCenter.gpToSheets(),
		gpHost.gpCenter.gpOffPageLinksList(), gpId)
	if not bool(gpPlan.get("ok", false)):
		gpHost.gpSetState("status.sheet_" + str(gpPlan.get("reason", "missing")))
		return
	var gpDlg: ConfirmationDialog = ConfirmationDialog.new()
	gpDlg.title = I18n.gpTr("sl.confirm_title")
	var gpBody: String = I18n.gpTr("sl.confirm_body") % str(gpPlan.get("title", ""))
	var gpAffected: Array = gpPlan.get("affected", []) as Array
	if gpAffected.size() > 0:
		gpBody += "\n" + (I18n.gpTr("sl.confirm_links") % gpAffected.size())
	gpDlg.dialog_text = gpBody
	gpDlg.ok_button_text = I18n.gpTr("sl.ok")
	gpDlg.cancel_button_text = I18n.gpTr("sl.cancel")
	add_child(gpDlg)
	gpDlg.confirmed.connect(_gpOnDeleteConfirmed.bind(gpLifecycle, gpPlan))
	gpDlg.confirmed.connect(gpDlg.queue_free)
	gpDlg.canceled.connect(gpDlg.queue_free)
	gpDlg.popup_centered()


# Member-function callback (R7: no lambda held across frames). Apply, then refresh.
# 成员函数回调（R7：跨帧不持 lambda）。先执行，后刷新。
func _gpOnDeleteConfirmed(gpLifecycle: GPSheetLifecycle, gpPlan: Dictionary) -> void:
	gpLifecycle.gpApplyPlan(gpPlan)
	gpRefresh()


# ============================ atlas export / 图册导出（W13 T3） ============================

# ATLAS: export the WHOLE sheet set as one PDF per sheet + a catalog page. The SAME DRC
# delivery gate guards it as the single-sheet PDF path (ADR-39 E05); the dialog only PICKS
# a directory — writing belongs to the io layer.
# 图册：整套图纸导出为每张一个 PDF + 一页目录。与单图 PDF 路径共用**同一道** DRC 交付闸
#（ADR-39 E05）；对话框只负责**选目录** —— 写盘归 io 层。
func _gpOnAtlasPressed() -> void:
	if gpHost == null or gpHost.gpCenter == null:
		return
	var gpValid: Array[GPSheet] = _gpLiveSheets()
	if gpValid.is_empty():
		gpHost.gpSetState("atlas.no_sheets")
		return
	var gpStd: GPProjectStandard = null
	if gpValid[0].gpGraph != null:
		gpStd = gpValid[0].gpGraph.gpStandard
	var gpGate: Dictionary = GPExportGate.gpCheck(gpValid, gpHost.gpDefs, gpStd)
	if bool(gpGate.get("blocked", false)):
		gpHost.gpSetState("drc.export_blocked", [int(gpGate.get("errors", 0))])
		return
	# W15 B4 (ADR-49 D4/D5): the atlas is a PROJECT-LEVEL publication — it must pass the
	# issue gate (review chain + open comments), not just DRC. Fail -> the per-item dialog.
	# W15 B4（ADR-49 D4/D5）：图册是**项目级**出版 —— 必须过出图闸（校审链 + 未清意见），
	# 不只是 DRC。不过 → 逐项报缺弹窗。
	if not GPReviewGateDialog.gpGuardProject(gpHost):
		return
	if gpAtlasDialog == null:
		gpAtlasDialog = FileDialog.new()
		gpAtlasDialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
		gpAtlasDialog.access = FileDialog.ACCESS_FILESYSTEM
		gpAtlasDialog.dir_selected.connect(_gpOnAtlasDirSelected)
		add_child(gpAtlasDialog)
	gpAtlasDialog.popup_centered(Vector2i(720, 480))


func _gpOnAtlasDirSelected(gpDirPath: String) -> void:
	# gpCaption stays the default Callable and gpDefs empty — the SAME convention the
	# registry's single-sheet PDF path uses (the live default library), so the atlas pages
	# and a one-sheet export never disagree about geometry.
	# gpCaption 保持缺省 Callable、gpDefs 传空 —— 与注册表单图 PDF 路径**同一约定**
	#（活动默认库），使图册页面与单图导出在几何上永不分家。
	# 2026-11-26: the export-with-marks checkable decides whether red ink rides the atlas.
	# 2026-11-26：「导出含标注」勾选项决定红笔是否随图册出纸。
	var gpRes: GPIOResult = GPAtlasExporter.gpExportAtlas(_gpLiveSheets(), gpDirPath,
		Callable(), [], "", Callable(I18n, "gpTr"), GPReviewCoordinator.gpExportMarks())
	if not gpRes.gpOk:
		gpHost.gpSetState(gpRes.gpMessageKey)
		return
	var gpStats: Dictionary = gpRes.gpPayload as Dictionary
	if gpStats == null:
		gpStats = {}
	gpHost.gpSetState("status.atlas_done", [int(gpStats.get("count", 0)),
		int(gpStats.get("total", 0)), float(int(gpStats.get("elapsed_ms", 0))) / 1000.0,
		str(gpStats.get("dir", ""))])


# The live non-null sheets, in tab order. / 实时非空图纸，按标签顺序。
func _gpLiveSheets() -> Array[GPSheet]:
	var gpOut: Array[GPSheet] = []
	if gpHost == null or gpHost.gpCenter == null:
		return gpOut
	for gpSheet in gpHost.gpCenter.gpToSheets():
		var gpS: GPSheet = gpSheet as GPSheet
		if gpS != null:
			gpOut.append(gpS)
	return gpOut
