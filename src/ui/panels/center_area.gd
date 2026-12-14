class_name GPCenterArea
extends VBoxContainer

# Tabbed multi-sheet drawing area (Godot-editor style). Each tab holds its own
# GPCanvas2D + GPPIDGraph, so the user can edit several P&ID sheets side by side
# and switch between them. A "+" button adds a sheet; a fullscreen toggle button
# (signal gpFullscreenToggled) lets the host hide the side docks so the canvas fills
# the window. This is the foundation for future multi-P&ID editing.
# 多标签页绘图区（仿 Godot 编辑器）。每个标签页持有独立的 GPCanvas2D + GPPIDGraph，
# 用户可同时编辑多张 P&ID 图纸并在其间切换。"+" 按钮新建图纸；全屏按钮（信号
# gpFullscreenToggled）让宿主隐藏左右停靠栏，使画布占满窗口。这是未来多 P&ID 编辑的基础。
# Coding rule: every variable must declare its type explicitly (including container types).
# 编码规范：所有变量均显式声明类型（含容器类型）。

# Emitted for every newly created canvas so the host can configure it (symbol
# definitions + signal connections) once.
# 每当新建画布时发出，供宿主一次性配置（图元定义 + 信号连接）。
signal gpOnCanvasReady(canvas: GPCanvas2D)

# Emitted when the active sheet changes (add / switch / close), so the host can
# refresh the inspector for the newly active selection.
# 活动图纸切换时（新建 / 切换 / 关闭）发出，供宿主刷新新活动页的选中属性。
signal gpActiveChanged

# Emitted when the fullscreen toggle button is pressed; gpOn == true means enter
# fullscreen (hide side docks), false means exit.
# 全屏切换按钮按下时发出；gpOn 为真表示进入全屏（隐藏侧栏），为假表示退出。
signal gpFullscreenToggled(gpOn: bool)


# Tab bar showing one tab per sheet.
# 每个图纸一个标签页的标签栏。
var gpTabBar: TabBar

# D22: the four layout-mode buttons as one radio group (pressed = current mode).
# D22：四个布局模式按钮构成一组单选（按下态 = 当前模式）。
var gpLayoutButtons: Array[Button] = []

# Container that stacks all sheet canvases; only the active one is visible.
# 承载所有图纸画布的容器；仅活动页可见。
var gpBody: Control

# Per-sheet records: { "title": String, "graph": GPPIDGraph, "canvas": GPCanvas2D }.
# 每个图纸的记录：{ "title": 标题, "graph": 图, "canvas": 画布 }。
var gpTabs: Array[Dictionary] = []

# CLOSED (hidden) sheets: same record shape as gpTabs, but "canvas" is null — the model
# (sheet + graph) stays alive so a save keeps the data and a picker can re-open the sheet.
# Closing a tab NEVER deletes the sheet (user feedback 2026-11-04); real deletion belongs
# to project management (W13).
# 已关闭（隐藏）的图纸：与 gpTabs 同构的记录，但 "canvas" 为 null —— 模型（sheet + graph）
# 保持存活，使保存保留数据、选择器可重新打开该图纸。关闭标签**绝不**删除图纸
#（用户反馈 2026-11-04）；真删除归项目管理（W13）。
var _gpClosedSheets: Array[Dictionary] = []

# Index of the currently active sheet in gpTabs (-1 when empty).
# 当前活动图纸在 gpTabs 中的下标（空时为 -1）。
var gpActive: int = -1

# --- W13 multi-view (ADR-44) ----------------------------------------------
# The current layout mode (GPPaneLayout constants). Only the MODE persists (Settings);
# the bindings below are session state.
# 当前布局模式（GPPaneLayout 常量）。只有**模式**持久化（Settings）；以下绑定是会话状态。
var gpLayoutMode: int = GPPaneLayout.GP_SINGLE


# Multi-view display topology: panes, the layout tree, the pop-out window and the pickers.
# Session state, so it lives in the display coordinator instead of here.
# 多视图显示拓扑：窗格、布局树、摘出窗口与选择器。属会话状态，故住在显示协调者里而非此类。
var gpPaneOps: GPCenterPaneOps = null

# Guards: while loading sheets the tab-changed signal must not re-bind panes (the load
# assigns them once at the end); while the tab bar is synced FROM the pane state, the
# tab-changed handler must not bounce back.
# 护栏：载入图纸期间 tab 变化信号**不得**重绑窗格（载入在末尾一次性指派）；
# 从窗格状态反向同步标签栏时，tab 变化处理器**不得**回弹。
var _gpLoading: bool = false
var _gpTabSyncing: bool = false

# Container-level cross-sheet off-page links (ADR-43). Links reference TWO sheets, so they
# are owned HERE — next to gpTabs, never inside any single sheet's graph. file_coordinator
# fills this on load and reads it on save; S3/S4 (commands, DRC) reach it the same way.
# 容器级跨图纸 Off-Page 连接（ADR-43）。link 两端各引用一张图纸，故归属**此处** ——
# 与 gpTabs 并列，绝不放进任何单张图纸的 graph。file_coordinator 载入时填充、保存时读取；
# S3/S4（命令与 DRC）经同一路径访问。
var gpOffPageLinks: Array[GPOffPageLink] = []

# Off-page coordinator: owns the mutation funnel (A2 store), the published snapshot and
# peer navigation. The live array above stays HERE — commands, providers and the save path
# all hold it by reference, so the table's owner must not move.
# 跨图纸协调者：持有变更汇流口（A2 store）、发布的快照与对端导航。上方的活数组保留在**本类**
# —— 命令、来源与保存路径都按引用持有它，故表的属主不能搬走。
var gpOffPageOps: GPCenterOffPageOps = null

# The PROJECT's numbering standard shared by every tab (ADR-36). Null until something asks
# for it, so a project that never numbers anything still saves no `tag_rules` key.
# 全部标签页共享的**工程**编号标准（ADR-36）。在被索取之前为 null，故从不编号的工程
# 仍然不写出 `tag_rules` 键。
var gpProjectStandard: GPProjectStandard = null

# Symbol definitions shared by every sheet (kept in sync via gpSetDefs()).
# 所有图纸共用的图元定义（经 gpSetDefs() 保持同步）。
var gpDefs: Array[GPSymbolDef] = []

# Whether fullscreen mode is currently active.
# 当前是否处于全屏模式。
var gpFullscreen: bool = false

# Reference to the fullscreen toggle button, so we can re-tooltip it on locale change.
# 全屏切换按钮的引用，便于在语言变化时重设提示语。
var gpFullBtn: Button

# Tab strip text: caption derivation and the inline rename editor.
# 标签带文字：标题推导与行内重命名编辑器。
var gpTabOps: GPCenterTabOps = null


# Build the header (tab bar + add + fullscreen buttons) and the canvas body.
# The first sheet is NOT created here: the host connects gpOnCanvasReady first,
# then calls gpAddTab(), so the initial canvas is configured in the right order.
# 构建头部（标签栏 + 新建 + 全屏按钮）与画布体。此处不创建首张图纸：宿主先连接
# gpOnCanvasReady，再调用 gpAddTab()，使首张画布按正确顺序完成配置。
func _ready() -> void:
	# A2: assemble the off-page coordinator, bind its store to the live link table (by
	# reference) and let its single signal drive the snapshot republish + dirty marks.
	# A2：装配跨图纸协调者，把它的 store 按引用绑定到活 link 表，让**单个**信号驱动
	# 快照重发 + 脏标记。
	gpOffPageOps = GPCenterOffPageOps.new()
	gpOffPageOps.gpHost = self
	gpOffPageOps.gpBind(gpOffPageLinks)
	gpOffPageOps.gpWire()
	# W13-S6 (ADR-44): the display topology must exist BEFORE the header and body are built —
	# the header asks it for the EXPAND spacer, the body asks it for the layout container.
	# W13-S6（ADR-44）：显示拓扑必须在头部与体之前装配 —— 头部向它索取撑条、体向它索取
	# 布局容器。
	gpPaneOps = GPCenterPaneOps.new()
	gpPaneOps.gpHost = self
	gpTabOps = GPCenterTabOps.new()
	gpTabOps.gpHost = self
	# Assembly list: header (tab bar + the two icon buttons) -> canvas body -> locale hook.
	# 装配清单：头部（标签栏 + 两个图标按钮）→ 画布体 → 语言订阅。
	mouse_filter = MOUSE_FILTER_STOP
	add_child(_gpBuildHeader())
	gpBody = _gpBuildBody()
	# W13-S6 (ADR-44): restore the persisted layout mode, then build the pane tree. The
	# default (and every invalid stored value) is the historical single-pane look.
	# W13-S6（ADR-44）：恢复持久化的布局模式，然后构建窗格树。默认（及一切非法存值）
	# 是历史上的单窗外观。
	var gpStored: int = Settings.gpLayoutMode
	gpLayoutMode = gpStored if GPPaneLayout.gpIsValid(gpStored) else GPPaneLayout.GP_SINGLE
	gpPaneOps.gpRebuildLayout()
	# Keep the static header tooltips in sync with the locale.
	# 让头部静态文字（按钮提示）随语言同步。
	I18n.gpLocaleChanged.connect(_gpOnLocale)
	# 视觉分层：首帧自绘画布工作区背景（最亮一档，聚焦）。
	queue_redraw()


# Header row: the tab band, then "+" and the fullscreen toggle at its right end.
# 头部行：标签色带，其后是「+」与全屏切换按钮（贴在色带右端）。
func _gpBuildHeader() -> HBoxContainer:
	var gpHeader: HBoxContainer = HBoxContainer.new()
	gpHeader.custom_minimum_size = Vector2(0.0, 28.0)
	gpHeader.size_flags_horizontal = SIZE_EXPAND_FILL
	gpHeader.size_flags_vertical = SIZE_SHRINK_BEGIN
	# Zero separation: the "+" button must sit FLUSH against the last sheet tab.
	# 零间距：「+」按钮必须紧贴最后一张图纸的 tab。
	gpHeader.add_theme_constant_override("separation", 0)
	gpHeader.add_child(_gpBuildTabBar())
	gpHeader.add_child(gpPaneOps.gpBuildTabSpacer())
	gpHeader.add_child(_gpBuildAddButton())
	gpHeader.add_child(_gpBuildFullscreenButton())
	gpHeader.add_child(_gpBuildLayoutButtons())
	# (No spacer needed: the tab band itself EXPANDs, so "+" and the fullscreen
	# button ride at the band's right end — "+" adapts right as tabs are added.)
	# （无需占位：tab 色带自身 EXPAND，「+」与全屏按钮贴在色带右端 ——
	# 新增图纸时「+」自适应右移。）
	return gpHeader


# The four layout-mode buttons (ADR-44 D1). Toggle-like: the current mode keeps the accent
# plate, so the mode stays visible without text.
# 四个布局模式按钮（ADR-44 D1）。类切换：当前模式保持 accent 色块，无文字也能看清模式。
func _gpBuildLayoutButtons() -> HBoxContainer:
	var gpRow: HBoxContainer = HBoxContainer.new()
	gpRow.add_theme_constant_override("separation", 2)
	var gpSpecs: Array = [
		[GPPaneLayout.GP_SINGLE, "center.layout1_tip", "res://assets/icons/layout1.svg"],
		[GPPaneLayout.GP_SIDE, "center.layout2_tip", "res://assets/icons/layout2.svg"],
		[GPPaneLayout.GP_BIG2, "center.layout3_tip", "res://assets/icons/layout3.svg"],
		[GPPaneLayout.GP_GRID, "center.layout4_tip", "res://assets/icons/layout4.svg"],
	]
	for gpS in gpSpecs:
		var gpBtn: Button = _gpMakeIconButton(str(gpS[1]), str(gpS[2]))
		var gpMode: int = int(gpS[0])
		gpBtn.pressed.connect(func() -> void: gpSetLayoutMode(gpMode))
		gpBtn.set_meta("gp_layout_mode", gpMode)
		# D22: toggle_mode turns the "pressed" plate into a persistent radio state; the
		# sync below seeds it with the mode restored from Settings.
		# D22：toggle_mode 让「按下」色块成为持久的单选态；下方 sync 用 Settings 恢复的
		# 模式播种初值。
		gpBtn.toggle_mode = true
		gpLayoutButtons.append(gpBtn)
		gpRow.add_child(gpBtn)
	gpPaneOps.gpSyncLayoutButtons()
	return gpRow


# The sheet tab band, styled to mirror the right inspector's tabs.
# 图纸标签色带，样式镜像右侧属性面板的标签。
func _gpBuildTabBar() -> TabBar:
	gpTabBar = TabBar.new()
	# EXPAND_FILL: the tab band TILES across the whole header width, so "+" follows the band's
	# right end and moves right automatically as tabs are added.
	# EXPAND_FILL：tab 色带**平铺**整个头部宽度，「+」跟随色带右端、随新增标签自适应右移。
	gpTabBar.size_flags_horizontal = SIZE_EXPAND_FILL
	gpTabBar.size_flags_vertical = SIZE_SHRINK_CENTER
	gpTabBar.custom_minimum_size = Vector2(0.0, 26.0)
	# Sheet-tab styling mirrors the RIGHT inspector tabs: same dock-toned band,
	# same compact geometry, same selected look (dark fill + accent underline).
	# 图纸 tab 样式与右侧属性面板 tab 同款：同色带、同紧凑尺寸、同选中态（深底 + accent 底线）。
	var gpTabPanel: StyleBoxFlat = GPChromeStyle.gpStyleFor(GPChromeStyle.GP_DOCK_BG, 0)
	gpTabBar.add_theme_stylebox_override("panel", gpTabPanel)
	var gpTabBg: StyleBoxFlat = GPChromeStyle.gpStyleFor(GPChromeStyle.GP_DOCK_BG, GPChromeStyle.SIDE_BOTTOM)
	gpTabBg.content_margin_left = 10.0
	gpTabBg.content_margin_right = 10.0
	gpTabBg.content_margin_top = 3.0
	gpTabBg.content_margin_bottom = 3.0
	gpTabBar.add_theme_stylebox_override("tab_unselected", gpTabBg)
	gpTabBar.add_theme_stylebox_override("tab_hovered", gpTabBg)
	var gpTabSel: StyleBoxFlat = gpTabBg.duplicate() as StyleBoxFlat
	gpTabSel.bg_color = Color(0.129, 0.165, 0.204)
	gpTabSel.border_color = GPChromeStyle.GP_ACCENT
	gpTabSel.border_width_bottom = 1
	gpTabBar.add_theme_stylebox_override("tab_selected", gpTabSel)
	gpTabBar.add_theme_constant_override("side_margin", 0)
	# Show a close button only on the active tab (enum value 1, probed via ClassDB).
	# 仅在活动标签上显示关闭按钮（枚举值 1，已经 ClassDB 探针核实）。
	gpTabBar.tab_close_display_policy = TabBar.CLOSE_BUTTON_SHOW_ACTIVE_ONLY
	gpTabBar.focus_mode = Control.FOCUS_NONE
	gpTabBar.tab_changed.connect(_gpOnTabChanged)
	gpTabBar.tab_close_pressed.connect(_gpOnTabClose)
	# Double-click on a tab starts the inline rename editor (2026-09-25 request).
	# 双击标签页启动行内重命名编辑器（2026-09-25 需求）。
	gpTabBar.gui_input.connect(gpTabOps.gpOnTabBarInput)
	# Compact close button: small X icon + transparent background (drops the default pill).
	# The click TARGET must stay generous: TabBar only emits tab_close_pressed when both
	# press AND release land inside the close-button rect, so an 8px icon with zero
	# margins was a near-invisible 8x8 target — a tiny hand tremor between press and
	# release silently swallowed the click ("the X does nothing"). 10px icon + 4px
	# horizontal margins give an ~18x16 target while keeping the look compact.
	# 紧凑关闭按钮：小号 X 图标 + 透明背景（去掉默认按钮底）。但**命中区**必须够大：
	# TabBar 只有在按下与松开都落在关闭按钮矩形内时才发射 tab_close_pressed —— 8px 图标
	# 加零边距几乎是隐形的 8×8 目标，按-放之间手一抖点击就被静默吞掉（即「点 X 没反应」）。
	# 10px 图标 + 4px 水平边距给出约 18×16 的目标，同时保持紧凑观感。
	gpTabBar.add_theme_icon_override("close", gpTabOps.gpMakeCloseIcon(10))
	var gpCloseBg: StyleBoxFlat = StyleBoxFlat.new()
	gpCloseBg.content_margin_left = 4.0
	gpCloseBg.content_margin_right = 4.0
	gpCloseBg.content_margin_top = 0.0
	gpCloseBg.content_margin_bottom = 0.0
	gpCloseBg.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	gpTabBar.add_theme_stylebox_override("button_pressed", gpCloseBg)
	gpTabBar.add_theme_stylebox_override("button_highlight", gpCloseBg)
	return gpTabBar



# The three plate styles every header icon button shares (normal / hover / active).
# Both buttons get their OWN duplicates, so tweaking one cannot affect the other.
# 所有头部图标按钮共用的三种色块样式（常态 / 悬停 / 激活）。
# 两个按钮各取自己的副本，故调整其一不会影响另一个。
func _gpPlateStyles() -> Array:
	var gpPlate: StyleBoxFlat = StyleBoxFlat.new()
	gpPlate.bg_color = Color(0.180, 0.216, 0.267)
	gpPlate.set_corner_radius_all(3)
	gpPlate.set_content_margin_all(4.0)
	var gpHover: StyleBoxFlat = gpPlate.duplicate() as StyleBoxFlat
	gpHover.bg_color = GPChromeStyle.GP_SPLIT_HI
	var gpPlateActive: StyleBoxFlat = gpPlate.duplicate() as StyleBoxFlat
	gpPlateActive.bg_color = Color(0.129, 0.165, 0.204)
	gpPlateActive.border_color = GPChromeStyle.GP_ACCENT
	gpPlateActive.border_width_bottom = 1
	return [[ "normal", gpPlate ], [ "hover", gpHover ], [ "pressed", gpPlateActive ]]


# A header icon button on a rounded plate, slightly lighter than the dock; hover brightens it —
# matching the category-band family. Plate metrics are shared with the fullscreen button.
# 头部图标按钮：比 dock 略亮的圆角色块，悬停提亮 —— 与类目色带同族。
# 色块度量与全屏按钮共用。
func _gpMakeIconButton(gpTipKey: String, gpIconPath: String) -> Button:
	var gpBtn: Button = Button.new()
	gpBtn.tooltip_text = I18n.gpTr(gpTipKey)
	var gpIcon: Texture2D = load(gpIconPath) as Texture2D
	if gpIcon != null:
		gpBtn.icon = gpIcon
	gpBtn.add_theme_constant_override("icon_max_width", 14)
	gpBtn.custom_minimum_size = Vector2(24.0, 22.0)
	gpBtn.focus_mode = Control.FOCUS_NONE
	for gpSb in _gpPlateStyles():
		gpBtn.add_theme_stylebox_override(str(gpSb[0]), (gpSb[1] as StyleBoxFlat).duplicate() as StyleBoxFlat)
	gpBtn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return gpBtn


# "+" — adds a new sheet. / 「+」—— 新建图纸。
func _gpBuildAddButton() -> Button:
	var gpAddBtn: Button = _gpMakeIconButton("center.add_tab", "res://assets/icons/plus.svg")
	gpAddBtn.pressed.connect(gpAddTab)
	return gpAddBtn


# Fullscreen toggle. The active (fullscreen ON) state keeps the accent plate so the mode stays
# visible without any text.
# 全屏切换按钮。激活（全屏开启）时保持 accent 色块，无文字也能看清模式状态。
func _gpBuildFullscreenButton() -> Button:
	gpFullBtn = _gpMakeIconButton("center.fullscreen_tip", "res://assets/icons/fullscreen.svg")
	gpFullBtn.toggle_mode = true
	gpFullBtn.toggled.connect(_gpOnFullscreenToggle)
	return gpFullBtn


# The canvas working area. It paints its OWN canvas tint — the Center container itself wears the
# dock tint so the tab row blends with the right dock's band.
# 画布工作区。它自绘画布色 —— Center 容器自身为 dock 色，使 tab 行与右栏色带融为一体。
func _gpBuildBody() -> Control:
	var gpBodyOut: Control = Control.new()
	gpBodyOut.size_flags_horizontal = SIZE_EXPAND_FILL
	gpBodyOut.size_flags_vertical = SIZE_EXPAND_FILL
	add_child(gpBodyOut)
	# The layout container (W13-S6): the pane tree lives inside the display coordinator;
	# gpBodyOut only paints the canvas tint behind it.
	# 布局容器（W13-S6）：窗格树住在显示协调者内部；gpBodyOut 只在其后绘制画布色。
	gpPaneOps.gpCreateLayoutRoot(gpBodyOut)
	gpBodyOut.draw.connect(_gpDrawBodyBg)
	gpBodyOut.resized.connect(gpBodyOut.queue_redraw)
	gpBodyOut.queue_redraw()
	return gpBodyOut


# ============================ public API ============================
# ============================ 公开接口 ============================
# Add a new sheet with a fresh graph and canvas, make it active, and announce it.
# 新建一张含独立图与画布的图纸并设为活动页，同时向外通告。
func gpAddTab() -> void:
	var gpAll: Array = gpToSheets()
	_gpAddTabWith(GPSheetNaming.gpNewSheetTitle(gpAll),
		GPSheetIdentity.gpNewId(gpAll))


# Return the active sheet's canvas (null if none).
# 返回活动图纸的画布（无则返回 null）。
func gpActiveCanvas() -> GPCanvas2D:
	if gpActive < 0 or gpActive >= gpTabs.size():
		return null
	return gpTabs[gpActive]["canvas"]


# Return the active sheet's graph (null if none).
# 返回活动图纸的图（无则返回 null）。
func gpActiveGraph() -> GPPIDGraph:
	if gpActive < 0 or gpActive >= gpTabs.size():
		return null
	return gpTabs[gpActive]["graph"]


# The active sheet's GPSheet (frame size, title block, label mode); null if none.
# 活动图纸的 GPSheet（图幅、标题栏、语言模式）；无则返回 null。
func gpActiveSheet() -> GPSheet:
	if gpActive < 0 or gpActive >= gpTabs.size():
		return null
	return gpTabs[gpActive].get("sheet") as GPSheet


# Return every sheet's canvas (not just the active one), so an operation can cascade
# across all open sheets — e.g. removing every placed instance of a deleted symbol.
# 返回每个图纸的画布（不只活动图纸），使操作能跨所有打开的图纸级联 —— 例如删除图元时
# 移除其全部已放置实例。
func gpAllCanvases() -> Array[GPCanvas2D]:
	var gpOut: Array[GPCanvas2D] = []
	for gpTab in gpTabs:
		var gpC: GPCanvas2D = gpTab["canvas"]
		if gpC != null and is_instance_valid(gpC):
			gpOut.append(gpC)
	return gpOut


# Activate a sheet by its stable id (or name). Returns true when it was found.
# Used by the DRC dialog's whole-project rows, which may point at another sheet.
# 按稳定 id（或名称）激活图纸。供 DRC 弹窗的全工程行使用（可能指向另一张图纸）。
func gpActivateSheet(gpSheetId: String) -> bool:
	if gpSheetId == "":
		return false
	for gpI in range(gpTabs.size()):
		var gpSheet: GPSheet = gpTabs[gpI].get("sheet") as GPSheet
		if gpSheet == null:
			continue
		if gpSheet.gpId == gpSheetId or gpSheet.gpName == gpSheetId:
			# W13 (ADR-44): "activate" = show in the ACTIVE pane (the DRC jump lands where
			# the user is looking). The tab bar follows; the handler keeps them in step.
			# W13（ADR-44）：「激活」= 在**活动**窗格中显示（DRC 跳转落在用户正看着的地方）。
			# 标签栏跟随；处理器保持二者一致。
			# D02: a popped sheet consumes the activation (the popup got focused and the
			# signal already fired) — do NOT re-emit.
			# D02：已摘出图纸会**消费**激活（弹窗已聚焦、信号已发）—— 不得重复发。
			if gpPaneOps.gpBindActivePane(gpI):
				return true
			_gpTabSyncing = true
			gpTabBar.current_tab = gpI
			_gpTabSyncing = false
			gpActiveChanged.emit()
			return true
	return false


# Replace the active sheet's graph (used when opening a project file).
# 替换活动图纸的图（打开工程文件时调用）。
func gpSetActiveGraph(gpNewGraph: GPPIDGraph) -> void:
	if gpActive < 0 or gpActive >= gpTabs.size():
		return
	gpTabs[gpActive]["graph"] = gpNewGraph
	var gpC: GPCanvas2D = gpTabs[gpActive]["canvas"]
	gpC.gpGraph = gpNewGraph


# ===================== off-page (cross-sheet) links =====================
# ===================== 跨图纸（off-page）连接 =====================
# The whole off-page use case lives in GPCenterOffPageOps: the store, the published snapshot
# and peer navigation. The ports below are kept because outside callers already speak them
# (file_coordinator, cross_sheet_controller, sheet_lifecycle, sheet_manager_panel).
# 跨图纸这一整个用例住在 GPCenterOffPageOps 里：store、发布的快照与对端导航。下面这些端口
# 之所以保留，是因为外部调用方已经在用它们说话（file_coordinator、cross_sheet_controller、
# sheet_lifecycle、sheet_manager_panel）。


# Idempotent re-bind of the live link table (see GPCenterOffPageOps.gpBind).
# 幂等重绑活 link 表（见 GPCenterOffPageOps.gpBind）。
func gpSetOffPageLinks(gpLinks: Array[GPOffPageLink]) -> void:
	gpOffPageOps.gpBind(gpLinks)


# The store handle injected into edit services (A2).
# 注入编辑服务的 store 句柄（A2）。
func gpLinkStore() -> GPOffPageStore:
	return gpOffPageOps.gpStoreHandle()


# Undo/redo settled a cross-sheet command (A2): republish through the same funnel.
# 撤销/重做落定了一条跨图纸命令（A2）：经同一汇流口重发。
func gpOnCrossSheetHistory() -> void:
	gpOffPageOps.gpOnHistorySettled()


# Republish the off-page snapshot and repaint every symbol view (ADR-43 D3).
# 重发跨图纸快照并重绘全部图元视图（ADR-43 D3）。
func gpRefreshOffPageContext() -> void:
	gpOffPageOps.gpRefreshContext()


# Jump to the peer end of the link a connector stands for (ADR-43 / S3).
# 跳转到连接符所在 link 的对端（ADR-43 / S3）。
func gpJumpToPeerConnector(gpNodeId: String) -> bool:
	return gpOffPageOps.gpJumpToPeer(gpNodeId)


# The LIVE link table (same array the commands mutate — providers share identity, never copy).
# **活的** link 表（与命令改写的是同一个数组 —— 来源共享身份，绝不复制）。
func gpOffPageLinksList() -> Array[GPOffPageLink]:
	return gpOffPageLinks


# Read-only view of the CLOSED (hidden) sheet records. The off-page snapshot needs them so a
# flag pointing at a hidden sheet still resolves its drawing number; nothing outside should
# mutate this list (closing / reopening goes through the tab ports).
# 已关闭（隐藏）图纸记录的只读视图。跨图纸快照需要它们，使指向隐藏图纸的旗标仍能解析图号；
# 外部不应改写此列表（关闭/重开一律走标签端口）。
func gpClosedSheetRecords() -> Array[Dictionary]:
	return _gpClosedSheets

# ANY sheet's graph changed (topology, tag, attrs — one emission per committed user action;
# nothing during a drag). The off-page context re-derives and every tab's views repaint, so a
# flag's cross-sheet legend (peer number / peer served tag / medium) can never go stale.
# During a load each graph is built node by node — swallow the storm, one refresh at the end.
# **任意**图纸的图变了（拓扑、位号、属性 —— 一次用户动作恰一次发射；拖拽中不发射）。跨图纸
# 上下文重新推导、所有标签页的视图重绘，旗标的跨图图例（对端图号 / 对端位号 / 介质）因此
# 永不陈旧。载入期间每张图逐节点搭建 —— 吞掉风暴、末尾统一刷一次。
func _gpOnGraphTouched() -> void:
	if _gpLoading:
		return
	gpRefreshOffPageContext()


# ANY sheet's SHEET-LEVEL data changed (title block / drawing number / size…). Tab captions
# show "<number> <name>" and the off-page flags derive from the number — both re-derive here.
# **任意**图纸的**图纸级**数据变了（图签 / 图号 / 图幅……）。标签标题是「<图号> <名称>」、
# 跨图纸旗标从图号推导 —— 两者都在此重推。
func _gpOnSheetTouched() -> void:
	if _gpLoading:
		return
	gpSyncTabTitles()
	gpRefreshOffPageContext()


# ==================== tab strip text (captions + inline rename) ====================
# ==================== 标签带文字（标题 + 行内重命名）====================
# Caption derivation and the double-click rename live in GPCenterTabOps. The TabBar widget and
# its signal wiring stay here, because wiring is the composite root's job.
# 标题推导与双击重命名住在 GPCenterTabOps。TabBar 控件及其信号接线留在此处，因为接线是
# 组合根的职责。


# Rewrite every tab caption from its sheet (number/name edits re-derive here).
# 依图纸重写每个标签标题（图号/名称编辑在此重推）。
func gpSyncTabTitles() -> void:
	gpTabOps.gpSyncTabTitles()


# The caption a sheet gets on its tab: "<number> <name>" (see GPCenterTabOps.gpTitleOf).
# 图纸在其标签上的标题：「<编号> <名称>」（见 GPCenterTabOps.gpTitleOf）。
func gpTabTitleOf(gpSheet: GPSheet) -> String:
	return gpTabOps.gpTitleOf(gpSheet)


func gpToSheets() -> Array[GPSheet]:
	var gpOut: Array[GPSheet] = []
	var gpI: int = 0
	for gpTab in gpTabs:
		# Reuse the tab's own GPSheet when present, so sheet-level data (frame size,
		# title block, label mode) survives a save instead of falling back to A3 defaults.
		# 复用标签页自己的 GPSheet（若存在），使图幅/标题栏/语言模式在保存时得以保留，
		# 而非回落成 A3 默认值。
		var gpSheet: GPSheet = gpTab.get("sheet") as GPSheet
		if gpSheet == null:
			gpSheet = GPSheet.new()
		gpSheet.gpId = str(gpTab.get("id", "sheet-" + str(gpI + 1)))
		gpSheet.gpName = str(gpTab.get("title", ""))
		gpSheet.gpIndex = gpI
		gpSheet.gpGraph = gpTab["graph"]
		gpOut.append(gpSheet)
		gpI += 1
	for gpRec in _gpClosedSheets:
		# Closed sheets carry their sheet/graph verbatim — the record IS the model holder.
		# 已关闭图纸原样携带其 sheet/graph —— 记录本身就是模型持有者。
		var gpSheet: GPSheet = gpRec.get("sheet") as GPSheet
		if gpSheet == null:
			continue
		gpSheet.gpId = str(gpRec.get("id", gpSheet.gpId))
		gpSheet.gpName = str(gpRec.get("title", ""))
		gpSheet.gpIndex = gpI
		gpSheet.gpGraph = gpRec.get("graph") as GPPIDGraph
		gpOut.append(gpSheet)
		gpI += 1
	return gpOut


# Replace every open tab with gpSheets (used when opening a project file).
# 用 gpSheets 替换所有打开的标签页（打开工程文件时调用）。
# Existing canvases are torn down first: keeping them would leave orphaned GPCanvas2D
# nodes holding graphs that are no longer part of the project — invisible, but still
# receiving redraws and still holding memory.
# 先拆除既有画布：保留它们会留下持有「已不属于本工程」的图的孤立 GPCanvas2D 节点 ——
# 看不见，但仍在接收重绘、仍占着内存。
func gpLoadSheets(gpSheets: Array) -> void:
	# W13: if a canvas is popped out, the window must come home first — the incoming sheets
	# bring their own canvases and the old ones die below.
	# W13：若有画布被摘出，窗口必须先归位 —— 即将载入的图纸自带画布，旧画布在下方释放。
	gpPaneOps.gpReturnPopoutIfAny()
	for gpTab in gpTabs:
		var gpC: GPCanvas2D = gpTab["canvas"]
		if gpC != null and is_instance_valid(gpC):
			if gpC.get_parent() != null:
				gpC.get_parent().remove_child(gpC)
			gpC.queue_free()
	gpTabs.clear()
	# A different project brings a different sheet set: the old closed registry MUST go too,
	# or hidden sheets of the previous project would leak into the new archive.
	# 换了工程就换了图纸集：旧的关闭注册表也**必须**清掉，否则上一工程的隐藏图纸会
	# 泄漏进新存档。
	_gpClosedSheets.clear()
	gpTabBar.clear_tabs()
	gpActive = -1
	# A different project brings a different convention: drop the old shared standard so the
	# first sheet of the incoming file seeds its own (ADR-36).
	# 换了工程就换了约定：丢掉旧的共享标准，让载入文件的第一张图纸播下自己的（ADR-36）。
	gpProjectStandard = null
	# W13: while the sheets stream in, the tab-changed signal must NOT rebind panes — the
	# assignment happens ONCE below (pane i gets sheet i, the ADR-44 default reading order).
	# W13：图纸流入期间，tab 变化信号**不得**重绑窗格 —— 指派在下方**一次性**完成
	#（窗格 i 得到图纸 i，ADR-44 的默认阅读顺序）。
	_gpLoading = true
	gpPaneOps.gpBeginLoad()
	for gpS in gpSheets:
		var gpSheet: GPSheet = gpS as GPSheet
		if gpSheet == null:
			continue
		_gpAddTabWith(gpSheet.gpName, gpSheet.gpId, gpSheet.gpGraph, gpSheet)
	_gpLoading = false
	# Pane i <- sheet i: the ADR-44 default reading order, applied ONCE by the display
	# coordinator (it also syncs the tab bar, refills the pickers and restyles the panes).
	# 窗格 i <- 图纸 i：ADR-44 的默认阅读顺序，由显示协调器**一次性**应用
	#（它同时同步标签栏、回填选择器并重设窗格样式）。
	gpPaneOps.gpResetToReadingOrder()
	# One final pass: while loading, each tab's list was still incomplete.
	# 最后再推一次：载入过程中每次拿到的列表都还不完整。
	gpSyncProjectGraphs()
	# Sheet numbers and the tab list changed; the off-page flags derive their reference from both.
	# 图号与标签列表都变了；跨图纸旗标正是从这两者推导其交叉编号。
	gpRefreshOffPageContext()
	gpActiveChanged.emit()


# Push a new symbol-definition set to every sheet's canvas (e.g. after exporting
# a custom symbol pack). Also remembered for future sheets.
# 把新的图元定义集推送到每个图纸的画布（如导出自定义图元包后）。同时记录供后续图纸使用。
func gpSetDefs(gpNewDefs: Array[GPSymbolDef]) -> void:
	gpDefs = gpNewDefs
	for gpTab in gpTabs:
		var gpC: GPCanvas2D = gpTab["canvas"]
		gpC.gpDefs = gpNewDefs


# ============================ internal ============================

# The project's numbering standard, created on first use and shared by every tab (ADR-36).
# Installed as each new graph's lazy provider, so the first sheet that numbers something
# establishes the convention and the others inherit exactly that object.
# 工程的编号标准，首次使用时建立并由所有标签页共享（ADR-36）。作为每张新图的惰性来源安装，
# 故第一张需要编号的图纸建立约定，其它图纸继承的正是同一个对象。
func gpProjectStandardOrCreate() -> GPProjectStandard:
	if gpProjectStandard == null:
		gpProjectStandard = GPProjectStandard.gpDefaultStandard()
	return gpProjectStandard


# Push the current tab list into every canvas's tag registry (ADR-36 D6). Uniqueness is then
# judged against the whole project, so sheet 2 can never mint a number sheet 1 already uses.
# 把当前标签页列表推给每个画布的位号注册器（ADR-36 D6）。此后唯一性按整个工程判断，
# 第二张图纸再也不可能铸出第一张已用的号。
# Give a sheet its drawing number (when missing) and fill its empty title-block fields from the
# project info (ADR-38).
# 给图纸分配图号（缺失时），并用项目信息填充其空缺的标题栏字段（ADR-38）。
func _gpEnsureSheetIdentity(gpSheet: GPSheet) -> void:
	if gpSheet == null:
		return
	var gpStd: GPProjectStandard = gpProjectStandard
	if gpStd == null and gpSheet.gpGraph != null:
		gpStd = gpSheet.gpGraph.gpStandard
	if gpStd == null:
		return
	if gpSheet.gpNumber.strip_edges() == "":
		gpSheet.gpAssignNumber(GPSheetNumbering.gpNextNumber(
			GPSheetNumbering.gpUsedNumbers(gpToSheets()), gpStd))
	gpSheet.gpApplyProjectInfo(gpStd)




# Renumber from a whole-project plan: hidden + hand-edited numbers reserve their slots (ADR-38).
# 依全工程规划重编：隐藏图纸与手改号占槽位，手改仍然保留（ADR-38）。
func gpRenumberSheets() -> void:
	var gpStd: GPProjectStandard = gpProjectStandard
	if gpStd == null:
		return
	var gpPlan: Dictionary = GPSheetNumbering.gpPlanRenumber(gpToSheets(), gpTabs.size(), gpStd)
	for gpI in range(gpTabs.size()):
		var gpSheet: GPSheet = (gpTabs[gpI] as Dictionary).get("sheet") as GPSheet
		var gpNo: String = str(gpPlan.get(gpSheet.gpId, "")) if gpSheet != null else ""
		if gpNo != "":
			gpSheet.gpAssignNumber(gpNo)
			gpSheet.gpApplyProjectInfo(gpStd)
			gpTabBar.set_tab_title(gpI, gpTabTitleOf(gpSheet))
	# D09: links FOLLOW the renumber — a NON-manual tag re-mints as
	# "<peer(B) sheet number>-<seq>" (the creation convention); a manual tag is a deliberate
	# choice and stays. A closed (hidden) sheet keeps its own number, so a link pointing at
	# one still mints from the last number it had.
	# D09：link **跟随**重编号 —— 非手改编号按「<对端(B)图号>-<序号>」重铸（与创建同惯例）；
	# 手改编号是刻意选择，保持不动。关闭（隐藏）图纸保留自己的编号，指向它的 link 仍以
	# 其最后编号铸号。
	var gpNumbers: Dictionary = {}
	for gpTabRaw in gpTabs:
		var gpSheetNum: GPSheet = (gpTabRaw as Dictionary).get("sheet") as GPSheet
		if gpSheetNum != null and gpSheetNum.gpId != "":
			gpNumbers[gpSheetNum.gpId] = gpSheetNum.gpNumber
	# The re-mint itself is a pure store function (headless-pinned); the refresh below
	# republishes the render snapshot so the flags show the new numbers immediately.
	# 重铸本身是 store 纯函数（headless 钉测）；下方刷新重发渲染快照，使旗标立即显示新号。
	GPOffPageStore.gpRenumberTags(gpOffPageLinks, gpNumbers)
	# Renumbering rewrites the very numbers the off-page flags display.
	# 重编号改写的正是跨图纸旗标所显示的号。
	gpRefreshOffPageContext()


# Apply one project standard to every tab (B: the dialog edits a copy, then hands it over once).
# 把同一套项目标准套用到每个标签页（B：对话框编辑副本，然后一次性交出）。
func gpApplyStandard(gpStd: GPProjectStandard) -> void:
	if gpStd == null:
		return
	gpProjectStandard = gpStd
	var gpI: int = 0
	for gpTabRaw in gpTabs:
		var gpCanvasOne: GPCanvas2D = (gpTabRaw as Dictionary).get("canvas") as GPCanvas2D
		if gpCanvasOne != null:
			gpCanvasOne.gpApplyStandard(gpStd)
		var gpSheetOne: GPSheet = (gpTabRaw as Dictionary).get("sheet") as GPSheet
		if gpSheetOne != null:
			gpSheetOne.gpGraph.gpAdoptStandard(gpStd)
			gpSheetOne.gpIndex = gpI
			_gpEnsureSheetIdentity(gpSheetOne)
			gpTabBar.set_tab_title(gpI, gpTabTitleOf(gpSheetOne))
		gpI += 1
	# Applying a standard can mint drawing numbers for sheets that had none (see
	# _gpEnsureSheetIdentity), which changes what every off-page flag displays.
	# 套用标准会给原本没有图号的图纸铸号（见 _gpEnsureSheetIdentity），从而改变每个跨图纸旗标显示的内容。
	gpRefreshOffPageContext()


func gpSyncProjectGraphs() -> void:
	# The project owns OPEN and CLOSED graphs alike — a hidden sheet is still in the project.
	# 工程同时拥有**打开与关闭**的图 —— 隐藏的图纸仍在工程里。
	var gpGraphs: Array = []
	for gpTabRaw in gpTabs:
		var gpGraphOne: GPPIDGraph = (gpTabRaw as Dictionary).get("graph") as GPPIDGraph
		if gpGraphOne != null:
			gpGraphs.append(gpGraphOne)
	for gpRec in _gpClosedSheets:
		var gpGraphOff: GPPIDGraph = gpRec.get("graph") as GPPIDGraph
		if gpGraphOff != null:
			gpGraphs.append(gpGraphOff)
	for gpTabRaw in gpTabs:
		var gpCanvasOne: GPCanvas2D = (gpTabRaw as Dictionary).get("canvas") as GPCanvas2D
		if gpCanvasOne != null:
			gpCanvasOne.gpSetProjectGraphs(gpGraphs)


# ============================ 内部方法 ============================
# Create a sheet with the given title and wire it into the tab bar / body.
# 以给定标题创建图纸并接入标签栏 / 画布体。
# [param gpId] stable identity; empty is fine for a brand-new tab (gpToSheets() derives one).
# [param gpId] 稳定标识；全新标签页留空亦可（gpToSheets() 会推导一个）。
# [param gpSheetIn] when non-null the tab adopts THIS sheet's frame/title-block settings.
# [param gpSheetIn] 非 null 时，该标签页沿用**这张图纸**的图框/标题栏设置。
func _gpAddTabWith(gpTitle: String, gpId: String = "", gpGraphIn: GPPIDGraph = null,
		gpSheetIn: GPSheet = null) -> void:
	var gpGraph: GPPIDGraph = gpGraphIn if gpGraphIn != null else GPPIDGraph.new()
	# ADR-36: every tab belongs to the SAME project, so it adopts the project's numbering
	# standard instead of starting from its own factory copy — without this every new sheet
	# began handing out P-1001 again (the cross-sheet duplicate that started this task).
	# When the file carries rules, the first tab seeds the project standard and every later
	# tab adopts it; when it does not, each tab gets the LAZY provider, so the standard is created once and shared.
	# ADR-36：每个标签页都属于同一个工程，故采纳工程的编号标准，而不是从自己的出厂副本起步——缺了这一步，每张新图纸都会再从 P-1001 发号（正是引发本任务的跨页重复）。
	# 文件带规则时，第一页播下工程标准、后续每页采纳；不带规则时，每页拿到**惰性**来源，故标准只会被「第一个需要它的页」建立一次，此后共享。
	if gpProjectStandard == null and gpGraph.gpStandard != null:
		gpProjectStandard = gpGraph.gpStandard
	if gpProjectStandard != null:
		gpGraph.gpAdoptStandard(gpProjectStandard)
	else:
		gpGraph.gpStandardProvider = Callable(self, "gpProjectStandardOrCreate")
	var gpSheet: GPSheet = gpSheetIn
	if gpSheet == null:
		gpSheet = GPSheet.gpNew(gpId, gpTitle, gpTabs.size(), GPOwnershipGuard.gpOwnerStamp()) # W17 D3: unauth session -> "" (unowned), never "local" / 未鉴权会话给 ""（无主），绝不落 "local"
		# W13 fix (user feedback 2026-11-11): a fresh sheet is numbered NOW — std template when adopted, bare sequence otherwise; survival stays with gpAssignNumber (ADR-38), this only mints the FIRST number. / W13 修复：新图纸立即发号（有标准走模板、否则裸序号）；手改存活仍归 gpAssignNumber，此处只铸第一枚编号。
		if gpSheet.gpNumber.is_empty():
			gpSheet.gpAssignNumber(GPSheetNumbering.gpNextNumber(
				GPSheetNumbering.gpUsedNumbers(gpToSheets()), gpProjectStandard))
	gpSheet.gpGraph = gpGraph
	_gpEnsureSheetIdentity(gpSheet)
	var gpCanvas: GPCanvas2D = GPCanvas2D.new()
	gpCanvas.gpGraph = gpGraph
	gpCanvas.gpDefs = gpDefs
	# ADR-45 D2d follow-up (user feedback 2026-11-05): a connector's TOP legend line is
	# DERIVED on the PEER sheet's topology (the nearest device along the line), so ANY
	# sheet's structural change can stale ANY OTHER sheet's flag text. This sheet's own
	# repaint is the binder's business; here we route every graph change into the off-page
	# context refresh, which re-derives the snapshot and repaints EVERY tab's views.
	# Dragging fires nothing during the move (the tool drives views directly) and the commit
	# fires once — and a load is swallowed by the _gpLoading guard, one refresh at the end.
	# ADR-45 D2d 后续（用户反馈 2026-11-05）：连接符**上一行**的位号在**对端**图纸的拓扑上
	# 推导（沿线最近设备），故**任何**图纸的结构变更都可能让**其它**图纸的旗标文字陈旧。
	# 本图自己的重绘归绑定器管；此处把每次图变更汇入跨图纸上下文刷新 —— 重新推导快照并
	# 重绘**所有**标签页的视图。拖拽在拖动中不发射（工具直接驱动视图）、提交时一次；
	# 载入由 _gpLoading 守卫吞掉、末尾统一刷一次。
	if not gpGraph.gpGraphChanged.is_connected(_gpOnGraphTouched):
		gpGraph.gpGraphChanged.connect(_gpOnGraphTouched)
	# Sheet-level data feeds cross-sheet display too (user feedback 2026-11-05, round 7):
	# the flag legend reads the DRAWING NUMBER and the tab caption shows "<number> <name>",
	# so a title-block edit (or a DRC number repair) must republish the snapshot and refresh
	# the captions — the round-5 lesson extended to the sheet's own fields.
	# 图纸级数据同样喂养跨图显示（用户反馈 2026-11-05 第七轮）：旗标图例读的是**图号**、标签
	# 标题是「<图号> <名称>」，故图签编辑（或 DRC 补号）必须重发快照并刷新标题 —— 第五轮的
	# 教训推广到图纸自身字段。
	if gpSheet != null and not gpSheet.gpSheetChanged.is_connected(_gpOnSheetTouched):
		gpSheet.gpSheetChanged.connect(_gpOnSheetTouched)
	# Hand the sheet to the canvas so its frame renderer knows the size and title block.
	# 把图纸交给画布，使其图框渲染器知道图幅与标题栏。
	gpCanvas.gpSetSheet(gpSheet)
	# W13 (ADR-44): the canvas is NO longer a hidden child of gpBody waiting for its turn —
	# it lives unparented until a pane (or the pop-out window) takes it. Visibility is the
	# pane's business now.
	# W13（ADR-44）：画布**不再**是 gpBody 下等待轮候的隐藏子节点 —— 在窗格（或摘出窗口）
	# 认领它之前它没有父节点。可见性从此归窗格管。
	var gpTab: Dictionary = {"id": gpId, "title": gpTitle, "graph": gpGraph, "canvas": gpCanvas,
		"sheet": gpSheet, "owner": gpSheet.gpOwner}
	gpTabs.append(gpTab)
	gpTabBar.add_tab(gpTabTitleOf(gpSheet))
	var gpIdx: int = gpTabs.size() - 1
	gpSyncProjectGraphs()
	gpOnCanvasReady.emit(gpCanvas)
	# W13: route the new sheet into the ACTIVE pane via the tab bar (one code path with a
	# user click); during a project load the pane assignment happens once at the end.
	# W13：新图纸经标签栏路由进**活动**窗格（与用户点击同一条路径）；工程载入期间窗格指派
	# 在末尾一次性完成。
	if _gpLoading:
		_gpTabSyncing = true
		gpTabBar.current_tab = gpIdx
		_gpTabSyncing = false
	else:
		gpTabBar.current_tab = gpIdx
	gpActiveChanged.emit()
	# The tab list grew (or a whole project was just loaded): the off-page flags derive their
	# reference from {sheet_id: number}, so the snapshot must follow every change to it.
	# 标签列表增长（或整个工程刚载入）：跨图纸旗标从 {sheet_id: 图号} 推导其交叉编号，
	# 故快照必须跟随它的每一次变化。
	gpRefreshOffPageContext()


# ==================== multi-view display (ADR-44) ====================
# ==================== 多视图显示（ADR-44）====================
# The display topology — panes, splits, the pop-out window, per-pane pickers — lives in
# GPCenterPaneOps. Only the MODE (gpLayoutMode) and the active sheet (gpActive) stay here,
# because they are document-side facts the shell reads by name.
# 显示拓扑 —— 窗格、分隔、摘出窗口、每窗格选择器 —— 住在 GPCenterPaneOps。此处只留**模式**
#（gpLayoutMode）与活动图纸（gpActive），因为它们是外壳按名字读取的文档侧事实。


# Switch the layout mode (persisted; the pane<->sheet bindings are session state).
# 切换布局模式（模式持久化；窗格与图纸的绑定是会话状态）。
func gpSetLayoutMode(gpMode: int) -> void:
	gpPaneOps.gpSetLayoutMode(gpMode)


# The canvas under a SCREEN point, pop-out window included (W13-S8 drag-to-connect).
# 屏幕点下的画布，含摘出窗口（W13-S8 拖拽连线）。
func gpCanvasAtScreenPoint(gpScreen: Vector2) -> GPCanvas2D:
	return gpPaneOps.gpCanvasAtScreenPoint(gpScreen)


# Whether a sheet is currently shown in any pane or the pop-out window.
# 某图纸当前是否显示在任何窗格或摘出窗口中。
func gpSheetVisible(gpSheetId: String) -> bool:
	return gpPaneOps.gpSheetVisible(gpSheetId)


# D2 navigation: open a sheet in an EMPTY pane when one exists (else rebind the active pane).
# D2 导航：有空窗格时在其中打开图纸（否则重绑活动窗格）。
func gpOpenSheetInEmptyPane(gpSheetId: String) -> bool:
	return gpPaneOps.gpOpenSheetInEmptyPane(gpSheetId)


# ADR-43: reveal a peer sheet, preferring the pane that already shows it.
# ADR-43：揭示对端图纸，优先使用已显示它的窗格。
func gpRevealPeerSheet(gpSheetId: String) -> bool:
	return gpPaneOps.gpRevealPeerSheet(gpSheetId)


# Pop the ACTIVE pane's canvas out (menu command; a no-op while a window is already open).
# 把**活动**窗格的画布摘出（菜单命令；已有窗口开着时为空操作）。
func gpPopoutActive() -> void:
	gpPaneOps.gpPopoutActive()


# Bring the popped-out canvas home (menu command).
# 让摘出的画布归位（菜单命令）。
func gpReturnPopout() -> void:
	gpPaneOps.gpReturnPopout()


# Pop the sheet of one pane out into the floating window.
# 把某窗格的图纸摘出到浮窗。
func gpPopoutPane(gpPane: GPCanvasPane) -> void:
	gpPaneOps.gpPopoutPane(gpPane)


# The canvas showing the sheet with this id, wherever it lives (pane or pop-out window).
# 显示该 id 图纸的画布，无论它住在哪（窗格或摘出窗口）。
func gpCanvasForSheetId(gpSheetId: String) -> GPCanvas2D:
	return gpPaneOps.gpCanvasForSheetId(gpSheetId)


# ==================== seams the display coordinator needs ====================
# ==================== 显示协调者所需的宿主接缝 ====================

# Point the tab bar at gpIdx WITHOUT letting the change bounce back into a pane rebind.
# 把标签栏指向 gpIdx，且**不**让这次变化回弹成窗格重绑。
func gpSyncTabBarQuietly(gpIdx: int) -> void:
	_gpTabSyncing = true
	gpTabBar.current_tab = gpIdx
	_gpTabSyncing = false


# Announce that the active sheet moved. Emitted from here, never from the display coordinator,
# because the signal is part of THIS class's public contract.
# 宣告活动图纸已变。由本类发射、绝不由显示协调者发射，因为该信号是**本类**公开契约的一部分。
func gpEmitActiveChanged() -> void:
	gpActiveChanged.emit()


# The canvas of sheet tab gpS (null when out of range or empty). Public because the display
# coordinator resolves "which canvas belongs to this tab" through the tab record, which only
# the root owns.
# 图纸标签 gpS 的画布（越界或空时为 null）。公开，因为显示协调者要经标签记录解析
#「这张标签属于哪个画布」，而记录只由根类持有。
func gpCanvasOfTab(gpS: int) -> GPCanvas2D:
	if gpS < 0 or gpS >= gpTabs.size():
		return null
	return gpTabs[gpS]["canvas"] as GPCanvas2D

# Re-open a closed sheet: rebuild its VIEW (canvas) around the surviving model and move the
# record back to the open tabs. Returns the new tab index (-1 on a bad index). The model was
# never freed — this is cheap.
# 重开一张已关闭图纸：围绕存活的模型重建其**视图**（画布），记录移回打开标签。
# 返回新标签下标（坏下标为 -1）。模型从未被释放 —— 这一步很轻。
func gpReopenClosed(gpClosedIdx: int) -> int:
	if gpClosedIdx < 0 or gpClosedIdx >= _gpClosedSheets.size():
		return -1
	var gpRec: Dictionary = _gpClosedSheets[gpClosedIdx]
	var gpGraph: GPPIDGraph = gpRec.get("graph") as GPPIDGraph
	var gpSheet: GPSheet = gpRec.get("sheet") as GPSheet
	if gpGraph == null or gpSheet == null:
		return -1
	var gpTitle: String = str(gpRec.get("title", ""))
	var gpId: String = str(gpRec.get("id", ""))
	_gpClosedSheets.remove_at(gpClosedIdx)
	# _gpAddTabWith adopts the GIVEN graph/sheet and builds a fresh canvas around them —
	# exactly a re-open; nothing else needs hand-wiring.
	# _gpAddTabWith 会采纳**给定的** graph/sheet 并围绕它们建新画布 —— 这正是重开；
	# 无需任何额外接线。
	_gpAddTabWith(gpTitle, gpId, gpGraph, gpSheet)
	gpPaneOps.gpFillPickers()
	return gpTabs.size() - 1


# Active tab changed via the tab bar (a click, or a programmatic sync): show that sheet in
# the ACTIVE pane and notify the host.
# 通过标签栏切换活动页（点击或程序同步）：在**活动**窗格中显示该图纸并通知宿主。
func _gpOnTabChanged(gpIdx: int) -> void:
	if _gpTabSyncing or _gpLoading:
		return
	if gpIdx < 0 or gpIdx >= gpTabs.size():
		return
	# D02: the pop-out route emits inside _gpFocusPopout — consuming here avoids a double
	# gpActiveChanged.
	# D02：摘出路由在 _gpFocusPopout 内部发信号 —— 在此消费，避免 gpActiveChanged 发两次。
	if gpPaneOps.gpBindActivePane(gpIdx):
		return
	gpActiveChanged.emit()


# A tab's close button was pressed: drop that sheet (never close the last one).
# 某标签页关闭按钮被按下：移除该图纸（永不关闭最后一张）。
func _gpOnTabClose(gpIdx: int) -> void:
	if gpTabs.size() <= 1:
		return
	# Closing a tab now only HIDES the sheet (user feedback 2026-11-04): the model stays
	# alive, so cross-sheet links ending on it stay valid too — no confirmation, no link
	# deletion. Real sheet deletion belongs to project management (W13).
	# 关闭标签现在只是**隐藏**图纸（用户反馈 2026-11-04）：模型保持存活，落在其上的
	# 跨图纸连接也随之继续有效 —— 无需确认框、无需删 link。真删除归项目管理（W13）。
	_gpCloseTabNow(gpIdx)


# The sheet id of the tab at gpIdx ("" when out of range).
# 下标 gpIdx 处标签页的图纸 id（越界为 ""）。
func _gpSheetIdAt(gpIdx: int) -> String:
	if gpIdx < 0 or gpIdx >= gpTabs.size():
		return ""
	var gpC: GPCanvas2D = gpTabs[gpIdx]["canvas"] as GPCanvas2D
	return gpC.gpSheet.gpId if gpC.gpSheet != null else ""


# A human label for a sheet id: its tab name (the number rides the name's prefix); a missing
# sheet degrades to "?" — honest, like the flags.
# 图纸 id 的人类标签：标签名（图号含在名字里）；找不到时降级为 "？" —— 与旗标一样诚实。
func _gpSheetLabelOf(gpSheetId: String) -> String:
	for gpI in range(gpTabs.size()):
		if _gpSheetIdAt(gpI) == gpSheetId:
			return str(gpTabs[gpI].get("title", gpSheetId))
	# Closed (hidden) sheets keep their names too — a link's peer label must not degrade
	# to "?" just because the peer's tab is closed.
	# 已关闭（隐藏）的图纸同样保名 —— link 对端的标签不能只因对端标签被关就降级为 "？"。
	for gpRec in _gpClosedSheets:
		if str(gpRec.get("id", "")) == gpSheetId:
			return str(gpRec.get("title", gpSheetId))
	return GPOffPageIndex.GP_UNRESOLVED_TEXT


func _gpCloseTabNow(gpIdx: int) -> void:
	var gpTab: Dictionary = gpTabs[gpIdx]
	var gpC: GPCanvas2D = gpTab["canvas"]
	# W13: the canvas may live in a pane host or in the pop-out window — detach from wherever
	# it actually is. If THIS sheet was the popped-out one, drop the window with it.
	# W13：画布可能住在窗格承载区或摘出窗口里 —— 从**实际所在处**摘下。若被关的正是
	# 已摘出的那张，窗口随之撤下。
	# D01: if THIS sheet was the popped-out one, the window must come down with it — the
	# pop-state itself is cleared by the model inside gpForgetSheet.
	# D01：若被关的正是已摘出的那张，窗口必须随之撤下 —— 弹窗状态由 gpForgetSheet 内的
	# 模型清掉。
	gpPaneOps.gpDetachForClose(gpIdx, gpC)
	if gpC.get_parent() != null:
		gpC.get_parent().remove_child(gpC)
	gpC.queue_free()
	# HIDE, not delete (user feedback 2026-11-04): the sheet/graph record moves to the
	# closed registry — saves keep the data, pickers can re-open it. Only the VIEW (canvas)
	# is destroyed; it is rebuilt on re-open.
	# 隐藏，而非删除（用户反馈 2026-11-04）：sheet/graph 记录移入关闭注册表 ——
	# 保存保留数据、选择器可重新打开。只有**视图**（画布）被销毁；重开时重建。
	gpTab["canvas"] = null
	_gpClosedSheets.append(gpTab)
	gpTabs.remove_at(gpIdx)
	gpTabBar.remove_tab(gpIdx)
	# Have the display coordinator peel this sheet out of every view (A1: ONE model call),
	# then follow its answer for the active sheet.
	# 由显示协调者把这张图纸从每个视图中剥出（A1：**一次**模型调用），随后跟随它的答复
	# 设定活动图纸。
	var gpPaneSheet: int = gpPaneOps.gpForgetSheet(gpIdx)
	gpActive = gpPaneSheet
	if gpPaneSheet >= 0:
		gpSyncTabBarQuietly(gpPaneSheet)
	gpSyncProjectGraphs()
	# Hiding a sheet does NOT invalidate its links (the graph stays alive) — the republish
	# here only refreshes the {sheet_id: number} snapshot the flags read.
	# 隐藏图纸**不会**使其 link 失效（图仍存活）—— 这里重发只是为了刷新旗标读取的
	# {sheet_id: 图号} 快照。
	gpRefreshOffPageContext()
	gpActiveChanged.emit()


# Fullscreen toggle: remember state, relabel the button, and forward to the host.
# 全屏切换：记录状态、重设按钮文字，并转发给宿主。
func _gpOnFullscreenToggle(gpOn: bool) -> void:
	gpFullscreen = gpOn
	if gpFullBtn != null:
		# Icon-only button: state lives in the accent plate; only the tooltip changes.
		# 纯图标按钮：状态由 accent 色块承载；仅提示语随状态变化。
		gpFullBtn.tooltip_text = I18n.gpTr("center.fullscreen_exit") if gpOn else I18n.gpTr("center.fullscreen_tip")
	gpFullscreenToggled.emit(gpOn)


# Locale changed: refresh the static header button labels.
# 语言变化：刷新头部静态按钮文字。
func _gpOnLocale(_gpLocale: String) -> void:
	# Titles are user-facing sheet names; keep them. Only refresh the button labels.
	# 标题是用户可见的图纸名，保持不变；仅刷新按钮文字。
	if gpFullBtn != null:
		gpFullBtn.tooltip_text = I18n.gpTr("center.fullscreen_exit") if gpFullscreen else I18n.gpTr("center.fullscreen_tip")




# Paint the canvas working-area background (brightest tier) so the sheet stands out
# from the darker side docks; canvas content draws on top.
# 自绘画布工作区背景（最亮一档），使图纸从较暗侧栏中凸显；画布内容绘制于其上。
func _draw() -> void:
	GPChromeStyle.gpDraw(self, GPChromeStyle.GP_DOCK_BG, 0)


# Paint the canvas working area (gpBody) in the canvas tint; content draws above.
# 以画布色绘制绘图工作区（gpBody）；画布内容绘制于其上。
func _gpDrawBodyBg() -> void:
	GPChromeStyle.gpDraw(gpBody, GPChromeStyle.GP_CANVAS_BG, 0)
