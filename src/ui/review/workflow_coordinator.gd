class_name GPWorkflowCoordinator
extends RefCounted
# Copyright © 2026 Jonson Wang
#
# Session plumbing for the per-sheet review WORKFLOW (W16 / ADR-50): the ONE entry
# point for the three actions (submit / sign-and-advance / return), doing the core
# decision (GPReviewWorkflow, pure) then the write-back, the notification, the audit
# and the dirty mark in one place — so the flow box and the issue-gate dialog behave
# IDENTICALLY (one law, two surfaces, same as the comment loop's inbox/panel pair).
# 逐图纸校审**流程**的会话管线（W16 / ADR-50）：三个动作（提交 / 签出推进 / 退回）的
# **唯一**入口——先做 core 判定（GPReviewWorkflow，纯函数），再在同一处完成回写、通知、
# 审计与脏标记 —— 流程框与出图闸弹窗因此**行为一致**（一条法则、两个界面，与意见闭环的
# 收件箱/面板双入口同构）。
#
# WRITE-BACK NOTE / 回写注记: GPReviewCoordinator.gpReview is the session store (a
# PUBLIC static var, the GPPermissions precedent ADR-49 D1). This file mutates only the
# NEW W16 keys ("flows" / "flow_log") through it; comments / markups / signoffs still
# go through the coordinator's own methods.
# GPReviewCoordinator.gpReview 是会话状态存储（公有静态 var，GPPermissions 同一先例
# ADR-49 D1）。本文件只经它改写 W16 **新键**（"flows" / "flow_log"）；意见 / 标注 /
# 签出仍走协调者自身的方法。
#
# Coding rule: every variable declares its type explicitly; every function is static.
# 编码规范：所有变量显式声明类型；函数全部静态。


# All flow records (read-only view). / 全部流程记录（只读视图）。
static func gpFlows() -> Array:
	if GPReviewCoordinator.gpReview.is_empty():
		return [] as Array
	return GPReviewCoordinator.gpReview.get("flows", []) as Array


# The workflow state of one sheet (draft when absent). / 某图纸的流程状态（缺席即 draft）。
static func gpFlowState(gpSheetId: String) -> String:
	return GPReviewWorkflow.gpStateFor(gpFlows(), gpSheetId)


# Whether a sheet has entered the workflow. / 某图纸是否进过流程。
static func gpHasFlow(gpSheetId: String) -> bool:
	return GPReviewWorkflow.gpHasFlow(gpFlows(), gpSheetId)


# The pending level id of one sheet ("" when draft / approved).
# 某图纸的待审级别 id（draft / approved 时为空）。
static func gpPendingLevelId(gpSheetId: String) -> String:
	return GPReviewWorkflow.gpPendingLevelId(gpFlowState(gpSheetId))


# Write one action's proposal back into the session store (flows + the append-only log).
# 把一个动作的提案回写进会话存储（flows + 只增日志）。
static func _gpApply(gpRes: Dictionary) -> void:
	if GPReviewCoordinator.gpReview.is_empty():
		GPReviewCoordinator.gpReview = GPReviewIo.gpEmptyReview()
	GPReviewCoordinator.gpReview["flows"] = gpRes.get("flows", []) as Array
	var gpLog: Array = (GPReviewCoordinator.gpReview.get("flow_log", []) as Array).duplicate(true)
	gpLog.append_array(gpRes.get("log", []) as Array)
	GPReviewCoordinator.gpReview["flow_log"] = gpLog
	# W16l: a flow change moves the reviewer's VISIBLE sheet set (the submit / sign /
	# return of a sheet enters or leaves their queue) — fire the listeners the same
	# instant, exactly like gpSetChain does.
	# W16l：流程变更会移动校审者**可见**的图纸集合（图纸的提交 / 签出 / 退回使其进入或
	# 离开队列）—— 与 gpSetChain 同律，当场发射监听。
	GPReviewListeners.gpEmitAll()


# Dispatch the notification the core proposal asked for (no-op when unassigned).
# 派发 core 提案要求的通知（未指派时为空操作）。
static func _gpNotify(gpHost: GPShellHost, gpRes: Dictionary, gpSheetId: String,
		gpSheetName: String) -> void:
	var gpTo: String = str(gpRes.get("notify_to", ""))
	var gpKey: String = str(gpRes.get("notify_key", ""))
	if gpTo.is_empty() or gpKey.is_empty():
		return
	GPReviewCoordinator.gpAddNotification({
		"to": gpTo,
		"sheet_id": gpSheetId,
		"at": Time.get_datetime_string_from_system(),
		"text": I18n.gpTr(gpKey) % gpSheetName,
		"read_at": "",
	})


# SUBMIT — the designer hands the ACTIVE sheet to the first chain level.
# 提交 —— 设计者把**当前**图纸交给链第一级。
static func gpSubmit(gpHost: GPShellHost) -> bool:
	var gpSheet: GPSheet = _gpRequireSheet(gpHost)
	if gpSheet == null:
		return false
	var gpRes: Dictionary = GPReviewWorkflow.gpSubmit(
		GPReviewCoordinator.gpChain(), gpFlows(), gpSheet.gpId,
		gpHost.gpCurrentUser, gpSheet.gpOwner,
		GPPermissions.gpSessionRoles().has("designer"))
	if not bool(gpRes.get("ok", false)):
		_gpRefuse(gpHost, str(gpRes.get("code", "")))
		return false
	_gpApply(gpRes)
	_gpNotify(gpHost, gpRes, gpSheet.gpId, gpSheet.gpName)
	GPAuditWriter.gpRecord(gpHost.gpCurrentUser, "review.flow.submit", gpSheet.gpId,
		str(gpRes.get("state", "")))
	_gpMarkDirtyAndAnnounce(gpHost, "status.flow_submitted",
		[GPReviewWorkflow.gpLevelName(GPReviewCoordinator.gpChain(),
			GPReviewWorkflow.gpPendingLevelId(str(gpRes.get("state", ""))))])
	return true


# SIGN AND ADVANCE — the pending level reviewer passes; the signoff record and the flow
# state move in ONE action (the signoff result derives honestly: the sheet ever carried
# a comment -> comments_closed). Returns true when the whole action landed.
# 签出并推进 —— 待审级校审者放行；签出记录与流程状态在**同一个动作**里前进（签出结果
# 诚实推导：该图纸曾有过意见 → comments_closed）。整个动作落地时返回 true。
static func gpSign(gpHost: GPShellHost, gpSheetId: String, gpSheetName: String) -> bool:
	var gpChain: Dictionary = GPReviewCoordinator.gpChain()
	var gpLevelId: String = gpPendingLevelId(gpSheetId)
	var gpRes: Dictionary = GPReviewWorkflow.gpSignAndAdvance(
		gpChain, gpFlows(), gpSheetId, gpHost.gpCurrentUser,
		gpOwnerOf(gpHost, gpSheetId), GPPermissions.gpSessionRoles().has("reviewer"),
		GPReviewComment.gpOpenCount(GPReviewCoordinator.gpCommentsAll(), gpSheetId))
	if not bool(gpRes.get("ok", false)):
		_gpRefuse(gpHost, str(gpRes.get("code", "")))
		return false
	# The signoff result derivation (the same honesty rule the W15 gate used, now
	# counted PER SHEET). / 签出结果推导（与 W15 出图闸同一诚实法则，现按**单图**计数）。
	var gpHadComments: bool = false
	for gpRaw in GPReviewCoordinator.gpCommentsAll():
		if str((gpRaw as Dictionary).get("sheet_id", "")) == gpSheetId:
			gpHadComments = true
			break
	var gpResult: String = GPReviewChain.GP_RESULT_CONFIRMED
	if gpHadComments:
		gpResult = GPReviewChain.GP_RESULT_COMMENTS_CLOSED
	GPReviewCoordinator.gpAddSignoff(GPReviewChain.gpSignRecord(gpSheetId, gpLevelId,
		gpHost.gpCurrentUser, Time.get_datetime_string_from_system(), gpResult))
	_gpApply(gpRes)
	_gpNotify(gpHost, gpRes, gpSheetId, gpSheetName)
	# W20 stage 1: reaching APPROVED the first time unlocks the "first review" milestone
	# card (idempotent; set semantics make repeat approvals no-ops).
	# W20 阶段 1：首次到达「审定」解锁「首审」成就卡（幂等；集合语义使重复审定为无操作）。
	if str(gpRes.get("state", "")) == GPReviewWorkflow.GP_ST_APPROVED:
		GPKnowledgeMilestones.gpUnlock(GPKnowledgeMilestones.GP_M_REVIEW,
				gpHost.gpDocManager.gpBus)
	GPAuditWriter.gpRecord(gpHost.gpCurrentUser, "review.flow.sign", gpSheetId, gpLevelId)
	_gpMarkDirtyAndAnnounce(gpHost, "status.flow_signed",
		[GPReviewWorkflow.gpLevelName(gpChain, gpLevelId)])
	return true


# RETURN — the pending level reviewer (or the manager) sends the sheet back to the
# designer; the next submission re-walks ALL levels (2026-12-01 ruling).
# 退回 —— 待审级校审者（或管理者）把图纸交回设计人；下次提交从头重走全部级别
#（2026-12-01 拍板）。
static func gpReturn(gpHost: GPShellHost, gpSheetId: String, gpSheetName: String) -> bool:
	var gpRes: Dictionary = GPReviewWorkflow.gpReturn(
		GPReviewCoordinator.gpChain(), gpFlows(), gpSheetId, gpHost.gpCurrentUser,
		gpOwnerOf(gpHost, gpSheetId), GPPermissions.gpSessionRoles().has("reviewer"),
		GPPermissions.gpSessionRoles().has("manager"))
	if not bool(gpRes.get("ok", false)):
		_gpRefuse(gpHost, str(gpRes.get("code", "")))
		return false
	_gpApply(gpRes)
	_gpNotify(gpHost, gpRes, gpSheetId, gpSheetName)
	GPAuditWriter.gpRecord(gpHost.gpCurrentUser, "review.flow.return", gpSheetId,
		str(gpRes.get("state", "")))
	_gpMarkDirtyAndAnnounce(gpHost, "status.flow_returned", [])
	return true


# The sheet owner ("" when the sheet is gone / unowned). / 图纸归属者（图纸已删 / 无主为 ""）。
static func gpOwnerOf(gpHost: GPShellHost, gpSheetId: String) -> String:
	if gpHost == null or gpHost.gpCenter == null:
		return ""
	for gpSheet in gpHost.gpCenter.gpToSheets():
		var gpS: GPSheet = gpSheet as GPSheet
		if gpS != null and gpS.gpId == gpSheetId:
			return gpS.gpOwner
	return ""


# The active sheet or null (with an honest status). / 活动图纸或 null（附如实状态）。
static func _gpRequireSheet(gpHost: GPShellHost) -> GPSheet:
	if gpHost == null or gpHost.gpCenter == null:
		return null
	return gpHost.gpCenter.gpActiveSheet()


# One honest refusal line per core code. / 每个核心拒绝码一行如实状态。
static func _gpRefuse(gpHost: GPShellHost, gpCode: String) -> void:
	var gpKey: String = "flow.err_unknown"
	match gpCode:
		GPReviewWorkflow.GP_ERR_CHAIN:
			gpKey = "flow.err_chain_disabled"
		GPReviewWorkflow.GP_ERR_STATE:
			gpKey = "flow.err_wrong_state"
		GPReviewWorkflow.GP_ERR_NOT_OWNER:
			gpKey = "flow.err_not_owner"
		GPReviewWorkflow.GP_ERR_NOT_REVIEWER:
			gpKey = "flow.err_not_reviewer"
		GPReviewWorkflow.GP_ERR_SELF:
			gpKey = "flow.err_self_review"
		GPReviewWorkflow.GP_ERR_OPEN:
			gpKey = "flow.err_open_comments"
	gpHost.gpSetState(gpKey, [])


static func _gpMarkDirtyAndAnnounce(gpHost: GPShellHost, gpKey: String,
		gpParams: Array) -> void:
	if gpHost.gpDocManager != null:
		gpHost.gpDocManager.gpMarkDirty()
	gpHost.gpSetState(gpKey, gpParams)
