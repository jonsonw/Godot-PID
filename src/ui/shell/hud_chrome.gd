class_name GPHudChrome
extends Control
# Copyright © 2026 Jonson Wang
# HUD chrome (2026-12-29, W20 track 2): the 3A-game-style shell — the classic CAD chrome REPARENTED into floating surfaces (four draggable corner clusters + bottom status strip + slide-in panels); zero re-routing, corner buttons emit EXISTING menu action ids; LAYERING: root IGNORE, only chips (STOP) and panels STOP so canvas gestures pass through.
# HUD chrome（2026-12-29，W20 轨道2）：3A 游戏式外壳 —— 经典 CAD chrome **重挂载**为浮层（四可拖拽角簇 + 底部状态条 + 滑入面板）；零重路由，角簇按钮逐字发既有菜单动作 id；分层：root IGNORE，仅 chip（STOP）与面板 STOP，画布手势直通。

# A generic menu action id was requested. / 请求了一个通用菜单动作 id（view_zoom_in / file_save 等）。
signal gpHudAction(gpId: String)

signal gpMenuRequested # ☰ pressed → coordinator opens the HUD menu overlay. / ☰ → 协调者开菜单层。

signal gpPaletteRequested # ⌘K pressed → coordinator toggles the W19 palette. / ⌘K → 切换命令面板。

# 背包 pressed → coordinator toggles the symbol backpack (chip-button path). / 背包按下 → 协调者切换图元背包（chip 按钮路径）。
signal gpBagRequested
signal gpManagerRequested # 项目 pressed → coordinator relays to boot root gpShowManager. / 项目 → 协调者中继给 boot root 的 gpShowManager。

signal gpWorkbenchToggled(gpOn: bool) # F2 workbench; coordinator mirrors into the status bar. / F2 工作台；协调者镜像进状态栏。

# M key: the all-sheets overview map. / M 键：全图纸概览地图。
signal gpSheetMapRequested

const GP_MARGIN: float = 10.0
const GP_TOP_BAND: float = 44.0
const GP_BOTTOM_BAND: float = 52.0
const GP_LEFT_W: float = 248.0

# The right slide-in property panel (built here; the coordinator drives it by selection).
# 右侧滑入属性面板（在此构建；协调者按选中驱动它）。
var gpPropPanel: GPHudPropertyPanel = null

var gpStatusBox: HBoxContainer = null # Status strip inner box; the readiness mini bar parks here (phase 5). / 状态条内层盒；就绪度迷你条停于此（阶段5）。

# Left floating library panel + its open state. / 左侧浮动图元库面板及其开合状态。
var _gpLeftPanel: GPHudFloatPanel = null
var _gpLeftOpen: bool = false

# Buttons keyed by i18n key for locale refresh. / 以 i18n 键为键的按钮表，供语言刷新。
var _gpBtns: Dictionary = {}

# Views dropdown (grid / minimap / layouts) + the ☰ anchor button. / 视图下拉 + ☰ 锚定按钮。
var _gpViewsPopup: PopupMenu = null

# The ☰ button, kept for the overlay's anchor. / ☰ 按钮，供菜单层锚定。
var _gpMenuBtn: Button = null

# Corner chips, positioned MANUALLY in _gpLayout (MINSIZE presets bake offsets while EMPTY).
# 四角簇 chip，由 _gpLayout 手工定位（MINSIZE 预设会在 chip 为空时提前固化 offsets）。
var _gpChips: Dictionary = {}

# Chip dragging: current chip, press position, offset-at-drag-start (Settings.gpHudUi).
# 角簇拖拽：当前 chip、按下位置、起拖偏移（经 Settings.gpHudUi 持久化）。
var _gpDragKey: String = ""
var _gpDragPressPos: Vector2 = Vector2.ZERO
var _gpDragOrigin: Vector2 = Vector2.ZERO


# Build every HUD surface. The two reparented classic nodes arrive ready-built.
# 构建全部 HUD 表面。两个被重挂载的经典节点已就绪传入。
func gpBuild(gpStatusBar: Control, gpLeftDock: Control) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_gpBuildClusterBar()
	_gpBuildStatusStrip(gpStatusBar)
	_gpBuildLeftPanel(gpLeftDock)
	gpPropPanel = GPHudPropertyPanel.new()
	gpPropPanel.gpBuild()
	add_child(gpPropPanel)
	resized.connect(_gpLayout)
	_gpLayout.call_deferred()
	I18n.gpLocaleChanged.connect(_gpRefreshTexts)


# ============================ corner clusters / 四角功能簇 ============================

# Merged action bar (user ruling 2027-01-02): ☰ ⌘K zoom/fit 视图▾ ⚙ in ONE chip, SCREEN-CENTRE
# default; grip drag + persisted offset ("chip_bar") unchanged. / 合并动作条（用户裁定 2027-01-02）：☰ ⌘K 缩放/适图/视图▾ ⚙ 同一枚 chip，默认屏幕居中；拖拽与偏移持久化（"chip_bar"）照旧。
func _gpBuildClusterBar() -> void:
	var gpBox: HBoxContainer = _gpClusterBox("bar")
	# ☰ — the HUD menu overlay (built by the coordinator). / ☰ —— HUD 菜单层（协调者构建）。
	var gpMenuBtn: Button = _gpIconButton("hud.menu", "res://assets/icons/menu.svg")
	gpMenuBtn.pressed.connect(func() -> void: gpMenuRequested.emit())
	gpBox.add_child(gpMenuBtn)
	_gpMenuBtn = gpMenuBtn
	# ⌘K — the command palette launcher (same funnel as the menu item tool_command_palette).
	# ⌘K —— 命令面板入口（与菜单项 tool_command_palette 同一漏斗）。
	var gpKBtn: Button = _gpTextButton("hud.palette", "⌘K")
	gpKBtn.pressed.connect(func() -> void: gpPaletteRequested.emit())
	gpBox.add_child(gpKBtn)
	# Zoom trio reuses the menu action ids verbatim (the canvas handlers answer them).
	# 缩放三键逐字复用菜单动作 id（画布处理器响应它们）。
	for gpSpec: Array in [["menu.view_zoom_in", "res://assets/icons/zoom_in.svg"],
			["menu.view_zoom_out", "res://assets/icons/zoom_out.svg"],
			["menu.view_fit", "res://assets/icons/fit.svg"]]:
		var gpBtn: Button = _gpIconButton(str(gpSpec[0]), str(gpSpec[1]))
		gpBtn.pressed.connect(_gpOnActionPressed.bind(str(gpSpec[0])))
		gpBox.add_child(gpBtn)
	# 视图▾ — grid / minimap / multi-view layouts, all existing action ids.
	# 视图▾ —— 网格 / 小地图 / 多视图布局，全部既有动作 id。
	var gpViewsBtn: Button = _gpTextButton("hud.views", I18n.gpTr("hud.views"))
	gpViewsBtn.pressed.connect(_gpOpenViewsPopup.bind(gpViewsBtn))
	gpBox.add_child(gpViewsBtn)
	# 💾 save — ALWAYS-VISIBLE save entry (user report 2027-01-02: "nowhere to save"); the
	# keyboard path (Ctrl/Cmd+S) stays parallel. / 💾 保存 —— **常显**保存入口（用户报告
	# 2027-01-02「没地方保存」）；键盘路径（Ctrl/Cmd+S）并行保留。
	var gpSaveBtn: Button = _gpIconButton("menu.file_save", "res://assets/icons/file_save.svg")
	gpSaveBtn.pressed.connect(_gpOnActionPressed.bind("file_save"))
	gpBox.add_child(gpSaveBtn)
	# ⚙ settings. / ⚙ 设置。
	var gpGearBtn: Button = _gpIconButton("menu.tool_settings", "res://assets/icons/gear.svg")
	gpGearBtn.pressed.connect(_gpOnActionPressed.bind("tool_settings"))
	gpBox.add_child(gpGearBtn)
	# 图元库 / 背包 / 项目 — merged from the old bottom-left chip + corner pill (user ruling
	# 2027-01-02); the whole bar stays grip-draggable. / 图元库 / 背包 / 项目 —— 自原左下芯片
	# 与右下胶囊并入（用户裁定 2027-01-02）；整条仍可把手拖拽。
	var gpLibBtn: Button = _gpTextButton("hud.library", I18n.gpTr("hud.library"))
	gpLibBtn.pressed.connect(gpToggleLibrary)
	gpBox.add_child(gpLibBtn)
	var gpBagBtn: Button = _gpTextButton("hud.bag", I18n.gpTr("hud.bag"))
	gpBagBtn.pressed.connect(func() -> void: gpBagRequested.emit())
	gpBox.add_child(gpBagBtn)
	var gpProjBtn: Button = _gpTextButton("hud.projects", I18n.gpTr("pc.switch_btn"))
	gpProjBtn.pressed.connect(func() -> void: gpManagerRequested.emit())
	gpBox.add_child(gpProjBtn)


# Bottom strip hosts the REPARENTED status bar; gpSetState contract intact. / 底部状态条收纳**重挂载**的状态栏；gpSetState 契约不变。
func _gpBuildStatusStrip(gpStatusBar: Control) -> void:
	var gpChip: PanelContainer = PanelContainer.new()
	gpChip.mouse_filter = Control.MOUSE_FILTER_PASS
	gpChip.tooltip_text = I18n.gpTr("hud.drag_hint")
	gpChip.add_theme_stylebox_override("panel", _gpChipStyle())
	gpChip.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	add_child(gpChip)
	_gpChips["status"] = gpChip
	var gpBox: HBoxContainer = HBoxContainer.new()
	gpBox.add_theme_constant_override("separation", 4)
	gpChip.add_child(gpBox)
	gpStatusBox = gpBox
	gpBox.add_child(_gpMakeGrip("status"))
	var gpOld: Node = gpStatusBar.get_parent()
	if gpOld != null:
		gpOld.remove_child(gpStatusBar)
	gpStatusBar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	gpBox.add_child(gpStatusBar)


# The left floating palette hosts the REPARENTED left dock (toolbar block + symbol grid).
# 左侧浮动图元库收纳**重挂载**的左栏（工具块 + 图元网格），开箱提供拖动/缩放/持久化/回位。
func _gpBuildLeftPanel(gpLeftDock: Control) -> void:
	_gpLeftPanel = GPHudFloatPanel.new()
	_gpLeftPanel.name = "HudLeftPanel"
	_gpLeftPanel.gpSetup("left", "hud.library")
	# X = close (property-panel affordance); reopen via ▸ 图元库 / chip / B. / X = 关闭；重开走 chip / B。
	var gpCloseBtn: Button = _gpIconButton("hud.close", "res://assets/icons/close.svg")
	gpCloseBtn.custom_minimum_size = Vector2(24.0, 24.0)
	gpCloseBtn.add_theme_constant_override("icon_max_width", 14)
	gpCloseBtn.pressed.connect(func() -> void: _gpSetLeftOpen(false))
	_gpLeftPanel.gpHeader.add_child(gpCloseBtn)
	_gpLeftPanel.gpHeader.move_child(gpCloseBtn, _gpLeftPanel.gpHeader.get_child_count() - 2)
	add_child(_gpLeftPanel)
	_gpLeftPanel.gpSetBody(gpLeftDock)
	_gpLeftPanel.visible = false
	_gpLeftPanel.gpGeoReset.connect(_gpLayout.call_deferred) # Reset re-docks at the DEFAULT rect = re-run layout. / 回位 = 重跑布局。
	_gpLeftPanel.gpEscPressed.connect(func() -> void: _gpSetLeftOpen(false)) # ESC re-docks too. / ESC 同样贴回停靠位。


# One rounded translucent chip for corner key; position set by _gpLayout. / 圆角半透明 chip；位置由 _gpLayout 设定。
func _gpClusterBox(gpKey: String) -> HBoxContainer:
	var gpChip: PanelContainer = PanelContainer.new()
	gpChip.mouse_filter = Control.MOUSE_FILTER_PASS # Padding never swallows canvas clicks; inner buttons + grip (STOP) consume their own. / 框留白不吞画布点击；内部按钮与把手（STOP）各自消费。
	gpChip.tooltip_text = I18n.gpTr("hud.drag_hint")
	gpChip.add_theme_stylebox_override("panel", _gpChipStyle())
	gpChip.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	add_child(gpChip)
	_gpChips[gpKey] = gpChip
	var gpBox: HBoxContainer = HBoxContainer.new()
	gpBox.add_theme_constant_override("separation", 4)
	gpBox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Grip handle first (left end of every corner cluster). / 把手居首（各角簇左端）。
	gpBox.add_child(_gpMakeGrip(gpKey))
	gpChip.add_child(gpBox)
	return gpBox


# Flat icon / text buttons in the quick-toolbar hover style. / 快捷工具栏同款悬停样式的扁平按钮。
func _gpIconButton(gpKey: String, gpIconPath: String) -> Button:
	var gpBtn: Button = Button.new()
	gpBtn.flat = true
	gpBtn.focus_mode = Control.FOCUS_NONE
	gpBtn.tooltip_text = I18n.gpTr(gpKey)
	gpBtn.set_meta("gpKey", gpKey)
	var gpIcon: Texture2D = load(gpIconPath) as Texture2D
	if gpIcon != null:
		gpBtn.icon = gpIcon
	gpBtn.add_theme_constant_override("icon_max_width", 16)
	gpBtn.custom_minimum_size = Vector2(26.0, 24.0)
	_gpApplyHoverStyles(gpBtn)
	_gpBtns[gpKey] = gpBtn
	return gpBtn


# Flat text button. / 扁平文本按钮。
func _gpTextButton(gpKey: String, gpText: String) -> Button:
	var gpBtn: Button = Button.new()
	gpBtn.flat = true
	gpBtn.focus_mode = Control.FOCUS_NONE
	gpBtn.text = gpText
	gpBtn.tooltip_text = I18n.gpTr(gpKey)
	gpBtn.set_meta("gpKey", gpKey)
	gpBtn.add_theme_font_size_override("font_size", 12)
	gpBtn.custom_minimum_size = Vector2(0.0, 24.0)
	_gpApplyHoverStyles(gpBtn)
	_gpBtns[gpKey] = gpBtn
	return gpBtn


func _gpApplyHoverStyles(gpBtn: Button) -> void:
	var gpHover: StyleBoxFlat = StyleBoxFlat.new()
	gpHover.bg_color = GPChromeStyle.GP_SPLIT_HI
	gpHover.set_content_margin_all(2.0)
	gpHover.set_corner_radius_all(3)
	gpBtn.add_theme_stylebox_override("hover", gpHover)
	var gpPressed: StyleBoxFlat = gpHover.duplicate() as StyleBoxFlat
	gpPressed.bg_color = GPChromeStyle.GP_BORDER
	gpBtn.add_theme_stylebox_override("pressed", gpPressed)
	gpBtn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())


# Translucent chrome chip / panel styleboxes. / 半透明 chrome 簇 / 面板样式。
func _gpChipStyle() -> StyleBoxFlat:
	var gpSb: StyleBoxFlat = StyleBoxFlat.new()
	gpSb.bg_color = Color(GPChromeStyle.GP_CHROME_BG.r, GPChromeStyle.GP_CHROME_BG.g,
		GPChromeStyle.GP_CHROME_BG.b, 0.92)
	gpSb.border_color = GPChromeStyle.GP_BORDER
	gpSb.set_border_width_all(1)
	gpSb.set_corner_radius_all(8)
	gpSb.set_content_margin_all(6.0)
	return gpSb


# Grip handle: the EXPLICIT drag affordance — 2x3 dot grid (custom draw); STOP filter +
# cross cursor + tooltip. Drag arming lives ONLY here, so the chip frame stays PASS and
# its padding never swallows canvas clicks. / 拖拽把手：**显式**拖拽可供性 —— 2×3 点阵
#（自绘）；STOP + 十字光标 + tooltip。上膛仅在把手 —— chip 框保持 PASS，留白不吞画布点击。
func _gpMakeGrip(gpKey: String) -> Control:
	var gpGrip: Control = Control.new()
	gpGrip.custom_minimum_size = Vector2(12.0, 22.0)
	gpGrip.mouse_filter = Control.MOUSE_FILTER_STOP
	gpGrip.mouse_default_cursor_shape = Control.CURSOR_CROSS
	gpGrip.tooltip_text = I18n.gpTr("hud.drag_hint")
	gpGrip.gui_input.connect(_gpOnChipInput.bind(gpKey))
	gpGrip.draw.connect(_gpDrawGrip.bind(gpGrip))
	return gpGrip


func _gpDrawGrip(gpGrip: Control) -> void:
	for gpCol: int in range(2):
		for gpRow: int in range(3):
			gpGrip.draw_circle(Vector2(4.0 + gpCol * 4.0, 6.5 + gpRow * 4.5), 1.5,
				GPChromeStyle.GP_BORDER)


# ============================ views popup / 视图下拉 ============================

func _gpOpenViewsPopup(gpBtn: Button) -> void:
	if _gpViewsPopup == null:
		_gpViewsPopup = PopupMenu.new()
		add_child(_gpViewsPopup)
	# ⚠️ Untyped local: null-separated literals cannot infer Array[Array] for a typed for
	# variable (gate-5). / 无类型局部：null 分隔字面量无法推断 Array[Array]（门 5 错）。
		var gpRows: Array = [
			["menu.view_grid", "view_grid"],
			["menu.view_minimap", "view_minimap"],
			null,
			["menu.view_layout1", "view_layout_single"],
			["menu.view_layout2", "view_layout_side"],
			["menu.view_layout3", "view_layout_big2"],
			["menu.view_layout4", "view_layout_grid"],
		]
		var gpIdx: int = 0
		for gpEntry in gpRows:
			if gpEntry == null:
				_gpViewsPopup.add_separator()
				gpIdx += 1
				continue
			var gpRow: Array = gpEntry as Array
			_gpViewsPopup.add_item(I18n.gpTr(str(gpRow[0])), gpIdx)
			_gpViewsPopup.set_item_metadata(gpIdx, str(gpRow[1]))
			gpIdx += 1
		_gpViewsPopup.id_pressed.connect(_gpOnViewsId)
	GPPopupHelper.gpPopupAtMouse(_gpViewsPopup, gpBtn)


# id_pressed carries the ITEM INDEX, not the action id — resolve via metadata (menu-overlay
# pattern). / id_pressed 传条目索引而非动作 id —— 经 metadata 解析（菜单层同款）。
func _gpOnViewsId(gpItem: int) -> void:
	var gpAction: String = str(_gpViewsPopup.get_item_metadata(gpItem))
	if gpAction == "":
		return
	_gpOnActionPressed(gpAction)


# ============================ keyboard / 键盘 ============================

# HUD-mode app shortcuts (_shortcut_input runs BEFORE gui input — the W19 guarantee);
# classic mode never builds this node: one owner per mode. / HUD 模式快捷键（先于 gui input—— W19 保证）；经典模式不构建本节点 —— 每模式一个持有者。
func _shortcut_input(gpEvent: InputEvent) -> void:
	if not (gpEvent is InputEventKey):
		return
	var gpKey: InputEventKey = gpEvent as InputEventKey
	if not gpKey.pressed or gpKey.echo:
		return
	if not (gpKey.ctrl_pressed or gpKey.meta_pressed):
		match gpKey.keycode:
			KEY_F2:
				gpSetWorkbench(not _gpLeftOpen)
				get_viewport().set_input_as_handled()
			# B: the library pops AT the mouse (right-click-menu placement). HUD mode owns
			# B here — _shortcut_input runs before the root's unhandled-key stage, so the
			# backpack binding in main_window never fires in HUD mode (it keeps the chip
			# button). / B：图元库在鼠标处弹出。HUD 模式的 B 在此持有 —— shortcut 阶段先于
			# 根类 unhandled 阶段，main_window 的背包绑定在 HUD 模式不再触发（背包保留按钮）。
			KEY_B:
				gpToggleLibraryAtMouse()
				get_viewport().set_input_as_handled()
			# M: all-sheets overview map. / M：全图纸概览地图。
			KEY_M:
				gpSheetMapRequested.emit()
				get_viewport().set_input_as_handled()
		return
	match gpKey.keycode:
		KEY_S:
			gpHudAction.emit("file_save_as" if gpKey.shift_pressed else "file_save")
			get_viewport().set_input_as_handled()
		KEY_O:
			gpHudAction.emit("file_open")
			get_viewport().set_input_as_handled()
		KEY_K:
			gpPaletteRequested.emit()
			get_viewport().set_input_as_handled()


# ============================ geometry / 几何 ============================

# Toggle the left palette. / 切换左侧图元库。
func gpToggleLibrary() -> void:
	_gpSetLeftOpen(not _gpLeftOpen)


# B-key path: open AT the mouse point (temporary placement — gpShowAt writes nothing to
# the stored geo; dragging it afterwards persists normally). / B 键路径：在鼠标点打开
#（临时落位 —— gpShowAt 不写存储几何；此后手动拖动照常持久化）。
func gpToggleLibraryAtMouse() -> void:
	if _gpLeftOpen:
		_gpSetLeftOpen(false)
		return
	_gpLeftPanel.gpShowAt(get_global_mouse_position())
	_gpSetLeftOpen(true)


# F2 workbench: left palette open + property panel pinned = the temporary CAD-like state.
# F2 工作台：左栏展开 + 属性面板钉住 = 临时回到类 CAD 形态。
func gpSetWorkbench(gpOn: bool) -> void:
	_gpSetLeftOpen(gpOn)
	gpPropPanel.gpSetPinned(gpOn)
	if gpOn:
		gpPropPanel.gpSlideIn()
	gpWorkbenchToggled.emit(gpOn)


func _gpSetLeftOpen(gpOn: bool) -> void:
	_gpLeftOpen = gpOn
	_gpLeftPanel.visible = gpOn


# Corner chips hug corners via manual placement; the two float panels take their geo
# from GPHudFloatPanel.gpApplyGeometry (stored floating geo wins, else the default dock).
# 角簇手工贴角定位；两块浮板几何交 gpApplyGeometry（存储浮动几何优先，否则默认停靠矩形）。
func _gpLayout() -> void:
	if _gpLeftPanel == null or gpPropPanel == null:
		return
	var gpW: float = size.x
	var gpH: float = size.y
	# Four corner chips + the status strip: position AFTER the chips have their content,
	# using each chip's own minimum size (see _gpChips comment for why presets are avoided).
	# 四角簇 + 状态条：在 chip 有内容**之后**按各自最小尺寸定位（为何不用预设见 _gpChips 注）。
	# Merged action bar: TOP-CENTRE default (user ruling 2027-01-02, supersedes the earlier
	# screen-centre); a persisted drag offset always wins. / 合并动作条：默认**顶部居中**（用户裁定 2027-01-02，取代此前屏幕居中）；持久化拖拽偏移恒优先。
	_gpPlaceChip("bar", Vector2(gpW * 0.5, GP_MARGIN), 0.0)
	_gpPlaceChip("status", Vector2(gpW * 0.5, gpH - 8.0), 0.0, true)
	_gpLeftPanel.gpApplyGeometry(Rect2(0.0, GP_TOP_BAND, GP_LEFT_W,
		gpH - GP_TOP_BAND - GP_BOTTOM_BAND))
	gpPropPanel.gpApplyGeometry(Rect2(gpW - GPHudPropertyPanel.GP_PANEL_WIDTH - 12.0,
		GP_TOP_BAND, GPHudPropertyPanel.GP_PANEL_WIDTH,
		gpH - GP_TOP_BAND - GP_BOTTOM_BAND))


# Place one chip: min size + PERSISTED drag offset (Settings.gpHudUi "chip_<key>"),
# clamped on-screen. gpAnchorX: -1 left / +1 right / 0 centered; gpBottom = bottom edge.
# 放置一枚 chip：最小尺寸 + 持久化偏移，钳制屏内。gpAnchorX：-1 左 / +1 右 / 0 居中；gpBottom = 底边。
func _gpPlaceChip(gpKey: String, gpAt: Vector2, gpAnchorX: float, gpBottom: bool = false) -> void:
	var gpChip: Control = _gpChips.get(gpKey, null) as Control
	if gpChip == null:
		return
	gpChip.size = gpChip.get_combined_minimum_size()
	var gpAll: Dictionary = _gpDragOffsets()
	var gpDrag: Vector2 = gpAll.get("chip_" + gpKey, Vector2.ZERO) as Vector2
	var gpX: float = gpAt.x - (gpChip.size.x if gpAnchorX > 0.0
		else gpChip.size.x * 0.5 if gpAnchorX == 0.0 else 0.0) + gpDrag.x
	var gpY: float = gpAt.y - (gpChip.size.y if gpBottom else 0.0) + gpDrag.y
	# Clamp inside the window so a drag can never park a chip off-view.
	# 钳制在窗口内，拖拽永远不会把 chip 停到屏外。
	gpX = clampf(gpX, 0.0, maxf(0.0, size.x - gpChip.size.x))
	gpY = clampf(gpY, 0.0, maxf(0.0, size.y - gpChip.size.y))
	gpChip.position = Vector2(gpX, gpY)


# The persisted chip-offset dictionary (copy — writes go through _gpSetChipOffset).
# 持久化的 chip 偏移字典（副本 —— 写入一律经 _gpSetChipOffsets）。
func _gpDragOffsets() -> Dictionary:
	var gpSetObj: Object = get_node_or_null("/root/Settings")
	if gpSetObj == null:
		return {}
	return (gpSetObj.gpHudUi as Dictionary).get("chip_offsets", {}) as Dictionary


# Write one chip offset and persist. / 写入一枚 chip 偏移并持久化。
func _gpSetChipOffset(gpKey: String, gpOffset: Vector2) -> void:
	var gpSetObj: Object = get_node_or_null("/root/Settings")
	if gpSetObj == null:
		return
	var gpUi: Dictionary = gpSetObj.gpHudUi as Dictionary
	var gpAll: Dictionary = gpUi.get("chip_offsets", {}) as Dictionary
	gpAll["chip_" + gpKey] = gpOffset
	gpUi["chip_offsets"] = gpAll
	gpSetObj.gpSave()


# Chip drag: LEFT press arms, motion moves live, release persists. ⚠️ gui_input emits
# (event) FIRST, bind appends AFTER — signature must be (event, key). / 拖拽：左键上膛、移动、
# 松开持久化。⚠️ gui_input 先发（event）、bind 追加在后 —— 签名必须（event, key）。
func _gpOnChipInput(gpEvent: InputEvent, gpKey: String) -> void:
	if gpEvent is InputEventMouseMotion:
		if _gpDragKey != gpKey:
			return
		var gpM: InputEventMouseMotion = gpEvent as InputEventMouseMotion
		var gpOffset: Vector2 = _gpDragOrigin + (gpM.global_position - _gpDragPressPos)
		_gpSetChipOffset(gpKey, gpOffset)
		_gpLayout()
		return
	if not (gpEvent is InputEventMouseButton):
		return
	var gpMb: InputEventMouseButton = gpEvent as InputEventMouseButton
	if gpMb.button_index != MOUSE_BUTTON_LEFT:
		return
	if gpMb.pressed:
		_gpDragKey = gpKey
		_gpDragPressPos = gpMb.global_position
		var gpSaved: Dictionary = _gpDragOffsets()
		_gpDragOrigin = gpSaved.get("chip_" + gpKey, Vector2.ZERO) as Vector2
	elif _gpDragKey == gpKey:
		_gpDragKey = ""


# Anchor control for the ☰ menu overlay. / ☰ 菜单层的锚定控件。
func gpMenuBtnAnchor() -> Button:
	return _gpMenuBtn


# Forward a corner action id to the coordinator's funnel. / 角部动作 id 转发协调者漏斗。
func _gpOnActionPressed(gpId: String) -> void:
	gpHudAction.emit(gpId)


# Re-translate tooltips / captions on locale change. / 语言切换后重翻译提示与文本。
func _gpRefreshTexts(_gpLocale: String) -> void:
	for gpKey in _gpBtns.keys():
		var gpBtn: Button = _gpBtns[gpKey] as Button
		if gpBtn == null or not gpBtn.has_meta("gpKey"):
			continue
		gpBtn.tooltip_text = I18n.gpTr(str(gpBtn.get_meta("gpKey")))
		# The three text buttons mirror the locale onto their captions as well.
		# 三个文本按钮的标题也随语言切换刷新。
		var gpK: String = str(gpBtn.get_meta("gpKey"))
		# The projects caption reads pc.switch_btn (key shared with the classic pill).
		# 项目按钮文案读 pc.switch_btn（与经典胶囊共用键）。
		if gpK == "hud.library" or gpK == "hud.bag" or gpK == "hud.views":
			gpBtn.text = I18n.gpTr(gpK)
		elif gpK == "hud.projects":
			gpBtn.text = I18n.gpTr("pc.switch_btn")
	if _gpViewsPopup != null:
		for gpIdx: int in range(_gpViewsPopup.item_count):
			var gpMeta: String = str(_gpViewsPopup.get_item_metadata(gpIdx))
			if gpMeta == "":
				continue
			_gpViewsPopup.set_item_text(gpIdx, I18n.gpTr(gpMeta))
	# Captions changed → chip min sizes changed → re-place the corner chips.
	# 标题变了 → chip 最小尺寸变了 → 重放四角簇。
	_gpLayout.call_deferred()
