class_name GPSymbolImportWizard
extends Window
# The unified import wizard (W18 T2/T3, ADR-52 D3): ONE router entry for every import route; id allocation, normalization, never-overwrite and category clamping are ALL unchanged behind it.
# 统一导入向导（W18 T2/T3，ADR-52 D3）：所有导入路由的唯一路由入口；id 分配、归一、绝不覆盖、类别钳制全部原样。
# Routes（永不死路）：.json / .svg×1 -> 既有导入对话框 · .svg×N -> T1 批量 · .dxf -> 应用内解析（模型空间直画几何优先单图元；图元库型按块拆入批量联系表）· .dwg -> ODA 指引 · .pdf / 位图 -> 拒绝 + 指引 · 未知 -> io 嗅探。拖放（DP-4）落在根窗口；Web 浏览走浏览器多选选择器，桌面 FileDialog 兜底。
# 批量确认（T3）：只确认**勾选行**（逐行勾选框，默认全选），其间任一冲突阻止整包；id 按类别经 gpAllocateBatch 分配（原子、预览即确认）；整批落为单包。窗口准则（ADR-48 + X 键铁律）：创建即隐藏，只经 gpPopupContentFitted 显示，主体一就位即接线 close_requested —— X 即取消。

# Emitted after a batch is persisted AND registered (single-file routes re-emit the import
# dialog's signal, so hosts connect ONCE). / 批量落盘并注册后发出（单文件路由转发信号）。
signal gpImported(gpSymbolId: String)
# Emitted on cancel (X or the Cancel button). / 用户取消（X 或取消按钮）时发出。
signal gpCancelled

const GP_PREVIEW_SIZE: Vector2 = Vector2(72.0, 72.0)

# Owner window the wizard is embedded into (the hand-off dialog opens on it).
# 向导嵌入的宿主窗口（交接对话框在其上打开）。
var gpOwner: Window = null

var _gpDropView: VBoxContainer = null
var _gpBatchCount: Label = null
var _gpRows: VBoxContainer = null
var _gpHint: Label = null
var _gpOk: Button = null
# Batch entries: {path, draft|null, error, name, category, status(Label|null), sel(勾选)}。
var _gpEntries: Array[Dictionary] = []
# True while the delayed close after a successful batch is pending (guards the timer).
var _gpClosing: bool = false
# Web-only browser multi picker; created lazily on first browse. / 仅 Web 用的浏览器多选选择器；首次浏览时惰性创建。
var _gpWeb: GPWebTransfer = null


# Open the wizard (static convenience): embed into gpOwnerWin, build, show fitted.
# 打开向导（静态便捷方法）：嵌入 gpOwnerWin，构建后按内容适配显示。
static func gpOpen(gpOwnerWin: Window) -> GPSymbolImportWizard:
	var gpDlg: GPSymbolImportWizard = GPSymbolImportWizard.new()
	# ADR-48: Window.visible defaults to TRUE in Godot 4 — created-hidden must be explicit or the half-built body is renderable between add_child and the popup. / ADR-48：Window.visible 默认为 TRUE —— 创建即隐藏必须显式，否则半成品主体可被渲染。
	gpDlg.visible = false
	gpDlg.gpOwner = gpOwnerWin
	gpOwnerWin.add_child(gpDlg)
	gpDlg._gpBuild()
	GPWindowFit.gpPopupContentFitted(gpDlg, gpOwnerWin, Vector2i(420, 340), Vector2i(560, 640))
	return gpDlg


func _ready() -> void:
	title = I18n.gpTr("wizard.title")
	exclusive = true


# Build the wizard body: drop view (default) + batch view (built on demand) + hint + actions.
# 构建向导主体：拖放视图（默认）+ 批量视图（按需）+ 提示行 + 操作行。
func _gpBuild() -> void:
	var gpRoot: VBoxContainer = VBoxContainer.new()
	gpRoot.name = "Root"
	gpRoot.add_theme_constant_override("separation", 8)
	gpRoot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(gpRoot)
	var gpScroll: ScrollContainer = ScrollContainer.new()
	gpScroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpScroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gpScroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	gpRoot.add_child(gpScroll)
	var gpBody: VBoxContainer = VBoxContainer.new()
	gpBody.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpBody.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gpBody.add_theme_constant_override("separation", 8)
	gpScroll.add_child(gpBody)
	_gpDropView = _gpBuildDropView(gpBody)
	var gpBatch: VBoxContainer = VBoxContainer.new()
	gpBatch.name = "Batch"
	gpBatch.visible = false
	gpBatch.add_theme_constant_override("separation", 6)
	gpBody.add_child(gpBatch)
	_gpBatchCount = Label.new()
	_gpBatchCount.visible = false
	gpBatch.add_child(_gpBatchCount)
	_gpRows = VBoxContainer.new()
	_gpRows.name = "Rows"
	_gpRows.add_theme_constant_override("separation", 6)
	gpBatch.add_child(_gpRows)
	_gpBuildHint(gpRoot)
	_gpBuildActions(gpRoot)
	# X-key iron law: wire close_requested the moment the body exists — X = cancel.
	# X 键铁律：主体一就位即接线 close_requested —— X 即取消。
	close_requested.connect(_gpOnCancel)
	# Drag entry: the OS drop lands on the root window; the connection is cleaned up automatically when the wizard is freed (freed-target discipline). / 拖放入口：OS 拖放落在根窗口；向导释放后连接自动清理（释放目标纪律）。
	get_tree().root.files_dropped.connect(_gpOnFilesDropped)


# Drop view: the hint + the browse fallback (DP-4: drag primary, FileDialog fallback).
# 拖放视图：提示 + 浏览兜底（DP-4：拖放为主，FileDialog 兜底）。
func _gpBuildDropView(gpBody: VBoxContainer) -> VBoxContainer:
	var gpView: VBoxContainer = VBoxContainer.new()
	gpView.name = "Drop"
	gpView.add_theme_constant_override("separation", 12)
	var gpHint: Label = Label.new()
	gpHint.text = I18n.gpTr("wizard.drop_hint")
	gpHint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gpHint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	gpHint.custom_minimum_size = Vector2(0.0, 60.0)
	gpView.add_child(gpHint)
	var gpBtn: Button = Button.new()
	gpBtn.text = I18n.gpTr("wizard.browse")
	gpBtn.pressed.connect(_gpBrowse)
	gpView.add_child(gpBtn)
	gpBody.add_child(gpView)
	return gpView


func _gpBuildHint(gpRoot: VBoxContainer) -> void:
	_gpHint = Label.new()
	_gpHint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_gpHint.add_theme_color_override("font_color", Color(0.85, 0.45, 0.2))
	_gpHint.custom_minimum_size = Vector2(0.0, 40.0)
	gpRoot.add_child(_gpHint)


func _gpBuildActions(gpRoot: VBoxContainer) -> void:
	var gpAct: HBoxContainer = HBoxContainer.new()
	gpAct.add_theme_constant_override("separation", 8)
	gpAct.alignment = BoxContainer.ALIGNMENT_END
	var gpCancel: Button = Button.new()
	gpCancel.text = I18n.gpTr("symbol_import.cancel")
	var gpOk: Button = Button.new()
	gpOk.text = I18n.gpTr("wizard.confirm")
	gpOk.visible = false
	gpAct.add_child(gpCancel)
	gpAct.add_child(gpOk)
	gpRoot.add_child(gpAct)
	_gpOk = gpOk
	gpCancel.pressed.connect(_gpOnCancel)
	gpOk.pressed.connect(_gpOnConfirm)


# Browse fallback: multi-select FileDialog over routable formats + an all-files entry. Web: the browser MULTI picker (the only window onto the real disk) stages picks into user:// and re-enters the SAME route table. / 浏览兜底：覆盖可路由格式的多选 FileDialog + 「所有文件」项。Web：浏览器**多选**选择器（通向真实磁盘的唯一窗口）把所选暂存进 user:// 后重回同一张路由表。
func _gpBrowse() -> void:
	if _gpClosing or gpOwner == null:
		return
	if GPWebTransfer.gpIsWeb():
		_gpWebBrowse()
		return
	var gpDlg: FileDialog = FileDialog.new()
	# The wizard is already root's exclusive child; a second exclusive sibling pops the engine error — FileDialog must NOT be exclusive. / 向导已是 root 的 exclusive 子窗口；第二个 exclusive 兄弟触发引擎报错 —— 必须显式关闭。
	gpDlg.exclusive = false
	gpDlg.file_mode = FileDialog.FILE_MODE_OPEN_FILES
	gpDlg.access = FileDialog.ACCESS_FILESYSTEM
	gpDlg.add_filter("*.json", I18n.gpTr("symbol_import.filter_json"))
	gpDlg.add_filter("*.svg", I18n.gpTr("symbol_import.filter_svg"))
	gpDlg.add_filter("*.dxf", I18n.gpTr("wizard.filter_cad"))
	gpDlg.add_filter("*.dwg", I18n.gpTr("wizard.filter_cad"))
	gpDlg.add_filter("*", I18n.gpTr("wizard.filter_all"))
	gpDlg.files_selected.connect(_gpOnFilesDropped)
	# Same 1-arg vs 0-arg discipline as every other FileDialog (2026-12-10 user report).
	# 与其它 FileDialog 相同的 1 参 vs 0 参纪律（2026-12-10 用户报告）。
	gpDlg.files_selected.connect(func(_gpPaths: PackedStringArray) -> void: gpDlg.queue_free())
	gpDlg.canceled.connect(gpDlg.queue_free)
	gpOwner.add_child(gpDlg)
	gpDlg.popup_centered(Vector2i(720, 480))


# Web browse: browser multi picker -> staged user:// paths -> the shared route handler; failures land on the hint line. / Web 浏览：浏览器多选 -> 暂存 user:// 路径 -> 共用路由处理器；失败上提示行。
func _gpWebBrowse() -> void:
	if _gpWeb == null:
		_gpWeb = GPWebTransfer.new()
		_gpWeb.gpStagedMany.connect(_gpOnFilesDropped)
		_gpWeb.gpPickFailed.connect(func(gpR: String) -> void: _gpSay("wizard.web_pick_failed"))
	_gpWeb.gpPickMultiAndStage(PackedStringArray([".json", ".svg", ".dxf", ".dwg"]))


# ---------------------------------------------------------------------------
# Route table: classifier + static router live in GPSymbolImportRoutes (core-pure); the wizard only maps a route kind to a message or a hand-off. / 路由表：分类器与静态路由器在 GPSymbolImportRoutes（core 纯）；向导只把路由类别映射到文案或交接。
# ---------------------------------------------------------------------------

func _gpOnFilesDropped(gpPaths: PackedStringArray) -> void:
	if _gpClosing:
		return
	var gpRoute: Dictionary = GPSymbolImportRoutes.gpRoute(gpPaths)
	match str(gpRoute.get("kind", "")):
		"json", "svg1":
			_gpHandOff(str(gpRoute.get("path", "")))
		"svgn":
			_gpOpenBatch(gpPaths)
		"dxf":
			# Library dxf (named blocks) -> ONE pack of N symbols -> batch sheet; a single-symbol drawing keeps the single path; failure keeps the CLI guidance — never a dead end.
			# 图元库 DXF（命名块）-> N 块合一包 -> 批量联系表；单 symbol 图纸走单文件路径；失败保留 CLI 指引 —— 永不死路。
			var gpRes: GPIOResult = GPSymbolPackImport.gpReadSource(str(gpRoute.get("path", "")))
			if gpRes.gpIsOk():
				var gpDraft: GPSymbolPackDraft = gpRes.gpPayload as GPSymbolPackDraft
				if (gpDraft.gpPackDict.get("symbols", []) as Array).size() > 1:
					_gpOpenPackBatch(gpDraft, str(gpRoute.get("path", "")), gpRes.gpDetail)
				else:
					_gpOpenSingle(gpRes, str(gpRoute.get("path", "")))
			else:
				_gpHint.text = "%s\n%s" % [gpRes.gpText(I18n.gpTr),
						I18n.gpTr("wizard.route_dxf_fallback")]
		"dwg":
			_gpSay("wizard.route_dwg")
		"pdf":
			_gpSay("wizard.route_pdf")
		"bitmap":
			_gpSay("wizard.route_bitmap")
		_:
			# A single unknown file goes to io: the content sniff (leading { -> JSON pack) either imports it or comes back as an honest failure shown verbatim.
			# 单个未知扩展名文件交给 io：内容嗅探（首字符 { -> JSON 包）要么导入它，要么带回诚实的失败原样呈现。
			if gpPaths.size() == 1:
				_gpHandOff(gpPaths[0])
			else:
				_gpSay("wizard.route_mixed")


func _gpSay(gpKey: String) -> void:
	_gpHint.text = I18n.gpTr(gpKey)


# Single-file routes: read through io, hand the draft to the EXISTING import dialog, close.
# 单文件路由：经 io 读取，把草稿交给**既有**导入对话框，关窗。
func _gpHandOff(gpPath: String) -> void:
	var gpRes: GPIOResult = GPSymbolPackImport.gpReadSource(gpPath)
	if not gpRes.gpIsOk():
		_gpHint.text = gpRes.gpText(I18n.gpTr)
		return
	_gpOpenSingle(gpRes, gpPath)


# Shared single-dialog tail (dxf route passes a pre-read result to avoid a second read).
# 单文件对话框公共尾段（dxf 路由传入已读结果避免二次读盘）。
func _gpOpenSingle(gpRes: GPIOResult, gpPath: String) -> void:
	# Hand-off order matters: queue_free is DEFERRED to frame end, so the wizard still occupies root's single exclusive-child slot when the import dialog opens — release the slot first or the engine pops "parent window already has another exclusive child" (2026-12-18, user log).
	# 交接顺序关键：queue_free 是**帧末延迟**执行，导入对话框打开时向导仍占着 root 唯一的 exclusive 子窗口席位 —— 必须先释放席位，否则引擎报错（2026-12-18 用户日志）。
	exclusive = false
	# 刻意不写类型标注：不为可能永不打开的对话框在启动期解析子树（与宿主同一纪律）。
	# Deliberately UNTYPED: never resolve the dialog subtree at startup for a dialog the
	# user may never open (same discipline as the hosts).
	var gpDlg = (load("res://src/ui/dialogs/symbol_import_dialog.gd") as GDScript).gpOpen(
		gpOwner, gpRes.gpPayload as GPSymbolPackDraft, gpPath)
	if gpDlg != null:
		gpDlg.gpImported.connect(func(gpId: String) -> void: gpImported.emit(gpId))
	queue_free()


# ---------------------------------------------------------------------------
# T1 batch view / T1 批量视图
# ---------------------------------------------------------------------------

# Parse every SVG through io (per-entry failure codes — one bad file never drags down the
# batch), then show the contact sheet. / 每个 SVG 经 io 解析（逐条失败码，坏文件不拖垮整批）。
func _gpOpenBatch(gpPaths: PackedStringArray) -> void:
	_gpEntries.clear()
	var gpFailed: int = 0
	for gpP in gpPaths:
		if GPSymbolImportRoutes.gpKind(gpP) != "svg":
			continue
		var gpEntry: Dictionary = {
			"path": gpP, "draft": null, "error": "",
			"name": GPSymbolImportRoutes.gpStem(gpP), "category": "general", "status": null,
		}
		var gpRes: GPIOResult = GPSymbolPackImport.gpReadSource(gpP)
		if gpRes.gpIsOk():
			gpEntry["draft"] = gpRes.gpPayload
		else:
			gpEntry["error"] = gpRes.gpText(I18n.gpTr)
			gpFailed += 1
		_gpEntries.append(gpEntry)
	var gpNOk: int = _gpCountOk()
	var gpText: String = I18n.gpTr("wizard.batch_count") % (gpNOk + gpFailed)
	if gpFailed > 0:
		gpText += " · " + (I18n.gpTr("wizard.batch_fail") % gpFailed)
	_gpShowBatch(gpText)


# Library-DXF route: ONE pack of N block symbols -> per-block batch rows via core GPImportBatch.gpRowsFromPack (row shape identical to the SVG batch). / 图元库 DXF 路由：N 块合一包 -> 经 core 拆为逐块批行（行结构与 SVG 批量一致）。
func _gpOpenPackBatch(gpDraft: GPSymbolPackDraft, gpPath: String, gpDetail: String) -> void:
	_gpEntries.clear()
	for gpRow in GPImportBatch.gpRowsFromPack(gpDraft):
		gpRow["path"] = gpPath
		_gpEntries.append(gpRow)
	var gpText: String = I18n.gpTr("wizard.dxf_blocks") % _gpEntries.size()
	if gpDetail.begins_with("skips:") and gpDetail.trim_prefix("skips:").to_int() > 0:
		gpText += " · " + (I18n.gpTr("wizard.dxf_skips") % gpDetail.trim_prefix("skips:").to_int())
	_gpShowBatch(gpText)


# Shared batch tail: rebuild rows, switch to the batch view, sync the OK state and refit.
# 批量视图公共尾段：重建行、切批量视图、同步 OK 态并重新适配窗口。
func _gpShowBatch(gpCountText: String) -> void:
	_gpBuildRows()
	_gpDropView.visible = false
	(_gpBatchCount.get_parent() as VBoxContainer).visible = true
	_gpBatchCount.visible = true
	_gpOk.visible = true
	_gpOk.disabled = _gpCountSel() == 0
	_gpBatchCount.text = gpCountText
	GPWindowFit.gpPopupContentFitted(self, gpOwner, Vector2i(560, 480), Vector2i(780, 880))


func _gpBuildRows() -> void:
	for gpC in _gpRows.get_children():
		(gpC as Node).free()
	for gpE in _gpEntries:
		_gpRows.add_child(_gpBuildRow(gpE))


# One contact-sheet row: select checkbox + glyph preview + editable name + category select (+ failure code); a broken row cannot be selected, selection syncs the OK state.
# 联系表一行：勾选框 + 字形预览 + 可编辑名称 + 类别选择（+ 失败码）；坏行不可勾选，勾选联动 OK 态。
func _gpBuildRow(gpE: Dictionary) -> Control:
	var gpRow: HBoxContainer = HBoxContainer.new()
	gpRow.add_theme_constant_override("separation", 8)
	var gpSel: CheckBox = CheckBox.new()
	gpSel.button_pressed = bool(gpE.get("sel", true))
	gpSel.disabled = gpE["draft"] == null
	gpSel.toggled.connect(func(gpOn: bool) -> void:
		gpE["sel"] = gpOn
		_gpOk.disabled = _gpCountSel() == 0)
	gpRow.add_child(gpSel)
	var gpPanel: PanelContainer = PanelContainer.new()
	gpPanel.custom_minimum_size = GP_PREVIEW_SIZE
	gpRow.add_child(gpPanel)
	var gpPrev: Control = Control.new()
	gpPrev.custom_minimum_size = GP_PREVIEW_SIZE
	gpPrev.clip_contents = true
	gpPanel.add_child(gpPrev)
	var gpCol: VBoxContainer = VBoxContainer.new()
	gpCol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpCol.size_flags_vertical = Control.SIZE_FILL
	gpRow.add_child(gpCol)
	var gpStatus: Label = Label.new()
	gpE["status"] = gpStatus
	if gpE["draft"] != null:
		var gpDraft: GPSymbolPackDraft = gpE["draft"] as GPSymbolPackDraft
		gpPrev.draw.connect(func() -> void:
			_gpDrawGlyph(gpPrev, gpDraft, str(gpE.get("category", "general"))))
		var gpName: LineEdit = LineEdit.new()
		gpName.text = str(gpE.get("name", ""))
		gpName.text_changed.connect(func(gpT: String) -> void: gpE["name"] = gpT)
		gpCol.add_child(gpName)
		var gpCats: Array[String] = GPSymbolCategories.gpCategoryList()
		var gpCatBtn: OptionButton = OptionButton.new()
		for gpC in gpCats:
			gpCatBtn.add_item(I18n.gpTr(gpC))
		gpCatBtn.select(gpCats.find(str(gpE.get("category", "general"))))
		gpCatBtn.item_selected.connect(func(gpI: int) -> void:
			gpE["category"] = gpCats[gpI]
			gpPrev.queue_redraw())
		gpCol.add_child(gpCatBtn)
	else:
		gpPrev.draw.connect(func() -> void: _gpDrawBroken(gpPrev))
	gpStatus.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	gpStatus.add_theme_color_override("font_color", Color(0.85, 0.45, 0.2))
	if str(gpE.get("error", "")) != "":
		gpStatus.text = str(gpE.get("error"))
	gpRow.add_child(gpStatus)
	return gpRow


func _gpDrawGlyph(gpCtrl: Control, gpDraft: GPSymbolPackDraft, gpCat: String) -> void:
	# White plate: grey lines on the grey panel were unreadable (user report 2026-12-16).
	# 白底：灰底黑线无区分度（2026-12-16 用户报告）。
	gpCtrl.draw_rect(Rect2(Vector2.ZERO, gpCtrl.size), Color.WHITE, true)
	var gpRect: Rect2 = Rect2(Vector2.ZERO, gpCtrl.size).grow(-8.0)
	var gpFill: Color = GPSymbolPainter.gpCategoryColor(gpCat)
	GPSymbolPainter.gpDrawShape(gpCtrl, gpDraft.gpShape(), gpRect, gpFill,
		Color(0.12, 0.14, 0.18), 1.0)


func _gpDrawBroken(gpCtrl: Control) -> void:
	gpCtrl.draw_rect(Rect2(Vector2.ZERO, gpCtrl.size), Color(0.55, 0.2, 0.15, 0.25), true)


func _gpCountOk() -> int:
	var gpN: int = 0
	for gpE in _gpEntries:
		if gpE["draft"] != null:
			gpN += 1
	return gpN


# Valid AND selected entries only — what the confirm actually persists.
# 合法**且勾选**的条目 —— 确认真正落盘的范围。
func _gpCountSel() -> int:
	var gpN: int = 0
	for gpE in _gpEntries:
		if gpE["draft"] != null and bool(gpE.get("sel", true)):
			gpN += 1
	return gpN


# Every id that counts as taken: the live library plus every persisted user pack on disk.
# 视为已占的全部 id：活动图元库加上磁盘上每个持久化用户包。
func _gpTakenIds() -> Array[String]:
	var gpOut: Array[String] = GPSymbolLibrary.gpTakenIds()
	for gpPack in GPSymbolPackStore.gpReadAll():
		for gpSym in gpPack.gpSymbols:
			if not gpOut.has(gpSym.gpId):
				gpOut.append(gpSym.gpId)
	return gpOut


# Confirm: validate selected rows (DP-2 whole-pack block) -> atomic gpAllocateBatch per category -> canonicalize -> persist ONE pack (DP-1) -> register once -> re-emit and close.
# 确认：校验勾选行（DP-2 整包阻止）-> 按类别原子 gpAllocateBatch -> 归一 -> 单包落盘（DP-1）-> 一次性注册 -> 转发信号并体面关窗。
func _gpOnConfirm() -> void:
	if _gpClosing:
		return
	var gpOkEntries: Array[Dictionary] = []
	for gpE in _gpEntries:
		if gpE["draft"] != null and bool(gpE.get("sel", true)):
			gpOkEntries.append(gpE)
	if gpOkEntries.is_empty():
		return
	var gpTaken: Array[String] = _gpTakenIds()
	# Pass 1 — honest whole-pack validation (DP-2): empty names, in-batch duplicates and library clashes each mark their row red; nothing is written on any failure.
	# 第 1 遍 —— 诚实的整包校验（DP-2）：空名、批内重复与库中撞名各自标红；任一失败绝不写盘。
	var gpSeen: Dictionary = {}
	var gpBlocked: bool = false
	for gpE in gpOkEntries:
		var gpName: String = str(gpE.get("name", "")).strip_edges()
		gpE["name"] = gpName
		var gpCat: String = str(gpE.get("category", "general"))
		var gpStatus: Label = gpE.get("status") as Label
		if gpName == "":
			gpStatus.text = I18n.gpTr("symbol_import.name_empty")
			gpBlocked = true
		elif gpSeen.has("%s|%s" % [gpName, gpCat]) \
				or GPSymbolLibrary.gpFindByNameAndCategory(gpName, gpCat) != null:
			gpStatus.text = I18n.gpTr("symbol_import.name_exists")
			gpBlocked = true
		else:
			gpSeen["%s|%s" % [gpName, gpCat]] = true
			gpStatus.text = ""
	if gpBlocked:
		_gpHint.text = I18n.gpTr("wizard.conflict_blocked")
		return
	# Pass 2+3 (data pipeline) live in GPImportBatch (core): ONE atomic gpAllocateBatch call per category group, defs canonicalized before anything touches disk or the library.
	# 第 2+3 遍（数据管线）在 GPImportBatch（core）：每类别**一次**原子 gpAllocateBatch，裸 def 在触碰磁盘或图元库**之前**归一。
	var gpBatch: Dictionary = GPImportBatch.gpBuildBatch(gpOkEntries, gpTaken)
	var gpCanons: Array[GPSymbolDef] = []
	for gpC in gpBatch.get("canons") as Array:
		gpCanons.append(gpC as GPSymbolDef)
	var gpFirstId: String = str(gpBatch.get("first_id"))
	# Persist the whole batch as ONE pack (DP-1) and register once. / 整批落为**单包**（DP-1）
	# 并一次性注册。
	var gpFilePack: GPSymbolPack = GPSymbolPack.new()
	gpFilePack.gpPackId = "user_%s" % gpFirstId
	gpFilePack.gpName = str(gpBatch.get("pack_name"))
	gpFilePack.gpVersion = "1.0"
	for gpC in gpCanons:
		gpFilePack.gpSymbols.append(gpC)
	var gpRes: GPIOResult = GPSymbolPackImport.gpPersistMulti(gpFilePack.gpToDict())
	if not gpRes.gpIsOk():
		_gpHint.text = gpRes.gpText(I18n.gpTr)
		return
	GPSymbolLibrary.gpRegisterDefs(gpCanons)
	gpImported.emit(gpFirstId)
	# W20 stage 1: the first successful import unlocks the "first import" milestone card; no shell host here -> Settings-only persistence, honest. / W20 阶段 1：首次成功导入解锁「首导」成就卡；此处无外壳宿主 -> 仅 Settings 持久化，诚实。
	GPKnowledgeMilestones.gpUnlock(GPKnowledgeMilestones.GP_M_IMPORT)
	# Delayed close: one honest beat before the window goes away (same as the single dialog). / 延迟关窗：窗口消失前一个如实的瞬间（与单文件对话框一致）。
	_gpClosing = true
	_gpOk.disabled = true
	_gpHint.text = I18n.gpTr("wizard.batch_done") % gpCanons.size()
	await get_tree().create_timer(1.2).timeout
	queue_free()


func _gpOnCancel() -> void:
	if _gpClosing:
		return
	gpCancelled.emit()
	queue_free()
