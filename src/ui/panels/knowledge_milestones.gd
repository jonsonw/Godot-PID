class_name GPKnowledgeMilestones
extends RefCounted
# Copyright © 2026 Jonson Wang
# Behavior-triggered unlock loop for the knowledge codex (W20 stage 1, ADR-54 red lines kept).
# Placement unlocks cards by MATCHING; milestone cards can NEVER match a real symbol — the
# builtin pack gives them the dedicated category "milestone", which no shipped symbol carries,
# so the placement funnel resolves them to "" forever. The ONLY unlock path is a behavior
# milestone: first project save, first review approval, first symbol import.
# 知识图鉴的**行为触发**解锁闭环（W20 阶段 1，ADR-54 红线全部保留）。放置按**匹配**解锁；
# 成就卡**永远**匹配不到真实图元 —— 内置包给它们专用类别 "milestone"，随包符号库没有任何
# 符号携带该类别，放置漏斗对它们恒解析为 ""。唯一的解锁路径是行为里程碑：首次保存工程、
# 首次校审通过、首次导入图元。
#
# LAYERING / 分层：
# ui — persistence rides Settings (autoload) and packs ride GPKnowledgeStore (io); both are
# legal only from ui. The frozen milestone->card mapping lives here as a const table so the
# three call sites (file_coordinator / workflow_coordinator / import_wizard_dialog) share ONE
# vocabulary.
# ui 层 —— 持久化走 Settings（autoload）、卡包走 GPKnowledgeStore（io），两者仅 ui 可依赖。
# 冻结的 milestone -> 卡 id 映射以常量表置于此，三个调用点（file_coordinator /
# workflow_coordinator / import_wizard_dialog）共享**同一**词汇表。
#
# RED LINES / 红线（与放置解锁完全同纪律）：
# - Unlock is FREE — a milestone is a user achievement, never purchasable, never gacha.
#   解锁**免费** —— 里程碑是用户成就，绝不付费、绝不抽卡。
# - Idempotent: unlock state is a set; re-firing the same milestone is a silent no-op.
#   幂等：解锁状态是集合语义；同一里程碑再次触发是静默无操作。
# - Ghost honest no-op: an id that resolves to NO loaded pack never persists — an unlock
#   state keyed on a ghost card would corrupt the codex count forever.
#   幽灵诚实 no-op：在任何已装载卡包中都解析不到的卡 id 绝不持久化 —— 以幽灵卡为键的解锁
#   状态会永久污染图鉴计数。
# - Unlock marks the card UNSEEN too: the next codex open celebrates it (same semantics as
#   the placement funnel).
#   解锁同时标记**未读**：下次打开图鉴即庆祝（与放置漏斗同语义）。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# Milestone keys (the shared vocabulary of the three call sites).
# 里程碑键（三个调用点的共享词汇表）。
const GP_M_SAVE: String = "first_save"
const GP_M_REVIEW: String = "first_review"
const GP_M_IMPORT: String = "first_import"

# Phase 5 inc 2: the drawing-readiness bar reaching 100% for the first time (HUD
# coordinator fires it on the <100% -> 100% state flip only).
# 阶段5 增量2：图纸就绪度首次达到 100%（HUD 协调者仅在 <100% -> 100% 状态翻转时触发）。
const GP_M_READY: String = "first_ready"

# Frozen milestone -> builtin core-pack card id. The cards exist in GPKnowledgePackCore with
# match category "milestone" — never resolvable by placement (no real symbol carries it).
# 冻结的里程碑 -> 内置核心卡包卡 id。这些卡在 GPKnowledgePackCore 中以匹配类别
# "milestone" 定义 —— 放置路径恒不可解锁（没有真实符号携带该类别）。
const GP_MILESTONE_CARDS: Dictionary = {
	GP_M_SAVE: "k-core-milestone-first-save",
	GP_M_REVIEW: "k-core-milestone-first-review",
	GP_M_IMPORT: "k-core-milestone-first-import",
	GP_M_READY: "k-core-milestone-first-ready",
}


# The card id a milestone unlocks ("" for an unknown milestone).
# 里程碑对应的卡 id（未知里程碑返回空串）。
static func gpCardIdFor(gpMilestone: String) -> String:
	return str(GP_MILESTONE_CARDS.get(gpMilestone, ""))


# Fire a milestone: resolve -> verify the card exists in a loaded pack -> persist -> notify.
# Silent no-op on unknown milestone / already unlocked / ghost card (honest silence — a
# milestone that cannot land must never surface an error dialog).
# 触发里程碑：解析 -> 验证卡在已装载包中真实存在 -> 持久化 -> 通知。未知里程碑 / 已解锁 /
# 幽灵卡一律静默无操作（诚实的静默 —— 落不下去的里程碑绝不冒错误弹窗）。
static func gpUnlock(gpMilestone: String, gpBus: GPEventBus = null) -> void:
	var gpCardId: String = gpCardIdFor(gpMilestone)
	if gpCardId == "" or Settings.gpUnlockedCards.has(gpCardId):
		return
	# Ghost gate: the card must exist in a LOADED pack right now. The builtin core pack
	# always carries the milestone cards, so the normal path passes; a future refactor that
	# renames a card id would fail here honestly instead of keying a ghost forever.
	# 幽灵闸：卡必须在**当前已装载**的卡包中真实存在。内置核心包恒携带成就卡，常规路径
	# 畅通；将来若重构改了卡 id，这里诚实失败，绝不以幽灵卡为键永久污染解锁状态。
	var gpReport: Dictionary = GPKnowledgeStore.gpCollectAll()
	var gpPacks: Array = gpReport.get("packs", []) as Array
	var gpFound: bool = false
	for gpPack in gpPacks:
		if (gpPack as GPKnowledgePack).gpCardById(gpCardId) != {}:
			gpFound = true
			break
	if not gpFound:
		return
	Settings.gpUnlockedCards.append(gpCardId)
	if not Settings.gpCodexUnseen.has(gpCardId):
		Settings.gpCodexUnseen.append(gpCardId)
	Settings.gpSave()
	# Bus emission is OPTIONAL: the import wizard has no shell host, so its unlock lands
	# silently in Settings and shows up at the next codex open (honest, no fake toast).
	# 总线发射**可选**：导入向导没有外壳宿主，其解锁静默落进 Settings，下次打开图鉴即
	# 呈现（诚实，绝不伪造弹窗）。
	if gpBus != null:
		gpBus.gpCardUnlocked.emit(gpCardId)
