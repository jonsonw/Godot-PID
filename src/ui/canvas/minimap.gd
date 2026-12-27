class_name GPMinimap
extends Control
# Copyright © 2026 Jonson Wang
#
# The navigation minimap (W19): a top-right overlay drawing the sheet extent, the placed
# symbols and the current viewport rectangle; click / drag jumps the camera. Toggle lives in
# the View menu and persists via Settings (default OFF — conservative first release).
# 导航小地图（W19）：右上角浮层，绘制图幅范围、已放置图元与当前视口矩形；点击 / 拖拽跳转相机。
# 开关在「视图」菜单，经 Settings 持久化（默认关 —— 首发保守）。
#
# WHY THIS EXISTS / 为何存在：
# A P&ID sheet is an A1/A0 mm world; zoomed into a detail the user loses the "where am I"
# sense. The minimap is the in-sheet GPS: whole drawing at a glance, one click to jump.
# P&ID 图幅是 A1/A0 级的 mm 世界；放大到细部后用户会失去「我在哪」的感觉。小地图就是**图内
# GPS**：一眼看全图，单击即跳转。
#
# DESIGN RULES / 设计规则：
# - CURRENT SHEET ONLY: every sheet is an independent mm world with its own paper origin, so
#   mixing sheets into one map would destroy the scale. The minimap answers "where am I IN this
#   drawing"; cross-sheet jumps belong to the sheet tabs and the off-page connectors (batch C
#   adds connector exit markers ON TOP of this map).
#   只画当前图纸：每张图纸是独立 mm 世界、各有纸面原点，混画多张会毁掉比例尺。小地图回答
#   「我在这张图的哪里」；跨图纸跳转属于图纸标签页与离页连接符（批次 C 在本图之上加出口标记）。
# - VIEWPORT IS NOT DOCUMENT STATE: a jump only writes the camera, never the graph — it does not
#   enter the undo stack, does not dirty the document and is never persisted (same treatment as
#   适应窗口).
#   视口不是文档状态：跳转只写相机、从不写图 —— 不进撤销栈、不标脏、不持久化（与「适应窗口」同一待遇）。
# - ONE WRITE FUNNEL: the minimap only emits gpJumpRequested; the canvas owner routes it into
#   gpPanToWorld, which changes the offset WITHOUT the zoom-grade text re-rasterisation (same
#   ruling as the canvas pan path), so drag stays inside the 60 fps budget.
#   写入单一漏斗：小地图只发 gpJumpRequested；画布宿主把它送进 gpPanToWorld —— 只改偏移、
#   **不**触发缩放级的文字重光栅化（与画布平移路径同一裁定），拖拽因此留在 60fps 预算内。
# - PURE GEOMETRY: all coordinate mapping is static and pinned headless without a Control.
#   几何全是纯静态函数，headless 钉住、无需控件。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# A jump target was picked (click / drag); carries the world point in mm.
# 一个跳转目标被选定（单击 / 拖拽）；携带世界 mm 点。
signal gpJumpRequested(gpWorld: Vector2)

# Widget footprint, top-right. / 控件尺寸，右上角。
const GP_SIZE: Vector2 = Vector2(220.0, 160.0)
# Distance to the canvas corner. / 距画布角落的边距。
const GP_MARGIN: float = 12.0
# Fraction of the widget the drawing may occupy (margin inside the panel). / 图纸可占面板的比例（面板内留边）。
const GP_FILL: float = 0.88
# Fallback world when there is neither a sheet nor any symbol: an A3 landscape centred on the
# world origin. NEVER empty — gpFitContent divides by the extent.
# 既无图纸也无图元时的回退世界：以世界原点为中心的 A3 横幅。**永不**为空 —— gpFitContent 要除以范围。
const GP_FALLBACK_WORLD: Rect2 = Rect2(Vector2(-210.0, -148.5), Vector2(420.0, 297.0))

# ---- Batch C: off-page exit markers / 批次 C：离页出口标记 ----
# Marker draw radius in minimap px. / 标记的绘制半径（小地图 px）。
const GP_MARKER_R: float = 4.0
# Marker hit radius in minimap px — generous, because a 4 px target on a 220 px map is
# impossible to aim at. / 标记的命中半径（小地图 px）—— 刻意放宽：220 px 宽的地图上 4 px
# 的目标根本没法瞄准。
const GP_HIT_R: float = 9.0
# Resolved exit (green) vs a BROKEN continuation (amber) — the amber is the SAME voice as the
# D20 broken-flag colour on the canvas, so one broken link reads as one colour everywhere.
# 已解析出口（绿）与**已断**延续（琥珀）—— 琥珀与画布上 D20 断旗标同一颜色语言，
# 同一条断线在所有界面读起来是同一个颜色。
const GP_COL_OK: Color = Color(0.30, 0.78, 0.45, 0.95)
const GP_COL_BROKEN: Color = Color(1.00, 0.66, 0.20, 0.95)

# The owning canvas (composition root injection, same pattern as GPCanvasOverlay).
# 宿主画布（组合根注入，与 GPCanvasOverlay 同一模式）。
var gpHost: GPCanvas2D = null

var _gpDragging: bool = false
# Change-detection signature for the poll loop (camera + graph + sheet identity).
# 轮询环的变化检测签名（相机 + 图 + 图纸身份）。
var _gpLastCam: Vector3 = Vector3(-1.0, -1.0, -1.0)
var _gpLastCount: int = -1
var _gpLastRevision: int = -1
var _gpLastSheetId: String = ""
# Exit markers of the LAST draw ({id, pos, broken, number}), also the click hit-test table.
# Rebuilt on every redraw; a stale copy can only mis-hit for one frame, never mis-jump —
# the jump re-resolves the link at dispatch time.
# 上一次绘制得到的出口标记（{id, pos, broken, number}），同时是点击命中表。每次重绘重建；
# 陈旧副本最多错一帧的命中，绝不会错跳 —— 分发时会**重新**解析 link。
var _gpMarkers: Array[Dictionary] = []
# Whether the link store's change signal has been wired (lazy: the store is injected into the
# canvas's actions AFTER the minimap may already be mounted, so _process keeps retrying).
# link store 变化信号是否已接线（惰性：store 在小地图挂载**之后**才注入画布的 actions，
# 故 _process 持续重试）。
var _gpLinkWired: bool = false


func _init(gpOwner: GPCanvas2D = null) -> void:
	gpHost = gpOwner


# Configure the overlay: TOP-right anchoring (user ruling 2026-12-23: bottom-right collided
# visually with the drawing frame region and read worse), mouse STOP (a minimap click must
# never fall through to the canvas drag surface beneath), and the persisted visibility —
# subscribed to the SAME canvas-style broadcast that drives the grid, so one Settings toggle
# reaches both.
# 配置浮层：**右上角**锚定（用户裁定 2026-12-23：右下角与图框区域视觉相撞、观感更差）；
# 鼠标以 STOP 截住（小地图上的点击绝不能穿透到下层画布拖拽面）；并采纳持久化可见性 ——
# 订阅驱动网格的**同一条**画布样式广播，一个 Settings 开关同时到达两者。
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	focus_mode = Control.FOCUS_NONE
	anchor_left = 1.0
	anchor_top = 0.0
	anchor_right = 1.0
	anchor_bottom = 0.0
	offset_left = -GP_SIZE.x - GP_MARGIN
	offset_top = GP_MARGIN
	offset_right = -GP_MARGIN
	offset_bottom = GP_MARGIN + GP_SIZE.y
	# Headless-resilient guard: Settings is an autoload, absent outside the live app.
	# 无界面容错护栏：Settings 是自动加载单例，脱离活动现场时不存在。
	var gpSettings: Object = GPCanvas2D.gpResolveAutoload(self, "Settings")
	if gpSettings != null and gpSettings.has_signal("gpCanvasStyleChanged"):
		gpSettings.gpCanvasStyleChanged.connect(_gpOnStyleChanged)
		visible = bool(gpSettings.gpShowMinimap)


# The View-menu toggle lands here through Settings.gpApplyCanvasStyle().
# 「视图」菜单开关经 Settings.gpApplyCanvasStyle() 落到这里。
func _gpOnStyleChanged() -> void:
	var gpSettings: Object = GPCanvas2D.gpResolveAutoload(self, "Settings")
	if gpSettings != null:
		visible = bool(gpSettings.gpShowMinimap)


# Poll the host ports once per frame while visible: redraw ONLY when the drawn state actually
# changed (camera / node count / graph revision / sheet). Hidden = zero cost. Polling instead of
# signal wiring covers EVERY camera write path (pan / zoom / fit / jump) without touching any
# of them — the canvas hot paths stay untouched.
# 可见时每帧轮询宿主端口：仅当被绘状态真的变了（相机 / 图元数 / 图版本 / 图纸）才重绘。
# 隐藏即零成本。轮询而非接线，天然覆盖**所有**相机写入路径（平移 / 缩放 / 适配 / 跳转），
# 不必改动其中任何一处 —— 画布热路径零改动。
func _process(_gpDelta: float) -> void:
	if not visible or gpHost == null:
		return
	# Lazy link-store wiring (batch C): a link create/delete/sync must repaint the exits even
	# when no graph revision bumped. Retried until it lands, because the store arrives on the
	# canvas's actions after this widget may already be in the tree.
	# 惰性接线 link store（批次 C）：link 的建立 / 删除 / 同步必须重绘出口，即便图版本没有
	# bump。落地前持续重试 —— store 注入画布 actions 的时机可能晚于本控件进树。
	if not _gpLinkWired:
		var gpStore: Object = null
		if gpHost.gpActions != null:
			gpStore = gpHost.gpActions.gpLinkStore as Object
		if gpStore != null and gpStore.has_signal("gpChanged"):
			gpStore.gpChanged.connect(queue_redraw)
			_gpLinkWired = true
	var gpCam: Vector3 = Vector3(gpHost.gpViewZoom, gpHost.gpViewOffset.x, gpHost.gpViewOffset.y)
	var gpCount: int = 0
	var gpRev: int = -1
	if gpHost.gpGraph != null:
		gpCount = gpHost.gpGraph.gpNodes.size()
		gpRev = gpHost.gpGraph.gpRevision
	var gpSheetId: String = "" if gpHost.gpSheet == null else gpHost.gpSheet.gpId
	if gpCam != _gpLastCam or gpCount != _gpLastCount or gpRev != _gpLastRevision \
			or gpSheetId != _gpLastSheetId:
		_gpLastCam = gpCam
		_gpLastCount = gpCount
		_gpLastRevision = gpRev
		_gpLastSheetId = gpSheetId
		queue_redraw()


func _draw() -> void:
	if gpHost == null:
		return
	# Panel backdrop + border. / 面板底 + 边框。
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.09, 0.10, 0.14, 0.92))
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.45, 0.50, 0.60, 0.85), false, 1.0)
	var gpWorld: Rect2 = _gpWorldRect()
	var gpContent: Rect2 = gpFitContent(gpWorld, size, GP_FILL)
	# Sheet paper. / 图纸纸面。
	var gpSheetRect: Rect2 = _gpSheetRect()
	if gpSheetRect.size.x > 0.0:
		draw_rect(_gpToMini(gpSheetRect, gpWorld, gpContent), Color(0.62, 0.67, 0.76, 0.28), true)
	# Placed symbols (+ the rect table reused by the exit-marker pass below).
	# 已放置图元（矩形表同时供下方出口标记环节复用）。
	var gpNodeColor: Color = Color(0.40, 0.62, 1.00, 0.85)
	var gpRectById: Dictionary = {}
	if gpHost.gpGraph != null:
		for gpN in gpHost.gpGraph.gpNodes:
			var gpR: Rect2 = GPCanvasHitTest.gpNodeRect(
				gpHost.gpGraph, gpHost.gpDefLookupCallable(), gpN.gpInstanceId)
			if gpR.size.x <= 0.0:
				continue
			gpRectById[gpN.gpInstanceId] = gpR
			draw_rect(_gpToMini(gpR, gpWorld, gpContent), gpNodeColor, true)
	# Current viewport rectangle, CLAMPED to the map body (user ruling 2026-12-23: a zoomed-out
	# viewport maps to a rect far larger than the widget, and its spill lines pollute the whole
	# canvas — the frame must never exceed the map).
	# 当前视口矩形，**夹取**进图体（用户裁定 2026-12-23：缩得很小的视口映射出的矩形远大于
	# 控件本体，溢出的线会污染整幅画布 —— 视口框绝不得超过图体）。
	var gpVp: Rect2 = gpViewportWorld(gpHost.gpViewOffset, gpHost.gpViewZoom, gpHost.size)
	if gpVp.size.x > 0.0:
		var gpMiniVp: Rect2 = gpClampRect(_gpToMini(gpVp, gpWorld, gpContent),
			Rect2(Vector2.ZERO, size))
		if gpMiniVp.size.x > 0.0:
			draw_rect(gpMiniVp, Color(1.00, 0.85, 0.30, 0.95), false, 1.5)
	# Batch C: off-page exit markers — drawn ABOVE the viewport rect so a marker stays visible
	# even inside the current view rectangle.
	# 批次 C：离页出口标记 —— 画在视口矩形**之上**，视口内的标记也保持可见。
	var gpNodesArr: Array = gpHost.gpGraph.gpNodes if gpHost.gpGraph != null else []
	_gpMarkers = gpExitMarkers(gpNodesArr, gpRectById, gpWorld, gpContent,
		gpHost.gpDefLookupCallable())
	var gpFont: Font = ThemeDB.fallback_font
	for gpM in _gpMarkers:
		var gpCol: Color = GP_COL_BROKEN if bool(gpM["broken"]) else GP_COL_OK
		draw_circle(gpM["pos"], GP_MARKER_R, gpCol)
		draw_circle(gpM["pos"], GP_MARKER_R, Color(1, 1, 1, 0.9), false, 1.0)
		# The peer drawing number rides the marker ("" / "?" stays silent — the amber colour
		# already says "broken").
		# 对端图号随标记书写（"" /「?」保持静默 —— 琥珀色已经说明「已断」）。
		var gpNo: String = str(gpM["number"])
		if gpNo != "" and gpNo != "?":
			draw_string(gpFont, gpM["pos"] + Vector2(GP_MARKER_R + 3.0, 4.0), gpNo,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 9)


# Click = jump; drag = continuous jump (each motion event re-emits; the canvas write path is
# offset-only, so this stays cheap).
# 单击即跳转；拖拽即连续跳转（每个移动事件重新发射；画布写入路径只改偏移，故保持廉价）。
func _gui_input(gpEvent: InputEvent) -> void:
	if gpEvent is InputEventMouseButton:
		var gpMb: InputEventMouseButton = gpEvent as InputEventMouseButton
		if gpMb.button_index != MOUSE_BUTTON_LEFT:
			return
		if gpMb.pressed:
			# An exit marker wins over a camera jump (batch C): pressing on one routes through
			# the canvas's EXISTING gpJumpToPeerRequested funnel — the same path as the
			# connector's context menu — so the controller stays untouched. Markers never start
			# a camera drag.
			# 出口标记优先于相机跳转（批次 C）：在标记上按下时走画布**既有**的
			# gpJumpToPeerRequested 漏斗 —— 与连接符右键菜单同一条路径 —— 控制器零改动。
			# 标记永不启动相机拖拽。
			var gpHit: String = gpMarkerHit(gpMb.position, _gpMarkers, GP_HIT_R)
			if gpHit != "" and gpHost != null:
				# Focus the host canvas FIRST: the minimap STOPs the mouse, so clicking it never
				# focuses the pane beneath — without this the jump would bind into whatever pane
				# happened to be active, not the one the user is looking at (real-machine
				# feedback 2026-12-23).
				# **先**让宿主画布取焦：小地图 STOP 截住了鼠标，点击它不会让下层窗格获得焦点
				# —— 若不如此，跳转会绑进「碰巧活动」的窗格，而不是用户正看着的那个
				#（2026-12-23 真机反馈）。
				gpHost.grab_focus()
				gpHost.gpJumpToPeerRequested.emit(gpHit)
				accept_event()
				return
			_gpDragging = true
			_gpJumpAt(gpMb.position)
		else:
			_gpDragging = false
		accept_event()
	elif gpEvent is InputEventMouseMotion:
		if _gpDragging:
			_gpJumpAt((gpEvent as InputEventMouseMotion).position)
			accept_event()


# Convert a minimap-local point to a world point (clamped to the content rect) and emit.
# 把小地图本地点换算为世界点（夹取到内容矩形内）并发射。
func _gpJumpAt(gpMini: Vector2) -> void:
	var gpWorld: Rect2 = _gpWorldRect()
	var gpContent: Rect2 = gpFitContent(gpWorld, size, GP_FILL)
	if gpContent.size.x <= 0.0:
		return
	var gpClamped: Vector2 = gpMini.clamp(gpContent.position, gpContent.end)
	gpJumpRequested.emit(gpMiniToWorld(gpClamped, gpWorld, gpContent))


# The world extent this map draws: paper + every placed symbol union (content dragged outside
# the frame must stay reachable), degrading per gpWorldBounds.
# 本图绘制的世界范围：纸面与每个已放置图元的并集（拖到图框外的内容也必须可达），
# 降级规则见 gpWorldBounds。
func _gpWorldRect() -> Rect2:
	var gpNodeRects: Array[Rect2] = []
	if gpHost.gpGraph != null:
		for gpN in gpHost.gpGraph.gpNodes:
			var gpR: Rect2 = GPCanvasHitTest.gpNodeRect(
				gpHost.gpGraph, gpHost.gpDefLookupCallable(), gpN.gpInstanceId)
			if gpR.size.x > 0.0:
				gpNodeRects.append(gpR)
	return gpWorldBounds(_gpSheetRect(), gpNodeRects)


# The sheet paper rect in world mm (empty when no sheet is bound).
# 图纸纸面的世界 mm 矩形（无绑定时为空矩形）。
func _gpSheetRect() -> Rect2:
	var gpS: GPSheet = gpHost.gpSheet
	if gpS == null:
		return Rect2()
	return Rect2(gpS.gpPaperOrigin, Vector2(gpS.gpWidthMM, gpS.gpHeightMM))


# Map a world rect into minimap-local coordinates. The scale is uniform by construction
# (gpFitContent preserves aspect), so the size maps component-wise.
# 把世界矩形映射到小地图本地坐标。比例尺按构造是均匀的（gpFitContent 保持纵横比），
# 故尺寸可逐分量映射。
func _gpToMini(gpR: Rect2, gpWorld: Rect2, gpContent: Rect2) -> Rect2:
	var gpScale: Vector2 = gpContent.size / gpWorld.size
	return Rect2(gpWorldToMini(gpR.position, gpWorld, gpContent), gpR.size * gpScale)


# ---------------------------------------------------------------------------
# Static pure mapping (pinned headless) / 静态纯映射（headless 钉住）
# ---------------------------------------------------------------------------

# Union of the paper and every placed symbol: the sheet wins when bound, node rects still GROW
# it (content outside the frame is reachable); no sheet -> node union; nothing at all -> the
# A3 fallback. The result is never empty — gpFitContent divides by the extent.
# 纸面与所有已放置图元的并集：有图纸时以图纸为基，图元矩形仍会**扩张**它（图框外内容可达）；
# 无图纸 -> 图元并集；全空 -> A3 回退。结果**永不**为空 —— gpFitContent 要除以范围。
static func gpWorldBounds(gpSheetRect: Rect2, gpNodeRects: Array[Rect2]) -> Rect2:
	var gpOut: Rect2 = gpSheetRect if gpSheetRect.size.x > 0.0 else Rect2()
	for gpR in gpNodeRects:
		gpOut = gpOut.merge(gpR) if gpOut.size.x > 0.0 else gpR
	if gpOut.size.x <= 0.0:
		return GP_FALLBACK_WORLD
	return gpOut


# Fit the world rect into the widget size, aspect-preserved and centred. Returns the content
# rect in minimap-local coordinates.
# 把世界矩形适配进控件尺寸，保持纵横比并居中。返回小地图本地坐标的内容矩形。
static func gpFitContent(gpWorld: Rect2, gpAvail: Vector2, gpFill: float = GP_FILL) -> Rect2:
	if gpAvail.x <= 1.0 or gpAvail.y <= 1.0 or gpWorld.size.x <= 0.0 or gpWorld.size.y <= 0.0:
		return Rect2(gpAvail * 0.5, Vector2.ZERO)
	var gpScale: float = minf(gpAvail.x / gpWorld.size.x, gpAvail.y / gpWorld.size.y) * gpFill
	var gpSz: Vector2 = gpWorld.size * gpScale
	return Rect2((gpAvail - gpSz) * 0.5, gpSz)


# World point -> minimap-local point. / 世界点 -> 小地图本地点。
static func gpWorldToMini(gpW: Vector2, gpWorld: Rect2, gpContent: Rect2) -> Vector2:
	var gpScale: Vector2 = gpContent.size / gpWorld.size
	return gpContent.position + (gpW - gpWorld.position) * gpScale


# Minimap-local point -> world point (the inverse of gpWorldToMini).
# 小地图本地点 -> 世界点（gpWorldToMini 的逆变换）。
static func gpMiniToWorld(gpM: Vector2, gpWorld: Rect2, gpContent: Rect2) -> Vector2:
	var gpScale: Vector2 = gpContent.size / gpWorld.size
	return gpWorld.position + (gpM - gpContent.position) / gpScale


# The viewport rectangle in world coordinates, from the raw camera numbers.
# screenFromWorld(w) = w * zoom + offset, so worldFromScreen(s) = (s - offset) / zoom and the
# screen rect (0,0,viewSize) maps to position = -offset/zoom, size = viewSize/zoom.
# 由相机原始数值给出视口的世界矩形。
# screenFromWorld(w) = w * zoom + offset，故 worldFromScreen(s) = (s - offset) / zoom，
# 屏幕矩形 (0,0,viewSize) 映射为 position = -offset/zoom、size = viewSize/zoom。
static func gpViewportWorld(gpOffset: Vector2, gpZoom: float, gpViewSize: Vector2) -> Rect2:
	if gpZoom <= 0.0:
		return Rect2()
	return Rect2(-gpOffset / gpZoom, gpViewSize / gpZoom)


# Clamp a minimap-local rect into the map body (pure; pinned headless). The viewport rect of a
# zoomed-out view maps FAR beyond the widget — user ruling 2026-12-23: the yellow frame must
# never exceed the map body, so it is intersected with the widget bounds (empty when disjoint).
# 把小地图本地矩形夹取进图体（纯函数；headless 钉住）。缩小视图的视口矩形映射远超控件 ——
# 用户裁定 2026-12-23：黄色视口框绝不得超过图体，故与控件边界求交（不相交时为空）。
static func gpClampRect(gpR: Rect2, gpBounds: Rect2) -> Rect2:
	return gpR.intersection(gpBounds)


# ---------------------------------------------------------------------------
# Batch C: off-page exit markers (pure) / 批次 C：离页出口标记（纯函数）
# ---------------------------------------------------------------------------

# The exit markers of the current sheet, in MINIMAP coordinates. A marker exists for every
# connector node that CLAIMS a cross-sheet link (props carry link_id — the D16 predicate's
# own fallback, so custom-pack connectors participate without a def); its colour/state comes
# from GPOffPageIndex (the session index the owner refreshes). PURE over its inputs + the
# session index — pinned headless via gpSetContext.
# 当前图纸的出口标记，坐标为**小地图本地**。每个「声称」了跨图纸连接的连接符各一枚
# （props 带 link_id —— D16 判谓自带的兜底，用户包连接符无定义也参与）；颜色 / 状态来自
# GPOffPageIndex（持有者刷新的会话索引）。对入参与会话索引**纯** —— 经 gpSetContext
# 即可 headless 钉住。
# [param gpNodes] the current graph's nodes (untyped Array on purpose: callers pass the live
#   graph array directly). / 当前图的节点（刻意不写泛型：调用方直接传活跃图数组）。
# [param gpRectById] {instance_id: Rect2} node rects ALREADY in world mm. / 已是世界 mm 的节点矩形表。
# [param gpDefLookup] the canvas's def lookup (may be invalid). / 画布的定义查找（可为无效 Callable）。
# Returns [{id, pos, broken, number}] with pos in minimap-local coordinates ("" world rects skipped).
# 返回 [{id, pos, broken, number}]，pos 为小地图本地坐标（世界矩形为空者跳过）。
static func gpExitMarkers(gpNodes: Array, gpRectById: Dictionary, gpWorld: Rect2,
		gpContent: Rect2, gpDefLookup: Callable) -> Array[Dictionary]:
	var gpOut: Array[Dictionary] = []
	if gpWorld.size.x <= 0.0 or gpContent.size.x <= 0.0:
		return gpOut
	for gpN in gpNodes:
		var gpNode: GPPIDNode = gpN as GPPIDNode
		if gpNode == null:
			continue
		# Only connectors that CLAIM a link are exits; an unlinked flag has nowhere to go.
		# 只有**声称**了 link 的连接符才是出口；未连线的旗标无处可去。
		if not (gpNode.gpProps as Dictionary).has(GPOffPageLink.GP_KEY_LINK_ID):
			continue
		var gpR: Rect2 = gpRectById.get(gpNode.gpInstanceId, Rect2()) as Rect2
		if gpR.size.x <= 0.0:
			continue
		gpOut.append({
			"id": gpNode.gpInstanceId,
			"pos": gpWorldToMini(gpR.get_center(), gpWorld, gpContent),
			"broken": GPOffPageIndex.gpFlagBrokenFor(gpNode),
			"number": GPOffPageIndex.gpRefTextFor(gpNode),
		})
	return gpOut


# The marker under a minimap-local point, or "" — pure hit-test with a generous radius.
# 小地图本地点下的标记 id，无则 "" —— 纯命中判定，半径刻意放宽。
static func gpMarkerHit(gpMini: Vector2, gpMarkers: Array[Dictionary], gpHitR: float) -> String:
	for gpM in gpMarkers:
		if gpMini.distance_to(gpM["pos"]) <= gpHitR:
			return str(gpM["id"])
	return ""
