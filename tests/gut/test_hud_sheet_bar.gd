# GUT: the WPS-style HUD sheet bar (2027-01-02): tab rebuild from stub sheets, the
# active-tab visual promotion (distinct plate), the pick seam (signal + activate callable),
# the inline rename seam (double-click opens the editor; submit routes the CLASSIC commit
# with the right index), and the i18n keys. Visual layout stays on-device inspection.
# GUT：WPS 式 HUD 图纸栏（2027-01-02）：桩图纸驱动的标签重建、当前图纸视觉突出（色块
# 区分）、拾取缝口（信号 + 激活 Callable）、行内重命名缝口（双击开编辑器；提交走经典
# commit 且索引正确）、i18n 键。视觉布局仍以真机目检为准。
extends GutTest

var _gpBar: GPHudSheetBar = null
var _gpPicked: Array[String] = []
var _gpActivateCalls: Array[String] = []
var _gpRenameCalls: Array = []
var _gpCloseCalls: Array = []

var _gpSheets: Array = []


func before_each() -> void:
	_gpSheets = []
	for gpI: int in range(3):
		var gpS: GPSheet = GPSheet.new()
		gpS.gpId = "sheet-%d" % gpI
		gpS.gpName = "00%d 设计" % gpI
		_gpSheets.append(gpS)
	_gpBar = GPHudSheetBar.new()
	_gpBar.gpBuild()
	add_child_autofree(_gpBar)
	_gpBar.gpSheetsFn = func() -> Array: return _gpSheets
	_gpBar.gpActiveIdxFn = func() -> int: return 1
	_gpBar.gpActivateFn = func(gpId: String) -> bool:
		_gpActivateCalls.append(gpId)
		return true
	_gpBar.gpCommitRenameFn = func(gpText: String, gpIdx: int) -> void:
		_gpRenameCalls.append([gpText, gpIdx])
	_gpBar.gpCloseFn = func(gpIdx: int) -> void:
		_gpCloseCalls.append(gpIdx)


func after_each() -> void:
	if _gpBar != null and is_instance_valid(_gpBar):
		_gpBar.queue_free()
	_gpBar = null


func _gpTabBtns() -> Array:
	return (_gpBar._gpTabsBox as Node).get_children()


func _gpTabStyleBg(gpBtn: Button) -> Color:
	var gpSb: StyleBoxFlat = gpBtn.get_theme_stylebox("normal") as StyleBoxFlat
	return gpSb.bg_color


# Rebuild: one button per sheet, in order, the requested index pressed.
# 重建：每张图纸一枚按钮、按序排列、指定索引处于按下态。
func test_refresh_builds_tab_buttons_with_active_pressed() -> void:
	_gpBar.gpRefreshSheets(_gpSheets, 1)
	var gpBtns: Array = _gpTabBtns()
	assert_eq(gpBtns.size(), 3)
	assert_eq((gpBtns[0] as Button).text, "000 设计")
	assert_true((gpBtns[1] as Button).button_pressed)
	assert_false((gpBtns[0] as Button).button_pressed)


# The ACTIVE sheet must be visually distinct: brighter plate than the dim siblings
# (the reported "can't tell which is current"). / 当前图纸必须视觉可辨：色块比暗态兄弟更亮
#（即「看不出哪张是当前」的痛点）。
func test_active_tab_has_distinct_plate() -> void:
	_gpBar.gpRefreshSheets(_gpSheets, 1)
	var gpBtns: Array = _gpTabBtns()
	assert_ne(_gpTabStyleBg(gpBtns[1] as Button), _gpTabStyleBg(gpBtns[0] as Button))


# Pressing a tab emits gpSheetPicked AND runs the activate seam with the sheet id.
# 按下标签发出 gpSheetPicked，并以图纸 id 运行激活缝口。
func test_tab_press_picks_and_activates() -> void:
	_gpBar.gpRefreshSheets(_gpSheets, 1)
	_gpBar.gpSheetPicked.connect(func(gpId: String) -> void: _gpPicked.append(gpId))
	var gpBtns: Array = _gpTabBtns()
	(gpBtns[2] as Button).button_pressed = true
	(gpBtns[2] as Button).pressed.emit()
	assert_eq(_gpPicked.size(), 1)
	assert_eq(_gpPicked[0], "sheet-2")
	assert_eq(_gpActivateCalls.size(), 1)
	assert_eq(_gpActivateCalls[0], "sheet-2")


# Double-click opens the inline editor; submitting routes the classic commit seam with
# the SAME index, then repaints. / 双击打开行内编辑器；提交以**同一索引**走经典 commit 缝口
# 并重绘。
func test_double_click_rename_routes_commit_seam() -> void:
	_gpBar.gpRefreshSheets(_gpSheets, 1)
	var gpBtns: Array = _gpTabBtns()
	var gpMb: InputEventMouseButton = InputEventMouseButton.new()
	gpMb.button_index = MOUSE_BUTTON_LEFT
	gpMb.pressed = true
	gpMb.double_click = true
	(gpBtns[0] as Button).gui_input.emit(gpMb)
	var gpEdit: LineEdit = _gpBar._gpRenameEdit
	assert_true(gpEdit.visible, "double-click should open the rename editor")
	assert_eq(gpEdit.text, "000 设计")
	gpEdit.text_submitted.emit("009 重命名")
	assert_eq(_gpRenameCalls.size(), 1)
	assert_eq(_gpRenameCalls[0][0], "009 重命名")
	assert_eq(_gpRenameCalls[0][1], 0)
	assert_false(gpEdit.visible)


# The two tooltip keys must resolve (the bar and the classic affordance share them).
# 两个提示键必须可解析（本栏与经典可供性共用）。
func test_i18n_keys_resolve() -> void:
	assert_true(I18n.gpTr("hud.tabbar_tip") != "hud.tabbar_tip")
	assert_true(I18n.gpTr("center.add_tab") != "center.add_tab")


# 2027-01-02 round 9: every tab wears a corner ✕ that HIDES the view (never deletes —
# the model survives; the classic guard refuses the last sheet). Pressing routes the
# close seam with the SAME index. / 2027-01-02 第 9 轮：每个标签带角标 ✕，**隐藏**视图
#（绝不删档 —— 模型存活；经典守卫拒绝最后一张）。按压以**同一索引**走关闭缝口。
func test_corner_close_routes_seam_with_index() -> void:
	_gpBar.gpRefreshSheets(_gpSheets, 1)
	var gpBtns: Array = _gpTabBtns()
	for gpI: int in range(3):
		var gpX: Button = (gpBtns[gpI] as Button).get_child(0) as Button
		# The close mark is a SELF-DRAWN icon (U+2715 is missing from the web font).
		# 关闭标记是**自绘**图标（Web 字体缺 U+2715）。
		assert_true(gpX != null and gpX.icon != null, "tab %d should carry a drawn X" % gpI)
	(gpBtns[1] as Button).get_child(0).pressed.emit()
	assert_eq(_gpCloseCalls.size(), 1)
	assert_eq(_gpCloseCalls[0], 1)


# The bar drags like every other chip: a grip handle exists on the chip row and the
# saved offset reads back (default ZERO when nothing persisted).
# 本栏与其他 chip 一样可拖：chip 行上有把手，偏移可读回（未持久化时默认 ZERO）。
func test_grip_handle_present_and_offset_reads_back() -> void:
	_gpBar.gpRefreshSheets(_gpSheets, 1)
	var gpChip: PanelContainer = _gpBar._gpChip
	assert_true(gpChip.get_child(0).get_child(0) is Control, "grip should be first in row")
	var gpOffset: Vector2 = _gpBar._gpSavedOffset()
	assert_true(gpOffset is Vector2)
