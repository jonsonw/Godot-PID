class_name GPReviewChainDialog
extends RefCounted
# Copyright © 2026 Jonson Wang
#
# The review-chain CONFIG dialog (W15 B4 + W16b amendment / ADR-49 D4 + ADR-50), manager-
# only. A FULL chain editor over the order-generic model: switch the chain ON/OFF (T-7),
# ADD / REMOVE levels (2, 3, 4+ ... any count), MOVE levels up/down (that IS the flow
# order the sheet walks through), rename levels, and assign a reviewer per level.
# Edits land on a WORKING COPY and re-render the rows immediately; Save commits once
# through GPReviewCoordinator. A level with in-flight sheets (state in:<id>) refuses to
# be removed — the manager returns or signs those sheets first (no hidden transitions).
# 校审链**配置**弹窗（W15 B4 + W16b 补充 / ADR-49 D4 + ADR-50），仅管理者。覆盖顺序无关
# 模型的**完整编辑器**：启用/停用（T-7）、增删级别（2、3、4+…任意级数）、上移/下移
#（即图纸的**流转顺序**）、改名、逐级指派校审者。编辑落在**工作副本**上并即时重渲染；
# 保存时经 GPReviewCoordinator 一次性提交。有在途图纸（in:<id>）的级别拒绝删除 ——
# 管理者须先退回或签出（不做任何隐藏状态迁移）。
#
# The dialog is rebuilt per open; row re-render on every mutation (R7: member-Callable
# binds, no lambda captures; the working copy rides by reference).
# 弹窗按次重建；每次变更即重渲染行（R7：成员 Callable 绑定，无 lambda 捕获；工作副本
# 按引用随行）。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量显式声明类型。

# Open the config dialog; refuse honestly for non-managers.
# 打开配置弹窗；非管理者如实拒绝。
static func gpOpen(gpHost: GPShellHost) -> void:
	if not GPPermissions.gpSessionRoles().has("manager"):
		gpHost.gpSetState("review.err_manager_only", [])
		return
	var gpWin: Window = Window.new()
	gpWin.title = I18n.gpTr("review.chain_title")
	# X-close law (2026-11-29): Godot never auto-closes on the native X — wire it.
	# X 键铁律（2026-11-29）：Godot 原生 X 从不自动关窗 —— 必须接线。
	gpWin.close_requested.connect(gpWin.queue_free)
	gpWin.unresizable = false
	gpWin.visible = false
	gpWin.min_size = Vector2i(600, 480)
	var gpRoot: Control = Control.new()
	gpRoot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gpRoot.custom_minimum_size = Vector2(580, 440)
	gpWin.add_child(gpRoot)
	var gpV: VBoxContainer = VBoxContainer.new()
	gpV.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gpRoot.add_child(gpV)
	# The WORKING COPY: every edit mutates this dict; Save commits it once.
	# **工作副本**：所有编辑改这个字典；保存时一次性提交。
	var gpWc: Dictionary = GPReviewChain.gpNormalize(GPReviewCoordinator.gpChain())
	# The T-7 switch. / T-7 开关。
	var gpEnable: CheckButton = CheckButton.new()
	gpEnable.text = I18n.gpTr("review.chain_enable")
	gpEnable.button_pressed = GPReviewChain.gpIsEnabled(gpWc)
	gpEnable.toggled.connect(gpEnableToggled.bind(gpWc))
	gpV.add_child(gpEnable)
	var gpHint: Label = Label.new()
	gpHint.text = I18n.gpTr("review.chain_hint")
	gpHint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	gpHint.modulate = Color(0.4, 0.45, 0.5)
	gpV.add_child(gpHint)
	# The scrollable level rows (re-rendered on every mutation).
	# 可滚动的级别行（每次变更即重渲染）。
	var gpScroll: ScrollContainer = ScrollContainer.new()
	gpScroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gpScroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	gpV.add_child(gpScroll)
	var gpRows: VBoxContainer = VBoxContainer.new()
	gpRows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpScroll.add_child(gpRows)
	# The add-level button. / 加级按钮。
	var gpAdd: Button = Button.new()
	gpAdd.text = I18n.gpTr("review.chain_add")
	gpAdd.pressed.connect(gpAddPressed.bind(gpHost, gpWc, gpRows, gpWin))
	gpV.add_child(gpAdd)
	var gpSpacer: Control = Control.new()
	gpSpacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gpV.add_child(gpSpacer)
	var gpSaveRow: HBoxContainer = HBoxContainer.new()
	gpV.add_child(gpSaveRow)
	var gpSave: Button = Button.new()
	gpSave.text = I18n.gpTr("sl.save")
	gpSave.pressed.connect(gpSavePressed.bind(gpHost, gpWc, gpWin))
	gpSaveRow.add_child(gpSave)
	var gpCancel: Button = Button.new()
	gpCancel.text = I18n.gpTr("sl.cancel")
	gpCancel.pressed.connect(gpWin.queue_free)
	gpSaveRow.add_child(gpCancel)
	gpHost.add_child(gpWin)
	gpRebuildRows(gpHost, gpWc, gpRows, gpWin)
	gpWin.popup_centered()


# Re-render ALL rows from the working copy (clear + rebuild; cheap at dialog scale).
# 从工作副本重渲染**全部**行（清空 + 重建；弹窗规模下足够廉价）。
static func gpRebuildRows(gpHost: GPShellHost, gpWc: Dictionary, gpRows: VBoxContainer,
		gpWin: Window) -> void:
	for gpChild in gpRows.get_children():
		gpChild.queue_free()
	var gpRoster: Array[String] = gpRosterUsers(gpHost)
	var gpLevels: Array = gpWc.get("levels", []) as Array
	var gpI: int = 0
	for gpRaw in gpLevels:
		var gpL: Dictionary = gpRaw as Dictionary
		var gpId: String = str(gpL.get("id", ""))
		var gpRow: HBoxContainer = HBoxContainer.new()
		gpRows.add_child(gpRow)
		var gpOrd: Label = Label.new()
		gpOrd.text = "%d." % (gpI + 1)
		gpOrd.custom_minimum_size = Vector2(28, 0)
		gpRow.add_child(gpOrd)
		# Rename on submit (rebuild keeps it honest without per-keystroke churn).
		# 提交时改名（重建保持一致性，不做逐键刷新）。
		var gpName: LineEdit = LineEdit.new()
		gpName.text = str(gpL.get("name", gpId))
		gpName.custom_minimum_size = Vector2(110, 0)
		gpName.text_submitted.connect(gpNameSubmitted.bind(gpHost, gpWc, gpId, gpRows, gpWin))
		gpRow.add_child(gpName)
		# The reviewer picker mutates the working copy directly (no rebuild needed).
		# 校审者选择器直接改工作副本（无需重建）。
		var gpPick: OptionButton = OptionButton.new()
		gpPick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		gpPick.add_item(I18n.gpTr("review.assign_none"))
		gpPick.set_item_metadata(0, "")
		var gpSel: int = 0
		var gpCurrent: String = str(gpL.get("reviewer", ""))
		var gpJ: int = 1
		for gpUser in gpRoster:
			gpPick.add_item(str(gpUser))
			gpPick.set_item_metadata(gpJ, str(gpUser))
			if str(gpUser) == gpCurrent:
				gpSel = gpJ
			gpJ += 1
		gpPick.select(gpSel)
		gpPick.item_selected.connect(gpReviewerPicked.bind(gpPick, gpWc, gpId))
		gpRow.add_child(gpPick)
		# Up / down = THE FLOW ORDER. / 上移 / 下移 = 流转顺序。
		var gpUp: Button = Button.new()
		gpUp.text = I18n.gpTr("review.chain_up")
		gpUp.disabled = gpI == 0
		gpUp.pressed.connect(gpMovePressed.bind(gpHost, -1, gpWc, gpId, gpRows, gpWin))
		gpRow.add_child(gpUp)
		var gpDown: Button = Button.new()
		gpDown.text = I18n.gpTr("review.chain_down")
		gpDown.disabled = gpI >= gpLevels.size() - 1
		gpDown.pressed.connect(gpMovePressed.bind(gpHost, 1, gpWc, gpId, gpRows, gpWin))
		gpRow.add_child(gpDown)
		# Remove: last level stays; busy levels refuse at press time.
		# 删除：至少保留一级；有在途图纸的级在按下时如实拒绝。
		var gpDel: Button = Button.new()
		gpDel.text = I18n.gpTr("review.chain_remove")
		gpDel.disabled = gpLevels.size() <= 1
		gpDel.pressed.connect(gpRemovePressed.bind(gpHost, gpWc, gpId, gpRows, gpWin))
		gpRow.add_child(gpDel)
		gpI += 1


# T-7 switch: mutate the working copy only; Save commits.
# T-7 开关：只改工作副本；保存时提交。
static func gpEnableToggled(gpPressed: bool, gpWc: Dictionary) -> void:
	gpWc["enabled"] = gpPressed


# Rename on submit — only the DISPLAY name; the id never moves.
# 提交时改名 —— 只动**显示名**；id 永不变。
static func gpNameSubmitted(gpText: String, gpHost: GPShellHost, gpWc: Dictionary,
		gpLevelId: String, gpRows: VBoxContainer, gpWin: Window) -> void:
	var gpClean: String = gpText.strip_edges()
	if gpClean.is_empty():
		gpHost.gpSetState("review.chain_err_name", [])
		return
	GPReviewChain.gpRenameLevel(gpWc, gpLevelId, gpClean)
	gpRebuildRows(gpHost, gpWc, gpRows, gpWin)


# Reviewer picked: write the picker's metadata straight into the working copy.
# 选定校审者：把选择器 metadata 直接写进工作副本。
static func gpReviewerPicked(gpIndex: int, gpPick: OptionButton, gpWc: Dictionary,
		gpLevelId: String) -> void:
	if gpIndex < 0 or gpPick == null:
		return
	var gpNew: String = str(gpPick.get_item_metadata(gpIndex))
	for gpRaw in gpWc.get("levels", []) as Array:
		var gpL: Dictionary = gpRaw as Dictionary
		if str(gpL.get("id", "")) == gpLevelId:
			gpL["reviewer"] = gpNew
			break


# Move one slot up/down and re-render. / 上/下移一格并重渲染。
static func gpMovePressed(gpHost: GPShellHost, gpDelta: int, gpWc: Dictionary,
		gpLevelId: String, gpRows: VBoxContainer, gpWin: Window) -> void:
	var gpNew: Dictionary = GPReviewChain.gpMoveLevel(gpWc, gpLevelId, gpDelta)
	gpWc["levels"] = gpNew.get("levels", [] as Array)
	gpRebuildRows(gpHost, gpWc, gpRows, gpWin)


# Append one level with a default display name and re-render.
# 追加一级（默认显示名）并重渲染。
static func gpAddPressed(gpHost: GPShellHost, gpWc: Dictionary, gpRows: VBoxContainer,
		gpWin: Window) -> void:
	var gpName: String = I18n.gpTr("review.chain_level_default") \
		% str((gpWc.get("levels", []) as Array).size() + 1)
	var gpNew: Dictionary = GPReviewChain.gpAddLevel(gpWc, gpName)
	gpWc["levels"] = gpNew.get("levels", [] as Array)
	gpRebuildRows(gpHost, gpWc, gpRows, gpWin)


# Remove one level — REFUSE honestly when sheets are pending at it (no hidden
# transitions: the manager returns or signs those sheets first).
# 删除一级 —— 有在途图纸时**如实拒绝**（不做隐藏迁移：管理者须先退回或签出）。
static func gpRemovePressed(gpHost: GPShellHost, gpWc: Dictionary, gpLevelId: String,
		gpRows: VBoxContainer, gpWin: Window) -> void:
	if (gpWc.get("levels", []) as Array).size() <= 1:
		gpHost.gpSetState("review.chain_err_empty", [])
		return
	var gpPending: Array[String] = GPReviewWorkflow.gpSheetsPendingAt(
		GPWorkflowCoordinator.gpFlows(), gpLevelId)
	if not gpPending.is_empty():
		gpHost.gpSetState("review.chain_err_busy", [gpLevelName(gpWc, gpLevelId),
			gpPending.size()])
		return
	var gpNew: Dictionary = GPReviewChain.gpRemoveLevel(gpWc, gpLevelId)
	gpWc["levels"] = gpNew.get("levels", [] as Array)
	gpRebuildRows(gpHost, gpWc, gpRows, gpWin)


# SAVE: final guards (no empty chain, no removal of busy levels), then commit the
# working copy through the coordinator, audit, dirty, status, close.
# 保存：终检（链非空、不删在途级），随后经协调者提交工作副本、审计、标脏、播报、关窗。
static func gpSavePressed(gpHost: GPShellHost, gpWc: Dictionary, gpWin: Window) -> void:
	if (gpWc.get("levels", []) as Array).is_empty():
		gpHost.gpSetState("review.chain_err_empty", [])
		return
	# Removal guard, checked against the LIVE flows (a row's remove button only checks
	# at press time; a sheet may have been submitted meanwhile).
	# 删除防护，对照**实时** flows（行按钮只在按下时查一次；期间可能有图纸刚提交）。
	var gpOldIds: Dictionary = {}
	for gpRaw in GPReviewCoordinator.gpChain().get("levels", []) as Array:
		gpOldIds[str((gpRaw as Dictionary).get("id", ""))] = true
	for gpRaw in gpWc.get("levels", []) as Array:
		gpOldIds.erase(str((gpRaw as Dictionary).get("id", "")))
	for gpGoneId: String in gpOldIds.keys():
		var gpPending: Array[String] = GPReviewWorkflow.gpSheetsPendingAt(
			GPWorkflowCoordinator.gpFlows(), gpGoneId)
		if not gpPending.is_empty():
			# The removed id lives only in the OLD chain — take its display name there.
			# 已删的 id 只在**旧链**里 —— 显示名从旧链取。
			gpHost.gpSetState("review.chain_err_busy", [gpLevelName(
				GPReviewCoordinator.gpChain(), gpGoneId), gpPending.size()])
			return
	# W16c: capture the PREVIOUS chain first — it defines what the role cells currently
	# hold as their auto value (the gpAssignNumber law: previous auto follows, manual
	# stays). The save then auto-fills every sheet's 设计/校对/审核/审定 from the new
	# assignments + sheet ownership (ADR-50 D8).
	# W16c：先捕获**旧链** —— 角色格当前显示的自动值由它定义（gpAssignNumber 法则：
	# 上一个自动值跟随更新，手填保持）。保存随后用新指派 + 图纸归属自动填写每张图的
	# 设计/校对/审核/审定（ADR-50 D8）。
	var gpPrevChain: Dictionary = GPReviewCoordinator.gpChain()
	GPReviewCoordinator.gpSetChain(GPReviewChain.gpNormalize(gpWc))
	var gpFilled: int = -1
	if gpHost.gpCenter != null:
		gpFilled = GPAutoRoles.gpFillAll(gpHost.gpCenter.gpToSheets(),
			GPReviewCoordinator.gpChain(), gpPrevChain)
	GPAuditWriter.gpRecord(gpHost.gpCurrentUser, "review.chain_set",
		str((gpWc.get("levels", []) as Array).size()),
		str(gpWc.get("enabled", false)))
	if gpHost.gpDocManager != null:
		gpHost.gpDocManager.gpMarkDirty()
	if gpFilled > 0:
		gpHost.gpSetState("status.chain_autofill", [gpFilled])
	else:
		gpHost.gpSetState("status.review_chain_set", [])
	# W16i discoverability: when the chain is ENABLED, bring the right-dock review panel
	# tab to front — the flow strip (the designer's "submit to next step" button) rides at
	# its top, and a chain that stays invisible is a chain that was never enabled.
	# W16i 可发现性：链**启用**时把右栏切到校审面板标签 —— 流程条（设计者的「提交下一级」
	# 按钮）挂在其顶部；存而不显的链等于没启用。
	if bool(gpWc.get("enabled", false)) and gpHost.gpTabs != null:
		var gpTabI: int = 0
		for gpChild in gpHost.gpTabs.get_children():
			if gpChild is GPReviewPanel:
				gpHost.gpTabs.current_tab = gpTabI
				break
			gpTabI += 1
	gpWin.queue_free()


# Display name of a level id in a chain (the id itself as the fallback).
# 链中某级别 id 的显示名（兜底显示 id 本身）。
static func gpLevelName(gpChain: Dictionary, gpLevelId: String) -> String:
	for gpRaw in gpChain.get("levels", []) as Array:
		var gpL: Dictionary = gpRaw as Dictionary
		if str(gpL.get("id", "")) == gpLevelId:
			return str(gpL.get("name", gpLevelId))
	return gpLevelId


# Enabled usernames from the identity coordinator's roster.
# 身份协调者名单中的启用用户名。
static func gpRosterUsers(gpHost: GPShellHost) -> Array[String]:
	var gpOut: Array[String] = []
	if gpHost == null or gpHost.gpIdentity == null:
		return gpOut
	for gpMember in gpHost.gpIdentity.gpMembers:
		var gpM: Dictionary = gpMember as Dictionary
		if gpM.is_empty() or not bool(gpM.get("enabled", true)):
			continue
		var gpUser: String = str(gpM.get("user", ""))
		if not gpUser.is_empty():
			gpOut.append(gpUser)
	return gpOut
