extends "res://tests/gp_test.gd"
# Copyright © 2026 Jonson Wang
#
# Knowledge codex batch B (ADR-54): the io store's two distribution channels + the codex
# dialog's ADR-48 construction contract and card rendering.
# 知识图鉴批次 B（ADR-54）：io store 的两条分发通道 + 图鉴弹窗的 ADR-48 构建契约与卡面渲染。
#
# FILE-CHANNEL TESTS ARE EXISTENCE-BASED / 文件通道断言是**存在性**的：
# user://knowledge_packs and user://symbol_packs may hold REAL user files at test time — counts
# are never asserted, only that our uniquely-named fixtures appear / disappear. Every fixture is
# deleted after the test AND a residue scan re-runs the collect (gate rule: 注入 → 断言 → 还原
# → 绿 + 扫残留).
# user://knowledge_packs 与 user://symbol_packs 在测试时可能存有**真实用户文件**——绝不断言
# 总数，只断言本套件唯一命名的夹具出现 / 消失。夹具在测试后全部删除，并重跑聚合做**残留扫描**
#（门禁铁律：注入 → 断言 → 还原 → 绿 + 扫残留）。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

const GP_TEST_DIR: String = "user://knowledge_packs"
const GP_SYM_DIR: String = "user://symbol_packs"


# A minimal VALID card (schema v1 required fields only). / 一张最小**合法**卡（仅 schema v1 必填字段）。
func _gpCard(gpId: String) -> Dictionary:
	return {
		"id": gpId,
		"tier": "verified",
		"match": [{"category": "pump"}],
		"title": {"zh": "测试卡" + gpId, "en": "Test " + gpId},
		"summary": {"zh": "摘要", "en": "Summary"},
		"principle": {"zh": "原理", "en": "Principle"},
		"author": "gp_test",
		"license": "CC-BY-4.0",
		"rev": "1",
	}


# Delete every fixture of this suite (idempotent, safe on first run).
# 删除本套件全部夹具（幂等，首跑也安全）。
func _gpCleanup() -> void:
	for gpName in GPFileGateway.gpListFiles(GP_TEST_DIR, ".json"):
		if gpName.begins_with("gp_test_"):
			GPFileGateway.gpDeleteArchive("%s/%s" % [GP_TEST_DIR, gpName])
	for gpName in GPFileGateway.gpListFiles(GP_SYM_DIR, ".json"):
		if gpName.begins_with("gp_test_"):
			GPFileGateway.gpDeleteArchive("%s/%s" % [GP_SYM_DIR, gpName])


# Every card id carried by the aggregated packs. / 聚合卡包携带的全部卡 id。
func _gpIdsOf(gpReport: Dictionary) -> Dictionary:
	var gpOut: Dictionary = {}
	for gpPack in gpReport.get("packs", []) as Array:
		for gpId in (gpPack as GPKnowledgePack).gpCardIds():
			gpOut[gpId] = true
	return gpOut


# Does any skipped entry name this file? / 被跳过清单里是否点名了该文件？
func _gpSkippedHas(gpReport: Dictionary, gpFragment: String) -> bool:
	for gpS in gpReport.get("skipped", PackedStringArray()) as PackedStringArray:
		if str(gpS).find(gpFragment) >= 0:
			return true
	return false


# ---------------------------------------------------------------------------
# Channel ② bundled synthesis (PURE — no file access). / 通道② 捆绑合成（纯函数，零文件访问）。
# ---------------------------------------------------------------------------
func gpTestBundledSynthesis() -> void:
	var gpRaw: Dictionary = {"pack_id": "user_x", "knowledge": [_gpCard("gp_test_card_a")]}
	var gpPack: GPKnowledgePack = GPKnowledgeStore.gpSynthesizeBundled(gpRaw, "user_x.json")
	gpCheck(gpPack.gpIsValid(), "a valid bundled array synthesizes into a valid pack / 合法捆绑数组应合成为合法卡包")
	gpEq(gpPack.gpCardIds(), ["gp_test_card_a"] as Array[String], "bundled card id survives / 捆绑卡 id 保留")
	gpEq(gpPack.gpPackName(), "user_x", "pack_name falls back to pack_id / 包名回退到 pack_id")
	# No pack_id -> source file name. / 无 pack_id -> 回退源文件名。
	var gpRaw2: Dictionary = {"knowledge": [_gpCard("gp_test_card_a")]}
	gpEq(GPKnowledgeStore.gpSynthesizeBundled(gpRaw2, "user_x.json").gpPackName(), "user_x.json",
			"pack_name falls back to the source file / 包名回退到源文件名")
	# A bundled card that violates the knowledge schema must FAIL (honest report, not silence).
	# 违反知识 schema 的捆绑卡必须**判失败**（诚实上报，而非静默）。
	var gpBad: Dictionary = {"pack_id": "user_bad", "knowledge": [_gpCard("gp_test_card_bad")]}
	(gpBad["knowledge"] as Array)[0]["match"] = [{"bogus_key": "x"}]
	var gpPackBad: GPKnowledgePack = GPKnowledgeStore.gpSynthesizeBundled(gpBad,
			"user_bad.json")
	gpCheck(not gpPackBad.gpIsValid(), "an unknown match key invalidates the bundled pack / 未知匹配键应判捆绑包不合法")


# ---------------------------------------------------------------------------
# Both file channels, real files, existence-based assertions + residue scan.
# 双文件通道，真实文件，存在性断言 + 残留扫描。
# ---------------------------------------------------------------------------
func gpTestCollectAllRealFiles() -> void:
	_gpCleanup()
	GPFileGateway.gpEnsureDir(GP_TEST_DIR)
	GPFileGateway.gpEnsureDir(GP_SYM_DIR)
	# ① valid standalone pack / 合法独立卡包
	var gpOk: Dictionary = {"schema_version": 1, "pack_name": "gp_test_pack",
			"cards": [_gpCard("gp_test_card_a")]}
	GPFileGateway.gpWriteText("%s/gp_test_pack_ok.json" % GP_TEST_DIR,
			JSON.stringify(gpOk, "", true))
	# ② INVALID standalone pack (title missing) / 非法独立卡包（缺 title）
	var gpBad: Dictionary = {"schema_version": 1, "pack_name": "gp_test_bad",
			"cards": [{"id": "gp_test_card_x", "tier": "verified",
				"match": [{"category": "pump"}]}]}
	GPFileGateway.gpWriteText("%s/gp_test_pack_bad.json" % GP_TEST_DIR,
			JSON.stringify(gpBad, "", true))
	# ③ symbol pack WITH a bundled knowledge array (valid card) / 带 "knowledge" 的符号包（合法卡）
	var gpSymK: Dictionary = {"pack_id": "user_gp_test", "symbols": [],
			"knowledge": [_gpCard("gp_test_card_b")]}
	GPFileGateway.gpWriteText("%s/gp_test_sym_k.json" % GP_SYM_DIR,
			JSON.stringify(gpSymK, "", true))
	# ④ symbol pack WITHOUT knowledge (the normal old shape — silently fine) / 不带 knowledge 的符号包（旧常态，静默放行）
	GPFileGateway.gpWriteText("%s/gp_test_sym_plain.json" % GP_SYM_DIR,
			JSON.stringify({"pack_id": "user_gp_test_plain", "symbols": []}, "", true))
	# Malformed JSON must land in "skipped", never crash the collect.
	# 坏 JSON 必须落进 "skipped"，绝不能让聚合崩溃。
	GPFileGateway.gpWriteText("%s/gp_test_pack_broken.json" % GP_TEST_DIR, "{not json")

	var gpReport: Dictionary = GPKnowledgeStore.gpCollectAll()
	var gpIds: Dictionary = _gpIdsOf(gpReport)
	gpCheck(gpIds.has("gp_test_card_a"), "standalone channel delivers its card / 独立通道交付其卡")
	gpCheck(gpIds.has("gp_test_card_b"), "bundled channel delivers its card / 捆绑通道交付其卡")
	gpCheck(_gpSkippedHas(gpReport, "gp_test_pack_bad.json"),
			"invalid standalone pack is honestly named / 非法独立包被诚实点名")
	gpCheck(_gpSkippedHas(gpReport, "gp_test_pack_broken.json"),
			"malformed JSON is honestly named / 坏 JSON 被诚实点名")
	gpCheck(not _gpSkippedHas(gpReport, "gp_test_sym_plain.json"),
			"a knowledge-less symbol pack is NOT an error / 不带卡片的符号包不算错误")

	# Restore + residue scan. / 还原 + 残留扫描。
	_gpCleanup()
	var gpAfter: Dictionary = _gpIdsOf(GPKnowledgeStore.gpCollectAll())
	gpCheck(not gpAfter.has("gp_test_card_a"), "fixture card a fully removed / 夹具卡 a 已彻底清除")
	gpCheck(not gpAfter.has("gp_test_card_b"), "fixture card b fully removed / 夹具卡 b 已彻底清除")
	gpCheck(not _gpSkippedHas(GPKnowledgeStore.gpCollectAll(), "gp_test_"),
			"no fixture residue in the skipped report / 跳过清单零夹具残留")


# ---------------------------------------------------------------------------
# ADR-48 construction contract (empty state). / ADR-48 构建契约（空态）。
# ---------------------------------------------------------------------------
func gpTestCodexBuildEmpty() -> void:
	var gpWin: Window = GPKnowledgeCodex.gpBuild([] as Array[GPKnowledgePack],
			PackedStringArray())
	gpCheck(gpWin != null, "the window builds headless with no packs / 零卡包 headless 构建成功")
	# 空文档独立性：无图纸、无宿主，图鉴照常构建 —— ADR-54 D3 的独立元界面证据。
	gpEq(gpWin.visible, false, "created hidden (ADR-48: Window.visible defaults TRUE) / 创建即隐藏（ADR-48：visible 默认 TRUE）")
	gpCheck(gpWin.close_requested.get_connections().size() >= 1,
			"X-key iron law: close_requested wired at build / X 键铁律：构建即接线 close_requested")
	gpEq(gpWin.min_size, GPKnowledgeCodex.GP_MIN, "min size = design floor / 最小尺寸 = 设计下限")
	var gpRoot: Control = _gpFirstChildControl(gpWin)
	gpCheck(gpRoot != null and is_equal_approx(gpRoot.anchor_right, 1.0)
			and is_equal_approx(gpRoot.anchor_bottom, 1.0),
			"content root is FULL_RECT (ADR-48) / 内容根为 FULL_RECT（ADR-48）")
	gpEq(_gpCountCards(gpWin), 0, "empty state has NO card widgets / 空态无卡牌控件")
	var gpWin2: Window = GPKnowledgeCodex.gpBuild([] as Array[GPKnowledgePack],
			PackedStringArray())
	gpCheck(_gpAnyLabelContains(gpWin2, "user://knowledge_packs"),
			"empty hint names the pack directory / 空态提示点名卡包目录")
	gpWin.free()
	gpWin2.free()


# ---------------------------------------------------------------------------
# Packed build: list, detail rendering, honest skipped footer. / 有卡构建：列表、卡面渲染、诚实跳过脚注。
# ---------------------------------------------------------------------------
func gpTestCodexBuildPacked() -> void:
	var gpCardA: Dictionary = _gpCard("gp_test_card_a")
	gpCardA["difficulty"] = 4
	var gpCardB: Dictionary = _gpCard("gp_test_card_b")
	gpCardB["tier"] = "community"
	(gpCardB["title"] as Dictionary).erase("en")  # zh-only -> fallback badge / 仅中文 -> 回退徽记
	var gpPack: GPKnowledgePack = GPKnowledgePack.gpFromDict({
		"schema_version": 1, "pack_name": "gp_test_pack",
		"cards": [gpCardA, gpCardB]})
	gpCheck(gpPack.gpIsValid(), "fixture pack is valid / 夹具卡包合法")
	var gpWin: Window = GPKnowledgeCodex.gpBuild([gpPack] as Array[GPKnowledgePack],
			PackedStringArray(["knowledge_packs/gp_test_bad.json: cards[0]: x"]))
	gpEq(_gpCountCards(gpWin), 2, "packed build renders every card / 有卡构建逐卡渲染")
	gpEq(_gpCountOf(gpWin, "RichTextLabel"), 1, "exactly one detail pane / 恰好一个详情栏")
	var gpDetail: RichTextLabel = _gpFirstOf(gpWin, "RichTextLabel") as RichTextLabel
	# First card shown immediately on open (never an empty right pane).
	# 打开即展示第一张卡（右侧绝不开天窗）。
	gpCheck(gpDetail.text.find("gp_test_card_a") >= 0,
			"the FIRST card is rendered on open / 打开即渲染第一张卡")
	# Depth stars: difficulty 4 -> four filled of five (CONTENT depth, not rarity).
	# 专业深度星数：difficulty 4 -> 五星中四实（内容深度，非稀有度）。
	var gpBB: String = GPKnowledgeCodex.gpDetailBB(gpCardA, "zh")
	gpCheck(gpBB.find("★★★★☆") >= 0, "difficulty 4 renders 4/5 stars / difficulty 4 渲染 4/5 星")
	gpCheck(gpBB.find("pump") >= 0, "match categories surface on the identity line / 匹配类别出现在身份行")
	# Default depth: verified=3 / community=2. / 缺省深度：verified=3 / community=2。
	gpCheck(GPKnowledgeCodex.gpDetailBB(_gpCard("gp_test_card_a"), "zh").find("★★★☆☆") >= 0,
			"verified defaults to depth 3 / verified 缺省深度 3")
	# Fallback-language badge on a zh-only card viewed in en. / 仅中文卡在英文下出现回退徽记。
	gpCheck(GPKnowledgeCodex.gpDetailBB(gpCardB, "en").find("(EN)") >= 0,
			"fallback-language card is badged / 回退语言卡带徽记")
	# Honest skipped footer. / 诚实跳过脚注。
	gpCheck(_gpAnyLabelContains(gpWin, "gp_test_bad.json"),
			"skipped pack file is named in the footer / 跳过包文件在脚注被点名")
	gpWin.free()


# ---------------------------------------------------------------------------
# Widget walk helpers. / 控件遍历助手。
# ---------------------------------------------------------------------------
func _gpFirstChildControl(gpWin: Window) -> Control:
	for gpC in gpWin.get_children():
		if gpC is Control:
			return gpC as Control
	return null


func _gpCountOf(gpNode: Node, gpClass: String) -> int:
	var gpN: int = 0
	for gpC in gpNode.get_children():
		if gpC.get_class() == gpClass:
			gpN += 1
		gpN += _gpCountOf(gpC as Node, gpClass)
	return gpN


# Count the card widgets (custom classes do NOT surface via get_class() — native only).
# 数卡牌控件（自定义类的 get_class() 只报原生类）。
func _gpCountCards(gpNode: Node) -> int:
	var gpN: int = 0
	for gpC in gpNode.get_children():
		if gpC is GPCodexCardWidget:
			gpN += 1
		gpN += _gpCountCards(gpC as Node)
	return gpN


func _gpFirstOf(gpNode: Node, gpClass: String) -> Node:
	for gpC in gpNode.get_children():
		if gpC.get_class() == gpClass:
			return gpC as Node
		var gpDeep: Node = _gpFirstOf(gpC as Node, gpClass)
		if gpDeep != null:
			return gpDeep
	return null


func _gpAnyLabelContains(gpNode: Node, gpFragment: String) -> bool:
	for gpC in gpNode.get_children():
		if gpC is Label and (gpC as Label).text.find(gpFragment) >= 0:
			return true
		if _gpAnyLabelContains(gpC as Node, gpFragment):
			return true
	return false


# ---------------------------------------------------------------------------
# W20 stage 1: completion display + pack-head progress / W20 阶段 1：完成度展示 + 包头进度
# ---------------------------------------------------------------------------
# Settings discipline: mutate IN MEMORY only, always restore — gpBuild/gpBuildContent never
# persists, so no settings.cfg residue is possible here.
# Settings 纪律：仅内存态改动、一律还原 —— gpBuild/gpBuildContent 不持久化，此处零
# settings.cfg 残留可能。
func gpTestCompletionHeaderAndPackHead() -> void:
	var gpPack: GPKnowledgePack = GPKnowledgePack.gpFromDict({
		"schema_version": 1, "pack_name": "gp_test_pack",
		"cards": [_gpCard("gp_test_card_a"), _gpCard("gp_test_card_b")]})
	gpCheck(gpPack.gpIsValid(), "fixture pack is valid / 夹具卡包合法")
	var gpSnap: Array[String] = Settings.gpUnlockedCards.duplicate()
	# Empty unlock list = ALL collected (the builder's new-user honesty, counters follow).
	# 空解锁清单 = 全部已收集（构建器的新手诚实语义，计数器同规则）。
	Settings.gpUnlockedCards = []
	var gpWinAll: Window = GPKnowledgeCodex.gpBuild([gpPack] as Array[GPKnowledgePack],
			PackedStringArray())
	gpCheck(_gpAnyLabelContains(gpWinAll, I18n.gpTr("codex.progress") % [2, 2]),
			"empty unlock list reads 2/2 collected / 空解锁清单读作 2/2")
	gpCheck(not _gpAnyLabelContains(gpWinAll, I18n.gpTr("codex.collect_hint")),
			"no incentive hint on an all-collected board / 全收集看板无激励提示")
	# One of two unlocked -> 1/2 + the incentive hint naming every unlock behavior.
	# 两张解锁一张 -> 1/2 + 点名各解锁行为的激励提示。
	Settings.gpUnlockedCards = ["gp_test_card_a"]
	var gpWinHalf: Window = GPKnowledgeCodex.gpBuild([gpPack] as Array[GPKnowledgePack],
			PackedStringArray())
	gpCheck(_gpAnyLabelContains(gpWinHalf, I18n.gpTr("codex.progress") % [1, 2]),
			"half collection reads 1/2 / 半收集读作 1/2")
	gpCheck(_gpAnyLabelContains(gpWinHalf, I18n.gpTr("codex.collect_hint")),
			"the incentive hint appears while locked cards remain / 尚有锁卡时出现激励提示")
	gpWinAll.free()
	gpWinHalf.free()
	# Pack-head text: the PURE formatter follows the same collected semantics.
	# 包头文本：**纯**格式化器走同一已收语义。
	var gpEntries: Array = [{"card": _gpCard("gp_test_card_a")}, {"card": _gpCard("gp_test_card_b")}]
	Settings.gpUnlockedCards = ["gp_test_card_a"]
	gpEq(GPCodexProgress.gpPackHeadText("pump", [0, 1], gpEntries),
			I18n.gpTr("codex.pack_label") % [GPCodexProgress.gpCategoryLabel("pump"), 1, 2],
			"pack head counts collected per pack / 包头按包内已收计数")
	Settings.gpUnlockedCards = []
	gpEq(GPCodexProgress.gpCollectedOf(gpEntries), 2,
			"empty unlock list counts all collected / 空解锁清单计全收")
	# Restore. / 还原。
	Settings.gpUnlockedCards = gpSnap


func gpTestMilestonePackGroupRenders() -> void:
	# A milestone card groups under its own category with the i18n label (unknown keys would
	# fall back to the raw key — the pin proves the key exists).
	# 成就卡按自身类别分组并使用 i18n 标签（未知键会回退裸键 —— 本钉证明键存在）。
	var gpMilestone: Dictionary = _gpCard("gp_test_milestone_card")
	(gpMilestone["match"] as Array)[0] = {"category": "milestone"}
	gpMilestone["unlock_hint"] = {"zh": "完成行为解锁", "en": "Unlock by behavior"}
	var gpPack: GPKnowledgePack = GPKnowledgePack.gpFromDict({
		"schema_version": 1, "pack_name": "gp_test_pack", "cards": [gpMilestone]})
	gpCheck(gpPack.gpIsValid(), "milestone fixture pack is valid / 成就夹具包合法")
	var gpSnap: Array[String] = Settings.gpUnlockedCards.duplicate()
	Settings.gpUnlockedCards = []
	var gpWin: Window = GPKnowledgeCodex.gpBuild([gpPack] as Array[GPKnowledgePack],
			PackedStringArray())
	gpEq(_gpCountCards(gpWin), 1, "the milestone card renders on the board / 成就卡在看板渲染")
	gpCheck(_gpAnyLabelContains(gpWin, I18n.gpTr("codex.cat_milestone")),
			"the milestone pack head carries its i18n label / 成就包头携带 i18n 标签")
	gpWin.free()
	Settings.gpUnlockedCards = gpSnap
