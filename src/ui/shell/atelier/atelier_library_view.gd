class_name GPAtelierLibraryView
extends Control
# Copyright © 2026 Jonson Wang
# The SYMBOL LIBRARY view of the atelier (ADR-55 batch 1D): the layer-3 "My Symbols" library
# (user://symbol_packs, one file per symbol) with the IMPORT entry hosted here — the drawing
# app no longer carries any symbol-authoring entry (menu 新建/导入图元 removed in 1D), so this
# tab is the atelier-side home of the same W18 import wizard (lazy-loaded, self-persisting).
# 工坊的图元库视图（ADR-55 批次 1D）：第③层「我的图元库」（user://symbol_packs，一符号一文件）
# 与「导入图元」入口的工坊宿主 —— 绘图应用不再携带任何图元创建入口（1D 移除菜单 新建/导入图元），
# 同一 W18 导入向导（惰性加载、自行落盘注册）在此安家。
#
# S2 pin: this file is a SCREEN — no shell-contract member, no canvas/document imports.
# S2 钉：本文件是一块屏幕 —— 无外壳契约成员，零画布 / 文档引入。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

var gpImportBtn: Button = null
var _gpCountLabel: Label = null
var _gpIntro: Label = null


func _ready() -> void:
	gpBuild()


# Build the view. IDEMPOTENT — tests call this explicitly (headless _initialize never fires
# _ready); at real runtime _ready is the only caller.
# 构建本视图。**幂等** —— 测试显式调用（headless _initialize 不触发 _ready）；真实运行时
# 只有 _ready 调用它。
func gpBuild() -> void:
	if gpImportBtn != null:
		return
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var gpV: VBoxContainer = VBoxContainer.new()
	gpV.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gpV.add_theme_constant_override("separation", 10)
	# Margins: a full-bleed list glued to the window edge reads as broken; a centered column
	# reads as a deliberate surface.
	# 边距：贴死窗口边的列表读起来像坏了；居中一列读起来是刻意的界面。
	gpV.offset_left = 24.0
	gpV.offset_right = -24.0
	gpV.offset_top = 24.0
	add_child(gpV)
	_gpIntro = Label.new()
	_gpIntro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	gpV.add_child(_gpIntro)
	gpImportBtn = Button.new()
	gpImportBtn.focus_mode = Control.FOCUS_NONE
	gpImportBtn.pressed.connect(_gpOnImport)
	gpV.add_child(gpImportBtn)
	_gpCountLabel = Label.new()
	gpV.add_child(_gpCountLabel)
	_gpRetranslate()
	I18n.gpLocaleChanged.connect(_gpOnLocaleChanged)


func _exit_tree() -> void:
	I18n.gpLocaleChanged.disconnect(_gpOnLocaleChanged)


func _gpOnLocaleChanged(_gpLocale: String) -> void:
	_gpRetranslate()


func _gpRetranslate() -> void:
	_gpIntro.text = I18n.gpTr("atelier.library_intro")
	gpImportBtn.text = I18n.gpTr("atelier.library_import_btn")
	# Existence-based: the count reports what io SEES right now; never cached.
	# 存在性断言：计数如实上报 io **此刻**看到的数字，绝不缓存。
	_gpCountLabel.text = I18n.gpTr("atelier.library_count") % GPSymbolPackStore.gpReadAll().size()


# Open the import wizard (W18 T2): sniff + route table with the FileDialog browse INSIDE it —
# the view hands over the whole picking job and keeps zero import logic (the manager entry's
# exact discipline). The wizard persists and registers on its own; the count refreshes on the
# next locale ping / view rebuild (the library is process-global).
# 打开导入向导（W18 T2）：嗅探 + 路由表，FileDialog 选择已内置其中 —— 视图交出整个选择工作、
# 自身零导入逻辑（与管理器入口**完全**同一纪律）。向导自行落盘并注册；计数在下次语言切换 /
# 视图重建时刷新（图元库为进程级单例）。
func _gpOnImport() -> void:
	var gpWin: Window = get_window()
	if gpWin == null:
		return
	# Deliberately UNTYPED: never resolve the wizard subtree at startup for a wizard the user
	# may never open (same rationale as the manager entry).
	# 刻意不用类型标注：启动期不为可能永不打开的向导解析子树（与管理器入口同一理由）。
	(load("res://src/ui/dialogs/import_wizard_dialog.gd") as GDScript).gpOpen(gpWin)
