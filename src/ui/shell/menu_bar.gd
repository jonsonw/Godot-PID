class_name GPPIDMenuBar
extends HBoxContainer

# Top CAD-style menu bar. The fixed structure is built here; every action emits
# gpActionTriggered(id) so the main window wires the real logic without coupling
# this widget. Labels are resolved through I18n and rebuilt when the locale changes.
# 顶部 CAD 风格菜单栏。固定结构在此构建；每个动作 emit gpActionTriggered(id)，
# 由主窗口接入真实逻辑。标签走 I18n，切换语言时自动重建。
# Coding rule: every variable must declare its type explicitly.
# 编码规范：所有变量均显式声明类型。

# Emitted when a menu action fires, carrying the action id (e.g. "file_save").
# 菜单动作触发时发出，携带动作 id（如 "file_save"）。
signal gpActionTriggered(gpId: String)

# Raised just before a popup opens, so the host can enable/disable items against live
# state (e.g. 撤销 is only enabled when the undo stack is non-empty). This keeps the bar
# ignorant of the canvas: it reports "a menu is opening", the host decides what is valid.
# 弹出菜单展开前发出，便于宿主依据实时状态启用 / 禁用菜单项（例如撤销栈非空才启用「撤销」）。
# 这样菜单栏无需认识画布：它只报告「某菜单要展开了」，由宿主判断什么可用。
signal gpMenuOpening(gpTitleKey: String)

# Every PopupMenu built by this bar, top-level AND submenu, so enabled state can be set
# by action id without knowing where the action lives.
# 本菜单栏构建的每个 PopupMenu（顶级**与**子菜单），便于按动作 id 设置启用状态，
# 而无需知道该动作位于何处。
var _gpPopups: Array[PopupMenu] = []

# Menu definitions: i18n title key -> array of [label_i18n_key, actionId].
# Use null entry for a separator.
# 菜单定义：i18n 标题键 -> [[标签 i18n 键, 动作 id], ...]。null 表示分隔线。
const GP_MENUS: Dictionary = {
	# A Dictionary entry means "submenu": {title: <i18n key>, items: [...]}. Import/export
	# are deliberately NOT flattened into the file menu: they produce files for OTHER
	# people, which is a different mental act from saving your own work.
	# Dictionary 条目表示「子菜单」：{title: <i18n 键>, items: [...]}。
	# 导入 / 导出刻意不摊平进文件菜单：它们产出给**别人**的文件，
	# 与保存自己的工作是不同的心智动作。
	"menu.file": [
		["menu.file_new", "file_new"],
		["menu.file_open", "file_open"],
		null,
		["menu.file_save", "file_save"],
		["menu.file_save_as", "file_save_as"],
		null,
		["menu.file_import", "file_import"],
		["menu.import_dexpi", "import_dexpi"],
		["menu.import_lists_xlsx", "import_lists_xlsx"],
		{"title": "menu.export", "items": [
			["menu.export_lists_xlsx", "export_lists_xlsx"],
			["menu.project_export_list", "project_export_list"],
			null,
			["menu.export_project", "export_project"],
			["menu.export_library", "export_library"],
			["menu.export_config", "export_config"],
			["menu.export_dexpi", "export_dexpi"],
			null,
			["menu.export_pdf", "export_pdf"],
			["menu.export_dxf", "export_dxf"],
		]},
		null,
		["menu.file_print", "file_print"],
		null,
		["menu.file_quit", "file_quit"],
	],
	"menu.edit": [
		["menu.edit_undo", "edit_undo"],
		["menu.edit_redo", "edit_redo"],
		null,
		["menu.edit_delete", "edit_delete"],
		["menu.edit_clear", "edit_clear"],
	],
	"menu.view": [
		["menu.view_fit", "view_fit"],
		["menu.view_zoom_in", "view_zoom_in"],
		["menu.view_zoom_out", "view_zoom_out"],
		["menu.view_grid", "view_grid"],
		# W19: the navigation minimap. Persisted like the grid; the canvas minimap overlay
		# adopts the value through the same canvas-style broadcast.
		# W19：导航小地图。与网格一样持久化；画布小地图浮层经同一条画布样式广播采纳该值。
		["menu.view_minimap", "view_minimap"],
		null,
		# D22: the multi-view layouts finally have a menu entry (and discoverability for
		# the Ctrl+1..4 shortcuts).
		# D22：多视图布局终于有了菜单入口（也让 Ctrl+1..4 快捷键可被发现）。
		["menu.view_layout1", "view_layout_single"],
		["menu.view_layout2", "view_layout_side"],
		["menu.view_layout3", "view_layout_big2"],
		["menu.view_layout4", "view_layout_grid"],
		# D22: pop-out / return — the always-available entry (single view hides the pane
		# header; the button greys out while a window is open).
		# D22：摘出 / 归位 —— 永远可用的入口（单视图隐藏窗格头部；窗口开着时按钮置灰）。
		["menu.view_popout", "view_popout"],
		["menu.view_popback", "view_popback"],
	],
	"menu.project": [
		# 项目设置 IS the W11 numbering/project-standard dialog (user ruling 2026-11-09:
		# the entry must be discoverable under the Godot-style name); the action id keeps
		# its historical name so the coordinator wiring and its tests stay untouched.
		# 「项目设置」就是 W11 的编号 / 项目标准对话框（用户拍板 2026-11-09：入口必须以
		# Godot 式名称可发现）；动作 id 保留历史名，协调者接线与其测试零改动。
		["menu.project_settings", "project_tag_rules"],
		# W13 T5: sheet manager — list CRUD + preview + major equipment on the right.
		# W13 T5：图纸管理 —— 列表增删改查 + 右侧预览 + 主要设备。
		["menu.sheet_manager", "project_sheet_manager"],
		# W13 T4: real deletion — the cascade confirmation lives in GPSheetLifecycle.
		# W13 T4：真删除 —— 级联确认住在 GPSheetLifecycle。
		["menu.sheet_delete", "project_sheet_delete"],
		null,
		["menu.project_exit", "project_exit"],
		null,
		# W15 B5: archive encryption (set / change / unlock — one entry, three modes).
		# W15 B5：存档加密（设置 / 更改 / 解锁 —— 一个入口，三种模式）。
		["menu.encrypt_archive", "encrypt_archive"],
		# W16 B5: the PLAINTEXT backup (confirm + save picker inside, manager-only).
		# W16 B5：**明文**备份（内部含确认与保存路径选择，仅管理者）。
		["menu.encrypt_backup", "encrypt_backup"],
	],
	# W15 B4 (ADR-49): the review surface — inbox, issue gate (also the signoff surface),
	# chain config (manager-only) and the Excel record export.
	# W15 B4（ADR-49）：校审面 —— 意见收件箱、出图预检（兼签出界面）、链设置（仅管理者）
	# 与 Excel 记录单导出。
	"menu.review": [
		["menu.review_inbox", "review_inbox"],
		["menu.review_marks", "review_marks"],
		["menu.review_marks_layer", "review_marks_layer"],
		["menu.review_export_marks", "review_export_marks"],
		["menu.review_gate", "review_gate"],
		["menu.review_chain", "review_chain"],
		["menu.review_record", "review_record"],
	],
	"menu.insert": [
		# ADR-55 1D: the symbol-authoring entries (新建图元 / 导入图元) moved to the SYMBOL
		# ATELIER — the drawing menu keeps only what the DRAWING consumes (frames).
		# ADR-55 1D：图元创建入口（新建图元 / 导入图元）已迁至**图元工坊** —— 绘图菜单只留
		# 绘图本身消费的东西（图框）。
		["menu.insert_frame", "insert_frame"],
		["menu.insert_frame_style", "insert_frame_style"],
	],
	"menu.format": [
		["menu.format_bg", "format_bg"],
	],
	# The AI unit-operation entry is deliberately ABSENT until stage C exists: shipping a menu item
	# that can only say "not available yet" is the very "the UI is lying" pattern A10 removes.
	# AI 单元操作条目在阶段 C 落地前**刻意缺席**：发布一个只会说「暂不可用」的菜单项，
	# 正是 A10 要清除的「界面撒谎」模式。
	"menu.tools": [
		# W19: the command palette (Ctrl+K). It flattens GP_MENUS itself, so it is the
		# searchable twin of this very table — the entry exists for DISCOVERABILITY (a
		# shortcut the user cannot see is a shortcut the user will not find).
		# W19：命令面板（Ctrl+K）。它自行拍平 GP_MENUS，等于这张表的**可搜索孪生体** ——
		# 菜单项存在的意义是**可发现性**（用户看不见的快捷键，等于找不到的快捷键）。
		["menu.tool_palette", "tool_command_palette"],
		["menu.tool_drc", "tool_drc"],
		["menu.tool_settings", "tool_settings"],
	],
	"menu.help": [
		# Stage 1 MVP tutorial (design §3, D3 re-entrant): sits ABOVE the codex as the
		# first-run path's re-entry. / 阶段1 MVP 教程（方案 §3，D3 可重入）：作为首跑路径的
		# 重入口，置于图鉴之上。
		["menu.help_tutorial", "help_tutorial"],
		# ADR-54 batch B: the knowledge codex — works with NO drawing open (independent
		# meta-surface); sits above About as a real feature entry.
		# ADR-54 批次 B：知识图鉴 —— 无打开图纸也完整可用（独立元界面）；作为真正的功能入口
		# 置于「关于」之上。
		["menu.help_codex", "help_codex"],
		["menu.help_about", "help_about"],
	],
}

# Action id -> keyboard accelerator: [keycode, with_shift].
# 动作 id -> 键盘加速键：[键码, 是否带 Shift]。
# Saving is the ONE action a drawing tool must never make the user hunt for in a menu, so it
# gets the conventional binding on every platform: Ctrl+S (Win/Linux) / Cmd+S (macOS), with
# the Shift variant for "save as".
# 保存是绘图工具里唯一绝不能让用户在菜单里翻找的动作，故在所有平台上都采用约定俗成的
# 绑定：Ctrl+S（Win/Linux）/ Cmd+S（macOS），带 Shift 的变体为「另存为」。
# See 持久化实现方案 §5.0 / ADR-7 (explicit save first).
# 见 ADR-7（显式保存优先）。
const GP_SHORTCUTS: Dictionary = {
	"file_save": [KEY_S, false],
	"file_save_as": [KEY_S, true],
	"file_open": [KEY_O, false],
	# W19: the palette launcher. A GLOBAL shortcut like Ctrl+S (not an unhandled-key probe)
	# so it fires even while a property field has focus — the moment a user most wants it.
	# W19：面板发射键。与 Ctrl+S 同为**全局**快捷方式（而非未处理按键探测），
	# 故属性输入框持有焦点时也能触发 —— 那正是用户最需要它的时刻。
	"tool_command_palette": [KEY_K, false],
}

# Build the menu bar and connect locale refresh.
# 构建菜单栏并连接语言刷新。
func _ready() -> void:
	mouse_filter = MOUSE_FILTER_STOP
	# 左内边距 + 菜单间距，提升留白精致度（spacer 非 MenuButton，_gpRebuild() 不清除）。
	add_theme_constant_override("separation", 6)
	var gpInset: Control = Control.new()
	gpInset.custom_minimum_size = Vector2(6.0, 0.0)
	gpInset.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(gpInset)
	_gpRebuild()
	I18n.gpLocaleChanged.connect(_gpRebuild)
	queue_redraw()


# Rebuild all menu buttons (used on startup and on locale change).
# 重建所有菜单按钮（启动和语言变化时使用）。
func _gpRebuild(gpLocale: String = "") -> void:
	# Remove old menu buttons.
	# 移除旧菜单按钮。
	for gpC in get_children():
		if gpC is MenuButton:
			remove_child(gpC)
			gpC.queue_free()
	# Rebuilding drops every popup, so the registry must be dropped with them (a stale
	# PopupMenu would be a freed object).
	# 重建会丢弃所有弹出菜单，故注册表必须一并丢弃（残留的 PopupMenu 已是已释放对象）。
	_gpPopups.clear()
	for gpTitleKey in GP_MENUS.keys():
		_gpAddMenu(gpTitleKey, GP_MENUS[gpTitleKey])


# Add one top-level menu with its popup items.
# 添加一个顶级菜单及其弹出项。
func _gpAddMenu(gpTitleKey: String, gpItems: Array) -> void:
	var gpBtn: MenuButton = MenuButton.new()
	gpBtn.text = I18n.gpTr(gpTitleKey)
	# AutoCAD 2026 menu look: flat text buttons on the chrome; a slightly lighter
	# rounded plate appears on hover; text is light grey (white on hover).
	# AutoCAD 2026 菜单观感：chrome 上的扁平文字按钮；悬停显出略亮的圆角色板；
	# 文字浅灰（悬停转白）。
	gpBtn.flat = true
	gpBtn.focus_mode = Control.FOCUS_NONE
	var gpNorm: StyleBoxFlat = StyleBoxFlat.new()
	gpNorm.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	gpNorm.content_margin_left = 8.0
	gpNorm.content_margin_right = 8.0
	gpNorm.content_margin_top = 3.0
	gpNorm.content_margin_bottom = 3.0
	var gpHov: StyleBoxFlat = gpNorm.duplicate() as StyleBoxFlat
	gpHov.bg_color = GPChromeStyle.GP_SPLIT_HI
	gpHov.set_corner_radius_all(3)
	gpBtn.add_theme_stylebox_override("normal", gpNorm)
	gpBtn.add_theme_stylebox_override("hover", gpHov)
	gpBtn.add_theme_stylebox_override("pressed", gpHov)
	gpBtn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	gpBtn.add_theme_color_override("font_color", Color(0.875, 0.894, 0.922))
	gpBtn.add_theme_color_override("font_hover_color", Color(0.96, 0.97, 0.98))
	gpBtn.add_theme_color_override("font_pressed_color", Color(0.96, 0.97, 0.98))
	var gpPopup: PopupMenu = gpBtn.get_popup()
	_gpFillPopup(gpPopup, gpItems)
	# Announce the opening so the host can refresh enabled states first.
	# 宣告展开，使宿主先刷新启用状态。
	gpPopup.about_to_popup.connect(_gpOnOpening.bind(gpTitleKey))
	add_child(gpBtn)
	# ADR-54 batch C: the help menu carries the codex red-dot badge (unseen unlocked cards).
	# ADR-54 批次 C：帮助菜单承载图鉴红点徽标（未读的已解锁卡）。
	if gpTitleKey == "menu.help":
		_gpHelpBtn = gpBtn
		gpRefreshCodexBadge()


# The help MenuButton (set once in _gpAddMenu). / 帮助菜单按钮（_gpAddMenu 里一次性登记）。
var _gpHelpBtn: MenuButton = null


# Red-dot badge driver: a small red dot icon while unseen unlocked cards exist; removed when
# drained (opening the codex clears the unseen set).
# 红点徽标驱动：存在未读已解锁卡时挂小红点图标；清空后移除（打开图鉴即清空未读集合）。
func gpRefreshCodexBadge() -> void:
	if _gpHelpBtn == null:
		return
	if Settings.gpCodexUnseen.is_empty():
		_gpHelpBtn.icon = null
		return
	var gpImg: Image = Image.create(8, 8, false, Image.FORMAT_RGBA8)
	gpImg.fill(Color(0.90, 0.28, 0.28))
	var gpTex: ImageTexture = ImageTexture.create_from_image(gpImg)
	_gpHelpBtn.icon = gpTex


# Fill one popup from gpItems, recursing into submenu entries and registering every popup
# (including nested ones) so action-based enabling keeps working.
# 用 gpItems 填充一个弹出菜单，递归进入子菜单条目，并登记每个弹出菜单
# （含嵌套的），使基于动作的启用控制继续有效。
func _gpFillPopup(gpPopup: PopupMenu, gpItems: Array) -> void:
	var gpIdx: int = 0
	for gpEntry in gpItems:
		if gpEntry == null:
			gpPopup.add_separator()
			gpIdx += 1
			continue
 # A Dictionary entry opens a submenu. Godot requires the submenu to be a CHILD of
 # the parent popup and referenced by its node name.
 # Dictionary 条目展开一个子菜单。Godot 要求子菜单是父弹出菜单的**子节点**，
 # 并以节点名引用。
		if gpEntry is Dictionary:
			var gpSpec: Dictionary = gpEntry as Dictionary
			var gpSub: PopupMenu = PopupMenu.new()
			gpSub.name = I18n.gpTr(str(gpSpec.get("title", "")))
			_gpFillPopup(gpSub, gpSpec.get("items", []) as Array)
			gpPopup.add_child(gpSub)
			gpPopup.add_submenu_item(gpSub.name, gpSub.name)
			gpIdx += 1
			continue
		var gpEntryArr: Array = gpEntry as Array
		var gpLabelKey: String = gpEntryArr[0]
		var gpAction: String = gpEntryArr[1]
		gpPopup.add_item(I18n.gpTr(gpLabelKey), gpIdx)
		gpPopup.set_item_metadata(gpIdx, gpAction)
 # Accelerator: registered as a GLOBAL shortcut so it fires even while the popup is
 # closed, and so Godot renders it at the right edge of the menu item — a shortcut the
 # user cannot see is a shortcut the user will not find.
 # 加速键：注册为**全局**快捷方式，使弹出菜单关闭时也能触发，并让 Godot 把它渲染在
 # 菜单项右端 —— 用户看不见的快捷键，等于用户找不到的快捷键。
 # _unhandled_input was deliberately NOT used: an input field (the inspector's property
 # form) consumes key events first, so Ctrl+S typed while editing a property would be
 # swallowed — exactly the moment a user is most likely to save.
 # 刻意未用 _unhandled_input：输入框（属性面板表单）会先消费按键事件，
 # 故编辑属性时按下的 Ctrl+S 会被吞掉 —— 而那恰恰是用户最可能想保存的时刻。
		if GP_SHORTCUTS.has(gpAction):
			var gpShortcutSpec: Array = GP_SHORTCUTS[gpAction]
			gpPopup.set_item_shortcut(gpIdx,
				_gpMakeShortcut(int(gpShortcutSpec[0]), bool(gpShortcutSpec[1])), true)
		gpIdx += 1
	gpPopup.id_pressed.connect(_gpOnPressed.bind(gpPopup))
	_gpPopups.append(gpPopup)


# Forward a popup item press to the action signal.
# 将弹出项点击转发为动作信号。
func _gpOnPressed(gpIndex: int, gpPopup: PopupMenu) -> void:
	var gpAction: String = gpPopup.get_item_metadata(gpIndex)
	gpActionTriggered.emit(gpAction)


# Forward a popup opening to the host.
# 把菜单展开转发给宿主。
func _gpOnOpening(gpTitleKey: String) -> void:
	gpMenuOpening.emit(gpTitleKey)


# Enable or disable every item carrying the given action id. Items default to enabled,
# so the host only has to speak about the ones that can become unavailable.
# 启用或禁用所有携带指定动作 id 的菜单项。菜单项默认可用，故宿主只需关心那些会变为
# 不可用的项。
func gpSetActionEnabled(gpAction: String, gpEnabled: bool) -> void:
	for gpPopup in _gpPopups:
		if not is_instance_valid(gpPopup):
			continue
		for gpI in range(gpPopup.item_count):
 # Separators carry null metadata and never match an action id.
 # 分隔线的 metadata 为 null，永不匹配动作 id。
			if gpPopup.get_item_metadata(gpI) != gpAction:
				continue
			gpPopup.set_item_disabled(gpI, not gpEnabled)


# Build a platform-correct accelerator for one action.
# 为一个动作构造符合平台习惯的加速键。
# macOS uses Cmd as the primary modifier; Windows/Linux use Ctrl. Both are registered on macOS
# so a switcher's muscle memory still works, with Cmd first so the menu label renders as ⌘S.
# macOS 以 Cmd 为主修饰键；Windows/Linux 用 Ctrl。macOS 上两者都注册，
# 使跨平台用户的肌肉记忆仍然有效，且 Cmd 在前以便菜单标签渲染为 ⌘S。
static func _gpMakeShortcut(gpKeycode: int, gpShift: bool) -> Shortcut:
	var gpSc: Shortcut = Shortcut.new()
	var gpEvents: Array[InputEvent] = []
	if OS.get_name() == "macOS":
		gpEvents.append(_gpKeyEvent(gpKeycode, gpShift, false))
		gpEvents.append(_gpKeyEvent(gpKeycode, gpShift, true))
	else:
		gpEvents.append(_gpKeyEvent(gpKeycode, gpShift, true))
	gpSc.events = gpEvents
	return gpSc


# One key event for an accelerator.
# 加速键用的单个按键事件。
# [param gpCtrl] true -> Ctrl (Windows/Linux); false -> Cmd / Meta (macOS).
# [param gpCtrl] 为真 -> Ctrl（Windows/Linux）；为假 -> Cmd / Meta（macOS）。
static func _gpKeyEvent(gpKeycode: int, gpShift: bool, gpCtrl: bool) -> InputEventKey:
	var gpE: InputEventKey = InputEventKey.new()
	gpE.keycode = gpKeycode
	gpE.ctrl_pressed = gpCtrl
	gpE.meta_pressed = not gpCtrl
	gpE.shift_pressed = gpShift
	return gpE


# Every accelerator currently registered, as "action -> Shortcut", for tests and for a future
# shortcut-settings panel.
# 当前注册的全部加速键，形如「动作 -> Shortcut」，供测试与将来的快捷键设置面板使用。
static func gpShortcutSpecs() -> Dictionary:
	return GP_SHORTCUTS

# Paint the chrome background only: the command toolbar row below shares the SAME
# chrome tone (reference image has no tint step between the menu and toolbar rows),
# so a border here would draw a line through one continuous surface.
# 仅画 chrome 背景：下方命令工具栏行与菜单行同色（参考图中两行之间无色差），
# 在此画边线等于在连续表面上划线。
func _draw() -> void:
	GPChromeStyle.gpDraw(self, GPChromeStyle.GP_CHROME_BG, 0)
