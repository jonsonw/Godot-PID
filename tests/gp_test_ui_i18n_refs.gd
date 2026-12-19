extends "res://tests/gp_test.gd"
# Guards the i18n keys that reach the UI through STATIC SPEC TABLES rather than literal
# gpTr("...") call sites. gpTr() falls back to the RAW KEY TEXT when a key is missing, so a
# stale id never raises an error — it silently prints "ribbon.grp_draw" on a button.
#
# Why a literal scan cannot cover this: these tables feed keys in as VARIABLES
# (gpTr(gpCat), gpTr(str(gpItem["key"]))), so the only checkable place is the DATA SOURCE.
# History: the tool-block header kept the id "ribbon.grp_draw" after GPPIDRibbon was removed
# in 2026-09-26; the key was deleted with the component but the reference was not, and every
# gate stayed green because no test reads UI text.
#
# 校验经**静态定义表**（而非字面量 gpTr("...") 调用点）进入界面的 i18n 键。
# gpTr() 在键缺失时回退为**裸键名**，故过时 id 从不报错 —— 它只会把
# "ribbon.grp_draw" 静默显示到按钮上。
# 为什么字面量扫描覆盖不到：这些表把键作为**变量**传入（gpTr(gpCat)、gpTr(str(gpItem["key"]))），
# 因此唯一可校验之处是**数据源本身**。
# 历史：2026-09-26 移除 GPPIDRibbon 后，工具块标题仍保留 id "ribbon.grp_draw" ——
# 键随组件被删而引用未删；由于没有测试读取界面文案，所有门禁照绿。

# Key prefixes belonging to components that no longer exist. A key must never be named after
# a dead component: gpTr()'s silent fallback turns such an id into user-visible raw text.
# 已移除组件的键前缀。键绝不可以按死组件命名：gpTr() 的静默回退会把这种 id 变成用户可见的裸文本。
const GP_DEAD_DOMAINS: Array[String] = ["ribbon."]


# Tool block headers + their items (left symbol dock).
# 工具块标题及其条目（左侧图元库）。
func gpTestToolBlockKeysBilingual() -> void:
	for gpBlock in GPPIDToolbar.GP_TOOL_BLOCKS:
		var gpB: Dictionary = gpBlock as Dictionary
		_gpAssertKey(str(gpB.get("title_key", "")), "toolbar block title")
		for gpItem in gpB.get("items", []):
			var gpI: Dictionary = gpItem as Dictionary
			_gpAssertKey(str(gpI.get("key", "")), "toolbar item")


# Quick command bar items + their nested submenu rows (entries may be null = separator).
# 顶部快捷命令条条目及其嵌套子菜单行（元素可能为 null = 分隔符）。
func gpTestQuickBarKeysBilingual() -> void:
	for gpEntry in GPPIDQuickToolbar.GP_ITEMS:
		if gpEntry == null:
			continue
		var gpE: Dictionary = gpEntry as Dictionary
		_gpAssertKey(str(gpE.get("key", "")), "quick bar item")
		var gpMenu: Array = gpE.get("menu", []) as Array
		for gpRow in gpMenu:
			if gpRow == null:
				continue
			var gpR: Array = gpRow as Array
			if gpR.is_empty():
				continue
			_gpAssertKey(str(gpR[0]), "quick bar submenu")


# Menu rows in the menu bar: each row is a [label_key, action] pair.
# 菜单栏中的菜单行：每行是 [标签键, 动作] 的二元组。
# Why this is checked HERE and not only in the DEXPI tests: a menu label is the most visible
# text in the app, and a missing key shows the RAW KEY where the user cannot miss it. The menu
# bar is also the place new entries get added without anyone thinking about i18n.
# 为何**在此**检查而不只在 DEXPI 测试里检查：菜单标签是应用中最显眼的文字，
# 而缺失的键会把裸键名显示在用户无法忽视的地方。菜单栏也正是「新增条目时
# 没人会想到 i18n」的地方。
func gpTestMenuRowKeysBilingual() -> void:
	var gpKeys: Array[String] = []
	_gpCollectRowKeys(GPPIDMenuBar.GP_MENUS, gpKeys)
	gpCheck(gpKeys.size() >= 10, "menu rows were collected: " + str(gpKeys.size()))
	for gpKey in gpKeys:
		_gpAssertKey(gpKey, "menu row")


static func _gpCollectRowKeys(gpV: Variant, gpOut: Array[String]) -> void:
	if gpV is Array:
		var gpA: Array = gpV as Array
		if gpA.size() == 2 and (gpA[0] is String) and (gpA[1] is String):
			gpOut.append(str(gpA[0]))
			return
		for gpX in gpA:
			_gpCollectRowKeys(gpX, gpOut)
	elif gpV is Dictionary:
		for gpK in (gpV as Dictionary).values():
			_gpCollectRowKeys(gpK, gpOut)


# P2 主图元 / 次级图元 的**字面量**键（上下文菜单子菜单、工具与命令的拒绝原因）。
# 这些键不经静态定义表，故上面的表扫描覆盖不到 —— 在此显式钉住，
# 以免文件头部记载的「组件已删、引用仍在」那类静默缺陷重演。
# Literal keys of the P2 mounting feature (the context-menu submenu plus the refusal reasons of
# the tool and the commands). They do not flow through a static spec table, so the scans above
# cannot reach them; pinning them here keeps the silent-raw-key defect of the header from returning.
#
# The two refusal keys are pinned in their RESOLVED form ON PURPOSE. The command and the tool store
# only the PREFIX-FREE token and GPCanvasEditFacade.gpReportRefusal() adds the "attach." namespace.
# Pinning "attach.no_host" — rather than "no_host" — is therefore exactly what catches a namespace
# applied twice, which would resolve to a missing key and print the raw text to the status bar.
# 两条拒绝键刻意按**解析后**的形态钉住。命令与工具只存**不带前缀**的记号，
# 由 GPCanvasEditFacade.gpReportRefusal() 添加 "attach." 命名空间。
# 故钉住 "attach.no_host"（而非 "no_host"），正是能抓住「命名空间被加了两次」的那道钉子 ——
# 那会解析到一个缺失的键，并把裸文本打印到状态栏。
func gpTestAttachFeatureKeysBilingual() -> void:
	var gpKeys: Array[String] = [
		"canvas.ctx_attach",
		"canvas.ctx_attach_no_room",
		"canvas.ctx_detach",
		"attach.no_host",
		"attach.no_anchor",
	]
	for gpKey in gpKeys:
		_gpAssertKey(gpKey, "P2 attach feature")


# Keys reached through the toolbar's STATIC group constants rather than a literal gpTr("...") call
# site — the exact blind spot this suite exists for. P3 turned the left dock into two top-level
# groups; if one of these keys went missing, the dock would print "symbol_lib.grp_primary" over the
# library and every gate would stay green.
# 经工具栏的**静态分组常量**（而非字面量 gpTr("...") 调用点）抵达的键 —— 正是本套件存在的意义所指的
# 盲区。P3 把左停靠栏改成两个顶层分组；若其中一个键缺失，停靠栏上会打印出
# "symbol_lib.grp_primary"，而所有门禁照绿。
#
# Both the constants AND their being referenced by the render path are pinned: a constant that no
# longer appears in GPToolbar.GP_GRP_PRIMARY / GP_GRP_ATTACH is dead text.
# 常量本身**以及**它被渲染路径引用这件事都要钉住：不再出现在 GPToolbar.GP_GRP_PRIMARY /
# GP_GRP_ATTACH 中的常量就是死文本。
func gpTestPaletteGroupKeysBilingual() -> void:
	_gpAssertKey(GPPIDToolbar.GP_GRP_PRIMARY, "palette top-level group")
	_gpAssertKey(GPPIDToolbar.GP_GRP_ATTACH, "palette top-level group")
	# The two groups must be distinct, or the split would silently collapse into one list.
	gpCheck(GPPIDToolbar.GP_GRP_PRIMARY != GPPIDToolbar.GP_GRP_ATTACH,
		"the two palette groups have distinct keys")
	# The drag status messages (P3 mode 1) are routed through gpSetState() with a format arg.
	_gpAssertKey("status.attach_armed", "P3 palette drag status")
	_gpAssertKey("status.attach_not_mountable", "P3 palette drag status")


# 阶段 4 S1 清单导出链路：菜单行 project_export_list 由 gpTestMenuRowKeysBilingual 覆盖；
# 此处钉住它的**状态栏回报键**——gpExportLists 的结果经 gpSetState 上屏，
# 缺键时用户只会看到裸键名加一个数字，正是一条无人报错的静默缺陷。
# Phase 4 S1 list-export chain: the menu row project_export_list is covered by
# gpTestMenuRowKeysBilingual; what is pinned HERE is its STATUS-LINE key — gpExportLists'
# result reaches the screen through gpSetState, and a missing key would show the user a
# raw key name plus a number, exactly the kind of silent defect nothing reports.
func gpTestListExportStatusKeyBilingual() -> void:
	_gpAssertKey("status.list_exported", "S1 list export status")


# Label anchor dropdown rows in the inspector.
# 属性面板中的标签锚点下拉选项。
func gpTestAnchorRowKeysBilingual() -> void:
	for gpRow in GPInspector.gpAnchorRows():
		var gpR: Dictionary = gpRow as Dictionary
		_gpAssertKey(str(gpR.get("key", "")), "anchor row")


# One key must be present in GP_STRINGS with non-empty zh AND en, and must not live in a
# dead component's naming domain. Failures name the key so the fix is a one-line edit.
# 单个键必须存在于 GP_STRINGS 且 zh 与 en 均非空，且不得位于死组件的命名域。
# 失败信息直接给出键名，使修复是一次单行编辑。
func _gpAssertKey(gpKey: String, gpWhere: String) -> void:
	gpCheck(gpKey != "", "non-empty i18n key in " + gpWhere)
	for gpDomain in GP_DEAD_DOMAINS:
		gpCheck(not gpKey.begins_with(gpDomain),
			"i18n key must not use a removed component's domain: " + gpKey)
	var gpMap: Dictionary = I18n.GP_STRINGS.get(gpKey, {})
	gpCheck(not gpMap.is_empty(), "i18n key present in GP_STRINGS (" + gpWhere + "): " + gpKey)
	gpCheck(str(gpMap.get("zh", "")) != "", "zh non-empty for " + gpKey)
	gpCheck(str(gpMap.get("en", "")) != "", "en non-empty for " + gpKey)


# The category preview's expand / collapse caption keys (GPPaletteCategory).
# 类目预览的展开 / 收起文案键（GPPaletteCategory）。
func gpTestPalettePreviewKeysBilingual() -> void:
	_gpAssertKey("symbol_lib.expand_all", "palette preview toggle")
	_gpAssertKey("symbol_lib.collapse_all", "palette preview toggle")


# Behavioral pin (2026-12-19): a category grid shows at most GP_PREVIEW_COUNT tiles by
# default, the expand toggle reveals ALL non-hidden tiles, and a gear-hidden symbol never
# counts toward — nor occupies a slot in — the preview. Exercises gpApplyPreview /
# gpTogglePreview / gpButtonText on REAL grid + palette items (no windowing needed).
# 行为钉（2026-12-19）：类目网格默认最多显示 GP_PREVIEW_COUNT 个图块，展开开关显示
# 全部未隐藏图块，且齿轮隐藏的图元既不计入、也不占用预览名额。
# 用真实网格 + 图元条目演练 gpApplyPreview / gpTogglePreview / gpButtonText（无需窗口）。
func gpTestPalettePreviewCap() -> void:
	var gpGrid: GPSymbolGrid = GPSymbolGrid.new()
	for gpI in range(25):
		var gpItem: GPSymbolPaletteItem = GPSymbolPaletteItem.new()
		gpItem.gpDef = GPSymbolDef.new()
		gpItem.gpDef.gpId = "sym_%02d" % gpI
		gpGrid.add_child(gpItem)
	var gpExpanded: Dictionary = {}
	# Folded: exactly the first 20 visible, the tail hidden; the total is still 25.
	# 折叠态：恰好前 20 个可见，尾部隐藏；总数仍为 25。
	var gpTotal: int = GPPaletteCategory.gpApplyPreview(gpGrid, "valve", gpExpanded)
	gpEq(gpTotal, 25, "预览总数含全部未隐藏图元 / the preview total counts every non-hidden tile")
	for gpI in range(25):
		var gpItem: GPSymbolPaletteItem = gpGrid.get_child(gpI) as GPSymbolPaletteItem
		gpEq(int(gpItem.visible), 1 if gpI < GPPaletteCategory.GP_PREVIEW_COUNT else 0,
			"折叠态可见性 sym_%02d / folded visibility sym_%02d" % [gpI, gpI])
	# Expand: every tile visible. / 展开态：全部图块可见。
	gpExpanded["valve"] = true
	GPPaletteCategory.gpApplyPreview(gpGrid, "valve", gpExpanded)
	var gpAllVis: bool = true
	for gpI in range(25):
		var gpItem2: GPSymbolPaletteItem = gpGrid.get_child(gpI) as GPSymbolPaletteItem
		gpAllVis = gpAllVis and gpItem2.visible
	gpCheck(gpAllVis, "展开后全部可见 / expand reveals every tile")
	# Toggle flips the state and the caption follows it (▾ folded / ▸ expanded).
	# 开关翻转状态，文案随之（▾ 折叠 / ▸ 展开）。
	var gpBtn: Button = Button.new()
	GPPaletteCategory.gpTogglePreview(gpGrid, "valve", gpExpanded, gpBtn)
	gpEq(int(gpExpanded["valve"]), 0, "开关翻转回折叠 / toggle flips back to folded")
	gpCheck(gpBtn.text.begins_with("▾ "), "折叠态文案以 ▾ 开头 / folded caption starts with ▾")
	GPPaletteCategory.gpTogglePreview(gpGrid, "valve", gpExpanded, gpBtn)
	gpCheck(gpBtn.text.begins_with("▸ "), "展开态文案以 ▸ 开头 / expanded caption starts with ▸")
	# A gear-hidden symbol neither counts nor takes a preview slot: hiding sym_03 pulls
	# sym_20 (the 21st allowed tile) INTO the visible preview.
	# 齿轮隐藏的图元既不计入也不占名额：隐藏 sym_03 会把第 21 个未隐藏的 sym_20
	# 拉进可见预览。
	Settings.gpPaletteHidden["sym_03"] = true
	var gpTotalHidden: int = GPPaletteCategory.gpApplyPreview(gpGrid, "valve", gpExpanded)
	gpEq(gpTotalHidden, 24, "隐藏后总数减一 / hiding one tile drops the total to 24")
	var gpHid: GPSymbolPaletteItem = gpGrid.get_child(3) as GPSymbolPaletteItem
	var gpPulled: GPSymbolPaletteItem = gpGrid.get_child(20) as GPSymbolPaletteItem
	gpEq(int(gpHid.visible), 0, "隐藏图元保持不可见 / a gear-hidden tile stays invisible")
	gpEq(int(gpPulled.visible), 1, "第 21 个未隐藏图元顶入预览 / the 21st allowed tile fills the slot")
	# Cleanup: restore the shared Settings dictionary WITHOUT persisting (gpSave untouched).
	# 清理：恢复共享的 Settings 字典且**不**持久化（不触碰 gpSave）。
	Settings.gpPaletteHidden.erase("sym_03")
