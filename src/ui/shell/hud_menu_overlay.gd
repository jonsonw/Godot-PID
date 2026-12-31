class_name GPHudMenuOverlay
extends PopupPanel
# Copyright © 2026 Jonson Wang
# The HUD menu overlay (2026-12-29, W20 轨道2): when the classic menu bar is hidden,
# the ☰ corner button needs a browser for every action. ONE SOURCE OF ACTIONS is kept
# intact: this overlay flattens GPPIDMenuBar.GP_MENUS — the SAME table the menu bar
# renders and the command palette flattens — so a new menu item appears here
# automatically and the dead-menu gate keeps every id honest on the dispatch side.
# HUD 菜单层（2026-12-29，W20 轨道2）：经典菜单栏隐藏后，☰ 角标需要一个承载全部动作的
# 浏览面。动作**单一来源**不变：本层拍平 GPPIDMenuBar.GP_MENUS —— 菜单栏渲染的、命令
# 面板拍平的是**同一张表** —— 新菜单项自动出现于此，死菜单门禁继续在分发侧钉住每个 id。
#
# DESIGN RULES / 设计规则：
# - ONE DISPATCH FUNNEL: only emits gpActionPicked; the owner routes it into
#   gpMenuCoord.gpOnMenu, so an overlay-fired action takes the SAME path as a menu click.
#   分发单一漏斗：只发出 gpActionPicked；持有者把它送回 gpOnMenu —— 菜单层触发的动作
#   与菜单点击走**同一条**路径。
# - Enabled states mirror the menu bar: gpSetActionEnabled(action, enabled) addresses
#   THIS overlay's own popups (the coordinator refreshes undo/redo on the edit submenu's
#   about_to_popup, exactly like gpOnMenuOpening does for the classic bar).
#   启用状态镜像菜单栏：gpSetActionEnabled(action, enabled) 作用于本层**自己的**弹出菜单
#（协调者在「编辑」子菜单展开前刷新撤销/重做，与经典栏 gpOnMenuOpening 同一形态）。
#
# ADR-48: created hidden; shown via gpOpenAt(button) → popup(); closing on outside
# click is PopupPanel's own semantics.
# ADR-48：创建即隐藏；显示经 gpOpenAt(button) → popup()；点击外部关闭是 PopupPanel
# 自身的语义。
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# A command was picked (click); carries the action id (e.g. "file_save").
# 一个命令被选定（点击）；携带动作 id（如 "file_save"）。
signal gpActionPicked(gpAction: String)

# Raised just before the EDIT submenu opens, so the owner can refresh undo/redo enabled
# states against the live canvas (mirror of GPPIDMenuBar.gpMenuOpening).
# 「编辑」子菜单展开前发出，使持有者按实时画布刷新撤销/重做可用状态
#（GPPIDMenuBar.gpMenuOpening 的镜像）。
signal gpEditOpening

# Every top-level menu button, in GP_MENUS order. / GP_MENUS 顺序的顶级菜单按钮。
var _gpBtns: Array[Button] = []

# Every PopupMenu built by this overlay (top-level AND nested submenu).
# 本层构建的每个 PopupMenu（顶级**与**嵌套子菜单）。
var _gpPopups: Array[PopupMenu] = []

# Button per title key, so gpOpenAt can anchor the popup under the pressed button.
# 以标题键为键的按钮表，gpOpenAt 据此把弹出菜单锚到被按按钮下方。
var _gpPopupOf: Dictionary = {}


# Build the overlay once (idempotent-by-owner, same ruling as the command palette).
# 一次性构建（由持有者保证幂等，与命令面板同一裁定）。
func gpBuild() -> void:
	if not _gpBtns.is_empty():
		return
	var gpGrid: GridContainer = GridContainer.new()
	gpGrid.columns = 3
	gpGrid.add_theme_constant_override("h_separation", 6)
	gpGrid.add_theme_constant_override("v_separation", 6)
	add_child(gpGrid)
	for gpTitleKey: String in GPPIDMenuBar.GP_MENUS.keys():
		var gpBtn: Button = Button.new()
		gpBtn.text = I18n.gpTr(gpTitleKey)
		gpBtn.focus_mode = Control.FOCUS_NONE
		gpBtn.add_theme_font_size_override("font_size", 13)
		gpBtn.custom_minimum_size = Vector2(110.0, 30.0)
		var gpPopup: PopupMenu = _gpBuildMenuPopup(gpTitleKey, GPPIDMenuBar.GP_MENUS[gpTitleKey], self)
		gpBtn.pressed.connect(_gpOnMenuBtnPressed.bind(gpTitleKey, gpBtn))
		_gpPopupOf[gpTitleKey] = gpPopup
		_gpBtns.append(gpBtn)
		gpGrid.add_child(gpBtn)
	I18n.gpLocaleChanged.connect(_gpRefreshTexts)


# Open the overlay anchored under the ☰ button. Control.get_screen_position() is in
# WINDOW-relative global coords already? No — it is in SCREEN coords (it walks up the
# viewport chain), and a PopupPanel.position is also screen coords. The former
# get_viewport().get_screen_position() path crashed: the root viewport IS a Window and
# Window has no get_screen_position in this Godot build.
# 以 ☰ 按钮为锚在下方打开本层。直接用 Control.get_screen_position()（屏幕坐标，沿视口
# 链上溯）—— PopupPanel.position 也是屏幕坐标，两者同系。原先经
# get_viewport().get_screen_position() 的换算在根视口（= Window，无该方法）上崩溃。
func gpOpenAt(gpAnchor: Control) -> void:
	popup()
	position = Vector2i(gpAnchor.get_screen_position()
		+ Vector2(0.0, gpAnchor.size.y + 4.0))


# Set the enabled state of an action across THIS overlay's popups (mirror of the menu
# bar's same-named contract). / 在本层各弹出菜单中按动作 id 设置启用状态（镜像菜单栏同名契约）。
func gpSetActionEnabled(gpAction: String, gpEnabled: bool) -> void:
	for gpPopup: PopupMenu in _gpPopups:
		for gpIdx: int in range(gpPopup.item_count):
			if str(gpPopup.get_item_metadata(gpIdx)) == gpAction:
				gpPopup.set_item_disabled(gpIdx, not gpEnabled)


# Forward a top-level button press: open its popup at the button (keeps the popup on
# screen; the overlay itself stays open, click-outside closes both).
# 顶级按钮按下：在按钮处弹出其子菜单（弹出菜单不出屏；本层保持打开，点外部一起关闭）。
func _gpOnMenuBtnPressed(gpTitleKey: String, gpBtn: Button) -> void:
	if gpTitleKey == "menu.edit":
		gpEditOpening.emit()
	var gpPopup: PopupMenu = _gpPopupOf.get(gpTitleKey, null) as PopupMenu
	if gpPopup == null:
		return
	gpPopup.position = Vector2i(gpBtn.get_screen_position()
		+ Vector2(0.0, gpBtn.size.y + 2.0))
	gpPopup.popup()


# Recursively build one PopupMenu from a GP_MENUS value: [label, id] rows, null
# separators, and {title, items} nested submenus (only 文件/导入导出 uses that shape).
# 按 GP_MENUS 值递归构建一个 PopupMenu：[标签, id] 行、null 分隔线、{title, items}
# 嵌套子菜单（只有 文件/导入导出 用到该形态）。
func _gpBuildMenuPopup(gpTitleKey: String, gpItems: Array, gpParent: Node) -> PopupMenu:
	var gpPopup: PopupMenu = PopupMenu.new()
	# ⚠️ Godot node names forbid "." — the title keys ("menu.file") carry one, so the
	# popup names are the sanitized form everywhere (link + lookup stay consistent).
	# ⚠️ Godot 节点名禁止「.」—— 标题键（如 "menu.file"）带点，弹出菜单名一律取净化
	# 形式（挂链与查找两侧一致）。
	gpPopup.name = _gpPopupName(gpTitleKey)
	# A NESTED submenu must be a child of ITS PARENT PopupMenu — add_submenu_item
	# resolves the link by name among the parent's children (top-level popups hang
	# under the overlay itself, submenus under their parent popup).
	# 嵌套子菜单必须是**父 PopupMenu 的子节点** —— add_submenu_item 按名称在父的
	# 子节点中解析挂链（顶层弹出挂本层自身，子菜单挂其父弹出菜单）。
	gpParent.add_child(gpPopup)
	var gpIdx: int = 0
	for gpEntry in gpItems:
		if gpEntry == null:
			gpPopup.add_separator()
			gpIdx += 1
			continue
		if gpEntry is Dictionary:
			var gpSub: Dictionary = gpEntry as Dictionary
			var gpSubTitle: String = str(gpSub["title"])
			var gpSubItems: Array = gpSub["items"] as Array
			var gpSubPopup: PopupMenu = _gpBuildMenuPopup(gpSubTitle, gpSubItems, gpPopup)
			# add_submenu_item links by NAME — link with the sanitized popup name.
			# add_submenu_item 按**名称**关联 —— 用净化后的弹出菜单名挂链。
			gpPopup.add_submenu_item(I18n.gpTr(gpSubTitle), gpSubPopup.name)
			continue
		var gpRow: Array = gpEntry as Array
		gpPopup.add_item(I18n.gpTr(str(gpRow[0])), gpIdx)
		gpPopup.set_item_metadata(gpIdx, str(gpRow[1]))
		gpIdx += 1
	gpPopup.id_pressed.connect(_gpOnPopupId.bind(gpPopup))
	_gpPopups.append(gpPopup)
	return gpPopup


# Sanitized popup node name for a menu title key. / 菜单标题键对应的净化节点名。
func _gpPopupName(gpTitleKey: String) -> String:
	return gpTitleKey.replace(".", "_")


# A popup item was pressed: read its metadata (the action id), close the overlay, forward.
# 弹出菜单条目被点击：读取 metadata（动作 id），关闭本层并转发。
func _gpOnPopupId(gpIndex: int, gpPopup: PopupMenu) -> void:
	var gpAction: String = str(gpPopup.get_item_metadata(gpIndex))
	hide()
	gpActionPicked.emit(gpAction)


# Re-translate menu buttons and items on locale change.
# 语言切换后重翻译菜单按钮与条目。
func _gpRefreshTexts(_gpLocale: String) -> void:
	# Buttons were created in GP_MENUS order, so the parallel index is the title key.
	# 按钮按 GP_MENUS 顺序创建，平行索引即标题键。
	var gpIdx: int = 0
	for gpTitleKey: String in GPPIDMenuBar.GP_MENUS.keys():
		if gpIdx < _gpBtns.size():
			_gpBtns[gpIdx].text = I18n.gpTr(gpTitleKey)
		gpIdx += 1
	for gpPopup: PopupMenu in _gpPopups:
		for gpItem: int in range(gpPopup.item_count):
			var gpMeta: String = str(gpPopup.get_item_metadata(gpItem))
			if gpMeta == "":
				continue
			# The item label key is recoverable only via the metadata id? No — store the
			# label key as tooltip metadata would break ids. Keep the original row table
			# lookup instead: re-resolve the label from GP_MENUS by id.
			# 条目标签键无法从 metadata id 直接恢复 —— 改为按 id 从 GP_MENUS 反查标签键。
			var gpLabelKey: String = _gpLabelKeyFor(gpMeta)
			if gpLabelKey != "":
				gpPopup.set_item_text(gpItem, I18n.gpTr(gpLabelKey))


# Resolve an action id back to its label i18n key by re-walking GP_MENUS (one source of
# truth; the walk is tiny — a menu-bar's worth).
# 经重走 GP_MENUS 把动作 id 反查回标签 i18n 键（单一真相；表只有一张菜单栏的量）。
func _gpLabelKeyFor(gpAction: String) -> String:
	return _gpLabelKeyWalk(GPPIDMenuBar.GP_MENUS.values(), gpAction)


func _gpLabelKeyWalk(gpItems: Array, gpAction: String) -> String:
	for gpEntry in gpItems:
		if gpEntry == null:
			continue
		if gpEntry is Dictionary:
			var gpSub: Dictionary = gpEntry as Dictionary
			var gpHit: String = _gpLabelKeyWalk(gpSub["items"] as Array, gpAction)
			if gpHit != "":
				return gpHit
			continue
		var gpRow: Array = gpEntry as Array
		if str(gpRow[1]) == gpAction:
			return str(gpRow[0])
	return ""
