class_name GPManagerAccountDialog
extends Window
# Copyright © 2026 Jonson Wang
# W16o: the MANAGER-LEVEL account dialog behind the session chip (user request
# 2026-12-04). Two modes / 管理器层的账号对话框（用户要求 2026-12-04），双模式：
# - LOGIN: verify one username+password against every archive the manager screen can
#   see (scan ∪ recents, re-read at each open) and open the cross-project session;
# - CHANGE: verify the old password the same way, then re-credential EVERY readable
#   archive where the user is an enabled member (locked/unreadable/mismatch counted
#   honestly, never touched).
# - LOGIN：对管理器屏可见的每个存档（扫描 ∪ 最近，每次打开重读）校验一组用户名+密码，
#   通过即开启跨工程会话；
# - CHANGE：同法校验旧密码，然后对该用户为启用成员的**每个**可读存档换凭据（锁定 /
#   不可读 / 旧密码不符者如实计数、原样不动）。
#
# ADR-48 compliance / 遵守 ADR-48：Window defaults visible=true — created hidden, shown
# ONLY via popup_centered; unresizable=false; content root FULL_RECT via
# set_anchors_and_offsets_preset (R8); close_requested wired at creation (the native X
# never closes a Window by itself in 4.7).
# Window 默认 visible=true —— 创建即隐藏，显示恒走 popup_centered；unresizable=false；
# 内容根 FULL_RECT 用 set_anchors_and_offsets_preset（R8）；创建即接 close_requested
#（4.7 原生 X 从不自动关窗）。
#
# R7: callbacks are member functions, no lambda held across frames.
# R7：回调一律成员函数，跨帧不持 lambda。

# Success report (LOGIN only): the verified user + roster display name. Storage (the
# machine-local session) belongs to the CHIP, not the dialog — same split as the
# per-project login dialog.
# 成功上报（仅 LOGIN）：通过校验的用户 + 名单显示名。会话**存储**归铭牌，对话框只上报
# —— 与单工程登录对话框同一分工。
signal gp_signed_in(gpUser: String, gpDisplay: String)

const GP_MODE_LOGIN: int = 0
const GP_MODE_CHANGE: int = 1

var gpMode: int = GP_MODE_LOGIN
# The archives to verify against (the chip's scan ∪ recents, captured at open).
# 待校验存档（铭牌打开时捕获的扫描 ∪ 最近）。
var gpPaths: Array[String] = []

var _gpUserEdit: LineEdit = null
var _gpPassEdit: LineEdit = null
var _gpNewEdit: LineEdit = null
var _gpConfirmEdit: LineEdit = null
var _gpInfo: Label = null
var _gpOkBtn: Button = null


# Build the form for one mode. gpPrefill pre-fills the username (CHANGE pre-fills the
# session user; LOGIN pre-fills empty — it is a fresh sign-in or a switch).
# 按模式构建表单。gpPrefill 预填用户名（CHANGE 预填会话用户；LOGIN 留空 —— 登录或
# 切换都是全新输入）。
func gpSetup(gpModeArg: int, gpPathsArg: Array[String], gpPrefill: String) -> void:
	gpMode = gpModeArg
	gpPaths = gpPathsArg.duplicate()
	title = I18n.gpTr("account.title_login" if gpMode == GP_MODE_LOGIN
		else "account.title_changepw")
	visible = false
	unresizable = false
	var gpRoot: VBoxContainer = VBoxContainer.new()
	gpRoot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(gpRoot)
	var gpGrid: GridContainer = GridContainer.new()
	gpGrid.columns = 2
	gpRoot.add_child(gpGrid)
	if gpMode == GP_MODE_LOGIN:
		_gpUserEdit = LineEdit.new()
		_gpUserEdit.text = gpPrefill
		_gpAddRow(gpGrid, "identity.user", _gpUserEdit)
		_gpPassEdit = LineEdit.new()
		_gpPassEdit.secret = true
		_gpAddRow(gpGrid, "identity.password", _gpPassEdit)
	else:
		_gpUserEdit = LineEdit.new()
		_gpUserEdit.text = gpPrefill
		_gpAddRow(gpGrid, "identity.user", _gpUserEdit)
		_gpPassEdit = LineEdit.new()
		_gpPassEdit.secret = true
		_gpAddRow(gpGrid, "account.old_pw", _gpPassEdit)
		_gpNewEdit = LineEdit.new()
		_gpNewEdit.secret = true
		_gpAddRow(gpGrid, "account.new_pw", _gpNewEdit)
		_gpConfirmEdit = LineEdit.new()
		_gpConfirmEdit.secret = true
		_gpAddRow(gpGrid, "account.confirm_pw", _gpConfirmEdit)
	_gpInfo = Label.new()
	_gpInfo.text = I18n.gpTr("account.login_hint" if gpMode == GP_MODE_LOGIN
		else "account.change_hint")
	_gpInfo.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	gpRoot.add_child(_gpInfo)
	var gpButtons: HBoxContainer = HBoxContainer.new()
	gpButtons.alignment = BoxContainer.ALIGNMENT_END
	gpRoot.add_child(gpButtons)
	_gpOkBtn = Button.new()
	_gpOkBtn.text = I18n.gpTr("identity.login" if gpMode == GP_MODE_LOGIN
		else "account.ok_change")
	_gpOkBtn.pressed.connect(_gpOnSubmit)
	gpButtons.add_child(_gpOkBtn)
	var gpCancel: Button = Button.new()
	gpCancel.text = I18n.gpTr("dialog.cancel")
	gpCancel.pressed.connect(_gpOnCancel)
	gpButtons.add_child(gpCancel)
	close_requested.connect(_gpOnCancel)


# LOGIN submit / 登录提交。
func _gpOnSubmit() -> void:
	var gpUser: String = _gpUserEdit.text.strip_edges()
	if gpUser == "" or _gpPassEdit.text == "":
		_gpSay("identity.err_roster_bad_user")
		return
	if gpMode == GP_MODE_LOGIN:
		var gpRes: Dictionary = GPLoginSession.gpAuthenticate(gpPaths, gpUser,
			_gpPassEdit.text)
		if bool(gpRes.get("ok", false)):
			gp_signed_in.emit(gpUser, str(gpRes.get("display", "")))
			queue_free()
			return
		_gpSay(gpErrorCodeToKey(str(gpRes.get("code", ""))))
		return
	# CHANGE submit: the confirmation must match, then the cross-archive blade.
	# 改密提交：确认框必须一致，然后走跨档案刀。
	if _gpNewEdit.text != _gpConfirmEdit.text:
		_gpSay("account.err_confirm")
		return
	var gpOut: Dictionary = GPLoginSession.gpChangeEverywhere(gpPaths, gpUser,
		_gpPassEdit.text, _gpNewEdit.text, gpUser)
	var gpUpdated: int = int(gpOut.get("updated", 0))
	if gpUpdated == 0:
		_gpSay(gpErrorCodeToKey(str(GPLoginSession.GP_ERR_ALL_LOCKED))
			if int(gpOut.get("locked", 0)) > 0 else "account.err_change_failed")
		return
	_gpInfo.text = I18n.gpTr("account.done_fmt") % [gpUpdated,
		int(gpOut.get("locked", 0)), int(gpOut.get("failed", 0)),
		int(gpOut.get("skipped", 0))]
	_gpOkBtn.disabled = true


# Map a machine code to its i18n key: roster codes ride the per-project dialog's
# vocabulary; the two session codes carry their own.
# 机器码 → i18n 键：roster 码沿用单工程对话框词表；两个 session 码自有键。
func gpErrorCodeToKey(gpCode: String) -> String:
	if gpCode.begins_with("roster."):
		return "identity.err_" + gpCode.replace(".", "_")
	if gpCode == GPLoginSession.GP_ERR_NO_ARCHIVES:
		return "account.err_no_archives"
	if gpCode == GPLoginSession.GP_ERR_ALL_LOCKED:
		return "account.err_all_locked"
	return "account.err_change_failed"


# Cancel / close: just close — the manager chip holds the truth.
# 取消 / 关闭：仅关闭 —— 真相在管理器铭牌手里。
func _gpOnCancel() -> void:
	queue_free()


# Show a reason in the info line (i18n key; never a bare literal).
# 在提示行显示原因（i18n 键；绝不用裸字面串）。
func _gpSay(gpKey: String) -> void:
	_gpInfo.text = I18n.gpTr(gpKey)


# One label+edit row in the grid. / 网格中的一行标签 + 输入框。
func _gpAddRow(gpGrid: GridContainer, gpLabelKey: String, gpEdit: LineEdit) -> void:
	var gpLabel: Label = Label.new()
	gpLabel.text = I18n.gpTr(gpLabelKey)
	gpGrid.add_child(gpLabel)
	gpEdit.custom_minimum_size = Vector2(180, 0)
	gpGrid.add_child(gpEdit)
