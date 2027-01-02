class_name GPProjectManager
extends Control

# The project manager MAIN SCREEN (W13 feedback 2026-11-09): Godot-PM layout adapted to P&ID; at boot the manager IS the app (boot_root.gpEnterManager); opening a project swaps in the editor. LAYOUT: top = brand + tabs + session chip (W16n); toolbar = 创建/导入/扫描/筛选/排序; body = cards (scan ∪ recents) + rail; bottom = scan dir + honest count. / 项目管理器**主屏**（W13 实机反馈 2026-11-09）：Godot 管理器布局适配 P&ID；启动时管理器**就是**应用；打开工程换入编辑器。布局：顶栏＝品牌＋Tab＋会话铭牌；工具栏＝创建/导入/扫描/筛选/排序；主体＝卡片＋动作栏；底栏＝扫描目录＋如实计数。

signal gp_open_project_requested(gpArchivePath: String)

const GP_SORT_RECENT: String = "recent"
const GP_SORT_NAME: String = "name"

var gpEntries: Array[Dictionary] = []
var gpSelectedPath: String = ""
var gpSortMode: String = GP_SORT_RECENT
var gpFilterText: String = ""

var gpCardsBox: VBoxContainer
var gpFilterEdit: LineEdit
var gpDirLabel: Label
var gpCountLabel: Label
var gpSideOpenBtn: Button
var gpSideRenameBtn: Button
var gpSideRevealBtn: Button
var gpSideDeleteBtn: Button
var gpSideIdentityBtn: Button
var gpSessionChip: GPManagerSessionChip
var gpSaveDialog: FileDialog
var gpOpenDialog: FileDialog
# Web-only browser picker (import + web create); created lazily on first use. / 仅 Web 用的浏览器选择器（导入 + Web 创建）；首次使用时惰性创建。
var gpWeb: GPWebTransfer = null
var gpRenameDialog: AcceptDialog
var gpRenameEdit: LineEdit
var gpDeleteDialog: ConfirmationDialog
var gpCtxMenu: PopupMenu
# Locale bindings for static texts: {node, prop, key, suffix?}. / 静态文案的语言绑定：{node, prop, key, suffix?}。
var gpTextBindings: Array[Dictionary] = []


func _ready() -> void:
	# set_anchors_AND_OFFSETS_preset: anchors alone keep a fresh control at 0x0 — content piles up min-size top-left (W13 on-device bug). / set_anchors_AND_OFFSETS_preset：只设锚点时新控件仍是 0 尺寸，内容按最小尺寸堆在左上角（W13 实机缺陷）。
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_gpBuildUi()
	gpApplyStaticTexts()
	gpRefreshCards()
	I18n.gpLocaleChanged.connect(_gpOnLocaleChanged)


# Paint the chrome background, same tone family as the editor shell. / 画 chrome 背景，与编辑器外壳同一色调族。
func _draw() -> void:
	GPChromeStyle.gpDraw(self, GPChromeStyle.GP_CHROME_BG, 0)


func _gpBuildUi() -> void:
	var gpMargin: MarginContainer = MarginContainer.new()
	gpMargin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gpMargin.add_theme_constant_override("margin_left", 24)
	gpMargin.add_theme_constant_override("margin_right", 24)
	gpMargin.add_theme_constant_override("margin_top", 12)
	gpMargin.add_theme_constant_override("margin_bottom", 10)
	add_child(gpMargin)
	var gpRoot: VBoxContainer = VBoxContainer.new()
	gpRoot.add_theme_constant_override("separation", 10)
	gpMargin.add_child(gpRoot)
	# --- top bar: brand + section tabs / 顶栏：品牌 + 分区 Tab ---
	var gpTop: HBoxContainer = HBoxContainer.new()
	gpTop.add_theme_constant_override("separation", 24)
	gpRoot.add_child(gpTop)
	var gpBrand: Label = Label.new()
	gpBrand.text = "G-PID"
	gpBrand.add_theme_font_size_override("font_size", 20)
	gpTop.add_child(gpBrand)
	var gpTopSpacer: Control = Control.new()
	gpTopSpacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpTop.add_child(gpTopSpacer)
	gpTop.add_child(_gpTabLabel("pc.tab_projects", true, ""))
	gpTop.add_child(_gpTabLabel("pc.tab_assets", false, " · W21+"))
	# W16n: the manager session chip — the list finally shows WHO is signed in; sign-out lands the honest status line. / 管理器会话铭牌 —— 列表终于显示「谁在登录态」；退出登录如实上状态行。
	gpSessionChip = GPManagerSessionChip.new()
	gpTop.add_child(gpSessionChip)
	gpSessionChip.gp_signed_out.connect(_gpOnSignedOut)
	# --- toolbar: create / import / scan / filter / sort / 工具栏：创建/导入/扫描/筛选/排序 ---
	var gpBar: HBoxContainer = HBoxContainer.new()
	gpBar.add_theme_constant_override("separation", 8)
	gpRoot.add_child(gpBar)
	var gpCreateBtn: Button = Button.new()
	gpCreateBtn.pressed.connect(_gpOnNewProject)
	gpCreateBtn.disabled = not GPPermissions.gpCanCreateProject()
	gpBar.add_child(gpCreateBtn)
	gpTextBindings.append({"node": gpCreateBtn, "prop": "text", "key": "pc.create"})
	gpTextBindings.append({"node": gpCreateBtn, "prop": "tooltip_text", "key": "pc.create_tip"})
	var gpImportBtn: Button = Button.new()
	gpImportBtn.pressed.connect(_gpOnImportProject)
	gpImportBtn.disabled = not GPPermissions.gpCanCreateProject()
	gpBar.add_child(gpImportBtn)
	gpTextBindings.append({"node": gpImportBtn, "prop": "text", "key": "pc.import"})
	gpTextBindings.append({"node": gpImportBtn, "prop": "tooltip_text", "key": "pc.import_tip"})
	# W17 D3 (ADR-51 D7) import entry + ADR-54 revision codex entry: self-contained subclasses, one-line mounts. / W17 D3（ADR-51 D7）导入入口 + ADR-54 修订图鉴入口：自包含子类，各一行挂载。
	gpBar.add_child(GPManagerSymbolImportEntry.new())
	gpBar.add_child(GPManagerKnowledgeEntry.new())
	gpBar.add_child(GPManagerAtelierEntry.new())  # ADR-55 1A atelier tile / 工坊入口
	var gpScanBtn: Button = Button.new()
	gpScanBtn.pressed.connect(gpRefreshCards)
	gpBar.add_child(gpScanBtn)
	gpTextBindings.append({"node": gpScanBtn, "prop": "text", "key": "pc.scan"})
	gpFilterEdit = LineEdit.new()
	gpFilterEdit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpFilterEdit.text_changed.connect(_gpOnFilterChanged)
	gpBar.add_child(gpFilterEdit)
	gpTextBindings.append({"node": gpFilterEdit, "prop": "placeholder_text", "key": "pc.filter_ph"})
	var gpSortLbl: Label = Label.new()
	gpBar.add_child(gpSortLbl)
	gpTextBindings.append({"node": gpSortLbl, "prop": "text", "key": "pc.sort"})
	var gpSortOpt: OptionButton = OptionButton.new()
	gpSortOpt.add_item(I18n.gpTr("pc.sort_recent"), 0)
	gpSortOpt.add_item(I18n.gpTr("pc.sort_name"), 1)
	gpSortOpt.item_selected.connect(_gpOnSortChanged)
	gpBar.add_child(gpSortOpt)
	# --- body: card list + action rail / 主体：卡片列表 + 动作栏 ---
	var gpBody: HSplitContainer = HSplitContainer.new()
	gpBody.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gpBody.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpBody.split_offset = -190
	gpBody.add_theme_constant_override("separation", 12)
	gpRoot.add_child(gpBody)
	var gpScroll: ScrollContainer = ScrollContainer.new()
	gpScroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpScroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gpScroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	gpBody.add_child(gpScroll)
	gpCardsBox = VBoxContainer.new()
	gpCardsBox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpCardsBox.add_theme_constant_override("separation", 6)
	gpScroll.add_child(gpCardsBox)
	var gpRail: VBoxContainer = VBoxContainer.new()
	gpRail.custom_minimum_size = Vector2(170, 0)
	gpRail.add_theme_constant_override("separation", 8)
	gpBody.add_child(gpRail)
	gpSideOpenBtn = Button.new()
	gpSideOpenBtn.pressed.connect(_gpOnOpenSelected)
	gpRail.add_child(gpSideOpenBtn)
	gpTextBindings.append({"node": gpSideOpenBtn, "prop": "text", "key": "pc.open_draw"})
	gpSideRenameBtn = Button.new()
	gpSideRenameBtn.pressed.connect(_gpOnRenameSelected)
	gpRail.add_child(gpSideRenameBtn)
	gpTextBindings.append({"node": gpSideRenameBtn, "prop": "text", "key": "pc.rename"})
	gpSideRevealBtn = Button.new()
	gpSideRevealBtn.pressed.connect(_gpOnRevealSelected)
	gpRail.add_child(gpSideRevealBtn)
	gpTextBindings.append({"node": gpSideRevealBtn, "prop": "text", "key": "pc.reveal"})
	# W14 T4b: identity entry on the SELECTED archive — the panel reads/edits its plaintext header, rides _gpSetRailEnabled like siblings (2026-11-18 fix: a self-lit button + silent return was "click does nothing"). / 身份入口作用于**选中**存档：面板读写明文头部；随兄弟按钮走选中联动（自亮+静默返回＝「点了没反应」已修）。
	gpSideIdentityBtn = Button.new()
	gpSideIdentityBtn.pressed.connect(_gpOnIdentitySelected)
	gpRail.add_child(gpSideIdentityBtn)
	gpTextBindings.append({"node": gpSideIdentityBtn, "prop": "text", "key": "pc.identity"})
	# Delete = destructive on user data: own button + context entry. / 删除＝对用户数据的破坏性动作：独立按钮 + 右键项。
	gpSideDeleteBtn = Button.new()
	gpSideDeleteBtn.pressed.connect(_gpOnDeleteSelected)
	gpRail.add_child(gpSideDeleteBtn)
	gpTextBindings.append({"node": gpSideDeleteBtn, "prop": "text", "key": "pc.delete"})
	gpTextBindings.append({"node": gpSideDeleteBtn, "prop": "tooltip_text", "key": "pc.delete_tip"})
	# Reserved slot for the future project-operations entry (A10). / 预留槽位：将来的项目运营管理入口（A10）。
	var gpRailSpacer: Control = Control.new()
	gpRailSpacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gpRail.add_child(gpRailSpacer)
	_gpSetRailEnabled(false)
	# --- bottom bar: scan dir + count / 底栏：扫描目录 + 计数 ---
	var gpBottom: HBoxContainer = HBoxContainer.new()
	gpBottom.add_theme_constant_override("separation", 12)
	gpRoot.add_child(gpBottom)
	gpDirLabel = Label.new()
	gpDirLabel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpDirLabel.clip_text = true
	gpDirLabel.modulate = Color(1, 1, 1, 0.55)
	gpDirLabel.add_theme_font_size_override("font_size", 11)
	gpBottom.add_child(gpDirLabel)
	gpCountLabel = Label.new()
	gpCountLabel.modulate = Color(1, 1, 1, 0.6)
	gpCountLabel.add_theme_font_size_override("font_size", 11)
	gpBottom.add_child(gpCountLabel)


func _gpTabLabel(gpKey: String, gpActive: bool, gpSuffix: String) -> Label:
	var gpLbl: Label = Label.new()
	gpLbl.add_theme_font_size_override("font_size", 15)
	if not gpActive:
		gpLbl.modulate = Color(1, 1, 1, 0.4)
	gpTextBindings.append({"node": gpLbl, "prop": "text", "key": gpKey, "suffix": gpSuffix})
	return gpLbl


# Batch-apply every bound static text from the active locale. / 按当前语言批刷所有绑定的静态文案。
func gpApplyStaticTexts() -> void:
	for gpBind in gpTextBindings:
		var gpText: String = I18n.gpTr(str(gpBind.get("key", "")))
		var gpSuffix: String = str(gpBind.get("suffix", ""))
		gpBind.get("node").set(str(gpBind.get("prop", "text")), gpText + gpSuffix)


func _gpOnLocaleChanged(_gpLocale: String) -> void:
	gpApplyStaticTexts()
	gpRefreshCards()
	gpSessionChip.gpRefresh()


# W16n sign-out: surface it on the honest status line. / W16n 退出登录：如实上状态行。
func _gpOnSignedOut() -> void:
	gpCountLabel.text = I18n.gpTr("identity.logged_out")


# ==================== list rebuild / 列表重建 ====================

# Rebuild the cards: scan ∪ recents -> filter -> sort; corrupt archives still get a card — hiding a broken archive is the worse failure. / 重建卡片：扫描 ∪ 最近 -> 筛选 -> 排序；坏档同样出卡 —— 把坏档藏起来才是更糟的失败。
func gpRefreshCards() -> void:
	gpEntries = GPProjectLibrary.gpMergeProjectLists(
		GPProjectLibrary.gpScanDirectory(GPProjectLibrary.gpDefaultScanDir()),
		GPProjectLibrary.gpRecentLoad())
	for gpChild in gpCardsBox.get_children():
		gpChild.queue_free()
	if gpDirLabel != null:
		gpDirLabel.text = I18n.gpTr("pc.scan_dir") % GPProjectLibrary.gpDefaultScanDir()
	var gpShown: Array[Dictionary] = _gpFilteredEntries()
	if gpShown.is_empty():
		var gpEmpty: Label = Label.new()
		gpEmpty.text = I18n.gpTr("pc.empty")
		gpEmpty.modulate = Color(1, 1, 1, 0.5)
		gpCardsBox.add_child(gpEmpty)
	else:
		for gpEntry in gpShown:
			var gpPath: String = str(gpEntry.get("path", ""))
			var gpMeta: Dictionary = GPProjectLibrary.gpPeekMeta(gpPath)
			var gpCard: GPProjectCard = GPProjectCard.new()
			gpCard.gpPopulate(GPProjectCard.gpAssembleData(gpEntry, gpMeta))
			gpCard.gpSetSelected(gpPath == gpSelectedPath)
			gpCard.gp_selected.connect(gpOnCardSelected)
			gpCard.gp_open_requested.connect(gpOnCardOpen)
			gpCard.gp_context_requested.connect(gpOnCardContext)
			gpCardsBox.add_child(gpCard)
	if gpCountLabel != null:
		gpCountLabel.text = I18n.gpTr("pc.status_count") % [gpShown.size(), gpEntries.size()]


# Filter (title / file name / path contains), case-insensitive. / 筛选（标题 / 文件名 / 路径包含），不分大小写。
func _gpFilteredEntries() -> Array[Dictionary]:
	var gpOut: Array[Dictionary] = []
	var gpNeedle: String = gpFilterText.to_lower()
	for gpEntry in gpEntries:
		if gpNeedle.is_empty():
			gpOut.append(gpEntry)
			continue
		var gpHaystack: String = ("%s %s %s" % [
			str(gpEntry.get("file_name", "")), str(gpEntry.get("path", "")),
			str(GPProjectLibrary.gpPeekMeta(str(gpEntry.get("path", ""))).get("title", "")),
		]).to_lower()
		if gpHaystack.contains(gpNeedle):
			gpOut.append(gpEntry)
	if gpSortMode == GP_SORT_NAME:
		gpOut.sort_custom(func(gpA: Dictionary, gpB: Dictionary) -> bool:
			return str(gpA.get("file_name", "")).to_lower() < str(gpB.get("file_name", "")).to_lower())
	return gpOut


func _gpOnFilterChanged(gpText: String) -> void:
	gpFilterText = gpText
	gpRefreshCards()


func _gpOnSortChanged(gpIdx: int) -> void:
	gpSortMode = GP_SORT_RECENT if gpIdx == 0 else GP_SORT_NAME
	gpRefreshCards()


# ==================== selection & actions / 选中与动作 ====================

func gpOnCardSelected(gpPath: String) -> void:
	gpSelectedPath = gpPath
	for gpChild in gpCardsBox.get_children():
		var gpCard := gpChild as GPProjectCard
		if gpCard != null:
			gpCard.gpSetSelected(str(gpCard.gpPath) == gpPath)
	_gpSetRailEnabled(true)


func _gpSetRailEnabled(gpOn: bool) -> void:
	gpSideOpenBtn.disabled = not gpOn
	# Rename/Delete are permission-gated mutations: a button may be enabled by selection but disabled by the gate (the real permission system only edits GPPermissions). / 改名/删除是受权限闸管控的变更动作：选中让它可用，闸门可以让它不可用（真正的权限系统落地时只改 GPPermissions）。
	gpSideRenameBtn.disabled = not gpOn or not GPPermissions.gpCanRenameProject()
	gpSideRevealBtn.disabled = not gpOn
	gpSideDeleteBtn.disabled = not gpOn or not GPPermissions.gpCanDeleteProject()
	gpSideIdentityBtn.disabled = not gpOn or not GPPermissions.gpCanManageMembers()


func gpOnCardOpen(gpPath: String) -> void:
	if gpPath.is_empty():
		return
	gp_open_project_requested.emit(gpPath)


func _gpOnOpenSelected() -> void:
	gpOnCardOpen(gpSelectedPath)


# W14 T4b: identity entry on the SELECTED archive; rides _gpSetRailEnabled like siblings. / W14 T4b：身份入口作用于**选中**存档；随兄弟按钮走选中联动。
func _gpOnIdentitySelected() -> void:
	if gpSelectedPath.is_empty():
		return
	var gpPanel: GPIdentityPanel = GPIdentityPanel.new()
	gpPanel.gpSetup(gpSelectedPath)
	add_child(gpPanel)
	gpPanel.popup_centered(Vector2i(580, 440))


# Rename: dialog collects the new name; the io layer rewrites the archive in place; failures surface on the count label. / 重命名：对话框收新名；io 层原地改写存档；失败如实显示在计数标签。
func _gpOnRenameSelected() -> void:
	if _gpRefuseIfDenied(GPPermissions.gpCanRenameProject()):
		return
	if gpSelectedPath.is_empty():
		return
	if gpRenameDialog == null:
		gpRenameDialog = AcceptDialog.new()
		gpRenameDialog.ok_button_text = I18n.gpTr("pc.rename_ok")
		gpRenameDialog.confirmed.connect(_gpOnRenameConfirmed)
		gpRenameEdit = LineEdit.new()
		gpRenameEdit.custom_minimum_size = Vector2(320, 0)
		gpRenameDialog.add_child(gpRenameEdit)
		add_child(gpRenameDialog)
	gpRenameDialog.title = I18n.gpTr("pc.rename_title")
	gpRenameEdit.text = GPProjectLibrary.gpPeekMeta(gpSelectedPath).get("title", "")
	gpRenameDialog.popup_centered()


func _gpOnRenameConfirmed() -> void:
	# W16p drop-the-key collides with W16 transparent rename — the bridge unlocks inline on the lock denial, retries, and re-locks. / W16p 落锁与 W16 透明改名相撞 —— 桥在锁定拒绝时内联解锁、重试、再落锁。
	GPRenameUnlockBridge.gpTry(gpCountLabel, self, gpSelectedPath, gpRenameEdit.text,
		gpRefreshCards)


func _gpOnRevealSelected() -> void:
	if not gpSelectedPath.is_empty():
		OS.shell_show_in_file_manager(gpSelectedPath)


# ==================== context menu & delete / 右键菜单与删除（W13 反馈 2026-11-11） ====================

# Card popup lives on the manager (cards are short-lived); items are built at popup time so a locale switch between refreshes still reads correctly. / 卡片右键弹窗住管理器层（卡片短命）；菜单项弹出时构建 —— 刷新间切语言也正确。
func gpOnCardContext(gpPath: String, gpScreenPos: Vector2) -> void:
	if gpPath.is_empty():
		return
	if gpCtxMenu == null:
		gpCtxMenu = PopupMenu.new()
		gpCtxMenu.id_pressed.connect(_gpOnCtxItem)
		add_child(gpCtxMenu)
	gpCtxMenu.clear()
	gpCtxMenu.add_item(I18n.gpTr("pc.ctx_open"), 0)
	gpCtxMenu.add_item(I18n.gpTr("pc.ctx_rename"), 1)
	gpCtxMenu.add_item(I18n.gpTr("pc.ctx_reveal"), 2)
	gpCtxMenu.add_separator()
	gpCtxMenu.add_item(I18n.gpTr("pc.ctx_delete"), 3)
	# popup() takes a Rect2i, not a point: set the window position, then show. / popup() 吃 Rect2i 不吃点：先设窗口位置，再弹出。
	gpCtxMenu.position = gpScreenPos
	gpCtxMenu.popup()


func _gpOnCtxItem(gpId: int) -> void:
	match gpId:
		0: gpOnCardOpen(gpSelectedPath)
		1: _gpOnRenameSelected()
		2: _gpOnRevealSelected()
		3: _gpOnDeleteSelected()


# Honest refusal line shared by all gated entries; today never taken (every gate returns true) — reverse-verification tests flip gpForceDeny to prove the wiring is live. / 所有受闸入口共用的诚实拒绝行；今天永不触发（每道闸都放行）——反向验证测试翻转 gpForceDeny 证明接线是活的。
func _gpRefuseIfDenied(gpAllowed: bool) -> bool:
	if gpAllowed:
		return false
	gpCountLabel.text = I18n.gpTr("pc.denied")
	return true


# Delete: confirm, then hand the file to the io layer (trash by default); the io result surfaces on the honest status line, refresh on success only. / 删除：确认后交 io 层执行（默认入废纸篓）；io 结果如实上状态行，仅成功后刷新。
func _gpOnDeleteSelected() -> void:
	if _gpRefuseIfDenied(GPPermissions.gpCanDeleteProject()):
		return
	if gpSelectedPath.is_empty():
		return
	if gpDeleteDialog == null:
		gpDeleteDialog = ConfirmationDialog.new()
		gpDeleteDialog.ok_button_text = I18n.gpTr("pc.delete_ok")
		gpDeleteDialog.cancel_button_text = I18n.gpTr("pc.delete_cancel")
		gpDeleteDialog.confirmed.connect(_gpOnDeleteConfirmed)
		add_child(gpDeleteDialog)
	gpDeleteDialog.title = I18n.gpTr("pc.delete_title")
	var gpName: String = str(GPProjectLibrary.gpPeekMeta(gpSelectedPath).get("title", ""))
	if gpName.is_empty():
		gpName = gpSelectedPath.get_file()
	gpDeleteDialog.dialog_text = I18n.gpTr("pc.delete_body") % gpName
	gpDeleteDialog.popup_centered()


func _gpOnDeleteConfirmed() -> void:
	var gpRes: GPIOResult = GPProjectLibrary.gpDeleteArchiveV4(gpSelectedPath)
	gpCountLabel.text = gpRes.gpText(I18n.gpTr)
	if gpRes.gpOk:
		GPWebMirror.gpDropFile(gpSelectedPath) # the mirror must not resurrect it. / 镜像不得让它复活。
		gpSelectedPath = ""
		gpRefreshCards()


# ==================== create & import / 新建与导入 ====================

# New project: pick a save path, then create + open. The FileDialog only PICKS a path (ui is allowed); the file is written by the io layer (gpCreateArchiveV4). Web: Chromium's FS Access API pops the NATIVE save panel writing the REAL local file (the archive's canonical copy still lives in user:// — IndexedDB, and later saves keep syncing to it); browsers without the API degrade to the user:// dialog. / 新建工程：选保存路径，然后创建 + 打开。FileDialog 只负责**选路径**（ui 允许）；文件由 io 层写出（gpCreateArchiveV4）。Web：Chromium 的 FS Access API 弹**原生**保存面板写**真实本地文件**（存档正本仍在 user:// —— IndexedDB，后续保存持续同步）；不支持该 API 的浏览器退化 user:// 对话框。
func _gpOnNewProject() -> void:
	if _gpRefuseIfDenied(GPPermissions.gpCanCreateProject()):
		return
	if GPWebTransfer.gpIsWeb() and GPWebTransfer.gpFsSaveAvailable():
		_gpEnsureWeb().gpFsPickAndCreate("untitled.pid.json", ".json")
		return
	_gpPopupSaveDialog()


# Shared save-dialog tail (desktop create + web degrade): on web it lands in the user:// (IndexedDB) virtual FS. / 共用保存对话框尾段（桌面创建 + Web 退化）：Web 上落在 user://（IndexedDB）虚拟目录。
func _gpPopupSaveDialog() -> void:
	if gpSaveDialog == null:
		gpSaveDialog = FileDialog.new()
		gpSaveDialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
		gpSaveDialog.access = FileDialog.ACCESS_FILESYSTEM
		gpSaveDialog.filters = PackedStringArray(["*.pid.json"])
		gpSaveDialog.current_dir = GPProjectLibrary.gpDefaultScanDir()
		gpSaveDialog.file_selected.connect(_gpOnNewPathSelected)
		add_child(gpSaveDialog)
	gpSaveDialog.popup_centered(Vector2i(720, 480))


# The panel returned a handle (the user may have renamed the file — the final name rules): create the canonical copy under user://, open it, then stream the bytes to the real local file; the JS write rides a window global, so the scene swap freeing the manager cannot abort it. / 面板返回句柄（用户可能已改名——以最终名为准）：先在 user:// 建正本并打开，再把字节流到真实本地文件；JS 写走 window 全局，场景切换释放管理器也不会中断落盘。
func _gpOnFsCreated(gpName: String) -> void:
	var gpPath: String = "user://" + GPWebTransfer.gpSanitizeName(gpName)
	var gpCreate: GPIOResult = GPProjectLibrary.gpCreateArchiveV4(gpPath, gpPath.get_file().trim_suffix(GPProjectLibrary.GP_ARCHIVE_SUFFIX))
	if not gpCreate.gpOk:
		gpCountLabel.text = gpCreate.gpText(I18n.gpTr)
		return
	GPWebMirror.gpMirrorFile(gpPath) # survive refresh. / 刷新后存活。
	gpSelectedPath = gpPath
	gpRefreshCards()
	gpWeb.gpFsWriteStaged(gpPath)
	gpOnCardOpen(gpPath)


# FS Access failed: cancel is silent; anything else reports honestly and degrades to the user:// dialog. / FS Access 失败：取消静默；其余如实上报并退化 user:// 对话框。
func _gpOnWebCreateFail(gpReason: String) -> void:
	if gpReason == "cancelled":
		return
	gpCountLabel.text = I18n.gpTr("status.web_pick_failed") % [gpReason]
	_gpPopupSaveDialog()


func _gpOnNewPathSelected(gpPath: String) -> void:
	# Web: collapse the IDBFS mount spelling (/home/web_user/...) to user:// — one spelling for every writer. / Web：把 IDBFS 挂载拼写（/home/web_user/...）收敛为 user:// —— 所有写方只认一种拼写。
	gpPath = GPWebTransfer.gpToStagedPath(gpPath)
	var gpCreate: GPIOResult = GPProjectLibrary.gpCreateArchiveV4(
		gpPath, gpPath.get_file().trim_suffix(GPProjectLibrary.GP_ARCHIVE_SUFFIX))
	if not gpCreate.gpOk:
		gpCountLabel.text = gpCreate.gpText(I18n.gpTr)
		return
	GPWebMirror.gpMirrorFile(gpPath) # survive refresh. / 刷新后存活。
	gpSelectedPath = gpPath
	gpRefreshCards()
	gpOnCardOpen(gpPath)


# Import: an existing archive joins the list via the recent store — the file itself is not copied nor opened (Godot semantics: import registers). / 导入：既有存档经最近列表进入本列表 —— 文件既不复制也不打开（Godot 语义：导入＝登记）。
func _gpOnImportProject() -> void:
	if _gpRefuseIfDenied(GPPermissions.gpCanCreateProject()):
		return
	# Web: FileAccess cannot reach real disk — the browser picker (READ-ONLY local access) stages the pick into user:// (IndexedDB), then the same registration runs. / Web：FileAccess 摸不到真实磁盘 —— 浏览器选择器（本地只读入口）把选中文件暂存进 user://（IndexedDB），随后沿用同一登记路径。
	if GPWebTransfer.gpIsWeb():
		_gpEnsureWeb().gpPickAndStage(PackedStringArray([".pid.json"]))
		return
	if gpOpenDialog == null:
		gpOpenDialog = FileDialog.new()
		gpOpenDialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		gpOpenDialog.access = FileDialog.ACCESS_FILESYSTEM
		gpOpenDialog.filters = PackedStringArray(["*.pid.json"])
		gpOpenDialog.file_selected.connect(_gpOnImportPathSelected)
		add_child(gpOpenDialog)
	gpOpenDialog.popup_centered(Vector2i(720, 480))


# Lazy web channel (import staging, pick failures, FS Access signals all land here). / 惰性 Web 通道（导入暂存、选择失败、FS Access 信号均汇于此）。
func _gpEnsureWeb() -> GPWebTransfer:
	if gpWeb == null:
		gpWeb = GPWebTransfer.new()
		gpWeb.gpStaged.connect(_gpOnImportPathSelected)
		gpWeb.gpPickFailed.connect(func(gpR: String) -> void: gpCountLabel.text = I18n.gpTr("status.web_pick_failed") % [gpR])
		gpWeb.gpFsOpened.connect(_gpOnFsCreated)
		gpWeb.gpFsSaveFailed.connect(_gpOnWebCreateFail)
	return gpWeb


func _gpOnImportPathSelected(gpPath: String) -> void:
	GPProjectLibrary.gpRecentTouch(gpPath)
	gpSelectedPath = gpPath
	gpRefreshCards()
