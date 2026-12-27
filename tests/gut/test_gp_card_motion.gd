extends GutTest
# Copyright © 2026 Jonson Wang
# GUT-NATIVE pins for the codex card motion (ADR-55 batch 3A). GPGTest's SceneTree._initialize
# phase has NO ready tree (probe-proven, batch 3A), so the IN-TREE behavior — a live tween
# actually created and meta-tracked, the entrance stagger actually firing on tree_entered —
# can only be pinned here, where views are REALLY in the tree (lesson ⑤).
# 卡牌动效的 **GUT 原生钉**（ADR-55 批次 3A）。GPGTest 的 SceneTree._initialize 阶段
# **树永不就绪**（批次 3A 探针实证），故入树行为 —— tween 真被创建并被 meta 跟踪、入场
# 错峰真在 tree_entered 触发 —— 只能在此钉住：GUT 下视图**真实在树**（教训⑤）。

# In-tree apply creates exactly ONE meta-tracked tween; the steady state costs nothing.
# 入树 apply 创建恰一个被 meta 跟踪的 tween；稳态零成本。
func test_apply_tracks_single_tween_and_steady_state_is_free() -> void:
	var gpW: GPCodexCardWidget = GPCodexCardWidget.new()
	add_child_autofree(gpW)
	gpW.gpSetup({"id": "g1", "tier": "community", "title": {"zh": "泵", "en": "Pump"},
			"match": [{"category": "pump"}]}, "zh", false)
	GPCodexCardMotion.gpApplyCardState(gpW, true, false)
	assert_true(gpW.has_meta(GPCodexCardMotion.GP_META_TWEEN),
			"the live tween is meta-tracked / 活动 tween 被 meta 跟踪")
	assert_true(gpW.get_meta(GPCodexCardMotion.GP_META_TWEEN) is Tween,
			"the meta slot holds a Tween / meta 槽位存的是 Tween")
	# Re-apply while a tween lives: the old one is killed, the slot stays SINGLE.
	# 有活动 tween 时重复 apply：旧的被杀，槽位保持**唯一**。
	GPCodexCardMotion.gpApplyCardState(gpW, false, false)
	assert_true(gpW.has_meta(GPCodexCardMotion.GP_META_TWEEN),
			"re-apply keeps exactly one slot / 重复 apply 槽位仍唯一")
	# Steady state at target with the slot cleared: zero cost, no new tween.
	# 清槽后处于目标稳态：零成本，不再创建 tween。
	gpW.scale = Vector2.ONE
	gpW.remove_meta(GPCodexCardMotion.GP_META_TWEEN)
	GPCodexCardMotion.gpApplyCardState(gpW, false, false)
	assert_false(gpW.has_meta(GPCodexCardMotion.GP_META_TWEEN),
			"steady state costs nothing / 稳态零成本")


# The entrance stagger really FIRES on tree_entered: the card leaves its final pose for the
# stagger start (0.85) the moment the content root enters the tree.
# 入场错峰真在 tree_entered **触发**：内容根一入树，卡即离开终态进入错峰起点（0.85）。
func test_entrance_stagger_fires_on_tree_enter() -> void:
	var gpPack: GPKnowledgePack = GPKnowledgePack.gpFromDict({
		"schema_version": 1, "pack_name": "gp_gut_motion",
		"cards": [
			{"id": "g-a", "tier": "verified", "match": [{"category": "valve"}],
				"title": {"zh": "甲", "en": "A"}, "summary": {"zh": "s", "en": "s"},
				"principle": {"zh": "p", "en": "p"}, "author": "t", "license": "MIT", "rev": "1"},
		]})
	assert_true(gpPack.gpIsValid(), "the fixture pack is valid / 夹具卡包合法")
	var gpPrev: Array[String] = Settings.gpUnlockedCards
	Settings.gpUnlockedCards = []
	var gpContent: Control = GPKnowledgeCodex.gpBuildContent(
			[gpPack] as Array[GPKnowledgePack], PackedStringArray())
	autofree(gpContent)
	var gpCard: GPCodexCardWidget = _gpFirstCard(gpContent)
	assert_ne(gpCard, null, "the board builds a card / 看板构建出卡")
	if gpCard == null:
		Settings.gpUnlockedCards = gpPrev
		return
	assert_eq(gpCard.scale, Vector2.ONE,
			"before the tree the card IS its final state / 入树前卡**就是**终态")
	add_child(gpContent)
	# The stagger fires ONE DEFERRED HOP after tree_entered (the signal instant is
	# mid-propagation). Frame order around process_frame varies — pin the durable EVIDENCE:
	# within a couple of frames the entrance tween is live and meta-tracked.
	# 错峰在 tree_entered 后**延迟一跳**触发（信号瞬间尚在传播中）。process_frame 前后的帧序
	# 不定 —— 钉**持久证据**：几帧之内入场 tween 已存活并被 meta 跟踪。
	await get_tree().process_frame
	await get_tree().process_frame
	assert_true(gpCard.has_meta(GPCodexCardMotion.GP_META_TWEEN),
			"entering the tree starts the stagger tween / 入树即起错峰 tween")
	Settings.gpUnlockedCards = gpPrev


# The start pose itself is set SYNCHRONOUSLY when gpPlayEntrance runs in-tree: pin it without
# any frame dependency by calling the authority directly.
# 起跑姿态本身在 gpPlayEntrance 在树运行时**同步**设置：直调动效权威，钉住它，零帧依赖。
func test_play_entrance_sets_start_pose_sync() -> void:
	var gpW: GPCodexCardWidget = GPCodexCardWidget.new()
	add_child_autofree(gpW)
	gpW.gpSetup({"id": "g2", "tier": "community", "title": {"zh": "泵", "en": "Pump"},
			"match": [{"category": "pump"}]}, "zh", false)
	var gpGroups: Array = [[gpW]]
	GPCodexCardMotion.gpPlayEntrance(gpGroups)
	assert_eq(gpW.scale, Vector2.ONE * GPCodexCardMotion.GP_ENTRANCE_FROM,
			"the start pose is 0.85 / 起跑姿态 0.85")
	assert_eq(gpW.modulate.a, 0.0, "the entrance starts from transparent / 入场自透明起步")
	assert_true(gpW.has_meta(GPCodexCardMotion.GP_META_TWEEN),
			"the entrance tween is live / 入场 tween 已存活")


func _gpFirstCard(gpNode: Node) -> GPCodexCardWidget:
	if gpNode is GPCodexCardWidget:
		return gpNode as GPCodexCardWidget
	for gpC in gpNode.get_children():
		var gpFound: GPCodexCardWidget = _gpFirstCard(gpC)
		if gpFound != null:
			return gpFound
	return null
