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
# Lifecycle / 生命周期 (v2, 2026-11-26 user ruling: designer accept / reject loop):
#   open --(designer replies)--> replied --(reviewer accepts)--> closed        (legacy path)
#   open --(designer accepts)--> accepted --(designer notifies done)--> done
#         --(reviewer accepts the fix)--> closed
#   open/replied --(designer rejects + REASON)--> rejected
#         --(reviewer ACCEPTS the rejection)--> closed               (W16m, 2026-12-04)
#   done --(reviewer rejects the fix)--> open                                  (驳回重开)
#   closed is TERMINAL: never edited, never reopened — the audit trail stays honest;
#   rejected is a WAITING state now: only the reviewer's close (accepting the
#   rejection) ends the loop. / closed 是**终态**：不能改也不能重开 —— 审计链保持诚实；
#   rejected 如今是**等待态**：唯有校审者的关闭（接受该拒绝）终结闭环。
# 生命周期（v2，2026-11-26 用户拍板：设计者接受 / 拒绝闭环）：
#   open --(设计者回复)--> replied --(校审者接受)--> closed                    （旧路径）
#   open --(设计者接受)--> accepted --(设计者通知完成)--> done
#         --(校审者接受修改)--> closed
#   open/replied --(设计者拒绝 + **必须原因**)--> rejected
#         --(校审者**接受该拒绝**)--> closed                        （W16m，2026-12-04 法则）
#   done --(校审者不认可修改)--> open                                          （驳回重开）
#
# W16m LAW (2026-12-04 user ruling): NO comment may stay un-closed while a level is
# signed — the sheet cannot advance until EVERY comment reached closed. The designer's
# rejection is a PROPOSAL now: the raising reviewer confirms it by closing (rejected ->
# closed); until then the comment still blocks the sign-out and the export gate.
# W16m 法则（2026-12-04 用户拍板）：**任何**一条意见未到 closed，校审者就不得签出推进。
# 设计者的拒绝如今是**提议**：提出意见的校审者以「关闭」确认接受该拒绝（rejected ->
# closed）；确认之前该意见照样卡签出与出图闸。
#
# Trust anchor / 信任锚点 (ADR-49 D3): only the REVIEWER closes / reopens (certifies the
# loop); the DESIGNER (sheet-edit capability) accepts / rejects / reports done. Enforced by
# callers, documented here.
# 信任锚点（ADR-49 D3）：只有**校审者**能关闭 / 重开（自证闭环）；**设计者**（图纸编辑能力）
# 接受 / 拒绝 / 通知完成。由调用方执法，在此立档。
#
# Immutability / 不可改性: texts are APPEND-ONLY. Every decision ALSO appends a kind-tagged
# reply ("accept" / "reject" / "done") — the decision and its reason / actor ride the same
# append-only ledger, so the record export can show the whole trail. There is deliberately
# NO edit function.
# 文字**只增不改**。每个决定同时**追加**一条带 kind 的回复（"accept" / "reject" / "done"）
# —— 决定与原因 / 执行人走同一本只增台账，导出记录可见全程。刻意不设编辑函数。
#
# Markups (red-pen strokes) are NOT here — they never enter the loop (D3: a red circle is a
# circle, not an opinion). They live in review_io's payload as raw strokes. A comment may
# REFERENCE marks by id ("mark_ids", 2026-11-29 ruling: one comment binds MANY marks, a
# mark belongs to AT MOST ONE comment) — binding is display metadata only: no state, no
# transitions, closed-loop hiding is computed by the UI from the comment's state.
# 红笔圈注**不在此** —— 不进闭环（D3：红笔是「圈」不是「意见」）。以原始笔迹形式住在
# review_io 的 payload 里。一条意见可按 id **引用**标注（"mark_ids"，2026-11-29 拍板：
# 一条意见挂多笔标注，一笔标注至多属一条意见）—— 挂靠只是**展示元数据**：无状态、无
# 转移；闭环隐藏由 UI 依意见状态推算。
#
# Coding rule: every variable declares its type explicitly; every function is static.
# 编码规范：所有变量显式声明类型；函数全部静态。

# Comment states. / 意见状态。
const GP_STATE_OPEN: String = "open"
const GP_STATE_REPLIED: String = "replied"
const GP_STATE_ACCEPTED: String = "accepted"
const GP_STATE_DONE: String = "done"
const GP_STATE_CLOSED: String = "closed"
const GP_STATE_REJECTED: String = "rejected"

# Actions driving transitions. / 驱动转移的动作。
const GP_ACT_REPLY: String = "reply"
const GP_ACT_CLOSE: String = "close"
const GP_ACT_REOPEN: String = "reopen"
const GP_ACT_ACCEPT: String = "accept"
const GP_ACT_REJECT: String = "reject"
const GP_ACT_DONE: String = "done"

# Reply kinds (the append-only decision ledger). / 回复种类（只增的决定台账）。
const GP_KIND_REPLY: String = "reply"
const GP_KIND_ACCEPT: String = "accept"
const GP_KIND_REJECT: String = "reject"
const GP_KIND_DONE: String = "done"

# The transition table: state -> {action: next_state}. Everything absent is illegal.
# 转移表：状态 -> {动作: 下一状态}。表外一律非法。
const GP_TRANSITIONS: Dictionary = {
	GP_STATE_OPEN: {GP_ACT_REPLY: GP_STATE_REPLIED, GP_ACT_ACCEPT: GP_STATE_ACCEPTED,
		GP_ACT_REJECT: GP_STATE_REJECTED},
	GP_STATE_REPLIED: {GP_ACT_REPLY: GP_STATE_REPLIED, GP_ACT_CLOSE: GP_STATE_CLOSED,
		GP_ACT_REOPEN: GP_STATE_OPEN, GP_ACT_ACCEPT: GP_STATE_ACCEPTED,
		GP_ACT_REJECT: GP_STATE_REJECTED},
	GP_STATE_ACCEPTED: {GP_ACT_DONE: GP_STATE_DONE},
	GP_STATE_DONE: {GP_ACT_CLOSE: GP_STATE_CLOSED, GP_ACT_REOPEN: GP_STATE_OPEN},
	GP_STATE_CLOSED: {},
	GP_STATE_REJECTED: {GP_ACT_CLOSE: GP_STATE_CLOSED},
}


# A fresh comment in the open state. Timestamps are ISO-8601 strings written by the caller
# (io owns clock access; core stays deterministic for tests). gpAnchor = optional world
# position [[x, y]] captured from the BOUND red-pen strokes at raise time — the
# locate-to-comment input for the review panel (empty when no marks are bound).
# gpMarkIds = the bound mark ids (empty = free comment, the legacy shape). gpNo = the
# per-sheet balloon number (0 = unassigned; gpEnsureNumbers backfills).
# 一条处于 open 态的新意见。时间戳由调用方写入 ISO-8601 字符串（时钟访问归 io；core 保持
# 可测的确定性）。gpAnchor＝可选世界坐标 [[x, y]]，提出时取**挂靠红笔**的包围盒中心
# —— 供校审面板「点击定位」使用（无挂靠时为空）。gpMarkIds＝挂靠的标注 id（空 = 自由
# 意见，旧档形态）。gpNo＝图内气泡编号（0 = 未编号；gpEnsureNumbers 回填）。
static func gpNew(gpId: String, gpSheetId: String, gpAuthor: String, gpText: String,
		gpAt: String, gpLevel: String = "", gpAnchor: Array = [],
		gpMarkIds: Array = []) -> Dictionary:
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
		"mark_ids": gpMarkIds.duplicate(),
		"no": 0,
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
			# kind defaults to "reply" for legacy entries. / 旧档条目 kind 缺省 "reply"。
			"kind": str(gpReply.get("kind", GP_KIND_REPLY)),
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
	# Bound mark ids: only real STRING ids survive (numbers / junk from a hand-edited
	# archive are dropped), duplicates collapse (a mark belongs to this comment at most
	# once). Legacy archives without the key normalize to empty.
	# 挂靠标注 id：仅**真字符串** id 存活（手改存档里的数字 / 垃圾被丢弃），重复折叠
	#（一笔标注至多挂靠本意见一次）；不带该键的旧档归一化为空。
	var gpMarkIds: Array = []
	for gpRawId in gpD.get("mark_ids", []) as Array:
		if not (gpRawId is String):
			continue
		var gpMid: String = gpRawId as String
		if gpMid != "" and not gpMarkIds.has(gpMid):
			gpMarkIds.append(gpMid)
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
		"mark_ids": gpMarkIds,
		"no": maxi(int(gpD.get("no", 0)), 0),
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
	gpReplies.append({"author": gpAuthor, "text": gpText, "at": gpAt,
		"kind": GP_KIND_REPLY})
	gpOut["replies"] = gpReplies
	gpOut["state"] = GP_STATE_REPLIED
	return gpOut


# Designer ACCEPTS: the loop is acknowledged and the fix is expected. Appends an
# "accept" reply (who / when) and moves to accepted. Returns {} when illegal.
# 设计者**接受**：确认意见、待修改。追加一条 "accept" 回复（谁 / 何时）并进入 accepted。
# 非法时返回 {}。
static func gpAccept(gpComment: Dictionary, gpAuthor: String, gpAt: String) -> Dictionary:
	if not gpCan(str(gpComment.get("state", GP_STATE_OPEN)), GP_ACT_ACCEPT):
		return {}
	var gpOut: Dictionary = _gpAppendKind(gpComment, gpAuthor, "", gpAt, GP_KIND_ACCEPT)
	gpOut["state"] = GP_STATE_ACCEPTED
	return gpOut


# Designer REJECTS with a REQUIRED reason: appends a "reject" reply and moves to rejected
# (terminal). An empty reason refuses honestly. Returns {} when illegal.
# 设计者**拒绝**（**必须原因**）：追加一条 "reject" 回复并进入 rejected（终态）。原因为空
# 时如实拒绝。非法时返回 {}。
static func gpReject(gpComment: Dictionary, gpAuthor: String, gpReason: String,
		gpAt: String) -> Dictionary:
	if not gpCan(str(gpComment.get("state", GP_STATE_OPEN)), GP_ACT_REJECT):
		return {}
	if gpReason.strip_edges() == "":
		return {}
	var gpOut: Dictionary = _gpAppendKind(gpComment, gpAuthor, gpReason.strip_edges(),
		gpAt, GP_KIND_REJECT)
	gpOut["state"] = GP_STATE_REJECTED
	return gpOut


# Designer reports the fix DONE: appends a "done" reply and moves to done — the cue for
# the reviewer to re-check and close. Returns {} when illegal.
# 设计者通知**修改完成**：追加一条 "done" 回复并进入 done —— 提示校审者复核并关闭。
# 非法时返回 {}。
static func gpDone(gpComment: Dictionary, gpAuthor: String, gpAt: String) -> Dictionary:
	if not gpCan(str(gpComment.get("state", GP_STATE_OPEN)), GP_ACT_DONE):
		return {}
	var gpOut: Dictionary = _gpAppendKind(gpComment, gpAuthor, "", gpAt, GP_KIND_DONE)
	gpOut["state"] = GP_STATE_DONE
	return gpOut


# Shared append for the kind-tagged decision ledger. / 决定台账的共用追加。
static func _gpAppendKind(gpComment: Dictionary, gpAuthor: String, gpText: String,
		gpAt: String, gpKind: String) -> Dictionary:
	var gpOut: Dictionary = gpComment.duplicate(true)
	var gpReplies: Array = (gpOut.get("replies", []) as Array).duplicate(true)
	gpReplies.append({"author": gpAuthor, "text": gpText, "at": gpAt, "kind": gpKind})
	gpOut["replies"] = gpReplies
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


# ---- the per-sheet balloon numbering / 图内气泡编号 ----
# The SAME discipline as GPSheetNumbering: a comment's balloon number is assigned per sheet
# as (current max) + 1, never recycled — but unlike sheets, comments are APPEND-ONLY (there
# is deliberately no delete function), so max+1 of the survivors can never collide with a
# spent number. Existing numbers are kept untouched; 0 / absent = backfill in list order.
# 与 GPSheetNumbering 同一纪律：图内气泡编号取（现存最大值）+ 1，**不回收** —— 但与图纸
# 不同，意见是**只增**台账（刻意不设删除函数），幸存者的 max+1 永不与已用号相撞。已有
# 编号原样保留；0 / 缺席按表序回填。
static func gpEnsureNumbers(gpComments: Array) -> Array:
	var gpOut: Array = []
	var gpMaxOf: Dictionary = {}
	for gpRaw in gpComments:
		var gpC: Dictionary = gpRaw as Dictionary
		if gpC.is_empty():
			continue
		var gpSid: String = str(gpC.get("sheet_id", ""))
		gpMaxOf[gpSid] = maxi(int(gpMaxOf.get(gpSid, 0)), int(gpC.get("no", 0)))
	for gpRaw2 in gpComments:
		var gpC2: Dictionary = (gpRaw2 as Dictionary).duplicate(true)
		if int(gpC2.get("no", 0)) <= 0:
			var gpSid2: String = str(gpC2.get("sheet_id", ""))
			var gpNext: int = int(gpMaxOf.get(gpSid2, 0)) + 1
			gpC2["no"] = gpNext
			gpMaxOf[gpSid2] = gpNext
		gpOut.append(gpC2)
	return gpOut


# The balloon label: "R-01" style; 0 (unassigned) renders empty. / 气泡标签："R-01" 形态；
# 0（未编号）渲染为空。
static func gpNoLabel(gpNo: int) -> String:
	if gpNo <= 0:
		return ""
	return "R-%02d" % gpNo


# The comment a mark is bound to (first comment wins on a hand-edited double-bind — the
# same law as the coordinator's binding map). / 一笔标注所挂靠的意见（手改存档重复挂靠时
# 取首条 —— 与协调器挂靠表同法则）。
static func gpCommentIdForMark(gpComments: Array, gpMarkId: String) -> String:
	if gpMarkId == "":
		return ""
	for gpRaw in gpComments:
		var gpC: Dictionary = gpRaw as Dictionary
		if (gpC.get("mark_ids", []) as Array).has(gpMarkId):
			return str(gpC.get("id", ""))
	return ""


# Sync a bound comment's TEXT from its text mark (2026-11-29 user ruling: before the
# designer acts — state still open — the reviewer may re-edit the converted text; the
# comment keeps its id / number, only the text follows the ink). Returns the comments
# (updated in a copy, or unchanged when refused: unknown id / empty text / any state past
# open — replied, accepted, done, closed, rejected — the loop has started and the ledger
# no longer chases the pen).
# 把已挂靠意见的**文字**从其文字标注同步（2026-11-29 用户拍板：设计者尚未动作 —— 意见仍
# 处 open —— 时，校审者可再编辑已转意见的文字；意见 id / 编号不变，仅文字跟随墨水）。
# 返回意见表（在副本上更新；被拒时原样返回：未知 id / 空文字 / open 之后的任何状态 ——
# replied、accepted、done、closed、rejected —— 闭环已启动，台账不再追笔）。
static func gpSyncText(gpComments: Array, gpCommentId: String, gpText: String) -> Array:
	if gpCommentId == "" or gpText == "":
		return gpComments
	var gpOut: Array = (gpComments as Array).duplicate(true)
	for gpI in range(gpOut.size()):
		var gpC: Dictionary = gpOut[gpI] as Dictionary
		if str(gpC.get("id", "")) != gpCommentId:
			continue
		if str(gpC.get("state", GP_STATE_OPEN)) != GP_STATE_OPEN:
			return gpComments
		if str(gpC.get("text", "")) == gpText:
			return gpComments
		gpC["text"] = gpText
		gpOut[gpI] = gpC
		return gpOut
	return gpComments


# Withdraw ONE comment OWNED by gpUser — returns {} on refusal (unknown id / not the
# author / the loop has STARTED), else {"comments": <updated copy>, "mark_ids": <bound ids
# to remove>}. 2026-11-29 AMENDED ruling: withdrawal is legal ONLY while the comment is
# still open / replied — once the DESIGNER has acted (accepted, done, rejected; closed is
# terminal anyway) the comment is FROZEN: it has entered the formal record and its
# withdrawal would erase a decision someone already made.
# 撤回 gpUser **本人**的一条意见 —— 被拒（未知 id / 非本人 / 闭环**已启动**）返回 {}；
# 否则 {"comments": 更新副本, "mark_ids": 应删挂靠标注 id}。2026-11-29 **修订**拍板：仅
# open / replied 可撤回 —— 设计者一旦动作（accepted / done / rejected；closed 本就终态）
# 意见即**冻结**：已进入正式记录，撤回等于抹掉别人已做的决定。
static func gpWithdraw(gpComments: Array, gpCommentId: String, gpUser: String) -> Dictionary:
	if gpCommentId == "" or gpUser == "":
		return {}
	var gpOut: Array = (gpComments as Array).duplicate(true)
	for gpI in range(gpOut.size()):
		var gpC: Dictionary = gpOut[gpI] as Dictionary
		if str(gpC.get("id", "")) != gpCommentId:
			continue
		if str(gpC.get("author", "")) != gpUser:
			return {}
		match str(gpC.get("state", GP_STATE_OPEN)):
			GP_STATE_OPEN, GP_STATE_REPLIED:
				pass
			_:
				return {}
		gpOut.remove_at(gpI)
		return {"comments": gpOut, "mark_ids": gpC.get("mark_ids", []) as Array}
	return {}
