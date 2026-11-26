class_name GPCanvasDwellOps
extends RefCounted
# Copyright © 2026 Jonson Wang
# Open-end dwell prompt: build, show, hide and resolve the popup.
# 开口端悬停提示：构建、显示、隐藏与处置。
#
# WHY THIS EXISTS / 为何存在：
# GPCanvas2D carried the popup's construction, its lifetime and the "which note did the user
# pick" logic inline, right next to the state machine that decides WHEN to show it. The state
# machine (GPDwellPrompt) is UI-free and already testable; this coordinator owns the UI half, so
# the root keeps only assembly and forwarding.
# GPCanvas2D 曾把弹窗的构建、生命周期以及「用户选了哪条注记」的逻辑内联，与决定**何时**显示的
# 状态机混在一起。状态机（GPDwellPrompt）无界面、本就可测；本协调者接管界面那一半，
# 使根类只保留装配与转发。
#
# Interaction / 交互方式：
# - the root creates this coordinator and injects itself as gpHost (composition root);
# 根类创建本协调者并把自身注入为 gpHost（组合根装配）；
# - this class drives the host only through its public ports (GPCanvas2D.gp*);
# 本类只经宿主的公开端口（GPCanvas2D.gp*）驱动宿主；
# - the root keeps every public port it had before: outside callers are unchanged.
# 根类保留其原有的每一个公开端口：画布外部调用方零改动。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

var gpHost: GPCanvas2D = null

# The popup this coordinator currently owns (null until first shown).
# 本协调者当前持有的弹窗（首次显示前为 null）。
var _gpMenu: PopupMenu = null


# Build and show the dwell prompt near the cursor.
# 在光标附近构建并显示悬停提示。
func gpOnShow(gpWorld: Vector2) -> void:
	gpHide()
	var gpMenu: PopupMenu = PopupMenu.new()
	gpMenu.add_item(I18n.gpTr("open_end.menu"), 0)
	# "Connect to an END-POINT note": every note within grabbing distance is offered as a shared
	# end point (two lines terminating at one open end is a real drawing pattern).
	# 「接到末端注记」：抓取距离内的每条注记都作为**共用**开口端提供
	#（两条线终止于同一开口端是真实画法）。
	var gpNear: Array[GPShape] = gpNotesNear(gpWorld)
	for gpI in range(gpNear.size()):
		var gpS: GPShape = gpNear[gpI]
		gpMenu.add_item(I18n.gpTr("open_end.dwell_attach") % gpS.gpText, gpI + 1)
	_gpMenu = gpMenu
	gpMenu.id_pressed.connect(func(gpId: int) -> void: gpOnChosen(gpId, gpWorld, gpNear))
	gpHost.add_child(gpMenu)
	GPPopupHelper.gpPopupAtMouse(gpMenu, gpHost)
	gpMenu.popup_hide.connect(func() -> void:
		gpMenu.queue_free()
		if _gpMenu == gpMenu:
			_gpMenu = null)


# Hide (and free) the dwell prompt.
# 隐藏（并释放）悬停提示。
func gpHide() -> void:
	if _gpMenu != null:
		var gpM: PopupMenu = _gpMenu
		_gpMenu = null
		gpM.hide()
		gpM.queue_free()


# Handle a dwell-prompt choice.
# 处理悬停提示的选择。
func gpOnChosen(gpId: int, gpWorld: Vector2, gpNear: Array[GPShape]) -> void:
	gpHide()
	if gpId == 0:
		# Create-and-name path. The dialog is shared; its confirm routes back through
		# gpFinishDragAsOpenEnd when an anchor drag is in flight.
		# 新建并命名路径。对话框共用；锚点拖拽进行中时，确认会经 gpFinishDragAsOpenEnd 收尾。
		gpHost.gpOpenPendingEndNoteDialog(gpWorld)
		return
	var gpIdx: int = gpId - 1
	if gpIdx < 0 or gpIdx >= gpNear.size():
		return
	# Share an EXISTING end-point note. Whichever gesture produced the pending line (tool or
	# anchor drag), the line must end AT that note.
	# 共用**已有**末端注记。无论待完成连线来自工具还是锚点拖拽，线都要结束在**那条注记**上。
	var gpNoteUid: String = gpNear[gpIdx].gpUid
	if gpHost.gpPortOps != null and gpHost.gpPortOps.gpIsDragging():
		gpHost.gpPortOps.gpFinishDragAsOpenEnd("", gpNoteUid)
		return
	var gpTool: Object = gpHost.gpActiveTool()
	if gpTool == null or not gpTool.has_method("gpFinishOpenEnd"):
		return
	gpTool.gpFinishOpenEnd(gpWorld, "", gpNoteUid)


# End-point notes within grabbing distance of a world point (nearest first).
# 世界坐标附近抓取距离内的末端注记（最近的在前）。
func gpNotesNear(gpWorld: Vector2) -> Array[GPShape]:
	var gpOut: Array[GPShape] = []
	if gpHost.gpGraph == null:
		return gpOut
	# 12 mm world radius: roughly "the cursor is on the text", independent of zoom.
	# 12 mm 世界半径：大致等于「光标压在字上」，与缩放无关。
	var gpRadius: float = 12.0
	var gpRows: Array = []
	for gpS in gpHost.gpGraph.gpShapes:
		if gpS == null or gpS.gpKind != GPShape.GPKind.GP_TEXT or gpS.gpText.strip_edges() == "":
			continue
		var gpRect: Rect2 = gpS.gpBBox().grow(gpRadius)
		if gpRect.has_point(gpWorld):
			gpRows.append({"d": gpS.gpPoints[0].distance_to(gpWorld), "s": gpS})
	gpRows.sort_custom(func(gpA: Dictionary, gpB: Dictionary) -> bool:
		return float(gpA["d"]) < float(gpB["d"]))
	for gpRow in gpRows:
		gpOut.append((gpRow as Dictionary)["s"] as GPShape)
	return gpOut
