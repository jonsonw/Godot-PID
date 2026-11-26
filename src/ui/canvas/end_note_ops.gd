class_name GPCanvasEndNoteOps
extends RefCounted
# Copyright © 2026 Jonson Wang
# Open-end note dialog: creation, reuse, and applying the confirmed text.
# 开口端注记对话框：创建、复用、以及应用确认后的文字。
#
# WHY THIS EXISTS / 为何存在：
# the dialog has TWO modes that share one instance — finishing a half-drawn line (edge + note in
# ONE step) and editing an existing end (note only). Both modes, the lazy creation and the
# "which edge / which end" bookkeeping used to sit inline in GPCanvas2D next to everything else.
# This coordinator owns that whole use case, so the root keeps only assembly and forwarding.
# 该对话框有**两种模式共用同一实例** —— 结束半成品连线（边 + 注记**一步**）与编辑既有端（只改
# 注记）。两种模式、懒创建、以及「哪条边 / 哪一端」的簿记，原先都内联在 GPCanvas2D 里，与其它
# 职责混在一起。本协调者端到端接管这一用例，使根类只保留装配与转发。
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

# The dialog, created lazily on first use and then reused for every edge.
# 对话框，首次使用时懒创建，之后被所有边复用。
var _gpDialog: GPEndNoteDialog = null

# Edge + side the dialog is currently editing (set right before showing it).
# 对话框当前正在编辑的边与端（显示前设置）。
var _gpEdgeId: String = ""

# Which end the dialog is editing (true = start).
# 对话框正在编辑哪一端（true = 起点）。
var _gpIsFrom: bool = false

# Whether the dialog is finishing a HALF-DRAWN line (pending) rather than editing an existing edge.
# 对话框是否在**结束一条半成品线**（待完成），而不是编辑已有边。
var _gpPending: bool = false

# Where the pending line should end (world), captured when the dialog opened.
# 待完成连线的结束点（世界坐标），打开对话框时捕获。
var _gpPendingWorld: Vector2 = Vector2.INF


# The note text currently referenced by one end ("" when there is none). Resolution lives here
# because it needs the graph; the dialog only ever sees text.
# 某一端当前引用的注记文字（无则空串）。解析放在此处因为需要图；对话框只见文字。
func gpText(gpEdgeId: String, gpIsFrom: bool) -> String:
	if gpHost.gpGraph == null:
		return ""
	var gpE: GPPIDEdge = gpHost.gpGraph.gpGetEdge(gpEdgeId)
	if gpE == null:
		return ""
	var gpUid: String = gpE.gpEndNoteUid(gpIsFrom)
	if gpUid == "":
		return ""
	for gpS in gpHost.gpGraph.gpShapes:
		if gpS != null and gpS.gpUid == gpUid:
			return gpS.gpText
	return ""


# Open the open-end note editor for one edge end (B08). The dialog is created lazily and reused:
# one instance serves every edge, which is also what keeps the last-used preset honest.
# 为某边某端打开开口端注记编辑器（B08）。对话框懒创建并复用：一个实例服务所有边，
# 这也是「上次选的预置」不会说谎的原因。
func gpOpenFor(gpEdgeId: String, gpIsFrom: bool) -> void:
	_gpEnsureDialog()
	_gpEdgeId = gpEdgeId
	_gpIsFrom = gpIsFrom
	_gpDialog.gpOpenFor(gpText(gpEdgeId, gpIsFrom))


# Open the end-note editor for the line currently being drawn (B08 follow-up).
# 为正在绘制的连线打开末端注记编辑器（B08 续）。
# The draft is NOT consumed here: cancelling the dialog leaves the line exactly as it was, so the
# user can keep drawing or press ESC to drop it deliberately.
# 此处**不消费**草稿：取消对话框会把线原样留着，用户可继续画，或按 ESC 有意丢弃。
func gpOpenPending(gpWorld: Vector2) -> void:
	_gpEnsureDialog()
	_gpPending = true
	_gpPendingWorld = gpWorld
	_gpEdgeId = ""
	_gpIsFrom = false
	_gpDialog.gpOpenFor("")


# Create the dialog on first use and wire its confirm signal exactly once (the two open paths
# used to repeat this block verbatim).
# 首次使用时创建对话框，并只接线一次确认信号（两条打开路径原先逐字重复了这段）。
func _gpEnsureDialog() -> void:
	if _gpDialog != null:
		return
	_gpDialog = GPEndNoteDialog.new()
	_gpDialog.gpBuild()
	gpHost.add_child(_gpDialog)
	_gpDialog.gpNoteConfirmed.connect(_gpOnConfirmed)


# Apply the dialog's text through the command layer, then repaint.
# 经命令层应用对话框文字，再重绘。
# Two modes share one dialog — finishing a pending line (edge + note in ONE step) and editing an
# existing end (note only). Splitting them would mean two dialogs that must be kept identical.
# 同一个对话框服务两种模式 —— 结束待完成连线（边 + 注记**一步**）与编辑既有端（只改注记）。
# 拆开就意味着两个必须一直保持一致的对话框。
func _gpOnConfirmed(gpNoteText: String) -> void:
	if _gpPending:
		_gpPending = false
		# Anchor drag (port → empty space) is the gesture most users actually perform; finish it
		# with the note instead of the tool path.
		# 锚点拖拽（端口 → 空白）才是多数用户实际做的手势；据此带注记收尾，而不是走工具路径。
		if gpHost.gpPortOps != null and gpHost.gpPortOps.gpIsDragging():
			gpHost.gpPortOps.gpFinishDragAsOpenEnd(gpNoteText)
			gpHost.queue_redraw()
			return
		# Duck-typed for the same reason as the context menu's helper: a static GPPipeTool
		# reference here would be a class cycle (pipe_tool depends on the canvas).
		# 鸭子类型，理由同右键菜单里的助手：在此静态引用 GPPipeTool 会形成类循环
		#（pipe_tool 依赖画布）。
		var gpTool: Object = gpHost.gpActiveTool()
		if gpTool != null and gpTool.has_method("gpFinishOpenEnd"):
			# No selection afterwards: selecting the fresh edge drew grip handles, which the user
			# read as a stray orange marker at the open end.
			# 之后**不选中**新边：选中会画出手柄，用户把它当成了开口端处多余的橙色标记。
			gpTool.gpFinishOpenEnd(_gpPendingWorld, gpNoteText)
		gpHost.queue_redraw()
		return
	if _gpEdgeId == "":
		return
	gpHost.gpRequestSetEndNote(_gpEdgeId, _gpIsFrom, gpNoteText)
	gpHost.queue_redraw()
