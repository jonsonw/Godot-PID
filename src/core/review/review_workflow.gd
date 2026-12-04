class_name GPReviewWorkflow
extends RefCounted
# Copyright © 2026 Jonson Wang
#
# The per-sheet review WORKFLOW state machine (W16 / ADR-50): the designer submits
# (the design-completion declaration), then each level reviewer either SIGNS AND
# ADVANCES to the next level or RETURNS the sheet to the designer. Pure core: no io,
# no app, no widgets. The state rides the review payload (encryption and the revision
# hash cover it); the flow LOG is append-only.
# 逐图纸校审**流程**状态机（W16 / ADR-50）：设计者提交（即设计完成的宣告），随后每一级
# 校审者要么**签出并推进**到下一级，要么**退回**设计人。纯 core：无 io、无 app、无控件。
# 状态随校审载荷走（加密与修订哈希一并覆盖）；流程日志**只增**。
#
# WHY A STATE MACHINE / 为何要状态机: the W15 signoffs answer "was it ever signed" but
# not "where is the sheet NOW" — a returned sheet must re-block the issue gate even
# though the old signoff records remain (audit never deletes). The workflow state IS
# that answer.
# W15 的签出记录回答「是否签过」却不回答「图纸**现在**走到哪」——退回后的图纸必须重新
# 卡住出图闸，即便旧签出记录仍在（审计不删）。流程状态就是那个答案。
#
# RETURN SEMANTICS (2026-12-01 user ruling): a return goes to DRAFT and the next
# submission re-walks ALL levels from the first — changed content must be re-checked
# from 校对, the design-institute convention, and the simplest lawful machine.
# 退回语义（2026-12-01 用户拍板）：退回即回 draft，下次提交**从头重走全部级别** ——
# 改过的内容必须从校对重新校，既符合设计院惯例，也是最简的合法状态机。
#
# Coding rule: every variable declares its type explicitly; every function is static.
# 编码规范：所有变量显式声明类型；函数全部静态。

# States. "in:<level_id>" = pending AT that chain level. / 状态。"in:<级别 id>" = 停在该级待审。
const GP_ST_DRAFT: String = "draft"
const GP_ST_IN: String = "in:"
const GP_ST_APPROVED: String = "approved"

# Flow-log actions. / 流程日志动作。
const GP_ACT_SUBMIT: String = "submit"
const GP_ACT_SIGN: String = "sign"
const GP_ACT_RETURN: String = "return"

# Refusal codes (machine-readable). / 拒绝码（机器可读）。
const GP_ERR_CHAIN: String = "flow.err_chain_disabled"
const GP_ERR_STATE: String = "flow.err_wrong_state"
const GP_ERR_NOT_OWNER: String = "flow.err_not_owner"
const GP_ERR_NOT_REVIEWER: String = "flow.err_not_reviewer"
const GP_ERR_SELF: String = "flow.err_self_review"
# W16m (2026-12-04 ruling): a level CANNOT be signed while any comment on the sheet is
# not closed — raise -> designer accepts/rejects -> reviewer confirms by closing -> then
# sign-and-advance. / W16m（2026-12-04 拍板）：图纸上有**任何**一条意见未到 closed，该级
# 就**不能签出** —— 提意见 → 设计者接受/拒绝 → 校审者关闭确认 → 才可签出推进。
const GP_ERR_OPEN: String = "flow.err_open_comments"


# Normalize a raw state string. / 归一化原始状态串。
static func gpNormalizeState(gpRaw: String) -> String:
	if gpRaw == GP_ST_DRAFT or gpRaw == GP_ST_APPROVED:
		return gpRaw
	if gpRaw.begins_with(GP_ST_IN) and gpRaw.length() > GP_ST_IN.length():
		return gpRaw
	return GP_ST_DRAFT


# Normalize a raw flows array: one record per sheet (first wins), typed fields.
# 归一化原始 flows 数组：每张图纸一条（先到先得），字段定型。
static func gpNormalizeFlows(gpRaw: Array) -> Array:
	var gpOut: Array = []
	var gpSeen: Dictionary = {}
	for gpRawF in gpRaw:
		var gpF: Dictionary = gpRawF as Dictionary
		var gpSid: String = str(gpF.get("sheet_id", "")).strip_edges()
		if gpF.is_empty() or gpSid.is_empty() or gpSeen.has(gpSid):
			continue
		gpSeen[gpSid] = true
		gpOut.append({
			"sheet_id": gpSid,
			"state": gpNormalizeState(str(gpF.get("state", GP_ST_DRAFT))),
			"updated_by": str(gpF.get("updated_by", "")),
			"at": str(gpF.get("at", "")),
		})
	return gpOut


# Normalize a raw flow-log array (append-only ledger; malformed entries drop).
# 归一化原始流程日志（只增台账；残缺条目剔除）。
static func gpNormalizeLog(gpRaw: Array) -> Array:
	var gpOut: Array = []
	for gpRawE in gpRaw:
		var gpE: Dictionary = gpRawE as Dictionary
		if gpE.is_empty() or str(gpE.get("sheet_id", "")).is_empty():
			continue
		var gpAct: String = str(gpE.get("action", ""))
		if gpAct != GP_ACT_SUBMIT and gpAct != GP_ACT_SIGN and gpAct != GP_ACT_RETURN:
			continue
		gpOut.append({
			"sheet_id": str(gpE.get("sheet_id", "")),
			"at": str(gpE.get("at", "")),
			"actor": str(gpE.get("actor", "")),
			"action": gpAct,
			"level": str(gpE.get("level", "")),
		})
	return gpOut


# The recorded state for one sheet (draft when absent — the pre-workflow default).
# 某图纸的已录状态（缺席即 draft —— 前流程时代的默认）。
static func gpStateFor(gpFlows: Array, gpSheetId: String) -> String:
	for gpRaw in gpFlows:
		var gpF: Dictionary = gpRaw as Dictionary
		if str(gpF.get("sheet_id", "")) == gpSheetId:
			return gpNormalizeState(str(gpF.get("state", GP_ST_DRAFT)))
	return GP_ST_DRAFT


# Whether a sheet has EVER entered the workflow (the gate's migration switch: a
# pre-W16 sheet with signoffs but no flow record keeps the W15 gate semantics).
# 某图纸是否**进过**流程（出图闸的迁移开关：有签出而无流程记录的前 W16 图纸
# 保持 W15 闸语义）。
static func gpHasFlow(gpFlows: Array, gpSheetId: String) -> bool:
	for gpRaw in gpFlows:
		if str((gpRaw as Dictionary).get("sheet_id", "")) == gpSheetId:
			return true
	return false


# W16b: sheet ids currently pending AT one level (in:<levelId>) — the config dialog's
# remove-guard data source: a level with in-flight sheets must not be deleted; the
# manager returns or signs those sheets first.
# W16b：当前停在**某一级**待审（in:<levelId>）的图纸 id —— 配置弹窗删除防护的数据源：
# 有在途图纸的级别不可删；管理者须先退回或签出这些图纸。
static func gpSheetsPendingAt(gpFlows: Array, gpLevelId: String) -> Array[String]:
	var gpOut: Array[String] = []
	for gpRaw in gpFlows:
		var gpF: Dictionary = gpRaw as Dictionary
		if gpNormalizeState(str(gpF.get("state", ""))) == GP_ST_IN + gpLevelId:
			gpOut.append(str(gpF.get("sheet_id", "")))
	return gpOut


# W16l: the sheet ids a REVIEWER should SEE (2026-12-04 user ruling: pending at MY
# level — or at an UNASSIGNED level, which any reviewer may take; everything else is
# noise). Empty when the chain is off. Draft / approved / other-level sheets never pass.
# W16l：某校审者**应当看见**的图纸 id（2026-12-04 用户拍板：停在**我的级别**的待审图纸
# —— 或未指派级别，任何校审者皆可审；其余皆是噪音）。链未启用时为空。草稿 / 已审定 /
# 他级图纸一律不通过。
static func gpVisibleForReviewer(gpFlows: Array, gpChain: Dictionary,
		gpUser: String) -> Array[String]:
	var gpOut: Array[String] = []
	if not GPReviewChain.gpIsEnabled(gpChain):
		return gpOut
	for gpRaw in gpFlows:
		var gpF: Dictionary = gpRaw as Dictionary
		var gpLvl: String = gpPendingLevelId(gpNormalizeState(str(gpF.get("state", ""))))
		if gpLvl.is_empty():
			continue
		var gpAssigned: String = gpLevelReviewer(gpChain, gpLvl)
		if gpAssigned == gpUser or gpAssigned.is_empty():
			gpOut.append(str(gpF.get("sheet_id", "")))
	return gpOut


# The level id a pending state points at ("" when draft / approved).
# 待审状态所指向的级别 id（draft / approved 时为空）。
static func gpPendingLevelId(gpState: String) -> String:
	if gpState.begins_with(GP_ST_IN):
		return gpState.substr(GP_ST_IN.length())
	return ""


# Index of a level id in the chain (-1 when absent). / 级别 id 在链中的下标（缺席为 -1）。
static func gpLevelIndex(gpChain: Dictionary, gpLevelId: String) -> int:
	var gpI: int = 0
	for gpRaw in gpChain.get("levels", []) as Array:
		if str((gpRaw as Dictionary).get("id", "")) == gpLevelId:
			return gpI
		gpI += 1
	return -1


# Display name of a level id. / 级别 id 的显示名。
static func gpLevelName(gpChain: Dictionary, gpLevelId: String) -> String:
	for gpRaw in gpChain.get("levels", []) as Array:
		var gpL: Dictionary = gpRaw as Dictionary
		if str(gpL.get("id", "")) == gpLevelId:
			return str(gpL.get("name", gpLevelId))
	return gpLevelId


# Assigned reviewer of a level id ("" = unassigned). / 级别 id 的被指派校审者（"" = 未指派）。
static func gpLevelReviewer(gpChain: Dictionary, gpLevelId: String) -> String:
	for gpRaw in gpChain.get("levels", []) as Array:
		var gpL: Dictionary = gpRaw as Dictionary
		if str(gpL.get("id", "")) == gpLevelId:
			return str(gpL.get("reviewer", ""))
	return ""


# The state a submitted sheet enters (the first chain level; a levelless chain
# approves immediately). / 提交后进入的状态（链第一级；无级别的链直接审定完成）。
static func gpFirstState(gpChain: Dictionary) -> String:
	var gpIds: Array[String] = GPReviewChain.gpLevelIds(gpChain)
	if gpIds.is_empty():
		return GP_ST_APPROVED
	return GP_ST_IN + gpIds[0]


# The state after one level passes (the next level, or approved at the end).
# 某级放行后的状态（下一级；末级则审定完成）。
static func gpNextState(gpChain: Dictionary, gpLevelId: String) -> String:
	var gpIds: Array[String] = GPReviewChain.gpLevelIds(gpChain)
	var gpIdx: int = gpLevelIndex(gpChain, gpLevelId)
	if gpIdx < 0 or gpIdx + 1 >= gpIds.size():
		return GP_ST_APPROVED
	return GP_ST_IN + gpIds[gpIdx + 1]


# ---- the three actions / 三个动作 ----
# Each returns a PROPOSAL dict: {"ok", "code", "state", "flows", "log", "notify_to",
# "notify_key"}. The caller writes flows/log back and dispatches the notification —
# core stays pure. / 每个动作返回**提案**字典：{...}。调用方回写 flows/log 并派发通知
# —— core 保持纯净。

static func _gpResult(gpOk: bool, gpCode: String, gpState: String, gpFlows: Array,
		gpLog: Array, gpNotifyTo: String, gpNotifyKey: String) -> Dictionary:
	return {
		"ok": gpOk,
		"code": gpCode,
		"state": gpState,
		"flows": gpFlows,
		"log": gpLog,
		"notify_to": gpNotifyTo,
		"notify_key": gpNotifyKey,
	}


static func _gpUpsertFlow(gpFlows: Array, gpSheetId: String, gpState: String,
		gpUser: String, gpAt: String) -> Array:
	var gpOut: Array = []
	var gpDone: bool = false
	for gpRaw in gpFlows:
		var gpF: Dictionary = (gpRaw as Dictionary).duplicate(true)
		if str(gpF.get("sheet_id", "")) == gpSheetId:
			gpF["state"] = gpState
			gpF["updated_by"] = gpUser
			gpF["at"] = gpAt
			gpDone = true
		gpOut.append(gpF)
	if not gpDone:
		gpOut.append({
			"sheet_id": gpSheetId,
			"state": gpState,
			"updated_by": gpUser,
			"at": gpAt,
		})
	return gpOut


static func _gpLogEntry(gpSheetId: String, gpAt: String, gpActor: String,
		gpAction: String, gpLevelId: String) -> Dictionary:
	return {
		"sheet_id": gpSheetId,
		"at": gpAt,
		"actor": gpActor,
		"action": gpAction,
		"level": gpLevelId,
	}


# SUBMIT — the designer's first step (the design-completion declaration). Requires the
# chain ON, a draft state, and the sheet owner (an unowned sheet admits any designer,
# T-6). / 提交 —— 设计者第一步（设计完成的宣告）。要求链启用、处于 draft、图纸归属者
#（无主图接纳任何设计者，T-6）。
static func gpSubmit(gpChain: Dictionary, gpFlows: Array, gpSheetId: String,
		gpUser: String, gpOwner: String, gpIsDesigner: bool) -> Dictionary:
	if not GPReviewChain.gpIsEnabled(gpChain):
		return _gpResult(false, GP_ERR_CHAIN, GP_ST_DRAFT, gpFlows, [], "", "")
	var gpState: String = gpStateFor(gpFlows, gpSheetId)
	if gpState != GP_ST_DRAFT:
		return _gpResult(false, GP_ERR_STATE, gpState, gpFlows, [], "", "")
	if not gpOwner.is_empty() and gpOwner != gpUser:
		return _gpResult(false, GP_ERR_NOT_OWNER, gpState, gpFlows, [], "", "")
	if gpOwner.is_empty() and not gpIsDesigner:
		return _gpResult(false, GP_ERR_NOT_OWNER, gpState, gpFlows, [], "", "")
	var gpAt: String = Time.get_datetime_string_from_system()
	var gpFirst: String = gpFirstState(gpChain)
	var gpLevelId: String = gpPendingLevelId(gpFirst)
	return _gpResult(true, "", gpFirst,
		_gpUpsertFlow(gpFlows, gpSheetId, gpFirst, gpUser, gpAt),
		[_gpLogEntry(gpSheetId, gpAt, gpUser, GP_ACT_SUBMIT, gpLevelId)],
		gpLevelReviewer(gpChain, gpLevelId), "flow.notify_submitted")


# SIGN AND ADVANCE — the current level reviewer's pass decision. T-4 self-review
# avoidance holds; an assigned level demands its reviewer, an unassigned level admits
# any non-owner reviewer. W16m: [param gpOpenComments] (the sheet's not-yet-closed
# comment count) blocks the sign — the loop must finish first (2026-12-04 ruling).
# 签出并推进 —— 当前级校审者的放行决定。T-4 自审回避照旧执法；已指派级别须其本人，
# 未指派级别接纳任何非归属者校审者。W16m：[param gpOpenComments]（该图纸未闭环意见数）
# 卡住签出 —— 闭环必须先走完（2026-12-04 拍板）。
static func gpSignAndAdvance(gpChain: Dictionary, gpFlows: Array, gpSheetId: String,
		gpUser: String, gpOwner: String, gpIsReviewer: bool,
		gpOpenComments: int = 0) -> Dictionary:
	if not GPReviewChain.gpIsEnabled(gpChain):
		return _gpResult(false, GP_ERR_CHAIN, GP_ST_DRAFT, gpFlows, [], "", "")
	var gpState: String = gpStateFor(gpFlows, gpSheetId)
	var gpLevelId: String = gpPendingLevelId(gpState)
	if gpLevelId.is_empty() or gpLevelIndex(gpChain, gpLevelId) < 0:
		return _gpResult(false, GP_ERR_STATE, gpState, gpFlows, [], "", "")
	if gpOpenComments > 0:
		return _gpResult(false, GP_ERR_OPEN, gpState, gpFlows, [], "", "")
	if not gpOwner.is_empty() and gpOwner == gpUser:
		return _gpResult(false, GP_ERR_SELF, gpState, gpFlows, [], "", "")
	var gpAssigned: String = gpLevelReviewer(gpChain, gpLevelId)
	if not gpAssigned.is_empty():
		if gpAssigned != gpUser:
			return _gpResult(false, GP_ERR_NOT_REVIEWER, gpState, gpFlows, [], "", "")
	elif not gpIsReviewer or gpUser.is_empty():
		return _gpResult(false, GP_ERR_NOT_REVIEWER, gpState, gpFlows, [], "", "")
	var gpAt: String = Time.get_datetime_string_from_system()
	var gpNext: String = gpNextState(gpChain, gpLevelId)
	var gpNextLvl: String = gpPendingLevelId(gpNext)
	var gpNotifyTo: String = gpOwner
	var gpNotifyKey: String = "flow.notify_approved"
	if gpNext != GP_ST_APPROVED:
		gpNotifyTo = gpLevelReviewer(gpChain, gpNextLvl)
		gpNotifyKey = "flow.notify_submitted"
	return _gpResult(true, "", gpNext,
		_gpUpsertFlow(gpFlows, gpSheetId, gpNext, gpUser, gpAt),
		[_gpLogEntry(gpSheetId, gpAt, gpUser, GP_ACT_SIGN, gpLevelId)],
		gpNotifyTo, gpNotifyKey)


# RETURN TO DESIGNER — the current level reviewer's reject decision (the manager may
# act on any level). The sheet goes back to DRAFT; the next submission re-walks all
# levels (2026-12-01 ruling). / 退回设计人 —— 当前级校审者的否决决定（管理者可代任何级
# 行使）。图纸回到 draft；下次提交从头重走全部级别（2026-12-01 拍板）。
static func gpReturn(gpChain: Dictionary, gpFlows: Array, gpSheetId: String,
		gpUser: String, gpOwner: String, gpIsReviewer: bool,
		gpIsManager: bool) -> Dictionary:
	if not GPReviewChain.gpIsEnabled(gpChain):
		return _gpResult(false, GP_ERR_CHAIN, GP_ST_DRAFT, gpFlows, [], "", "")
	var gpState: String = gpStateFor(gpFlows, gpSheetId)
	var gpLevelId: String = gpPendingLevelId(gpState)
	if gpLevelId.is_empty() or gpLevelIndex(gpChain, gpLevelId) < 0:
		return _gpResult(false, GP_ERR_STATE, gpState, gpFlows, [], "", "")
	if not gpOwner.is_empty() and gpOwner == gpUser:
		return _gpResult(false, GP_ERR_SELF, gpState, gpFlows, [], "", "")
	var gpAssigned: String = gpLevelReviewer(gpChain, gpLevelId)
	var gpAllowed: bool = gpIsManager
	if gpAssigned.is_empty():
		gpAllowed = gpAllowed or (gpIsReviewer and not gpUser.is_empty())
	else:
		gpAllowed = gpAllowed or gpAssigned == gpUser
	if not gpAllowed:
		return _gpResult(false, GP_ERR_NOT_REVIEWER, gpState, gpFlows, [], "", "")
	var gpAt: String = Time.get_datetime_string_from_system()
	return _gpResult(true, "", GP_ST_DRAFT,
		_gpUpsertFlow(gpFlows, gpSheetId, GP_ST_DRAFT, gpUser, gpAt),
		[_gpLogEntry(gpSheetId, gpAt, gpUser, GP_ACT_RETURN, gpLevelId)],
		gpOwner, "flow.notify_returned")
