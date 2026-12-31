class_name GPHudFloatPanel
extends Control
# Copyright © 2026 Jonson Wang
# Reusable HUD floating panel (2026-12-30, W20 track 2): drag by header, resize by ANY
# border — four edge strips + four corner grips (8-direction), geometry persisted per key
# in Settings.gpHudUi["panel_geo"]
# ({"pos": Vector2, "size": Vector2}), and a reset button that clears the stored geo so
# the owner's DEFAULT edge-docked rect applies again — the "unpark" affordance.
# HUD 可复用浮动面板（2026-12-30，W20 轨道2）：标题栏拖动、**任意边框 / 四角**八向缩放；
# 几何按键持久化于 Settings.gpHudUi["panel_geo"]；回位按钮清除存储几何 —— 恢复所有者默认
# （贴边停靠）矩形，即「解除固定」。
# ROOT IS A PLAIN CONTROL (not a container): the visual PanelContainer and the resize
# grip overlay keep their anchors — a Container parent would force-lay them full-rect.
# 根节点是**普通 Control**（非容器）：视觉 PanelContainer 与缩放把手浮层才能保住锚点
#（容器父节点会把子项强制铺满）。
# ADR-47: new feature → new file. / ADR-47：新功能落新文件。规范：变量显式类型。

# The user cleared the stored geometry (owner re-applies its default rect).
# 用户清除了存储几何（所有者重新应用默认矩形）。
signal gpGeoReset

# ESC was pressed while visible (all-popups-close-on-ESC, 2026-12-31): the owner decides
# the close semantics (chrome re-docks the left palette; the property panel slides out).
# 可见时按下了 ESC（弹窗一律 ESC 可关，2026-12-31）：关闭语义由所有者定（chrome 收回
# 左栏图元库；属性面板滑出）。
signal gpEscPressed

# Persistence entry + floors. / 持久化键 + 最小尺寸下限。
const GP_GEO_DICT: String = "panel_geo"
const GP_MIN_SIZE: Vector2 = Vector2(220.0, 180.0)

# Pop-at-mouse shaping: gap to the mouse point, fill ratio of the free quadrant, and
# the "still central" threshold per axis (a min free space below this = edge/corner).
# 鼠标处弹出成形参数：离鼠标点的间隙、自由象限的填充比、「仍算居中」的各轴阈值
#（低于阈值的自由空间 = 边缘 / 角落）。
const GP_POP_GAP: float = 12.0
const GP_POP_FILL: float = 0.8
const GP_POP_EDGE_ZONE: float = 200.0

# Which entry this panel owns in panel_geo ("left" / "prop"). / 本面板在 panel_geo 的键。
var gpStoreKey: String = ""

# Header (drag surface) + reset button, exposed for panel-specific extra buttons.
# 头部（拖拽面）+ 回位按钮；暴露给子类加面板专属按钮（钉住 / 关闭）。
var gpHeader: HBoxContainer = null
var gpResetBtn: Button = null

var _gpBox: VBoxContainer = null
var _gpBody: Control = null
var _gpTitle: Label = null
var _gpTitleKey: String = ""
# Drag state: "" idle / "move" / "resize"; press pos; rect at press.
# 拖拽状态："" 空闲 / "move" 移动 / "resize" 缩放；按下位置；起拖矩形。
var _gpDragMode: String = ""
var _gpPressPos: Vector2 = Vector2.ZERO
var _gpStartRect: Rect2 = Rect2()


# Build the chrome: visual panel + header (title / reset) + body slot + resize zones.
# 构建 chrome：视觉面板 + 头部（标题 / 回位）+ 内容槽 + 缩放热区。
func gpSetup(gpKey: String, gpTitleKey: String) -> void:
	gpStoreKey = gpKey
	_gpTitleKey = gpTitleKey
	mouse_filter = Control.MOUSE_FILTER_PASS
	var gpPanel: PanelContainer = PanelContainer.new()
	gpPanel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var gpSb: StyleBoxFlat = StyleBoxFlat.new()
	gpSb.bg_color = GPChromeStyle.GP_CHROME_BG
	gpSb.border_color = GPChromeStyle.GP_BORDER
	gpSb.set_border_width_all(1)
	gpSb.set_corner_radius_all(6)
	gpSb.set_content_margin_all(6.0)
	gpPanel.add_theme_stylebox_override("panel", gpSb)
	add_child(gpPanel)
	_gpBox = VBoxContainer.new()
	_gpBox.add_theme_constant_override("separation", 4)
	gpPanel.add_child(_gpBox)
	gpHeader = HBoxContainer.new()
	gpHeader.custom_minimum_size = Vector2(0.0, 24.0)
	gpHeader.add_theme_constant_override("separation", 4)
	gpHeader.mouse_filter = Control.MOUSE_FILTER_STOP
	gpHeader.gui_input.connect(_gpOnHeaderInput)
	_gpBox.add_child(gpHeader)
	_gpTitle = Label.new()
	_gpTitle.text = I18n.gpTr(_gpTitleKey)
	_gpTitle.add_theme_font_size_override("font_size", 13)
	_gpTitle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gpTitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gpHeader.add_child(_gpTitle)
	gpResetBtn = Button.new()
	gpResetBtn.flat = true
	gpResetBtn.focus_mode = Control.FOCUS_NONE
	gpResetBtn.text = I18n.gpTr("hud.reset_pos")
	gpResetBtn.tooltip_text = I18n.gpTr("hud.reset_pos")
	gpResetBtn.add_theme_font_size_override("font_size", 12)
	gpResetBtn.pressed.connect(gpResetGeo)
	gpHeader.add_child(gpResetBtn)
	_gpMakeResizeZones()
	I18n.gpLocaleChanged.connect(_gpRefreshTexts)


# Adopt a body control (reparent; expand below the header). / 接管内容控件（重挂载，
# 在头部下方撑满）。Once. / 仅一次。
func gpSetBody(gpCtrl: Control) -> void:
	if _gpBody != null or gpCtrl == null:
		return
	_gpBody = gpCtrl
	var gpOld: Node = gpCtrl.get_parent()
	if gpOld != null:
		gpOld.remove_child(gpCtrl)
	gpCtrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpCtrl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_gpBox.add_child(gpCtrl)


# Apply geometry: stored (floating) geo wins; else the owner's default rect. Fitted
# fully on-screen either way (size capped, whole rect inside — see _gpFitOnScreen).
# 应用几何：有存储（浮动）几何则优先，否则用所有者默认矩形；两种情况都**完整**入屏
#（尺寸封顶、整矩形在屏内 —— 见 _gpFitOnScreen）。
func gpApplyGeometry(gpDefault: Rect2) -> void:
	var gpRect: Rect2 = gpDefault
	var gpStored: Dictionary = _gpStoredGeo()
	if not gpStored.is_empty():
		gpRect = Rect2(gpStored.get("pos", gpDefault.position) as Vector2,
			gpStored.get("size", gpDefault.size) as Vector2)
	_gpFitOnScreen(gpRect.position, gpRect.size)


# Pop-at-mouse sizing policy (2026-12-31 user feedback): the SHAPE adapts to the mouse
# point — central sheet area ⇒ SQUARE (balanced quadrant sides, the smaller wins), near
# an edge/corner ⇒ ELONGATED rectangle (0.8× of the free space, aspect follows the free
# quadrant). It opens toward the roomier side of each axis, 12 px off the mouse point;
# _gpFitOnScreen is the final on-screen safety net. Nothing is written to the stored geo.
# 鼠标处弹出的尺寸策略（2026-12-31 用户反馈）：**形状随鼠标位置自适应** —— 图面中部 ⇒
# **方形**（各向可用空间均衡取小）；贴近边角 ⇒ **长方形**（自由空间的 0.8×，长宽比随自由
# 象限）。朝各轴更空的一侧展开、离鼠标点 12px；_gpFitOnScreen 作最终入屏保险。不写存储几何。
func gpShowAt(gpPos: Vector2) -> void:
	var gpView: Vector2 = get_parent_area_size()
	var gpLeft: float = gpPos.x - GP_POP_GAP
	var gpRight: float = gpView.x - gpPos.x - GP_POP_GAP
	var gpUp: float = gpPos.y - GP_POP_GAP
	var gpDown: float = gpView.y - gpPos.y - GP_POP_GAP
	var gpW: float = maxf(GP_MIN_SIZE.x, maxf(gpLeft, gpRight) * GP_POP_FILL)
	var gpH: float = maxf(GP_MIN_SIZE.y, maxf(gpUp, gpDown) * GP_POP_FILL)
	if minf(gpLeft, gpRight) >= GP_POP_EDGE_ZONE and minf(gpUp, gpDown) >= GP_POP_EDGE_ZONE:
		# Central area: square. / 图面中部：方形。
		var gpSide: float = maxf(GP_MIN_SIZE.x, minf(gpW, gpH))
		gpW = gpSide
		gpH = gpSide
	var gpX: float = gpPos.x + GP_POP_GAP if gpRight >= gpLeft else gpPos.x - gpW - GP_POP_GAP
	var gpY: float = gpPos.y + GP_POP_GAP if gpDown >= gpUp else gpPos.y - gpH - GP_POP_GAP
	_gpFitOnScreen(Vector2(gpX, gpY), Vector2(gpW, gpH))
	visible = true


# Shared on-screen fit: size capped to the view (min-size floor kept), then position
# clamped so the WHOLE rect stays inside — a popup must never spill off the canvas.
# 统一入屏适配：尺寸先封顶到视口（保住最小尺寸下限），再把位置钳到**整个矩形**都在
# 屏内 —— 弹出面板绝不伸出画布。
func _gpFitOnScreen(gpPos: Vector2, gpSizeV: Vector2) -> void:
	var gpView: Vector2 = get_parent_area_size()
	var gpFit: Vector2 = Vector2(
		minf(gpSizeV.max(GP_MIN_SIZE).x, maxf(GP_MIN_SIZE.x, gpView.x)),
		minf(gpSizeV.max(GP_MIN_SIZE).y, maxf(GP_MIN_SIZE.y, gpView.y)))
	size = gpFit
	position = Vector2(
		clampf(gpPos.x, 0.0, maxf(0.0, gpView.x - gpFit.x)),
		clampf(gpPos.y, 0.0, maxf(0.0, gpView.y - gpFit.y)))


# ESC closes the popup (visible only — hidden panels let ESC fall through to the canvas
# tool cancel path). Shortcut stage runs BEFORE gui/unhandled input.
# ESC 关闭弹窗（仅可见时 —— 隐藏面板让 ESC 落到画布工具取消路径）。shortcut 阶段先于
# gui / unhandled 输入。
func _shortcut_input(gpEvent: InputEvent) -> void:
	if not visible or not (gpEvent is InputEventKey):
		return
	var gpKey: InputEventKey = gpEvent as InputEventKey
	if gpKey.pressed and not gpKey.echo and gpKey.keycode == KEY_ESCAPE:
		gpEscPressed.emit()
		get_viewport().set_input_as_handled()


# Unpark: clear the stored geo; the next layout pass re-docks the panel (解除固定).
# 回位：清除存储几何；下一次布局把面板贴回默认停靠位。
func gpResetGeo() -> void:
	var gpSettings: Object = get_node_or_null("/root/Settings")
	if gpSettings != null and gpStoreKey != "":
		var gpUi: Dictionary = gpSettings.gpHudUi as Dictionary
		var gpGeo: Dictionary = gpUi.get(GP_GEO_DICT, {}) as Dictionary
		if gpGeo.has(gpStoreKey):
			gpGeo.erase(gpStoreKey)
			gpUi[GP_GEO_DICT] = gpGeo
			gpSettings.gpSave()
	gpGeoReset.emit()


func _gpStoredGeo() -> Dictionary:
	var gpSettings: Object = get_node_or_null("/root/Settings")
	if gpSettings == null or gpStoreKey == "":
		return {}
	var gpGeo: Dictionary = (gpSettings.gpHudUi as Dictionary).get(GP_GEO_DICT, {}) as Dictionary
	return gpGeo.get(gpStoreKey, {}) as Dictionary


func _gpStoreGeo(gpPos: Vector2, gpSizeV: Vector2) -> void:
	var gpSettings: Object = get_node_or_null("/root/Settings")
	if gpSettings == null:
		return
	var gpUi: Dictionary = gpSettings.gpHudUi as Dictionary
	var gpGeo: Dictionary = gpUi.get(GP_GEO_DICT, {}) as Dictionary
	gpGeo[gpStoreKey] = {"pos": gpPos, "size": gpSizeV}
	gpUi[GP_GEO_DICT] = gpGeo
	gpSettings.gpSave()


# Border resize zones: four invisible edge strips + four drawn corner grips (anchored
# overlays on the plain-Control root — a container parent would force them full-rect,
# see the class comment). Cursor shape is the edge affordance; corners also draw the
# tick marks. Each zone arms the shared drag with its direction string.
# 边框缩放热区：四条隐形边条 + 四个自绘角把手（锚定在普通 Control 根上 —— 容器父节点会
# 把它们铺满，见类注释）。边条靠光标形状供知；角把手另画点阵斜纹。每个区域用自身
# 方向串给共享拖拽上膛。
func _gpMakeResizeZones() -> void:
	_gpMakeZone("n", Control.PRESET_TOP_WIDE, Vector2(0.0, 6.0), Control.CURSOR_VSIZE, false)
	_gpMakeZone("s", Control.PRESET_BOTTOM_WIDE, Vector2(0.0, 6.0), Control.CURSOR_VSIZE, false)
	_gpMakeZone("w", Control.PRESET_LEFT_WIDE, Vector2(6.0, 0.0), Control.CURSOR_HSIZE, false)
	_gpMakeZone("e", Control.PRESET_RIGHT_WIDE, Vector2(6.0, 0.0), Control.CURSOR_HSIZE, false)
	_gpMakeZone("nw", Control.PRESET_TOP_LEFT, Vector2(12.0, 12.0), Control.CURSOR_FDIAGSIZE, true)
	_gpMakeZone("ne", Control.PRESET_TOP_RIGHT, Vector2(12.0, 12.0), Control.CURSOR_BDIAGSIZE, true)
	_gpMakeZone("sw", Control.PRESET_BOTTOM_LEFT, Vector2(12.0, 12.0), Control.CURSOR_BDIAGSIZE, true)
	_gpMakeZone("se", Control.PRESET_BOTTOM_RIGHT, Vector2(12.0, 12.0), Control.CURSOR_FDIAGSIZE, true)


# One hit zone: min size set BEFORE the preset (the offsets are derived from it — the
# 2026-12-29 empty-chip trap), then anchored. gui_input emits (event) FIRST — bind
# appends the direction AFTER it (same trap).
# 单个命中区：先设最小尺寸再套 preset（offsets 由它推导 —— 2026-12-29 空 chip 教训），
# 再锚定。gui_input 先发（event）—— bind 把方向**追加在后**（同一教训）。
func _gpMakeZone(gpDir: String, gpPreset: int, gpMin: Vector2, gpCursor: int, gpDrawn: bool) -> void:
	var gpZone: Control = Control.new()
	gpZone.custom_minimum_size = gpMin
	gpZone.mouse_filter = Control.MOUSE_FILTER_STOP
	gpZone.mouse_default_cursor_shape = gpCursor
	gpZone.set_anchors_and_offsets_preset(gpPreset)
	if gpDrawn:
		gpZone.draw.connect(_gpDrawCorner.bind(gpZone, gpDir))
	gpZone.gui_input.connect(_gpOnZoneInput.bind(gpDir))
	add_child(gpZone)


# Corner ticks: one SE-anchored geometry, mirrored for the other three corners via
# draw_set_transform — no per-corner duplicated math.
# 角点阵：一份右下角几何，其余三角经 draw_set_transform 镜像 —— 不为每个角重复数学。
func _gpDrawCorner(gpGrip: Control, gpDir: String) -> void:
	var gpS: Vector2 = gpGrip.size
	var gpOff: Vector2 = Vector2.ZERO
	var gpScale: Vector2 = Vector2.ONE
	if gpDir.contains("w"):
		gpOff.x = gpS.x
		gpScale.x = -1.0
	if gpDir.contains("n"):
		gpOff.y = gpS.y
		gpScale.y = -1.0
	gpGrip.draw_set_transform(gpOff, 0.0, gpScale)
	for gpI: int in range(3):
		gpGrip.draw_line(Vector2(2.0 + gpI * 3.0, gpS.y - 2.0),
			Vector2(gpS.x - 2.0, 2.0 + gpI * 3.0), GPChromeStyle.GP_BORDER, 1.0)
	gpGrip.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# Header drag = move. / 头部拖动 = 移动整块面板。
func _gpOnHeaderInput(gpEvent: InputEvent) -> void:
	_gpOnDragInput(gpEvent, "move")


# Border zone input: the bound direction string is the drag mode.
# 边框热区输入：绑定的方向串即拖拽模式。
func _gpOnZoneInput(gpEvent: InputEvent, gpDir: String) -> void:
	_gpOnDragInput(gpEvent, gpDir)


# Shared drag arming for move/resize (⚠️ gui_input emits (event) FIRST — the handler
# keeps (event) only; mode comes from the connected wrapper). While a button is held,
# the engine keeps delivering motion to the armed control, so the drag survives leaving
# the zone/header.
# 移动 / 缩放共用的上膛逻辑（⚠️ gui_input 先发（event）—— 处理函数只收（event），
# 模式由包装函数给出）。按键期间引擎会把移动事件持续送达上膛控件，故拖出区域也不断。
func _gpOnDragInput(gpEvent: InputEvent, gpMode: String) -> void:
	if gpEvent is InputEventMouseMotion and _gpDragMode != "":
		var gpDelta: Vector2 = (gpEvent as InputEventMouseMotion).global_position - _gpPressPos
		if _gpDragMode == "move":
			position = _gpStartRect.position + gpDelta
		else:
			_gpApplyResize(gpDelta, _gpDragMode)
		return
	if not (gpEvent is InputEventMouseButton):
		return
	var gpMb: InputEventMouseButton = gpEvent as InputEventMouseButton
	if gpMb.button_index != MOUSE_BUTTON_LEFT:
		return
	if gpMb.pressed:
		_gpDragMode = gpMode
		_gpPressPos = gpMb.global_position
		_gpStartRect = Rect2(position, size)
	elif _gpDragMode == gpMode:
		_gpDragMode = ""
		_gpStoreGeo(position, size)


# Directional resize. The mode string IS the direction ("n"/"s"/"e"/"w" + combos).
# West/north move the origin; the clamp upper bound is the START OPPOSITE EDGE, so the
# panel still GROWS when dragged outward, and when the min-size floor is hit the
# opposite edge stays put (no drift).
# 方向缩放。模式串即方向（"n"/"s"/"e"/"w" 及组合）。西 / 北移动原点；钳制上界为起始
# **对侧边**，故向外拖仍能**放大**；触到最小尺寸下限时对侧边保持不动（不漂移）。
func _gpApplyResize(gpDelta: Vector2, gpDir: String) -> void:
	var gpPos: Vector2 = _gpStartRect.position
	var gpSize: Vector2 = _gpStartRect.size
	if gpDir.contains("e"):
		gpSize.x = maxf(GP_MIN_SIZE.x, _gpStartRect.size.x + gpDelta.x)
	if gpDir.contains("w"):
		gpSize.x = clampf(_gpStartRect.size.x - gpDelta.x, GP_MIN_SIZE.x,
			maxf(GP_MIN_SIZE.x, _gpStartRect.end.x))
		gpPos.x = _gpStartRect.end.x - gpSize.x
	if gpDir.contains("s"):
		gpSize.y = maxf(GP_MIN_SIZE.y, _gpStartRect.size.y + gpDelta.y)
	if gpDir.contains("n"):
		gpSize.y = clampf(_gpStartRect.size.y - gpDelta.y, GP_MIN_SIZE.y,
			maxf(GP_MIN_SIZE.y, _gpStartRect.end.y))
		gpPos.y = _gpStartRect.end.y - gpSize.y
	position = gpPos
	size = gpSize


func _gpRefreshTexts(_gpLocale: String) -> void:
	_gpTitle.text = I18n.gpTr(_gpTitleKey)
	gpResetBtn.text = I18n.gpTr("hud.reset_pos")
	gpResetBtn.tooltip_text = I18n.gpTr("hud.reset_pos")
