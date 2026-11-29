class_name GPReviewChainDialog
extends RefCounted
# Copyright © 2026 Jonson Wang
#
# The review-chain CONFIG dialog (W15 B4 / ADR-49 D4), manager-only: switch the chain ON
# or OFF (T-7: small projects / solo designers / draft issues may skip the three stages
# entirely) and assign a reviewer per level. Written through GPReviewCoordinator so the
# next save carries it; the gate reads it live.
# 校审链**配置**弹窗（W15 B4 / ADR-49 D4），仅管理者：启用 / 停用整条链（T-7：小型项目 /
# 独立设计师 / draft 方案版可整体跳过三级），并逐级指派校审者。经 GPReviewCoordinator 写入，
# 下一次保存随行；出图闸实时读取。
#
# The dialog is rebuilt per open (R7: member-Callable binds, no lambda captures).
# 弹窗按次重建（R7：成员 Callable 绑定，无 lambda 捕获）。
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
	gpWin.min_size = Vector2i(520, 380)
	var gpRoot: Control = Control.new()
	gpRoot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gpRoot.custom_minimum_size = Vector2(500, 340)
	gpWin.add_child(gpRoot)
	var gpV: VBoxContainer = VBoxContainer.new()
	gpV.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gpRoot.add_child(gpV)
	# The T-7 switch. / T-7 开关。
	var gpEnable: CheckButton = CheckButton.new()
	gpEnable.text = I18n.gpTr("review.chain_enable")
	gpEnable.button_pressed = GPReviewChain.gpIsEnabled(GPReviewCoordinator.gpChain())
	gpV.add_child(gpEnable)
	# One assign row per level: name — reviewer picker — clear.
	# 每级一行：级别名 —— 校审者选择器 —— 清除。
	var gpRoster: Array = gpRosterUsers(gpHost)
	for gpRaw in (GPReviewCoordinator.gpChain().get("levels", []) as Array).duplicate(true):
		var gpL: Dictionary = gpRaw as Dictionary
		var gpRow: HBoxContainer = HBoxContainer.new()
		gpV.add_child(gpRow)
		var gpName: Label = Label.new()
		gpName.text = str(gpL.get("name", ""))
		gpName.custom_minimum_size = Vector2(80, 0)
		gpRow.add_child(gpName)
		var gpPick: OptionButton = OptionButton.new()
		gpPick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var gpCurrent: String = str(gpL.get("reviewer", ""))
		var gpSel: int = -1
		if gpCurrent != "":
			gpPick.add_item(I18n.gpTr("review.assign_none"))
			gpPick.set_item_metadata(0, "")
			gpSel = 0
		var gpI: int = 1
		for gpUser in gpRoster:
			gpPick.add_item(str(gpUser))
			gpPick.set_item_metadata(gpI, str(gpUser))
			if str(gpUser) == gpCurrent:
				gpSel = gpI
			gpI += 1
		if gpSel >= 0:
			gpPick.select(gpSel)
		gpRow.add_child(gpPick)
		var gpApply: Button = Button.new()
		gpApply.text = I18n.gpTr("review.assign_btn")
		gpApply.pressed.connect(gpAssignPressed.bind(gpHost, str(gpL.get("id", "")),
			gpPick, gpWin))
		gpRow.add_child(gpApply)
	var gpSpacer: Control = Control.new()
	gpSpacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gpV.add_child(gpSpacer)
	var gpSaveRow: HBoxContainer = HBoxContainer.new()
	gpV.add_child(gpSaveRow)
	var gpSave: Button = Button.new()
	gpSave.text = I18n.gpTr("sl.save")
	gpSave.pressed.connect(gpEnableToggled.bind(gpHost, gpEnable, gpWin))
	gpSaveRow.add_child(gpSave)
	var gpCancel: Button = Button.new()
	gpCancel.text = I18n.gpTr("sl.cancel")
	gpCancel.pressed.connect(gpWin.queue_free)
	gpSaveRow.add_child(gpCancel)
	gpHost.add_child(gpWin)
	gpWin.popup_centered()


# Apply the enable switch; keep assignments untouched. / 应用启用开关；指派原样保留。
static func gpEnableToggled(gpHost: GPShellHost, gpEnable: CheckButton, gpWin: Window) -> void:
	var gpChain: Dictionary = (GPReviewCoordinator.gpChain() as Dictionary).duplicate(true)
	gpChain["enabled"] = gpEnable.button_pressed
	GPReviewCoordinator.gpSetChain(gpChain)
	GPAuditWriter.gpRecord(gpHost.gpCurrentUser, "review.chain_enable",
		str(gpChain.get("enabled", false)), "")
	if gpHost.gpDocManager != null:
		gpHost.gpDocManager.gpMarkDirty()
	gpHost.gpSetState("status.review_chain_set", [])
	gpWin.queue_free()


# Assign one level's reviewer from the picker's metadata ("" = clear).
# 从选择器 metadata 指派某级校审者（"" = 清除）。
static func gpAssignPressed(gpHost: GPShellHost, gpLevelId: String, gpPick: OptionButton,
		gpWin: Window) -> void:
	var gpNew: String = ""
	if gpPick != null and gpPick.selected >= 0:
		gpNew = str(gpPick.get_item_metadata(gpPick.selected))
	var gpChain: Dictionary = (GPReviewCoordinator.gpChain() as Dictionary).duplicate(true)
	for gpRaw in gpChain.get("levels", []) as Array:
		var gpL: Dictionary = gpRaw as Dictionary
		if str(gpL.get("id", "")) == gpLevelId:
			gpL["reviewer"] = gpNew
			break
	GPReviewCoordinator.gpSetChain(gpChain)
	GPAuditWriter.gpRecord(gpHost.gpCurrentUser, "review.assign", gpLevelId, gpNew)
	if gpHost.gpDocManager != null:
		gpHost.gpDocManager.gpMarkDirty()
	gpHost.gpSetState("status.review_assigned", [gpLevelId, gpNew])
	gpWin.queue_free()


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
