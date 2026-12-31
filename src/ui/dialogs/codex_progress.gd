class_name GPCodexProgress
extends RefCounted
# Copyright © 2026 Jonson Wang
# Completion display for the knowledge codex board (W20 stage 1, ADR-54 red lines kept).
# The codex shows collection PROGRESS — overall "collected / total" under the count head and
# per-pack "collected / total" on each pack head — plus ONE incentive hint while the
# collection is incomplete. No gacha, no rarity: progress counts PROFESSIONAL CARDS, and the
# milestone (behavior) cards count exactly like placement cards.
# 知识图鉴看板的**完成度**展示（W20 阶段 1，ADR-54 红线全部保留）。图鉴展示收集**进度**
# —— 计数行下的总进度与每个包头上的包内进度 —— 收集未满时给**一条**收集激励提示。不做
# 抽卡、无稀有度：进度数的是**专业卡**，成就卡（行为解锁）与放置卡同权计数。
#
# THE EXISTING HONESTY SEMANTICS ARE PRESERVED / 既有诚实语义原样保留：
# An EMPTY unlock list renders every card collected (the builder's new-user honesty ruling,
# ADR-55 2A) — the progress counters follow the SAME rule, so the numbers can never disagree
# with the card faces. 空解锁清单按「全部已收集」渲染（构建器的新手诚实裁定，ADR-55 2A）
# —— 进度计数走**同一**规则，数字与卡面永远不打架。
#
# PURE STATIC (no Node state): both functions are string/child factories, headless-testable.
# 纯静态（零 Node 状态）：两个函数都是字符串 / 子节点工厂，headless 可测。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# The localized label of a match category; an unknown key falls back to the KEY ITSELF
# (honest — never a made-up name for a category we do not know). Moved here from the codex
# builder (W20 stage 1): the pack heads now live beside the progress authority they feed.
# 匹配类别的本地化标签；未知键回退为**键名本身**（诚实 —— 绝不给我们不认识的类别编名字）。
# 自图鉴构建器迁入（W20 阶段 1）：包头文本与喂给它的进度权威同邻而居。
static func gpCategoryLabel(gpCat: String) -> String:
	return I18n.gpTr("codex.cat_%s" % gpCat, gpCat)


# How many of the given pack's cards (indices into gpEntries) are collected.
# 给定包（gpArr 为 gpEntries 的索引集）中已收集的卡数。
static func gpCollectedIn(gpArr: Array, gpEntries: Array) -> int:
	var gpUnlocked: Array[String] = Settings.gpUnlockedCards
	if gpUnlocked.is_empty():
		return gpArr.size()
	var gpN: int = 0
	for gpI in gpArr:
		var gpCard: Dictionary = (gpEntries[gpI] as Dictionary).get("card", {}) as Dictionary
		if gpUnlocked.has(str(gpCard.get("id", ""))):
			gpN += 1
	return gpN


# The pack head text: "%s 卡牌包 · 已收集 %d / %d" with per-pack collected semantics.
# 包头文本："%s 卡牌包 · 已收集 %d / %d"，包内已收计数与全局同一语义。
static func gpPackHeadText(gpCat: String, gpArr: Array, gpEntries: Array) -> String:
	return I18n.gpTr("codex.pack_label") % [gpCategoryLabel(gpCat),
			gpCollectedIn(gpArr, gpEntries), gpArr.size()]


# The progress header under the count line: overall collected / total + (while incomplete
# AND a real collection exists) ONE incentive line naming every unlock behavior.
# 计数行下的进度头：总已收 / 总数 +（收集未满且确有收集行为时）**一条**点名字行为的激励行。
static func gpAddHeader(gpV: VBoxContainer, gpEntries: Array) -> void:
	var gpUnlocked: Array[String] = Settings.gpUnlockedCards
	var gpTotal: int = gpEntries.size()
	var gpCollected: int = gpTotal if gpUnlocked.is_empty() else gpCollectedOf(gpEntries)
	var gpHead: Label = Label.new()
	gpHead.text = I18n.gpTr("codex.progress") % [gpCollected, gpTotal]
	# Muted tone, same visual register as the skipped footer / anim title.
	# 弱化色调，与跳过脚注 / 动画标题同一视觉档位。
	gpHead.modulate = Color(0.62, 0.62, 0.68)
	gpV.add_child(gpHead)
	# The hint only exists while something is still locked AND the user has collected
	# something (a brand-new user sees an all-collected board — a hint would read as noise).
	# 提示仅在尚有锁卡**且**用户确有收集时出现（全新用户看到的是全收集看板 —— 此时提示
	# 只是噪音）。
	if gpCollected < gpTotal and not gpUnlocked.is_empty():
		var gpHint: Label = Label.new()
		gpHint.text = I18n.gpTr("codex.collect_hint")
		gpHint.modulate = Color(0.62, 0.62, 0.68)
		gpHint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		gpHint.custom_minimum_size = Vector2(560.0, 0.0)
		gpV.add_child(gpHint)


# Overall collected count across ALL packs. / 全部卡包的总已收计数。
static func gpCollectedOf(gpEntries: Array) -> int:
	var gpUnlocked: Array[String] = Settings.gpUnlockedCards
	if gpUnlocked.is_empty():
		return gpEntries.size()
	var gpN: int = 0
	for gpE in gpEntries:
		var gpCard: Dictionary = (gpE as Dictionary).get("card", {}) as Dictionary
		if gpUnlocked.has(str(gpCard.get("id", ""))):
			gpN += 1
	return gpN
