class_name GPManagerSessionChip
extends Button
# Copyright © 2026 Jonson Wang
# W16n: the project-manager session chip (user request 2026-12-04). The manager screen is
# rebuilt on every editor exit and the session lived only inside the editor shell — so the
# project list never showed WHO is signed in. The chip reads the machine-local
# cross-project session (GPLoginSession): the DISPLAY name when the roster carries one,
# the username otherwise.
# W16n：项目管理器**会话铭牌**（用户要求 2026-12-04）。管理器屏在每次退出编辑器时重建，
# 而会话只住在编辑器外壳里 —— 项目列表因此从不显示「谁在登录态」。铭牌读本机跨工程
# 会话（GPLoginSession）：名单带显示名则显**显示名**，否则用户名。
#
# W16o (2026-12-04 follow-up ruling): NO session -> the chip IS the 「登录」 button
# (opens the manager-level sign-in dialog); a session -> the click menu offers
# 切换用户 / 修改密码 / 退出登录. Sign-in and switch are the same dialog act (the session
# is replaced on success); the password change re-credentials every readable archive the
# manager screen can see where the user is an enabled member. The chip collects the
# archive list itself (scan ∪ recents — the same two io calls as gpRefreshCards), so the
# manager stays untouched (497/500 lines).
# W16o（2026-12-04 追加拍板）：无会话时铭牌**就是**「登录」按钮（打开管理器层登录框）；
# 有会话时点击菜单提供「切换用户 / 修改密码 / 退出登录」。登录与切换是同一对话框动作
#（成功即替换会话）；改密对该用户为启用成员的每个可读存档换凭据。铭牌自取存档清单
#（扫描 ∪ 最近 —— 与 gpRefreshCards 同两个 io 调用），管理器文件零改动（497/500 行）。
#
# R7: callbacks are member functions, no lambda held across frames.
# R7：回调一律成员函数，跨帧不持 lambda。

# Fired after a confirmed sign-out (the manager surfaces the honest status line).
# 确认退出登录后发射（管理器如实上状态行）。
signal gp_signed_out

var _gpMenu: PopupMenu = null
var _gpDialog: GPManagerAccountDialog = null


func _ready() -> void:
	flat = true
	add_theme_font_size_override("font_size", 14)
	var gpMenu: PopupMenu = PopupMenu.new()
	gpMenu.add_item(I18n.gpTr("identity.menu_switch"), 0)
	gpMenu.add_item(I18n.gpTr("identity.menu_profile"), 1)
	gpMenu.add_item(I18n.gpTr("identity.menu_logout"), 2)
	gpMenu.id_pressed.connect(_gpOnMenu)
	add_child(gpMenu)
	_gpMenu = gpMenu
	pressed.connect(_gpOnPressed)
	gpRefresh()


# Re-read the session and repaint (also the locale-change re-entry point — the caller
# invokes this from its own locale batch). The menu texts re-translate here too.
# 重读会话并重绘（也是语言变更的重入点 —— 调用方在自己的语言批刷里调用）。菜单文案
# 也在此重译。
func gpRefresh() -> void:
	if _gpMenu != null:
		_gpMenu.set_item_text(0, I18n.gpTr("identity.menu_switch"))
		_gpMenu.set_item_text(1, I18n.gpTr("identity.menu_profile"))
		_gpMenu.set_item_text(2, I18n.gpTr("identity.menu_logout"))
	var gpSess: Dictionary = GPLoginSession.gpGet(Time.get_unix_time_from_system())
	var gpUser: String = str(gpSess.get("user", ""))
	if gpUser == "":
		text = I18n.gpTr("pc.chip_login")
		tooltip_text = I18n.gpTr("pc.chip_tip_off")
		return
	var gpDisplay: String = str(gpSess.get("display", ""))
	text = gpDisplay if gpDisplay != "" else gpUser
	tooltip_text = I18n.gpTr("pc.chip_tip") % text


# Anonymous click = open the sign-in dialog; signed-in click = the account menu.
# 匿名点击 = 打开登录框；已登录点击 = 账号菜单。
func _gpOnPressed() -> void:
	if GPLoginSession.gpGet(Time.get_unix_time_from_system()).is_empty():
		_gpOpenDialog(GPManagerAccountDialog.GP_MODE_LOGIN, "")
		return
	_gpMenu.position = Vector2i(global_position + Vector2(0, size.y))
	_gpMenu.popup()


func _gpOnMenu(gpId: int) -> void:
	match gpId:
		0:
			_gpOpenDialog(GPManagerAccountDialog.GP_MODE_LOGIN, "")
		1:
			_gpOpenDialog(GPManagerAccountDialog.GP_MODE_CHANGE,
				str(GPLoginSession.gpGet(Time.get_unix_time_from_system())
					.get("user", "")))
		2:
			GPLoginSession.gpDrop()
			gpRefresh()
			gp_signed_out.emit()


# One account dialog at a time (a stale one is freed first). The dialog only REPORTS;
# the chip owns the session store.
# 同一时刻只有一个账号对话框（旧的先释放）。对话框只**上报**；会话存储归铭牌。
func _gpOpenDialog(gpMode: int, gpPrefill: String) -> void:
	if _gpDialog != null and is_instance_valid(_gpDialog):
		_gpDialog.queue_free()
	var gpDlg: GPManagerAccountDialog = GPManagerAccountDialog.new()
	add_child(gpDlg)
	gpDlg.gpSetup(gpMode, _gpCollectPaths(), gpPrefill)
	gpDlg.gp_signed_in.connect(_gpOnSignedIn)
	gpDlg.popup_centered(Vector2i(430, 250))
	_gpDialog = gpDlg


# The chip authenticates against the manager's OWN list: scan ∪ recents, re-read at
# EVERY open (rosters change between opens). Same two io calls as gpRefreshCards.
# 铭牌对管理器**自己的**清单鉴权：扫描 ∪ 最近，**每次**打开重读（名单可能已改）。
# 与 gpRefreshCards 同两个 io 调用。
func _gpCollectPaths() -> Array[String]:
	var gpOut: Array[String] = []
	for gpEntry in GPProjectLibrary.gpMergeProjectLists(
			GPProjectLibrary.gpScanDirectory(GPProjectLibrary.gpDefaultScanDir()),
			GPProjectLibrary.gpRecentLoad()):
		gpOut.append(str((gpEntry as Dictionary).get("path", "")))
	return gpOut


# LOGIN success: record the machine-local session (password never stored) and repaint.
# 登录成功：记录本机会话（密码绝不存储）并重绘。
func _gpOnSignedIn(gpUser: String, gpDisplay: String) -> void:
	GPLoginSession.gpPut(gpUser, gpDisplay, Time.get_unix_time_from_system())
	gpRefresh()
