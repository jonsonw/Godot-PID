class_name GPCanvasInputRouter
extends RefCounted
# Copyright © 2026 Jonson Wang
# input event routing; tool dispatch
# 输入事件路由与工具分派
#
# WHY THIS EXISTS / 为何存在：
# GPCanvas2D was carrying many unrelated responsibilities in one file; this coordinator
# owns the "input event routing; tool dispatch" use case end to end, so the root keeps only
# assembly and forwarding.
# GPCanvas2D 曾把多类互不相关的职责压在同一文件里；本协调者端到端接管「输入事件路由与工具
# 分派」这一用例，使根类只保留装配与转发。
#
# Interaction / 交互方式：
# - the root creates this coordinator and injects itself as gpHost (composition root);
# 根类创建本协调者并把自身注入为 gpHost（组合根装配）；
# - the root forwards user actions here, never the other way round — this class drives the
# host only through its public ports (GPCanvas2D.gp*);
# 根类把用户动作转发到此处，绝不反向 —— 本类只经宿主的公开端口（GPCanvas2D.gp*）驱动宿主；
# - the root keeps every public port it had before: callers outside the canvas are unchanged.
# 根类保留其原有的每一个公开端口：画布外部的调用方零改动。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

var gpHost: GPCanvas2D = null

# ---- 输入侧委托与状态 ----
# ---- Input-side delegates and state ----
# Right-click context-menu delegate: hit-test / menu build / action dispatch.
# 右键上下文菜单委托：命中判定 / 菜单构建 / 动作分发。
var _gpCtx: GPCanvasContextMenu = null
# Keyboard-shortcut delegate: shared shortcuts and the progressive-ESC chain.
# 键盘快捷键委托：共享快捷键与渐进式 ESC 链。
var _gpShortcuts: GPCanvasShortcuts = null
# Tool context + registry + six mode tools . CONNECT shares the select tool.
# 工具上下文 + 注册表 + 六个模式工具。连线模式复用选择工具。
var _gpToolCtx: GPCanvasToolContext = null
var _gpRegistry: GPCanvasToolRegistry = null
var _gpSelectTool: GPSelectTool = null
var _gpPlaceTool: GPPlaceTool = null
var _gpAttachTool: GPPlaceAttachTool = null
var _gpDrawTool: GPDrawShapeTool = null
var _gpGripTool: GPGripTool = null
# P3 connectivity tools / P3 连线工具。
var _gpPipeTool: GPPipeTool = null
var _gpSignalTool: GPSignalTool = null
# Middle-button pan transient state. / 中键平移瞬态状态。
var _gpPanning: bool = false
var _gpPanStart: Vector2 = Vector2.ZERO
var _gpPanOffsetStart: Vector2 = Vector2.ZERO
# Last known mouse position in world coordinates.
#
# It lives HERE, not on the canvas. This class is the only writer, and the only reader whose
# behaviour depends on it (tool dispatch, the connect preview). The canvas reads the number
# exactly once — to put a coordinate into the status snapshot — through gpLastMouseWorld().
# The field stays private so nothing outside can SET it: a position tracking input belongs to
# the party that routes the input, and the status bar only borrows the value.
# 最近一次鼠标的世界坐标。
#
# 它住**此处**而非画布。本类是唯一的写入者，也是唯一据此行动的读者（工具分派、连接预览）。
# 画布只读一次 —— 往状态快照里放一个坐标 —— 且经 gpLastMouseWorld() 端口。字段保持私有，
# 因此外部无法**写**它：跟踪输入的位置，属于路由输入的那一方；状态栏只是借用这个值。
var _gpLastMouseWorld: Vector2 = Vector2.ZERO


# Public READ-ONLY port for the last mouse world position.
#
# Read-only is the point, not a convenience: the canvas needs this number for its status
# snapshot, while the state itself must have exactly one writer. A public settable var would
# let any caller move the "cursor" without a mouse, and the symptom would be a status bar
# showing a position where nothing happened.
# 最近一次鼠标世界坐标的**只读**公开端口。
#
# 「只读」是要点而非便利：画布的状态快照需要这个数，而这份状态必须只有一个写入者。若做成
# 公开可写变量，任何调用方都能在没有鼠标的情况下移动「光标」，症状是状态栏显示一个什么都没
# 发生过的位置。
func gpLastMouseWorld() -> Vector2:
	return _gpLastMouseWorld

# Build the input-side delegates, the tool registry and the six mode tools. Called from the
# canvas's _ready : tools are pure input-dispatch implementation details, so
# they live with the router instead of bloating the root.
# 构建输入侧委托、工具注册表与六个模式工具。由画布的 _ready() 调用：
# 工具只是输入分派的实现细节，故与路由同居，而不再撑大根类。
func gpBuildTools() -> void:
	_gpCtx = GPCanvasContextMenu.new(gpHost)
	# Expose the menu on the canvas so tools can request a purpose-specific popup (e.g. the
	# "dropped onto a line" choice) through gpCv instead of reaching into the router.
	# 把菜单暴露到画布，使工具能经 gpCv 请求特定用途的弹窗（如「落到连线上」的选择），
	# 而无需深入访问路由器。
	gpHost.gpContextMenu = _gpCtx
	_gpShortcuts = GPCanvasShortcuts.new(gpHost)
	_gpToolCtx = GPCanvasToolContext.new(gpHost)
	_gpRegistry = GPCanvasToolRegistry.new()
	_gpSelectTool = GPSelectTool.new()
	_gpPlaceTool = GPPlaceTool.new()
	_gpAttachTool = GPPlaceAttachTool.new()
	_gpDrawTool = GPDrawShapeTool.new()
	_gpGripTool = GPGripTool.new()
	_gpPipeTool = GPPipeTool.new()
	_gpSignalTool = GPSignalTool.new()
	for gpT in [_gpSelectTool, _gpPlaceTool, _gpAttachTool, _gpDrawTool, _gpGripTool, _gpPipeTool,
			_gpSignalTool]:
		gpT.gpCtx = _gpToolCtx
	_gpRegistry.gpRegister(GPCanvas2D.GPMode.GP_SELECT, _gpSelectTool)
	_gpRegistry.gpRegister(GPCanvas2D.GPMode.GP_CONNECT, _gpSelectTool)
	_gpRegistry.gpRegister(GPCanvas2D.GPMode.GP_DRAW_LINE, _gpDrawTool)
	_gpRegistry.gpRegister(GPCanvas2D.GPMode.GP_DRAW_CIRCLE, _gpDrawTool)
	_gpRegistry.gpRegister(GPCanvas2D.GPMode.GP_DRAW_RECT, _gpDrawTool)
	_gpRegistry.gpRegister(GPCanvas2D.GPMode.GP_DRAW_POLYLINE, _gpDrawTool)
	_gpRegistry.gpRegister(GPCanvas2D.GPMode.GP_DRAW_ARC, _gpDrawTool)
	_gpRegistry.gpRegister(GPCanvas2D.GPMode.GP_PIPE, _gpPipeTool)
	_gpRegistry.gpRegister(GPCanvas2D.GPMode.GP_SIGNAL, _gpSignalTool)


# Public: drop the selection set (used before swapping in another graph).
# 公开：清空选择集（用于换入另一张图之前）。
func gpClearSelection() -> void:
	gpHost.gpMarq.gpCancel()
	if _gpSelectTool != null:
		_gpSelectTool.gpCancelDrag()
	gpHost.gpShapeSel.clear()
	gpHost.gpSetSelection([])


# Ask the active interaction tool to abandon its half-finished state (ESC path). One
# generic port, so the canvas never needs to know which tool is currently mounted.
# 请求活动交互工具放弃其半成品状态（ESC 路径）。一个通用端口，使画布无需知道当前挂的是哪个工具。
func gpCancelActiveTool() -> bool:
	# Tag (位号) label drag: ESC must abandon it like every other drag.
	# 位号标签拖拽：ESC 必须像其它拖拽一样能放弃它。
	if gpHost.gpLabelGrips != null and gpHost.gpLabelGrips.gpIsDragging():
		gpHost.gpLabelGrips.gpCancelDrag()
		return true
	if gpHost.gpEdgeTagGrips != null and gpHost.gpEdgeTagGrips.gpIsDragging():
		gpHost.gpEdgeTagGrips.gpCancelDrag()
		return true
	if gpHost.gpPortOps != null and gpHost.gpPortOps.gpIsDragging():
		gpHost.gpPortOps.gpCancelDrag()
		return true
	# Drawing-frame drag (Rev.3 stage 0c): ESC must abandon it like every other drag. Checked before the
	# generic tool port because GPSelectTool.gpCancel() only knows about the node group drag — without
	# this branch ESC would leave the frame's live margins committed to the model with no undo step.
	# 图框拖拽（Rev.3 阶段 0c）：ESC 必须像其它拖拽一样能放弃它。放在通用工具端口**之前**，因为
	# GPSelectTool.gpCancel() 只知道节点整组拖拽 —— 缺此分支，ESC 会把图框的实时边距留在模型上，
	# 且没有撤销步。
	# Title-block drag (Rev.3 stage 1): ESC must abandon it like every other drag. Placed with the frame's
	# branch and BEFORE the generic tool port, for the same reason — GPSelectTool.gpCancel() only knows
	# about the node group drag, so without this branch ESC would leave the block's live docking pair
	# written on the model with no undo step to take it back.
	# 图签拖拽（Rev.3 阶段 1）：ESC 必须像其它拖拽一样能放弃它。与图框分支放在一起、且在通用工具端口
	# **之前**，理由相同 —— GPSelectTool.gpCancel() 只知道节点整组拖拽 —— 缺此分支，ESC 会把图签的实时
	# 停靠对留在模型上，且没有撤销步可以收回。
	if gpHost.gpTitleBlockGrips != null and gpHost.gpTitleBlockGrips.gpIsDragging():
		gpHost.gpTitleBlockGrips.gpCancelDrag()
		return true
	# Grid-table column-boundary drag (stage 3 S4): ESC must abandon it like every other
	# drag — without this branch ESC would leave the drag's live CSV written on the model
	# with no undo step to take it back.
	# grid 表格列边界拖拽（阶段 3 S4）：ESC 必须像其它拖拽一样能放弃它 —— 缺此分支，ESC 会把
	# 拖拽的实时 CSV 留在模型上，且没有撤销步可以收回。
	if gpHost.gpTableGrips != null and gpHost.gpTableGrips.gpIsDragging():
		gpHost.gpTableGrips.gpCancelDrag()
		return true
	if gpHost.gpFrameGrips != null and gpHost.gpFrameGrips.gpIsDragging():
		gpHost.gpFrameGrips.gpCancelDrag()
		return true
	return gpActiveTool().gpCancel()


func gpOnLeftUp(gpScreen: Vector2) -> void:
	var gpWorld: Vector2 = gpHost.gpViewController.gpWorldFromScreen(gpScreen)
	# Finish an endpoint-anchor drag (connect) or turn it into a pick.
	# 结束端点锚点拖拽（连线），或把它转成一次拾取。
	if gpHost.gpPortOps != null and gpHost.gpPortOps.gpIsDragging():
		gpHost.gpPortOps.gpFinishDrag()
		return
	# Grip / whole-shape drag belongs to GPGripTool .
	# 锚点 / 整图形拖拽由 GPGripTool 负责。
	if gpHost.gpAnno.gpIsDragging():
		_gpGripTool.gpOnRelease(gpWorld)
		return
	# Edge grip / route drag belongs to GPGripTool too . A whole-edge TRANSLATE uses
	# gpIsMoving (not gpIsDragging()), but its release must also be routed here — otherwise the
	# left-button up is swallowed by the active tool, gpEndEdgeMove() never runs, and the line keeps
	# following the cursor until the program closes. / 边抓取点 / 布线拖拽同样由 GPGripTool 负责
	#。整线平移用的是 gpIsMoving()（而非 gpIsDragging()），其释放亦须在此分派——否则左键抬起被
	# 活动工具吞掉、gpEndEdgeMove() 永不执行，线会一直跟着光标走直到关闭程序。
	if gpHost.gpEdgeGrips.gpIsDragging() or gpHost.gpEdgeGrips.gpIsMoving():
		_gpGripTool.gpOnRelease(gpWorld)
		return
	# Tag (位号) label grip release : commit as ONE undo step. Without this branch the
	# release fell through to the select tool and the drag was never recorded at all.
	# 位号标签抓取点释放：提交为**一个**撤销步。缺此分支，释放会落到选择工具上，
	# 这次拖拽从未被记录。
	if gpHost.gpLabelGrips != null and gpHost.gpLabelGrips.gpIsDragging():
		gpHost.gpLabelGrips.gpEndGripDrag()
		gpHost.accept_event()
		return
	# Edge line-number grip release : commit the drag as ONE undo step. / 边管线号抓取点释放：提交为一个撤销步。
	if gpHost.gpEdgeTagGrips != null and gpHost.gpEdgeTagGrips.gpIsDragging():
		gpHost.gpEdgeTagGrips.gpEndGripDrag()
		gpHost.accept_event()
		return
	# Everything else (draw commit / marquee / group drag) is dispatched to the active tool.
	# 其余（提交绘图 / 框选 / 整组拖拽）分派给活动工具。
	gpActiveTool().gpOnRelease(gpWorld)


# Return the interaction tool for the current dispatch target: a pending palette placement wins
# over the mode; otherwise the registry maps GPMode -> tool (CONNECT shares the select tool). The
# canvas exposes only public ports now that transient drag state lives in each tool.
# 返回当前分派目标的交互工具：调色板待放置优先于模式；否则注册表按 GPMode 映射（CONNECT 复用
# 选择工具）。瞬态拖拽状态现由各工具自持，画布仅经 gpCtx.gpCv 暴露公开端口。
func gpActiveTool() -> GPCanvasTool:
	# A pending ATTACH takes precedence over a pending PLACEMENT: the two are mutually exclusive by
	# construction (the toolbar arms one or the other), and giving the attach gesture priority means
	# a stray pending definition can never swallow the part the user is actually positioning.
	# 待处理的**挂载**优先于待**放置**：两者按构造互斥（工具条只会给其中一个上膛），
	# 而让挂载手势优先，意味着一个残留的待放置定义绝不会吞掉用户真正在定位的那个部件。
	if not gpHost.gpPendingAttach.is_empty():
		return _gpAttachTool
	if gpHost.gpPendingDef != null:
		return _gpPlaceTool
	return _gpRegistry.gpGet(gpHost.gpMode)


# ============================ P2: attach arming ============================
# ============================ P2：附件上膛 ============================
# Arm mode 1 (a library entry started being dragged). Only a MOUNTABLE definition may be armed: a
# primary symbol has no gpMountKind, so it could never find an anchor and the gesture would be
# guaranteed to fail. Rejecting it here keeps the refusal at the source instead of at the drop.
# 模式一上膛（库中某条开始被拖动）。只有**可挂载**定义允许上膛：主图元没有 gpMountKind，
# 因而永远找不到锚点、手势注定失败。在此拒绝可把失败拦在源头而非落点。
func gpArmAttach(gpSymbolId: String) -> bool:
	var gpDef: GPSymbolDef = gpHost.gpDefFor(gpSymbolId)
	if gpDef == null or gpDef.gpMountKind == "":
		return false
	gpHost.gpPendingAttach = {
		"symbol_id": gpSymbolId,
		"node_id": "",
		"mount_kind": gpDef.gpMountKind,
		"undo_on_cancel": false,
	}
	gpHost.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	gpHost.queue_redraw()
	return true


# Arm mode 2 for an existing mounted node and enter the positioning drag. Undoing on cancel is what
# makes "Esc right after adding a part" mean "remove it again" (规划 §15.3 step 4).
# 为既有的已挂载节点上膛模式二并进入拖动定位。取消时撤销，正是「刚加完部件就按 Esc」意为
# 「把它去掉」的原因（规划 §15.3 第 4 步）。
func gpArmMountDrag(gpNodeId: String, gpUndoOnCancel: bool) -> bool:
	if gpHost.gpGraph == null:
		return false
	var gpN: GPPIDNode = gpHost.gpGraph.gpGetNode(gpNodeId)
	if gpN == null or not gpN.gpIsMounted():
		return false
	if not _gpAttachTool.gpBeginPositioning(gpNodeId):
		return false
	gpHost.gpPendingAttach = {
		"symbol_id": "",
		"node_id": gpNodeId,
		"mount_kind": "",
		"undo_on_cancel": gpUndoOnCancel,
	}
	gpHost.queue_redraw()
	return true


# Handle a left mouse button press.
# 处理鼠标左键按下。
# [param gpShift] Shift held -> additive selection instead of a fresh one.
# [param gpShift] 按住 Shift → 追加选择而非重新选择。
# [param gpDouble] second click of a double click -> forwarded to the active tool, which
# requests opening the symbol editor dialog (the in-place block editor was removed).
# [param gpDouble] 双击的第二次点击 → 转发给当前工具，由其请求打开图元编辑对话框（就地块编辑器已移除）。
func gpOnLeftDown(gpScreen: Vector2, gpShift: bool, gpDouble: bool) -> void:
	var gpWorld: Vector2 = gpHost.gpViewController.gpWorldFromScreen(gpScreen)
	# An endpoint anchor is the smallest, most precise target on the sheet, so it wins over the
	# node, the edge and the marquee — but only when a symbol is selected (that is when anchors
	# are shown at all).
	# 端点锚点是图纸上最小、最需精确点中的目标，故它优先于节点、连线与框选 ——
	# 但仅在有图元被选中时（只有那时锚点才会显示）。
	if gpHost.gpPortOps != null and gpHost.gpPortOps.gpTryStartDrag(gpWorld):
		gpHost.queue_redraw()
		return
	gpActiveTool().gpOnPress(gpWorld, gpShift, gpDouble)


# ============================ input ============================
# ============================ 输入 ============================
# Handle all mouse and keyboard input for the canvas. Godot calls GPCanvas2D._gui_input(), which
# forwards here — the virtual itself must stay on the Control.
# 处理画布的全部鼠标与键盘输入。Godot 调用 GPCanvas2D._gui_input() 并转发到此处 ——
# 虚方法本身必须留在 Control 上。
func gpOnGuiInput(gpEvent: InputEvent) -> void:
	if gpEvent is InputEventMouseButton:
		var gpMouseEvent: InputEventMouseButton = gpEvent as InputEventMouseButton
 # Mouse wheel zooms in/out at the cursor position.
 # 鼠标滚轮在光标位置缩放。
		if gpMouseEvent.button_index == MOUSE_BUTTON_WHEEL_UP or gpMouseEvent.button_index == MOUSE_BUTTON_WHEEL_DOWN:
 # P3-4: while the in-place tag editor is open, pan/zoom must stay frozen so the
 # field cannot drift off the pipe it labels. / 边位号编辑器打开期间冻结缩放。
 # Rev.3 stage 1.5: the NODE tag editor freezes zoom the same way.
 # Rev.3 阶段 1.5：**图元**位号编辑器以同样方式冻结缩放。
			if gpHost.gpEdgeEditor != null and gpHost.gpEdgeEditor.gpIsEditing():
				return
			if gpHost.gpNodeEditor != null and gpHost.gpNodeEditor.gpIsEditing():
				return
			if gpMouseEvent.pressed:
				var gpFactor: float = 1.0 if gpMouseEvent.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
				gpHost.gpViewController.gpZoomAt(gpMouseEvent.position, gpFactor)
			gpHost.accept_event()
			return
 # Middle button starts/ends panning.
 # 中键开始/结束平移。
		if gpMouseEvent.button_index == MOUSE_BUTTON_MIDDLE:
 # P3-4: freeze panning while editing the tag too. / 编辑位号时同样冻结平移。
 # Rev.3 stage 1.5: the NODE tag editor freezes panning the same way.
 # Rev.3 阶段 1.5：**图元**位号编辑器以同样方式冻结平移。
			if gpHost.gpEdgeEditor != null and gpHost.gpEdgeEditor.gpIsEditing():
				return
			if gpHost.gpNodeEditor != null and gpHost.gpNodeEditor.gpIsEditing():
				return
			if gpMouseEvent.pressed:
				_gpPanning = true
				_gpPanStart = gpMouseEvent.position
				_gpPanOffsetStart = gpHost.gpViewOffset
			else:
				_gpPanning = false
			gpHost.accept_event()
			return
 # Left button places, selects or connects symbols.
 # 左键放置、选择或连接图元。
		if gpMouseEvent.button_index == MOUSE_BUTTON_LEFT:
			if gpMouseEvent.pressed:
				gpOnLeftDown(gpMouseEvent.position, gpMouseEvent.shift_pressed, gpMouseEvent.double_click)
			else:
				gpOnLeftUp(gpMouseEvent.position)
			gpHost.accept_event()
			return
 # Right button opens the context menu.
 # 右键打开上下文菜单。
		if gpMouseEvent.button_index == MOUSE_BUTTON_RIGHT:
			if gpMouseEvent.pressed:
				_gpCtx.gpOnRightDown(gpMouseEvent.position)
			gpHost.accept_event()
			return

	# Keyboard shortcuts (Delete / Ctrl+A / ESC).
	# 键盘快捷键（Delete / Ctrl+A / ESC）。
	if gpEvent is InputEventKey:
		var gpKey: InputEventKey = gpEvent as InputEventKey
		if gpKey.pressed and not gpKey.echo:
 # The active tool gets first crack (e.g. Enter confirms a polyline); the canvas then
 # handles the shared shortcuts (Delete / Ctrl+A / ESC).
 # 活动工具优先处理（如 Enter 确认折线）；随后画布处理共享快捷键（Delete / Ctrl+A / ESC）。
			if gpActiveTool().gpOnKey(gpKey):
				gpHost.accept_event()
				return
			if _gpShortcuts.gpHandleKey(gpKey):
				gpHost.accept_event()
				return

	if gpEvent is InputEventMouseMotion:
		var gpMotion: InputEventMouseMotion = gpEvent as InputEventMouseMotion
		_gpLastMouseWorld = gpHost.gpViewController.gpWorldFromScreen(gpMotion.position)
		# Dwell trigger FIRST, before any early-returning drag branch: an anchor drag (press on a
		# nozzle and pull) consumes motion and returns early, so a notice placed later never runs
		# during exactly the gesture the prompt exists for.
		# 悬停触发放在**最前**，早于任何会提前返回的拖拽分支：锚点拖拽（按住管嘴拖出）会消费移动并
		# 提前 return，放在后面的通知在提示真正需要服务的那个手势里永远不会执行。
		gpHost.gpNoticeCursorMove(_gpLastMouseWorld, gpMotion.position)
 # Panning in progress.
 # 正在平移。
		if _gpPanning:
			gpHost.gpViewOffset = _gpPanOffsetStart + (gpMotion.position - _gpPanStart)
			gpHost.gpViewController.gpApplyCamera()
			gpHost.queue_redraw()
			gpHost.gpEmitStatus()
			gpHost.accept_event()
			return
 # Marquee in progress: track the rubber band.
 # 正在框选：跟踪橡皮筋。
		if gpHost.gpMarq.gpActive:
			gpHost.gpMarq.gpUpdate(gpMotion.position)
			gpHost.queue_redraw()
			gpHost.accept_event()
			return
 # Grip / whole-shape drag is owned by GPGripTool .
 # 锚点 / 整图形拖拽由 GPGripTool 负责。
		if gpHost.gpAnno.gpIsDragging():
			_gpGripTool.gpOnMove(gpHost.gpViewController.gpWorldFromScreen(gpMotion.position))
			gpHost.accept_event()
			return
 # Edge grip / route drag is also owned by GPGripTool . It is checked AFTER the
 # annotation drag so the two never fight over the same motion event.
 # 边抓取点 / 布线拖拽同样由 GPGripTool 负责。它在注释拖拽之后检查，
 # 使两者不会争抢同一移动事件。
 # A whole-edge translate (gpIsMoving()) is owned by GPGripTool too — must also forward motion,
 # otherwise a straight (routing-less) edge could be grabbed but never follow the cursor.
 # 整线平移（gpIsMoving()）同样由 GPGripTool 负责——也必须转发移动事件，否则直边被抓起后却不跟随光标。
		if gpHost.gpEdgeGrips.gpIsDragging() or gpHost.gpEdgeGrips.gpIsMoving():
			_gpGripTool.gpOnMove(gpHost.gpViewController.gpWorldFromScreen(gpMotion.position))
			gpHost.accept_event()
			return
 # Tag (位号) label grip drag . Checked before the port anchors so the two never
 # fight over the same motion event; without this branch the label never followed.
 # 位号标签抓取点拖拽。在端点锚点之前检查，使两者不争抢同一移动事件；
 # 缺这个分支，标签根本不会跟随。
		if gpHost.gpLabelGrips != null and gpHost.gpLabelGrips.gpIsDragging():
			gpHost.gpLabelGrips.gpOnGripMove(gpHost.gpViewController.gpWorldFromScreen(gpMotion.position))
			gpHost.accept_event()
			return
 # Edge line-number grip drag . Checked right after the node-label grip so the two never
 # fight over the same motion event. / 边管线号抓取点拖拽。紧跟节点位号抓取点之后检查，
 # 使两者不争抢同一移动事件。
		if gpHost.gpEdgeTagGrips != null and gpHost.gpEdgeTagGrips.gpIsDragging():
			gpHost.gpEdgeTagGrips.gpOnGripMove(gpHost.gpViewController.gpWorldFromScreen(gpMotion.position))
			gpHost.accept_event()
			return
 # Endpoint-anchor drag (port-to-port connect). / 端点锚点拖拽（端对端连线）。
		if gpHost.gpPortOps != null and gpHost.gpPortOps.gpIsDragging():
			gpHost.gpPortOps.gpUpdateDrag(gpHost.gpViewController.gpWorldFromScreen(gpMotion.position))
			gpHost.queue_redraw()
			gpHost.accept_event()
			return
 # M10b: a move cursor over the tag grip. The handle is 9 px wide and sits OUTSIDE the
 # glyph, so without feedback nobody ever finds it to drag it.
 # M10b：抓取点上方显示移动光标。手柄仅 9 px 宽且位于字形**之外**，
 # 没有反馈没人找得到它、更别说拖它。
		if gpHost.gpLabelGrips != null and gpHost.gpLabelGrips.gpUpdateHoverCursor(gpHost.gpViewController.gpWorldFromScreen(gpMotion.position)):
			gpHost.accept_event()
			return
 # Edge line-number grip hover cursor. / 边管线号抓取点悬停光标。
		if gpHost.gpEdgeTagGrips != null and gpHost.gpEdgeTagGrips.gpUpdateHoverCursor(gpHost.gpViewController.gpWorldFromScreen(gpMotion.position)):
			gpHost.accept_event()
			return
 # Grid-table column-separator hover cursor (stage 3 S4). A node-specific target, so it is
 # probed with the specific hover handlers above and BEFORE the sheet furniture below.
 # grid 表格列分隔线悬停光标（阶段 3 S4）。图元级专属目标，故与上方各具体悬停处理器同列、
 # 且在下方图纸陈设**之前**探测。
		if gpHost.gpTableGrips != null and gpHost.gpTableGrips.gpUpdateHoverCursor(gpHost.gpViewController.gpWorldFromScreen(gpMotion.position)):
			gpHost.accept_event()
			return
 # Hover highlight for the anchor under the cursor (outside any drag).
 # 光标下锚点的悬停高亮（拖拽之外）。
		if gpHost.gpPortOps != null:
			gpHost.gpPortOps.gpUpdateHover(gpHost.gpViewController.gpWorldFromScreen(gpMotion.position))
 # Drawing-frame grab band / side handles (Rev.3 stage 0c). Placed LAST among the hover probes so the
 # far more specific targets above (a tag handle, a port anchor) keep their cursors: the frame band runs
 # the whole perimeter of the sheet and would otherwise win every tie by being tested first.
 # 图框抓取带 / 侧手柄（Rev.3 阶段 0c）。在悬停探测中放在**最后**，使上方那些具体得多的目标
 #（位号手柄、端点锚点）保住各自的光标：图框带绕图纸一整圈，若先测就会赢下每一次平局。
		if gpHost.gpTitleBlockGrips != null and gpHost.gpTitleBlockGrips.gpUpdateHoverCursor(gpHost.gpViewController.gpWorldFromScreen(gpMotion.position)):
			# No queue_redraw here: the grip ops repaint themselves on the hover STATE EDGE
			# (enter / leave), not on every motion — per-motion repaints were the flicker.
			# 此处不再 queue_redraw：grip ops 在 hover 的**状态沿**（进入 / 离开）自行重绘，
			# 而不是每次移动都重绘 —— 逐次重绘正是闪烁的来源。
			gpHost.accept_event()
			return
		if gpHost.gpFrameGrips != null and gpHost.gpFrameGrips.gpUpdateHoverCursor(gpHost.gpViewController.gpWorldFromScreen(gpMotion.position)):
			gpHost.accept_event()
			return
 # Tool-specific rubber band / connect preview (select = connect preview, draw = rubber band).
 # The tool returns true when it consumed the motion (e.g. rubber band) so we accept it.
 # 工具专属橡皮筋 / 连接预览（select=连接预览，draw=橡皮筋）。工具消费了移动事件时返回
 # true，画布据此 accept_event。
		if gpActiveTool().gpOnMove(_gpLastMouseWorld):
			gpHost.accept_event()
			return


# Public: force-release every gesture that owns a mouse button, WITHOUT committing results.
# Used on APPLICATION_FOCUS_OUT: on web, a native save panel / overlay popup can swallow the
# mouse-up, and a stuck gesture (pan / marquee / grip drag) eats EVERY motion event afterwards —
# clicks keep working but the placement ghost never follows, which reads as "dragging shows no
# ghost". Edge-grip drags are intentionally untouched: they have no cancel port today and their
# misfire window is far smaller.
# 公开：不提交结果地强制释放所有持有鼠标键的手势。用于应用失焦：Web 上原生保存面板 / 浮层
# 可能吞掉鼠标抬起，卡死的手势（平移 / 框选 / 抓取拖拽）此后会吃掉**每一个**运动事件——
# 点击仍可用而放置虚影不再跟随，读感即「拖动没有虚影」。边抓取拖拽刻意不动：其今日无取消
# 端口，且误触发窗口小得多。
func gpReleaseStuckGestures() -> void:
	_gpPanning = false
	gpHost.gpMarq.gpCancel()
	gpHost.gpAnno.gpCancelDrag()
	if gpHost.gpLabelGrips != null and gpHost.gpLabelGrips.gpIsDragging():
		gpHost.gpLabelGrips.gpCancelDrag()
	if gpHost.gpPortOps != null and gpHost.gpPortOps.gpIsDragging():
		gpHost.gpPortOps.gpCancelDrag()
	gpHost.queue_redraw()
