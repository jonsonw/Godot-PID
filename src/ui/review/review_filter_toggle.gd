class_name GPReviewFilterToggle
extends CheckButton
# Copyright © 2026 Jonson Wang
#
# W16q: the REVIEWER'S ESCAPE HATCH (2026-12-04 user ruling) — reviewing one sheet
# often needs OTHER sheets as reference, so a checkbox lifts the pending-only tab
# filter and shows ALL sheets. It lives in the reviewer's toolbox and is visible ONLY
# in a pure-review session (the same predicate the filter enforces). The knob itself
# lives on GPReviewSheetFilter as a static session flag; this widget is just its face.
# W16q：校审者的**逃生口**（2026-12-04 用户拍板）—— 校审一张图纸时常需**其他**图纸作
# 参考，勾选框解除「只看待审」的标签过滤、显示全部图纸。住在校审者工具箱；**仅**在纯
# 校审会话可见（与过滤器同一判据）。旋钮本体住在 GPReviewSheetFilter（静态会话旗标）；
# 本控件只是它的脸。
#
# Wiring / 接线: the toolbox builds it once in _ready; session / chain changes arrive
# via GPReviewListeners and re-decide the visibility AND re-sync the pressed state
# (a session switch resets the knob, so the face must follow).
# 接线：工具箱 _ready 建一次；会话 / 链变化经 GPReviewListeners 到达，重定可见性并回
# 同步勾选态（切换会话复位旋钮，脸必须跟随）。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# The host shell contract. / 外壳契约。
var gpHost: GPShellHost = null


func _ready() -> void:
	text = I18n.gpTr("flow.filter_all")
	pressed.connect(gpOnToggled)
	GPReviewListeners.gpListen(gpOnReviewChanged)
	tree_exited.connect(_gpOnExited)
	gpSync()


# The user flips the knob: record it and re-apply the filter at once.
# 用户拨动旋钮：记录并立即重套过滤。
func gpOnToggled() -> void:
	GPReviewSheetFilter.gpSetShowAll(gpHost, is_pressed())


# The listener hook (R7: a named method, not a lambda).
# 监听钩子（R7：命名方法而非 lambda）。
func gpOnReviewChanged() -> void:
	gpSync()


# The face follows the knob: pressed state from the flag, visibility from the pure
# session predicate. / 脸跟随旋钮：勾选态取自旗标，可见性取自纯校审判据。
func gpSync() -> void:
	set_pressed_no_signal(GPReviewSheetFilter.gpShowAll)
	visible = GPReviewSheetFilter.gpIsPureSession()


# The unsubscribe hook. / 退订钩子。
func _gpOnExited() -> void:
	GPReviewListeners.gpUnlisten(gpOnReviewChanged)
