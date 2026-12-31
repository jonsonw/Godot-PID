class_name GPGraphBinder
extends Node

# Binds a GPPIDGraph data model to the Node2D view tree under a world root.
# 把 GPPIDGraph 数据模型绑定到 world root 下的 Node2D 视图树。
# This component owns the incremental view caches and the sync logic so the
# canvas can stay focused on input, camera and coordinate transforms.
# 本组件持有增量视图缓存与同步逻辑，使画布只专注于输入、相机与坐标变换。
# Coding rule: every variable must declare its type explicitly (including container types).
# 编码规范：所有变量均显式声明类型（含容器类型）。
# GPSymbolView / GPEdgeView are global class_name — no preload constant needed.
# GPSymbolView / GPEdgeView 是全局 class_name，无需 preload 常量。

# Data model and definitions injected by the owning canvas before each sync.
# 由所属画布在每次同步前注入的数据模型与图元定义。
var gpGraph: GPPIDGraph = null
var gpDefs: Array[GPSymbolDef] = []

# Node2D that holds all symbol/edge view nodes and carries the camera transform.
# 承载所有图元/连线视图节点并承载相机变换的 Node2D。
var gpWorldRoot: Node2D = null

# Current canvas zoom, pushed by the owning canvas. Edge views need it to keep line widths,
# dashes, arrowheads and halos above their screen-space floors.
# 由所属画布推送的当前缩放。连线视图需要它来把线宽、虚线、箭头与光晕保持在屏幕空间下限之上。
var gpZoom: float = 1.0

# Injected render-style snapshot. Passed to every view so the render layer
# stays autoload-free; rebuilt and re-pushed by the owning canvas on locale / font change.
# 注入的渲染样式快照。传给每个视图，使 render 层不依赖 autoload；
# 语言 / 字号变化时由所属画布重建并重推。
var gpStyle: GPRenderStyle = null

# Incremental view caches: id -> view node. Used for sync instead of full rebuild.
# 增量视图缓存：id → 视图节点。用于增量同步而非全量重建。
var _gpSymbolViews: Dictionary = {}
var _gpEdgeViews: Dictionary = {}

# The stream-trace overlay this binder installs (public port: the context menu toggles it
# through here rather than reaching into children by name).
# 本绑定器安装的流程追踪浮层（公开端口：右键菜单经此开关，而非按名字钻子节点）。
var gpTraceLayer: GPStreamTraceLayer = null

# Last graph revision seen by the binder (D03). A revision change means something IN THE MODEL
# changed even when object references stayed equal (in-place mutation), so the cached views must
# repaint. This is the replacement for the old reference-only criterion.
# 绑定器上次看到的图修订号（D03）。修订号变化意味着**模型**变了、即使对象引用仍相等（原地
# 修改），故缓存视图必须重绘。这是旧「仅比引用」判据的替代。
var _gpLastRevision: int = -1


# W19: mount the navigation minimap here. WHY THE BINDER: canvas_2d sits exactly on its file
# budget (only-shrink rule), and the binder is the canvas' Node-typed collaborator — guaranteed
# in-tree with the canvas as parent by the time _ready() runs, and the minimap IS a read-only
# graph view, which is this class' domain. One write funnel: the widget only emits
# gpJumpRequested; the canvas' view controller owns the offset-only pan (gpPanToWorld).
# W19：在此挂载导航小地图。**为何是绑定器**：canvas_2d 恰好顶在文件预算上（只减不增），
# 而绑定器是画布的 Node 型协作者 —— _ready() 时必然已在树内、且父节点就是画布；小地图本就是
# 一个**只读的图视图**，正属本类管辖。写入单一漏斗：控件只发 gpJumpRequested；画布的视图
# 控制器持有「只改偏移」的平移（gpPanToWorld）。
func _ready() -> void:
	var gpCv: GPCanvas2D = get_parent() as GPCanvas2D
	if gpCv == null:
		return
	var gpMini: GPMinimap = GPMinimap.new(gpCv)
	gpMini.name = "Minimap"
	gpMini.gpJumpRequested.connect(gpCv.gpViewController.gpPanToWorld)
	gpCv.add_child(gpMini)
	# W19 gamification C: the stream-trace overlay mounts beside the minimap under the SAME
	# ownership ruling — a read-only view of the bound graph, so the binder (not the canvas)
	# installs it.
	# W19 游戏化 C：流程追踪浮层与 minimap 并排挂载，同一归属裁定 —— 绑定图的只读视图，
	# 故由 binder（而非画布）安装。
	gpTraceLayer = GPStreamTraceLayer.new(gpCv)
	gpTraceLayer.name = "StreamTrace"
	gpCv.add_child(gpTraceLayer)

# Whether newly created symbol views should play the drop animation. FALSE until the first sync
# has completed: opening a drawing must not pop 500 symbols at once — only symbols the user
# places (or that arrive later, e.g. pasted / imported ones) are worth announcing.
# 新建的图元视图是否播放落位动画。首次同步完成前为 false：打开一张图纸不该让 500 个图元同时
# 弹一下 —— 只有用户放置（或稍后到达，如粘贴 / 导入）的图元值得被「宣布」。
var _gpSpawnArmed: bool = false

# Find a symbol definition by its id.
# 按 id 查找图元定义。
func gpDefFor(gpTypeId: String) -> GPSymbolDef:
	for gpD in gpDefs:
		if gpD.gpId == gpTypeId:
			return gpD
	return null

# Callable wrapper of gpDefFor(), handed to GPEdgeView so it can resolve port positions without
# knowing the binder or the library.
# gpDefFor() 的 Callable 包装，交给 GPEdgeView，使其无需知晓绑定器或图元库即可解析端口位置。
func _gpLookupDef(gpTypeId: String) -> GPSymbolDef:
	return gpDefFor(gpTypeId)

# Return the symbol view node for an id, or null if not present.
# 按 id 返回图元视图节点；不存在则返回 null。
func gpGetSymbolView(gpId: String) -> GPSymbolView:
	return _gpSymbolViews.get(gpId, null) as GPSymbolView

# Return the edge view node for an id, or null if not present.
# 按 id 返回连线视图节点；不存在则返回 null。
func gpGetEdgeView(gpId: String) -> GPEdgeView:
	return _gpEdgeViews.get(gpId, null) as GPEdgeView

# Every routed polyline already on the sheet (optionally skipping one id). Handed to the
# auto-router so a new pipe prefers a corridor no other line has taken.
# 图纸上已有的每条已布线折线（可跳过某个 id）。交给自动布线器，使新管线优先选择
# 别处尚未占用的通道。
func gpExistingPolylines(gpSkipId: String = "") -> Array[PackedVector2Array]:
	var gpOut: Array[PackedVector2Array] = []
	for gpId in _gpEdgeViews.keys():
		if gpId == gpSkipId:
			continue
		var gpV: GPEdgeView = _gpEdgeViews[gpId] as GPEdgeView
		if gpV == null:
			continue
		var gpPts: PackedVector2Array = gpV.gpPolyline()
		if gpPts.size() >= 2:
			gpOut.append(gpPts)
	return gpOut

# Sync both symbol and edge views to the current graph state.
# 将图元与连线视图同步到当前图状态。
# [param gpG] the topology graph to render.
# [param gpD] available symbol definitions.
# [param gpSelection] ids of currently selected nodes (multi-select; drives the highlight).
# [param gpSelection] 当前选中节点的 id 集合（多选；驱动高亮）。
# [param gpConnectFrom] current connect-source node id (for highlight).
# [param gpZoomIn] current canvas zoom (drives the screen-space floors in GPEdgeStyle).
# [param gpZoomIn] 当前画布缩放（驱动 GPEdgeStyle 中的屏幕空间下限）。
# [param gpEdgeSelection] currently selected edge ids (drives edge halo; separate array from nodes).
# [param gpEdgeSelection] 当前选中的边 id 集合（驱动边光晕；与节点选择分属不同数组）。
# [param gpEditingEdgeId] edge whose grip is being dragged right now (edit-state highlight), or "".
# [param gpEditingEdgeId] 当前正被拖拽抓取点的边 id（编辑态高亮），无则 ""。
func gpSync(gpG: GPPIDGraph, gpD: Array[GPSymbolDef], gpSelection: Array[String],
		gpConnectFrom: String, gpZoomIn: float = 1.0,
		gpEdgeSelection: Array[String] = [], gpEditingEdgeId: String = "") -> void:
	gpGraph = gpG
	gpDefs = gpD
	gpZoom = maxf(gpZoomIn, 0.01)
	if gpGraph == null or gpWorldRoot == null:
		return
	var gpRevisionChanged: bool = gpGraph.gpRevision != _gpLastRevision
	_gpSyncSymbolViews(gpSelection, gpConnectFrom, gpRevisionChanged)
	_gpSyncEdgeViews(gpSelection, gpEdgeSelection, gpEditingEdgeId, gpRevisionChanged)
	_gpLastRevision = gpGraph.gpRevision

# Incrementally sync symbol view nodes with gpGraph.gpNodes().
# 增量同步图元视图节点与 gpGraph.gpNodes()。
func _gpSyncSymbolViews(gpSelection: Array[String], gpConnectFrom: String,
		gpRevisionChanged: bool = false) -> void:
	var gpFresh: Dictionary = {}
	for gpN in gpGraph.gpNodes:
		var gpId: String = gpN.gpInstanceId
		# One view per DISTINCT id per pass. The id->view cache is only written back at the END of
		# this function, so without this guard a duplicate entry on the FIRST sync (empty cache)
		# would create a SECOND view for the same id and orphan the first — a leaked view that no
		# later sync tracks, frees, or repaints (2026-11-04 move_child OOB investigation).
		# 每个**去重** id 每次同步恰一个视图。id→视图缓存要到本函数末尾才写回，若无此守卫，
		# 首次同步（空缓存）遇到重复条目会为同一 id 建出**第二个**视图并使第一个沦为孤儿 ——
		# 一个后续同步既不追踪、不释放也不重绘的泄漏视图（2026-11-04 move_child 越界排查）。
		if gpId == "" or gpFresh.has(gpId):
			continue
		var gpV: GPSymbolView = null
		if _gpSymbolViews.has(gpId):
 # Reuse existing view and rebind ALL authoritative data.
 # 复用已有视图并重绑全部权威数据。
			gpV = _gpSymbolViews[gpId] as GPSymbolView
 # Flicker fix: sync runs on EVERY canvas repaint, so repaint only when something actually
 # changed — the def object was swapped (re-exported symbol), the graph itself was swapped
 # (open another file), or the derived world transform moved. Reference equality is the right
 # test: gpRegisterDefs() replaces the def object behind the SAME id, and that is exactly the
 # case the repaint must catch.
 # 闪烁修复：sync 在画布**每一次**重绘时都会跑，故仅在真正变化时才重绘 —— 定义对象被替换
 #（重新导出的图元）、图对象被替换（打开另一文件）、或推导世界变换移动了。引用相等就是正确的
 # 判据：gpRegisterDefs() 会替换同一 id 背后的定义对象，而这正是重绘必须捕捉的情形。
			var gpNewDef: GPSymbolDef = gpDefFor(gpN.gpSymbolId)
			var gpRebound: bool = gpV.gpNode != gpN or gpV.gpDef != gpNewDef \
				or gpV.gpGraph != gpGraph
			# "Same instance, new definition" is the ONLY case worth a flash: it is what a symbol
			# re-save looks like from here. A swapped graph (another file) or a swapped node object
			# (reload) merely rebuilds, and flashing the whole sheet on open would be noise.
			# 「同一实例、定义变了」是唯一值得闪一下的情形：图元重新保存后从这里看就是这样。
			# 图对象被换（换文件）或节点对象被换（重载）都只是重建，打开时整图闪一遍是噪音。
			var gpDefSwapped: bool = gpV.gpDef != gpNewDef and gpV.gpNode == gpN
			gpV.gpNode = gpN
			gpV.gpNodeId = gpId
 # Rebind the definition too. When a symbol is re-exported, gpRegisterDefs()
 # replaces the GPSymbolDef object behind the SAME id, so a view that keeps
 # its old reference would silently keep painting the stale geometry.
 # This single line is what makes "overwrite a symbol -> every placed
 # instance refreshes" actually work.
 # 同时重绑定义。重新导出图元时 gpRegisterDefs() 会替换同一 id 背后的
 # GPSymbolDef 对象，若视图保留旧引用，就会静默地继续绘制过期几何。
 # 这一行正是「覆盖图元 → 所有已放置实例同步刷新」得以生效的关键。
			gpV.gpDef = gpNewDef
 # Rebind the mount context BEFORE the transform: a mounted child derives its world frame
 # from the graph's parent chain, so the graph must be in place when gpUpdateTransform() runs.
 # 必须在更新变换**之前**重绑挂载上下文：挂载子件的世界坐标系由图中的父链推导，
 # 故 gpUpdateTransform() 执行时图必须已就位。
			gpV.gpGraph = gpGraph
			gpV.gpDefLookupCb = _gpLookupDef
			gpV.gpZoom = gpZoom
			gpV.gpSetMotionEnabled(gpStyle == null or gpStyle.gpMotionEnabled)
			var gpMoved: bool = gpV.gpUpdateTransform()
 # The definition drives the painted geometry, so a rebind needs a repaint of BOTH
 # layers (label on the view, glyph + ports on the body child) — but only when something
 # actually changed, or every idle mouse motion repaints the whole sheet (the flicker).
 # 定义驱动所绘几何，故重绑需要重绘「两层」（视图上的标签，body 子节点上的字形与端口）
 # —— 但仅在真正变化时：否则每一次静止的鼠标移动都会把整张图重绘一遍（即闪烁）。
			if gpRebound or gpMoved or gpRevisionChanged:
				gpV.gpRepaint()
			if gpDefSwapped:
				gpV.gpPlayFlash()
		else:
 # Create a new view for this node.
 # 为该节点创建新视图。
			gpV = GPSymbolView.new()
			var gpDef: GPSymbolDef = gpDefFor(gpN.gpSymbolId)
			gpV.gpInit(gpN, gpDef, gpGraph, _gpLookupDef)
			gpV.gpStyle = gpStyle
			gpV.gpZoom = gpZoom
			gpV.gpSetMotionEnabled(gpStyle == null or gpStyle.gpMotionEnabled)
			# Tags are text: oversample them for the camera scale so an N mm tag is rasterised at
			# its on-screen size instead of being magnified from N pixels. The property is an ENUM
			# (`= true` coerces to 1 = DISABLED), hence the constant.
			# 位号是文字：按相机缩放过采样，使 N mm 的位号按屏幕实际尺寸光栅化，而非由 N 像素放大。
			# 该属性是**枚举**（写 `= true` 会被强转为 1 = DISABLED），故用常量。
			gpV.oversampling_with_scale = CanvasItem.OVERSAMPLING_WITH_SCALE_ENABLED
			gpWorldRoot.add_child(gpV)
			# AFTER add_child: the pop needs a SceneTree to bind its tween to.
			# 在 add_child 之后：回弹补间需要一个 SceneTree 才能绑定。
			if _gpSpawnArmed:
				gpV.gpPlaySpawn()
 # Multi-select: every id in the selection set lights up, not just the primary one.
 # 多选：选择集中的每个 id 都会高亮，而不只是主选项。
		gpV.gpSetSelected(gpSelection.has(gpId))
		gpV.gpSetConnectSource(gpId == gpConnectFrom)
		gpFresh[gpId] = gpV
	# Remove stale symbol views.
	# 删除已不存在的图元视图。
	for gpId in _gpSymbolViews.keys():
		if not gpFresh.has(gpId):
			var gpV: Node2D = _gpSymbolViews[gpId]
			gpV.queue_free()
	# ---- z-order: a host must be painted BEFORE its mounted children ----
	# ---- z 序：宿主必须先于其挂载子件绘制 ----
	# The graph is flat, so the paint order is DERIVED from the mount depth (top-level = 0). Without
	# this, a nozzle created after its vessel would be appended as a later sibling and could be drawn
	# over the host — which is exactly what must NOT happen to a child that the host should occlude.
	# Symbols are compacted into the LEADING sibling indices, so the edge views keep their existing
	# "painted above the symbols" relationship.
	# 图为平铺结构，故绘制顺序**由挂载深度推导**（顶层 = 0）。若不做，在宿主之后创建的管口会被
	# 追加为更晚的同级节点而可能压住宿主 —— 这恰恰是「应当被宿主遮挡的子件」绝不能发生的。
	# 图元被压实到**靠前的**同级下标，从而让连线视图保持其既有的「画在图元之上」的关系。
	if gpWorldRoot != null:
		var gpAt: int = 0
		# Defense in depth: one view is placed EXACTLY ONCE per sync. If the model ever carries a
		# duplicate entry (same object appended twice, or two nodes sharing an id), the paint order
		# would otherwise be longer than the distinct view set and move_child would run past the
		# last valid sibling index (2026-11-04 user report). The model now refuses duplicate adds;
		# this guard keeps the binder correct even if a future caller reintroduces one.
		# 纵深防御：一个视图每次同步**只放置一次**。若模型再出现重复条目（同一对象被追加两次，
		# 或两个节点共用一个 id），绘制序将长于去重视图集，move_child 会越过最后一个合法同级
		# 下标（2026-11-04 用户报告）。模型现已拒绝重复添加；此守卫保证即使未来某调用方再引入
		# 重复，绑定器依然正确。
		var gpPlaced: Dictionary = {}
		for gpId in _gpPaintOrder():
			if not gpFresh.has(gpId):
				continue
			if gpPlaced.has(gpId):
				continue
			gpPlaced[gpId] = true
			var gpView: GPSymbolView = gpFresh[gpId]
			if gpView.get_index() != gpAt:
				gpWorldRoot.move_child(gpView, gpAt)
			gpAt += 1
	_gpSymbolViews = gpFresh
	# From now on, a view the user causes to appear is worth a pop. See _gpSpawnArmed.
	# 此后由用户行为产生的视图才值得弹一下。见 _gpSpawnArmed。
	_gpSpawnArmed = true


# Symbol ids in paint order: by mount depth ascending (hosts first), ties broken by the graph's own
# declaration order so the sequence is deterministic frame to frame.
# 图元 id 的绘制顺序：按挂载深度升序（宿主在前），同深度按图自身的声明顺序打破平局，
# 使序列逐帧确定。
func _gpPaintOrder() -> Array[String]:
	var gpDepth: Dictionary = {}
	var gpIndex: Dictionary = {}
	var gpIds: Array[String] = []
	for gpI in range(gpGraph.gpNodes.size()):
		var gpId: String = gpGraph.gpNodes[gpI].gpInstanceId
		gpIndex[gpId] = gpI
		gpIds.append(gpId)
	for gpId in gpIds:
		_gpFillDepth(gpId, gpDepth)
	var gpOut: Array[String] = gpIds.duplicate()
	gpOut.sort_custom(func(gpA: String, gpB: String) -> bool:
		var gpDA: int = int(gpDepth.get(gpA, 0))
		var gpDB: int = int(gpDepth.get(gpB, 0))
		if gpDA != gpDB:
			return gpDA < gpDB
		return int(gpIndex.get(gpA, 0)) < int(gpIndex.get(gpB, 0)))
	return gpOut


# Mount depth of gpId, memoised into gpDepth. Walks up the parent chain; a missing host, a cycle or
# a top-level node all terminate at depth 0.
# gpId 的挂载深度，结果记入 gpDepth。沿父链上溯；宿主缺失、出现环或到达顶层均终止于深度 0。
func _gpFillDepth(gpId: String, gpDepth: Dictionary) -> void:
	var gpChain: Array[String] = []
	var gpSeen: Dictionary = {}
	var gpCur: String = gpId
	while gpCur != "" and not gpSeen.has(gpCur) and not gpDepth.has(gpCur):
		var gpN: GPPIDNode = gpGraph.gpGetNode(gpCur)
		if gpN == null:
			# The host is not on this sheet: treat the walk as having reached a top-level node.
			# 宿主不在本图纸上：视作已上溯到顶层节点。
			gpCur = ""
			break
		gpSeen[gpCur] = true
		gpChain.append(gpCur)
		gpCur = gpN.gpParentUid
	# The chain's top sits at depth 0 when the walk ended at a top-level node (or a cycle), or one
	# past its known parent otherwise; the remaining ancestors then ascend from there.
	# 链顶深度为 0（上溯终止于顶层节点或成环时），否则为其已知父件深度 +1；其余各代自该处递增。
	var gpBase: int = 0
	if gpCur != "" and gpDepth.has(gpCur):
		gpBase = int(gpDepth[gpCur]) + 1
	var gpSize: int = gpChain.size()
	for gpI in range(gpSize):
		gpDepth[gpChain[gpSize - 1 - gpI]] = gpBase + gpI

# Incrementally sync edge view nodes with gpGraph.gpEdges.
# 增量同步连线视图节点与 gpGraph.gpEdges。
# [param gpSelection] selected node ids / 选中的节点 id
# [param gpEdgeSelection] selected edge ids / 选中的边 id
# [param gpEditingEdgeId] edge being grip-dragged (edit highlight) / 正被拖拽的边 id（编辑高亮）
func _gpSyncEdgeViews(gpSelection: Array[String], gpEdgeSelection: Array[String] = [],
		gpEditingEdgeId: String = "", gpRevisionChanged: bool = false) -> void:
	var gpFresh: Dictionary = {}
	for gpE in gpGraph.gpEdges:
		var gpId: String = gpE.gpInstanceId
		if gpId == "":
			continue
		var gpV: GPEdgeView = null
 # True when the EDGE OBJECT behind this view changed (reuse path only; a fresh view always
 # paints for the first time). Declared here so both branches share one scope.
 # 本视图背后的**边对象**变化时为真（仅复用路径；新建视图本就要首绘）。声明在此使两个分支
 # 共享一个作用域。
		var gpEdgeChanged: bool = false
		if _gpEdgeViews.has(gpId):
 # Reuse existing view and update its bound data.
 # 复用已有视图并更新绑定数据。
 # Flicker fix: only when something CHANGED — the edge object was swapped, or the per-frame view
 # state (zoom / selection / editing) moved. The sync runs on every canvas repaint; an unguarded
 # queue_redraw here repainted every pipe on every mouse motion.
 # 闪烁修复：仅在真正变化时 —— 边对象被替换，或逐帧视图状态（zoom / 选中 / 编辑态）移动了。
 # sync 在画布每一次重绘时都会跑；此处无守卫的 queue_redraw 会让每次鼠标移动重绘每一条管线。
			gpV = _gpEdgeViews[gpId] as GPEdgeView
			gpEdgeChanged = gpV.gpEdge != gpE
			gpV.gpEdge = gpE
		else:
 # Create a new view for this edge.
 # 为该连线创建新视图。
			gpV = GPEdgeView.new()
			gpV.gpInit(gpE, gpGraph, _gpLookupDef)
			gpV.gpStyle = gpStyle
			# Pipe line numbers are text too — same oversampling reason and enum caveat as above.
			# 管线位号同样是文字 —— 过采样理由与枚举注意事项同上。
			gpV.oversampling_with_scale = CanvasItem.OVERSAMPLING_WITH_SCALE_ENABLED
			gpWorldRoot.add_child(gpV)
 # Edge ids live in their OWN selection array (gpEdgeSel), so selection must be tested against
 # BOTH the node set and the edge set — otherwise an edge's halo never lights up and the user
 # only sees the grip triangles. Edit state is set when this edge is the one being dragged.
 # 边 id 存于独立的选择数组（gpEdgeSel），故需同时比对节点集与边集 —— 否则边的光晕永远不亮，
 # 用户只会看到抓取点三角。编辑态在本边正是被拖拽的那条时置真。
		var gpIsSel: bool = gpSelection.has(gpId) or gpEdgeSelection.has(gpId)
		if gpV.gpSetView(gpZoom, gpIsSel, false, gpId == gpEditingEdgeId) or gpEdgeChanged or gpRevisionChanged:
			gpV.queue_redraw()
		gpFresh[gpId] = gpV
	# Remove stale edge views.
	# 删除已不存在的连线视图。
	for gpId in _gpEdgeViews.keys():
		if not gpFresh.has(gpId):
			var gpV: Node2D = _gpEdgeViews[gpId]
			gpV.queue_free()
	_gpEdgeViews = gpFresh

# Queue redraw on all symbol views.
# 令所有图元视图重新绘制。
func gpRefreshSymbols() -> void:
	for gpId in _gpSymbolViews.keys():
		var gpV: GPSymbolView = _gpSymbolViews[gpId] as GPSymbolView
		gpV.gpRepaint()

# Queue redraw on all edge views.
# 令所有连线视图重新绘制。
func gpRefreshEdges() -> void:
	for gpId in _gpEdgeViews.keys():
		var gpV: GPEdgeView = _gpEdgeViews[gpId] as GPEdgeView
		gpV.queue_redraw()


# Redraw only the edge views whose ends touch one of the given nodes, and return their ids.
# 仅重绘「端口触碰给定节点集中任一节点」的连线视图，并返回其 id 列表。
#
# Why this exists / 为何需要它：
# An edge's endpoints are resolved LIVE from node positions inside GPEdgeView._draw(), so a node
# that moves during a drag must redraw its own pipes too — otherwise the pipe ends lag behind the
# symbol and then snap to the final position only when the drag commits (gpGraphChanged on release).
# 连线端点是在 GPEdgeView._draw() 内依节点位置实时解析的，故拖拽中被移动的图元必须让其管线
# 同步重绘，否则管线端点会滞后于图元、直到拖拽提交（释放时的 gpGraphChanged）才突跳到位。
# Redrawing the whole sheet every frame would work but is wasteful; this touches only the affected
# edges. Returning the id list lets callers assert / observe exactly which edges were marked.
# 每帧全图重绘虽可行但浪费，本函数只触碰受影响的边。返回 id 列表便于调用方精确断言 / 观察。
# Refresh ONE edge view in place: recompute its geometry from the live model and push it to the GPU
# ink line synchronously. This is the primitive a drag needs — dragging a bend only mutates
# `gpE.gpRouting`, and without this call the edge view keeps its old stroke until the release
# triggers a full sync (which is exactly the "the line catches up when I let go" bug).
# 就地刷新**一条**边视图：从活模型重算几何并同步写入 GPU 墨线。拖拽需要的正是这个原语 ——
# 拖动折点只改 `gpE.gpRouting`，缺此调用时边视图一直保留旧笔迹，直到松手触发全量同步
#（正是「松手后线才跟过来」的 bug）。
func gpRedrawEdge(gpEdgeId: String) -> bool:
	if gpEdgeId == "":
		return false
	var gpV: GPEdgeView = _gpEdgeViews.get(gpEdgeId, null) as GPEdgeView
	if gpV == null:
		return false
	gpV.gpApplyGeometry()
	gpV.queue_redraw()
	return true


func gpRedrawEdgesForNodes(gpNodeIds: Array[String]) -> Array[String]:
	var gpOut: Array[String] = []
	if gpNodeIds.is_empty() or _gpEdgeViews.is_empty():
		return gpOut
	var gpTouched: Dictionary = {}
	for gpId in gpNodeIds:
		gpTouched[gpId] = true
	for gpE in gpGraph.gpEdges:
		if gpE == null:
			continue
		var gpFrom: String = str((gpE.gpFromRef if gpE.gpFromRef != null else {}).get("node_id", ""))
		var gpTo: String = str((gpE.gpToRef if gpE.gpToRef != null else {}).get("node_id", ""))
		if gpTouched.has(gpFrom) or gpTouched.has(gpTo):
			var gpV: GPEdgeView = _gpEdgeViews.get(gpE.gpInstanceId, null) as GPEdgeView
			if gpV != null:
 # Synchronous: push the live polyline into the GPU ink line now, so the
 # endpoint follows the node this very frame with no redraw-timing dependency.
 # 同步半边：立刻把实时折线写入 GPU 墨线，使端点当帧即跟随图元，不依赖重绘时序。
				gpV.gpApplyGeometry()
 # Deferred: also request _draw() for the CPU (selected-edge) path.
 # 延迟半边：同时请求 _draw()，覆盖 CPU（选中边）路径。
				gpV.queue_redraw()
				gpOut.append(gpE.gpInstanceId)
	return gpOut

# 重新注入渲染样式快照（语言 / 字号变化时由画布调用）。
# 把新快照写入所有已有视图并显式请求重绘，使切换语言后旧视图不残留旧字号 / 文字。
# Re-push a fresh render-style snapshot (called by the canvas on locale / font change):
# write it into every existing view and request a repaint so stale views never linger.
func gpApplyStyle(gpNewStyle: GPRenderStyle) -> void:
	gpStyle = gpNewStyle
	for gpId in _gpSymbolViews.keys():
		var gpV: GPSymbolView = _gpSymbolViews[gpId] as GPSymbolView
		if gpV == null:
			continue
		gpV.gpStyle = gpStyle
		gpV.gpSetMotionEnabled(gpStyle == null or gpStyle.gpMotionEnabled)
		gpV.gpRepaint()
	for gpId in _gpEdgeViews.keys():
		var gpV: GPEdgeView = _gpEdgeViews[gpId] as GPEdgeView
		if gpV == null:
			continue
		gpV.gpStyle = gpStyle
		gpV.queue_redraw()

# Remove all view nodes and clear caches. Call before teardown or graph reload.
# 移除所有视图节点并清空缓存。销毁前或重新载入图前调用。
func gpClear() -> void:
	for gpV in _gpSymbolViews.values():
		(gpV as Node2D).queue_free()
	for gpV in _gpEdgeViews.values():
		(gpV as Node2D).queue_free()
	_gpSymbolViews.clear()
	_gpEdgeViews.clear()
