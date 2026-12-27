extends GutTest
# Copyright © 2026 Jonson Wang
# GUT-NATIVE pins for the codex card CELEBRATION (ADR-55 batch 3C) — the in-tree behavior
# (a celebration really flips + dissolves + bursts, hover/sheen politely decline mid-window,
# the builder's gpNewIds really reach the board) can only be pinned here, where views are
# REALLY in the tree (lesson ⑤ — the same two-gate split as batches 3A/3B).
# 卡牌**庆祝**的 GUT 原生钉（ADR-55 批次 3C）—— 入树行为（庆祝真的翻转 + 溶解 + 迸发、
# 悬停/流光在窗口中段礼貌让位、构建器的 gpNewIds 真达看板）只能在**真实在树**的这里钉住
#（教训⑤ —— 与 3A/3B 同一「两门分工」）。


# The celebration ignites (reveal material + ONE tracked tween), hover/sheen decline
# mid-window, and the landing strips everything.
# 庆祝点火（揭示材质 + 恰一个被跟踪 tween），窗口中段悬停/流光让位，落卡全剥离。
func test_celebration_runs_and_lands() -> void:
	var gpW: GPCodexCardWidget = GPCodexCardWidget.new()
	add_child_autofree(gpW)
	gpW.gpSetup({"id": "gc1", "tier": "community", "title": {"zh": "泵", "en": "Pump"},
			"match": [{"category": "pump"}]}, "zh", false)
	GPCodexCardMotion.gpPlayCelebration(gpW, 0.0, true)
	assert_true(gpW.material is ShaderMaterial,
			"the celebration wears the reveal material / 庆祝穿揭示材质")
	assert_eq(str(gpW.get_meta(GPCodexCardMaterials.GP_META_MAT_KIND)),
			GPCodexCardMaterials.GP_KIND_REVEAL,
			"the material kind is reveal / 材质种类是 reveal")
	assert_true(gpW.has_meta(GPCodexCardMotion.GP_META_TWEEN),
			"the celebration tween is tracked / 庆祝 tween 被跟踪")
	# A hover landing MID-CELEBRATION must not steal the face — sheen AND scale decline,
	# the dissolve driver survives untouched.
	# 庆祝中途落下的悬停绝不抢走卡面 —— 流光与 scale **双双**让位，溶解驱动原样存活。
	var gpMatBefore: Material = gpW.material
	GPCodexCardMaterials.gpApplySheen(gpW, true)
	assert_eq(gpW.material, gpMatBefore,
			"a mid-celebration sheen declines / 庆祝中的流光让位")
	GPCodexCardMotion.gpApplyCardState(gpW, true, false)
	assert_eq(gpW.material, gpMatBefore,
			"a mid-celebration hover declines / 庆祝中的悬停让位")
	# Landing: material stripped, slot released, the flip ends at scale 1.
	# 落卡：材质剥离、槽位释放、翻转终在 scale 1。
	await get_tree().create_timer(1.0).timeout
	assert_null(gpW.material, "the landing strips the material / 落卡剥离材质")
	assert_false(gpW.has_meta(GPCodexCardMotion.GP_META_TWEEN),
			"the tween slot is released / tween 槽位已释放")
	assert_almost_eq(gpW.scale.x, 1.0, 0.001,
			"the card lands back at scale 1 / 卡落回 scale 1")


# The builder's gpNewIds REALLY reach the board: the named card celebrates INSTEAD of the
# plain entrance; the other card rides the entrance; the landing spawns the stardust.
# 构建器的 gpNewIds **真达**看板：被点名的卡以庆祝**替代**普通入场；另一卡走入场；
# 落卡时星尘迸发。
func test_builder_celebrates_newly_unlocked() -> void:
	var gpPack: GPKnowledgePack = GPKnowledgePack.gpFromDict({
		"schema_version": 1, "pack_name": "gp_gut_celebrate",
		"cards": [
			{"id": "gc-a", "tier": "verified", "match": [{"category": "valve"}],
				"title": {"zh": "甲", "en": "A"}, "summary": {"zh": "s", "en": "s"},
				"principle": {"zh": "p", "en": "p"}, "author": "t", "license": "MIT", "rev": "1"},
			{"id": "gc-b", "tier": "community", "match": [{"category": "pump"}],
				"title": {"zh": "乙", "en": "B"}, "summary": {"zh": "s", "en": "s"},
				"principle": {"zh": "p", "en": "p"}, "author": "t", "license": "MIT", "rev": "1"},
		]})
	assert_true(gpPack.gpIsValid(), "the fixture pack is valid / 夹具卡包合法")
	var gpPrev: Array[String] = Settings.gpUnlockedCards
	Settings.gpUnlockedCards = ["gc-a"]
	var gpContent: Control = GPKnowledgeCodex.gpBuildContent(
			[gpPack] as Array[GPKnowledgePack], PackedStringArray(), "", null,
			PackedStringArray(["gc-a"]))
	autofree(gpContent)
	var gpCel: GPCodexCardWidget = null
	var gpOther: GPCodexCardWidget = null
	for gpW in _gpAllCards(gpContent):
		if (gpW as GPCodexCardWidget).gpCardId == "gc-a":
			gpCel = gpW
		else:
			gpOther = gpW
	assert_ne(gpCel, null, "the celebrating card built / 庆祝卡已构建")
	assert_ne(gpOther, null, "the other card built / 另一卡已构建")
	assert_true(gpCel.gpCelebrate, "the newly unlocked card is flagged / 新解锁卡被打标")
	assert_false(gpOther.gpCelebrate, "no other card celebrates / 其余卡不庆祝")
	add_child(gpContent)
	# A few deferred hops in: the celebrating card WEARS the reveal; the other card rides
	# the plain entrance (a live tween, no material).
	# 数跳之后：庆祝卡**穿**揭示材质；另一卡走普通入场（活动 tween、无材质）。
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	assert_eq(str(gpCel.get_meta(GPCodexCardMaterials.GP_META_MAT_KIND)),
			GPCodexCardMaterials.GP_KIND_REVEAL,
			"the celebrating card is dissolving / 庆祝卡正在溶解")
	assert_true(gpOther.has_meta(GPCodexCardMotion.GP_META_TWEEN),
			"the other card rides the entrance / 另一卡走入场")
	# gc-b is LOCKED — its face is the constant grain (batch 3B), never the reveal.
	# gc-b 是**锁卡** —— 其卡面是常驻灰噪（批次 3B），绝非揭示。
	assert_eq(str(gpOther.get_meta(GPCodexCardMaterials.GP_META_MAT_KIND)),
			GPCodexCardMaterials.GP_KIND_LOCKED,
			"the entrance card wears the grain, never reveal / 入场卡穿灰噪，绝非揭示")
	# Landing: the material is stripped AND the stardust child exists (the burst fired at
	# the flip landing).
	# 落卡：材质已剥离，且星尘子节点存在（翻转落卡时已迸发）。
	await get_tree().create_timer(0.8).timeout
	assert_null(gpCel.material, "the celebration lands clean / 庆祝干净落卡")
	var gpStardust: GPUParticles2D = null
	for gpC in gpCel.get_children():
		if gpC is GPUParticles2D:
			gpStardust = gpC as GPUParticles2D
	assert_ne(gpStardust, null, "the stardust burst spawned / 星尘已迸发")
	if gpStardust != null:
		assert_true(gpStardust.emitting, "the burst is live / 迸发进行中")
	Settings.gpUnlockedCards = gpPrev


func _gpAllCards(gpNode: Node) -> Array[GPCodexCardWidget]:
	var gpOut: Array[GPCodexCardWidget] = []
	if gpNode is GPCodexCardWidget:
		gpOut.append(gpNode as GPCodexCardWidget)
	for gpC in gpNode.get_children():
		gpOut.append_array(_gpAllCards(gpC as Node))
	return gpOut
