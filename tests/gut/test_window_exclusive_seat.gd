# GUT: ADR-48 single exclusive seat handover (2026-12-30 engine error pin).
# GUT：ADR-48 单一 exclusive 席位交接钉（2026-12-30 引擎报错）。
# Probe confirmed (2026-12-30): AcceptDialog / ConfirmationDialog default exclusive=true,
# so two dialogs shown while an older one still holds root's single seat pop the engine
# error "parent window already has another exclusive child". The fix lives in
# GPWindowFit.gpPopupContentFitted / gpPopupFitted, which hand the seat over before
# claiming it. Tree semantics are needed here, hence GUT (door 2 has no tree).
# 探针实测（2026-12-30）：AcceptDialog / ConfirmationDialog 默认 exclusive=true，旧席位未
# 释放时第二个对话框弹出即触发引擎报错。修复在 GPWindowFit 两个弹出入口：申请席位前先交接。
# 本钉需要树语义，故落 GUT（门 2 无树）。
extends GutTest


# Handover demotes the current holder, keeps it visible, and never touches unrelated windows.
# 交接把现持者降级为非 exclusive 且保持可见；无关窗口不受影响。
func test_handover_demotes_holder_keeps_it_visible() -> void:
	var gpHost: Window = autofree(Window.new())
	add_child(gpHost)
	var gpOld: AcceptDialog = autofree(AcceptDialog.new())
	gpHost.add_child(gpOld)
	var gpOther: Window = autofree(Window.new())
	gpOther.exclusive = true
	# Window.visible defaults to TRUE in Godot 4: an unshown child window still reports
	# visible, so invisibility must be set explicitly here.
	# Godot 4 中 Window.visible 默认为 true：未显示的子窗口仍报告可见，故必须显式置 false。
	gpOther.visible = false
	gpHost.add_child(gpOther)
	# Engine defaults under the probe / 引擎默认值（探针实测）：
	assert_true(gpOld.exclusive, "AcceptDialog 默认申请 exclusive 席位")
	gpOld.visible = true
	GPWindowFit.gpReleaseExclusiveSeat(gpHost)
	assert_false(gpOld.exclusive, "现持席位的对话框应被降级")
	assert_true(gpOld.visible, "降级是交接不是关闭：对话框必须保持可见")
	# gpOther was invisible, so the walk-through must NOT have demoted it.
	# gpOther 不可见，遍历不得降级它。
	assert_true(gpOther.exclusive, "不可见的 exclusive 窗口不应被误降级")


# The host itself is the parent window, not a seat candidate, and must never be demoted.
# 宿主自身是父窗口而非席位候选，绝不能被误降级。
func test_host_window_is_never_demoted() -> void:
	var gpHost: Window = autofree(Window.new())
	gpHost.exclusive = true
	add_child(gpHost)
	var gpOld: AcceptDialog = autofree(AcceptDialog.new())
	gpOld.visible = true
	gpHost.add_child(gpOld)
	GPWindowFit.gpReleaseExclusiveSeat(gpHost)
	assert_false(gpOld.exclusive, "子席位应被释放")
	assert_true(gpHost.exclusive, "宿主自身必须保持原状")
