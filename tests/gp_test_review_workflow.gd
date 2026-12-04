extends "res://tests/gp_test.gd"
# Headless regression tests for the per-sheet review WORKFLOW state machine (W16,
# ADR-50): the three actions (submit / sign-and-advance / return), the permission
# refusals (owner / reviewer / T-4 self-review), the RETURN-AND-RE-WALK semantics
# (2026-12-01 ruling: the next submission re-walks ALL levels), the append-only flow
# log, the gate integration (flow_pending ONLY for sheets that entered the workflow),
# and the io round-trip.
# 逐图纸校审**流程**状态机的 headless 回归测试（W16，ADR-50）：三个动作（提交 / 签出推进 /
# 退回）、权限拒绝（归属者 / 校审者 / T-4 自审回避）、退回重走语义（2026-12-01 拍板：下次
# 提交从头重走全部级别）、只增流程日志、出图闸整合（flow_pending **只**对进过流程的图纸
# 生效），以及 io 往返。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。


# The enabled three-level chain with assigned reviewers (wang / qian / zhao).
# 启用的三级链，逐级指派校审者（wang / qian / zhao）。
func _gpChain() -> Dictionary:
	var gpChain: Dictionary = GPReviewChain.gpDefaultChain()
	gpChain["enabled"] = true
	var gpLevels: Array = gpChain.get("levels", []) as Array
	(gpLevels[0] as Dictionary)["reviewer"] = "wang"
	(gpLevels[1] as Dictionary)["reviewer"] = "qian"
	(gpLevels[2] as Dictionary)["reviewer"] = "zhao"
	return gpChain


# SUBMIT: the chain gate, the owner gate, the first level, the log, the notification.
# 提交：链闸、归属者闸、第一级、日志与通知。
func gpTestSubmit() -> void:
	var gpChain: Dictionary = _gpChain()
	# The chain OFF refuses. / 链未启用拒绝。
	var gpRes: Dictionary = GPReviewWorkflow.gpSubmit(
		GPReviewChain.gpDefaultChain(), [] as Array, "s1", "zhang", "zhang", true)
	gpCheck(not bool(gpRes.get("ok", true))
		and str(gpRes.get("code", "")) == GPReviewWorkflow.GP_ERR_CHAIN,
		"submit on a disabled chain must refuse with flow.err_chain_disabled")
	# A foreign submitter refuses. / 非归属者拒绝。
	gpRes = GPReviewWorkflow.gpSubmit(gpChain, [] as Array, "s1", "li", "zhang", true)
	gpCheck(str(gpRes.get("code", "")) == GPReviewWorkflow.GP_ERR_NOT_OWNER,
		"submit by a non-owner must refuse (owned sheet)")
	# The owner submits: draft -> in:check, one log entry, the reviewer notified.
	# 归属者提交：draft -> in:check，一条日志，通知该级校审者。
	gpRes = GPReviewWorkflow.gpSubmit(gpChain, [] as Array, "s1", "zhang", "zhang", true)
	gpCheck(bool(gpRes.get("ok", false)), "the owner's submit must succeed")
	gpEq(str(gpRes.get("state", "")), "in:check", "the submitted state is the FIRST level")
	gpEq((gpRes.get("flows", []) as Array).size(), 1, "one flow record is upserted")
	gpEq(str(((gpRes.get("flows", []) as Array)[0] as Dictionary).get("state", "")),
		"in:check", "the flow record carries the pending level")
	gpEq((gpRes.get("log", []) as Array).size(), 1, "one append-only log entry")
	gpEq(str(((gpRes.get("log", []) as Array)[0] as Dictionary).get("action", "")),
		GPReviewWorkflow.GP_ACT_SUBMIT, "the log entry is a submit")
	gpEq(str(gpRes.get("notify_to", "")), "wang", "the first level's reviewer is notified")
	# Submitting AGAIN while pending refuses. / 待审中再次提交拒绝。
	gpRes = GPReviewWorkflow.gpSubmit(gpChain, gpRes.get("flows", []) as Array,
		"s1", "zhang", "zhang", true)
	gpCheck(str(gpRes.get("code", "")) == GPReviewWorkflow.GP_ERR_STATE,
		"a second submit while pending must refuse (flow.err_wrong_state)")
	# An UNOWNED sheet admits any designer, refuses a non-designer (T-6).
	# 无主图接纳任何设计者，拒绝非设计者（T-6）。
	gpRes = GPReviewWorkflow.gpSubmit(gpChain, [] as Array, "s2", "li", "", false)
	gpCheck(str(gpRes.get("code", "")) == GPReviewWorkflow.GP_ERR_NOT_OWNER,
		"submit on an unowned sheet without the designer role must refuse")
	gpRes = GPReviewWorkflow.gpSubmit(gpChain, [] as Array, "s2", "li", "", true)
	gpCheck(bool(gpRes.get("ok", false)),
		"submit on an unowned sheet WITH the designer role must succeed")


# SIGN AND ADVANCE: the T-4 self-review avoidance, the assignment demand, the full
# three-level walk, the approval notification. / 签出推进：T-4 自审回避、指派要求、
# 三级全走、审定完成通知。
func gpTestSignAndAdvance() -> void:
	var gpChain: Dictionary = _gpChain()
	var gpFlows: Array = GPReviewWorkflow.gpSubmit(gpChain, [] as Array, "s1",
		"zhang", "zhang", true).get("flows", []) as Array
	# T-4: the owner can never sign their own sheet — even when assigned.
	# T-4：归属者永不签自己的图 —— 即便被指派。
	var gpSelfChain: Dictionary = _gpChain()
	var gpSelfLevels: Array = gpSelfChain.get("levels", []) as Array
	(gpSelfLevels[0] as Dictionary)["reviewer"] = "zhang"
	var gpRes: Dictionary = GPReviewWorkflow.gpSignAndAdvance(gpSelfChain,
		gpFlows, "s1", "zhang", "zhang", true)
	gpCheck(str(gpRes.get("code", "")) == GPReviewWorkflow.GP_ERR_SELF,
		"the owner signing their own sheet must refuse with flow.err_self_review")
	# A foreign signer refuses. / 非指派校审者拒绝。
	gpRes = GPReviewWorkflow.gpSignAndAdvance(gpChain, gpFlows, "s1", "li", "zhang", true)
	gpCheck(str(gpRes.get("code", "")) == GPReviewWorkflow.GP_ERR_NOT_REVIEWER,
		"a non-assigned signer must refuse")
	# The assigned reviewer advances; each step lands on the next level.
	# 被指派者推进；每步落到下一级。
	gpRes = GPReviewWorkflow.gpSignAndAdvance(gpChain, gpFlows, "s1", "wang", "zhang", true)
	gpCheck(bool(gpRes.get("ok", false)), "the assigned reviewer's sign must succeed")
	gpEq(str(gpRes.get("state", "")), "in:audit", "check passes -> audit")
	gpEq(str(gpRes.get("notify_to", "")), "qian", "the next level's reviewer is notified")
	gpFlows = gpRes.get("flows", []) as Array
	gpRes = GPReviewWorkflow.gpSignAndAdvance(gpChain, gpFlows, "s1", "qian", "zhang", true)
	gpEq(str(gpRes.get("state", "")), "in:approve", "audit passes -> approve")
	gpFlows = gpRes.get("flows", []) as Array
	gpRes = GPReviewWorkflow.gpSignAndAdvance(gpChain, gpFlows, "s1", "zhao", "zhang", true)
	gpEq(str(gpRes.get("state", "")), GPReviewWorkflow.GP_ST_APPROVED,
		"approve passes -> approved")
	gpEq(str(gpRes.get("notify_to", "")), "zhang", "the OWNER is notified at approval")
	gpEq(str(gpRes.get("notify_key", "")), "flow.notify_approved",
		"the approval notification key is machine-stable")
	gpFlows = gpRes.get("flows", []) as Array
	# Signing past approved refuses. / 审定完成后再签拒绝。
	gpRes = GPReviewWorkflow.gpSignAndAdvance(gpChain, gpFlows, "s1", "wang", "zhang", true)
	gpCheck(str(gpRes.get("code", "")) == GPReviewWorkflow.GP_ERR_STATE,
		"signing an APPROVED sheet must refuse (flow.err_wrong_state)")


# RETURN AND RE-WALK (2026-12-01 ruling): the returner's gate, the draft landing, the
# owner notification, and the FULL re-walk from 校对 on resubmission.
# 退回重走（2026-12-01 拍板）：退回者闸、落回 draft、归属者通知，以及重新提交后**从校对
# 重走全部级别**。
func gpTestReturnAndRewalk() -> void:
	var gpChain: Dictionary = _gpChain()
	var gpFlows: Array = GPReviewWorkflow.gpSubmit(gpChain, [] as Array, "s1",
		"zhang", "zhang", true).get("flows", []) as Array
	# The owner can never return their own sheet. / 归属者不能退回自己的图。
	var gpRes: Dictionary = GPReviewWorkflow.gpReturn(gpChain, gpFlows, "s1",
		"zhang", "zhang", true, false)
	gpCheck(str(gpRes.get("code", "")) == GPReviewWorkflow.GP_ERR_SELF,
		"the owner returning their own sheet must refuse (self-review)")
	# A non-reviewer refuses. / 非校审者拒绝。
	gpRes = GPReviewWorkflow.gpReturn(gpChain, gpFlows, "s1", "li", "zhang", false, false)
	gpCheck(str(gpRes.get("code", "")) == GPReviewWorkflow.GP_ERR_NOT_REVIEWER,
		"a plain designer must NOT return")
	# The current level reviewer returns -> DRAFT, the owner notified.
	# 当前级校审者退回 -> draft，通知归属者。
	gpRes = GPReviewWorkflow.gpReturn(gpChain, gpFlows, "s1", "wang", "zhang", true, false)
	gpCheck(bool(gpRes.get("ok", false)), "the current level reviewer's return must succeed")
	gpEq(str(gpRes.get("state", "")), GPReviewWorkflow.GP_ST_DRAFT,
		"the returned sheet lands back in draft")
	gpEq(str(gpRes.get("notify_to", "")), "zhang", "the owner is notified of the return")
	gpEq(str(gpRes.get("notify_key", "")), "flow.notify_returned",
		"the return notification key is machine-stable")
	gpFlows = gpRes.get("flows", []) as Array
	# The RE-WALK: the resubmission enters the FIRST level again — even though audit/
	# approve would have been next in a resume model.
	# **重走**：重新提交进入**第一级** —— 即便续走模型下本该是审核 / 审定。
	gpRes = GPReviewWorkflow.gpSubmit(gpChain, gpFlows, "s1", "zhang", "zhang", true)
	gpEq(str(gpRes.get("state", "")), "in:check",
		"the resubmission after a return re-walks from the FIRST level")
	# The manager may act on ANY level: submit -> sign to audit -> the manager returns.
	# 管理者可代任何级行使：提交 → 签到审核级 → 管理者退回。
	gpFlows = gpRes.get("flows", []) as Array
	gpFlows = GPReviewWorkflow.gpSignAndAdvance(gpChain, gpFlows, "s1", "wang", "zhang",
		true).get("flows", []) as Array
	gpEq(GPReviewWorkflow.gpStateFor(gpFlows, "s1"), "in:audit", "precondition: in audit")
	gpRes = GPReviewWorkflow.gpReturn(gpChain, gpFlows, "s1", "boss", "zhang", false, true)
	gpCheck(bool(gpRes.get("ok", false)), "the MANAGER may return from any level")
	gpEq(str(gpRes.get("state", "")), GPReviewWorkflow.GP_ST_DRAFT,
		"the manager's return also lands in draft")


# Unassigned levels: any non-owner REVIEWER may sign or return.
# 未指派级别：任何非归属者**校审者**皆可签出或退回。
func gpTestUnassignedLevels() -> void:
	var gpChain: Dictionary = _gpChain()
	var gpLevels: Array = gpChain.get("levels", []) as Array
	(gpLevels[1] as Dictionary)["reviewer"] = ""
	var gpFlows: Array = GPReviewWorkflow.gpSubmit(gpChain, [] as Array, "s1",
		"zhang", "zhang", true).get("flows", []) as Array
	gpFlows = GPReviewWorkflow.gpSignAndAdvance(gpChain, gpFlows, "s1", "wang", "zhang",
		true).get("flows", []) as Array
	gpEq(GPReviewWorkflow.gpStateFor(gpFlows, "s1"), "in:audit",
		"precondition: pending at the UNASSIGNED audit level")
	# A non-reviewer refuses; a reviewer passes. / 非校审者拒绝；校审者放行。
	var gpRes: Dictionary = GPReviewWorkflow.gpSignAndAdvance(gpChain, gpFlows, "s1",
		"li", "zhang", false)
	gpCheck(str(gpRes.get("code", "")) == GPReviewWorkflow.GP_ERR_NOT_REVIEWER,
		"an unassigned level must refuse a non-reviewer")
	gpRes = GPReviewWorkflow.gpSignAndAdvance(gpChain, gpFlows, "s1", "qian2", "zhang", true)
	gpCheck(bool(gpRes.get("ok", false)),
		"an unassigned level must admit any non-owner reviewer")


# Normalization: junk drops, first-wins per sheet, the log filters unknown actions.
# 归一化：残缺剔除、每图纸先到先得、日志过滤未知动作。
func gpTestNormalization() -> void:
	var gpRaw: Array = [
		{"sheet_id": "s1", "state": "bogus", "updated_by": "a", "at": "t1"},
		{"sheet_id": "s1", "state": "approved", "updated_by": "b", "at": "t2"},
		{"sheet_id": "", "state": "draft"},
		{},
		{"sheet_id": "s2", "state": "in:audit", "updated_by": "c", "at": "t3"},
	] as Array
	var gpFlows: Array = GPReviewWorkflow.gpNormalizeFlows(gpRaw)
	gpEq(gpFlows.size(), 2, "junk entries drop, one record per sheet (first wins)")
	gpEq(str((gpFlows[0] as Dictionary).get("state", "")), GPReviewWorkflow.GP_ST_DRAFT,
		"a bogus state normalizes to draft")
	gpEq(str((gpFlows[1] as Dictionary).get("state", "")), "in:audit",
		"an in:<level> state survives")
	var gpRawLog: Array = [
		{"sheet_id": "s1", "at": "t", "actor": "w", "action": "submit", "level": "check"},
		{"sheet_id": "s1", "at": "t", "actor": "w", "action": "junk", "level": "check"},
		{"at": "t", "action": "sign"},
	] as Array
	var gpLog: Array = GPReviewWorkflow.gpNormalizeLog(gpRawLog)
	gpEq(gpLog.size(), 1, "the log keeps only well-formed known-action entries")


# W16i: a CHAIN SET must fire the live listeners the same instant — the design-view flow
# strip reads the chain on refresh, so a save that stays silent leaves the designer's
# submit button hidden until the next sheet switch.
# W16i：链设置必须**当场**触发实时监听 —— 设计视图流程条刷新时读链，保存若静默则设计者的
# 提交按钮要等到下一次切图纸才出现。
var _gpChainFires: int = 0

func _gpOnChainSet() -> void:
	_gpChainFires += 1


func gpTestChainSetFiresListeners() -> void:
	GPReviewCoordinator.gpReset()
	GPReviewListeners._gpListeners.clear()
	_gpChainFires = 0
	GPReviewListeners.gpListen(_gpOnChainSet)
	GPReviewCoordinator.gpSetChain(_gpChain())
	gpEq(_gpChainFires, 1, "a chain set must fire the live listener IMMEDIATELY")
	GPReviewListeners.gpUnlisten(_gpOnChainSet)
	GPReviewCoordinator.gpSetChain(_gpChain())
	gpEq(_gpChainFires, 1, "an unsubscribed listener must stay silent")
	# Double-fire guard: subscribing twice must not duplicate (the old gpListen law).
	# 重复订阅防抖：订阅两次不得重复（gpListen 旧法则）。
	GPReviewListeners.gpListen(_gpOnChainSet)
	GPReviewListeners.gpListen(_gpOnChainSet)
	GPReviewCoordinator.gpSetChain(_gpChain())
	gpEq(_gpChainFires, 2, "a double subscribe must fire ONCE per emission")
	GPReviewListeners._gpListeners.clear()
	GPReviewCoordinator.gpReset()


# THE GATE INTEGRATION: flow_pending engages ONLY for sheets that entered the workflow;
# a pre-W16 sheet (signoffs, no flow record) keeps the W15 semantics.
# **出图闸整合**：flow_pending **只**对进过流程的图纸生效；前 W16 图纸（有签出无流程记录）
# 保持 W15 语义。
func gpTestGateFlowIntegration() -> void:
	var gpChain: Dictionary = _gpChain()
	var gpNoSign: Array = [] as Array
	var gpNoComments: Array = [] as Array
	# A sheet with NO flow record: no flow_pending even though the default state is
	# draft — the W15 behavior is preserved (progressive compatibility).
	# 无流程记录的图纸：即便默认状态是 draft 也**没有** flow_pending —— 保持 W15 行为
	#（渐进兼容）。
	var gpMissing: Array[Dictionary] = GPReviewChain.gpGate(gpChain, gpNoSign,
		gpNoComments, "s1", "zhang", true, true, [] as Array)
	var gpCodes: Array[String] = []
	for gpM in gpMissing:
		gpCodes.append(str(gpM.get("code", "")))
	gpCheck(not gpCodes.has(GPReviewChain.GP_GATE_FLOW),
		"no flow record means NO flow_pending (the W15 sheet keeps its semantics)")
	gpEq(gpCodes.count(GPReviewChain.GP_GATE_LEVEL), 3,
		"the W15 sheet still reports the three unsigned levels")
	# A sheet IN the workflow (draft via a return): flow_pending engages.
	# **进过流程**的图纸（退回后的 draft）：flow_pending 生效。
	var gpFlows: Array = GPReviewWorkflow.gpSubmit(gpChain, [] as Array, "s1",
		"zhang", "zhang", true).get("flows", []) as Array
	gpFlows = GPReviewWorkflow.gpReturn(gpChain, gpFlows, "s1", "wang", "zhang",
		true, false).get("flows", []) as Array
	gpMissing = GPReviewChain.gpGate(gpChain, gpNoSign, gpNoComments, "s1", "zhang",
		true, true, gpFlows)
	gpCodes.clear()
	for gpM in gpMissing:
		gpCodes.append(str(gpM.get("code", "")))
	gpCheck(gpCodes.has(GPReviewChain.GP_GATE_FLOW),
		"a returned (draft) sheet must report flow_pending")
	# The APPROVED end: no flow item; per-level checks stay as the backstop.
	# 审定完成：无流程项；逐级检查保留兜底。
	gpFlows = GPReviewWorkflow.gpSubmit(gpChain, [] as Array, "s1", "zhang", "zhang",
		true).get("flows", []) as Array
	for gpPair in [["wang", "check"], ["qian", "audit"], ["zhao", "approve"]] as Array:
		gpFlows = GPReviewWorkflow.gpSignAndAdvance(gpChain, gpFlows, "s1",
			str((gpPair as Array)[0]), "zhang", true).get("flows", []) as Array
	gpMissing = GPReviewChain.gpGate(gpChain, gpNoSign, gpNoComments, "s1", "zhang",
		true, true, gpFlows)
	gpCodes.clear()
	for gpM in gpMissing:
		gpCodes.append(str(gpM.get("code", "")))
	gpCheck(not gpCodes.has(GPReviewChain.GP_GATE_FLOW),
		"an approved sheet reports NO flow_pending")
	gpEq(gpCodes.count(GPReviewChain.GP_GATE_LEVEL), 3,
		"the per-level backstop stays honest (signed flow but unsigned records)")


# The io round-trip: flows / flow_log normalize on read; any flow record counts as
# content (the review key must ride). / io 往返：flows / flow_log 读侧归一化；任何流程
# 记录都算内容（review 键必须随行）。
func gpTestIoRoundTrip() -> void:
	var gpRoot: Dictionary = {"review": {
		"flows": [
			{"sheet_id": "s1", "state": "in:check", "updated_by": "z", "at": "t"},
			{"sheet_id": "s1", "state": "junk"},
		] as Array,
		"flow_log": [
			{"sheet_id": "s1", "at": "t", "actor": "z", "action": "submit",
				"level": "check"},
		] as Array,
	} as Dictionary}
	var gpR: Dictionary = GPReviewIo.gpReadReview(gpRoot)
	gpEq((gpR.get("flows", []) as Array).size(), 1,
		"the flow list normalizes (one record, first wins)")
	gpEq((gpR.get("flow_log", []) as Array).size(), 1, "the flow log normalizes")
	gpCheck(GPReviewIo.gpHasContent(gpR),
		"a review with ONLY flow records must count as content")
	var gpEmpty: Dictionary = GPReviewIo.gpReadReview({})
	gpCheck(not GPReviewIo.gpHasContent(gpEmpty),
		"a review without anything must stay contentless (byte stability)")


# W16m (2026-12-04 ruling): a level CANNOT be signed while the sheet carries ANY not-
# closed comment — the loop finishes (designer addresses, reviewer confirms by closing)
# before the sign-and-advance; zero open comments signs as before.
# W16m（2026-12-04 拍板）：图纸上有**任何**未闭环意见时该级**不能签出** —— 闭环先走完
#（设计者处理、校审者关闭确认）再签出推进；零未闭环照旧签出。
func gpTestSignBlockedByOpenComments() -> void:
	var gpChain: Dictionary = _gpChain()
	var gpFlows: Array = GPReviewWorkflow.gpSubmit(gpChain, [] as Array, "s1",
		"zhang", "zhang", true).get("flows", []) as Array
	# One open comment blocks the assigned reviewer's sign. / 一条未闭环意见卡住指派者签出。
	var gpRes: Dictionary = GPReviewWorkflow.gpSignAndAdvance(gpChain, gpFlows, "s1",
		"wang", "zhang", true, 1)
	gpCheck(str(gpRes.get("code", "")) == GPReviewWorkflow.GP_ERR_OPEN,
		"an unclosed comment must block the sign (flow.err_open_comments)")
	gpEq(str(gpRes.get("state", "")), "in:check",
		"the refused sign leaves the sheet pending at its level")
	# The count covers EVERY not-closed state (accepted / done / rejected included).
	# 计数覆盖**所有**未闭环状态（accepted / done / rejected 一并计入）。
	gpRes = GPReviewWorkflow.gpSignAndAdvance(gpChain, gpFlows, "s1", "wang", "zhang",
		true, 2)
	gpCheck(str(gpRes.get("code", "")) == GPReviewWorkflow.GP_ERR_OPEN,
		"any not-closed count must block (the gate measures the loop, not the state)")
	# All closed: the sign walks as before. / 全部闭环：签出照旧走。
	gpRes = GPReviewWorkflow.gpSignAndAdvance(gpChain, gpFlows, "s1", "wang", "zhang",
		true, 0)
	gpCheck(bool(gpRes.get("ok", false)),
		"a zero open count must sign as before (check -> audit)")


# W16l (2026-12-04 ruling) THE REVIEWER'S VISIBLE-SHEET LAW: pending at MY level — or
# at an UNASSIGNED level; draft / approved / other-level / no-flow sheets never pass;
# a disabled chain yields an empty set (the caller treats that as no-filter).
# W16l（2026-12-04 拍板）校审者**可见图纸**法则：停在**我的级别** —— 或未指派级别；
# 草稿 / 已审定 / 他级 / 无流程记录一律不通过；链停用返回空集（调用方视为不过滤）。
func gpTestVisibleForReviewer() -> void:
	var gpChain: Dictionary = _gpChain()
	# s1 pending at check (wang's queue); s2 pending at audit (qian's); s3 draft (no
	# record); s4 approved; s5 pending at the UNASSIGNED audit level.
	# s1 停在校对（wang 的队列）；s2 停在审核（qian 的）；s3 草稿（无记录）；
	# s4 已审定；s5 停在**未指派**的审核级。
	var gpFlows: Array = GPReviewWorkflow.gpSubmit(gpChain, [] as Array, "s1",
		"zhang", "zhang", true).get("flows", []) as Array
	gpFlows = GPReviewWorkflow.gpSubmit(gpChain, gpFlows, "s2", "li", "li",
		true).get("flows", []) as Array
	gpFlows = GPReviewWorkflow.gpSignAndAdvance(gpChain, gpFlows, "s2", "wang", "li",
		true).get("flows", []) as Array
	gpFlows = GPReviewWorkflow.gpSubmit(gpChain, gpFlows, "s4", "zh", "zh",
		true).get("flows", []) as Array
	for gpPair in [["wang", "check"], ["qian", "audit"], ["zhao", "approve"]] as Array:
		gpFlows = GPReviewWorkflow.gpSignAndAdvance(gpChain, gpFlows, "s4",
			str((gpPair as Array)[0]), "zh", true).get("flows", []) as Array
	var gpUnassigned: Dictionary = _gpChain()
	var gpLevels: Array = gpUnassigned.get("levels", []) as Array
	(gpLevels[1] as Dictionary)["reviewer"] = ""
	# s5 walks check (wang) to land at the UNASSIGNED audit level — kept in its OWN
	# flows array so the unassigned case never pollutes the main queries.
	# s5 走过校对级（wang），停在**未指派**的审核级 —— 单独一个流程数组，未指派用例
	# 不污染主查询。
	var gpFlows5: Array = GPReviewWorkflow.gpSubmit(gpUnassigned, [] as Array, "s5",
		"sun", "sun", true).get("flows", []) as Array
	gpFlows5 = GPReviewWorkflow.gpSignAndAdvance(gpUnassigned, gpFlows5, "s5", "wang",
		"sun", true).get("flows", []) as Array
	gpEq(GPReviewWorkflow.gpStateFor(gpFlows5, "s5"), "in:audit",
		"precondition: s5 pending at the UNASSIGNED audit level")
	# WANG sees ONLY s1. / WANG 只看到 s1。
	var gpSeen: Array[String] = GPReviewWorkflow.gpVisibleForReviewer(gpFlows, gpChain,
		"wang")
	gpEq(gpSeen.size(), 1, "the assigned reviewer sees exactly one sheet")
	gpEq(gpSeen[0], "s1", "the visible sheet is the one pending at THEIR level")
	# QIAN sees ONLY s2 (audit). / QIAN 只看到 s2（审核）。
	gpSeen = GPReviewWorkflow.gpVisibleForReviewer(gpFlows, gpChain, "qian")
	gpEq(gpSeen.size(), 1, "a second reviewer sees only their own queue")
	gpEq(gpSeen[0], "s2", "the second reviewer's queue is the audit level")
	# The unassigned audit level admits ANY reviewer (qian2).
	# 未指派的审核级接纳**任何**校审者（qian2）。
	gpSeen = GPReviewWorkflow.gpVisibleForReviewer(gpFlows5, gpUnassigned, "qian2")
	gpCheck(gpSeen.has("s5"),
		"an UNASSIGNED level's pending sheet is visible to any reviewer")
	gpSeen = GPReviewWorkflow.gpVisibleForReviewer(gpFlows, gpChain, "qian2")
	gpCheck(gpSeen.is_empty(),
		"a stranger reviewer with no assigned pending level sees NOTHING")
	# The disabled chain yields an empty set (the caller's no-filter signal).
	# 链停用返回空集（调用方的「不过滤」信号）。
	gpSeen = GPReviewWorkflow.gpVisibleForReviewer(gpFlows,
		GPReviewChain.gpDefaultChain(), "wang")
	gpCheck(gpSeen.is_empty(), "a disabled chain must yield an empty visible set")


# W16q THE ESCAPE HATCH: the static show-all knob starts OFF, gpSetShowAll records the
# flip even with a null host (the next apply honors it), and the reset lands too.
# W16q **逃生口**：静态显全部旋钮默认关；gpSetShowAll 即使宿主为 null 也记录拨动
#（下一次套用生效）；复位同样落账。
func gpTestShowAllKnob() -> void:
	gpCheck(not GPReviewSheetFilter.gpShowAll,
		"the show-all knob starts OFF (pending-only filter enforced)")
	GPReviewSheetFilter.gpSetShowAll(null, true)
	gpCheck(GPReviewSheetFilter.gpShowAll,
		"gpSetShowAll records the flip even without a host")
	GPReviewSheetFilter.gpSetShowAll(null, false)
	gpCheck(not GPReviewSheetFilter.gpShowAll,
		"gpSetShowAll records the reset")


# W16q THE LEGIBLE CHAIN: the pure chain-line builder names every level WITH its
# reviewer, and an unassigned level says so honestly — the strip shows the WHOLE chain
# to designer and reviewer alike (they cannot open the manager-only dialog).
# W16q **可读的链**：纯构造器逐级点名并带校审者；未指派如实言明 —— 流程条把**整条**链
# 给设计者与校审者同看（他们打不开管理者专属弹窗）。
func gpTestChainLine() -> void:
	var gpLine: String = GPFlowBox.gpChainLine(_gpChain())
	gpCheck("校对（wang）" in gpLine and "审核（qian）" in gpLine
		and "审定（zhao）" in gpLine,
		"the chain line names every level WITH its assigned reviewer")
	var gpOpen: Dictionary = _gpChain()
	(gpOpen.get("levels", []) as Array)[2]["reviewer"] = ""
	gpLine = GPFlowBox.gpChainLine(gpOpen)
	gpCheck("审定（未指派）" in gpLine,
		"an unassigned level says so honestly")


# W16c (ADR-50 D8) TITLE-BLOCK ROLE AUTO-FILL: 设计<-owner, 校对/审核/审定<-the assigned
# chain levels; the gpAssignNumber write law (empty or STILL the previous auto value
# follows; hand-typed stays); a disabled chain fills only the designer; a custom-id
# chain lands by display name; gpFillAll counts only real changes.
# W16c（ADR-50 D8）图签**角色自动填写**：设计<-归属人，校对/审核/审定<-对应指派级；
# gpAssignNumber 写值法则（空格或仍是上一个自动值则跟随；手填保持）；链停用只填设计人；
# 自定义 id 的链按显示名落位；gpFillAll 只计真实变化。
func gpTestRoleAutoFill() -> void:
	var gpChain: Dictionary = {"enabled": true, "levels": [
		{"id": "check", "name": "校对", "reviewer": "li"},
		{"id": "audit", "name": "审核", "reviewer": "wang"},
		{"id": "approve", "name": "审定", "reviewer": "zhao"},
	] as Array}
	var gpEmpty: Dictionary = GPReviewChain.gpDefaultChain()
	# FIRST fill: every empty role cell takes its source.
	# 首填：所有空角色格各就各位。
	var gpSheet: GPSheet = GPSheet.gpNew("s1", "P-101", 0, "zhang")
	gpCheck(GPAutoRoles.gpFillSheet(gpSheet, gpChain, "zhang", gpEmpty),
		"the first fill must change the sheet")
	gpEq(gpSheet.gpTitleValue("designed"), "zhang", "DESIGNED takes the sheet owner")
	gpEq(gpSheet.gpTitleValue("checked"), "li", "CHECKED takes the 校对 assignee")
	gpEq(gpSheet.gpTitleValue("approved"), "wang", "APPROVED takes the 审核 assignee")
	gpEq(gpSheet.gpTitleValue("final"), "zhao", "FINAL takes the 审定 assignee")
	# REASSIGNMENT: a cell still showing the previous auto value follows the new one;
	# a hand-typed value never moves.
	# 改派：仍显示上一个自动值的格跟随新值；手打值永不动。
	gpSheet.gpTitleBlock["approved"] = {"caption": "",
		"value": {"zh": "老王", "en": "Lao W"}} as Dictionary
	var gpChain2: Dictionary = {"enabled": true, "levels": [
		{"id": "check", "name": "校对", "reviewer": "li2"},
		{"id": "audit", "name": "审核", "reviewer": "wang2"},
		{"id": "approve", "name": "审定", "reviewer": "zhao2"},
	] as Array}
	gpCheck(GPAutoRoles.gpFillSheet(gpSheet, gpChain2, "zhang", gpChain),
		"the refill must change something")
	gpEq(gpSheet.gpTitleValue("checked"), "li2",
		"the previous auto value must follow the reassignment")
	gpEq(gpSheet.gpTitleValue("approved"), "老王",
		"a hand-typed value must NEVER be overwritten")
	gpEq(gpSheet.gpTitleValue("final"), "zhao2",
		"the previous auto value must follow the reassignment (2)")
	# An already-correct cell is a no-op (the honest count must not charge it).
	# 已正确的格是无操作（诚实计数不得计它）。
	gpCheck(not GPAutoRoles.gpFillSheet(gpSheet, gpChain2, "zhang", gpChain2),
		"an already-correct sheet must report NO change")
	# A DISABLED chain fills ONLY the designer.
	# 链停用只填设计人。
	var gpSheet2: GPSheet = GPSheet.gpNew("s2", "P-102", 1, "zhang")
	var gpOff: Dictionary = {"enabled": false, "levels": gpChain.get("levels",
		[]) as Array}
	gpCheck(GPAutoRoles.gpFillSheet(gpSheet2, gpOff, "", gpEmpty),
		"the owner still fills with the chain off")
	gpEq(gpSheet2.gpTitleValue("designed"), "zhang",
		"DESIGNED fills even with the chain disabled")
	gpEq(gpSheet2.gpTitleValue("checked"), "",
		"a disabled chain must fill no reviewer cells")
	# A custom-id chain lands by DISPLAY NAME.
	# 自定义 id 的链按显示名落位。
	var gpSheet3: GPSheet = GPSheet.gpNew("s3", "P-103", 2, "")
	var gpCustom: Dictionary = {"enabled": true, "levels": [
		{"id": "c1", "name": "校对", "reviewer": "liu"},
		{"id": "c2", "name": "审核", "reviewer": "chen"},
		{"id": "c3", "name": "审定", "reviewer": "yang"},
	] as Array}
	GPAutoRoles.gpFillSheet(gpSheet3, gpCustom, "", gpEmpty)
	gpEq(gpSheet3.gpTitleValue("checked"), "liu",
		"a custom chain must land by DISPLAY NAME")
	gpEq(gpSheet3.gpTitleValue("final"), "yang",
		"the 审定 cell must map by name too")
	# gpFillAll counts only the sheets it actually changed.
	# gpFillAll 只计真正发生变化的图纸。
	var gpA: GPSheet = GPSheet.gpNew("a", "A", 0, "zhang")
	var gpB: GPSheet = GPSheet.gpNew("b", "B", 1, "")
	gpEq(GPAutoRoles.gpFillAll([gpA, gpB, gpSheet] as Array, gpChain, gpEmpty), 2,
		"gpFillAll must count only the sheets it actually changed")
