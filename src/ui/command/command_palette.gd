class_name GPCommandPalette
extends PopupPanel
# Copyright © 2026 Jonson Wang
#
# The command palette (W19): press Ctrl+K, type a fragment, Enter fires the action.
# 命令面板（W19）：按 Ctrl+K、输入片段、回车即执行动作。
#
# WHY THIS EXISTS / 为何存在：
# Every action already lives behind the menu bar, but a menu is a BROWSER — you must know which
# menu holds the item. The palette is a LAUNCHER: type any fragment of the (localized) name or
# the action id, pick, done. This is the operating-feel lever from the gamification appendix
# (§5.4 tier 2): "operation itself is the reward", aimed at CAD-style keyboard flow.
# 每个动作本就住在菜单栏里，但菜单是「浏览」面 —— 你必须知道它在哪个菜单下。面板是「发射」面：
# 输入（本地化）名称或动作 id 的任意片段、选定、完成。这是游戏化附录（§5.4 第二档）的操作手感
# 杠杆：「操作即奖励」，瞄准 CAD 式键盘流。
#
# DESIGN RULES / 设计规则：
# - ONE SOURCE OF ACTIONS: GPPIDMenuBar.GP_MENUS is flattened here. A new menu item becomes
#   searchable automatically — there is no parallel list to drift, and the dead-menu gate
#   (gp_test_menu_consistency) keeps every flattened id honest on the dispatch side too.
#   动作单一来源：在此把 GPPIDMenuBar.GP_MENUS 拍平。新菜单项自动可搜 —— 不存在会漂移的平行清单，
#   且死菜单门禁（gp_test_menu_consistency）同时保证每个被拍平的 id 在分发侧也诚实。
# - ONE DISPATCH FUNNEL: the palette only emits gpActionPicked; the owner (menu coordinator)
#   routes it into gpOnMenu, so a palette-fired action takes the SAME path as a menu click.
#   分发单一漏斗：面板只发出 gpActionPicked；持有者（菜单协调者）把它送回 gpOnMenu，
#   面板触发的动作与菜单点击走**同一条**路径。
# - PURE MATCHING: scoring / filtering are static functions, pinned headless without a popup.
#   匹配全是纯静态函数：headless 即可钉住，无需弹窗。
#
# ADR-48 discipline / ADR-48 纪律：created hidden, shown only via gpOpen()
# (-> GPWindowFit.gpPopupContentFitted), content root FULL_RECT, and the owner connects
# close_requested IMMEDIATELY after creation (X-key rule).
# ADR-48 纪律：创建即隐藏、显示只走 gpOpen()（-> GPWindowFit.gpPopupContentFitted）、
# 内容根 FULL_RECT，且持有者在创建后**立即**连接 close_requested（X 键铁律）。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# A command was picked (Enter / click); carries the action id (e.g. "file_save").
# 一个命令被选定（回车 / 点击）；携带动作 id（如 "file_save"）。
signal gpActionPicked(gpAction: String)

# Rows shown before the list needs its own scrollbar. Twelve covers one screen of scanning;
# beyond that, typing one more character is cheaper than scrolling.
# 列表出现滚动条之前显示的行数。十二行覆盖一屏的扫读；再多时，多打一个字符比滚动更便宜。
const GP_MAX_ROWS: int = 12

# Flattened action registry: [{ "id": String, "label_key": String }, ...] in menu order.
# 拍平后的动作注册表：[{ "id": String, "label_key": String }, ...]，按菜单顺序。
var _gpActions: Array[Dictionary] = []

# Current filtered hits (same shape as _gpActions, score-ordered). The list selection indexes
# into THIS array, so row order and dispatch order can never diverge.
# 当前过滤命中（形状同 _gpActions，按得分排序）。列表选中项索引指向**本数组**，
# 故行序与分发序永不分离。
var _gpHits: Array[Dictionary] = []

# Selected row index into _gpHits. / 指向 _gpHits 的选中行索引。
var _gpSel: int = 0

var _gpSearch: LineEdit = null
var _gpList: ItemList = null


# Build the widgets once. Call before gpOpen(); safe to call again (idempotent-by-owner).
# 构建控件一次。在 gpOpen() 之前调用；由持有者保证幂等。
func gpBuild() -> void:
	var gpBox: VBoxContainer = VBoxContainer.new()
	gpBox.add_theme_constant_override("separation", 6)
	var gpTitle: Label = Label.new()
	gpTitle.text = I18n.gpTr("cmd.title")
	gpTitle.add_theme_font_size_override("font_size", 14)
	gpBox.add_child(gpTitle)
	_gpSearch = LineEdit.new()
	_gpSearch.placeholder_text = I18n.gpTr("cmd.search")
	_gpSearch.clear_button_enabled = true
	# Filter on every keystroke: the action set is one menu-bar's worth, debounce only adds
	# latency (same ruling as the symbol backpack).
	# 每次按键都过滤：动作集就是一份菜单栏的量，防抖只会增加延迟（与图元背包同一裁定）。
	_gpSearch.text_changed.connect(func(_gpT: String) -> void: gpRefresh())
	# The search box keeps focus for the whole session, so it is also the keyboard surface:
	# ↑/↓ move the selection, Enter fires it, Esc closes. The gui_input signal runs BEFORE
	# LineEdit's own handling, so claiming the event here keeps the caret still.
	# 搜索框全程持有焦点，因此它也是键盘操作面：↑/↓ 移动选中、回车执行、Esc 关闭。
	# gui_input 信号先于 LineEdit 自身处理，故在此认领事件即可让光标保持不动。
	_gpSearch.gui_input.connect(_gpOnSearchInput)
	gpBox.add_child(_gpSearch)
	_gpList = ItemList.new()
	_gpList.custom_minimum_size = Vector2(380.0, 300.0)
	# Full-rect content root (ADR-48): the list eats the remaining space.
	# 内容根 FULL_RECT（ADR-48）：列表吃掉剩余空间。
	_gpList.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_gpList.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gpList.allow_reselect = true
	_gpList.item_clicked.connect(_gpOnRowClicked)
	_gpList.item_activated.connect(_gpOnRowActivated)
	gpBox.add_child(_gpList)
	var gpHint: Label = Label.new()
	gpHint.text = I18n.gpTr("cmd.hint")
	gpHint.modulate = Color(0.6, 0.6, 0.65)
	gpBox.add_child(gpHint)
	add_child(gpBox)


# Set the action pool (flattened). / 设置动作池（已拍平）。
func gpSetActions(gpActions: Array[Dictionary]) -> void:
	_gpActions = gpActions.duplicate(true)


# Show the palette with a fresh list and the caret in the search box.
# 以全新列表显示面板，并把光标放回搜索框。
func gpOpen() -> void:
	if _gpSearch == null:
		return
	_gpSearch.text = ""
	gpRefresh()
	# ADR-37: content-adaptive and resizable.
	# ADR-37：按内容自适应且可拖动。
	var gpHost: Window = null
	if get_parent() != null:
		gpHost = get_parent().get_window()
	GPWindowFit.gpPopupContentFitted(self, gpHost, Vector2i(420, 340), Vector2i(860, 760))
	# Focus AFTER the popup is visible: a LineEdit that grabbed focus while hidden keeps it
	# only intermittently on some platforms (same ruling as the backpack).
	# **弹出后**再取焦点：隐藏时抓焦点的 LineEdit 在某些平台上只能间歇保持（与背包同一裁定）。
	_gpSearch.grab_focus()
	_gpSearch.select_all()


# Rebuild the result rows from the current query. Selection resets to the first hit.
# 依据当前查询重建结果行。选中项复位到第一条命中。
func gpRefresh() -> void:
	if _gpList == null:
		return
	_gpList.clear()
	var gpQuery: String = _gpSearch.text if _gpSearch != null else ""
	_gpHits = gpFilter(_gpActions, gpQuery)
	_gpSel = 0
	if _gpHits.is_empty():
		# One disabled row instead of an empty list: "nothing found" must be VISIBLE.
		# 用一行置灰条目替代空列表：「没有匹配」必须**看得见**。
		_gpList.add_item(I18n.gpTr("cmd.empty"))
		_gpList.set_item_disabled(0, true)
		return
	for gpI in range(mini(_gpHits.size(), GP_MAX_ROWS)):
		var gpHit: Dictionary = _gpHits[gpI]
		var gpLabel: String = I18n.gpTr(str(gpHit.get("label_key", "")))
		_gpList.add_item(gpLabel)
		# The action id is the machine truth; keep it one tooltip away, never on the row
		# itself — the row shows what the USER knows (the localized menu label).
		# 动作 id 是机器真值；放在一步悬停可达的 tooltip 里，绝不占行 —— 行里显示的是
		# **用户认识**的（本地化菜单标签）。
		_gpList.set_item_tooltip(gpI, str(gpHit.get("id", "")))
	_gpList.select(0)


# ---------------------------------------------------------------------------
# Static pure matching (pinned headless) / 静态纯匹配（headless 钉住）
# ---------------------------------------------------------------------------

# Flatten GP_MENUS-shaped data into the action registry. Recurses into submenu dictionaries,
# skips separators. Menu order is preserved — it is the natural scan order when no query.
# 把 GP_MENUS 形状的数据拍平成动作注册表。递归进入子菜单字典，跳过分隔线。
# 保持菜单顺序 —— 无查询时它就是自然的扫读顺序。
static func gpFlattenMenus(gpMenus: Dictionary) -> Array[Dictionary]:
	var gpOut: Array[Dictionary] = []
	for gpTitleKey in gpMenus.keys():
		_gpFlattenItems(gpMenus[gpTitleKey] as Array, gpOut)
	return gpOut


static func _gpFlattenItems(gpItems: Array, gpOut: Array[Dictionary]) -> void:
	for gpEntry in gpItems:
		if gpEntry == null:
			continue
		if gpEntry is Dictionary:
			# Submenu entry: its items carry the real actions; the title itself is not one.
			# 子菜单条目：真正的动作在 items 里；标题本身不是动作。
			var gpSpec: Dictionary = gpEntry as Dictionary
			_gpFlattenItems(gpSpec.get("items", []) as Array, gpOut)
			continue
		var gpPair: Array = gpEntry as Array
		if gpPair.size() < 2:
			continue
		gpOut.append({"id": str(gpPair[1]), "label_key": str(gpPair[0])})


# Score ONE text against ONE query (both compared case-insensitive; the query is trimmed
# here so callers need not bother).
# 对一段文本与一个查询打分（双方大小写不敏感；查询在此去边，调用方无需处理）。
#   >= 100 : query is a PREFIX of the text —— the strongest intent.
#   >= 60  : query occurs CONTIGUOUSLY inside the text.
#   >=  1  : query chars appear as a SUBSEQUENCE (fuzzy): score falls with spread.
#   ==  0  : neutral, used for an empty query (keep input order).
#   == -1  : no match.
static func gpScore(gpText: String, gpQuery: String) -> int:
	# Internal whitespace is dropped from BOTH sides before comparing: "保 存" must find
	# "保存", and "save as" must find "file_save_as" — the underscore is a machine
	# convention the user should not have to know. An all-space query degrades to neutral.
	# 比较前**双侧**剔除空白：「保 存」要能找到「保存」，"save as" 要能找到
	# "file_save_as" —— 下划线是机器约定，不该让用户迁就。纯空白查询退化为中性。
	var gpQ: String = gpQuery.to_lower().replace(" ", "")
	if gpQ == "":
		return 0
	var gpT: String = gpText.to_lower().replace(" ", "")
	if gpT.begins_with(gpQ):
		return 100 + (100 - mini(gpT.length(), 100))
	var gpIdx: int = gpT.find(gpQ)
	if gpIdx >= 0:
		return 80 - mini(gpIdx, 40)
	# Subsequence pass: every query char must appear in order; earlier hits score higher.
	# 子序列通道：查询的每个字符必须按序出现；命中越靠前得分越高。
	var gpCursor: int = 0
	var gpSpread: int = 0
	var gpPrev: int = -1
	for gpI in range(gpQ.length()):
		var gpFound: int = gpT.find(gpQ[gpI], gpCursor)
		if gpFound < 0:
			return -1
		if gpPrev >= 0:
			gpSpread += gpFound - gpPrev - 1
		gpPrev = gpFound
		gpCursor = gpFound + 1
	return maxi(60 - gpSpread, 1)


# Filter + rank the registry against the query. A hit's score is the better of matching the
# localized label and the action id. Ties keep menu order (stable by original index).
# 按查询过滤并排序注册表。命中的得分取「本地化标签」与「动作 id」中更优者。
# 同分保持菜单顺序（按原始索引稳定排序）。
static func gpFilter(gpActions: Array[Dictionary], gpQuery: String) -> Array[Dictionary]:
	var gpQ: String = gpQuery.strip_edges().to_lower()
	var gpScored: Array[Dictionary] = []
	for gpI in range(gpActions.size()):
		var gpAction: Dictionary = gpActions[gpI]
		var gpBest: int = 0
		if gpQ != "":
			var gpLabel: String = I18n.gpTr(str(gpAction.get("label_key", "")))
			var gpById: int = gpScore(str(gpAction.get("id", "")), gpQ)
			var gpByText: int = gpScore(gpLabel, gpQ)
			gpBest = maxi(gpById, gpByText)
			if gpBest < 0:
				continue
		else:
			gpBest = 0
		gpScored.append({
			"id": gpAction.get("id", ""),
			"label_key": gpAction.get("label_key", ""),
			"score": gpBest,
			"idx": gpI,
		})
	# Empty query: every action stays in menu order without touching the sort.
	# 空查询：所有动作按菜单顺序原样返回，不进排序。
	if gpQ == "":
		return gpScored
	gpScored.sort_custom(func(gpA: Dictionary, gpB: Dictionary) -> bool:
		if int(gpA.get("score", 0)) != int(gpB.get("score", 0)):
			return int(gpA.get("score", 0)) > int(gpB.get("score", 0))
		return int(gpA.get("idx", 0)) < int(gpB.get("idx", 0)))
	return gpScored


# ---------------------------------------------------------------------------
# Keyboard surface (search box owns focus) / 键盘操作面（焦点在搜索框）
# ---------------------------------------------------------------------------

func _gpOnSearchInput(gpEvent: InputEvent) -> void:
	if not (gpEvent is InputEventKey):
		return
	var gpKey: InputEventKey = gpEvent as InputEventKey
	if not gpKey.pressed or gpKey.echo:
		return
	match gpKey.keycode:
		KEY_UP:
			_gpMoveSel(-1)
			get_viewport().set_input_as_handled()
		KEY_DOWN:
			_gpMoveSel(1)
			get_viewport().set_input_as_handled()
		KEY_ENTER, KEY_KP_ENTER:
			_gpChooseSelected()
			get_viewport().set_input_as_handled()
		KEY_ESCAPE:
			hide()
			get_viewport().set_input_as_handled()


func _gpMoveSel(gpDelta: int) -> void:
	if _gpHits.is_empty() or _gpList == null:
		return
	_gpSel = clampi(_gpSel + gpDelta, 0, mini(_gpHits.size(), GP_MAX_ROWS) - 1)
	_gpList.select(_gpSel)
	_gpList.ensure_current_is_visible()


# Godot 4.7 ItemList.item_clicked carries THREE args (index, position, mouse button) —
# arity mismatch here would only ever show up at runtime as an emit_signalp error,
# invisible to headless gates.
# Godot 4.7 的 ItemList.item_clicked 携带 **三参**（索引、位置、鼠标键）—— 参数个数不匹配
# 只会在运行时以 emit_signalp 错误的形式暴露，headless 门禁不可见。
func _gpOnRowClicked(gpIndex: int, _gpAt: Vector2, _gpBtn: int) -> void:
	_gpChooseRowAt(gpIndex)


func _gpOnRowActivated(gpIndex: int) -> void:
	_gpChooseRowAt(gpIndex)


func _gpChooseRowAt(gpIndex: int) -> void:
	if gpIndex < 0 or gpIndex >= _gpHits.size():
		return
	_gpSel = gpIndex
	_gpChooseSelected()


func _gpChooseSelected() -> void:
	if _gpHits.is_empty() or _gpSel < 0 or _gpSel >= _gpHits.size():
		return
	var gpAction: String = str(_gpHits[_gpSel].get("id", ""))
	# Hide FIRST, dispatch SECOND: a palette-fired action may open another dialog, and the
	# popup must already be gone (ADR-48 single-exclusive-window rule).
	# **先隐藏再分发**：面板触发的动作可能再开另一个对话框，弹窗必须已经让位
	#（ADR-48 单一 exclusive 子窗口规则）。
	hide()
	gpActionPicked.emit(gpAction)
