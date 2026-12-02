class_name GPAutoRoles
extends RefCounted
# Copyright © 2026 Jonson Wang
#
# The TITLE-BLOCK ROLE AUTO-FILL (W16c / ADR-50 D8): the frame's role cells —
# 设计 designed / 校对 checked / 审核 approved / 审定 final — fill themselves from the
# review-chain assignments and the sheet owner, exactly when the manager finishes
# configuring: a chain save fills EVERY sheet; an ownership transfer re-fills that one
# sheet. The 4th role cell exists since this change (GP_TB_FIELDS role row is 4 cells
# wide); the renderer / title-block dialog / print model all iterate the SAME table, so
# they pick the new cell up with zero further wiring.
# 图签**角色自动填写**（W16c / ADR-50 D8）：图框角色格 —— 设计 / 校对 / 审核 / 审定 ——
# 在管理员配置完成的那一刻自动落名：链保存填写**全部**图纸；归属转移重填那一格图纸。
# 第 4 个角色格随本刀落地（GP_TB_FIELDS 角色行改 4 格）；渲染器 / 图签弹窗 / 打印模型
# 遍历的是**同一张表**，零额外接线即拾起新格。
#
# THE WRITE LAW (mirrors gpAssignNumber, NOT gpApplyProjectInfo): a role cell takes the
# new auto value when it is EMPTY or STILL SHOWS THE PREVIOUS AUTO VALUE — a hand-typed
# value is NEVER overwritten. "Previous auto value" = what the PREVIOUS configuration
# would have filled (the pre-save chain, the pre-transfer owner), passed in by the
# caller. That is exactly how "regenerate numbers" survives hand-edited exceptions, so
# role reassignment keeps following the chain while manual signatures stay sacred.
# **写值法则**（镜像 gpAssignNumber，非 gpApplyProjectInfo）：角色格在**为空**或**仍显示
# 上一个自动值**时接受新自动值 —— 手打值永不被覆盖。"上一个自动值" = 上一次配置本会填的
# 值（保存前的链、转移前的归属人），由调用方传入。这与「重编图纸编号可在有例外的工程上
# 安全运行」是同一条法则：改派持续跟随链，而手写签名始终神圣。
#
# WHY APP, NOT core/model: sheet.gd sits frozen at its budget cap (965/965) — the blade
# lives here and only touches PUBLIC sheet API (gpTitleBlock, gpSheetChanged).
# 为何落 app 而非 core/model：sheet.gd 被预算门钉死在 965/965 —— 本刀只碰图纸的**公有**
# API（gpTitleBlock、gpSheetChanged）。
#
# Coding rule: every variable declares its type explicitly; every function is static.
# 编码规范：所有变量显式声明类型；函数全部静态。

# Role cell -> its chain levels: the DEFAULT level id wins; the display NAME is the
# fallback (a chain with custom ids but standard Chinese names still lands).
# 角色格 -> 对应链级：默认级别 id 优先；显示名为兜底（自定义 id 但标准中文名的链照样落位）。
const GP_ROLE_LEVELS: Dictionary = {
	"checked": {"ids": ["check"], "names": ["校对", "校核"]},
	"approved": {"ids": ["audit"], "names": ["审核"]},
	"final": {"ids": ["approve"], "names": ["审定"]},
}


# The role sources for ONE owner under ONE chain. designed <- owner (chain-independent);
# the three reviewer cells <- the assigned level, ONLY when the chain is ON.
# 某归属人在某链下的角色源。设计 <- 归属人（与链无关）；三个校审格 <- 对应指派级，
# 仅当链启用。
static func gpSourcesFor(gpOwner: String, gpChain: Dictionary) -> Dictionary:
	var gpOut: Dictionary = {"designed": gpOwner}
	if GPReviewChain.gpIsEnabled(gpChain):
		for gpKeyRaw in GP_ROLE_LEVELS.keys():
			var gpKey: String = str(gpKeyRaw)
			gpOut[gpKey] = gpLevelReviewerFor(gpChain, gpKey)
	return gpOut


# The assigned reviewer for ONE role cell ("" when unassigned / no matching level).
# 某角色格对应的被指派校审者（未指派 / 无匹配级为空）。
static func gpLevelReviewerFor(gpChain: Dictionary, gpFieldKey: String) -> String:
	var gpSpec: Dictionary = GP_ROLE_LEVELS.get(gpFieldKey, {}) as Dictionary
	var gpIds: Array = gpSpec.get("ids", []) as Array
	var gpNames: Array = gpSpec.get("names", []) as Array
	var gpFallback: String = ""
	for gpRaw in gpChain.get("levels", []) as Array:
		var gpL: Dictionary = gpRaw as Dictionary
		if gpIds.has(str(gpL.get("id", ""))):
			return str(gpL.get("reviewer", ""))
		if gpFallback == "" and gpNames.has(str(gpL.get("name", ""))) \
				and gpFallback != str(gpL.get("reviewer", "")):
			gpFallback = str(gpL.get("reviewer", ""))
	return gpFallback


# Fill ONE sheet. [param gpPrevOwner] / [param gpPrevChain] carry what the PREVIOUS
# configuration would have filled (owner unchanged at a chain save -> pass the current
# owner; chain unchanged at a transfer -> pass the current chain). Returns true when
# anything changed (the sheet repaints on its own signal).
# 填一张图纸。[param gpPrevOwner] / [param gpPrevChain] 携带**上一次**配置本会填的值
#（链保存时归属未变 → 传当前归属人；转移时链未变 → 传当前链）。有任何变化返回 true
#（图纸经自身信号重绘）。
static func gpFillSheet(gpSheet: GPSheet, gpChain: Dictionary, gpPrevOwner: String,
		gpPrevChain: Dictionary) -> bool:
	if gpSheet == null:
		return false
	var gpNew: Dictionary = gpSourcesFor(gpSheet.gpOwner, gpChain)
	var gpPrev: Dictionary = gpSourcesFor(gpPrevOwner, gpPrevChain)
	var gpChanged: bool = false
	for gpKeyRaw in gpNew.keys():
		var gpKey: String = str(gpKeyRaw)
		var gpVal: String = str(gpNew[gpKey])
		if gpVal.strip_edges() == "":
			continue
		if not _gpWritable(gpSheet, gpKey, gpVal, str(gpPrev.get(gpKey, ""))):
			continue
		gpSheet.gpTitleBlock[gpKey] = {"caption": str((gpSheet.gpTitleBlock.get(gpKey, {})
			as Dictionary).get("caption", "")), "value": {"zh": gpVal, "en": gpVal}}
		gpChanged = true
	if gpChanged:
		gpSheet.gpSheetChanged.emit()
	return gpChanged


# Fill EVERY sheet; returns the number of sheets that actually changed (the status line's
# honest count — sheets already correct cost nothing and report nothing).
# 填**全部**图纸；返回真正发生变化的图纸数（状态栏的诚实计数 —— 已正确的图纸零写入、
# 零计数）。
static func gpFillAll(gpSheets: Array, gpChain: Dictionary,
		gpPrevChain: Dictionary) -> int:
	var gpN: int = 0
	for gpRaw in gpSheets:
		var gpS: GPSheet = gpRaw as GPSheet
		if gpS != null and gpFillSheet(gpS, gpChain, gpS.gpOwner, gpPrevChain):
			gpN += 1
	return gpN


# THE WRITE LAW, mechanically: writable when the cell is empty, already correct (a
# no-op write would still dirty the archive), or still showing the PREVIOUS auto value.
# **写值法则**的实现：格为空、已是正确值（无变化写也会弄脏档案）、或仍显示上一个自动值
# 时才可写。
static func _gpWritable(gpSheet: GPSheet, gpKey: String, gpVal: String,
		gpPrevAuto: String) -> bool:
	var gpEntry: Variant = gpSheet.gpTitleBlock.get(gpKey)
	if gpEntry == null:
		return true
	var gpE: Dictionary = gpEntry as Dictionary
	var gpVal0: Variant = gpE.get("value", null)
	var gpV: Dictionary = gpVal0 as Dictionary if gpVal0 is Dictionary else gpE
	var gpZh: String = str(gpV.get("zh", "")).strip_edges()
	var gpEn: String = str(gpV.get("en", "")).strip_edges()
	if gpZh == "" and gpEn == "":
		return true
	if gpZh == gpVal or gpEn == gpVal:
		return false
	return gpZh == gpPrevAuto or gpEn == gpPrevAuto
