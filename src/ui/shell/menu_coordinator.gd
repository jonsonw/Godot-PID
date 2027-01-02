class_name GPMenuCoordinator
extends RefCounted
# Copyright © 2026 Jonson Wang
# Menu dispatch, undo/redo and the settings dialog; file actions are forwarded to GPFileCoordinator
# 菜单分发、撤销/重做与设置对话框；文件类动作转发给 GPFileCoordinator
#
# WHY THIS EXISTS / 为何存在：
# GPMainWindow was carrying many unrelated responsibilities in one file; this coordinator
# owns the "Menu dispatch, undo/redo and the settings dialog" use case end to end, so the root keeps only assembly — the sibling relays live in the GPShellHost contract.
# GPMainWindow 曾把多类互不相关的职责压在同一文件里；本协调者端到端接管「菜单分发、撤销/重做与设置对话框；文件类动作转发给 GPFileCoordinator」这一用例，
# 使根类只保留装配 —— 兄弟中继已在 GPShellHost 契约里。
#
# Interaction / 交互方式：
# - the root creates this coordinator and injects itself as gpHost (composition root);
# 根类创建本协调者并把自身注入为 gpHost（组合根装配）；
# - the root forwards menu / toolbar actions here, never the other way round — this class
# does not reach back into menus or the ribbon;
# 根类把菜单/工具栏动作转发到此处，绝不反向 —— 本类不回指菜单或 Ribbon；
# - UI refresh goes through gpHost.gpSetState() / the docks the root owns.
# UI 刷新经由 gpHost.gpSetState() 及根类持有的停靠栏完成。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# The SHELL CONTRACT, not the scene root: this type declares every member a coordinator
# may touch, so an undeclared reach is a parse error at gate 5 instead of a code review miss.
# **外壳契约**，而非场景根类：该类型声明了协调者可以触碰的每个成员，故未声明的伸手在门 5
# 就是解析错误，而不是评审疏忽。
var gpHost: GPShellHost = null

# The command palette (W19), created lazily on first Ctrl+K / menu use. Lives in the
# coordinator — the SAME owner that holds the dispatch funnel it plugs into — so the
# frozen, budgeted main_window stays untouched.
# 命令面板（W19），首次 Ctrl+K / 菜单触发时惰性创建。住在协调者里 —— 即它所接入的
# **分发漏斗的同一持有者** —— 使带预算的冻结 main_window 零改动。
var _gpPalette: GPCommandPalette = null


func gpToggleCommandPalette() -> void:
	if _gpPalette == null:
		_gpPalette = GPCommandPalette.new()
		# ADR-48 X-key rule: connect close_requested IMMEDIATELY. / ADR-48 X 键铁律：创建后立即连接。
		_gpPalette.close_requested.connect(func() -> void: _gpPalette.hide())
		# One dispatch funnel: a palette pick re-enters gpOnMenu like a menu click. 分发单一漏斗。
		_gpPalette.gpActionPicked.connect(gpOnMenu)
		# THE action pool: flatten GP_MENUS once. HEADLESS TRAP (W19): the suite injected its
		# own pool, so a missing call here was invisible at gate time and the palette opened
		# EMPTY in the app. / **动作池本体**：拍平 GP_MENUS 一次。headless 陷阱（W19 真机发现）：
		# 测试注入自己造的池，故此处漏调门禁期不可见，而应用里面板打开是**空的**。
		_gpPalette.gpSetActions(GPCommandPalette.gpFlattenMenus(GPPIDMenuBar.GP_MENUS))
		_gpPalette.gpBuild()
		gpHost.add_child(_gpPalette)
	if _gpPalette.visible:
		_gpPalette.hide()
		return
	_gpPalette.gpOpen()


func gpDeleteSelected() -> void:
	var gpCanvas: GPCanvas2D = gpHost.gpActiveCanvas()
	if gpCanvas == null:
		return
	gpCanvas.gpDeleteSelection()


	# ============================ state helper / 状态栏辅助 ============================
	# Set the status bar text by i18n key and optional format arguments. / 通过 i18n 键与可选格式化参数设置状态栏文本。

# Menu 格式 / 图框样式…: open the drawing-frame + title-block editor for the active sheet.
# 菜单「格式 / 图框样式…」：打开活动图纸的图框 + 标题栏编辑器。
# The script is loaded lazily (not `preload`, not a typed reference) so the dialog's class
# never enters the startup dependency graph — the same reason gpOpenSettings() loads its
# scene dynamically.
# 脚本延迟加载（不用 preload、不做类型标注），使该对话框的类不进入启动依赖图 ——
# 与 gpOpenSettings() 动态载入场景同理。
func gpOpenFrameDialog() -> void:
	var gpCanvas: GPCanvas2D = gpHost.gpActiveCanvas()
	if gpCanvas == null:
		return
	var gpSheet: GPSheet = gpHost.gpCenter.gpActiveSheet()
	if gpSheet == null:
		return
	var gpDlg = (load("res://src/ui/dialogs/title_block_dialog.gd") as GDScript).new()
	# ⚠️ CONFIGURE BEFORE add_child — ORDER IS LOAD-BEARING / ⚠️ 先 configure 再 add_child —— 顺序是承重的：
	# add_child fires _ready synchronously, and _ready -> _gpBuild() reads gpSheet to lay out every
	# row. Configuring AFTER add_child therefore built the whole dialog against a null sheet: the
	# early return left a bare title bar and an empty client area (both the menu path and the
	# title-block double click share this one function, so both entrances were dead the same way).
	# 先 configure 后进树：add_child 会**同步**触发 _ready，而 _ready -> _gpBuild() 需要 gpSheet 才能铺出
	# 每一行。在 add_child 之后再 configure 等于让整个对话框对着 null 图纸构建 —— 早退后只剩标题栏与空白
	# 客户区（菜单入口与图签双击共用本函数，故两个入口以同一种方式一起失效）。
	gpDlg.gpConfigure(gpSheet, gpCanvas)
	gpHost.add_child(gpDlg)
	gpDlg.gpPopupOverHost()


func gpOpenExportLists() -> void:
	# Deliberately untyped/lazy for the same reason as the frame/settings dialogs: the
	# export dialog's class must not enter the startup dependency graph.
	# 同图框/设置对话框：刻意不标注、延迟加载，避免导出对话框类进入启动依赖图。
	var gpDlg = (load("res://src/ui/dialogs/export_lists_dialog.gd") as GDScript).new()
	gpDlg.gpConfigure(gpHost.gpCenter.gpToSheets(), gpHost.gpDefs, I18n.gpLocale)
	gpHost.add_child(gpDlg)
	gpDlg.gpPopupOverHost()


func gpOpenImportLists() -> void:
	var gpDlg = (load("res://src/ui/dialogs/import_lists_dialog.gd") as GDScript).new()
	gpDlg.gpConfigure(gpHost.gpCenter.gpToSheets(), gpHost.gpDefs, gpHost.gpCenter,
		I18n.gpLocale)
	gpHost.add_child(gpDlg)
	gpDlg.gpPopupOverHost()


func gpOpenSettings() -> void:
	# Deliberately UNTYPED: a type annotation would make the compiler resolve the class at startup, pulling it into the startup dependency graph and defeating the lazy load. / 刻意不写类型标注：一旦标注，编译器会在启动期解析该类并把它拉进启动依赖图，延迟加载便失效。
	var gpDlg = (load("res://scenes/settings_dialog.tscn") as PackedScene).instantiate()
	gpHost.add_child(gpDlg)
	# gpPopupOverHost() sizes the dialog against the area that actually contains it; the bare
	# popup_centered ignores `size` and can place an oversized dialog at a negative position.
	# gpPopupOverHost() 依据真正容纳它的区域取尺寸；裸 popup_centered 会忽略 `size`，
	# 并可能把超大对话框放到负坐标。
	gpDlg.gpPopupOverHost()

# Menu 编辑 / 重做.
# 菜单「编辑 / 重做」。
func gpMenuRedo() -> void:
	var gpCanvas: GPCanvas2D = gpHost.gpActiveCanvas()
	if gpCanvas == null:
		return
	if gpCanvas.gpRedo():
		gpHost.gpSetState("status.redone")
	else:
		gpHost.gpSetState("status.nothing_to_redo")
	gpRefreshEditMenu()


# ============================ close guard ============================
# ============================ 关闭拦截 ============================
# Intercept the window close so an unsaved drawing is never lost silently.
# 拦截窗口关闭，使未保存的图纸永不静默丢失。
# WHY THIS IS NEEDED / 为何需要：saving is explicit (ADR-7: Ctrl+S is the only save path),
# which means a user who simply forgets to press it would lose everything with no warning.
# The guard is the safety net that makes an explicit-save model safe to adopt.
# 保存是显式的（ADR-7：Ctrl+S 是唯一保存路径），这意味着仅仅**忘记按**的用户会
# 毫无警告地丢失全部内容。这道护栏正是让「显式保存」模型可以被安全采用的安全网。
#
# NOTE / 注：the close is intercepted through get_window.close_requested (wired in
# _ready()), NOT _notification(NOTIFICATION_WM_CLOSE_REQUEST). On a Control scene root the
# WM notification is not reliably delivered in Godot 4, so the dialog would silently fail
# to appear. The signal fires on the real Window and is the canonical interception point.
# 关闭经由 get_window.close_requested（在 _ready() 接线）拦截，而非
# _notification(NOTIFICATION_WM_CLOSE_REQUEST)。在 Control 场景根上该 WM 通知在 Godot 4
# 中不可靠地送达，对话框会静默不出现。信号在真正的 Window 上触发，是权威拦截点。


# Close path: clean -> quit immediately; dirty -> ask, never decide for the user.
# 关闭路径：干净 -> 立即退出；脏 -> 询问，绝不替用户决定。

# Menu 编辑 / 撤销. The canvas owns the stack, so all this does is ask and report.
# 菜单「编辑 / 撤销」。撤销栈归画布所有，故此处只负责发问与报告。
func gpMenuUndo() -> void:
	var gpCanvas: GPCanvas2D = gpHost.gpActiveCanvas()
	if gpCanvas == null:
		return
	if gpCanvas.gpUndo():
		gpHost.gpSetState("status.undone")
	else:
		gpHost.gpSetState("status.nothing_to_undo")
	gpRefreshEditMenu()

# Sync 撤销 / 重做 enabled state with the active sheet. No sheet means nothing to undo.
# 同步「撤销 / 重做」的可用状态与活动图纸。没有图纸即无可撤销。
func gpRefreshEditMenu() -> void:
	var gpCanvas: GPCanvas2D = gpHost.gpActiveCanvas()
	var gpCanUndo: bool = gpCanvas != null and gpCanvas.gpCanUndo()
	var gpCanRedo: bool = gpCanvas != null and gpCanvas.gpCanRedo()
	gpHost.gpMenuBar.gpSetActionEnabled("edit_undo", gpCanUndo)
	gpHost.gpMenuBar.gpSetActionEnabled("edit_redo", gpCanRedo)
	# The top command toolbar mirrors the same state (its undo/redo came from the
	# former palette EDIT block and must gray out with an empty stack, too).
	# 顶部命令工具栏镜像同一状态（其撤销/重做来自原左栏「编辑」块，
	# 同样须随空栈置灰）。
	if gpHost.gpQuickBar != null:
		gpHost.gpQuickBar.gpSetActionEnabled("edit_undo", gpCanUndo)
		gpHost.gpQuickBar.gpSetActionEnabled("edit_redo", gpCanRedo)

# A minimal About box. Deliberately an AcceptDialog built here and freed on close: it has no
# state worth persisting and no business in the scene file.
# 极简「关于」框。刻意在此构建、关闭即释放的 AcceptDialog：它没有值得持久化的状态，
# 也不该占用场景文件。
# W15 patch: toggle the red-pen mark overlay on the ACTIVE canvas. Lazy-attach keeps the
# frozen canvas / center files untouched; a second call detaches (off). Render-only for
# users without the annotate capability — they still SEE the reviewer's pen.
# W15 补丁：切换活动画布的红笔标注浮层。惰性挂载使冻结的画布 / 中间区文件零改动；
# 再次调用即摘除（关闭）。无批注能力者仅只读渲染 —— 依然**看得见**校审者的红笔。
# The review-layer actions (extracted so gpOnMenu stays under the ADR-47 function budget):
# the LAYER toggle forces loop-closed ink visible for a temporary look; the CHECKABLE
# export toggle decides whether red ink rides print / PDF.
# 校审图层动作（抽出使 gpOnMenu 保持 ADR-47 函数预算内）：**图层**开关临时强制显示已闭
# 墨水；**可勾选**的导出开关决定红笔是否随打印 / PDF 出纸。
func _gpReviewLayerAction(gpAction: String) -> void:
	if gpAction == "review_marks_layer":
		var gpOn: bool = GPReviewCoordinator.gpToggleReviewLayer()
		gpHost.gpSetState("status.marks_layer_on" if gpOn else "status.marks_layer_off")
	else:
		var gpExp: bool = GPReviewCoordinator.gpToggleExportMarks()
		gpHost.gpSetState("status.export_marks_on" if gpExp else "status.export_marks_off")


func gpToggleReviewMarks() -> void:
	var gpCanvas: GPCanvas2D = gpHost.gpActiveCanvas()
	if gpCanvas == null:
		gpHost.gpSetState("status.no_sheet")
		return
	var gpLayer: GPMarkLayer = GPMarkLayer.gpAttach(gpCanvas)
	if gpLayer.gpEditMode:
		gpLayer.gpSetEditMode(false)
		gpLayer.queue_free()
		gpHost.gpSetState("status.marks_off")
		return
	gpLayer.gpSetEditMode(true)
	if gpLayer.gpEditMode:
		gpHost.gpSetState("status.marks_on")
	else:
		# Render-only viewer (no annotate): layer stays, mouse passes through. 只读查看者，鼠标穿透。
		gpHost.gpSetState("status.marks_view")


# W15 B4: the review-record export lives in GPReviewRecordExport (W19 file-budget
# extraction): the dir picker is ui-side, the writing belongs to io (GPReviewIo).
# W15 B4：校审记录单导出已迁至 GPReviewRecordExport（W19 文件预算提取）：
# 目录选择在 ui 侧，写盘归 io（GPReviewIo）。


func gpShowAbout() -> void:
	var gpDlg: AcceptDialog = AcceptDialog.new()
	gpDlg.title = I18n.gpTr("menu.help_about")
	var gpVer: String = str(ProjectSettings.get_setting("application/config/version", "0.1.0"))
	gpDlg.dialog_text = "G-PID %s\n%s\n%s %s" % [
		gpVer, I18n.gpTr("about.product"), I18n.gpTr("about.license"),
		I18n.gpTr("about.godot_prefix")]
	gpHost.add_child(gpDlg)
	gpDlg.popup_centered()
	gpDlg.confirmed.connect(gpDlg.queue_free)
	gpDlg.canceled.connect(gpDlg.queue_free)


func gpOnMenuOpening(gpTitleKey: String) -> void:
	if gpTitleKey != "menu.edit":
		return
	gpRefreshEditMenu()


# Branch bodies extracted from gpOnMenu (W19): the function-budget gate (≤200) asked for the
# split — the case labels stay, the bodies move, no behaviour changes.
# 从 gpOnMenu 抽出的分支体（W19）：函数预算门（≤200）要求的拆分 —— case 标签留在原处，
# 函数体搬走，行为零变化。
# A9: a REAL toggle with persisted state. Before this, the menu item produced
# "feature pending" and the grid simply always drew.
# A9：带持久状态的真开关。此前该菜单只弹「功能待接入」，而网格永远在画。
func _gpToggleGrid() -> void:
	var gpSetObj: Object = gpHost.get_node_or_null("/root/Settings")
	if gpSetObj != null:
		gpSetObj.gpShowGrid = not bool(gpSetObj.gpShowGrid)
		gpSetObj.gpApplyCanvasStyle()
		gpSetObj.gpSave()
		gpHost.gpSetState("status.grid_on" if bool(gpSetObj.gpShowGrid) else "status.grid_off")


# W19: the navigation-minimap toggle, the same persisted-settings shape as the grid toggle.
# W19：导航小地图开关，与网格开关同一「持久化设置」形态。
func _gpToggleMinimap() -> void:
	var gpSetObj: Object = gpHost.get_node_or_null("/root/Settings")
	if gpSetObj != null:
		gpSetObj.gpShowMinimap = not bool(gpSetObj.gpShowMinimap)
		gpSetObj.gpApplyCanvasStyle()
		gpSetObj.gpSave()
		gpHost.gpSetState("status.minimap_on" if bool(gpSetObj.gpShowMinimap) else "status.minimap_off")


# A9: cycle the three built-in backgrounds. Persisted, so the choice survives restarts.
# A9：在三个内置底色间循环。持久化，故重启后保持。
func _gpCycleCanvasBg() -> void:
	var gpBgObj: Object = gpHost.get_node_or_null("/root/Settings")
	if gpBgObj != null:
		# The cycle is a pure static on the canvas — menu and test share one "next" definition.
		# 循环是画布上的纯静态函数——菜单与测试共用同一份「下一个」定义。
		var gpNext: String = GPCanvas2D.gpNextBgPreset(str(gpBgObj.gpCanvasBg))
		gpBgObj.gpCanvasBg = gpNext
		gpBgObj.gpApplyCanvasStyle()
		gpBgObj.gpSave()
		gpHost.gpSetState("status.bg_changed", [gpNext])


# The shared body of 新建 / 清空画布: wipe the ACTIVE graph back to empty.
# 「新建 / 清空画布」的共用函数体：把**活动**图数据抹回空。
func _gpClearCanvas() -> void:
	gpHost.gpActiveGraph().gpNodes.clear()
	gpHost.gpActiveGraph().gpEdges.clear()
	gpHost.gpActiveGraph().gpShapes.clear()
	gpHost.gpActiveCanvas().gpNextId = 1
	gpHost.gpActiveCanvas().gpClearSelection()
	gpHost.gpActiveCanvas().gpConnectFrom = ""
	gpHost.gpActiveCanvas().gpPendingDef = null
	gpHost.gpActiveCanvas().queue_redraw()
	gpHost.gpSetState("status.cleared")

func gpOnMenu(gpAction: String) -> void:
	match gpAction:
		"file_new", "edit_clear":
			_gpClearCanvas()
		"file_save":
			# Web diagnostic: distinguishes a direct write from the pick-dialog path at a glance.
			# Web 诊断：一眼区分「直接写盘」与「弹选择器」两条路径。
			if GPWebTransfer.gpIsWeb():
				print("[G-PID] save action path='", gpHost.gpCurrentPath, "'")
			gpHost.gpFileCoord.gpSaveProject(false)
		"file_save_as":
			gpHost.gpFileCoord.gpSaveProject(true)
		"file_open":
			gpHost.gpFileCoord.gpOpenProject()
		"file_import":
			gpHost.gpFileCoord.gpImportProject()
		"import_dexpi":
			gpHost.gpFileCoord.gpPickImportDexpiPath()
		"import_lists_xlsx":
			gpOpenImportLists()
		"file_print":
			# A10: was a dead item. Now a real hand-off (see gpPrintSheet).
			# A10：此前是死项。现在是真正的交接（见 gpPrintSheet）。
			gpHost.gpFileCoord.gpPrintSheet()
		# ADR-54 批次 B：知识图鉴 —— 无需图纸，数据直取 io store / no sheet required, data straight from GPKnowledgeStore (io).
		"help_codex":
			GPKnowledgeCodex.gpOpen(gpHost)
		"help_tutorial":
			# Stage 1 MVP tutorial (D3 re-entrant): reach the controller through its GROUP,
			# not the shell contract; RefCounted has no tree — the host (Node) lends it.
			# 经**组**而非外壳契约找控制器；RefCounted 无树，由宿主（Node）出借。
			var gpTut: Node = gpHost.get_tree().get_first_node_in_group(
				GPTutorialController.GP_GROUP)
			if gpTut != null:
				(gpTut as GPTutorialController).gpStart()
			else:
				# Classic mode has no HUD overlay: say so, not a silent no-op. 经典模式明说而非无声空转。
				gpHost.gpSetState("tutorial.unavailable")
		"help_about":
			# A10: was a dead item. A minimal, honest About box: name, version, licence.
			# A10：此前是死项。极简而诚实的「关于」：名称、版本、许可。
			gpShowAbout()
		"encrypt_archive":
			# W15 B5: set / change / unlock the archive password (manager-only inside). 存档密码，内部仅管理者。
			GPEncryptDialog.gpOpen(gpHost)
		"encrypt_backup":
			# W16 B5: the plaintext backup (confirm + picker inside, manager-only). 明文备份，仅管理者。
			GPEncryptDialog.gpBackupOpen(gpHost)
		"review_inbox":
			# W15 B4: the comment inbox (role-aware actions inside). 意见收件箱，动作按角色执法。
			GPCommentInbox.gpOpen(gpHost)
		"review_gate":
			# W15 B4: the issue gate for the ACTIVE sheet (also the signoff surface). 出图预检兼签出界面。
			GPReviewGateDialog.gpOpenForActive(gpHost)
		"review_chain":
			# W15 B4: chain config — manager-only (refused honestly inside).
			# W15 B4：链设置 —— 仅管理者（内部如实拒绝）。
			GPReviewChainDialog.gpOpen(gpHost)
		"review_record":
			# W15 B4: the Excel review record. The dir picker is ui-side; the writing
			# belongs to io (GPReviewIo).
			# W15 B4：Excel 校审记录单。目录选择在 ui 侧；写盘归 io（GPReviewIo）。
			GPReviewRecordExport.gpPickRecordDir(gpHost)
		"review_marks":
			# W15 patch: toggle the canvas red-pen mark overlay on the ACTIVE canvas.
			# Rendering is open to everyone; edit mode is reviewer-only inside (the
			# capability is enforced by GPMarkLayer.gpSetEditMode).
			# W15 补丁：切换活动画布的红笔标注浮层。渲染对所有人开放；编辑模式仅校审者
			#（能力位由 GPMarkLayer.gpSetEditMode 执法）。
			gpToggleReviewMarks()
		"review_marks_layer", "review_export_marks":
			_gpReviewLayerAction(gpAction)
		"tool_command_palette":
			# W19: the command palette (Ctrl+K). One source of actions (GP_MENUS flattened),
			# one dispatch funnel (this very function).
			# W19：命令面板（Ctrl+K）。动作单一来源（拍平 GP_MENUS），分发单一漏斗（本函数）。
			gpToggleCommandPalette()
		"tool_drc":
			# B2: the one-click health check. It runs on the ACTIVE sheet and shows the list in
			# the dock, because DRC is a fix/re-run loop, not a one-shot dialog.
			# B2：一键体检。对**当前**图纸运行，并让列表停在右侧停靠页 ——
			# 因为 DRC 是「改 → 再跑」的循环，不是一次性对话框。
			gpHost.gpRunDrc()
		"tool_drc_dialog":
			# ADR-39 UI: the top toolbar opens a NON-MODAL result window; a row click locates,
			# selects and switches the right dock to the property tab.
			# ADR-39 UI：顶部工具栏打开**非模态**结果窗；点行定位、选中并把右栏切到属性页。
			gpHost.gpShowDrcDialog()
		# ADR-55 1D: the insert_symbol / symbol_import branches moved to the atelier — the
		# drawing app dispatches no symbol-authoring action any more.
		# ADR-55 1D：insert_symbol / symbol_import 分支已迁工坊 —— 绘图应用不再分发任何
		# 图元创建动作。
		"insert_frame":
			# A10: was a dead item; inserting a frame IS the frame dialog's job.
			# A10：此前是死项；插入图框本就是图框对话框的职责。
			gpOpenFrameDialog()
		"file_quit":
 # Route through the SAME close guard as the OS window-close button so the
 # unsaved-changes dialog behaves identically whether the user clicks the red X
 # or picks Quit from the menu. Used to diagnose whether the red X reaches
 # NOTIFICATION_WM_CLOSE_REQUEST at all.
 # 走与 OS 关闭按钮**完全相同**的关闭护栏，使未保存对话框在「点红 X」与
 # 「菜单退出」两种入口下表现一致。用于排查红 X 是否真的触发了关闭通知。
			gpHost.gpFileCoord.gpOnCloseRequested()
		"export_project":
			gpHost.gpFileCoord.gpPickExportPath("project")
		"export_library":
			gpHost.gpFileCoord.gpPickExportPath("library")
		"export_config":
			gpHost.gpFileCoord.gpPickExportPath("config")
		"export_dexpi":
			# W15 B4 (ADR-49 D5): DEXPI is a project-level deliverable — it must pass the
			# issue gate first. Single-sheet PDF/DXF stay exempt (designer's own draft).
			# W15 B4（ADR-49 D5）：DEXPI 是项目级交付物 —— 必须先过出图闸。单图 PDF/DXF
			# 保持豁免（设计者己有 draft）。
			if not GPReviewGateDialog.gpGuardProject(gpHost):
				return
			gpHost.gpFileCoord.gpPickExportPath("dexpi")
		"export_dxf":
			gpHost.gpFileCoord.gpPickExportPath("dxf")
		"export_pdf":
			gpHost.gpFileCoord.gpPickExportPath("pdf")
		"project_export_list":
			gpHost.gpFileCoord.gpPickListExportDir()
		"export_lists_xlsx":
			gpOpenExportLists()
		"view_zoom_in":
			gpHost.gpActiveCanvas().gpZoomStep(1.0)
		"view_zoom_out":
			gpHost.gpActiveCanvas().gpZoomStep(-1.0)
		"view_fit":
			gpHost.gpActiveCanvas().gpResetView()
			gpHost.gpSetState("status.view_reset")
		# D22: menu entries for the four multi-view layouts — the same gpSetLayoutMode the
		# header buttons and Ctrl+1..4 use, so one code path everywhere.
		# D22：四种多视图布局的菜单入口 —— 与头部按钮、Ctrl+1..4 走**同一个**
		# gpSetLayoutMode，处处一条代码路径。
		"view_layout_single":
			gpHost.gpCenter.gpSetLayoutMode(GPPaneLayout.GP_SINGLE)
		"view_layout_side":
			gpHost.gpCenter.gpSetLayoutMode(GPPaneLayout.GP_SIDE)
		"view_layout_big2":
			gpHost.gpCenter.gpSetLayoutMode(GPPaneLayout.GP_BIG2)
		"view_layout_grid":
			gpHost.gpCenter.gpSetLayoutMode(GPPaneLayout.GP_GRID)
		# D22: pop-out / return through the center area's own paths.
		# D22：摘出 / 归位走中间区自己的路径。
		"view_popout":
			gpHost.gpCenter.gpPopoutActive()
		"view_popback":
			gpHost.gpCenter.gpReturnPopout()
		"edit_delete":
			if gpHost.gpActiveCanvas().gpSelectedId != "":
				gpDeleteSelected()
		"edit_undo":
			gpMenuUndo()
		"edit_redo":
			gpMenuRedo()
		"insert_frame_style":
			gpOpenFrameDialog()
		"tool_settings":
			gpOpenSettings()
		"view_grid":
			_gpToggleGrid()
		"view_minimap":
			_gpToggleMinimap()
		"format_bg":
			_gpCycleCanvasBg()
		"project_tag_rules":
			# Action id keeps its historical name; the menu label is now 项目设置
			# (user ruling 2026-11-09 — same W11 dialog, Godot-style name).
			# 动作 id 保留历史名；菜单标签现为「项目设置」（用户拍板 2026-11-09 ——
			# 同一个 W11 对话框，Godot 式名称）。
			gpHost.gpTagCoord.gpOpenTagRuleDialog()
		"project_exit":
			gpHost.gpExitToManager()
		"project_sheet_manager":
			# W13 T5: open the sheet manager (lazy window assembly lives in the contract).
			# W13 T5：打开图纸管理器（弹窗的惰性装配住在契约里）。
			gpHost.gpShowSheetManager()
		"project_sheet_delete":
			# W13 T4: real deletion + cross-sheet cascade confirm; GPSheetLifecycle is the
			# ONE blade, shared with T5's sheet manager panel later.
			# 2026-11-26 ruling: manager-ONLY — refuse before touching the lifecycle.
			# W13 T4：真删除 + 跨图纸级联确认；GPSheetLifecycle 是唯一一把刀，
			# 后续与 T5 图纸管理面板共用。2026-11-26 拍板：**仅管理者** —— 动刀前先拒绝。
			if not GPPermissions.gpCanDeleteSheet():
				gpHost.gpSetState("status.err_delete_sheet")
				return
			gpHost.gpDeleteActiveSheet()
		_:
			gpHost.gpSetState("status.feature_todo", [gpAction])
