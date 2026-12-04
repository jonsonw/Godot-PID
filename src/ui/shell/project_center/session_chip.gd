class_name GPManagerSessionChip
extends Button
# Copyright © 2026 Jonson Wang
# W16n: the project-manager session chip (user request 2026-12-04). The manager screen is
# rebuilt on every editor exit and the session lived only inside the editor shell — so the
# project list never showed WHO is signed in. The chip reads the machine-local
# cross-project session (GPLoginSession): the DISPLAY name when the roster carries one,
# the username otherwise; 「未登录」 (dim, disabled) when no live session. The click menu
# offers 退出登录 — at manager level "switch user" is honestly the same act (no archive
# open → no roster to authenticate against); the in-editor quick toolbar keeps its
# authenticated 切换用户.
# W16n：项目管理器**会话铭牌**（用户要求 2026-12-04）。管理器屏在每次退出编辑器时重建，
# 而会话只住在编辑器外壳里 —— 项目列表因此从不显示「谁在登录态」。铭牌读本机跨工程会话
#（GPLoginSession）：名单带显示名则显**显示名**，否则用户名；无会话则「未登录」（置灰
# 禁用）。点击菜单提供「退出登录」—— 管理器层的「切换用户」如实就是同一动作（无打开的
# 工程 → 无名单可鉴权）；编辑器内快捷工具栏保留**带鉴权**的「切换用户」。
#
# R7: callbacks are member functions, no lambda held across frames.
# R7：回调一律成员函数，跨帧不持 lambda。

# Fired after a confirmed sign-out (the manager surfaces the honest status line).
# 确认退出登录后发射（管理器如实上状态行）。
signal gp_signed_out

var _gpMenu: PopupMenu = null


func _ready() -> void:
	flat = true
	add_theme_font_size_override("font_size", 14)
	var gpMenu: PopupMenu = PopupMenu.new()
	gpMenu.add_item(I18n.gpTr("identity.menu_logout"), 0)
	gpMenu.id_pressed.connect(_gpOnMenu)
	add_child(gpMenu)
	_gpMenu = gpMenu
	pressed.connect(_gpOnPressed)
	gpRefresh()


# Re-read the session and repaint (also the locale-change re-entry point — the caller
# invokes this from its own locale batch). / 重读会话并重绘（也是语言变更的重入点 ——
# 调用方在自己的语言批刷里调用）。
func gpRefresh() -> void:
	var gpSess: Dictionary = GPLoginSession.gpGet(Time.get_unix_time_from_system())
	var gpUser: String = str(gpSess.get("user", ""))
	if gpUser == "":
		text = I18n.gpTr("pc.chip_anon")
		disabled = true
		tooltip_text = I18n.gpTr("pc.chip_tip_off")
		return
	disabled = false
	var gpDisplay: String = str(gpSess.get("display", ""))
	text = gpDisplay if gpDisplay != "" else gpUser
	tooltip_text = I18n.gpTr("pc.chip_tip") % text


# Anchor the menu at the button's bottom-left in SCREEN coordinates.
# 以按钮左下角的**屏幕**坐标锚定菜单。
func _gpOnPressed() -> void:
	_gpMenu.position = Vector2i(global_position + Vector2(0, size.y))
	_gpMenu.popup()


func _gpOnMenu(gpId: int) -> void:
	if gpId != 0:
		return
	GPLoginSession.gpDrop()
	gpRefresh()
	gp_signed_out.emit()
