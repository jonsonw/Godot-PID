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


# Open the import wizard (W18 T2): sniff + route table with the FileDialog browse INSIDE it —
# the host hands over the whole picking job and keeps zero import logic (ADR-52 D3 authority
# paths run unchanged behind the wizard).
# 打开导入向导（W18 T2）：嗅探 + 路由表，FileDialog 选择已内置其中 —— 宿主交出整个选择工作、
# 自身零导入逻辑（ADR-52 D3 权威路径在向导背后原样运行）。
func _gpPickFile() -> void:
	var gpWin: Window = get_window()
	if gpWin == null:
		return
	# 刻意不写类型标注：启动期不为可能永不打开的向导解析子树（与 symbol_import_dialog 同一理由）。
	# Deliberately UNTYPED: never resolve the wizard subtree at startup for a wizard the user
	# may never open (same rationale as symbol_import_dialog).
	(load("res://src/ui/dialogs/import_wizard_dialog.gd") as GDScript).gpOpen(gpWin)
	# The wizard persists and registers on its own; nothing to wire here — the manager has
	# no palette. / 向导自行落盘并注册；此处无需接线 —— 管理器没有图元库面板。
