class_name GPReviewComment
extends RefCounted
# Copyright © 2026 Jonson Wang
#
# The review COMMENT closed-loop state machine (W15 B3 / ADR-49 D3). Pure core: dict in,
# dict out, zero references to app / io / ui / autoload — the same discipline as the rest of
# core/. The PERMISSION side (who may reply / close / reopen) is enforced by callers (B4 UI
# passes session roles); this model only owns the STATES and the legal transitions.
# 校审**意见**闭环状态机（W15 B3 / ADR-49 D3）。纯 core：字典进出，零引用 app / io / ui /
# autoload —— 与 core 其余部分同一纪律。**权限**一侧（谁可回复 / 关闭 / 重开）由调用方执法
#（B4 UI 传入会话角色）；本模型只管**状态**与合法转移。
#
# Lifecycle / 生命周期:
#   open --(designer replies)--> replied --(reviewer accepts)--> closed
#   replied --(reviewer rejects)--> open        (驳回重开)
#   closed is TERMINAL: a closed comment can only be superseded by a NEW comment, never
#   edited or reopened — the audit trail stays honest.
#   closed 是**终态**：已关闭的意见只能被新意见取代，不能改也不能重开 —— 审计链保持诚实。
#
# Trust anchor / 信任锚点 (ADR-49 D3): only the REVIEWER closes and reopens; a designer can
# never certify their own loop shut. Enforced by callers, documented here.
# 信任锚点（ADR-49 D3）：只有**校审者**能关闭与重开；设计者永远不能自证闭环。
# 由调用方执法，在此立档。
#
# Immutability / 不可改性: texts are APPEND-ONLY. Neither side edits the other's words; a
# rejection loop is reopen + reply again. There is deliberately NO edit function.
# 文字**只增不改**。任何一方都不改对方文字；驳回循环 = 重开 + 再回复。刻意不设编辑函数。
#
# Markups (red-pen strokes) are NOT here — they never enter the loop (D3: a red circle is a
# circle, not an opinion). They live in review_io's payload as raw strokes.
# 红笔圈注**不在此** —— 不进闭环（D3：红笔是「圈」不是「意见」）。以原始笔迹形式住在
# review_io 的 payload 里。
#
# Coding rule: every variable declares its type explicitly; every function is static.
# 编码规范：所有变量显式声明类型；函数全部静态。

# Comment states. / 意见状态。
const GP_STATE_OPEN: String = "open"
const GP_STATE_REPLIED: String = "replied"
const GP_STATE_CLOSED: String = "closed"

# Actions driving transitions. / 驱动转移的动作。
const GP_ACT_REPLY: String = "reply"
const GP_ACT_CLOSE: String = "close"
const GP_ACT_REOPEN: String = "reopen"

# The transition table: state -> {action: next_state}. Everything absent is illegal.
# 转移表：状态 -> {动作: 下一状态}。表外一律非法。
const GP_TRANSITIONS: Dictionary = {
	GP_STATE_OPEN: {GP_ACT_REPLY: GP_STATE_REPLIED, GP_ACT_REOPEN: GP_STATE_OPEN},
	GP_STATE_REPLIED: {GP_ACT_REPLY: GP_STATE_REPLIED, GP_ACT_CLOSE: GP_STATE_CLOSED,
		GP_ACT_REOPEN: GP_STATE_OPEN},
	GP_STATE_CLOSED: {},
}


# A fresh comment in the open state. Timestamps are ISO-8601 strings written by the caller
# (io owns clock access; core stays deterministic for tests). gpAnchor = optional world
# position [[x, y]] captured from the LAST red-pen stroke on the sheet at raise time — the
# locate-to-comment input for the review panel (empty when the sheet has no marks).
# 一条处于 open 态的新意见。时间戳由调用方写入 ISO-8601 字符串（时钟访问归 io；core 保持
# 可测的确定性）。gpAnchor＝可选世界坐标 [[x, y]]，提出时取该图纸**最后一笔红笔**的中点
# —— 供校审面板「点击定位」使用（图纸无红笔时为空）。
static func gpNew(gpId: String, gpSheetId: String, gpAuthor: String, gpText: String,
		gpAt: String, gpLevel: String = "", gpAnchor: Array = []) -> Dictionary:
	return {
		"id": gpId,
		"sheet_id": gpSheetId,
		"level": gpLevel,
		"author": gpAuthor,
		"text": gpText,
		"at": gpAt,
		"state": GP_STATE_OPEN,
		"replies": [] as Array,
		"anchor": gpAnchor,
	}


# Normalize a raw comment dict from an archive: fill defaults, coerce unknown states to
# open (defensive against hand-edited files), keep malformed entries out.
# 归一化来自存档的原始意见字典：补默认值，未知状态收敛为 open（防手改文件），剔除残缺条目。
static func gpNormalize(gpRaw: Variant) -> Dictionary:
	if not (gpRaw is Dictionary):
		return {}
	var gpD: Dictionary = gpRaw as Dictionary
	var gpId: String = str(gpD.get("id", ""))
	var gpText: String = str(gpD.get("text", ""))
	if gpId.is_empty() or gpText.is_empty():
		return {}
	var gpState: String = str(gpD.get("state", GP_STATE_OPEN))
	if not GP_TRANSITIONS.has(gpState):
		gpState = GP_STATE_OPEN
	var gpReplies: Array = []
	for gpR in gpD.get("replies", []) as Array:
		var gpReply: Dictionary = gpR as Dictionary
		if gpReply.is_empty() or str(gpReply.get("text", "")).is_empty():
			continue
		gpReplies.append({
			"author": str(gpReply.get("author", "")),
			"text": str(gpReply.get("text", "")),
			"at": str(gpReply.get("at", "")),
		})
	# The anchor survives only as a well-formed [[x, y]] pair (or empty) — a hand-edited
	# archive can never smuggle junk into the locator. Legacy archives without the key
	# normalize to empty.
	# 锚点只以合法 [[x, y]] 对（或空）存活 —— 手改存档无法把垃圾塞进定位器；不带该键的
	# 旧档归一化为空。
	var gpAnchor: Array = []
	var gpRawA: Variant = gpD.get("anchor", null)
	if gpRawA is Array:
		var gpA: Array = gpRawA as Array
		if gpA.size() == 2:
			gpAnchor = [float(gpA[0]), float(gpA[1])] as Array
	return {
		"id": gpId,
		"sheet_id": str(gpD.get("sheet_id", "")),
		"level": str(gpD.get("level", "")),
		"author": str(gpD.get("author", "")),
		"text": gpText,
		"at": str(gpD.get("at", "")),
		"state": gpState,
		"replies": gpReplies,
		"anchor": gpAnchor,
	}


# Whether the action is legal from the state. / 动作在该状态下是否合法。
static func gpCan(gpState: String, gpAct: String) -> bool:
	var gpRow: Variant = GP_TRANSITIONS.get(gpState, {})
	return (gpRow as Dictionary).has(gpAct)


# Append a designer reply and move to replied. Returns {} when the transition is illegal or
# the text is empty — the CALLER decides how to surface the refusal.
# 追加设计者回复并进入 replied。转移非法或文本为空时返回 {} —— 如何呈现拒绝由**调用方**决定。
static func gpReply(gpComment: Dictionary, gpAuthor: String, gpText: String,
		gpAt: String) -> Dictionary:
	if not gpCan(str(gpComment.get("state", GP_STATE_OPEN)), GP_ACT_REPLY):
		return {}
	if gpText.strip_edges() == "":
		return {}
	var gpOut: Dictionary = gpComment.duplicate(true)
	var gpReplies: Array = (gpOut.get("replies", []) as Array).duplicate(true)
	gpReplies.append({"author": gpAuthor, "text": gpText, "at": gpAt})
	gpOut["replies"] = gpReplies
	gpOut["state"] = GP_STATE_REPLIED
	return gpOut


# Reviewer accepts: replied -> closed. Returns {} when illegal. / 校审者接受：replied →
# closed。非法时返回 {}。
static func gpClose(gpComment: Dictionary, gpAt: String) -> Dictionary:
	if not gpCan(str(gpComment.get("state", GP_STATE_OPEN)), GP_ACT_CLOSE):
		return {}
	var gpOut: Dictionary = gpComment.duplicate(true)
	gpOut["state"] = GP_STATE_CLOSED
	gpOut["closed_at"] = gpAt
	return gpOut


# Reviewer rejects: replied -> open (驳回重开). Returns {} when illegal.
# 校审者驳回：replied → open（驳回重开）。非法时返回 {}。
static func gpReopen(gpComment: Dictionary, gpAt: String) -> Dictionary:
	if not gpCan(str(gpComment.get("state", GP_STATE_OPEN)), GP_ACT_REOPEN):
		return {}
	# Reopen to the SAME state is a no-op — refuse it honestly rather than "succeeding".
	# 重开回**同一**状态是无操作 —— 如实拒绝而非「成功」。
	if str(gpComment.get("state", GP_STATE_OPEN)) == GP_STATE_OPEN:
		return {}
	var gpOut: Dictionary = gpComment.duplicate(true)
	gpOut["state"] = GP_STATE_OPEN
	gpOut["reopened_at"] = gpAt
	return gpOut


# Normalize a whole comment list, preserving order. / 归一化整张意见表，保持顺序。
static func gpNormalizeList(gpRawList: Array) -> Array:
	var gpOut: Array = []
	for gpRaw in gpRawList:
		var gpC: Dictionary = gpNormalize(gpRaw)
		if not gpC.is_empty():
			gpOut.append(gpC)
	return gpOut


# Count of comments still in the loop (open or replied) for one sheet — the gate's input.
# 某张图纸仍在闭环中的意见数（open 或 replied）—— 出图闸的输入。
static func gpOpenCount(gpComments: Array, gpSheetId: String) -> int:
	var gpN: int = 0
	for gpRaw in gpComments:
		var gpC: Dictionary = gpRaw as Dictionary
		if gpC.is_empty():
			continue
		if str(gpC.get("sheet_id", "")) != gpSheetId:
			continue
		if str(gpC.get("state", GP_STATE_OPEN)) != GP_STATE_CLOSED:
			gpN += 1
	return gpN
