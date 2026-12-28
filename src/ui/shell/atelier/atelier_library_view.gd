class_name GPAtelierLibraryView
extends Control
# Copyright © 2026 Jonson Wang
# The SYMBOL LIBRARY view of the atelier (ADR-55 batch 1D, W20 preview upgrade): the layer-3
# "My Symbols" library (user://symbol_packs, one file per symbol) with the IMPORT entry hosted
# here — plus, since W20, a PREVIEW of every registered symbol grouped by category, exactly
# like the drawing app's left palette (the same GPSymbolGrid + GPSymbolPaletteItem cells).
# Right-click offers DELETE and EDIT on user-authored symbols, gated by ONE pure gate
# (built-ins read-only per D3 + the session's library.import capability); built-ins render
# like any other tile but their menu items come up disabled.
# 工坊的图元库视图（ADR-55 批次 1D，W20 预览升级）：第③层「我的图元库」（user://symbol_packs，
# 一符号一文件）与「导入图元」入口的工坊宿主 —— W20 起再加**全部**已注册图元的分类**预览**，
# 与绘图应用左侧图元库完全同款（同一 GPSymbolGrid + GPSymbolPaletteItem 单元）。右键对用户
# 自建图元提供**删除**与**修改**，经**同一道纯闸**（内置只读 D3 + 会话的 library.import 能力）；
# 内置图元照常渲染图块，但其菜单项以禁用态出现。
#
# S2 pin: this file is a SCREEN — no shell-contract member, no canvas/document imports.
# Editing intent leaves through the gpEditRequested SIGNAL; the shell answers it.
# S2 钉：本文件是一块屏幕 —— 无外壳契约成员，零画布 / 文档引入。修改意图经 gpEditRequested
# **信号**离场，由外壳应答。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

signal gpEditRequested(gpSymbolId: String)

var gpImportBtn: Button = null
var _gpCountLabel: Label = null
var _gpIntro: Label = null
var _gpStatus: Label = null
var _gpScroll: ScrollContainer = null
var _gpList: VBoxContainer = null
# Live per-category grids, for the width reflow on container resize.
# 活动的逐类目网格，用于容器缩放时的宽度重排。
var _gpGrids: Array[GPSymbolGrid] = []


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
	# One honest status line for the manage actions (delete outcome, permission refusals).
	# 管理动作的一条诚实状态行（删除结果、权限拒绝）。
	_gpStatus = Label.new()
	_gpStatus.add_theme_font_size_override("font_size",
		maxi(11, Settings.gpEffectiveFontSize() - 2))
	gpV.add_child(_gpStatus)
	# The preview area: a scrollable column of per-category blocks (header + thumbnail grid),
	# horizontally stretched and never horizontally scrolled (columns derive from the width).
	# 预览区：逐类目块的可滚动纵列（标题 + 缩略图网格），横向拉伸、绝不横向滚动
	#（列数由宽度推导）。
	_gpScroll = ScrollContainer.new()
	_gpScroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_gpScroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	gpV.add_child(_gpScroll)
	_gpList = VBoxContainer.new()
	_gpList.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gpList.add_theme_constant_override("separation", 6)
	_gpScroll.add_child(_gpList)
	_gpScroll.resized.connect(_gpReflow)
	gpRebuild()
	_gpRetranslate()
	I18n.gpLocaleChanged.connect(_gpOnLocaleChanged)


func _exit_tree() -> void:
	I18n.gpLocaleChanged.disconnect(_gpOnLocaleChanged)


func _gpOnLocaleChanged(_gpLocale: String) -> void:
	gpRebuild()
	_gpRetranslate()


func _gpRetranslate() -> void:
	_gpIntro.text = I18n.gpTr("atelier.library_intro")
	gpImportBtn.text = I18n.gpTr("atelier.library_import_btn")
	# Existence-based: the count reports what io SEES right now; never cached.
	# 存在性断言：计数如实上报 io **此刻**看到的数字，绝不缓存。
	_gpCountLabel.text = I18n.gpTr("atelier.library_count") % GPSymbolPackStore.gpReadAll().size()


# Rebuild the preview grid from the LIVE registry. Deterministic: stale children are freed,
# tiles keep the palette's exact cell metrics. READ-ONLY over gpDefaultDefs() — that array is
# the shared identity every palette holder observes, so it must never be mutated here.
# 从**活动**注册表重建预览网格。确定性：陈旧子树释放，图块沿用图元库的**完全**同一单元格
# 度量。对 gpDefaultDefs() **只读** —— 该数组是所有图元库持有者共享的身份，此处绝不改写。
func gpRebuild() -> void:
	if _gpList == null:
		return
	for gpC in _gpList.get_children():
		_gpList.remove_child(gpC)
		gpC.queue_free()
	_gpGrids.clear()
	var gpByCat: Dictionary = {}
	var gpOrder: Array[String] = []
	for gpDef in GPSymbolLibrary.gpDefaultDefs():
		if gpDef == null:
			continue
		var gpCat: String = gpDef.gpCategory
		if not gpByCat.has(gpCat):
			gpByCat[gpCat] = []
			gpOrder.append(gpCat)
		(gpByCat[gpCat] as Array).append(gpDef)
	for gpCat in gpOrder:
		var gpHead: Label = Label.new()
		gpHead.text = I18n.gpTr(gpCat)
		gpHead.add_theme_font_size_override("font_size", Settings.gpEffectiveFontSize())
		_gpList.add_child(gpHead)
		var gpGrid: GPSymbolGrid = GPSymbolGrid.new()
		gpGrid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_gpGrids.append(gpGrid)
		_gpList.add_child(gpGrid)
		for gpDef in gpByCat[gpCat] as Array:
			var gpItem: GPSymbolPaletteItem = GPSymbolPaletteItem.new()
			gpItem.gpDef = gpDef as GPSymbolDef
			gpItem.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			# OPT-IN: only this view offers edit — the drawing palette keeps delete-only.
			# **选择加入**：只有本视图提供修改 —— 绘图图元库保持仅删除。
			gpItem.gpEditEnabled = true
			gpItem.gpEditRequested.connect(_gpOnEditRequested)
			gpItem.gpDeleteRequested.connect(_gpOnDeleteRequested)
			gpGrid.add_child(gpItem)
	_gpReflow()


# Recompute every grid's layout width (the container resized or a rebuild landed).
# 重算每个网格的布局宽度（容器缩放或重建落位）。
func _gpReflow() -> void:
	if _gpScroll == null:
		return
	for gpGrid in _gpGrids:
		gpGrid.gpSetAvailWidth(_gpScroll.size.x)


# Edit intent leaves through the SIGNAL (S2): the shell resolves the def, builds the DTO
# payload and lands on the editor tab. An id the registry no longer knows is reported
# honestly on the status line, never silently dropped.
# 修改意图经**信号**离场（S2）：外壳解析 def、构建 DTO 载荷并落到编辑标签。注册表已不认识
# 的 id 在状态行如实上报，绝不静默吞掉。
func _gpOnEditRequested(gpSymbolId: String) -> void:
	if GPSymbolLibrary.gpFindById(gpSymbolId) == null:
		_gpStatus.text = I18n.gpTr("atelier.library_edit_missing") % gpSymbolId
		return
	gpEditRequested.emit(gpSymbolId)


# Delete intent: the pure gate FIRST (a denied session reads the refusal on the status line
# without any dialog), then ONE confirmation (deletion is irreversible and drops the pack
# file), then the real deletion through the library's own authority.
# 删除意图：**先**过纯闸（被拒会话直接在状态行读到拒绝，不弹任何对话框），再**一次**确认
#（删除不可逆且会移除包文件），最后经图元库自己的权威执行真删除。
func _gpOnDeleteRequested(gpSymbolId: String) -> void:
	# A ghost id never earns a dialog: named on the status line, same truth surface as the
	# post-confirm path. / 幽灵 id 不配获得对话框：在状态行点名，与确认后路径同一真相面。
	if GPSymbolLibrary.gpFindById(gpSymbolId) == null:
		_gpStatus.text = I18n.gpTr("atelier.library_delete_fail") % gpSymbolId
		return
	if not GPSymbolPaletteItem.gpCanManage(GPSymbolLibrary.gpFindById(gpSymbolId)):
		_gpStatus.text = I18n.gpTr("atelier.library_perm_denied")
		return
	var gpDlg: ConfirmationDialog = ConfirmationDialog.new()
	gpDlg.title = I18n.gpTr("symbol_lib.delete_title")
	gpDlg.dialog_text = I18n.gpTr("atelier.library_delete_confirm") % gpSymbolId
	gpDlg.confirmed.connect(func() -> void:
		gpDeleteSymbol(gpSymbolId)
		gpDlg.queue_free()
	)
	gpDlg.canceled.connect(gpDlg.queue_free)
	add_child(gpDlg)
	gpDlg.popup_centered()


# The post-confirmation deletion, PUBLIC so tests (and the dialog) drive the same behaviour:
# permission re-checked (the dialog latency must not outlive a revocation), delete through
# GPSymbolLibrary.gpDeleteDef (memory registry + persisted pack file), status line reports
# the outcome, and the grid rebuilds deterministically.
# 确认后的删除，**公开**使测试（与对话框）驱动**同一**行为：权限**复核**（对话框悬置期间
# 权限可能已被吊销）、经 GPSymbolLibrary.gpDeleteDef 删除（内存注册表 + 持久化包文件）、
# 状态行上报结果，网格确定性重建。
func gpDeleteSymbol(gpSymbolId: String) -> void:
	# Honest ORDER: existence FIRST (an unknown id reports itself, not a permission lie),
	# then the permission gate, then the deletion.
	# 诚实的**顺序**：先验存在（未知 id 自报家门，而非权限谎报），再过权限闸，最后删除。
	if GPSymbolLibrary.gpFindById(gpSymbolId) == null:
		_gpStatus.text = I18n.gpTr("atelier.library_delete_fail") % gpSymbolId
		return
	if not GPSymbolPaletteItem.gpCanManage(GPSymbolLibrary.gpFindById(gpSymbolId)):
		_gpStatus.text = I18n.gpTr("atelier.library_perm_denied")
		return
	if GPSymbolLibrary.gpDeleteDef(gpSymbolId):
		_gpStatus.text = I18n.gpTr("atelier.library_deleted") % gpSymbolId
	else:
		_gpStatus.text = I18n.gpTr("atelier.library_delete_fail") % gpSymbolId
	gpRebuild()
	_gpRetranslate()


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
