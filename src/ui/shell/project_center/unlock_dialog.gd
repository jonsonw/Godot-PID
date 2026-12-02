class_name GPUnlockDialog
extends RefCounted
# Copyright © 2026 Jonson Wang
#
# W16 fix: opening a LOCKED encrypted archive from the project manager must take the
# container password BEFORE the editor swap. The load chain is container-aware but never
# prompts (the editor opened EMPTY on a locked archive), and the in-editor unlock entry
# (项目 -> 存档加密) was a dead end too — it needs a LOADED archive. One small honest
# prompt closes the deadlock. NOT manager-gated: the container password is shared by the
# whole project team (like a zip password); only SET/CHANGE are manager-only.
# W16 修复：从项目管理器打开**锁定**的加密档，必须在换屏进编辑器**之前**索取容器密码。
# 读档链已容器感知但从不引导（锁定档只会开成空壳），而编辑器内的解锁入口（项目 →
# 存档加密）同样死路 —— 它依赖「已载入存档」。一个小而如实的弹窗终结该死锁。
# **不做**管理者闸：容器密码由项目团队共享（如同压缩包密码）；只有设置/改密才是
# 管理者专属。
#
# ADR-48 window laws + X-close law; R7: member Callable binds, no lambda captures.
# ADR-48 弹窗准则 + X 键铁律；R7：成员 Callable 绑定，零 lambda 捕获。

# Open the prompt; on a successful unlock gpOnUnlocked.call() runs (the caller binds
# whatever must happen next — typically gpEnterEditor.bind(path)).
# 打开弹窗；解锁成功后执行 gpOnUnlocked.call()（调用方自行绑定后续动作 ——
# 通常是 gpEnterEditor.bind(路径)）。
static func gpOpen(gpParent: Node, gpPath: String, gpOnUnlocked: Callable) -> void:
	var gpWin: Window = Window.new()
	gpWin.title = I18n.gpTr("pc.unlock_title")
	# X-close law (2026-11-29): Godot never auto-closes on the native X — wire it.
	# X 键铁律（2026-11-29）：Godot 原生 X 从不自动关窗 —— 必须接线。
	gpWin.close_requested.connect(gpWin.queue_free)
	gpWin.unresizable = false
	gpWin.visible = false
	gpWin.min_size = Vector2i(460, 220)
	var gpRoot: Control = Control.new()
	gpRoot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gpRoot.custom_minimum_size = Vector2(440, 180)
	gpWin.add_child(gpRoot)
	var gpV: VBoxContainer = VBoxContainer.new()
	gpV.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gpRoot.add_child(gpV)
	var gpHint: Label = Label.new()
	gpHint.text = I18n.gpTr("pc.unlock_hint") % gpPath.get_file()
	gpHint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	gpHint.custom_minimum_size = Vector2(0, 48)
	gpV.add_child(gpHint)
	var gpRow: HBoxContainer = HBoxContainer.new()
	gpV.add_child(gpRow)
	var gpLbl: Label = Label.new()
	gpLbl.text = I18n.gpTr("crypto.pw_current")
	gpRow.add_child(gpLbl)
	var gpPw: LineEdit = LineEdit.new()
	gpPw.secret = true
	gpPw.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpRow.add_child(gpPw)
	# Inline error label: the manager screen has no status bar to gpSetState into.
	# 行内错误标签：项目管理器界面没有状态栏可供 gpSetState。
	var gpErr: Label = Label.new()
	gpErr.modulate = Color(1.0, 0.45, 0.35)
	gpErr.visible = false
	gpV.add_child(gpErr)
	var gpBtn: Button = Button.new()
	gpBtn.text = I18n.gpTr("crypto.btn_unlock")
	gpBtn.pressed.connect(_gpOnUnlock.bind(gpPath, gpPw, gpErr, gpWin, gpOnUnlocked))
	gpV.add_child(gpBtn)
	gpParent.add_child(gpWin)
	gpWin.popup_centered()


# One unlock attempt: MAC-verified decrypt; failure shows inline, success closes and
# hands control to the continuation Callable.
# 一次解锁尝试：经 MAC 验签的解密；失败行内显示，成功关窗并把控制权交给后续 Callable。
static func _gpOnUnlock(gpPath: String, gpPw: LineEdit, gpErr: Label, gpWin: Window,
		gpOnUnlocked: Callable) -> void:
	var gpRes: GPIOResult = GPCryptoContainer.gpUnlock(gpPath, gpPw.text)
	if not gpRes.gpIsOk():
		gpErr.text = I18n.gpTr(gpRes.gpMessageKey)
		gpErr.visible = true
		return
	gpWin.queue_free()
	gpOnUnlocked.call()
