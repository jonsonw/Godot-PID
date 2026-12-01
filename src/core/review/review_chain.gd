class_name GPReviewChain
extends RefCounted
# Copyright © 2026 Jonson Wang
#
# The three-stage review chain and the ISSUE GATE (W15 B3 / ADR-49 D4). Pure core: no io, no
# app, no widgets. The chain lives in the container header (manager-written, optional key);
# signoffs are the audit records; gpGate() evaluates the D4 decision ORDER for one sheet.
# 三级校审链与**出图闸**（W15 B3 / ADR-49 D4）。纯 core：无 io、无 app、无控件。链配置住在
# 容器 header（管理者写，可选键）；签出记录即审计记录；gpGate() 按判定序评估单张图纸。
#
# D4 decision order / 判定序:
#   1. no credential roster AND chain disabled -> PASS (the open-source default experience);
#   2. chain disabled (T-7 skip: small projects / solo designers / draft issues)
#        -> only DRC is checked (waiver-cleared findings do not count, ADR-39);
#   3. chain enabled -> DRC + every level signed/confirmed + self-review avoidance (T-4:
#        the sheet owner can never sit on a review level for their own sheet);
#   4. failures -> per-item machine-readable codes:
#        issue.drc_fail / issue.level_pending / issue.comments_open / issue.self_review
#   1. 无凭据名单且链未启用 → 放行（开源默认体验）；
#   2. 链未启用（T-7 跳过：小型项目 / 独立设计师 / draft 方案版）→ 只查 DRC
#        （豁免项不算未清，衔接 ADR-39）；
#   3. 链启用 → DRC + 各级签出 + 自审回避（T-4：本图设计者不得任该图校审级）；
#   4. 不满足 → 逐项机器可读拒绝码（见上）。
#
# The two signoff RESULTS are deliberately distinct — "never reviewed" and "reviewed, no
# findings" must not be confusable in data (D4).
# 两种签出结果刻意区分 —— 「没审」与「审过没问题」在数据上不可混淆（D4）。
#
# Coding rule: every variable declares its type explicitly; every function is static.
# 编码规范：所有变量显式声明类型；函数全部静态。

# Signoff results. / 签出结果。
const GP_RESULT_CONFIRMED: String = "confirmed"
const GP_RESULT_COMMENTS_CLOSED: String = "comments_closed"

# Gate refusal codes (one per missing item). / 出图闸拒绝码（每缺一项一条）。
const GP_GATE_DRC: String = "issue.drc_fail"
const GP_GATE_LEVEL: String = "issue.level_pending"
const GP_GATE_COMMENTS: String = "issue.comments_open"
const GP_GATE_SELF: String = "issue.self_review"
# W16 (ADR-50): the sheet entered the workflow but has not reached "approved".
# W16（ADR-50）：图纸已进流程但尚未走到「审定完成」。
const GP_GATE_FLOW: String = "issue.flow_pending"


# The default chain: disabled, three standard levels. Level ids are stable machine keys;
# display names are data (the UI translates or shows them verbatim).
# 默认链：停用、三个标准级别。级别 id 是稳定机器键；显示名是数据（UI 翻译或原样展示）。
static func gpDefaultChain() -> Dictionary:
	return {
		"enabled": false,
		"levels": [
			{"id": "check", "name": "校对", "reviewer": ""},
			{"id": "audit", "name": "审核", "reviewer": ""},
			{"id": "approve", "name": "审定", "reviewer": ""},
		] as Array,
	}


# Normalize a raw chain dict from the header: defaults for everything absent, drop
# malformed levels, guarantee unique non-empty ids.
# 归一化来自 header 的原始链字典：缺省补默认、剔除残缺级别、保证 id 唯一且非空。
static func gpNormalize(gpRaw: Variant) -> Dictionary:
	var gpOut: Dictionary = gpDefaultChain()
	if not (gpRaw is Dictionary):
		return gpOut
	var gpD: Dictionary = gpRaw as Dictionary
	gpOut["enabled"] = bool(gpD.get("enabled", false))
	var gpSeen: Dictionary = {}
	var gpLevels: Array = []
	for gpRawL in gpD.get("levels", []) as Array:
		var gpL: Dictionary = gpRawL as Dictionary
		if gpL.is_empty():
			continue
		var gpId: String = str(gpL.get("id", "")).strip_edges()
		if gpId.is_empty() or gpSeen.has(gpId):
			continue
		gpSeen[gpId] = true
		gpLevels.append({
			"id": gpId,
			"name": str(gpL.get("name", gpId)),
			"reviewer": str(gpL.get("reviewer", "")),
		})
	if not gpLevels.is_empty():
		gpOut["levels"] = gpLevels
	return gpOut


# Whether the chain is switched ON for this project. / 本工程的链是否启用。
static func gpIsEnabled(gpChain: Dictionary) -> bool:
	return bool(gpChain.get("enabled", false))


# Ordered level ids. / 有序级别 id。
static func gpLevelIds(gpChain: Dictionary) -> Array[String]:
	var gpOut: Array[String] = []
	for gpRaw in gpChain.get("levels", []) as Array:
		gpOut.append(str((gpRaw as Dictionary).get("id", "")))
	return gpOut


# Build one signoff record. / 构建一条签出记录。
static func gpSignRecord(gpSheetId: String, gpLevelId: String, gpReviewer: String,
		gpAt: String, gpResult: String) -> Dictionary:
	return {
		"sheet_id": gpSheetId,
		"level": gpLevelId,
		"reviewer": gpReviewer,
		"at": gpAt,
		"result": gpResult,
	}


# Normalize a raw signoff list. / 归一化原始签出列表。
static func gpNormalizeSignoffs(gpRaw: Array) -> Array:
	var gpOut: Array = []
	for gpRawS in gpRaw:
		var gpS: Dictionary = gpRawS as Dictionary
		if gpS.is_empty() or str(gpS.get("sheet_id", "")).is_empty():
			continue
		var gpResult: String = str(gpS.get("result", ""))
		if gpResult != GP_RESULT_CONFIRMED and gpResult != GP_RESULT_COMMENTS_CLOSED:
			continue
		gpOut.append({
			"sheet_id": str(gpS.get("sheet_id", "")),
			"level": str(gpS.get("level", "")),
			"reviewer": str(gpS.get("reviewer", "")),
			"at": str(gpS.get("at", "")),
			"result": gpResult,
		})
	return gpOut


# The recorded result for one sheet+level ("" = never signed).
# 某图纸某级别的已录结果（"" = 从未签出）。
static func gpSignedResult(gpSignoffs: Array, gpSheetId: String, gpLevelId: String) -> String:
	for gpRaw in gpSignoffs:
		var gpS: Dictionary = gpRaw as Dictionary
		if str(gpS.get("sheet_id", "")) == gpSheetId \
				and str(gpS.get("level", "")) == gpLevelId:
			return str(gpS.get("result", ""))
	return ""


# Levels whose ASSIGNED reviewer is the sheet owner — T-4 self-review avoidance: those
# levels can never be validly signed and the manager must reassign. An unowned sheet
# blocks nothing.
# 被指派的校审者恰是图纸归属者的级别 —— T-4 自审回避：这些级别永远无法有效签出，
# 管理者必须改派。无主图纸不构成回避。
static func gpSelfBlockedLevels(gpChain: Dictionary, gpOwner: String) -> Array[String]:
	var gpOut: Array[String] = []
	if gpOwner.is_empty():
		return gpOut
	for gpRaw in gpChain.get("levels", []) as Array:
		var gpL: Dictionary = gpRaw as Dictionary
		if str(gpL.get("reviewer", "")) == gpOwner:
			gpOut.append(str(gpL.get("id", "")))
	return gpOut


# ---- CHAIN EDITING (W16b / ADR-50 amendment): pure list surgery for the manager's
# config dialog. The chain model was ALWAYS order-generic (any level count, any order);
# these helpers merely expose it. Ids are stable machine keys: reorder / rename keeps
# every in-flight state valid; REMOVE is the caller's responsibility to guard (see
# GPReviewWorkflow.gpSheetsPendingAt).
# ---- 链**编辑**（W16b / ADR-50 补充）：管理者配置弹窗的纯列表手术。链模型**本就**
# 顺序无关（任意级数、任意顺序）；这里只是把它暴露出来。级别 id 是稳定机器键：移序 /
# 改名不破坏任何在途状态；删除级别的在途防护由调用方负责（见 GPReviewWorkflow.gpSheetsPendingAt）。

# The first free "lvl<n>" id. / 第一个空闲的 "lvl<n>" id。
static func gpFreshLevelId(gpChain: Dictionary) -> String:
	var gpUsed: Dictionary = {}
	for gpRaw in gpChain.get("levels", []) as Array:
		gpUsed[str((gpRaw as Dictionary).get("id", ""))] = true
	var gpN: int = 1
	while gpUsed.has("lvl%d" % gpN):
		gpN += 1
	return "lvl%d" % gpN


# APPEND one level (fresh id, given display name). Pure: returns a new chain.
# 追加一级（新 id、给定显示名）。纯函数：返回新链。
static func gpAddLevel(gpChain: Dictionary, gpName: String) -> Dictionary:
	var gpOut: Dictionary = gpChain.duplicate(true)
	var gpLevels: Array = (gpOut.get("levels", []) as Array).duplicate(true)
	var gpId: String = gpFreshLevelId(gpChain)
	gpLevels.append({"id": gpId, "name": gpName, "reviewer": ""})
	gpOut["levels"] = gpLevels
	return gpOut


# REMOVE one level by id (absent id = unchanged). Pure: returns a new chain.
# 按 id 删除一级（id 缺席 = 原样）。纯函数：返回新链。
static func gpRemoveLevel(gpChain: Dictionary, gpLevelId: String) -> Dictionary:
	var gpOut: Dictionary = gpChain.duplicate(true)
	var gpLevels: Array = []
	for gpRaw in gpChain.get("levels", []) as Array:
		var gpL: Dictionary = gpRaw as Dictionary
		if str(gpL.get("id", "")) != gpLevelId:
			gpLevels.append(gpL.duplicate(true))
	gpOut["levels"] = gpLevels
	return gpOut


# MOVE one level by id one slot up (-1) or down (+1), clamped at the ends — the FLOW
# ORDER the sheet walks through. Pure: returns a new chain.
# 按 id 把某级上移（-1）或下移（+1）一格，端点截断 —— 这就是图纸的**流转顺序**。
# 纯函数：返回新链。
static func gpMoveLevel(gpChain: Dictionary, gpLevelId: String, gpDelta: int) -> Dictionary:
	var gpOut: Dictionary = gpChain.duplicate(true)
	var gpLevels: Array = (gpOut.get("levels", []) as Array).duplicate(true)
	for gpI in range(gpLevels.size()):
		var gpL: Dictionary = gpLevels[gpI] as Dictionary
		if str(gpL.get("id", "")) == gpLevelId:
			var gpJ: int = clampi(gpI + gpDelta, 0, gpLevels.size() - 1)
			if gpJ != gpI:
				var gpTmp: Dictionary = gpLevels[gpJ] as Dictionary
				gpLevels[gpJ] = gpL
				gpLevels[gpI] = gpTmp
			break
	gpOut["levels"] = gpLevels
	return gpOut


# RENAME one level's DISPLAY name (the id never changes). Pure: returns a new chain.
# 改某级的**显示名**（id 永不变）。纯函数：返回新链。
static func gpRenameLevel(gpChain: Dictionary, gpLevelId: String, gpName: String) -> Dictionary:
	var gpOut: Dictionary = gpChain.duplicate(true)
	var gpLevels: Array = (gpOut.get("levels", []) as Array).duplicate(true)
	for gpRaw in gpLevels:
		var gpL: Dictionary = gpRaw as Dictionary
		if str(gpL.get("id", "")) == gpLevelId:
			gpL["name"] = gpName
			break
	gpOut["levels"] = gpLevels
	return gpOut


# THE ISSUE GATE for one sheet. Returns the list of missing items (empty = pass); each item
# is {"code", "detail", "params"} so the UI can render a per-item checklist (ADR-48 dialog).
# W16 (ADR-50): gpFlows carries the workflow states — the flow check engages ONLY for a
# sheet that has ENTERED the workflow (a flow record exists), so a pre-W16 sheet with
# signoffs keeps the W15 semantics (progressive compatibility, no archive migration).
# 单张图纸的**出图闸**。返回缺项列表（空 = 放行）；每项 {"code", "detail", "params"}，
# 供 UI 渲染逐项核对清单（ADR-48 弹窗）。W16（ADR-50）：gpFlows 携带流程状态 —— 流程
# 检查**只对已进流程**的图纸生效（存在流程记录），前 W16 的有签出图纸保持 W15 语义
#（渐进兼容，零档案迁移）。
static func gpGate(gpChain: Dictionary, gpSignoffs: Array, gpComments: Array,
		gpSheetId: String, gpOwner: String, gpDrcPass: bool,
		gpHasRoster: bool, gpFlows: Array) -> Array[Dictionary]:
	var gpEnabled: bool = gpIsEnabled(gpChain)
	# Order 1: no roster AND no chain — the open-source default passes untouched.
	# 判定序 1：无名单且链未启用 —— 开源默认体验原样放行。
	if not gpHasRoster and not gpEnabled:
		return [] as Array[Dictionary]
	# Order 2: chain disabled (T-7 skip) — only DRC counts.
	# 判定序 2：链未启用（T-7 跳过）—— 只查 DRC。
	if not gpEnabled:
		var gpDrcOnly: Array[Dictionary] = []
		if not gpDrcPass:
			gpDrcOnly.append({"code": GP_GATE_DRC, "detail": "", "params": [] as Array})
		return gpDrcOnly
	# Order 3: the full chain. / 判定序 3：完整链。
	var gpMissing: Array[Dictionary] = []
	if not gpDrcPass:
		gpMissing.append({"code": GP_GATE_DRC, "detail": "", "params": [] as Array})
	# W16: the workflow check — only for sheets that entered the workflow (ADR-50).
	# W16：流程检查 —— 仅对进过流程的图纸生效（ADR-50）。
	if GPReviewWorkflow.gpHasFlow(gpFlows, gpSheetId):
		var gpFlowState: String = GPReviewWorkflow.gpStateFor(gpFlows, gpSheetId)
		if gpFlowState != GPReviewWorkflow.GP_ST_APPROVED:
			gpMissing.append({"code": GP_GATE_FLOW, "detail": gpFlowState,
				"params": [gpFlowState] as Array})
	var gpBlocked: Dictionary = {}
	for gpLvlId in gpSelfBlockedLevels(gpChain, gpOwner):
		gpBlocked[gpLvlId] = true
		gpMissing.append({"code": GP_GATE_SELF, "detail": str(gpLvlId),
			"params": [gpLvlId] as Array})
	for gpRaw in gpChain.get("levels", []) as Array:
		var gpL: Dictionary = gpRaw as Dictionary
		var gpLvlId: String = str(gpL.get("id", ""))
		if gpBlocked.has(gpLvlId):
			continue
		if gpSignedResult(gpSignoffs, gpSheetId, gpLvlId) == "":
			gpMissing.append({"code": GP_GATE_LEVEL, "detail": str(gpL.get("name", gpLvlId)),
				"params": [str(gpL.get("name", gpLvlId))] as Array})
	var gpOpen: int = GPReviewComment.gpOpenCount(gpComments, gpSheetId)
	if gpOpen > 0:
		gpMissing.append({"code": GP_GATE_COMMENTS, "detail": str(gpOpen),
			"params": [gpOpen] as Array})
	return gpMissing
