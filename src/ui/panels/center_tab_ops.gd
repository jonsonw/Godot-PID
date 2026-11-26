class_name GPCenterTabOps
extends RefCounted
# Copyright © 2026 Jonson Wang
# The tab strip's text: caption derivation, inline rename, and the close-button glyph.
# 标签带的文字：标题推导、行内重命名、以及关闭按钮字形。
#
# WHY THIS EXISTS / 为何存在：
# Renaming a sheet by double-clicking its tab is a self-contained use case with its own widget
# (a floating LineEdit) and its own state (which tab, is an edit open). It used to sit in
# GPCenterArea between the sheet collection and the fullscreen toggle. Caption derivation
# ("<number> <name>") lives here too, because the rename must write exactly what the caption
# later re-derives — keeping the two in one file stops them from drifting apart.
# 双击标签重命名是一个自足的小用例：自带控件（悬浮 LineEdit）与状态（改哪张、是否正在编辑）。
# 它原先夹在 GPCenterArea 的图纸集合与全屏开关之间。标题推导（「<编号> <名称>」）也放这里，
# 因为重命名写入的正是标题稍后重新推导的东西 —— 让两者同处一文件，才不会各自漂移。
#
# WHAT STAYS IN THE ROOT / 根类保留什么：
# the TabBar widget itself (its construction and its signal wiring to the sheet/page handlers),
# gpTabs, and the sheet-level side effects a rename triggers.
# TabBar 控件本体（构建、以及对图纸/页面处理器的信号接线）、gpTabs、以及重命名引发的
# 图纸级副作用。
#
# Interaction / 交互方式：the root injects itself as gpHost (composition root); this class drives
# the host only through its public ports (GPCenterArea.gp*) and through gpHost.gpPaneOps.
# 根类把自身注入为 gpHost（组合根装配）；本类只经宿主公开端口（GPCenterArea.gp*）与
# gpHost.gpPaneOps 驱动宿主。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

var gpHost: GPCenterArea = null

# Inline rename editor (double-click a sheet tab). Created once; top-level so it
# floats over the tab band without participating in the VBox layout.
# 行内重命名编辑器（双击图纸 tab）。仅创建一次；top-level 使其悬浮于标签带之上、
# 不参与 VBox 布局。
var _gpRenameEdit: LineEdit = null

# Index of the sheet being renamed (-1 while idle).
# 正在重命名的图纸下标（空闲时为 -1）。
var _gpRenameIdx: int = -1


# Rewrite every tab caption from its sheet. Number/name edits never re-order tabs, so the
# index each caption sits at is simply its tab's own.
# 依图纸重写每个标签标题。图号 / 名称的编辑绝不改变标签次序，故每个标题所在下标就是
# 其标签自身的。
func gpSyncTabTitles() -> void:
	for gpI in range(gpHost.gpTabs.size()):
		var gpSheet: GPSheet = (gpHost.gpTabs[gpI] as Dictionary).get("sheet") as GPSheet
		if gpSheet != null:
			gpHost.gpTabBar.set_tab_title(gpI, gpTitleOf(gpSheet))

# Tab caption: "<number> <name>" so the drawing number is visible on the sheet's tab — the same
# number the title block prints (.gpstd 图号 only lived in the block before).
# 标签标题：「<编号> <名称>」，使图纸编号在标签页上可见 —— 与标题栏打印的是同一个号
#（此前该号只存在于图签里）。
func gpTitleOf(gpSheet: GPSheet) -> String:
	if gpSheet == null:
		return ""
	var gpName: String = gpSheet.gpName.strip_edges()
	var gpNo: String = gpSheet.gpNumber.strip_edges()
	if gpNo == "":
		return gpName
	if gpName == "":
		return gpNo
	return "%s %s" % [gpNo, gpName]

# Generate a small, crisp "X" close icon for the tab bar (gpSize px, transparent bg).
# 为标签栏生成细巧的 “X” 关闭图标（gpSize 像素，透明底）。
func gpMakeCloseIcon(gpSize: int) -> Texture2D:
	var gpImg: Image = Image.create(gpSize, gpSize, false, Image.FORMAT_RGBA8)
	gpImg.fill(Color(0.0, 0.0, 0.0, 0.0))
	var gpCol: Color = Color(0.60, 0.62, 0.68, 1.0)
	var gpT: int = 1  # X line thickness in px / X 线宽（像素）
	for gpX in range(gpSize):
		for gpY in range(gpSize):
 # Two diagonals form an X. / 两条对角线构成 X。
			if abs(gpX - gpY) <= gpT or abs(gpX + gpY - (gpSize - 1)) <= gpT:
				gpImg.set_pixel(gpX, gpY, gpCol)
	return ImageTexture.create_from_image(gpImg)

# ======================= inline tab rename (double-click) =======================
# ======================= 行内标签重命名（双击）=======================
# A double click on the tab band starts an inline LineEdit over the clicked tab.
# Enter commits, Escape or focus loss cancels; the rename updates the tab title,
# the sheet record AND the GPSheet name so it survives a save/reload.
# 双击标签带即在对应标签上启动行内 LineEdit。回车提交、Esc 或失焦取消；重命名同时
# 更新标签标题、图纸记录与 GPSheet 名称，保存/重载后仍保留。
func gpOnTabBarInput(gpEvent: InputEvent) -> void:
	# GDScript does not narrow the `is` operand inside a compound condition, so cast once
	# first — this also removes the UNSAFE_PROPERTY_ACCESS warnings.
	# GDScript 不会在复合条件里收窄 `is` 的操作数类型，所以先做一次 cast —— 同时消除
	# UNSAFE_PROPERTY_ACCESS 警告。
	var gpMb: InputEventMouseButton = gpEvent as InputEventMouseButton
	if gpMb != null and gpMb.pressed and gpMb.double_click \
			and gpMb.button_index == MOUSE_BUTTON_LEFT:
		var gpIdx: int = gpHost.gpTabBar.get_tab_idx_at_point(gpHost.gpTabBar.get_local_mouse_position())
		if gpIdx >= 0:
			gpBeginRename(gpIdx)


# Show the rename editor over the tab at gpIdx.
# 在 gpIdx 处的标签上显示重命名编辑器。
func gpBeginRename(gpIdx: int) -> void:
	if gpIdx < 0 or gpIdx >= gpHost.gpTabs.size():
		return
	gpEndRename(true)
	_gpRenameIdx = gpIdx
	if _gpRenameEdit == null:
		_gpRenameEdit = LineEdit.new()
		# Top-level: floats over the tab band; containers skip top-level children.
		# top-level：悬浮于标签带之上；容器会跳过 top-level 子节点。
		_gpRenameEdit.set_as_top_level(true)
		_gpRenameEdit.visible = false
		_gpRenameEdit.text_submitted.connect(gpOnRenameSubmitted)
		_gpRenameEdit.gui_input.connect(gpOnRenameGuiInput)
		_gpRenameEdit.focus_exited.connect(gpEndRename.bind(true))
		gpHost.add_child(_gpRenameEdit)
	_gpRenameEdit.text = str(gpHost.gpTabs[gpIdx]["title"])
	var gpTabRect: Rect2 = gpHost.gpTabBar.get_tab_rect(gpIdx)
	_gpRenameEdit.global_position = gpHost.gpTabBar.get_global_rect().position + gpTabRect.position + Vector2(0.0, 1.0)
	# Never narrower than 80px: a freshly created "P&ID 1" tab is tiny but must stay editable.
	# 不得窄于 80px：新建的「P&ID 1」标签很小，但必须可编辑。
	_gpRenameEdit.size = Vector2(maxf(gpTabRect.size.x, 80.0), gpTabRect.size.y - 2.0)
	_gpRenameEdit.visible = true
	_gpRenameEdit.grab_focus()
	_gpRenameEdit.select_all()


# While the editor is open, Escape cancels the rename (commits nothing).
# 编辑器打开期间，Esc 取消重命名（不提交）。
func gpOnRenameGuiInput(gpEvent: InputEvent) -> void:
	# Same narrowing rule as gpOnTabBarInput. / 与 gpOnTabBarInput 同一条收窄规则。
	var gpKey: InputEventKey = gpEvent as InputEventKey
	if gpKey != null and gpKey.pressed and gpKey.keycode == KEY_ESCAPE:
		gpEndRename(false)


# Enter was pressed inside the editor: commit and close.
# 编辑器内按下回车：提交并关闭。
# ⚠️ MUST pass _gpRenameIdx: the default (-1) makes gpCommitRename bail out early,
# so the rename silently did NOTHING (the reported "display name doesn't change").
# ⚠️ 必须传 _gpRenameIdx：默认值 -1 会让 gpCommitRename 提前返回，重命名静默失效
#（即用户报告的「显示名称不改变」）。
func gpOnRenameSubmitted(gpText: String) -> void:
	gpCommitRename(gpText, _gpRenameIdx)
	gpEndRename(false)


# Commit (or drop) the pending rename and hide the editor.
# 提交（或丢弃）未决的重命名并隐藏编辑器。
func gpEndRename(gpCommit: bool) -> void:
	if _gpRenameEdit == null or not _gpRenameEdit.visible:
		return
	var gpIdx: int = _gpRenameIdx
	var gpText: String = _gpRenameEdit.text
	_gpRenameEdit.visible = false
	_gpRenameIdx = -1
	if gpCommit:
		gpCommitRename(gpText, gpIdx)


# Apply a non-empty, changed title to the tab, the sheet record and the GPSheet.
# 把非空且变化过的标题应用到标签、图纸记录与 GPSheet。
func gpCommitRename(gpText: String, gpIdx: int = -1) -> void:
	var gpNew: String = gpText.strip_edges()
	if gpIdx < 0 or gpIdx >= gpHost.gpTabs.size():
		return
	if gpNew == "" or gpNew == str(gpHost.gpTabs[gpIdx]["title"]):
		return
	gpHost.gpTabs[gpIdx]["title"] = gpNew
	var gpSheet: GPSheet = gpHost.gpTabs[gpIdx].get("sheet") as GPSheet
	if gpSheet != null:
		gpSheet.gpName = gpNew
	var gpSheetForTitle: GPSheet = gpHost.gpTabs[gpIdx].get("sheet") as GPSheet
	gpHost.gpTabBar.set_tab_title(gpIdx, gpTitleOf(gpSheetForTitle) if gpSheetForTitle != null else gpNew)
	# D22: every surface that mirrors the title follows the rename — pane pickers and the
	# popped-out window's title used to keep the stale name.
	# D22：镜像标题的每个表面都跟随重命名 —— 窗格选择器与摘出窗口标题此前会保留旧名。
	gpHost.gpPaneOps.gpFillPickers()
	gpHost.gpPaneOps.gpSyncPopoutTitle(gpIdx,
		gpTitleOf(gpSheetForTitle) if gpSheetForTitle != null else gpNew)
