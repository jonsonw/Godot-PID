extends "res://tests/gp_test.gd"
# Copyright © 2026 Jonson Wang
#
# Headless tests for the command palette (W19): the single-source flattening, the match
# scoring, the ranking, and the bilingual keys — all without showing a popup.
# 命令面板（W19）的 headless 测试：单一来源拍平、匹配评分、排序与双语键 —— 全程不弹窗。
#
# Four promises are guarded here / 此处守护四条承诺：
#   1. ONE SOURCE OF ACTIONS. The palette flattens GP_MENUS itself: every real menu action is
#      searchable, submenu items included, separators and submenu titles excluded, no id twice.
#      **动作单一来源**。面板自行拍平 GP_MENUS：每个真实菜单动作都可搜到（含子菜单项），
#      分隔线与子菜单标题被排除，id 不得重复。
#   2. THE RANKING SAYS WHAT THE USER MEANS. A prefix beats a containment beats a fuzzy
#      subsequence; ties keep menu order. Searching the localized label OR the raw id both work.
#      **排序即用户意图**。前缀 > 连续包含 > 模糊子序列；同分保持菜单顺序。
#      本地化标签与原始 id 都能命中。
#   3. AN EMPTY QUERY IS NEUTRAL. With nothing typed, the whole registry returns in menu order —
#      the palette doubles as a full command list.
#      **空查询是中性的**。什么都不输入时，注册表按菜单顺序全量返回 —— 面板兼作完整命令清单。
#   4. THE KEYS ARE BILINGUAL. gpTr falls back to the raw key when an entry is missing, which
#      would silently show "cmd.search" on screen; the pin catches that at gate time.
#      **键必须双语**。gpTr 在键缺失时回退为裸键名，界面会静默显示 "cmd.search"；
#      本钉在门禁期抓住。

# ---------------------------------------------------------------------------
# 1. Flattening: one source, no drift / 拍平：单一来源，不漂移
# ---------------------------------------------------------------------------

func gpTestFlattenCoversRealMenus() -> void:
	var gpAll: Array[Dictionary] = GPCommandPalette.gpFlattenMenus(GPPIDMenuBar.GP_MENUS)
	gpCheck(gpAll.size() > 20, "拍平覆盖全部菜单动作 / flattening covers all menu actions")
	var gpSeen: Dictionary = {}
	for gpAction in gpAll:
		var gpId: String = str(gpAction.get("id", ""))
		gpCheck(gpId != "", "每个条目都有动作 id / every entry carries an action id")
		gpCheck(str(gpAction.get("label_key", "")) != "",
			"每个条目都有标签键 / every entry carries a label key")
		gpCheck(not gpSeen.has(gpId), "动作 id 不重复 / action id is unique: " + gpId)
		gpSeen[gpId] = true
	# Real actions that live DEEP in the structure: the export submenu items and the review
	# family. Missing any of these means the flatten skipped a nesting level.
	# 住在**深层结构**里的真实动作：导出子菜单项与校审族。缺任何一个即拍平漏了一层嵌套。
	for gpDeep in ["file_save", "export_dexpi", "export_dxf", "review_inbox",
			"view_layout_grid"]:
		gpCheck(gpSeen.has(gpDeep), "深层动作可搜到 / deep action is searchable: " + gpDeep)


func gpTestFlattenSkipsSeparatorsAndTitles() -> void:
	# A handmade table with every structural shape: separator (null), submenu (Dictionary),
	# pair (Array). Only the pairs may land in the output.
	# 手造一张含全部结构形态的表：分隔线（null）、子菜单（Dictionary）、键值对（Array）。
	# 只有键值对允许落进输出。
	var gpMenus: Dictionary = {
		"menu.file": [
			null,
			["menu.file_save", "file_save"],
			{"title": "menu.export", "items": [
				["menu.export_dxf", "export_dxf"],
			]},
		],
	}
	var gpAll: Array[Dictionary] = GPCommandPalette.gpFlattenMenus(gpMenus)
	gpEq(gpAll.size(), 2, "分隔线与子菜单标题被排除 / separators and submenu titles are skipped")
	gpEq(str(gpAll[0].get("id", "")), "file_save", "第一条是键值对 / the first entry is the pair")
	gpEq(str(gpAll[1].get("id", "")), "export_dxf", "子菜单项被递归拍平 / submenu items are flattened")


# ---------------------------------------------------------------------------
# 2. Scoring / 评分
# ---------------------------------------------------------------------------

func gpTestPrefixBeatsContainmentBeatsSubsequence() -> void:
	var gpPrefix: int = GPCommandPalette.gpScore("file_save", "file")
	var gpContain: int = GPCommandPalette.gpScore("pre_file_save", "file")
	var gpFuzzy: int = GPCommandPalette.gpScore("f_i_l_e", "file")
	gpCheck(gpPrefix > gpContain, "前缀强于包含 / prefix beats containment")
	gpCheck(gpContain > gpFuzzy, "包含强于子序列 / containment beats subsequence")
	gpCheck(gpFuzzy > 0, "子序列仍命中 / the subsequence still matches")


func gpTestNoMatchIsNegativeOne() -> void:
	gpEq(GPCommandPalette.gpScore("file_save", "zzz"), -1, "完全无匹配 / a total miss is -1")
	gpEq(GPCommandPalette.gpScore("导出", "xyz"), -1, "中文对西文无匹配 / no cross-script match")


func gpTestScoreIsCaseAndPaddingInsensitive() -> void:
	gpCheck(GPCommandPalette.gpScore("File_Save", " FILE ") > 0,
		"大小写与首尾空白被忽略 / case and padding are ignored")
	gpCheck(GPCommandPalette.gpScore("保存", "保 存") > 0,
		"查询内的空白被剔除 / spaces inside the query are stripped")


func gpTestEmptyQueryIsNeutralZero() -> void:
	gpEq(GPCommandPalette.gpScore("file_save", ""), 0, "空查询中性 / an empty query is neutral")
	gpEq(GPCommandPalette.gpScore("file_save", "   "), 0, "纯空白等同空查询 / padding equals empty")


# ---------------------------------------------------------------------------
# 3. Filtering + ranking / 过滤与排序
# ---------------------------------------------------------------------------

func _gpPool() -> Array[Dictionary]:
	return [
		{"id": "file_open", "label_key": "menu.file_open"},
		{"id": "file_save", "label_key": "menu.file_save"},
		{"id": "file_save_as", "label_key": "menu.file_save_as"},
		{"id": "view_grid", "label_key": "menu.view_grid"},
	]


func gpTestEmptyQueryKeepsMenuOrder() -> void:
	var gpOut: Array[Dictionary] = GPCommandPalette.gpFilter(_gpPool(), "")
	gpEq(gpOut.size(), 4, "空查询返回全部 / an empty query returns everything")
	var gpOrder: Array[String] = []
	for gpAction in gpOut:
		gpOrder.append(str(gpAction.get("id", "")))
	gpEq(gpOrder, ["file_open", "file_save", "file_save_as", "view_grid"],
		"顺序即菜单顺序 / the order is the menu order")


func gpTestRankByLocalizedLabel() -> void:
	# "save" hits the id of both save actions; "file_save_as" contains it further in, so
	# "file_save" (prefix) must rank first. "file_open" must not appear.
	# "save" 命中两个保存动作的 id；"file_save_as" 的命中位置更靠后，故前缀 "file_save"
	# 必须排第一。"file_open" 不得出现。
	var gpOut: Array[Dictionary] = GPCommandPalette.gpFilter(_gpPool(), "save")
	gpEq(gpOut.size(), 2, "按 id 命中两个 / two hits by id")
	gpEq(str(gpOut[0].get("id", "")), "file_save", "前缀命中排第一 / the prefix hit ranks first")
	gpEq(str(gpOut[1].get("id", "")), "file_save_as", "包含命中排第二 / the containment hit ranks second")


func gpTestChineseQueryHitsEnglishKeyedAction() -> void:
	# The user knows the CHINESE menu word; the registry keys are English ids. The localized
	# label must be searchable (menu.file_save = 保存 in the zh table).
	# 用户认识的是**中文**菜单词；注册表键是英文 id。本地化标签必须可搜
	#（menu.file_save 在中文表里是「保存」）。
	var gpOut: Array[Dictionary] = GPCommandPalette.gpFilter(_gpPool(), "保存")
	gpCheck(gpOut.size() >= 1, "中文标签可搜 / the localized label is searchable")
	gpEq(str(gpOut[0].get("id", "")), "file_save", "命中的是保存 / the hit is file_save")


func gpTestNoMatchYieldsEmpty() -> void:
	gpEq(GPCommandPalette.gpFilter(_gpPool(), "zzz").size(), 0,
		"无匹配返回空列表 / no match returns an empty list")


# ---------------------------------------------------------------------------
# 4. Widget state without a popup / 无弹窗的控件级状态
# ---------------------------------------------------------------------------

func gpTestRefreshAndSelection() -> void:
	var gpPalette: GPCommandPalette = GPCommandPalette.new()
	gpPalette.gpBuild()
	gpPalette.gpSetActions(GPCommandPalette.gpFlattenMenus(GPPIDMenuBar.GP_MENUS))
	gpPalette.gpRefresh()
	gpCheck(gpPalette._gpHits.size() > 20,
		"全量列表可用 / the full list is available")
	gpPalette._gpSearch.text = "save"
	gpPalette.gpRefresh()
	gpCheck(gpPalette._gpHits.size() >= 1, "过滤生效 / filtering works")
	gpEq(gpPalette._gpSel, 0, "刷新后选中复位到首条 / refresh resets the selection to the first hit")
	gpPalette.free()


# ---------------------------------------------------------------------------
# 5. Keys + wiring / 键与接线
# ---------------------------------------------------------------------------

func gpTestPaletteKeysBilingual() -> void:
	for gpKey in ["menu.tool_palette", "cmd.title", "cmd.search", "cmd.empty", "cmd.hint"]:
		var gpPair: Dictionary = I18n.GP_STRINGS.get(gpKey, {})
		gpCheck(not gpPair.is_empty(), "键存在 / key present: " + gpKey)
		gpCheck(str(gpPair.get("zh", "")) != "", "中文非空 / zh non-empty: " + gpKey)
		gpCheck(str(gpPair.get("en", "")) != "", "英文非空 / en non-empty: " + gpKey)


func gpTestShortcutRegistered() -> void:
	# The launcher MUST be a global shortcut (visible in the menu, fires while a field has
	# focus) — not an unhandled-key probe.
	# 发射键必须是**全局**快捷方式（菜单里可见、输入框持有焦点时也可触发）——
	# 而非未处理按键探测。
	var gpSpecs: Dictionary = GPPIDMenuBar.gpShortcutSpecs()
	gpCheck(gpSpecs.has("tool_command_palette"),
		"Ctrl+K 已注册为全局快捷方式 / Ctrl+K is registered as a global shortcut")
	var gpSpec: Array = gpSpecs.get("tool_command_palette", [])
	gpEq(int(gpSpec[0]) if gpSpec.size() > 0 else -1, KEY_K, "键位是 K / the key is K")
