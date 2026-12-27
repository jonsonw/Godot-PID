# Copyright 2026 G-PID Contributors. MIT License. See LICENSE.
# The stream-trace highlight (W19 gamification track C). A full-canvas TRANSPARENT overlay that
# paints the result of GPStreamTrace: every traced pipe gets a wide amber under-stroke, off-page
# exits get green markers (the SAME green as the minimap's exit dots — one colour language for
# "continues on another sheet"), dangling ends get hollow markers. Screen-space like the minimap:
# polylines come from the binder's live edge views and are mapped world -> screen per frame, so
# the highlight follows pan/zoom without owning any camera state.
# 流程追踪高亮（W19 游戏化轨道 C）。覆盖整张画布的**透明**浮层，绘制 GPStreamTrace 的结果：
# 每根被追踪管线一道琥珀宽底描边，跨图纸出口画绿点（与小地图出口圆点**同一**绿色 ——
# 「延续到另一张图」全界面一个颜色语言），悬空端画空心标记。与 minimap 同为屏幕空间：
# 折线取自 binder 的活边视图并逐帧 世界 -> 屏幕 映射，故高亮随平移缩放而动，却不持有任何相机状态。
# Lifecycle: mounted by GPGraphBinder._ready() (the trace is a read-only view of the bound graph,
# the same ownership ruling as the minimap); the context menu toggles it; it self-clears when the
# traced start edge disappears (sheet switch / delete / undo) — no stale highlight can survive.
# 生命周期：由 GPGraphBinder._ready() 挂载（追踪是绑定图的只读视图，与 minimap 同一归属裁定）；
# 右键菜单开关它；被追踪的起始边消失（切图 / 删除 / 撤销）时自清 —— 陈旧高亮无处存活。
class_name GPStreamTraceLayer
extends Control

# The canvas whose camera / binder / graph this layer reads. Never written back to.
# 本层读取其相机 / 绑定器 / 图的画布。绝不回写。
var gpHost: GPCanvas2D

# The live trace result (GPStreamTrace's return dict), "" start id means "no active trace".
# 活动追踪结果（GPStreamTrace 的返回字典），起始 id 为 "" 表示「当前无追踪」。
var _gpResult: Dictionary = {}
var _gpStartEdge: String = ""

# Change-detection signature for the poll loop (camera + revision + result identity).
# 轮询环的变化检测签名（相机 + 修订号 + 结果身份）。
var _gpLastSig: Vector4 = Vector4(-1.0, -1.0, -1.0, -1.0)

# Fixed highlight palette. Amber = "you are looking at this stream" (matches the minimap's
# viewport rectangle); green = off-sheet exit (matches the minimap's resolved exit dots).
# 固定高亮色。琥珀 =「你正在看的这股流程」（与小地图视口矩形一致）；绿 = 跨图出口
#（与小地图已解析出口圆点一致）。
const GP_COL_STROKE: Color = Color(1.00, 0.85, 0.30, 0.35)
const GP_COL_CORE: Color = Color(1.00, 0.85, 0.30, 0.95)
const GP_COL_EXIT: Color = Color(0.30, 0.80, 0.45, 0.95)
const GP_COL_MARK_R: float = 6.0


func _init(gpCv: GPCanvas2D) -> void:
	gpHost = gpCv
	name = "StreamTrace"


# A transparent overlay: it must NEVER eat a click (the canvas beneath keeps every interaction)
# and never take focus (no shortcut starvation). The minimap's STOP ruling is deliberately the
# OPPOSITE — there a click MUST be eaten; here one MUST pass through.
# 透明浮层：绝不吞点击（下层画布保留全部交互）、绝不取焦点（不饿死快捷键）。minimap 的
# STOP 裁定在此刻意**相反** —— 那里点击必须被吃掉，这里必须穿透。
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


# Toggle: trace the clicked edge, or clear when the trace already covers it. The context menu
# label flips with the same predicate (gpItemKey), so what the item SAYS is what it DOES.
# 开关：追踪被点的边；若追踪已覆盖它则清除。右键菜单标签与同一谓词联动（gpItemKey），
# 菜单「说什么」与「做什么」一致。
func gpRequest(gpEdgeId: String) -> void:
	if gpHost == null or gpHost.gpGraph == null or gpEdgeId == "":
		return
	if _gpIsActive() and (_gpResult.get("edges", []) as Array).has(gpEdgeId):
		gpClear()
		return
	var gpLinks: Array[GPOffPageLink] = []
	var gpStore: GPOffPageStore = gpHost.gpActions.gpLinkStore if gpHost.gpActions != null else null
	if gpStore != null:
		gpLinks = gpStore.gpLinks()
	_gpResult = GPStreamTrace.gpTrace(gpHost.gpGraph, gpEdgeId,
		GPStreamTrace.gpPeersFromLinks(gpLinks))
	_gpStartEdge = gpEdgeId
	_gpLastSig = Vector4(-1.0, -1.0, -1.0, -1.0)
	queue_redraw()


func gpClear() -> void:
	_gpResult = {}
	_gpStartEdge = ""
	queue_redraw()


# The context-menu item label key for the clicked edge: "clear" exactly when a trace is active
# AND covers that edge. One predicate, two consumers (menu label + gpRequest), so they can
# never disagree — the same "shared definition" ruling as the background-cycle helper.
# 被点边的右键菜单标签键：仅当追踪活动**且**覆盖该边时为「清除」。一个谓词、两个消费方
#（菜单标签 + gpRequest），二者永不分歧 —— 与底色循环助手同一「共享定义」裁定。
func gpItemKey(gpEdgeId: String) -> String:
	if _gpIsActive() and (_gpResult.get("edges", []) as Array).has(gpEdgeId):
		return "canvas.ctx_trace_clear"
	return "canvas.ctx_trace_stream"


func _gpIsActive() -> bool:
	return bool(_gpResult.get("ok", false))


# Poll: repaint on camera / graph change; SELF-CLEAR when the start edge vanishes (sheet switch,
# delete, undo) — this is what makes the highlight honest: it can never describe edges that no
# longer exist.
# 轮询：相机 / 图变化即重绘；起始边消失（切图 / 删除 / 撤销）即**自清** —— 这正是高亮的
# 诚实性：它绝不可能描绘已不存在的边。
func _process(_gpDelta: float) -> void:
	if gpHost == null or not is_instance_valid(gpHost) or gpHost.gpGraph == null:
		if _gpStartEdge != "":
			gpClear()
		return
	if _gpStartEdge != "" and gpHost.gpGraph.gpGetEdge(_gpStartEdge) == null:
		gpClear()
		return
	if not _gpIsActive():
		return
	var gpSig := Vector4(gpHost.gpViewZoom, gpHost.gpViewOffset.x, gpHost.gpViewOffset.y,
		float(gpHost.gpGraph.gpRevision))
	if gpSig != _gpLastSig:
		_gpLastSig = gpSig
		queue_redraw()


func _draw() -> void:
	if not _gpIsActive() or gpHost == null or gpHost.gpBinder == null:
		return
	var gpCam: GPCanvasCamera = gpHost.gpState.gpCam
	if gpCam == null:
		return
	var gpW: float = maxf(5.0, 6.0 * gpHost.gpViewZoom)
	for gpEid in _gpResult.get("edges", []) as Array:
		var gpV: GPEdgeView = gpHost.gpBinder.gpGetEdgeView(str(gpEid))
		if gpV == null:
			continue
		var gpWorld: PackedVector2Array = gpV.gpPolyline()
		if gpWorld.size() < 2:
			continue
		var gpScr: PackedVector2Array = PackedVector2Array()
		gpScr.resize(gpWorld.size())
		for gpI in range(gpWorld.size()):
			gpScr[gpI] = gpCam.gpScreenFromWorld(gpWorld[gpI])
		draw_polyline(gpScr, GP_COL_STROKE, gpW)
		draw_polyline(gpScr, GP_COL_CORE, 1.5)
	# Exit markers: green dot at the rect centre of each connector the stream reaches — the
	# SAME green the minimap paints for a resolved off-page continuation, and the SAME
	# rect-centre placement rule (GPCanvasHitTest), so the two views never disagree about
	# where an exit is.
	# 出口标记：流程到达的每个连接符**矩形中心**处一枚绿点 —— 与 minimap 对已解析跨图延续
	# 所画的**同一**绿、同一矩形中心落点规则（GPCanvasHitTest），两个视图对「出口在哪」永不分歧。
	for gpExit in _gpResult.get("exits", []) as Array:
		var gpExitId: String = str((gpExit as Dictionary).get("node_id", ""))
		var gpR: Rect2 = GPCanvasHitTest.gpNodeRect(gpHost.gpGraph,
			gpHost.gpDefLookupCallable(), gpExitId)
		if gpR.size.x <= 0.0:
			continue
		var gpScr: Vector2 = gpCam.gpScreenFromWorld(gpR.get_center())
		draw_circle(gpScr, GP_COL_MARK_R, GP_COL_EXIT)
		draw_arc(gpScr, GP_COL_MARK_R, 0.0, TAU, 24, Color(1, 1, 1, 0.9), 1.0)
	# Dangling ends: hollow amber rings at the free pipe ends ("continues, but unconnected").
	# 悬空端：自由管端处的琥珀空心环（「延续，但未接」）。
	for gpDang in _gpResult.get("dangling", []) as Array:
		var gpP: Vector2 = gpDang.get("point", Vector2.INF) as Vector2
		if gpP == Vector2.INF:
			continue
		draw_arc(gpCam.gpScreenFromWorld(gpP), GP_COL_MARK_R, 0.0, TAU, 24, GP_COL_CORE, 1.5)
