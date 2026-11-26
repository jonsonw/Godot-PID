class_name GPReviewCoordinator
extends RefCounted
# Copyright © 2026 Jonson Wang
#
# Session review STATE holder (W15 B4 / ADR-49 D3/D4): the normalized review payload synced
# from the archive on load, written back into every save, and consulted by the review UI
# (comment inbox, issue gate, chain dialog) and the gated exports.
# 会话校审**状态**持有者（W15 B4 / ADR-49 D3/D4）：载入时从存档同步归一化校审载荷，每次
# 保存回写，并供校审 UI（意见收件箱、出图闸、链设置）与受闸导出读取。
#
# WHY STATICS / 为何静态: exactly the GPPermissions precedent (ADR-49 D1) — the review
# state belongs to the SESSION, not to a widget; every consumer (menus, panels, dialogs)
# reaches it without contract churn; headless tests reset it first (static hygiene).
# 与 GPPermissions 同一先例（ADR-49 D1）——校审状态属于**会话**而非控件；所有消费方
#（菜单 / 面板 / 弹窗）零契约改动直达；headless 测试先重置（静态卫生）。
#
# Layer note / 分层注记: this lives in ui/ because its one dynamic input (the roster
# presence) and its one consumer (the shell) are ui-side; the MODEL and the GATE are pure
# core (GPReviewComment / GPReviewChain), the PERSISTENCE is io (GPReviewIo). This file
# holds no logic beyond state plumbing.
# 本文件住 ui/ 是因为其唯一的动态输入（名单存在性）与唯一消费方（外壳）在 ui 侧；模型与
# 闸是纯 core（GPReviewComment / GPReviewChain），持久化归 io（GPReviewIo）。
# 本文件除状态管线外不含任何逻辑。
#
# Coding rule: every variable declares its type explicitly; every function is static.
# 编码规范：所有变量显式声明类型；函数全部静态。

# The session review state (normalized). Empty dict = no archive loaded yet.
# 会话校审状态（已归一化）。空字典 = 尚未载入存档。
static var gpReview: Dictionary = {}

# The dedicated REVIEW MARK undo / redo stacks (op records; GPReviewMarkStack applies
# them). Separate from the main GPCommandStack on purpose — marks must not trip the
# ownership gate or the audit.
# 红笔标注**专属**撤销 / 重做栈（op 记录；由 GPReviewMarkStack 应用）。刻意与主
# GPCommandStack 分离 —— 标注不得触碰归属闸或审计。
static var gpUndoStack: Array = []
static var gpRedoStack: Array = []

# Whether the loaded archive carries a member roster (the D4 order-1 input).
# 载入的存档是否带成员名单（D4 判定序 1 的输入）。
static var gpHasRoster: bool = false

# The REVIEW LAYER visibility toggle (2026-11-26 ruling: marks + closed comments form a
# layer of their own — AUTO by default, i.e. a loop-closed sheet's ink is hidden; ON =
# force-visible for a temporary look). Session UI pref, reset with the project.
# **校审图层**显示开关（2026-11-26 拍板：红笔 + 已闭意见自成一层 —— 默认**自动**，即
# 闭环图纸的墨水默认隐藏；开 = 强制全显以便临时查看）。会话 UI 偏好，随工程重置。
static var gpReviewLayerOn: bool = false


# Reset everything (static hygiene for tests and for closing a project).
# 全部重置（测试与关闭工程的静态卫生）。
static func gpReset() -> void:
	gpReview = {}
	gpUndoStack = []
	gpRedoStack = []
	gpHasRoster = false
	gpReviewLayerOn = false
	gpExportWithMarks = false


# Sync from a load payload's "review" key (already normalized by GPReviewIo) and the
# roster presence. Legacy markups get ids backfilled here.
# 从载入载荷的 "review" 键（GPReviewIo 已归一化）与名单存在性同步。旧档标注在此回填 id。
static func gpSyncFromPayload(gpPayloadReview: Dictionary, gpMembers: Array) -> void:
	gpReview = gpPayloadReview
	if gpReview.is_empty():
		gpReview = GPReviewIo.gpEmptyReview()
	gpReview["markups"] = GPReviewMark.gpEnsureIds(gpReview.get("markups", []) as Array)
	gpHasRoster = not gpMembers.is_empty()


# The dict to ride into the next save. / 随下一次保存写出的字典。
static func gpReviewForSave() -> Dictionary:
	return gpReview


# The chain config (defaults when nothing synced). / 链配置（未同步时取默认）。
static func gpChain() -> Dictionary:
	if gpReview.is_empty():
		return GPReviewChain.gpDefaultChain()
	return gpReview.get("chain", GPReviewChain.gpDefaultChain()) as Dictionary


# Replace the chain config (manager action) and return the updated review.
# 替换链配置（管理者动作），返回更新后的校审。
static func gpSetChain(gpChain: Dictionary) -> Dictionary:
	if gpReview.is_empty():
		gpReview = GPReviewIo.gpEmptyReview()
	gpReview["chain"] = gpChain
	return gpReview


# Replace the comment list wholesale after a closed-loop mutation, keeping the reference
# identity of gpReview. / 闭环变更后整体替换意见表，保持 gpReview 的引用同一性。
static func gpSetComments(gpComments: Array) -> Dictionary:
	if gpReview.is_empty():
		gpReview = GPReviewIo.gpEmptyReview()
	gpReview["comments"] = gpComments
	return gpReview


# Find one comment by id (returns {} when absent). / 按 id 找一条意见（缺席返回 {}）。
static func gpCommentById(gpCommentId: String) -> Dictionary:
	for gpRaw in gpCommentsAll():
		var gpC: Dictionary = gpRaw as Dictionary
		if str(gpC.get("id", "")) == gpCommentId:
			return gpC
	return {}


# All comments (read-only view). / 全部意见（只读视图）。
static func gpCommentsAll() -> Array:
	if gpReview.is_empty():
		return [] as Array
	return gpReview.get("comments", []) as Array


# All signoffs (read-only view). / 全部签出（只读视图）。
static func gpSignoffs() -> Array:
	if gpReview.is_empty():
		return [] as Array
	return gpReview.get("signoffs", []) as Array


# ---- the review layer / 校审图层 ----

# Whether a sheet's review loop is CLOSED: it carries comments and every one of them is
# closed — the sheet is done, its ink hides by default (the layer toggle overrides).
# 某张图纸的校审闭环是否**已闭**：有意见且全部 closed —— 图纸已完结，其墨水默认隐藏
#（图层开关可临时显示）。
static func gpSheetLoopClosed(gpSheetId: String) -> bool:
	var gpCount: int = 0
	for gpRaw in gpCommentsAll():
		var gpC: Dictionary = gpRaw as Dictionary
		if str(gpC.get("sheet_id", "")) != gpSheetId:
			continue
		gpCount += 1
		if str(gpC.get("state", "")) != GPReviewComment.GP_STATE_CLOSED:
			return false
	return gpCount > 0


# Toggle the layer (menu action). Returns the new state. / 切换图层开关（菜单动作）。
# 返回新状态。
static func gpToggleReviewLayer() -> bool:
	gpReviewLayerOn = not gpReviewLayerOn
	return gpReviewLayerOn


# Export-with-marks toggle (2026-11-26 ruling: the checkable choice for print / PDF
# export). Session pref, reset with the project.
# 「导出含红笔标注」开关（2026-11-26 拍板：打印 / 导出 PDF 的**可勾选项**）。会话偏好，
# 随工程重置。
static var gpExportWithMarks: bool = false


# The marks to hand an exporter: the session markups when the toggle is on, else empty.
# 交给导出器的标注：开关开启时会话标注，否则为空。
static func gpExportMarks() -> Array:
	if not gpExportWithMarks:
		return [] as Array
	return gpCommentsMarkups()


static func gpToggleExportMarks() -> bool:
	gpExportWithMarks = not gpExportWithMarks
	return gpExportWithMarks


# Append one signoff record. / 追加一条签出记录。
static func gpAddSignoff(gpRecord: Dictionary) -> void:
	if gpReview.is_empty():
		gpReview = GPReviewIo.gpEmptyReview()
	var gpSigns: Array = (gpReview.get("signoffs", []) as Array).duplicate(true)
	gpSigns.append(gpRecord)
	gpReview["signoffs"] = gpSigns


# ---- mark op plumbing / 标注操作管线 ----

# Push an op onto the undo stack (clears redo). / 把 op 压入撤销栈（清空重做栈）。
static func gpPushOp(gpOp: Dictionary) -> void:
	gpUndoStack.append(gpOp)
	gpRedoStack = []


# Append one markup stroke (red pen; never in the loop). Ids are ensured over the whole
# list, the add op is recorded, and the STORED mark (with its id) is returned.
# 2026-11-26 ruling: ONLY the reviewer mutates marks — every mutation hard-gates
# gpCanAnnotate() here (the ONE enforcement point; UI disables are UX, this is the law).
# 追加一条红笔笔迹（不进闭环）。对全表确保 id、记录 add op，返回**落库后**的标注（带 id）。
# 2026-11-26 拍板：**仅校审者**可变更标注 —— 一切变更在此硬闸 gpCanAnnotate()（唯一执法点；
# UI 禁用是体验，此处才是法律）。
static func gpCanMutateMarks() -> bool:
	return GPPermissions.gpCanAnnotate()


static func gpAddMarkup(gpStroke: Dictionary) -> Dictionary:
	if not gpCanMutateMarks():
		return {}
	if gpReview.is_empty():
		gpReview = GPReviewIo.gpEmptyReview()
	var gpMarks: Array = (gpReview.get("markups", []) as Array).duplicate(true)
	gpMarks.append(gpStroke)
	var gpEnsured: Array = GPReviewMark.gpEnsureIds(gpMarks)
	gpReview["markups"] = gpEnsured
	var gpStored: Dictionary = gpEnsured[gpEnsured.size() - 1] as Dictionary
	gpPushOp(GPReviewMarkStack.gpOpAdd(gpStored))
	return gpStored


# Delete one mark by id (undoable). / 按 id 删除一条标注（可撤销）。
static func gpDeleteMark(gpMarkId: String) -> bool:
	if not gpCanMutateMarks():
		return false
	var gpMarks: Array = gpCommentsMarkups()
	for gpI in range(gpMarks.size()):
		var gpM: Dictionary = gpMarks[gpI] as Dictionary
		if str(gpM.get("id", "")) == gpMarkId:
			var gpOp: Dictionary = GPReviewMarkStack.gpOpDel([gpM], gpI)
			gpPushOp(gpOp)
			gpReview["markups"] = GPReviewMarkStack.gpApply(gpMarks, gpOp, true)
			return true
	return false


# Clear every mark of one sheet as ONE batch op (undoable). / 把一张图纸的全部标注作为
# **一个批量 op** 清除（可撤销）。
static func gpClearSheetMarks(gpSheetId: String) -> int:
	if not gpCanMutateMarks():
		return 0
	var gpMarks: Array = gpCommentsMarkups()
	var gpVictims: Array = []
	var gpIdx: int = -1
	for gpI in range(gpMarks.size()):
		var gpM: Dictionary = gpMarks[gpI] as Dictionary
		if str(gpM.get("sheet_id", "")) == gpSheetId:
			if gpIdx < 0:
				gpIdx = gpI
			gpVictims.append(gpM)
	if gpVictims.is_empty():
		return 0
	var gpOp: Dictionary = GPReviewMarkStack.gpOpDel(gpVictims, gpIdx)
	gpPushOp(gpOp)
	gpReview["markups"] = GPReviewMarkStack.gpApply(gpMarks, gpOp, true)
	return gpVictims.size()


# Move / retype one mark (before / after share the id; undoable).
# 移动 / 改写一条标注（前后同 id；可撤销）。
static func gpUpdateMark(gpBefore: Dictionary, gpAfter: Dictionary) -> bool:
	if not gpCanMutateMarks():
		return false
	if gpReview.is_empty() or gpBefore.is_empty():
		return false
	var gpOp: Dictionary = GPReviewMarkStack.gpOpMod(gpBefore, gpAfter)
	gpPushOp(gpOp)
	gpReview["markups"] = GPReviewMarkStack.gpApply(gpCommentsMarkups(), gpOp, true)
	return true


# Undo the last mark op; true when applied. / 撤销最近一个标注 op；有动作返回 true。
static func gpUndo() -> bool:
	if not gpCanMutateMarks():
		return false
	if gpUndoStack.is_empty():
		return false
	var gpOp: Dictionary = gpUndoStack.pop_back() as Dictionary
	if gpReview.is_empty():
		gpReview = GPReviewIo.gpEmptyReview()
	gpReview["markups"] = GPReviewMarkStack.gpApply(gpCommentsMarkups(), gpOp, false)
	gpRedoStack.append(gpOp)
	return true


# Redo the last undone op; true when applied. / 重做最近被撤销的 op；有动作返回 true。
static func gpRedo() -> bool:
	if not gpCanMutateMarks():
		return false
	if gpRedoStack.is_empty():
		return false
	var gpOp: Dictionary = gpRedoStack.pop_back() as Dictionary
	if gpReview.is_empty():
		gpReview = GPReviewIo.gpEmptyReview()
	gpReview["markups"] = GPReviewMarkStack.gpApply(gpCommentsMarkups(), gpOp, true)
	gpUndoStack.append(gpOp)
	return true


# All markups (read-only view). / 全部红笔标注（只读视图）。
static func gpCommentsMarkups() -> Array:
	if gpReview.is_empty():
		return [] as Array
	return gpReview.get("markups", []) as Array


# Replace the markup list wholesale after a clear / drop, keeping the reference identity of
# gpReview. / 清除 / 过滤后整体替换标注表，保持 gpReview 的引用同一性。
static func gpSetMarkups(gpMarks: Array) -> void:
	if gpReview.is_empty():
		gpReview = GPReviewIo.gpEmptyReview()
	gpReview["markups"] = gpMarks


# All notifications (read-only view). / 全部通知（只读视图）。
static func gpNotifications() -> Array:
	if gpReview.is_empty():
		return [] as Array
	return gpReview.get("notifications", []) as Array


# Append one notification (reviewer -> designer hand-off). / 追加一条通知（校审者 → 设计人交接）。
static func gpAddNotification(gpRecord: Dictionary) -> void:
	if gpReview.is_empty():
		gpReview = GPReviewIo.gpEmptyReview()
	var gpNotifs: Array = (gpReview.get("notifications", []) as Array).duplicate(true)
	gpNotifs.append(gpRecord)
	gpReview["notifications"] = gpNotifs


# Unread notifications addressed TO gpUser. / 发给 gpUser 的未读通知数。
static func gpUnreadCount(gpUser: String) -> int:
	var gpN: int = 0
	for gpRaw in gpNotifications():
		var gpRec: Dictionary = gpRaw as Dictionary
		if str(gpRec.get("to", "")) == gpUser and str(gpRec.get("read_at", "")) == "":
			gpN += 1
	return gpN


# Mark every notification TO gpUser as read (stamps read_at; no-op with none). Opening the
# comment inbox IS the reading act — one honest rule, no read-receipt ceremony.
# 把发给 gpUser 的通知全部标记已读（盖 read_at；无通知即无操作）。打开意见收件箱**就是**
# 阅读动作 —— 一条诚实的规则，不搞回执仪式。
static func gpMarkNotificationsRead(gpUser: String) -> void:
	var gpNotifs: Array = (gpReview.get("notifications", []) as Array).duplicate(true)
	var gpChanged: bool = false
	for gpI in range(gpNotifs.size()):
		var gpRec: Dictionary = gpNotifs[gpI] as Dictionary
		if str(gpRec.get("to", "")) == gpUser and str(gpRec.get("read_at", "")) == "":
			gpRec["read_at"] = Time.get_datetime_string_from_system()
			gpNotifs[gpI] = gpRec
			gpChanged = true
	if gpChanged:
		gpReview["notifications"] = gpNotifs
