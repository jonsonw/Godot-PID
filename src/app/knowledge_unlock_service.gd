class_name GPKnowledgeUnlockService
extends RefCounted
# Copyright © 2026 Jonson Wang
# Placement-to-unlock resolution for the knowledge codex (ADR-54 batch C).
# 知识图鉴的「放置→解锁」解析服务（ADR-54 批次 C）。
#
# LAYERING / 分层：
# This class is APP layer and therefore may NOT touch autoloads (Settings / I18n) — the
# architecture gate forbids it (app → {addons, core, io}). The REGISTRATION and PERSISTENCE
# sides live in ui (GPKnowledgeCardPanel), the only layer allowed to see both app classes and
# autoload singletons. This file stays a pure resolver + the frozen command-id constants.
# 本类属 app 层，**不得**触碰 autoload（Settings / I18n）——架构门禁如此规定
#（app → {addons, core, io}）。注册与持久化两侧在 ui（GPKnowledgeCardPanel）——唯一同时
# 可见 app 类与 autoload 单例的层。本文件只保留纯解析器与冻结的命令 id 常量。
#
# OBSERVATION / 观察：
# There is ONE command stack PER CANVAS (canvas.gpActions.gpStack), so no instance can observe
# every placement. GPCommandStack carries a class-level static listener registry instead
# (gpAddAppliedListener); a ui-side boot object registers once and receives EVERY canvas's
# successfully applied commands.
# 每画布一条命令栈（canvas.gpActions.gpStack），任何实例都无法观察到全部放置。命令栈改为
# 提供**类级**静态监听器注册表（gpAddAppliedListener）；ui 侧启动对象注册一次即可收到
# 全部画布成功应用的命令。
#
# RED LINES (ADR-54) / 红线：
# Unlock is placement-driven and free; collection state is global user state (Settings), never
# inside *.pid.json; a failed resolve is silent NO-OP (no card, no unlock, no error dialog).
# 解锁由放置驱动且免费；收集状态是全局用户状态（Settings），绝不进 *.pid.json；
# 解析失败是静默无操作（无卡、无解锁、无错误弹窗）。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# Frozen narrow-command ids (ADR-54 D3): card → drawing locate, and property-panel entry.
# Not palette/menu commands — internal funnels consumed by the codex and the inspector button.
# 冻结的窄命令 id（ADR-54 D3）：卡片 → 图纸定位，与属性面板入口。非面板 / 菜单命令
# ——图鉴与属性按钮消费的内部漏斗。
const GP_CMD_LOCATE_INSTANCES: String = "gp_locate_card_instances"
const GP_CMD_OPEN_FOR_REF: String = "gp_open_codex_for_ref"

# Placement-driving commands (the only ones that can unlock cards). Labels are the commands'
# own audit labels (undo history / GPAuditWriter). Redo re-executes the command but never
# re-enters gpDo, so a re-place cannot double-count — and the unlock state is a set anyway.
# 驱动解锁的放置命令（仅此二者可解锁）。标签即命令自身的审计标签（撤销历史 / GPAuditWriter）。
# 重做直接重执行命令、不再进入 gpDo，故重复放置不会重复计数——且解锁状态本就是集合语义。
const GP_PLACE_LABELS: Array[String] = ["添加节点", "添加附件"]


# Class-level listener entry point (registered by the ui boot object). Returns the frozen
# placement payload when the command created a node that resolves to a card, {} otherwise.
# 类级监听器入口（由 ui 启动对象注册）。命令创建了可解析到卡的节点时返回冻结放置载荷，
# 否则返回空字典。
static func gpOnCommandApplied(gpCmd: GPCommand, gpCtx: GPCommandContext) -> Dictionary:
	if gpCmd == null or gpCtx == null:
		return {}
	if not GP_PLACE_LABELS.has(gpCmd.gpLabel):
		return {}
	var gpNodeId: String = str(gpCmd.get("gpCreatedId"))
	if gpNodeId == "" or gpCtx.gpGraph == null:
		return {}
	var gpNode: GPPIDNode = gpCtx.gpGraph.gpGetNode(gpNodeId)
	if gpNode == null:
		return {}
	return gpPayloadForNode(gpNode)


# Build the frozen placement payload from a placed node. Empty {} when the symbol id has no
# library definition (unresolvable = no card, silently — never an error surface).
# 从已放置节点构建冻结放置载荷。符号 id 无库定义时返回空 {}（无法解析 = 无卡，
# 静默 —— 绝不冒错误提示）。
static func gpPayloadForNode(gpNode: GPPIDNode) -> Dictionary:
	if gpNode == null or str(gpNode.gpSymbolId) == "":
		return {}
	var gpDef: GPSymbolDef = GPSymbolLibrary.gpFindById(str(gpNode.gpSymbolId))
	if gpDef == null:
		return {}
	var gpPayload: Dictionary = {
		"card_id": "",
		"node_id": str(gpNode.gpInstanceId),
		"symbol_id": str(gpNode.gpSymbolId),
		"category": str(gpDef.gpCategory),
		"display_name": str(gpDef.gpDisplayName),
	}
	# Explicit binding travels with the ref (rank 0 of the four-rank resolution): the def may
	# carry it; a per-instance override in node props wins (instance > library, same as tags).
	# 显式绑定随引用一起走（四秩解析的第 0 秩）：def 可携带；节点属性里的逐实例覆盖优先
	#（实例 > 库，与位号规则一致）。
	if gpDef.gpKnowledge != "":
		gpPayload["knowledge"] = gpDef.gpKnowledge
	var gpInstKnowledge: Variant = gpNode.gpProps.get("knowledge", null)
	if gpInstKnowledge is String and str(gpInstKnowledge) != "":
		gpPayload["knowledge"] = str(gpInstKnowledge)
	return gpPayload


# Resolve the payload's card id against an aggregated pack list (see GPKnowledgeStore).
# Pure: no autoload, no file access beyond what the caller already fetched.
# 以聚合卡包列表解析载荷的卡 id（卡包来源见 GPKnowledgeStore）。纯函数：不碰 autoload，
# 除调用方已取得的数据外无任何文件访问。
static func gpResolvePayload(gpPayload: Dictionary, gpPacks: Array) -> String:
	if gpPayload.is_empty():
		return ""
	var gpCards: Array = []
	for gpPack in gpPacks:
		if gpPack is GPKnowledgePack:
			gpCards.append_array(gpPack.gpCards())
	return GPKnowledgePack.gpResolveCardId(gpPayload, gpCards)
