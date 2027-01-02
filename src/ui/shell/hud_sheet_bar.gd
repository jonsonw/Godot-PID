class_name GPHudSheetBar
extends Control
# Copyright © 2026 Jonson Wang
# WPS-style sheet bar for HUD mode (2027-01-02 user design): ONE centred chrome chip =
# [+ add] [sheet tabs ...] [pane-layout buttons] — the "+" and the four layout buttons sit
# TOGETHER, tabs fill the centre, and the chip grows SYMMETRICALLY from the middle as
# sheets are added (the whole chip stays screen-centred). The ACTIVE sheet wears a bright
# plate + accent underline (browser-tab look) while siblings stay dim; double-click a tab
# = inline rename that REUSES the classic commit (tab title + GPSheet name + pickers sync).
# The classic TabBar row is hidden in HUD mode (this bar replaces it).
# HUD 模式的 WPS 式图纸栏（2027-01-02 用户设计）：一条居中 chrome chip ＝ [+ 新建]
# [图纸标签…] [分栏按钮组] —— 「+」与分栏按钮贴在一起，标签填中心区，整条 chip 恒居中、
# 随图纸增加**向两侧对称**扩充；当前图纸亮板 + accent 底线（浏览器标签观感），其余暗态；
# 双击标签 = 行内重命名，**复用**经典提交逻辑（同步标签标题、GPSheet 名与选择器）。
# 经典 TabBar 行在 HUD 模式隐藏（本栏取而代之）。
# Seams: the four Callables make the bar GUT-testable with stubs (sheet-map pattern).
# 缝口：四条 Callable 让本栏可用桩直测（图纸地图同款）。

# A tab was pressed with its sheet id (emitted BEFORE the activate seam runs).
# 标签被按下并携带图纸 id（在激活缝口运行**之前**发出）。
signal gpSheetPicked(gpSheetId: String)

# Callable seams (wired by gpAssemble; stubs replace them in GUT).
# Callable 缝口（gpAssemble 接线；GUT 用桩替换）。
var gpSheetsFn: Callable = Callable() # () -> Array[GPSheet]. / 取全部图纸。
var gpActiveIdxFn: Callable = Callable() # () -> int. / 取活动索引。
var gpActivateFn: Callable = Callable() # (sheet_id) -> bool. / 按 id 激活。
var gpCommitRenameFn: Callable = Callable() # (text, idx). / 提交重命名。
# Close a sheet VIEW (hide — the model survives; real deletion lives in project mgmt).
# 关闭图纸**视图**（隐藏 —— 模型存活；真删除归项目管理）。
var gpCloseFn: Callable = Callable() # (idx). / 按索引关闭。

# The reparented classic "+" button (kept public for tests). / 重挂载的经典「+」按钮（公开供测试）。
var gpAddBtn: Button = null

var _gpChip: PanelContainer = null
var _gpTabsBox: HBoxContainer = null
var _gpRenameEdit: LineEdit = null
var _gpRenameIdx: int = -1
var _gpGroup: ButtonGroup = ButtonGroup.new()


# Chrome only: the centred chip with EMPTY tab zone (assembly wiring lives in gpAssemble).
# 仅 chrome：居中 chip 与空标签区（装配接线在 gpAssemble）。
func gpBuild() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_gpChip = PanelContainer.new()
	_gpChip.mouse_filter = Control.MOUSE_FILTER_PASS
	_gpChip.tooltip_text = I18n.gpTr("hud.tabbar_tip")
	_gpChip.add_theme_stylebox_override("panel", _gpChipStyle())
	_gpChip.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	add_child(_gpChip)
	var gpRow: HBoxContainer = HBoxContainer.new()
	gpRow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gpRow.add_theme_constant_override("separation", 6)
	_gpChip.add_child(gpRow)
	# Zone 0: the grip handle — the bar drags like every other chip (offset persisted
	# under "chip_sheetbar"). / 区零：拖拽把手 —— 本栏与其他 chip 一样可拖（偏移持久化）。
	gpRow.add_child(_gpMakeGrip())
	# Zone 1: the "+" lands here at reparent time. / 区一：「+」重挂载时落位于此。
	_gpTabsBox = HBoxContainer.new()
	_gpTabsBox.add_theme_constant_override("separation", 2)
	_gpTabsBox.name = "Tabs"
	gpRow.add_child(_gpTabsBox)
	# Zone 2: the four pane-layout buttons land here at reparent time. / 区二：四个分栏按钮重挂载时落位于此。
	resized.connect(_gpReposition.call_deferred)


# Full assembly: reparent the classic [+]/layout buttons, wire the seams, hide the
# classic TabBar, bind the refresh signals, first paint. / 全量装配：重挂载经典「+」与
# 分栏按钮、接缝口、隐藏经典 TabBar、绑刷新信号、首绘。
func gpAssemble(gpCenter: GPCenterArea, gpTabOps: GPCenterTabOps) -> void:
	gpBuild()
	gpSheetsFn = Callable(gpCenter, "gpToSheets")
	gpActiveIdxFn = func() -> int: return gpCenter.gpActive
	gpActivateFn = Callable(gpCenter, "gpActivateSheet")
	gpCommitRenameFn = Callable(gpTabOps, "gpCommitRename")
	gpCloseFn = Callable(gpCenter, "_gpOnTabClose")
	for gpN: Node in gpCenter.find_children("", "Button", true, false):
		var gpB: Button = gpN as Button
		if gpB != null and gpB.icon != null and gpB.icon.resource_path.ends_with("plus.svg"):
			gpAddBtn = gpB
	if gpAddBtn != null:
		var gpOld: Node = gpAddBtn.get_parent()
		if gpOld != null:
			gpOld.remove_child(gpAddBtn)
		gpAddBtn.custom_minimum_size = Vector2(30.0, 26.0)
		_gpTabsBox.get_parent().add_child(gpAddBtn)
		_gpTabsBox.get_parent().move_child(gpAddBtn, 0)
	for gpB: Button in gpCenter.gpLayoutButtons:
		if gpB == null:
			continue
		var gpOld2: Node = gpB.get_parent()
		if gpOld2 != null:
			gpOld2.remove_child(gpB)
		gpB.custom_minimum_size = Vector2(26.0, 26.0)
		_gpTabsBox.get_parent().add_child(gpB)
	# 2027-01-02 user ruling: the classic header ROW (tab band + its own add/fullscreen)
	# goes away entirely — this bar IS the sheet strip now. / 2027-01-02 用户裁定：经典头部
	# 行（标签带与其自带的新建/全屏）整体撤下 —— 本栏即图纸条。
	gpCenter.gpTabBar.get_parent().visible = false
	gpCenter.gpActiveChanged.connect(gpRefresh)
	gpCenter.gpOnCanvasReady.connect(func(_gpC: GPCanvas2D) -> void: gpRefresh())
	gpRefresh.call_deferred()


# Live refresh from the seams. / 经缝口实时刷新。
func gpRefresh() -> void:
	gpRefreshSheets(gpSheetsFn.call() as Array, int(gpActiveIdxFn.call()))


# Rebuild the tab buttons (PUBLIC: GUT drives it with stub sheets directly). Order =
# gpTabs order, so the rename index maps 1:1 onto the classic commit index.
# 重建标签按钮（**公开**：GUT 直接用桩图纸驱动）。顺序 = gpTabs 顺序，重命名索引与
# 经典提交索引一一对应。
func gpRefreshSheets(gpSheets: Array, gpActiveIdx: int) -> void:
	for gpC: Node in _gpTabsBox.get_children():
		_gpTabsBox.remove_child(gpC)
		gpC.queue_free()
	for gpI: int in range(gpSheets.size()):
		var gpSheet: GPSheet = gpSheets[gpI] as GPSheet
		if gpSheet == null:
			continue
		var gpBtn: Button = Button.new()
		gpBtn.text = gpSheet.gpName
		gpBtn.toggle_mode = true
		gpBtn.button_group = _gpGroup
		gpBtn.focus_mode = Control.FOCUS_NONE
		gpBtn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		gpBtn.add_theme_font_size_override("font_size", 12)
		gpBtn.custom_minimum_size = Vector2(0.0, 26.0)
		gpBtn.tooltip_text = I18n.gpTr("hud.tabbar_tip")
		gpBtn.button_pressed = gpI == gpActiveIdx
		# Browser-tab look: the ACTIVE sheet gets a bright plate + accent underline;
		# dim siblings hover brighten. / 浏览器标签观感：当前图纸亮板 + accent 底线；
		# 其余暗态、悬停提亮。
		gpBtn.add_theme_stylebox_override("normal", _gpTabStyle(gpI == gpActiveIdx))
		gpBtn.add_theme_stylebox_override("hover", _gpTabStyle(gpI == gpActiveIdx, true))
		gpBtn.add_theme_stylebox_override("pressed", _gpTabStyle(true))
		gpBtn.add_theme_stylebox_override("hover_pressed", _gpTabStyle(true))
		gpBtn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		gpBtn.add_theme_color_override("font_color",
			Color.WHITE if gpI == gpActiveIdx else Color(1.0, 1.0, 1.0, 0.65))
		gpBtn.pressed.connect(_gpOnTabPressed.bind(gpSheet.gpId))
		# ⚠️ gui_input emits (event) FIRST — bind appends the index AFTER (W20 trap).
		# ⚠️ gui_input 先发（event）—— bind 把索引追加在后（W20 教训）。
		gpBtn.gui_input.connect(_gpOnTabInput.bind(gpI))
		gpBtn.add_child(_gpMakeClose(gpI, gpSheets.size()))
		_gpTabsBox.add_child(gpBtn)
	_gpReposition.call_deferred()


# ---- handlers / 处理器 ----

# The X glyph painted on an ImageTexture (two diagonal lines) — the font-independent close
# mark. / 画在 ImageTexture 上的 X 字形（两条对角线）—— 不依赖字体的关闭标记。
static func gpMakeCloseIcon(gpSize: int) -> Texture2D:
	var gpImg: Image = Image.create(gpSize, gpSize, false, Image.FORMAT_RGBA8)
	gpImg.fill(Color(0.0, 0.0, 0.0, 0.0))
	var gpCol: Color = Color(0.92, 0.94, 0.98, 1.0)
	for gpX: int in range(gpSize):
		for gpY: int in range(gpSize):
			if abs(gpX - gpY) <= 1 or abs(gpX + gpY - (gpSize - 1)) <= 1:
				gpImg.set_pixel(gpX, gpY, gpCol)
	return ImageTexture.create_from_image(gpImg)

# The tab-corner ✕ HIDES the sheet view (never deletes the archive — the model moves to
# the closed registry; real deletion belongs to project management). The last open sheet
# keeps its ✕ but the classic guard inside _gpOnTabClose refuses it.
# 标签角上的 ✕ **隐藏**图纸视图（绝不删档 —— 模型移入关闭注册表；真删除归项目管理）。
# 最后一张开着的图纸同样有 ✕，但经典守卫（_gpOnTabClose 内）会拒绝。
func _gpMakeClose(gpIdx: int, gpTotal: int) -> Button:
	var gpX: Button = Button.new()
	# SELF-DRAWN X icon (fontTools probe: NotoSansSC has NO U+2715 — web has no system
	# fallback, so a text ✕ rendered tofu). Same ImageTexture paint as gpMakeCloseIcon.
	# 自绘 X 图标（fontTools 探针：NotoSansSC **没有** U+2715 —— Web 无系统回落，文字 ✕
	# 即豆腐）。与 gpMakeCloseIcon 同款 ImageTexture 画法。
	gpX.icon = gpMakeCloseIcon(12)
	gpX.expand_icon = true
	gpX.flat = true
	gpX.focus_mode = Control.FOCUS_NONE
	gpX.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	gpX.add_theme_color_override("icon_normal_color", Color(1.0, 1.0, 1.0, 0.6))
	gpX.add_theme_color_override("icon_hover_color", Color.WHITE)
	gpX.add_theme_color_override("icon_pressed_color", Color.WHITE)
	gpX.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	# Top-right corner overlay; STOP so the press never reaches the parent tab button.
	# 右上角叠放；STOP —— 按压绝不落到父标签按钮上。
	gpX.mouse_filter = Control.MOUSE_FILTER_STOP
	# Explicit anchors (a bare set_anchors_preset never resizes a fresh control); a 16x16
	# hot zone — finger-friendly (2027-01-02: the 10px x was too small to click).
	# 显式锚点（裸 set_anchors_preset 不会让新控件落位）；16×16 热区 —— 便于点按
	#（2027-01-02：10px 的 ✕ 太难点中）。
	gpX.anchor_left = 1.0
	gpX.anchor_right = 1.0
	gpX.offset_left = -18.0
	gpX.offset_top = -3.0
	gpX.offset_right = -2.0
	gpX.offset_bottom = 13.0
	gpX.tooltip_text = I18n.gpTr("hud.tab_close_tip")
	gpX.pressed.connect(_gpOnClosePressed.bind(gpIdx))
	return gpX


func _gpOnClosePressed(gpIdx: int) -> void:
	# gpCloseFn fires gpActiveChanged -> gpRefresh repaints this bar; the extra explicit
	# repaint covers stub seams in GUT. / gpCloseFn 触发 gpActiveChanged → gpRefresh 重绘；
	# 显式再刷一次覆盖 GUT 的桩缝口。
	if gpCloseFn.is_valid():
		gpCloseFn.call(gpIdx)
	gpRefresh()


func _gpOnTabPressed(gpSheetId: String) -> void:
	gpSheetPicked.emit(gpSheetId)
	var gpOk: bool = false
	if gpActivateFn.is_valid():
		gpOk = bool(gpActivateFn.call(gpSheetId))
	# Console diagnostics for the click-switch chain (same [G-PID] family as the save
	# chain): press seen -> activate verdict -> post-refresh active index.
	# 点击切换链的 console 诊断（与保存链同族 [G-PID]）：按压 -> 激活裁决 -> 刷新后索引。
	print("[G-PID] sheetbar press id=", gpSheetId, " activated=", gpOk,
		" active_after=", int(gpActiveIdxFn.call()))
	gpRefresh()


# Double-click starts the inline rename editor over the clicked tab.
# 双击在对应标签上启动行内重命名编辑器。
func _gpOnTabInput(gpEvent: InputEvent, gpIdx: int) -> void:
	var gpMb: InputEventMouseButton = gpEvent as InputEventMouseButton
	# Hit-level diagnostics: the tab's gui_input is proof the engine's hit-test reached
	# THIS button. / 命中层诊断：标签的 gui_input 即引擎命中测试到达**本按钮**的铁证。
	if gpMb != null and gpMb.button_index == MOUSE_BUTTON_LEFT:
		print("[G-PID] sheetbar tab input idx=", gpIdx, " pressed=", gpMb.pressed,
			" double=", gpMb.double_click, " at=", gpMb.position)
	if gpMb == null or not gpMb.pressed or not gpMb.double_click \
			or gpMb.button_index != MOUSE_BUTTON_LEFT:
		return
	get_viewport().set_input_as_handled()
	var gpSheets: Array = gpSheetsFn.call() as Array
	if gpIdx < 0 or gpIdx >= gpSheets.size():
		return
	if _gpRenameEdit == null:
		_gpRenameEdit = LineEdit.new()
		_gpRenameEdit.set_as_top_level(true)
		_gpRenameEdit.visible = false
		_gpRenameEdit.text_submitted.connect(_gpOnRenameSubmitted)
		_gpRenameEdit.gui_input.connect(_gpOnRenameKey)
		_gpRenameEdit.focus_exited.connect(_gpEndRename.bind(false))
		add_child(_gpRenameEdit)
	_gpRenameIdx = gpIdx
	var gpBtn: Button = _gpTabsBox.get_child(gpIdx) as Button
	if gpBtn == null:
		return
	_gpRenameEdit.text = gpBtn.text
	_gpRenameEdit.global_position = gpBtn.get_global_rect().position + Vector2(0.0, 1.0)
	_gpRenameEdit.size = Vector2(maxf(gpBtn.size.x, 90.0), gpBtn.size.y - 2.0)
	_gpRenameEdit.visible = true
	_gpRenameEdit.grab_focus()
	_gpRenameEdit.select_all()


# Escape cancels (commits nothing). / Esc 取消（不提交）。
func _gpOnRenameKey(gpEvent: InputEvent) -> void:
	var gpKey: InputEventKey = gpEvent as InputEventKey
	if gpKey != null and gpKey.pressed and gpKey.keycode == KEY_ESCAPE:
		_gpEndRename(false)


# Enter commits through the CLASSIC seam (title + GPSheet name + pickers sync), then
# repaints this bar. / 回车经**经典**缝口提交（标题 + GPSheet 名 + 选择器同步），随后重绘本栏。
func _gpOnRenameSubmitted(gpText: String) -> void:
	var gpIdx: int = _gpRenameIdx
	_gpEndRename(false)
	if gpCommitRenameFn.is_valid() and gpIdx >= 0:
		gpCommitRenameFn.call(gpText, gpIdx)
	gpRefresh()


func _gpEndRename(gpCommit: bool) -> void:
	if _gpRenameEdit == null or not _gpRenameEdit.visible:
		return
	var gpText: String = _gpRenameEdit.text
	var gpIdx: int = _gpRenameIdx
	_gpRenameEdit.visible = false
	_gpRenameIdx = -1
	if gpCommit and gpCommitRenameFn.is_valid() and gpIdx >= 0:
		gpCommitRenameFn.call(gpText, gpIdx)
		gpRefresh()


# Keep the chip centred BY DEFAULT: min size first, then centre on the CURRENT width (the
# tab zone grows symmetrically as sheets are added); a persisted drag offset ("chip_sheetbar")
# rides on top and always wins, clamped on-screen. / chip **默认**恒居中：先取最小尺寸，再按
# **当前**宽度居中（标签区随图纸增加向两侧对称生长）；持久化拖拽偏移（"chip_sheetbar"）
# 叠加其上且恒优先，钳制屏内。
func _gpReposition() -> void:
	if _gpChip == null:
		return
	_gpChip.size = _gpChip.get_combined_minimum_size()
	var gpDrag: Vector2 = _gpSavedOffset()
	var gpX: float = clampf((size.x - _gpChip.size.x) * 0.5 + gpDrag.x,
		0.0, maxf(0.0, size.x - _gpChip.size.x))
	var gpY: float = clampf(6.0 + gpDrag.y, 0.0, maxf(0.0, size.y - _gpChip.size.y))
	_gpChip.position = Vector2(gpX, gpY)


# ---- drag / 拖拽 ----
# Same grip + persisted-offset pattern as the action-bar chips (hud_chrome), self-contained
# here because this bar owns its own layout. / 与动作条 chip 同款把手 + 偏移持久化模式
#（hud_chrome），因本栏自持布局而在此自含。

var _gpDragging: bool = false
var _gpDragPressPos: Vector2 = Vector2.ZERO
var _gpDragOrigin: Vector2 = Vector2.ZERO


func _gpMakeGrip() -> Control:
	var gpGrip: Control = Control.new()
	gpGrip.custom_minimum_size = Vector2(12.0, 22.0)
	gpGrip.mouse_filter = Control.MOUSE_FILTER_STOP
	gpGrip.mouse_default_cursor_shape = Control.CURSOR_CROSS
	gpGrip.tooltip_text = I18n.gpTr("hud.drag_hint")
	gpGrip.gui_input.connect(_gpOnGripInput)
	gpGrip.draw.connect(_gpDrawGrip.bind(gpGrip))
	return gpGrip


func _gpDrawGrip(gpGrip: Control) -> void:
	for gpCol: int in range(2):
		for gpRow: int in range(3):
			gpGrip.draw_circle(Vector2(4.0 + gpCol * 4.0, 6.5 + gpRow * 4.5), 1.5,
				GPChromeStyle.GP_BORDER)


func _gpSavedOffset() -> Vector2:
	var gpSetObj: Object = get_node_or_null("/root/Settings")
	if gpSetObj == null:
		return Vector2.ZERO
	var gpAll: Dictionary = (gpSetObj.gpHudUi as Dictionary).get("chip_offsets", {}) as Dictionary
	return gpAll.get("chip_sheetbar", Vector2.ZERO) as Vector2


func _gpSaveOffset(gpOffset: Vector2) -> void:
	var gpSetObj: Object = get_node_or_null("/root/Settings")
	if gpSetObj == null:
		return
	var gpUi: Dictionary = gpSetObj.gpHudUi as Dictionary
	var gpAll: Dictionary = gpUi.get("chip_offsets", {}) as Dictionary
	gpAll["chip_sheetbar"] = gpOffset
	gpUi["chip_offsets"] = gpAll
	gpSetObj.gpSave()


func _gpOnGripInput(gpEvent: InputEvent) -> void:
	if gpEvent is InputEventMouseMotion:
		if not _gpDragging:
			return
		var gpM: InputEventMouseMotion = gpEvent as InputEventMouseMotion
		_gpSaveOffset(_gpDragOrigin + (gpM.global_position - _gpDragPressPos))
		_gpReposition()
		return
	var gpMb: InputEventMouseButton = gpEvent as InputEventMouseButton
	if gpMb == null or gpMb.button_index != MOUSE_BUTTON_LEFT:
		return
	if gpMb.pressed:
		_gpDragging = true
		_gpDragPressPos = gpMb.global_position
		_gpDragOrigin = _gpSavedOffset()
	elif _gpDragging:
		_gpDragging = false


# Same translucent chrome chip family as the action bar. / 与动作条同族的半透明 chrome 底。
func _gpChipStyle() -> StyleBoxFlat:
	var gpSb: StyleBoxFlat = StyleBoxFlat.new()
	gpSb.bg_color = Color(GPChromeStyle.GP_CHROME_BG.r, GPChromeStyle.GP_CHROME_BG.g,
		GPChromeStyle.GP_CHROME_BG.b, 0.92)
	gpSb.border_color = GPChromeStyle.GP_BORDER
	gpSb.set_border_width_all(1)
	gpSb.set_corner_radius_all(8)
	gpSb.set_content_margin_all(6.0)
	return gpSb


# Tab plate styles: active = bright plate + accent underline; inactive = transparent
# (hover brightens). / 标签色块：当前 = 亮板 + accent 底线；非当前 = 透明（悬停提亮）。
func _gpTabStyle(gpActive: bool, gpHover: bool = false) -> StyleBoxFlat:
	var gpSb: StyleBoxFlat = StyleBoxFlat.new()
	gpSb.set_corner_radius_all(4)
	gpSb.content_margin_left = 10.0
	gpSb.content_margin_right = 14.0 # clears the corner ✕. / 避让右上角 ✕。
	gpSb.content_margin_top = 3.0
	gpSb.content_margin_bottom = 3.0
	if gpActive:
		gpSb.bg_color = GPChromeStyle.GP_SPLIT_HI
		gpSb.border_color = GPChromeStyle.GP_ACCENT
		gpSb.border_width_bottom = 2
	elif gpHover:
		gpSb.bg_color = GPChromeStyle.GP_SPLIT
	return gpSb
