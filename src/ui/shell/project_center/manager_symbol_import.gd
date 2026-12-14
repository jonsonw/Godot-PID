class_name GPManagerSymbolImportEntry
extends Button
# Copyright © 2026 Jonson Wang
# The manager-host "Import Symbol" entry (ADR-51 D7): the project-list screen hosts the
# import path for the layer-3 "My Symbols" library (user://symbol_packs), beside the other
# user-level features it already carries (login session, session chip). A self-contained
# Button subclass on purpose: project_manager.gd sits at its 500-line budget ceiling, so the
# whole entry lives in this file and the manager adds exactly one line to mount it.
# 管理器宿主的「导入图元」入口（ADR-51 D7）：项目列表页承载第③层「我的图元库」
#（user://symbol_packs）的导入入口，与其既有用户级功能（登录会话、会话铭牌）同级。
# 刻意做成自包含的 Button 子类：project_manager.gd 已在 500 行预算顶格，整个入口收进本文件，
# 管理器只加一行挂载。
#
# Manager-host differences / 管理器宿主差异：
# - No project schema gate: the manager has no active project; layer-3 import is user-level
#   container housekeeping, the same tier as the manager's own project import.
#   不设工程 schema 闸：管理器无活动工程；第③层导入是用户级容器事务，与管理器自身的
#   「导入工程」同级。
# - No palette to refresh: the dialog persists on its own; the imported symbol appears in
#   the palette the next time a project opens (the library is process-global, so even the
#   already-open editor observes it on the next gpDefaultDefs() read).
#   无图元库面板可刷：对话框自行落盘；下次打开工程时图元出现在面板上（图元库为进程级
#   单例，已开编辑器的下一次 gpDefaultDefs() 读取同样看得到）。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。


func _ready() -> void:
	_gpRetranslate()
	I18n.gpLocaleChanged.connect(_gpOnLocaleChanged)
	pressed.connect(_gpPickFile)


func _gpOnLocaleChanged(_gpLocale: String) -> void:
	_gpRetranslate()


# Locale bindings for the two static texts. / 两条静态文案的语言绑定。
func _gpRetranslate() -> void:
	text = I18n.gpTr("pc.import_symbol")
	tooltip_text = I18n.gpTr("pc.import_symbol_tip")


# Pick the source file, then hand the READING to io (GPSymbolPackImport) — the same
# ui-picks / io-reads split as every other file path in the app.
# 选择源文件，再把**读取**交给 io（GPSymbolPackImport）—— 与应用内其他文件路径相同的
# 「ui 选 / io 读」分工。
func _gpPickFile() -> void:
	var gpWin: Window = get_window()
	if gpWin == null:
		return
	var gpDlg: FileDialog = FileDialog.new()
	gpDlg.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	gpDlg.access = FileDialog.ACCESS_FILESYSTEM
	gpDlg.add_filter("*.json", I18n.gpTr("symbol_import.filter_json"))
	gpDlg.add_filter("*.svg", I18n.gpTr("symbol_import.filter_svg"))
	gpDlg.file_selected.connect(_gpOnFilePicked)
	# Same 1-arg vs 0-arg discipline as the coordinator host / 与项目内宿主同一条 1 参 vs 0 参纪律。
	gpDlg.file_selected.connect(func(gpPicked: String) -> void: gpDlg.queue_free())
	gpDlg.canceled.connect(gpDlg.queue_free)
	gpWin.add_child(gpDlg)
	gpDlg.popup_centered(Vector2i(720, 480))


func _gpOnFilePicked(gpPath: String) -> void:
	var gpRes: GPIOResult = GPSymbolPackImport.gpReadSource(gpPath)
	if not gpRes.gpIsOk():
		# The manager has no status line, so a rejected file gets a plain message box.
		# 管理器没有状态行，被拒文件用普通消息框呈报。
		_gpShowError(gpRes)
		return
	# 刻意不写类型标注：启动期不为可能永不打开的对话框解析符号编辑器子树（与
	# symbol_library_coordinator 同一理由）。
	# Deliberately UNTYPED: never resolve the dialog subtree at startup for a dialog the
	# user may never open (same rationale as symbol_library_coordinator).
	var gpDlg = (load("res://src/ui/dialogs/symbol_import_dialog.gd") as GDScript).gpOpen(
		get_window(), gpRes.gpPayload as GPSymbolPackDraft, gpPath)
	# The dialog persists and registers on its own; nothing to wire here — the manager has
	# no palette. / 对话框自行落盘并注册；此处无需接线 —— 管理器没有图元库面板。


func _gpShowError(gpRes: GPIOResult) -> void:
	var gpBox: AcceptDialog = AcceptDialog.new()
	gpBox.title = I18n.gpTr("pc.import_symbol")
	gpBox.dialog_text = gpRes.gpText(I18n.gpTr)
	var gpWin: Window = get_window()
	gpWin.add_child(gpBox)
	gpBox.popup_centered()
	gpBox.confirmed.connect(gpBox.queue_free)
	gpBox.canceled.connect(gpBox.queue_free)
