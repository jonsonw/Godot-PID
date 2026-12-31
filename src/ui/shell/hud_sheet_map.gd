class_name GPHudSheetMap
extends Control
# Copyright © 2026 Jonson Wang
# All-sheets overview map (M key, W20 HUD): a game-map-style overlay — one card per sheet
# showing a TRUE miniature (GPSheetPreview eats the SAME GPPrintModel entity stream as the
# DXF/PDF exporters, so preview and export can never disagree about geometry), the CURRENT
# sheet highlighted with the accent border + "you are here", click to jump (center_area
# gpActivateSheet). Every data reach is an injected Callable seam — this overlay knows
# nothing about the shell, and GUT tests drive it with stub providers.
# 全图纸概览地图（M 键，W20 HUD）：游戏地图式浮层 —— 每张图纸一张卡片，内嵌**真实缩影**
#（GPSheetPreview 吃与 DXF/PDF 导出器同一份 GPPrintModel 实体流，预览与导出在几何上永不
# 分家），当前图纸以强调色描边 +「你在这里」标注，点击跳转（center_area gpActivateSheet）。
# 数据触达全部是注入的 Callable 缝口 —— 本浮层对外壳零认知，GUT 以桩 provider 驱动。
# ADR-47: new feature → new file. / ADR-47：新功能落新文件。规范：变量显式类型。

# A card was pressed. / 某张卡片被按下。
signal gpSheetChosen(gpSheetId: String)

# Card sizing: the preview keeps the sheet's aspect INSIDE this box. / 卡片尺寸：缩影在盒内保持图幅纵横比。
const GP_CARD_W: float = 250.0
const GP_PREVIEW_H: float = 150.0
# Max cards per row (wide drawings deserve wider rows, but never a 1×N strip). / 每行最多卡片数（宽图可宽排，但绝不排成 1×N 长条）。
const GP_MAX_COLS: int = 4

# Injected seams: sheets array / active sheet id / defs snapshot / jump-to-sheet.
# 注入缝口：图纸数组 / 当前图纸 id / defs 快照 / 跳转图纸。
var _gpSheetsFn: Callable = Callable()
var _gpActiveIdFn: Callable = Callable()
var _gpDefsFn: Callable = Callable()
var _gpJumpFn: Callable = Callable()

var _gpGrid: GridContainer = null
var _gpRootPanel: PanelContainer = null


# Wire the four seams once at build time (the coordinator owns the shell reaches).
# 构建期一次接好四条缝口（外壳触达由协调者持有）。
func gpSetup(gpSheetsFn: Callable, gpActiveIdFn: Callable, gpDefsFn: Callable,
		gpJumpFn: Callable) -> void:
	_gpSheetsFn = gpSheetsFn
	_gpActiveIdFn = gpActiveIdFn
	_gpDefsFn = gpDefsFn
	_gpJumpFn = gpJumpFn
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	# The dim scrim IS this root's own draw pass — one Control fewer, and the click-to-close
	# handler below sees clicks that land anywhere outside the cards.
	# 暗色遮罩就是根自身的一次绘制 —— 少一个控件；卡片外任意点击由下方处理器关闭。
	gui_input.connect(_gpOnRootInput)
	visible = false
	var gpCenter: CenterContainer = CenterContainer.new()
	gpCenter.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gpCenter.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(gpCenter)
	_gpRootPanel = PanelContainer.new()
	var gpSb: StyleBoxFlat = StyleBoxFlat.new()
	gpSb.bg_color = GPChromeStyle.GP_CHROME_BG
	gpSb.border_color = GPChromeStyle.GP_BORDER
	gpSb.set_border_width_all(1)
	gpSb.set_corner_radius_all(8)
	gpSb.set_content_margin_all(12.0)
	_gpRootPanel.add_theme_stylebox_override("panel", gpSb)
	gpCenter.add_child(_gpRootPanel)
	var gpVBox: VBoxContainer = VBoxContainer.new()
	gpVBox.add_theme_constant_override("separation", 8)
	_gpRootPanel.add_child(gpVBox)
	var gpTitle: Label = Label.new()
	gpTitle.text = I18n.gpTr("hud.sheet_map")
	gpTitle.add_theme_font_size_override("font_size", 16)
	gpVBox.add_child(gpTitle)
	var gpScroll: ScrollContainer = ScrollContainer.new()
	gpScroll.custom_minimum_size = Vector2(GP_CARD_W * float(GP_MAX_COLS) + 60.0, 420.0)
	gpVBox.add_child(gpScroll)
	_gpGrid = GridContainer.new()
	_gpGrid.add_theme_constant_override("h_separation", 12)
	_gpGrid.add_theme_constant_override("v_separation", 12)
	gpScroll.add_child(_gpGrid)
	I18n.gpLocaleChanged.connect(_gpOnLocaleChanged)


# Toggle. Opening REBUILDS the cards (sheets may have been added / removed / renamed).
# 切换。打开时**重建**卡片（图纸可能增删改名）。
func gpToggle() -> void:
	if visible:
		gpClose()
	else:
		gpOpen()


func gpOpen() -> void:
	_gpRebuild()
	visible = true


func gpClose() -> void:
	visible = false


# ESC closes the map while visible (all-popups-close-on-ESC, 2026-12-31); hidden maps
# let ESC fall through to the canvas tool cancel path. / 可见时 ESC 关地图（弹窗一律
# ESC 可关，2026-12-31）；隐藏时让 ESC 落到画布工具取消路径。
func _shortcut_input(gpEvent: InputEvent) -> void:
	if not visible or not (gpEvent is InputEventKey):
		return
	var gpKey: InputEventKey = gpEvent as InputEventKey
	if gpKey.pressed and not gpKey.echo and gpKey.keycode == KEY_ESCAPE:
		gpClose()
		get_viewport().set_input_as_handled()


# Column count: a near-square grid, clamped — one sheet must not stretch into a strip.
# 列数：近正方形网格并钳制 —— 单张图纸绝不拉成长条。
func _gpColumns(gpCount: int) -> int:
	return clampi(ceili(sqrt(float(maxi(gpCount, 1)))), 1, GP_MAX_COLS)


func _gpRebuild() -> void:
	for gpChild in _gpGrid.get_children():
		gpChild.queue_free()
	var gpSheets: Array = []
	if _gpSheetsFn.is_valid():
		var gpV: Variant = _gpSheetsFn.call()
		if gpV is Array:
			gpSheets = gpV
	var gpActiveId: String = ""
	if _gpActiveIdFn.is_valid():
		gpActiveId = str(_gpActiveIdFn.call())
	_gpGrid.columns = _gpColumns(gpSheets.size())
	for gpSheet in gpSheets:
		_gpGrid.add_child(_gpMakeCard(gpSheet as GPSheet, gpActiveId))


# One card: name line (+ "you are here" on the current sheet) + true miniature.
# 一张卡片：名称行（当前图纸附「你在这里」）+ 真实缩影。
func _gpMakeCard(gpSheet: GPSheet, gpActiveId: String) -> Button:
	var gpIsCurrent: bool = gpSheet != null and gpSheet.gpId == gpActiveId and gpActiveId != ""
	var gpCard: Button = Button.new()
	gpCard.flat = true
	gpCard.focus_mode = Control.FOCUS_NONE
	gpCard.custom_minimum_size = Vector2(GP_CARD_W, GP_PREVIEW_H + 44.0)
	gpCard.tooltip_text = I18n.gpTr("hud.sheet_map_hint")
	var gpSb: StyleBoxFlat = StyleBoxFlat.new()
	gpSb.bg_color = GPChromeStyle.GP_CANVAS_BG
	gpSb.set_corner_radius_all(6)
	gpSb.set_content_margin_all(6.0)
	if gpIsCurrent:
		# The accent border is the "you are here" affordance (no new palette entries).
		# 强调色描边即「你在这里」标记（零新增配色条目）。
		gpSb.border_color = GPChromeStyle.GP_ACCENT
		gpSb.set_border_width_all(2)
	else:
		gpSb.border_color = GPChromeStyle.GP_BORDER
		gpSb.set_border_width_all(1)
	gpCard.add_theme_stylebox_override("normal", gpSb)
	gpCard.add_theme_stylebox_override("hover", gpSb.duplicate())
	gpCard.add_theme_stylebox_override("pressed", gpSb.duplicate())
	gpCard.pressed.connect(_gpOnCardPressed.bind(str(gpSheet.gpId)))
	var gpVBox: VBoxContainer = VBoxContainer.new()
	gpVBox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gpVBox.add_theme_constant_override("separation", 4)
	gpCard.add_child(gpVBox)
	var gpLabel: Label = Label.new()
	var gpName: String = gpSheet.gpName if gpSheet != null else ""
	if gpIsCurrent:
		gpName += "  ·  " + I18n.gpTr("hud.you_are_here")
	gpLabel.text = gpName
	gpLabel.add_theme_font_size_override("font_size", 12)
	gpLabel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gpVBox.add_child(gpLabel)
	var gpPreview: GPSheetPreview = GPSheetPreview.new()
	gpPreview.custom_minimum_size = Vector2(GP_CARD_W - 12.0, GP_PREVIEW_H)
	gpPreview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gpPreview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gpPreview.gpDefsProvider = _gpDefsFn
	gpPreview.gpShowSheet(gpSheet)
	gpVBox.add_child(gpPreview)
	return gpCard


# Jump to the chosen sheet and close. The jump itself is the injected seam (center_area
# gpActivateSheet lands it in the ACTIVE pane — ADR-44).
# 跳转到所选图纸并关闭。跳转本身走注入缝口（gpActivateSheet 落在活动窗格 —— ADR-44）。
func _gpOnCardPressed(gpSheetId: String) -> void:
	if _gpJumpFn.is_valid():
		_gpJumpFn.call(gpSheetId)
	gpSheetChosen.emit(gpSheetId)
	gpClose()


# Click anywhere on the scrim (outside the center panel) closes. The panel subtree
# consumes its own clicks, so this only fires on genuinely-empty space.
# 点击遮罩任意空白处（中层面板之外）关闭。面板子树消费自身点击，故此处只在真正空白处触发。
func _gpOnRootInput(gpEvent: InputEvent) -> void:
	if gpEvent is InputEventMouseButton:
		var gpMb: InputEventMouseButton = gpEvent as InputEventMouseButton
		if gpMb.pressed and gpMb.button_index == MOUSE_BUTTON_LEFT:
			gpClose()
			accept_event()


func _gpOnLocaleChanged(_gpLocale: String) -> void:
	if _gpRootPanel != null:
		var gpVBox: VBoxContainer = _gpRootPanel.get_child(0).get_child(0) as VBoxContainer
		if gpVBox != null and gpVBox.get_child_count() > 0:
			var gpTitle: Label = gpVBox.get_child(0) as Label
			if gpTitle != null:
				gpTitle.text = I18n.gpTr("hud.sheet_map")
	_gpRebuild()
