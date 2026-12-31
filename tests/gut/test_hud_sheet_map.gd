# GUT: HUD increment 6 — B-key library pop-at-mouse + M-key all-sheets map (2026-12-30).
# GUT：HUD 增量 6 —— B 键图元库鼠标处弹出 + M 键全图纸概览地图（2026-12-30）。
# Headless-deterministic: gpShowAt geometry (on-screen clamp, no stored-geo write), the
# sheet map's data contract (card count, columns clamp, current-sheet marker, chosen-id
# signal, jump seam, close-on-card), and the i18n keys resolving. Visual layout is
# on-device inspection only.
# headless 可确定验证：gpShowAt 几何（屏内钳制、不写存储几何）、地图数据契约（卡片数、
# 列数钳制、当前图纸标记、选中 id 信号、跳转缝口、选卡即关）、i18n 键解析。视觉布局仅真机目检。
extends GutTest

const GP_GEO_KEY: String = "left"

var _gpMap: GPHudSheetMap = null
var _gpPanel: GPHudFloatPanel = null


func after_each() -> void:
	if _gpMap != null and is_instance_valid(_gpMap):
		_gpMap.queue_free()
	_gpMap = null
	if _gpPanel != null and is_instance_valid(_gpPanel):
		_gpPanel.queue_free()
	_gpPanel = null


# ---- gpShowAt / 鼠标处弹出 ----

# gpShowAt must fit the WHOLE rect on-screen: position clamped AND size capped to the
# parent area — a popup must never spill off the canvas (2026-12-31 user feedback).
# gpShowAt 必须**整个矩形**入屏：位置钳制 + 尺寸封顶到父区 —— 弹出面板绝不伸出画布
#（2026-12-31 用户反馈）。
func test_show_at_clamps_inside_parent_area() -> void:
	_gpPanel = GPHudFloatPanel.new()
	_gpPanel.gpSetup(GP_GEO_KEY, "hud.library")
	add_child_autofree(_gpPanel)
	await get_tree().process_frame
	# Get the panel past min size first, then demand a far-off-screen origin.
	# 先让面板获得最小尺寸，再要求一个远在屏外的原点。
	_gpPanel.gpApplyGeometry(Rect2(0.0, 44.0, 248.0, 400.0))
	var gpView: Vector2 = _gpPanel.get_parent_area_size()
	_gpPanel.gpShowAt(Vector2(gpView.x + 5000.0, gpView.y + 5000.0))
	assert_true(_gpPanel.visible, "gpShowAt 必须显示面板")
	assert_lte(_gpPanel.position.x + _gpPanel.size.x, gpView.x + 1.0, "整矩形必须在右缘之内")
	assert_lte(_gpPanel.position.y + _gpPanel.size.y, gpView.y + 1.0, "整矩形必须在下缘之内")
	assert_true(_gpPanel.position.x >= 0.0 and _gpPanel.position.y >= 0.0, "原点不得为负")


# Central mouse ⇒ SQUARE: width equals height, and the panel starts clear of the mouse
# point (2026-12-31 shape policy).
# 图面中部鼠标 ⇒ 方形：宽等于高，且面板起点避开鼠标点（2026-12-31 形状策略）。
func test_show_at_central_mouse_yields_square() -> void:
	_gpPanel = GPHudFloatPanel.new()
	_gpPanel.gpSetup(GP_GEO_KEY, "hud.library")
	add_child_autofree(_gpPanel)
	await get_tree().process_frame
	var gpView: Vector2 = _gpPanel.get_parent_area_size()
	var gpMouse: Vector2 = gpView * 0.5
	_gpPanel.gpShowAt(gpMouse)
	assert_eq(_gpPanel.size.x, _gpPanel.size.y, "图面中部弹出必须为方形（宽=高）")
	assert_lte(_gpPanel.position.x + _gpPanel.size.x, gpView.x + 1.0, "方形仍须完整入屏")
	assert_lte(_gpPanel.position.y + _gpPanel.size.y, gpView.y + 1.0, "方形仍须完整入屏")
	assert_gte(_gpPanel.position.x, gpMouse.x, "方形起点须避开鼠标点（X）")
	assert_gte(_gpPanel.position.y, gpMouse.y, "方形起点须避开鼠标点（Y）")


# Mouse at the right EDGE (vertically central) ⇒ ELONGATED rectangle: the free axis
# (leftward) fills at 0.8× while the balanced axis stays at half-height share — shape
# follows the free space, environment-aspect independent.
# 鼠标贴右缘（垂直居中）⇒ 长方形：自由轴（向左）按 0.8× 撑满，均衡轴仍按半高份额
# —— 形状随自由空间，与环境长宽比无关。
func test_show_at_edge_mouse_yields_elongated() -> void:
	_gpPanel = GPHudFloatPanel.new()
	_gpPanel.gpSetup(GP_GEO_KEY, "hud.library")
	add_child_autofree(_gpPanel)
	await get_tree().process_frame
	var gpView: Vector2 = _gpPanel.get_parent_area_size()
	var gpMouse: Vector2 = Vector2(gpView.x - 10.0, gpView.y * 0.5)
	_gpPanel.gpShowAt(gpMouse)
	assert_ne(_gpPanel.size.x, _gpPanel.size.y, "贴缘弹出必须为长方形（宽≠高）")
	assert_lte(_gpPanel.position.x + _gpPanel.size.x, gpView.x + 1.0, "长方形必须完整入屏")
	assert_lte(_gpPanel.position.y + _gpPanel.size.y, gpView.y + 1.0, "长方形必须完整入屏")
	assert_lte(_gpPanel.position.x + _gpPanel.size.x, gpMouse.x, "面板不得压住鼠标点（右缘）")


# The pop-at path is TEMPORARY: it must NOT write the panel_geo store.
# 鼠标处弹出是**临时**落位：绝不得写 panel_geo 存储。func test_show_at_writes_nothing_to_stored_geo() -> void:
	_gpPanel = GPHudFloatPanel.new()
	_gpPanel.gpSetup(GP_GEO_KEY, "hud.library")
	add_child_autofree(_gpPanel)
	await get_tree().process_frame
	_gpPanel.gpApplyGeometry(Rect2(0.0, 44.0, 248.0, 400.0))
	var gpSettings: Object = get_node("/root/Settings")
	var gpGeoBefore: Dictionary = ((gpSettings.gpHudUi as Dictionary).get(
		"panel_geo", {}) as Dictionary).get(GP_GEO_KEY, {})
	_gpPanel.gpShowAt(Vector2(30.0, 60.0))
	var gpGeoAfter: Dictionary = ((gpSettings.gpHudUi as Dictionary).get(
		"panel_geo", {}) as Dictionary).get(GP_GEO_KEY, {})
	assert_eq(gpGeoAfter, gpGeoBefore, "gpShowAt 不得改写存储几何")


# ---- ESC close / ESC 关闭（2026-12-31 弹窗一律 ESC 可关） ----

# ESC closes the VISIBLE map. / 可见时 ESC 关闭地图。
func test_esc_closes_visible_sheet_map() -> void:
	var gpMap: GPHudSheetMap = _gpBuildMap([_gpFakeSheet("sh-a", "A")], "sh-a", [])
	gpMap.gpOpen()
	assert_true(gpMap.visible, "前置：地图已打开")
	gpMap._shortcut_input(_gpEscKey())
	assert_false(gpMap.visible, "ESC 必须关闭可见的地图")


# ESC is a no-op for the HIDDEN map — it must not swallow the canvas tool cancel path.
# 隐藏时 ESC 是空操作 —— 绝不得吞掉画布工具取消路径。
func test_esc_ignored_for_hidden_sheet_map() -> void:
	var gpMap: GPHudSheetMap = _gpBuildMap([], "", [])
	assert_false(gpMap.visible, "前置：地图隐藏")
	gpMap._shortcut_input(_gpEscKey())
	assert_false(gpMap.visible, "隐藏地图不得因 ESC 变化")


# The float panel emits gpEscPressed ONLY when visible (chrome re-docks / prop slides out).
# 浮板仅在可见时发 gpEscPressed（chrome 贴回 / 属性面板滑出）。
func test_float_panel_esc_signal_only_when_visible() -> void:
	_gpPanel = GPHudFloatPanel.new()
	_gpPanel.gpSetup(GP_GEO_KEY, "hud.library")
	add_child_autofree(_gpPanel)
	await get_tree().process_frame
	var gpHits: Array = []
	_gpPanel.gpEscPressed.connect(func() -> void: gpHits.append(1))
	_gpPanel.visible = false # Chrome hides fresh panels after setup. / 生产中由 chrome 建后隐藏。
	_gpPanel._shortcut_input(_gpEscKey())
	assert_eq(gpHits.size(), 0, "隐藏时不得发 ESC 信号")
	_gpPanel.gpShowAt(Vector2(30.0, 60.0))
	_gpPanel._shortcut_input(_gpEscKey())
	assert_eq(gpHits.size(), 1, "可见时必须发 ESC 信号")


func _gpEscKey() -> InputEventKey:
	var gpKey: InputEventKey = InputEventKey.new()
	gpKey.keycode = KEY_ESCAPE
	gpKey.pressed = true
	return gpKey


# ---- sheet map / 图纸概览地图 ----

# Two fake sheets via stub providers. / 经桩 provider 提供两张假图纸。
func _gpFakeSheet(gpId: String, gpName: String) -> GPSheet:
	var gpSheet: GPSheet = GPSheet.new()
	gpSheet.gpId = gpId
	gpSheet.gpName = gpName
	gpSheet.gpGraph = GPPIDGraph.new()
	return gpSheet


func _gpBuildMap(gpSheets: Array, gpActiveId: String, gpJumpLog: Array) -> GPHudSheetMap:
	_gpMap = GPHudSheetMap.new()
	_gpMap.gpSetup(
		func() -> Array: return gpSheets,
		func() -> String: return gpActiveId,
		func() -> Array[GPSymbolDef]:
			var gpEmpty: Array[GPSymbolDef] = []
			return gpEmpty,
		func(gpSheetId: String) -> void: gpJumpLog.append(gpSheetId))
	add_child_autofree(_gpMap)
	return _gpMap


func test_sheet_map_i18n_keys_resolve() -> void:
	for gpKey: String in ["hud.sheet_map", "hud.sheet_map_hint", "hud.you_are_here"]:
		assert_true(I18n.gpTr(gpKey) != gpKey and I18n.gpTr(gpKey) != "",
			"i18n 键必须已登记：" + gpKey)


func test_open_builds_one_card_per_sheet_and_marks_current() -> void:
	var gpMap: GPHudSheetMap = _gpBuildMap(
		[_gpFakeSheet("sh-a", "工艺流程图 A"), _gpFakeSheet("sh-b", "公用工程")],
		"sh-b", [])
	gpMap.gpOpen()
	assert_true(gpMap.visible, "gpOpen 必须显示地图")
	assert_eq(_gpCardCount(gpMap), 2, "每张图纸一张卡片")
	assert_true(_gpFindText(gpMap, "当前图纸"), "当前图纸卡片必须带「你在这里」标记")
	assert_true(_gpFindText(gpMap, "工艺流程图 A"), "卡片标题必须显示图纸名")
	gpMap.gpClose()
	assert_false(gpMap.visible, "gpClose 必须隐藏地图")


func test_columns_clamp_between_one_and_max() -> void:
	var gpMap: GPHudSheetMap = _gpBuildMap([], "", [])
	assert_eq(gpMap._gpColumns(1), 1, "单图纸单列")
	assert_eq(gpMap._gpColumns(3), 2, "3 张图纸 2 列（近方格）")
	assert_eq(gpMap._gpColumns(40), GPHudSheetMap.GP_MAX_COLS, "大量图纸钳制在最大列数")


func test_card_press_emits_id_calls_jump_and_closes() -> void:
	var gpJumpLog: Array = []
	var gpChosen: Array = []
	var gpMap: GPHudSheetMap = _gpBuildMap(
		[_gpFakeSheet("sh-a", "A"), _gpFakeSheet("sh-b", "B")], "", gpJumpLog)
	gpMap.gpSheetChosen.connect(func(gpId: String) -> void: gpChosen.append(gpId))
	gpMap.gpOpen()
	# Press the SECOND card directly (headless hit-routing is unreliable — probe pattern:
	# emit the card's own pressed signal).
	# 直接按下第二张卡片（headless 命中路由不可靠 —— 探针模式：直发卡片 pressed 信号）。
	var gpCards: Array[Button] = []
	_gpCollectCards(gpMap, gpCards)
	assert_eq(gpCards.size(), 2, "应有两张卡片按钮")
	gpCards[1].pressed.emit()
	assert_eq(gpJumpLog, ["sh-b"], "跳转缝口必须收到所选图纸 id")
	assert_eq(gpChosen, ["sh-b"], "gpSheetChosen 必须发出所选图纸 id")
	assert_false(gpMap.visible, "选卡后地图必须关闭")


# ---- helpers / 辅助 ----

func _gpCardCount(gpRoot: Node) -> int:
	var gpN: int = 0
	for gpChild in gpRoot.find_children("*", "Button", true, false):
		if (gpChild as Button).custom_minimum_size.y >= GPHudSheetMap.GP_PREVIEW_H + 40.0:
			gpN += 1
	return gpN


func _gpCollectCards(gpRoot: Node, gpOut: Array[Button]) -> void:
	for gpChild in gpRoot.find_children("*", "Button", true, false):
		var gpBtn: Button = gpChild as Button
		if gpBtn.custom_minimum_size.y >= GPHudSheetMap.GP_PREVIEW_H + 40.0:
			gpOut.append(gpBtn)


func _gpFindText(gpRoot: Node, gpNeedle: String) -> bool:
	for gpChild in gpRoot.find_children("*", "Label", true, false):
		if str((gpChild as Label).text).contains(gpNeedle):
			return true
	return false
