class_name GPDrawingReadiness
extends RefCounted

# Copyright © 2026 Jonson Wang
# Drawing-readiness aggregator (2026-12-30, W20 track 2 / phase 5 increment 1): turns
# "this sheet is finished" into a QUANTIFIED ratio for the HUD status strip. Pure function
# over the graph — no autoloads, no ui types, no signals — so it is headless-testable and
# the ui layer owns every presentation concern (labels, colours, debounce).
# 图纸就绪度聚合器（2026-12-30，W20 轨道2 / 阶段5 增量1）：把「这张图画完了」量化为
# HUD 状态条可展示的比例。**纯函数**——无 autoload、无 ui 类型、无信号，可 headless
# 测试；文案、配色、防抖等表现层关注全部归 ui 层。
#
# Criteria are APPEND-ONLY (same forward-compat rule as the ADR-54 frozen payloads):
# adding a criterion only grows "criteria"; renaming/removing one is a breaking change.
# 准则**只增不改**（与 ADR-54 冻结载荷同一条前向兼容规则）：新增准则只让 "criteria"
# 变长；改名 / 删除是破坏性变更。
#
# Gamification discipline (design §6b): readiness only lights up — a criterion the user
# BREAKS later degrades SILENTLY; no red flash, no penalty (the tool is not a supervisor).
# 游戏化纪律（方案 §6b）：就绪度只做正向点亮——用户改坏准则时**静默**回落，
# 不闪红、不扣分（工具不是监工）。

# Criterion id: every pipe end resolves (node-bound / port-bound) or is a LEGAL free end
# (node_id empty WITH a "point" = continues off-sheet). A broken end is a node_id that
# resolves to NO node, or an empty node_id without a point.
# 准则一：每条管线的端点都可解析（节点绑定 / 端口绑定），或为**合法**自由端
#（node_id 为空且带 "point" = 延续到他页）。坏端 = node_id 解析不到节点，
# 或 node_id 为空又没有 point。
const GP_CRIT_DANGLING: String = "dangling"

# Criterion id: every symbol instance carries a non-empty process tag (canvas-visible
# label). Empty tags render the localized type-name fallback, which reads as "unfinished".
# 准则二：每个图元实例都带非空工艺位号（画布可见标签）。空位号会回落成本地化类型名，
# 观感即「没画完」。
const GP_CRIT_TAGS: String = "tags"

# Criterion id: the project title in gpMeta is filled (title-block completeness, v1 =
# the single "title" key; per-sheet title-block fields may join later).
# 准则三：gpMeta 里的工程标题已填写（标题栏完整度 v1 = 单一 "title" 键；
# 后续可并入逐图纸标题栏字段）。
const GP_CRIT_TITLE: String = "title"


# Evaluate one sheet graph. Report shape (frozen):
#   { "ratio": float 0..1,
#     "criteria": [ { "id": String, "ratio": float 0..1, "ok": int, "total": int } ] }
# "ratio" is the plain mean of the criterion ratios — one criterion one vote, so a new
# criterion cannot silently outvote the others.
# 评估一张图纸。报告形态（冻结）：ratio 为各准则比例的**算术平均**——一准则一票，
# 新增准则不会悄悄压过既有准则。
static func gpEvaluate(gpGraph: GPPIDGraph) -> Dictionary:
	var gpCriteria: Array[Dictionary] = []
	gpCriteria.append(_gpDangling(gpGraph))
	gpCriteria.append(_gpTags(gpGraph))
	gpCriteria.append(_gpTitle(gpGraph))
	var gpSum: float = 0.0
	for gpC: Dictionary in gpCriteria:
		gpSum += float(gpC.get("ratio", 0.0))
	var gpRatio: float = gpSum / float(maxi(gpCriteria.size(), 1))
	return { "ratio": clampf(gpRatio, 0.0, 1.0), "criteria": gpCriteria }


# Every edge end must resolve or be a legal free end. "ok" counts RESOLVED ENDS (not
# edges) so a half-broken pipe shows partial progress rather than a binary pass.
# 每条边的端点要么可解析、要么为合法自由端。"ok" 以**端点**计数（而非边）——
# 半坏管线呈现部分进度而非二值通过。
static func _gpDangling(gpGraph: GPPIDGraph) -> Dictionary:
	var gpOk: int = 0
	var gpTotal: int = 0
	for gpE: GPPIDEdge in gpGraph.gpEdges:
		gpTotal += 2
		if _gpEndOk(gpGraph, gpE.gpFromRef):
			gpOk += 1
		if _gpEndOk(gpGraph, gpE.gpToRef):
			gpOk += 1
	return { "id": GP_CRIT_DANGLING, "ratio": _gpShare(gpOk, gpTotal),
		"ok": gpOk, "total": gpTotal }


# One end is OK when its node_id resolves to a live node, or it is the LEGAL free end
# shape (empty node_id + a "point" — "continues off-sheet / to be connected later").
# 端点 OK = node_id 解析到活节点，或为**合法**自由端形态（node_id 空 + 带 point
# ——「延续到他页 / 待接」）。
static func _gpEndOk(gpGraph: GPPIDGraph, gpRef: Dictionary) -> bool:
	var gpNodeId: String = str(gpRef.get("node_id", ""))
	if gpNodeId == "":
		return gpRef.has("point")
	return gpGraph.gpGetNode(gpNodeId) != null


# Nodes carrying a non-empty trimmed tag. Every node counts — an unnamed instance is
# exactly the "looks unfinished" state this criterion targets.
# 带非空（去空白）位号的图元占比。每个图元都计入——无位号实例正是本准则针对的
#「看起来没画完」状态。
static func _gpTags(gpGraph: GPPIDGraph) -> Dictionary:
	var gpOk: int = 0
	var gpTotal: int = gpGraph.gpNodes.size()
	for gpN: GPPIDNode in gpGraph.gpNodes:
		if gpN.gpTag.strip_edges() != "":
			gpOk += 1
	return { "id": GP_CRIT_TAGS, "ratio": _gpShare(gpOk, gpTotal),
		"ok": gpOk, "total": gpTotal }


# Project title filled. Binary on purpose: a half-typed title is still an empty title
# block from the drawing's point of view.
# 工程标题已填写。有意二值：从图面视角看，写了一半的标题仍等于空标题栏。
static func _gpTitle(gpGraph: GPPIDGraph) -> Dictionary:
	var gpTitle: String = str(gpGraph.gpMeta.get("title", "")).strip_edges()
	var gpOk: int = 1 if gpTitle != "" else 0
	return { "id": GP_CRIT_TITLE, "ratio": _gpShare(gpOk, 1), "ok": gpOk, "total": 1 }


# Shared division with the empty-population rule: a sheet with no edges / no nodes yet
# passes that criterion (nothing dangles / nothing is unnamed) — the OTHER criteria keep
# the overall ratio honest, so an empty sheet never reads as 100%.
# 空总体除法规则：尚无边 / 无节点的图纸**通过**该准则（没有悬空 / 没有未命名）——
# 其余准则会拉住整体比例，故空图纸绝不会显示为 100%。
static func _gpShare(gpOk: int, gpTotal: int) -> float:
	if gpTotal <= 0:
		return 1.0
	return clampf(float(gpOk) / float(gpTotal), 0.0, 1.0)
