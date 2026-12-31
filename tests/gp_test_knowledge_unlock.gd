extends "res://tests/gp_test.gd"
# Copyright © 2026 Jonson Wang
# ADR-54 batch C: placement-to-unlock pipeline + builtin pack + narrow funnels.
# ADR-54 批次 C：「放置→解锁」管线 + 内置卡包 + 窄命令漏斗。
#
# Test policy / 测试策略：
# - Resolution pins use SYNTHETIC packs (decoupled from shipped card content).
#   解析钉使用**合成**卡包（与随包卡内容解耦）。
# - The builtin pack is pinned for VALIDITY + PRESENCE only (its content evolves).
#   内置卡包只钉**合法性 + 在场**（内容会演化）。
# - The real gpDo funnel is exercised with the FIRST default library def (id-agnostic).
#   真实 gpDo 汇接点用库中**首个**默认图元（与具体 id 无关）。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

const GP_TMP_DIR: String = "user://gp_test_knowledge_unlock"
const GP_TMP_PACK: String = "user://gp_test_knowledge_unlock/synthetic.json"

# Listener doubles for the funnel test (no lambda captures — R7 discipline).
# 汇接点测试的监听替身（不用 lambda 捕获 —— R7 纪律）。
var _gpTestPacks: Array = []
var _gpLastPayload: Dictionary = {}


func _gpCleanup() -> void:
	GPCommandStack.gpClearAppliedListeners()
	GPSymbolLibrary.gpClearPackStore()
	DirAccess.make_dir_recursive_absolute(GP_TMP_DIR)
	var gpDir: DirAccess = DirAccess.open(GP_TMP_DIR)
	if gpDir != null:
		for gpF in gpDir.get_files():
			gpDir.remove(gpF)


# ---------------------------------------------------------------------------
# builtin pack / 内置卡包
# ---------------------------------------------------------------------------

func gpTestBuiltinPackValidatesClean() -> void:
	var gpPack: GPKnowledgePack = GPKnowledgePack.gpFromDict(GPKnowledgePackCore.gpPackDict())
	gpEq(gpPack.gpIsValid(), true,
		"builtin core pack must validate with zero errors / 内置核心包必须零错误通过校验")
	if gpPack.gpErrors.size() > 0:
		gpCheck(false, "builtin pack first error: %s" % gpPack.gpErrors[0])
	gpCheck(gpPack.gpCardIds().size() >= 6,
		"builtin pack carries >= 6 cards / 内置包至少 6 张卡")


func gpTestCollectAllIncludesBuiltin() -> void:
	var gpReport: Dictionary = GPKnowledgeStore.gpCollectAll()
	var gpPacks: Array = gpReport.get("packs", []) as Array
	var gpFound: bool = false
	for gpP in gpPacks:
		if gpP is GPKnowledgePack and str((gpP as GPKnowledgePack).gpPackName()) == "core":
			gpFound = true
	gpCheck(gpFound,
		"gpCollectAll must surface the builtin core pack / 聚合结果必须包含内置核心包")


func gpTestPackDictIsDeepCopy() -> void:
	var gpA: Dictionary = GPKnowledgePackCore.gpPackDict()
	var gpB: Dictionary = GPKnowledgePackCore.gpPackDict()
	gpA["pack_name"] = "poisoned"
	gpEq(str(gpB["pack_name"]), "core",
		"each gpPackDict call returns a fresh copy / 每次调用返回全新拷贝")


# ---------------------------------------------------------------------------
# payload builder / 载荷构建
# ---------------------------------------------------------------------------

func gpTestPayloadForNodeNullAndUnknownDef() -> void:
	gpCheck(GPKnowledgeUnlockService.gpPayloadForNode(null).is_empty(),
		"null node -> empty payload / 空节点 -> 空载荷")
	var gpNode: GPPIDNode = GPPIDNode.new()
	gpNode.gpSymbolId = "definitely_not_a_symbol"
	gpCheck(GPKnowledgeUnlockService.gpPayloadForNode(gpNode).is_empty(),
		"unknown symbol id -> empty payload (silent) / 未知符号 id -> 空载荷（静默）")


func gpTestPayloadForNodeRealDefFields() -> void:
	var gpDefs: Array[GPSymbolDef] = GPSymbolLibrary.gpDefaultDefs()
	if gpDefs.is_empty():
		gpCheck(false, "no default defs in library / 库中无默认图元")
		return
	var gpDef: GPSymbolDef = gpDefs[0]
	var gpNode: GPPIDNode = GPPIDNode.new()
	gpNode.gpInstanceId = "inst-001"
	gpNode.gpSymbolId = gpDef.gpId
	var gpPayload: Dictionary = GPKnowledgeUnlockService.gpPayloadForNode(gpNode)
	gpEq(str(gpPayload.get("node_id", "")), "inst-001",
		"payload node_id = instance id / 载荷 node_id = 实例 id")
	gpEq(str(gpPayload.get("symbol_id", "")), gpDef.gpId,
		"payload symbol_id mirrors the def / 载荷 symbol_id 与定义一致")
	gpEq(str(gpPayload.get("category", "")), gpDef.gpCategory,
		"payload category mirrors the def / 载荷 category 与定义一致")
	gpEq(str(gpPayload.get("display_name", "")), gpDef.gpDisplayName,
		"payload display_name mirrors the def / 载荷 display_name 与定义一致")


func gpTestPayloadForNodeInstanceOverrideWins() -> void:
	var gpDefs: Array[GPSymbolDef] = GPSymbolLibrary.gpDefaultDefs()
	if gpDefs.is_empty():
		gpCheck(false, "no default defs in library / 库中无默认图元")
		return
	var gpDef: GPSymbolDef = gpDefs[0]
	gpDef.gpKnowledge = "k-def-side"
	var gpNode: GPPIDNode = GPPIDNode.new()
	gpNode.gpSymbolId = gpDef.gpId
	gpNode.gpProps = {"knowledge": "k-instance-side"}
	var gpPayload: Dictionary = GPKnowledgeUnlockService.gpPayloadForNode(gpNode)
	gpEq(str(gpPayload.get("knowledge", "")), "k-instance-side",
		"instance knowledge override beats def binding / 实例覆盖优先于 def 绑定")
	gpDef.gpKnowledge = ""
	gpNode.gpProps = {}
	var gpPayload2: Dictionary = GPKnowledgeUnlockService.gpPayloadForNode(gpNode)
	gpCheck(gpPayload2.has("knowledge") == false,
		"no binding anywhere -> no knowledge key / 两处都无绑定 -> 无 knowledge 键")


# ---------------------------------------------------------------------------
# resolution / 解析
# ---------------------------------------------------------------------------

func _gpSynthPack(gpCards: Array) -> GPKnowledgePack:
	return GPKnowledgePack.gpFromDict({
		"schema_version": 1,
		"pack_name": "synthetic",
		"cards": gpCards,
	})


func gpTestResolvePayloadSyntheticRules() -> void:
	var gpPack: GPKnowledgePack = _gpSynthPack([
		{"id": "s-1", "tier": "verified", "match": [{"category": "valve"}],
			"title": {"zh": "阀", "en": "V"}, "summary": {"zh": "s", "en": "s"},
			"principle": {"zh": "p", "en": "p"}, "author": "t", "license": "MIT", "rev": "1"},
		{"id": "s-2", "tier": "community", "match": [{"display_name": "球阀"}],
			"title": {"zh": "球阀", "en": "B"}, "summary": {"zh": "s", "en": "s"},
			"principle": {"zh": "p", "en": "p"}, "author": "t", "license": "MIT", "rev": "1"},
	])
	var gpPayload: Dictionary = {"category": "valve", "display_name": "球阀"}
	gpEq(GPKnowledgeUnlockService.gpResolvePayload(gpPayload, [gpPack]), "s-2",
		"exact rank beats category rank (s-2 exact wins) / 精确秩压过类别秩（s-2 胜出）")


func gpTestResolvePayloadExplicitBinding() -> void:
	var gpPack: GPKnowledgePack = _gpSynthPack([
		{"id": "s-1", "tier": "verified", "match": [{"category": "valve"}],
			"title": {"zh": "阀", "en": "V"}, "summary": {"zh": "s", "en": "s"},
			"principle": {"zh": "p", "en": "p"}, "author": "t", "license": "MIT", "rev": "1"},
	])
	var gpPayload: Dictionary = {"category": "pump", "display_name": "泵", "knowledge": "s-1"}
	gpEq(GPKnowledgeUnlockService.gpResolvePayload(gpPayload, [gpPack]), "s-1",
		"explicit binding wins over mismatched rules / 显式绑定压过不匹配的规则")
	var gpDangling: Dictionary = {"category": "pump", "display_name": "泵", "knowledge": "s-gone"}
	gpEq(GPKnowledgeUnlockService.gpResolvePayload(gpDangling, [gpPack]), "",
		"dangling explicit ref degrades to rules, rules miss -> empty / 悬空引用降级规则，未中 -> 空")


# ---------------------------------------------------------------------------
# command stack funnel / 命令栈汇接点
# ---------------------------------------------------------------------------

func gpTestListenerRegistrySemantics() -> void:
	GPCommandStack.gpClearAppliedListeners()
	var gpFnA: Callable = Callable(self, "_gpNoop")
	var gpFnB: Callable = Callable(self, "_gpOnApplied")
	gpEq(GPCommandStack.gpAddAppliedListener(gpFnA), true,
		"first registration succeeds / 首次注册成功")
	gpEq(GPCommandStack.gpAddAppliedListener(gpFnA), false,
		"duplicate registration refused / 重复注册被拒")
	gpEq(GPCommandStack.gpRemoveAppliedListener(gpFnB), false,
		"unregistering an absent listener fails / 注销不存在的监听器返回失败")
	gpEq(GPCommandStack.gpRemoveAppliedListener(gpFnA), true,
		"unregistering a present listener succeeds / 注销存在的监听器成功")
	GPCommandStack.gpClearAppliedListeners()


func _gpNoop() -> void:
	pass


func gpTestRealGpDoFiresListenerAndResolves() -> void:
	_gpCleanup()
	var gpDefs: Array[GPSymbolDef] = GPSymbolLibrary.gpDefaultDefs()
	if gpDefs.is_empty():
		gpCheck(false, "no default defs in library / 库中无默认图元")
		return
	# Craft a synthetic card that EXACTLY matches the first default def's display name.
	# 构造一张**精确**匹配首个默认图元显示名的合成卡。
	var gpDef: GPSymbolDef = gpDefs[0]
	var gpCard: Dictionary = {
		"id": "s-exact", "tier": "verified",
		"match": [{"display_name": gpDef.gpDisplayName}],
		"title": {"zh": "t", "en": "t"}, "summary": {"zh": "s", "en": "s"},
		"principle": {"zh": "p", "en": "p"}, "author": "t", "license": "MIT", "rev": "1",
	}
	var gpPack: GPKnowledgePack = _gpSynthPack([gpCard])
	_gpTestPacks = [gpPack]
	GPCommandStack.gpAddAppliedListener(_gpOnApplied)
	var gpCtx: GPCommandContext = GPCommandContext.new()
	gpCtx.gpGraph = GPPIDGraph.new()
	gpCtx.gpIds = GPIdGen.new()
	var gpStack: GPCommandStack = GPCommandStack.new()
	var gpCmd: GPAddNodeCommand = GPAddNodeCommand.new(gpDef.gpId, Vector2.ZERO, "")
	gpCheck(gpStack.gpDo(gpCmd, gpCtx),
		"a real add-node command applies through the funnel / 真实建元命令经汇接点成功应用")
	gpCheck(str(_gpLastPayload.get("node_id", "")) != "",
		"listener received the frozen payload with node_id / 监听器收到含 node_id 的冻结载荷")
	gpEq(str(_gpLastPayload.get("card_id", "")), "s-exact",
		"payload resolved to the synthetic exact card / 载荷解析到合成精确卡")
	# A non-placement label must not produce a payload. / 非放置标签不得产生载荷。
	_gpLastPayload = {}
	var gpFake: GPFakeNonPlacementCommand = GPFakeNonPlacementCommand.new()
	gpStack.gpDo(gpFake, gpCtx)
	gpCheck(_gpLastPayload.is_empty(),
		"non-placement commands never reach the payload / 非放置命令不产生载荷")
	GPCommandStack.gpClearAppliedListeners()
	_gpTestPacks = []
	_gpLastPayload = {}
	var gpDir: DirAccess = DirAccess.open(GP_TMP_DIR)
	if gpDir != null and gpDir.file_exists("synthetic.json"):
		gpDir.remove("synthetic.json")


func _gpOnApplied(gpCmd: GPCommand, gpCtx: GPCommandContext) -> void:
	var gpPayload: Dictionary = GPKnowledgeUnlockService.gpOnCommandApplied(gpCmd, gpCtx)
	if gpPayload.is_empty():
		_gpLastPayload = {}
		return
	gpPayload["card_id"] = GPKnowledgeUnlockService.gpResolvePayload(gpPayload, _gpTestPacks)
	_gpLastPayload = gpPayload


# ---------------------------------------------------------------------------
# settings JSON round trip / 设置 JSON 往返
# ---------------------------------------------------------------------------

func gpTestSettingsJsonListParsing() -> void:
	gpEq(Settings._gpFromJsonList("[\"a\",\"b\"]").size(), 2,
		"two ids parse / 两个 id 解析成功")
	gpEq(Settings._gpFromJsonList("not json").size(), 0,
		"corrupt value degrades to empty / 损坏值降级为空表")
	gpEq(Settings._gpFromJsonList("[1,2]").size(), 0,
		"non-string array degrades to empty / 非字符串数组降级为空表")
	gpEq(Settings._gpFromJsonList("[]").size(), 0,
		"empty array stays empty / 空数组仍为空")


# ---------------------------------------------------------------------------
# codex presentation pins / 图鉴呈现钉
# ---------------------------------------------------------------------------

func gpTestTierGemEncoding() -> void:
	gpEq(GPKnowledgeCodex.gpTierGem("verified"), "◆",
		"verified gem is solid / 认证宝石为实心")
	gpEq(GPKnowledgeCodex.gpTierGem("community"), "◇",
		"community gem is hollow / 社区宝石为空心")
	var gpCard: Dictionary = {"tier": "verified", "match": [{"category": "valve"}]}
	var gpBB: String = GPKnowledgeCodex.gpDetailBB(gpCard, "zh")
	gpCheck(gpBB.contains("◆"),
		"detail identity line carries the gem / 详情身份行携带宝石字形")


func gpTestCodexBuildPreselectsCard() -> void:
	var gpPack: GPKnowledgePack = _gpSynthPack([
		{"id": "s-a", "tier": "verified", "match": [{"category": "valve"}],
			"title": {"zh": "甲", "en": "A"}, "summary": {"zh": "s", "en": "s"},
			"principle": {"zh": "p", "en": "p"}, "author": "t", "license": "MIT", "rev": "1"},
		{"id": "s-b", "tier": "community", "match": [{"category": "pump"}],
			"title": {"zh": "乙", "en": "B"}, "summary": {"zh": "s", "en": "s"},
			"principle": {"zh": "p", "en": "p"}, "author": "t", "license": "MIT", "rev": "1"},
	])
	var gpPacks: Array[GPKnowledgePack] = [gpPack]
	var gpWin: Window = GPKnowledgeCodex.gpBuild(gpPacks, PackedStringArray(), "s-b")
	var gpSel: GPCodexCardWidget = _gpFindSelectedCard(gpWin)
	if gpSel == null:
		gpCheck(false, "codex window carries a selected card / 图鉴窗口含选中卡")
		gpWin.free()
		return
	gpEq(gpSel.gpCardId, "s-b", "preselect lands on card s-b / 预选落在卡 s-b")
	gpWin.free()
	var gpWin2: Window = GPKnowledgeCodex.gpBuild(gpPacks, PackedStringArray(), "")
	var gpSel2: GPCodexCardWidget = _gpFindSelectedCard(gpWin2)
	gpCheck(gpSel2 != null and gpSel2.gpCardId == "s-a",
		"no preselect id -> first card / 无预选 id -> 第一张卡")
	gpWin2.free()


# Find the SELECTED card widget inside the built window (depth-first).
# 在构建出的窗口内深度优先找**选中**的卡牌控件。
func _gpFindSelectedCard(gpRoot: Node) -> GPCodexCardWidget:
	if gpRoot is GPCodexCardWidget and (gpRoot as GPCodexCardWidget).gpSelected:
		return gpRoot as GPCodexCardWidget
	for gpC in gpRoot.get_children():
		var gpFound: GPCodexCardWidget = _gpFindSelectedCard(gpC)
		if gpFound != null:
			return gpFound
	return null


# A minimal non-placement command for the funnel guard. / 汇接点护栏用的最小非放置命令。
class GPFakeNonPlacementCommand extends GPCommand:
	func _init() -> void:
		gpLabel = "not_a_placement"
	func gpExecute(_gpCtx: GPCommandContext) -> bool:
		return true
	func gpUndo(_gpCtx: GPCommandContext) -> void:
		pass


func gpTestPanelLockedBB() -> void:
	# The locked face shows the TITLE + tier gem, but NEVER the summary/principle body.
	# 锁态卡面显示**标题** + tier 宝石，但绝不泄漏正文（summary/principle）。
	var gpCard: Dictionary = {"id": "s-a", "tier": "verified",
		"title": {"zh": "安全阀", "en": "PSV"}, "summary": {"zh": "机密摘要", "en": "s"},
		"principle": {"zh": "机密原理", "en": "p"}}
	var gpBB: String = GPKnowledgeCardPanel.gpLockedBB(gpCard, "zh")
	gpCheck(gpBB.contains("安全阀"), "locked face shows the title / 锁态显示标题")
	gpCheck(gpBB.contains("◆"), "locked face shows the tier gem / 锁态显示 tier 宝石")
	gpCheck(not gpBB.contains("机密"), "locked face hides the body / 锁态隐藏正文")
	gpCheck(gpBB.contains(I18n.gpTr("codex.panel_locked_hint")),
		"locked face carries the unlock hint / 锁态携带解锁提示")
	# W20 stage 1: a card's OWN unlock_hint wins over the generic placement hint (milestone
	# cards unlock by behavior, not placement).
	# W20 阶段 1：卡自带的 unlock_hint 胜过通用放置提示（成就卡靠行为解锁，而非放置）。
	var gpMilestone: Dictionary = {"id": "m-1", "tier": "verified",
		"title": {"zh": "首存", "en": "First Save"},
		"summary": {"zh": "s", "en": "s"}, "principle": {"zh": "p", "en": "p"},
		"unlock_hint": {"zh": "首次保存后解锁", "en": "Unlocks after first save"}}
	var gpHintBB: String = GPKnowledgeCardPanel.gpLockedBB(gpMilestone, "zh")
	gpCheck(gpHintBB.contains("首次保存后解锁"),
		"unlock_hint overrides the generic hint / unlock_hint 覆盖通用提示")
	gpCheck(not gpHintBB.contains(I18n.gpTr("codex.panel_locked_hint")),
		"generic hint absent when unlock_hint present / 有 unlock_hint 时无通用提示")


# ---------------------------------------------------------------------------
# W20 stage 1: milestone unlock loop / W20 阶段 1：里程碑解锁闭环
# ---------------------------------------------------------------------------

func gpTestMilestoneCardIdsExistInBuiltinPack() -> void:
	var gpPack: GPKnowledgePack = GPKnowledgePack.gpFromDict(GPKnowledgePackCore.gpPackDict())
	for gpM: String in GPKnowledgeMilestones.GP_MILESTONE_CARDS.keys():
		var gpCardId: String = GPKnowledgeMilestones.gpCardIdFor(gpM)
		gpCheck(gpCardId != "" and gpPack.gpCardById(gpCardId) != {},
			"milestone %s maps to a builtin card / 里程碑 %s 映射到内置卡" % [gpM, gpM])


func gpTestMilestoneCardsNeverMatchRealDefs() -> void:
	# The milestone cards' ONLY match category is "milestone" — no shipped def carries it, so
	# the placement funnel can never unlock them (behavior is the only path).
	# 成就卡的唯一匹配类别是 "milestone" —— 随包 def 无一携带，放置漏斗永远解锁不了
	#（行为是唯一路径）。
	var gpAll: Array = GPKnowledgePack.gpFromDict(
			GPKnowledgePackCore.gpPackDict()).gpCards()
	var gpCards: Array = []
	for gpC in gpAll:
		if str((gpC as Dictionary).get("id", "")).begins_with("k-core-milestone"):
			gpCards.append(gpC)
	for gpD in GPSymbolLibrary.gpDefaultDefs():
		var gpPayload: Dictionary = {"category": str(gpD.gpCategory),
				"display_name": str(gpD.gpDisplayName)}
		gpEq(GPKnowledgePack.gpResolveCardId(gpPayload, gpCards), "",
			"placement never resolves a milestone card / 放置永不解析到成就卡")


func gpTestMilestoneUnlockIdempotent() -> void:
	# Snapshot + restore: gpUnlock persists via Settings.gpSave(), so the test MUST restore
	# the user's real collection afterwards (no test residue in settings.cfg).
	# 快照 + 还原：gpUnlock 经 Settings.gpSave() 持久化，测试后**必须**还原用户真实收集
	#（settings.cfg 零测试残留）。
	var gpSnapUnlocked: Array[String] = Settings.gpUnlockedCards.duplicate()
	var gpSnapUnseen: Array[String] = Settings.gpCodexUnseen.duplicate()
	var gpCardId: String = GPKnowledgeMilestones.gpCardIdFor(
			GPKnowledgeMilestones.GP_M_SAVE)
	if Settings.gpUnlockedCards.has(gpCardId):
		Settings.gpUnlockedCards.erase(gpCardId)
	GPKnowledgeMilestones.gpUnlock(GPKnowledgeMilestones.GP_M_SAVE)
	gpCheck(Settings.gpUnlockedCards.has(gpCardId),
		"first save milestone unlocks its card / 首存里程碑解锁其卡")
	gpCheck(Settings.gpCodexUnseen.has(gpCardId),
		"milestone unlock marks the card unseen / 里程碑解锁同时标记未读")
	var gpCountAfterFirst: int = Settings.gpUnlockedCards.count(gpCardId)
	GPKnowledgeMilestones.gpUnlock(GPKnowledgeMilestones.GP_M_SAVE)
	gpEq(Settings.gpUnlockedCards.count(gpCardId), gpCountAfterFirst,
		"refiring the milestone is a no-op / 重复触发里程碑为无操作")
	# Unknown milestone: silent no-op on BOTH state lists.
	# 未知里程碑：两个状态清单都是静默无操作。
	var gpSizeU: int = Settings.gpUnlockedCards.size()
	var gpSizeS: int = Settings.gpCodexUnseen.size()
	GPKnowledgeMilestones.gpUnlock("definitely_not_a_milestone")
	gpEq(Settings.gpUnlockedCards.size(), gpSizeU, "unknown milestone: no unlock / 未知里程碑：不解锁")
	gpEq(Settings.gpCodexUnseen.size(), gpSizeS, "unknown milestone: no unseen / 未知里程碑：不标未读")
	# Restore the user's real collection state. / 还原用户真实收集状态。
	Settings.gpUnlockedCards = gpSnapUnlocked
	Settings.gpCodexUnseen = gpSnapUnseen
	Settings.gpSave()


func gpTestBuiltinArchetypePins() -> void:
	# The builtin pack's archetype wiring: explicit fields WIN over the category map, and an
	# explicit UNREGISTERED declaration is the honest blank (never a borrowed fake animation).
	# 内置包的原型接线：显式字段**恒优先**于类别映射，显式**未注册**声明 = 诚实空白
	#（绝不借假动画）。
	var gpPack: GPKnowledgePack = GPKnowledgePack.gpFromDict(GPKnowledgePackCore.gpPackDict())
	gpEq(GPCodexAnimArchetypes.gpArchetypeForCard(
			gpPack.gpCardById("k-core-check-valve")), GPCodexAnimArchetypes.GP_CHECK,
		"check valve card rides the CHECK archetype / 止回阀卡走 check 原型（非类别映射的 gate）")
	gpEq(GPCodexAnimArchetypes.gpArchetypeForCard(
			gpPack.gpCardById("k-core-centrifugal-pump")), GPCodexAnimArchetypes.GP_PUMP,
		"centrifugal pump card rides the PUMP archetype / 离心泵卡走 pump 原型")
	gpEq(GPCodexAnimArchetypes.gpArchetypeForCard(
			gpPack.gpCardById("k-core-reciprocating-pump")), "",
		"reciprocating pump: explicit unregistered archetype = honest blank / 往复泵：显式未注册原型 = 诚实空白")
	# The new symbol cards must resolve against their REAL shipped defs (the collection loop
	# is only real when the match rules hit the shipped library).
	# 新符号卡必须能对**真实随包 def** 解析（匹配规则命中随包库，收集闭环才算真）。
	for gpPair: Array in [["k-core-globe-valve", "截止阀"], ["k-core-butterfly-valve", "蝶阀"],
			["k-core-floating-head-exchanger", "浮头式管束换热器"],
			["k-core-plate-exchanger", "板式换热器"], ["k-core-reciprocating-pump", "往复泵"]]:
		var gpPayload: Dictionary = {"category": "general", "display_name": str(gpPair[1])}
		gpEq(GPKnowledgePack.gpResolveCardId(gpPayload, gpPack.gpCards()), str(gpPair[0]),
			"%s resolves from its shipped display name / %s 按随包显示名解析" % [gpPair[0], gpPair[1]])
