class_name GPEncryptDialog
extends RefCounted
# Copyright © 2026 Jonson Wang
#
# The archive ENCRYPTION dialog (W15 B5 / ADR-41 D6), manager-only, ADR-48 window. Three
# modes, picked by the TARGET FILE's state:
#   plaintext            -> SET a password (encrypt in place);
#   encrypted + unlocked -> CHANGE the password;
#   encrypted + locked   -> UNLOCK the session (the required first step before opening a
#                           locked archive — the identity gate and every read need it).
# 存档**加密**弹窗（W15 B5 / ADR-41 D6），仅管理者，ADR-48 窗口。按目标文件状态三态：
#   明文档 → 设置密码（就地加密）；
#   加密且已解锁 → 更改密码；
#   加密且锁定 → 解锁会话（打开锁定存档的**前置步骤** —— 身份门与一切读取都需要）。
#
# The two standing warnings (honesty first): a forgotten password is UNRECOVERABLE (the
# MAC makes brute force the only path), and autosave / .bak stay PLAINTEXT by design (I2).
# 两条常置警示（诚实优先）：忘记密码**不可恢复**（MAC 使暴力破解成为唯一路径）；
# 自动保存 / .bak 按设计保持**明文**（I2）。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量显式声明类型。

# Open the dialog for the CURRENT archive. / 为**当前**存档打开弹窗。
static func gpOpen(gpHost: GPShellHost) -> void:
	if not GPPermissions.gpCanEncrypt():
		gpHost.gpSetState("review.err_manager_only", [])
		return
	var gpPath: String = gpHost.gpIdentity.gpCurrentArchivePath()
	if gpPath == "":
		gpHost.gpSetState("io.crypto_no_archive", [])
		return
	var gpEncrypted: bool = GPCryptoContainer.gpIsEncrypted(gpPath)
	var gpUnlocked: bool = GPCryptoContainer.gpIsUnlocked(gpPath)
	var gpWin: Window = Window.new()
	gpWin.title = I18n.gpTr("crypto.title")
	# X-close law (2026-11-29): Godot never auto-closes on the native X — wire it.
	# X 键铁律（2026-11-29）：Godot 原生 X 从不自动关窗 —— 必须接线。
	gpWin.close_requested.connect(gpWin.queue_free)
	gpWin.unresizable = false
	gpWin.visible = false
	gpWin.min_size = Vector2i(560, 400)
	var gpRoot: Control = Control.new()
	gpRoot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gpRoot.custom_minimum_size = Vector2(540, 360)
	gpWin.add_child(gpRoot)
	var gpV: VBoxContainer = VBoxContainer.new()
	gpV.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gpRoot.add_child(gpV)
	var gpMode: Label = Label.new()
	gpMode.text = I18n.gpTr("crypto.mode_change") if gpEncrypted and gpUnlocked \
		else (I18n.gpTr("crypto.mode_unlock") if gpEncrypted else I18n.gpTr("crypto.mode_set"))
	gpV.add_child(gpMode)
	var gpFile: Label = Label.new()
	gpFile.text = gpPath.get_file()
	gpV.add_child(gpFile)
	# The standing warnings. / 常置警示。
	var gpWarn: Label = Label.new()
	gpWarn.text = I18n.gpTr("crypto.warn_irrecoverable") + "\n" + I18n.gpTr("crypto.warn_plaintext")
	gpWarn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	gpWarn.custom_minimum_size = Vector2(0, 64)
	gpV.add_child(gpWarn)
	var gpRow: HBoxContainer = HBoxContainer.new()
	gpV.add_child(gpRow)
	var gpLbl: Label = Label.new()
	# Row 1: the CURRENT password in change mode, the NEW one otherwise.
	# 第 1 行：改密模式输**当前**密码，其余模式输**新**密码。
	gpLbl.text = I18n.gpTr("crypto.pw_current") if gpEncrypted and gpUnlocked \
		else I18n.gpTr("crypto.pw_new")
	gpRow.add_child(gpLbl)
	var gpPw: LineEdit = LineEdit.new()
	gpPw.secret = true
	gpPw.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpRow.add_child(gpPw)
	# W16 fix: the NEW password always lands TWICE. The confirm box used to exist
	# only in change mode, so the SET path compared against an ORPHAN field (never
	# in the tree, always empty) and every set attempt "mismatched".
	# W16 修复：**新**密码永远输两遍。确认框此前只在改密模式存在，设置路径与一个
	# **孤儿控件**（从未上屏、永远为空）比对，任何设置都会「不一致」。
	var gpRow2: HBoxContainer = HBoxContainer.new()
	gpV.add_child(gpRow2)
	var gpLbl2: Label = Label.new()
	gpLbl2.text = I18n.gpTr("crypto.pw_new") if gpEncrypted and gpUnlocked \
		else I18n.gpTr("crypto.pw_confirm")
	gpRow2.add_child(gpLbl2)
	var gpMid: LineEdit = LineEdit.new()
	gpMid.secret = true
	gpMid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpRow2.add_child(gpMid)
	# CHANGE asks the NEW password one more time (row 3: confirm); SET's two rows
	# (new + confirm) are already complete.
	# 改密模式的新密码再输一遍（第 3 行：确认）；设置模式两行（新 + 确认）已完备。
	var gpRow3: HBoxContainer = HBoxContainer.new()
	var gpConfirm: LineEdit = LineEdit.new()
	if gpEncrypted and gpUnlocked:
		gpV.add_child(gpRow3)
		var gpLbl3: Label = Label.new()
		gpLbl3.text = I18n.gpTr("crypto.pw_confirm")
		gpRow3.add_child(gpLbl3)
		gpConfirm.secret = true
		gpConfirm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		gpRow3.add_child(gpConfirm)
	var gpBtn: Button = Button.new()
	if gpEncrypted and gpUnlocked:
		gpBtn.text = I18n.gpTr("crypto.btn_change")
		gpBtn.pressed.connect(gpChangePressed.bind(gpHost, gpPath, gpPw, gpMid,
			gpConfirm, gpWin))
	elif gpEncrypted:
		gpBtn.text = I18n.gpTr("crypto.btn_unlock")
		gpBtn.pressed.connect(gpUnlockPressed.bind(gpHost, gpPath, gpPw, gpWin))
	else:
		gpBtn.text = I18n.gpTr("crypto.btn_set")
		gpBtn.pressed.connect(gpSetPressed.bind(gpHost, gpPath, gpPw, gpMid, gpWin))
	gpV.add_child(gpBtn)
	var gpClose: Button = Button.new()
	gpClose.text = I18n.gpTr("sl.close")
	gpClose.pressed.connect(gpWin.queue_free)
	gpV.add_child(gpClose)
	gpHost.add_child(gpWin)
	gpWin.popup_centered()


# SET: encrypt the plaintext archive; the NEW password lands twice, min 6 chars.
# 设置：加密明文存档；**新**密码输两遍，最少 6 位。
static func gpSetPressed(gpHost: GPShellHost, gpPath: String, gpPw: LineEdit,
		gpConfirm: LineEdit, gpWin: Window) -> void:
	var gpP: String = gpPw.text
	if gpP.length() < 6:
		gpHost.gpSetState("identity.pw_too_short", [])
		return
	if gpConfirm.text != gpP:
		gpHost.gpSetState("identity.pw_mismatch", [])
		return
	var gpRes: GPIOResult = GPCryptoContainer.gpEncryptFile(gpPath, gpP)
	gpFinish(gpHost, gpRes, gpWin)


# UNLOCK: verify + bind the session. / 解锁：验证并绑定会话。
static func gpUnlockPressed(gpHost: GPShellHost, gpPath: String, gpPw: LineEdit,
		gpWin: Window) -> void:
	var gpRes: GPIOResult = GPCryptoContainer.gpUnlock(gpPath, gpPw.text)
	gpFinish(gpHost, gpRes, gpWin)


# CHANGE: prove the CURRENT password FIRST (the session being unlocked is not
# enough — the person at the keyboard must know the secret), then re-encrypt with
# the NEW one, typed twice. A successful verify rebinds the session to the same
# password, which is a harmless no-op.
# 更改：**先**证明当前密码（会话已解锁并不足够 —— 键盘前的人必须知道这个秘密），
# 再用新密码重加密（输两遍）。验证成功会把会话重绑到同一密码，是无害空操作。
static func gpChangePressed(gpHost: GPShellHost, gpPath: String, gpCur: LineEdit,
		gpNew: LineEdit, gpConfirm: LineEdit, gpWin: Window) -> void:
	var gpChk: GPIOResult = GPCryptoContainer.gpUnlock(gpPath, gpCur.text)
	if not gpChk.gpIsOk():
		gpHost.gpSetState(gpChk.gpMessageKey, [])
		return
	var gpN: String = gpNew.text
	if gpN.length() < 6:
		gpHost.gpSetState("identity.pw_too_short", [])
		return
	if gpConfirm.text != gpN:
		gpHost.gpSetState("identity.pw_mismatch", [])
		return
	var gpRes: GPIOResult = GPCryptoContainer.gpChangePassword(gpPath, gpN)
	gpFinish(gpHost, gpRes, gpWin)


static func gpFinish(gpHost: GPShellHost, gpRes: GPIOResult, gpWin: Window) -> void:
	# The crypto message keys carry no %s placeholder — pass NO args (the shell's
	# defensive formatter would drop them anyway). 加密类消息键无 %s 占位符 —— 不传参数。
	gpHost.gpSetState(gpRes.gpMessageKey, [])
	if not gpRes.gpIsOk():
		return
	gpWin.queue_free()


# ---- W16 B5: the PLAINTEXT BACKUP flow / W16 B5：明文备份流程 ----

# Open the backup flow: an honest CONFIRM first (the exported file is plaintext — the
# encryption protects nothing after this), then a save-file picker.
# 打开备份流程：先**如实确认**（导出文件是明文 —— 此后加密不再保护它），再选保存路径。
static func gpBackupOpen(gpHost: GPShellHost) -> void:
	if not GPPermissions.gpCanEncrypt():
		gpHost.gpSetState("review.err_manager_only", [])
		return
	var gpPath: String = gpHost.gpIdentity.gpCurrentArchivePath()
	if gpPath == "":
		gpHost.gpSetState("io.crypto_no_archive", [])
		return
	var gpWin: Window = Window.new()
	gpWin.title = I18n.gpTr("crypto.backup_title")
	# X-close law (2026-11-29): Godot never auto-closes on the native X — wire it.
	# X 键铁律（2026-11-29）：Godot 原生 X 从不自动关窗 —— 必须接线。
	gpWin.close_requested.connect(gpWin.queue_free)
	gpWin.unresizable = false
	gpWin.visible = false
	gpWin.min_size = Vector2i(520, 260)
	var gpRoot: Control = Control.new()
	gpRoot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gpRoot.custom_minimum_size = Vector2(500, 220)
	gpWin.add_child(gpRoot)
	var gpV: VBoxContainer = VBoxContainer.new()
	gpV.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gpRoot.add_child(gpV)
	var gpWarn: Label = Label.new()
	gpWarn.text = I18n.gpTr("crypto.backup_warn")
	gpWarn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	gpWarn.custom_minimum_size = Vector2(0, 80)
	gpV.add_child(gpWarn)
	var gpBtnRow: HBoxContainer = HBoxContainer.new()
	gpV.add_child(gpBtnRow)
	var gpOk: Button = Button.new()
	gpOk.text = I18n.gpTr("crypto.backup_btn")
	gpOk.pressed.connect(gpBackupPick.bind(gpHost, gpPath, gpWin))
	gpBtnRow.add_child(gpOk)
	var gpCancel: Button = Button.new()
	gpCancel.text = I18n.gpTr("sl.cancel")
	gpCancel.pressed.connect(gpWin.queue_free)
	gpBtnRow.add_child(gpCancel)
	gpHost.add_child(gpWin)
	gpWin.popup_centered()


# The confirmed user picks the destination. / 用户确认后选择落盘路径。
static func gpBackupPick(gpHost: GPShellHost, gpPath: String, gpWin: Window) -> void:
	gpWin.queue_free()
	var gpDlg: FileDialog = FileDialog.new()
	gpDlg.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	gpDlg.access = FileDialog.ACCESS_FILESYSTEM
	gpDlg.current_file = "%s_backup.json" % gpPath.get_file().get_basename()
	gpDlg.add_filter("*.json ; G-PID plaintext backup")
	gpDlg.file_selected.connect(_gpBackupRun.bind(gpHost, gpPath))
	# Same 1-arg vs 0-arg discipline: wrap, never connect queue_free directly.
	# 同一条 1 参 vs 0 参纪律：包一层，绝不直连 queue_free。
	gpDlg.file_selected.connect(func(gpDest: String) -> void: gpDlg.queue_free())
	gpDlg.canceled.connect(gpDlg.queue_free)
	gpHost.add_child(gpDlg)
	gpDlg.popup_centered(Vector2i(720, 480))


static func _gpBackupRun(gpDestPath: String, gpHost: GPShellHost, gpPath: String) -> void:
	var gpRes: GPIOResult = GPCryptoContainer.gpBackupPlaintext(gpPath, gpDestPath)
	if not gpRes.gpIsOk():
		gpHost.gpSetState(gpRes.gpMessageKey, [])
		return
	GPAuditWriter.gpRecord(gpHost.gpCurrentUser, "crypto.backup", gpDestPath, "")
	gpHost.gpSetState("status.crypto_backup_exported", [gpDestPath])
