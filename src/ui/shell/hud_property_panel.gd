class_name GPHudPropertyPanel
extends GPHudFloatPanel
# Copyright © 2026 Jonson Wang
# HUD floating property panel (2026-12-29, W20 track 2; float refactor 2026-12-30). The
# classic right dock's InspectorTabs (属性 / 信息 / 说明 / 大纲 / DRC) are REPARENTED into
# this floating panel: the node reference stays the same object, so every coordinator
# wire built at assembly keeps working. Opens instantly on selection; closes on empty
# selection UNLESS pinned (the pin keeps it open for continuous editing). Move / resize /
# unpark come from the GPHudFloatPanel base.
# HUD 浮动属性面板（2026-12-29，W20 轨道2；2026-12-30 浮动化重构）。经典右栏的
# InspectorTabs 被重挂载进本浮动面板：对象引用不变，装配期接好的每条协调者连线继续生效。
# 有选中即开；空选关闭 —— 除非钉住（钉住为连续编辑保留面板）。移动 / 缩放 / 回位由
# GPHudFloatPanel 基类提供。
# The coordinator decides WHEN via the selection bus; the panel never reads the graph.
# 「何时」由协调者经选中总线决定，面板自身不读图。ADR-47：新功能落新文件。

# The pin button state changed (F2 workbench mode mirrors it onto the left panel too).
# 钉住状态变化（F2 工作台模式会把它镜像到左侧面板）。
signal gpPinChanged(gpPinned: bool)

# Default docked width (the owner's gpApplyGeometry default uses it).
# 默认停靠宽度（所有者的 gpApplyGeometry 默认矩形使用）。
const GP_PANEL_WIDTH: float = 320.0

# The pinned state. When true, empty selections do NOT close the panel.
# 钉住状态。为真时空选中**不会**关闭面板。
var gpPinned: bool = false

# Whether the panel is currently shown. / 面板当前是否可见。
var gpIsOpen: bool = false

# The inspector tabs host (reparented by gpAttachTabs). / 属性标签页宿主（gpAttachTabs 重挂载）。
var _gpTabs: TabContainer = null

# Header widgets for locale refresh. / 头部控件，供语言切换刷新。
var _gpPinBtn: Button = null
var _gpCloseBtn: Button = null


# Build: base chrome ("prop" store key) + the panel-specific pin / close buttons.
# 构建：基类 chrome（存储键 "prop"）+ 本面板专属的钉住 / 关闭按钮。
func gpBuild() -> void:
	gpSetup("prop", "hud.inspector")
	_gpPinBtn = Button.new()
	_gpPinBtn.flat = true
	_gpPinBtn.focus_mode = Control.FOCUS_NONE
	_gpPinBtn.toggle_mode = true
	_gpPinBtn.tooltip_text = I18n.gpTr("hud.pin")
	_gpPinBtn.set_meta("gpKey", "hud.pin")
	_gpPinBtn.set_meta("gpKeyOff", "hud.unpin")
	var gpPinIcon: Texture2D = load("res://assets/icons/pin.svg") as Texture2D
	if gpPinIcon != null:
		_gpPinBtn.icon = gpPinIcon
	_gpPinBtn.add_theme_constant_override("icon_max_width", 14)
	_gpPinBtn.custom_minimum_size = Vector2(24.0, 24.0)
	_gpPinBtn.toggled.connect(_gpOnPinToggled)
	# Insert BEFORE the reset button: [title ... pin close reset].
	# 插到回位按钮**之前**：[标题 …… 钉住 关闭 回位]。
	gpHeader.add_child(_gpPinBtn)
	gpHeader.move_child(_gpPinBtn, gpHeader.get_child_count() - 2)
	_gpCloseBtn = Button.new()
	_gpCloseBtn.flat = true
	_gpCloseBtn.focus_mode = Control.FOCUS_NONE
	_gpCloseBtn.tooltip_text = I18n.gpTr("hud.close")
	_gpCloseBtn.set_meta("gpKey", "hud.close")
	var gpCloseIcon: Texture2D = load("res://assets/icons/close.svg") as Texture2D
	if gpCloseIcon != null:
		_gpCloseBtn.icon = gpCloseIcon
	_gpCloseBtn.add_theme_constant_override("icon_max_width", 14)
	_gpCloseBtn.custom_minimum_size = Vector2(24.0, 24.0)
	_gpCloseBtn.pressed.connect(gpSlideOut)
	gpHeader.add_child(_gpCloseBtn)
	gpHeader.move_child(_gpCloseBtn, gpHeader.get_child_count() - 2)
	# ESC = slide out (same semantics as the X button; the panel self-wires its own
	# signal). / ESC = 滑出（与 X 按钮同语义；面板自连自身信号）。
	gpEscPressed.connect(gpSlideOut)
	I18n.gpLocaleChanged.connect(_gpRefreshText)
	visible = false


# Adopt the inspector tabs (reparent). Safe to call once; the object reference does not
# change, so no coordinator re-wiring is needed.
# 接管属性标签页（重挂载）。只调用一次；对象引用不变，协调者连线无需重接。
func gpAttachTabs(gpTabs: TabContainer) -> void:
	if gpTabs == null or _gpTabs != null:
		return
	_gpTabs = gpTabs
	gpSetBody(gpTabs)


# Set the pinned state programmatically (F2 workbench toggle). Emits nothing when the
# state does not change.
# 以编程方式设置钉住（F2 工作台切换）。状态不变时不发信号。
func gpSetPinned(gpOn: bool) -> void:
	if gpPinned == gpOn:
		return
	gpPinned = gpOn
	if _gpPinBtn != null:
		_gpPinBtn.set_pressed_no_signal(gpOn)
	gpPinChanged.emit(gpOn)


# Open / close: instant visibility toggle (no tween) — the floating panel must appear
# where it was parked, on the same frame.
# 开 / 合：即时切换可见性（无补间）—— 浮动面板必须当帧出现在它被停放的岗位上。
func gpSlideIn() -> void:
	gpIsOpen = true
	visible = true


func gpSlideOut() -> void:
	gpIsOpen = false
	visible = false


# Pin button toggled by the user: mirror the state and announce it.
# 用户点击钉住：镜像状态并通告。
func _gpOnPinToggled(gpOn: bool) -> void:
	gpPinned = gpOn
	gpPinChanged.emit(gpOn)


# Re-translate pin / close tooltips on locale change (title lives in the base).
# 语言切换后重翻译钉住 / 关闭提示（标题归基类管）。
func _gpRefreshText(_gpLocale: String) -> void:
	if _gpPinBtn == null:
		return
	_gpPinBtn.tooltip_text = I18n.gpTr("hud.unpin" if _gpPinBtn.button_pressed else "hud.pin")
	_gpCloseBtn.tooltip_text = I18n.gpTr("hud.close")
