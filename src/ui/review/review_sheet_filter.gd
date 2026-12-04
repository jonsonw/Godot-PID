class_name GPReviewSheetFilter
extends RefCounted
# Copyright © 2026 Jonson Wang
#
# W16l: the REVIEWER'S NOISE FILTER (2026-12-04 user ruling). A pure-reviewer session
# (toolbox + annotate, no sheet-edit, chain ON) sees ONLY the sheets pending at a level
# assigned to them — or at an unassigned level, which any reviewer may take (the same
# admission law as gpSignAndAdvance). Draft / approved / other-level tabs are HIDDEN on
# the tab bar; the active tab, if it fell out of the queue, hands over to the first
# visible one; an empty queue says so honestly. Designer / manager / local sessions —
# and a chain-OFF world (the W15 semantics) — see every tab: the same call IS the reset
# path (idempotent).
# **校审者的噪音过滤**（2026-12-04 用户拍板）。纯校审会话（有工具箱 + 批注能力、无图纸
# 编辑能力、链启用）只看到停在**指派给他级别**的图纸 —— 或未指派级别（任何校审者皆可审，
# 与 gpSignAndAdvance 同一条接纳法则）。草稿 / 已审定 / 他级标签在标签栏**隐藏**；活动
# 标签若掉出队列，让位给第一个可见标签；队列为空则如实告知。设计者 / 管理员 / local 会话
# —— 以及链停用的世界（W15 语义）—— 看全部：同一调用即复位路径（幂等）。
#
# Wiring / 接线: called from GPReviewToolbox.gpApply (every session change) and from the
# toolbox's GPReviewListeners hook (comment / chain / flow changes move the queue).
# 调用点：GPReviewToolbox.gpApply（每次会话变化）与工具箱的 GPReviewListeners 钩子
#（意见 / 链 / 流程变更会移动队列）。
#
# Coding rule: every variable declares its type explicitly; every function is static.
# 编码规范：所有变量显式声明类型；函数全部静态。


# THE switch (idempotent): hide the noise tabs, keep the active tab honest.
# **唯一**开关（幂等）：隐藏噪音标签，活动标签保持诚实。

# W16q: the ESCAPE HATCH knob (2026-12-04 user ruling) — reviewing often needs OTHER
# sheets as reference, so a static session flag lifts the pending-only filter to show
# ALL tabs. Any non-pure apply resets it (a session switch never leaks the knob).
# W16q：**逃生口**旋钮（2026-12-04 用户拍板）—— 校审常需**其他**图纸作参考，静态会话
# 旗标解除「只看待审」过滤、显示全部标签。任何非纯校审套用即复位（切换会话不泄漏旋钮）。
static var gpShowAll: bool = false


# The pure-reviewer predicate, shared by the filter and the toolbox toggle's visibility.
# 纯校审会话判据，过滤器与工具箱开关的可见性共用。
static func gpIsPureSession() -> bool:
	return GPReviewToolbox.gpWantsToolbox() \
		and GPPermissions.gpCanAnnotate() \
		and GPReviewChain.gpIsEnabled(GPReviewCoordinator.gpChain())


# The toggle's entry: record the knob and re-apply at once (a null host just records —
# the next apply honors it). / 开关的入口：记录旋钮并立即重套（null 宿主只记录 —— 下一次
# 套用生效）。
static func gpSetShowAll(gpHost: GPShellHost, gpOn: bool) -> void:
	gpShowAll = gpOn
	gpApply(gpHost)


static func gpApply(gpHost: GPShellHost) -> void:
	if gpHost == null or gpHost.gpCenter == null:
		return
	var gpSession: bool = gpIsPureSession()
	if not gpSession:
		gpShowAll = false
	var gpPure: bool = gpSession and not gpShowAll
	var gpVisible: Dictionary = {}
	if gpPure:
		for gpRawId in GPReviewWorkflow.gpVisibleForReviewer(
				GPWorkflowCoordinator.gpFlows(), GPReviewCoordinator.gpChain(),
				GPPermissions.gpSessionUser):
			gpVisible[str(gpRawId)] = true
	var gpSheets: Array = gpHost.gpCenter.gpToSheets()
	var gpBar: TabBar = gpHost.gpCenter.gpTabBar
	# Race guard: at login the sheet list and the tab bar can be transiently out of
	# step (sheets added before their tabs) — clamp to the smaller count, the
	# listeners hook re-runs this once the bar catches up. (W16p fix 2026-12-04)
	# 竞态护栏：登录瞬间图纸列表与标签栏可能瞬态不同步（标签尚未建）——按较小值
	# 钳制；标签栏补齐后监听器钩子会再次触发本调用完成校准。（W16p 修复 2026-12-04）
	var gpCount: int = mini(gpSheets.size(), gpBar.tab_count)
	var gpActiveHidden: bool = false
	for gpI in gpCount:
		var gpS: GPSheet = gpSheets[gpI] as GPSheet
		var gpHide: bool = gpPure and (gpS == null or not gpVisible.has(gpS.gpId))
		gpBar.set_tab_hidden(gpI, gpHide)
		if gpHide and gpBar.current_tab == gpI:
			gpActiveHidden = true
	if not gpActiveHidden:
		return
	var gpFirst: int = -1
	for gpI in gpCount:
		if not gpBar.is_tab_hidden(gpI):
			gpFirst = gpI
			break
	if gpFirst >= 0:
		gpBar.current_tab = gpFirst
	elif gpPure:
		gpHost.gpSetState("flow.filter_none", [])
