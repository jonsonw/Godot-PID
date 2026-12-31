# ============================================================================
# GPCanvasContextMenu — 右键上下文菜单
# Right-click context menu .
#
# 持有右键菜单的「行为」：命中判定、菜单构建、动作分发；菜单的状态（当前命中节点 id、
# 命中顶点下标）也随行为一起内聚到本类，画布仅保留一份委托引用 _gpCtx。
# Holds the context-menu BEHAVIOR: hit-test, menu build, action dispatch. The menu STATE
# (current hit node id, hit vertex index) co-locates with the behavior here; the canvas keeps
# only a delegate reference `_gpCtx`.
#
# 通过 gpCv（GPCanvas2D 实例）读写画布实时状态与瞬态拖拽字段，画布侧保留薄转发，所有外部
# 调用点（main_window.gd / center_area.gd）保持不变。
# Reads/writes live canvas state and transient fields via gpCv; the canvas keeps thin
# call-throughs so all external call sites (main_window.gd / center_area.gd) stay unchanged.
# ============================================================================

class_name GPCanvasContextMenu
extends RefCounted

const GPMode = GPCanvasInteractState.GPMode

# Context-menu action ids. Ids (not positions) keep the handlers correct when optional
# items are inserted, because PopupMenu ids do not shift the way indices do.
# 右键菜单动作 id。用 id（而非位置）可在插入可选项后仍保持处理正确，
# 因为 PopupMenu 的 id 不会像下标那样位移。
const GP_CTX_EDIT: int = 0
const GP_CTX_DUPLICATE: int = 1
const GP_CTX_DELETE: int = 2
const GP_CTX_SELECT_ALL: int = 3
const GP_CTX_DESELECT: int = 4
const GP_CTX_CONNECT: int = 5
const GP_CTX_MAKE_SYMBOL: int = 6
# Vertex-only actions on the selected annotation polyline (only offered when the cursor sits on
# a vertex / handle grip of a single selected polyline). Pulled out of the running 0..7 range so
# they cannot collide with the shape/node actions above.
# 仅针对折线顶点的操作（仅当光标位于「单选折线」的顶点 / 手柄抓取点上时提供）。取值避开 0..7，
# 避免与上面的图形/图元动作冲突。
const GP_CTX_SMOOTH_VERTEX: int = 12
const GP_CTX_DELETE_VERTEX: int = 13
const GP_CTX_CORNER_VERTEX: int = 14

# Edge-targeted actions (shown when a single edge is hit or selected).
# 边级操作（单击命中或选中单条边时显示）。
const GP_CTX_DELETE_EDGE: int = 20
const GP_CTX_SET_PROCESS: int = 21
const GP_CTX_SET_UTILITY: int = 22
const GP_CTX_SET_SIGNAL: int = 23
const GP_CTX_RESNAP_ENDS: int = 24
const GP_CTX_CLEAR_VERTICES: int = 25
# Sheet-wide action (shown whenever the graph has edges).
# 全图纸操作（图内含边时显示）。
const GP_CTX_RENUMBER: int = 26
const GP_CTX_AUTO_CONNECT: int = 27
# P2 attach / detach (规划 §15.3). Space 28/29 was still free between the sheet-wide block and the
# bump-anchor block, so the fixed ids stay contiguous and nothing has to be renumbered.
# P2 挂载 / 卸载（规划 §15.3）。28/29 是「全图纸块」与「鼓包锚点块」之间仍空着的号段，
# 故固定 id 保持连续、无需重新编号。
const GP_CTX_ATTACH: int = 28
const GP_CTX_DETACH: int = 29
# ADR-43 / S3 cross-sheet actions on an OFF-PAGE CONNECTOR (parked far above every other
# block so nothing has to be renumbered).
# ADR-43 / S3 对**跨图纸连接符**的动作（号段远高于其它块，无需重排任何既有 id）。
const GP_CTX_CROSS_CONNECT: int = 30
const GP_CTX_JUMP_PEER: int = 31
const GP_CTX_SYNC_PEER: int = 32
# ADR-46 D1 (2026-11-05): "跨图连线…" on a DEVICE / INSTRUMENT / INLINE node — the gesture
# starts from the node's NOZZLE or def port instead of an existing connector. Same dialog,
# same command: one more door into the same question "where does this line continue?".
# ADR-46 D1（2026-11-05）：**设备 / 仪表 / 内联件**节点上的「跨图连线…」—— 手势从节点的
# **管口或定义端口**起手，而非既有连接符。同一个对话框、同一条命令 ——
# 「这条线在哪里续接」多开一扇门。
const GP_CTX_CROSS_CONNECT_DEV: int = 39
# One action id per candidate part type in the dynamic "添加附件 ▶" submenu, parked far above every fixed block so a growing list never collides.
# 「添加附件 ▶」动态子菜单每种候选部件各占一个 id，取值远高于其它号段，列表再长也不会撞号。
const GP_CTX_ATTACH_BASE: int = 100
# Bump-anchor action (shown when right-click lands on an existing orange bump anchor).
# 鼓包锚点操作（右键命中既有橙色锚点时显示）。
const GP_CTX_DELETE_BUMP: int = 30
# Add-anchor action: right-click on an EMPTY segment offers menu-based corner creation instead of a
# silent insert. / 增加锚点：右键落在空白线段时经菜单创建橙色角点，而非静默直接插入。
const GP_CTX_ADD_ANCHOR: int = 31
# Drop-a-symbol-on-a-line actions: let the pipe go around the new symbol, or split into two that
# feed through it. Id space kept clear of the edge block above.
# 图元落到连线上的两个动作：让管线绕开新图元 / 拆成两根穿过它。id 空间与上方边级块错开。
const GP_CTX_END_NOTE: int = 36
# While drawing a pipe/signal line, right-click means "finish this line": its own two-item menu replaces the sheet-wide one (irrelevant mid-draw).
# 正在画管道 / 信号线时右键＝「结束这条线」：改用自己的两项菜单（全图纸菜单画线中途无事可做）。
const GP_CTX_PENDING_END_NOTE: int = 37
const GP_CTX_PENDING_CANCEL: int = 38
const GP_CTX_ROTATE: int = 34
const GP_CTX_MIRROR: int = 35
# Align / distribute (A7). IDs 40..47 map to GPAlignOps.Mode in order, so the dispatch is one
# arithmetic line instead of eight branches.
# 对齐 / 分布（A7）。id 40..47 按顺序对应 GPAlignOps.Mode，故分发是一行算术而非八个分支。
const GP_CTX_ALIGN_BASE: int = 40
const GP_CTX_TRACE_STREAM: int = 50  # W19 gamification C: above align (40..47), below attach (100+). / 流程追踪：高于对齐号段，远低于动态附件号段。

const GP_CTX_DROP_REROUTE: int = 32
const GP_CTX_DROP_SPLIT: int = 33
# Stage 3 grid-table structure ops, ONLY when the right-click landed on a CELL (they act on the clicked row/col). Ids 34..37, clear of every block above.
# 阶段 3 grid 表格结构操作，仅当右键落在**格子**上（作用于被点行/列）。id 34..37，与上方号段错开。
const GP_CTX_TABLE_INS_ROW: int = 34
const GP_CTX_TABLE_DEL_ROW: int = 35
const GP_CTX_TABLE_INS_COL: int = 36
const GP_CTX_TABLE_DEL_COL: int = 37

# Canvas this menu acts on (state owner).
# 本菜单作用的画布（状态持有者）。
var gpCv: GPCanvas2D

# Node id the right-click menu was opened on ("" when the click missed everything).
# 右键菜单打开时所处的节点 id（未命中任何节点时为空）。
var _gpCtxHit: String = ""

# Edge id the right-click menu was opened on ("" when no edge was hit / selected).
# 右键菜单打开时所处的边 id（未命中或选中任何边时为空）。
var _gpCtxEdge: String = ""

# Vertex index the right-click menu was opened on, for a single selected annotation polyline
# (only meaningful when the cursor hit one of its vertex / handle grips). -1 = none.
# 右键菜单打开时所处的「单选注释折线」顶点下标（仅当光标命中其顶点 / 手柄抓取点时才有意义）。-1 = 无。
var _gpCtxVertex: int = -1

# Bump anchor the right-click menu was opened on ("" / -1 when not on a bump). Cleared at the top of
# gpOnRightDown() so a non-bump right-click never leaves a stale target. / 右键菜单打开时所处的鼓包锚点
#（非锚点时为空 / -1）。在 gpOnRightDown() 顶部清零，非锚点右键绝不残留旧目标。
var _gpCtxBumpEid: String = ""
var _gpCtxBumpAi: int = -1
# Segment world position where right-click landed (so "增加锚点" can create the orange corner there).
# World position of the right click while a line is half-drawn: the point the pending line would
# END at if the user confirms an open-end note.
# 半成品连线状态下右键落点的世界坐标：若用户确认开口端注记，待完成连线将在此处**结束**。
var _gpCtxPendingWorld: Vector2 = Vector2.INF

# Cleared at the top of gpOnRightDown() so a non-segment right-click never leaves a stale target.
# 右键落点的线段世界坐标（供「增加锚点」在该处生成橙色角点）。在 gpOnRightDown() 顶部清零，
# 非线段右键绝不残留旧目标。
var _gpCtxBumpWorld: Vector2 = Vector2.ZERO

# Symbol + edge of a pending "dropped onto a line" choice. Set while the popup is open so the
# handler knows what to act on; cleared once the choice is dispatched.
# 待处理的「落到连线上」选择所属的图元与边。弹窗期间记录供处理器定位；分派后即清空。
var _gpDropSymNid: String = ""
var _gpDropEdgeId: String = ""

# P2 attach submenu state. The host the submenu was built for, plus one entry per candidate part
# type (symbol id + its free anchor names, computed when the menu opened).
# P2 附件子菜单状态。子菜单所针对的宿主，以及每种候选部件一项（图元 id + 菜单打开时算出的空闲锚点名）。
# The free-anchor list is snapshotted with the menu deliberately: the graph cannot change while a
# modal popup is open, and snapshotting is what lets the disabled state and the eventual action
# agree on the SAME anchor set.
# 空闲锚点表是**随菜单一起**快照的：模态弹窗打开期间图不会变，而快照正是「置灰状态」与
# 「最终动作」在**同一套**锚点上达成一致的原因。
var _gpAttachHost: String = ""
var _gpAttachChoices: Array[Dictionary] = []
# The right-click POSITION, snapshotted with the menu. The attach choice uses it to pick the
# free anchor NEAREST to where the user pointed, so "right-click the top of the vessel" adds
# the nozzle at the top facing up instead of at the first declared anchor.
# 右键**位置**，随菜单一起快照。附件选择用它挑距用户指向**最近**的空闲锚点，使「右键点容器
# 上部」添加的管嘴落在上部朝上，而不是落在声明顺序的第一个锚点上。
var _gpAttachWorld: Vector2 = Vector2.ZERO

# Stage 3: the grid-table CELL the right-click landed on ("" / -1 / -1 when not on a cell).
# Cleared at the top of gpOnRightDown() so a non-cell right-click never leaves a stale target.
# The menu items and the dispatch BOTH read this — one snapshot, like the attach choices.
# 阶段 3：右键所落的 grid 表格**格子**（非格子时为 "" / -1 / -1）。在 gpOnRightDown() 顶部
# 清零，非格子右键绝不残留旧目标。菜单项与分派**都**读它 —— 与附件选择一样，一份快照。
var _gpCtxCellKey: String = ""
var _gpCtxCellRow: int = -1
var _gpCtxCellCol: int = -1


func _init(gpCanvas: GPCanvas2D) -> void:
	gpCv = gpCanvas


# ============================ 右键菜单 ============================
# Right click: make the click target the selection, then open the menu.
# 右键：让被点击的对象成为选择，随后打开菜单。
# Selecting first is what makes "delete" unambiguous — the user sees exactly what the menu
# is about to act on.
# 先选中是让「删除」无歧义的原因 —— 用户能明确看到菜单将要作用于什么。
func gpOnRightDown(gpScreen: Vector2) -> void:
	var gpWorld: Vector2 = gpCv.gpWorldFromScreen(gpScreen)
	_gpAttachWorld = gpWorld
	_gpCtxVertex = -1
	_gpCtxEdge = ""
	_gpCtxCellKey = ""
	_gpCtxCellRow = -1
	_gpCtxCellCol = -1
	_gpCtxBumpEid = ""
	_gpCtxBumpAi = -1
	_gpCtxBumpWorld = Vector2.ZERO
	_gpCtxPendingWorld = gpWorld
	# A HALF-DRAWN LINE OWNS THE RIGHT CLICK. Letting the sheet-wide menu open here was the bug:
	# it had no "finish as open end" entry, closing it (ESC) cancelled the draft, and the line
	# looked like it had vanished into nothing.
	# **半成品连线优先占用右键。** 让全图纸菜单在此打开正是那个 bug：它没有「作为开口端结束」的项，
	# 而关掉菜单（ESC）会取消草稿，于是这条线看起来凭空消失了。
	if _gpPendingLine() != null:
		_gpCtxHit = ""
		gpShowPendingMenu()
		return
	var gpHit: String = gpCv.gpHitTest(gpWorld)
	if gpHit != "":
		if not gpCv.gpSelection.has(gpHit):
			gpCv.gpSetSelection([gpHit])
		_gpCtxHit = gpHit
		# Stage 3: resolve the grid CELL under the click so the menu can offer row/col ops
		# on the exact row/column the user pointed at. A non-table hit leaves the cell state
		# cleared (set above).
		# 阶段 3：解析点击处的 grid **格子**，使菜单能对用户所指的行/列提供结构操作。
		# 非表格命中保持格子状态为空（上方已清零）。
		var gpCell: Dictionary = _gpResolveCell(gpWorld, gpHit)
		if str(gpCell["key"]) != "":
			_gpCtxCellKey = str(gpCell["key"])
			_gpCtxCellRow = int(gpCell["row"])
			_gpCtxCellCol = int(gpCell["col"])
		gpShowContextMenu(gpHit)
		return
	# No symbol hit: try an annotation shape instead.
	# 未命中图元：改试注释图形。
	var gpSh: int = gpCv.gpHitShape(gpWorld)
	if gpSh >= 0:
		if not gpCv.gpShapeSel.has(gpSh):
			gpCv.gpShapeSel = [gpSh]
			gpCv.gpSetSelection([])
 # Remember which vertex of a single selected polyline was right-clicked so the menu can offer
 # vertex-only actions (smooth / corner / delete this vertex). Right-click on the empty inside
 # of the polyline leaves _gpCtxVertex = -1 (the shape-level menu shows instead).
 # 记住「单选折线」被右键点击的是哪个顶点，使菜单能提供仅针对顶点的操作（平滑 / 拐角 / 删除此顶点）。
 # 右键点在折线内部空白处时 _gpCtxVertex 保持 -1（显示图形级菜单）。
		var gpVGrip: Dictionary = gpCv.gpAnno.gpHitPolylineVertexGrip(gpWorld)
		if not gpVGrip.is_empty():
			_gpCtxVertex = int(gpVGrip["gi"])
		_gpCtxHit = ""
		gpShowContextMenu("")
		return
	# Edge hit: RIGHT-CLICK on any segment creates an ORANGE bump anchor there (scheme b). The edge
	# context menu is intentionally suppressed on the edge body — it remains reachable by right-clicking
	# empty space with the edge already selected. / 命中边：在任意线段右键「生成橙色锚点」（方案 b）。
	# 右键菜单在边线上被有意抑制 —— 仍可在「先选中边、再右键空白处」时呼出。
	var gpEid: String = gpCv.gpHitEdge(gpWorld)
	if gpEid != "":
		if not gpCv.gpEdgeSel.has(gpEid):
			gpCv.gpSetEdgeSelection([gpEid])
 # Right-click on an EXISTING orange bump anchor -> open a delete-anchor menu (do NOT create a
 # new one). / 右键命中既有橙色锚点 -> 弹出「删除锚点」菜单（不新建）。
		var gpExisting: Dictionary = gpCv.gpEdgeGrips.gpHitBump(gpWorld, gpEid)
		if not gpExisting.is_empty():
			_gpCtxBumpEid = gpEid
			_gpCtxBumpAi = int(gpExisting["anchor"])
			gpShowContextMenu("")
			return
 # Empty segment -> open a menu with "增加锚点" (the orange corner is created only when that
 # item is chosen, so adding an anchor goes through an explicit action instead of a silent
 # insert). Remember the edge id and the click world position for the menu handler.
 # 空白线段 -> 弹出含「增加锚点」的菜单（橙色角点仅在选中该项时创建，使加锚点成为显式动作
 # 而非静默插入）。记下边 id 与落点，供菜单处理器调用 gpStartBump()。
		_gpCtxEdge = gpEid
		_gpCtxBumpWorld = gpWorld
		_gpCtxHit = ""
		gpShowContextMenu("")
		return
	# Empty area: open the menu against the current selection (no new hit target).
	# 空白处：基于当前选择打开菜单（无新命中目标）。
	_gpCtxHit = ""
	gpShowContextMenu(_gpCtxHit)


# Build and pop up the context menu at the cursor.
# 在光标处构建并弹出上下文菜单。
func gpShowContextMenu(gpNodeHit: String) -> void:
	_gpCtxHit = gpNodeHit
	var gpMenu: PopupMenu = PopupMenu.new()
	_gpBuildMenuItems(gpMenu, gpNodeHit)
	_gpApplyMenuStates(gpMenu, gpNodeHit)
	gpMenu.id_pressed.connect(gpOnContext)
	gpCv.add_child(gpMenu)
	# Godot 4's PopupMenu/Popup exposes NO popup_at_cursor; the only positioning entry is popup, and
	# when popups are NOT embedded (embed_subwindows=false, the default) its .position is interpreted in
	# GLOBAL SCREEN coordinates. Positioning is centralized in GPPopupHelper.gpPopupAtMouse (single source
	# sites). Menu top-left anchors at the pointer and opens down-right (the convention). (2,2) nudges
	# the cursor off.
	# Godot 4 的 PopupMenu/Popup 没有 popup_at_cursor，仅 popup 可定位；「非嵌入」（默认值）时其
	# .position 取「全局屏幕」坐标。菜单定位统一交由 GPPopupHelper.gpPopupAtMouse()（窗口屏幕坐标公式的
	# 单一事实来源）。菜单左上角锚定在指针、向右下展开（符合惯例）。(2,2) 微调让光标落在菜单角外侧。
	GPPopupHelper.gpPopupAtMouse(gpMenu, gpCv)
	# Free the menu after it closes; a leaked PopupMenu keeps its parent alive.
	# 关闭后释放菜单；泄漏的 PopupMenu 会让其父节点无法释放。
	gpMenu.popup_hide.connect(gpMenu.queue_free)


# Append every applicable item, in a FIXED order: target-specific items first, then the
# sheet-wide tail. Which of them end up DISABLED is decided afterwards by _gpApplyMenuStates().
# 按**固定顺序**追加所有适用条目：先目标专属项，再全图纸尾部项。
# 其中哪些最终被**禁用**，由随后的 _gpApplyMenuStates() 决定。
func _gpBuildMenuItems(gpMenu: PopupMenu, gpNodeHit: String) -> void:
	# Promote selected annotation shapes into a real symbol (only meaningful when shapes are picked).
	# 把选中的注释图形提升为真正图元（仅当选中图形时才有意义）。
	if not gpCv.gpShapeSel.is_empty():
		gpMenu.add_item(I18n.gpTr("canvas.ctx_make_symbol"), GP_CTX_MAKE_SYMBOL)
	# Vertex-only actions on the right-clicked vertex of a single selected polyline (Bézier handles).
	# 对「单选折线」被右键顶点的顶点级操作（贝塞尔手柄）。镜像符号编辑器：平滑 = 拉手柄、拐角 = 收手柄。
	if _gpCtxVertex >= 0:
		var gpSelShape: GPShape = gpCv.gpAnno.gpSingleSelectedShape()
		if gpSelShape != null and gpCv.gpAnno.gpVertexHasHandles(gpSelShape, _gpCtxVertex):
			gpMenu.add_item(I18n.gpTr("canvas.ctx_corner_vertex"), GP_CTX_CORNER_VERTEX)
		else:
			gpMenu.add_item(I18n.gpTr("canvas.ctx_smooth_vertex"), GP_CTX_SMOOTH_VERTEX)
		gpMenu.add_item(I18n.gpTr("canvas.ctx_delete_vertex"), GP_CTX_DELETE_VERTEX)
	# Node-targeted actions need a node hit or an existing node selection.
	# 针对图元的动作需要命中图元或已有图元选择。
	var gpNodeCtx: bool = (gpNodeHit != "" or not gpCv.gpSelection.is_empty())
	if gpNodeCtx:
		gpMenu.add_item(I18n.gpTr("canvas.ctx_edit_symbol"), GP_CTX_EDIT)
		gpMenu.add_item(I18n.gpTr("canvas.ctx_duplicate"), GP_CTX_DUPLICATE)
		# Orientation (A4): rotation and mirror are per-instance facts, so they sit with the
		# other node-targeted actions rather than in a sheet-wide submenu.
		# 朝向（A4）：旋转与镜像是**实例**事实，故与其它面向节点的动作同处，而不进全图纸子菜单。
		gpMenu.add_item(I18n.gpTr("canvas.ctx_rotate_cw"), GP_CTX_ROTATE)
		gpMenu.add_item(I18n.gpTr("canvas.ctx_mirror"), GP_CTX_MIRROR)
		# Align / distribute need TWO objects, so they are only offered when they can act.
		# 对齐 / 分布需要**两个**对象，故仅在真能生效时提供。
		if gpCv.gpSelection.size() >= GPAlignOps.gpNeedsTwo():
			for gpMode in _gpAlignModes():
				gpMenu.add_item(I18n.gpTr(_gpAlignKey(gpMode)), GP_CTX_ALIGN_BASE + gpMode)
		# Attach / detach sit with the node-targeted items because both act on the node selection.
		# 挂载 / 卸载与「作用于节点选择」的条目同处，因为两者都作用于节点选择。
		_gpBuildAttachSubmenu(gpMenu, gpNodeHit)
		if _gpDetachTargetCount(gpNodeHit) > 0:
			gpMenu.add_item(I18n.gpTr("canvas.ctx_detach"), GP_CTX_DETACH)
		# Stage 3: grid-table structure ops, offered ONLY when the right-click landed on a
		# CELL (the clicked row/col is the operation's anchor — a cell-less table menu would
		# have to guess which row the user means).
		# 阶段 3：grid 表格结构操作，**仅当**右键落在格子上时提供（被点行/列就是操作的锚 ——
		# 没有格子信息的表格菜单只能猜用户指的是哪一行）。
		if _gpCtxCellKey != "":
			gpMenu.add_item(I18n.gpTr("canvas.ctx_table_ins_row"), GP_CTX_TABLE_INS_ROW)
			gpMenu.add_item(I18n.gpTr("canvas.ctx_table_del_row"), GP_CTX_TABLE_DEL_ROW)
			gpMenu.add_item(I18n.gpTr("canvas.ctx_table_ins_col"), GP_CTX_TABLE_INS_COL)
			gpMenu.add_item(I18n.gpTr("canvas.ctx_table_del_col"), GP_CTX_TABLE_DEL_COL)
		# ADR-43 / S3: cross-sheet actions exist ONLY on an off-page connector, and the two
		# states are mutually exclusive: an unlinked connector can CREATE a connection; a
		# linked one can JUMP to / SYNC with its peer.
		# ADR-43 / S3：跨图纸动作**只**存在于跨图纸连接符上，且两态互斥：
		# 未连接的连接符可以创建连接；已连接的可以跳转对端 / 同步对端。
		if gpNodeHit != "" and _gpIsOffpageConnector(gpNodeHit):
			if _gpConnectorLinked(gpNodeHit):
				gpMenu.add_item(I18n.gpTr("offpage.ctx_jump"), GP_CTX_JUMP_PEER)
				gpMenu.add_item(I18n.gpTr("offpage.ctx_sync"), GP_CTX_SYNC_PEER)
			else:
				gpMenu.add_item(I18n.gpTr("offpage.ctx_connect"), GP_CTX_CROSS_CONNECT)
		# ADR-46 D1: a NON-connector node with a usable landing (mounted nozzles first, else
		# def ports) offers "跨图连线…" — the connector's own entry above owns ITS state.
		# ADR-46 D1：有可用落点（挂载管口优先，无管口回落定义端口）的**非连接符**节点提供
		#「跨图连线…」—— 上方连接符自己的条目管它自己的状态。
		if gpNodeHit != "" and not _gpIsOffpageConnector(gpNodeHit) \
				and not _gpCrossFromRefFor(gpNodeHit).is_empty():
			gpMenu.add_item(I18n.gpTr("offpage.ctx_connect_dev"), GP_CTX_CROSS_CONNECT_DEV)
	# Delete applies to either shapes or nodes.
	# 删除可同时作用于图形或图元。
	var gpCanDelete: bool = gpNodeCtx or (not gpCv.gpShapeSel.is_empty())
	if gpCanDelete:
		gpMenu.add_item(I18n.gpTr("canvas.ctx_delete"), GP_CTX_DELETE)
	# Bump-anchor target: offer delete. Shown INSTEAD of the full edge menu (suppressed below) so the
	# user is not offered both "delete anchor" and "delete connection" at once.
	# 鼓包锚点目标：提供删除。与整条边菜单互斥（下方已压制），避免同时出现「删锚点」与「删连线」。
	if _gpCtxBumpAi >= 0:
		gpMenu.add_item(I18n.gpTr("canvas.ctx_delete_bump"), GP_CTX_DELETE_BUMP)
	# Right-click landed ON an edge that carries an OPEN END → offer the note there. This is the
	# post-commit path: the line already exists (a pipe may be committed with one dangling end), and
	# without this item the only way to annotate it would be a menu the user never finds.
	# 右键落在**带开口端的边**上 → 就地提供注记。这是**提交之后**的路径：线已存在
	#（管道允许提交时就有一端悬空），没有这一项的话，用户永远找不到给端头写字的入口。
	var gpEdgeCtxForNote: GPPIDEdge = gpCv.gpGraph.gpGetEdge(_gpCtxEdge) if gpCv.gpGraph != null else null
	if gpEdgeCtxForNote != null \
			and (gpEdgeCtxForNote.gpIsDangling(true) or gpEdgeCtxForNote.gpIsDangling(false)):
		gpMenu.add_item(I18n.gpTr("open_end.menu"), GP_CTX_END_NOTE)
	# Add-anchor target: right-click landed on an EMPTY segment (not on an existing anchor). Offer
	# "增加锚点" so creating the orange corner goes through the menu. Shown ABOVE the edge-level items.
	# 增加锚点目标：右键落在空白线段（非既有锚点）。提供「增加锚点」使橙色角点经菜单创建，位于边级项上方。
	if _gpCtxBumpWorld != Vector2.ZERO:
		gpMenu.add_item(I18n.gpTr("canvas.ctx_add_anchor"), GP_CTX_ADD_ANCHOR)
	# Edge-targeted actions: a single edge hit or already selected.
	# 边级操作：单击命中或已选中的单条边。
	var gpEdgeCtx: bool = (_gpCtxEdge != "" or gpCv.gpEdgeSel.size() == 1) and _gpCtxBumpAi < 0
	if gpEdgeCtx:
		var gpEid: String = _gpCtxEdge if _gpCtxEdge != "" else gpCv.gpEdgeSel[0]
		_gpCtxEdge = gpEid
		gpMenu.add_item(I18n.gpTr("canvas.ctx_delete_edge"), GP_CTX_DELETE_EDGE)
		gpMenu.add_item(I18n.gpTr("canvas.ctx_set_process"), GP_CTX_SET_PROCESS)
		gpMenu.add_item(I18n.gpTr("canvas.ctx_set_utility"), GP_CTX_SET_UTILITY)
		gpMenu.add_item(I18n.gpTr("canvas.ctx_set_signal"), GP_CTX_SET_SIGNAL)
		gpMenu.add_item(I18n.gpTr("canvas.ctx_resnap_ends"), GP_CTX_RESNAP_ENDS)
		gpMenu.add_item(I18n.gpTr("canvas.ctx_clear_vertices"), GP_CTX_CLEAR_VERTICES)
		# Stream trace: the label flips between trace/clear via the SAME predicate the toggle uses.
		# 流程追踪：标签经与开关**同一**谓词在「追踪/清除」间翻转。
		if gpCv.gpBinder != null and gpCv.gpBinder.gpTraceLayer != null:
			gpMenu.add_item(I18n.gpTr(gpCv.gpBinder.gpTraceLayer.gpItemKey(gpEid)), GP_CTX_TRACE_STREAM)
		# Open-end note (B08): offered only when THIS edge actually has a free end — a note on a
		# fully connected pipe would describe nothing.
		# 开口端注记（B08）：仅当该边确实有自由端时提供 —— 两端都接上的管线没有可说明的对象。
		var gpEdgeForNote: GPPIDEdge = gpCv.gpGraph.gpGetEdge(gpEid) if gpCv.gpGraph != null else null
		if gpEdgeForNote != null and (gpEdgeForNote.gpIsDangling(true) or gpEdgeForNote.gpIsDangling(false)):
			gpMenu.add_item(I18n.gpTr("open_end.menu"), GP_CTX_END_NOTE)
		gpMenu.add_separator()
	gpMenu.add_item(I18n.gpTr("canvas.ctx_select_all"), GP_CTX_SELECT_ALL)
	gpMenu.add_item(I18n.gpTr("canvas.ctx_deselect"), GP_CTX_DESELECT)
	gpMenu.add_separator()
	gpMenu.add_check_item(I18n.gpTr("canvas.ctx_connect_mode"), GP_CTX_CONNECT)
	# Sheet-wide renumber (useful from anywhere there are edges).
	# 全图纸重新编号（只要有边即可，随处可用）。
	if gpCv.gpGraph != null and not gpCv.gpGraph.gpEdges.is_empty():
		gpMenu.add_item(I18n.gpTr("canvas.ctx_renumber"), GP_CTX_RENUMBER)
	# Auto-connect the two PICKED endpoints with an obstacle-avoiding orthogonal route.
	# 用绕开障碍的正交路径，自动连接「两个已拾取的端点」。
	if gpCv.gpPortPick.size() >= 2:
		gpMenu.add_item(I18n.gpTr("canvas.ctx_auto_connect"), GP_CTX_AUTO_CONNECT)


# The pipe/signal tool whose line is waiting for its second end, or null.
# 正在等待第二端的管道 / 信号线工具，否则 null。
# DUCK-TYPED on purpose: naming GPPipeTool here would create the cycle
# canvas_2d → canvas_context_menu → pipe_tool → canvas_2d, which GDScript cannot resolve.
# 刻意**鸭子类型**：在此写出 GPPipeTool 会形成 canvas_2d → canvas_context_menu → pipe_tool → canvas_2d
# 的循环依赖，GDScript 无法解析。
func _gpPendingLine() -> Object:
	var gpTool: Object = gpCv.gpActiveTool()
	if gpTool == null or not gpTool.has_method("gpIsPending"):
		return null
	return gpTool if bool(gpTool.gpIsPending()) else null


# Whether the hit node is an OFF-PAGE CONNECTOR: one of the two builtin ids, or any node
# whose props already carry a link id (a user-pack connector proves itself that way).
# ADR-46 D1: the fromRef a device/instrument/inline right-click starts from. Mounted
# nozzles FIRST (the SAME landing enumeration the dialog uses — the cross line must land on
# real piping geometry, never straight on the body), then the node's own def ports. A
# right-click ON a nozzle part locks THAT nozzle. {} = no usable landing (no menu entry).
# ADR-46 D1：设备 / 仪表 / 内联件右键的源端引用。挂载管口**优先**（与对话框**同一套**
# 落点枚举 —— 跨图纸连线必须落在真实管线几何上，绝不直连本体），然后回落节点自身定义
# 端口。右键恰落在管口部件上时**锁定**该管口。{} = 无可用落点（不出菜单条目）。
func _gpCrossFromRefFor(gpNodeId: String) -> Dictionary:
	if gpCv.gpGraph == null:
		return {}
	var gpNode: GPPIDNode = gpCv.gpGraph.gpGetNode(gpNodeId)
	if gpNode == null:
		return {}
	# The node itself IS a mounted part (a nozzle right-clicked directly): lock it.
	# 节点自身就是挂载部件（直接右键了管口）：锁定它。
	if gpNode.gpIsMounted():
		var gpOwn: String = _gpFirstPortName(gpNode.gpSymbolId)
		return {"node_id": gpNodeId, "port_id": gpOwn} if gpOwn != "" else {}
	# Mounted nozzles first (the dialog's own enumeration), then def ports.
	# 先挂载管口（与对话框同一枚举），再回落定义端口。
	var gpNozzles: Array[Dictionary] = GPOffPageIndex.gpNozzleLandingRefs(gpCv.gpGraph,
		gpNodeId, gpCv.gpDefLookupCallable())
	if not gpNozzles.is_empty():
		var gpR: Dictionary = gpNozzles[0]
		return {"node_id": str(gpR.get("node_id", "")), "port_id": str(gpR.get("port_id", ""))}
	var gpPort: String = _gpFirstPortName(gpNode.gpSymbolId)
	if gpPort == "":
		return {}
	return {"node_id": gpNodeId, "port_id": gpPort}


# ADR-46 D1: the link KIND follows the FROM port's own purpose — a SIGNAL/ACTUATOR terminal
# makes a SIGNAL link (the same rule the command layer applies to connectors), everything
# else is PROCESS. A kind guess that ignores the port would only earn a DRC kind_mismatch.
# ADR-46 D1：link 类别跟随**起点端口自身的用途** —— SIGNAL/ACTUATOR 端子产出 SIGNAL 连接
#（与命令层对连接符用的同一规则），其余为 PROCESS。无视端口的类别猜测只会换来
# DRC 的 kind_mismatch。
func _gpKindForFromRef(gpRef: Dictionary) -> String:
	if gpCv.gpGraph == null:
		return GPPIDEdge.GP_PROCESS
	var gpN: GPPIDNode = gpCv.gpGraph.gpGetNode(str(gpRef.get("node_id", "")))
	if gpN == null:
		return GPPIDEdge.GP_PROCESS
	var gpDef: GPSymbolDef = gpCv.gpDefLookupCallable().call(gpN.gpSymbolId) as GPSymbolDef
	if gpDef == null:
		return GPPIDEdge.GP_PROCESS
	for gpP in gpDef.gpPorts:
		if gpP != null and gpP.gpName == str(gpRef.get("port_id", "")) \
				and (gpP.gpType == GPPort.GP_SIGNAL or gpP.gpType == GPPort.GP_ACTUATOR):
			return GPPIDEdge.GP_SIGNAL
	return GPPIDEdge.GP_PROCESS


# The FIRST declared port name of a symbol def ("" when the def is missing or portless).
# 某图元定义的**第一个**声明端口名（定义缺失或无端口时为 ""）。
func _gpFirstPortName(gpSymbolId: String) -> String:
	var gpDef: GPSymbolDef = gpCv.gpDefLookupCallable().call(gpSymbolId) as GPSymbolDef
	if gpDef == null:
		return ""
	for gpP in gpDef.gpPorts:
		if gpP != null:
			return gpP.gpName
	return ""


# 命中节点是否为跨图纸**连接符**：两个内置 id 之一，或 props 已带 link id 的节点
#（用户包连接符以此自证身份）。
func _gpIsOffpageConnector(gpNodeId: String) -> bool:
	if gpCv.gpGraph == null:
		return false
	var gpN: GPPIDNode = gpCv.gpGraph.gpGetNode(gpNodeId)
	if gpN == null:
		return false
	if gpN.gpSymbolId == GPSymbolPackOffpage.GP_ID_PIPE \
			or gpN.gpSymbolId == GPSymbolPackOffpage.GP_ID_SIGNAL:
		return true
	return (gpN.gpProps as Dictionary).has(GPOffPageLink.GP_KEY_LINK_ID)


# Whether the hit connector already carries a LIVE link (props stamp). A stamp without a
# link row is a DRC matter (S4), not a menu matter.
# 命中连接符是否已挂着**存活** link（props 盖章）。有章无行属 DRC（S4）的管辖，
# 不归菜单管。
func _gpConnectorLinked(gpNodeId: String) -> bool:
	if gpCv.gpGraph == null:
		return false
	var gpN: GPPIDNode = gpCv.gpGraph.gpGetNode(gpNodeId)
	return gpN != null and str(gpN.gpProps.get(GPOffPageLink.GP_KEY_LINK_ID, "")) != ""


# Two-item menu for a half-drawn line: finish with a note, or drop the draft.
# 半成品连线的两项菜单：带注记结束，或丢弃草稿。
func gpShowPendingMenu() -> void:
	var gpMenu: PopupMenu = PopupMenu.new()
	gpMenu.add_item(I18n.gpTr("open_end.menu"), GP_CTX_PENDING_END_NOTE)
	gpMenu.add_item(I18n.gpTr("canvas.ctx_cancel_line"), GP_CTX_PENDING_CANCEL)
	gpMenu.id_pressed.connect(gpOnContext)
	gpCv.add_child(gpMenu)
	GPPopupHelper.gpPopupAtMouse(gpMenu, gpCv)
	gpMenu.popup_hide.connect(gpMenu.queue_free)


# Open the open-end note editor for whichever end of the context edge is dangling (start wins
# when both are free — the user can switch sides from the same menu afterwards, the dialog just
# needs a deterministic default).
# 为上下文边中「悬空的那一端」打开开口端注记编辑器（两端都空时取起点 —— 用户之后可再从同一菜单
# 切到另一端，对话框只需要一个确定的默认值）。
func _gpOpenEndNoteForContext() -> void:
	if gpCv.gpGraph == null:
		return
	var gpEid: String = _gpCtxEdge
	if gpEid == "" and not gpCv.gpEdgeSel.is_empty():
		gpEid = gpCv.gpEdgeSel[0]
	var gpE: GPPIDEdge = gpCv.gpGraph.gpGetEdge(gpEid)
	if gpE == null:
		return
	var gpIsFrom: bool = gpE.gpIsDangling(true)
	if not gpIsFrom and not gpE.gpIsDangling(false):
		return
	gpCv.gpOpenEndNoteDialog(gpEid, gpIsFrom)


# The eight align / distribute modes, in menu order. Static so the test can walk the same list
# the menu is built from (a menu and its assertion must never disagree).
# 八个对齐 / 分布模式，按菜单顺序。static 使测试能遍历与菜单相同的清单
#（菜单与它的断言绝不能各说一套）。
static func _gpAlignModes() -> Array[int]:
	return [
		GPAlignOps.Mode.GP_LEFT, GPAlignOps.Mode.GP_HCENTER, GPAlignOps.Mode.GP_RIGHT,
		GPAlignOps.Mode.GP_TOP, GPAlignOps.Mode.GP_VCENTER, GPAlignOps.Mode.GP_BOTTOM,
		GPAlignOps.Mode.GP_DIST_H, GPAlignOps.Mode.GP_DIST_V,
	]


# i18n key for one align mode.
# 一个对齐模式的 i18n 键。
static func _gpAlignKey(gpMode: int) -> String:
	match gpMode:
		GPAlignOps.Mode.GP_LEFT:
			return "canvas.ctx_align_left"
		GPAlignOps.Mode.GP_HCENTER:
			return "canvas.ctx_align_hcenter"
		GPAlignOps.Mode.GP_RIGHT:
			return "canvas.ctx_align_right"
		GPAlignOps.Mode.GP_TOP:
			return "canvas.ctx_align_top"
		GPAlignOps.Mode.GP_VCENTER:
			return "canvas.ctx_align_vcenter"
		GPAlignOps.Mode.GP_BOTTOM:
			return "canvas.ctx_align_bottom"
		GPAlignOps.Mode.GP_DIST_H:
			return "canvas.ctx_dist_h"
		GPAlignOps.Mode.GP_DIST_V:
			return "canvas.ctx_dist_v"
		_:
			return "canvas.ctx_align_left"


# Disable / check the stateful items. Disabling goes through get_item_index (by ID), because
# positional disabling breaks as soon as a conditional item is inserted above; items that were
# not added report index -1 and are skipped.
# 设置有状态条目的禁用 / 勾选。禁用一律**按 id** 经 get_item_index 反查位置 —— 一旦上方插入了
# 条件项，按位置禁用就会错位；未添加的条目返回下标 -1，直接跳过。
func _gpApplyMenuStates(gpMenu: PopupMenu, gpNodeHit: String) -> void:
	if gpMenu.get_item_index(GP_CTX_EDIT) >= 0:
		gpMenu.set_item_disabled(gpMenu.get_item_index(GP_CTX_EDIT), gpNodeHit == "")
	if gpMenu.get_item_index(GP_CTX_DUPLICATE) >= 0:
		gpMenu.set_item_disabled(gpMenu.get_item_index(GP_CTX_DUPLICATE), gpCv.gpSelection.is_empty())
	if gpMenu.get_item_index(GP_CTX_DELETE) >= 0:
		gpMenu.set_item_disabled(gpMenu.get_item_index(GP_CTX_DELETE), gpCv.gpSelection.is_empty() and gpCv.gpShapeSel.is_empty())
	gpMenu.set_item_disabled(gpMenu.get_item_index(GP_CTX_DESELECT), gpCv.gpSelection.is_empty() and gpCv.gpShapeSel.is_empty())
	gpMenu.set_item_checked(gpMenu.get_item_index(GP_CTX_CONNECT), gpCv.gpMode == GPMode.GP_CONNECT)


# Dispatch a context-menu action.
# 分发右键菜单动作。
func gpOnContext(gpId: int) -> void:
	# Align / distribute occupy one contiguous id range (see GP_CTX_ALIGN_BASE), so they are
	# resolved BEFORE the match instead of adding eight near-identical branches — and a `_`
	# branch inside the match would swallow the branches that follow it.
	# 对齐 / 分布占据一段连续 id（见 GP_CTX_ALIGN_BASE），故在 match **之前**解析，
	# 而不是加八个几乎相同的分支 —— 而在 match 中间插入 `_` 会吞掉它后面的所有分支。
	if gpId >= GP_CTX_ALIGN_BASE and gpId < GP_CTX_ALIGN_BASE + GPAlignOps.Mode.size():
		gpCv.gpRequestAlign(gpId - GP_CTX_ALIGN_BASE)
		return
	match gpId:
		GP_CTX_MAKE_SYMBOL:
			gpCv.gpAnno.gpMakeSymbolFromShapes()
		GP_CTX_EDIT:
			var gpN: GPPIDNode = gpCv.gpGraph.gpGetNode(_gpCtxHit) if gpCv.gpGraph != null else null
			if gpN != null:
				gpCv.gpSymbolEditRequested.emit(gpN.gpSymbolId)
		GP_CTX_DUPLICATE:
			gpCv.gpRequestDuplicateSelected()
		GP_CTX_END_NOTE:
			_gpOpenEndNoteForContext()
		GP_CTX_PENDING_END_NOTE:
			gpCv.gpOpenPendingEndNoteDialog(_gpCtxPendingWorld)
		GP_CTX_PENDING_CANCEL:
			gpCv.gpCancelActiveTool()
		GP_CTX_ROTATE:
			gpCv.gpRequestRotateSelected(90.0)
		GP_CTX_MIRROR:
			gpCv.gpRequestMirrorSelected()
		GP_CTX_TABLE_INS_ROW:
			gpCv.gpRequestTableOp(GPSymbolGeneratorRegistry.GP_OP_INSERT_ROW, _gpCtxHit,
				_gpCtxCellRow, _gpCtxCellCol)
		GP_CTX_TABLE_DEL_ROW:
			gpCv.gpRequestTableOp(GPSymbolGeneratorRegistry.GP_OP_DELETE_ROW, _gpCtxHit,
				_gpCtxCellRow, _gpCtxCellCol)
		GP_CTX_TABLE_INS_COL:
			gpCv.gpRequestTableOp(GPSymbolGeneratorRegistry.GP_OP_INSERT_COL, _gpCtxHit,
				_gpCtxCellRow, _gpCtxCellCol)
		GP_CTX_TABLE_DEL_COL:
			gpCv.gpRequestTableOp(GPSymbolGeneratorRegistry.GP_OP_DELETE_COL, _gpCtxHit,
				_gpCtxCellRow, _gpCtxCellCol)
		GP_CTX_DELETE:
			gpCv.gpRequestDeleteSelected()
		GP_CTX_SMOOTH_VERTEX:
 # Pull handles out of the right-clicked vertex (make it smooth). Only valid when a single
 # polyline is selected and that vertex was the right-click target.
 # 拉出被右键顶点的两侧手柄（转为平滑）。仅当单选折线且该顶点正是右键目标时有效。
			var gpSmoothShape: GPShape = gpCv.gpAnno.gpSingleSelectedShape()
			if gpSmoothShape != null and _gpCtxVertex >= 0:
				gpCv.gpAnno.gpPullHandles(gpSmoothShape, _gpCtxVertex)
			_gpCtxVertex = -1
		GP_CTX_CORNER_VERTEX:
 # Collapse the handles of the right-clicked vertex back onto it (make it a corner).
 # 收起被右键顶点的两侧手柄（转为拐角）。
			var gpCornerShape: GPShape = gpCv.gpAnno.gpSingleSelectedShape()
			if gpCornerShape != null and _gpCtxVertex >= 0:
				gpCv.gpAnno.gpCollapseHandles(gpCornerShape, _gpCtxVertex)
			_gpCtxVertex = -1
		GP_CTX_DELETE_VERTEX:
 # Remove just the right-clicked vertex, keeping the rest of the polyline connected.
 # 仅删除被右键的顶点，折线其余部分保持连接。
			var gpDelShape: GPShape = gpCv.gpAnno.gpSingleSelectedShape()
			if gpDelShape != null and _gpCtxVertex >= 0:
				gpCv.gpAnno.gpRemoveVertex(gpDelShape, _gpCtxVertex)
			_gpCtxVertex = -1
		GP_CTX_SELECT_ALL:
			gpCv.gpRequestSelectAll()
		GP_CTX_DESELECT:
			gpCv.gpSetSelection([])
			gpCv.gpShapeSel.clear()
			gpCv.queue_redraw()
		GP_CTX_CONNECT:
			gpCv.gpSetMode(GPMode.GP_SELECT if gpCv.gpMode == GPMode.GP_CONNECT else GPMode.GP_CONNECT)
			gpCv.gpConnectFrom = ""
			gpCv.queue_redraw()
		GP_CTX_CROSS_CONNECT:
			# ADR-43 / S3, path 2: an existing unlinked connector asks for a peer. The ref
			# names the connector and its ref port; the world point is unused in this mode.
			# ADR-43 / S3，路径 2：既有未连接连接符请求对端。引用指明连接符与 ref 端口；
			# 世界坐标点在此模式下不使用。
			gpCv.gpRequestCrossSheet(
				{"node_id": _gpCtxHit, "port_id": GPSymbolPackOffpage.GP_PORT_NAME},
				Vector2.ZERO, GPPIDEdge.GP_PROCESS, "")
		GP_CTX_CROSS_CONNECT_DEV:
			# ADR-46 D1, path 3: a device/instrument/inline node asks for a peer. The ref
			# names the NOZZLE (or the node's own port) the local edge starts from; the
			# device's own world position seeds the local flag's column/row snap NEAR the
			# equipment (never a bare (0,0)); the kind follows the FROM port's purpose.
			# ADR-46 D1，路径 3：设备 / 仪表 / 内联件节点请求对端。引用指明本端连线起手的
			# **管口**（或节点自身端口）；设备自身世界坐标让本端旗标吸附到**设备就近**的
			# 列 / 行（绝非裸 (0,0)）；类别跟随起点端口用途。
			var gpDevRef: Dictionary = _gpCrossFromRefFor(_gpCtxHit)
			if not gpDevRef.is_empty():
				var gpDevN: GPPIDNode = gpCv.gpGraph.gpGetNode(_gpCtxHit) \
					if gpCv.gpGraph != null else null
				var gpDevWorld: Vector2 = gpDevN.gpPosition if gpDevN != null else Vector2.ZERO
				var gpDevKind: String = _gpKindForFromRef(gpDevRef)
				var gpDevSig: String = "ELECTRIC" if gpDevKind == GPPIDEdge.GP_SIGNAL else ""
				gpCv.gpRequestCrossSheet(gpDevRef, gpDevWorld, gpDevKind, gpDevSig)
		GP_CTX_JUMP_PEER:
			gpCv.gpJumpToPeerRequested.emit(_gpCtxHit)
		GP_CTX_SYNC_PEER:
			gpCv.gpSyncToPeerRequested.emit(_gpCtxHit)
		GP_CTX_DELETE_EDGE:
			gpCv.gpActions.gpDeleteEdges([_gpCtxEdge])
			gpCv.gpEdgeSel.clear()
			gpCv.queue_redraw()
		GP_CTX_SET_PROCESS:
			gpCv.gpActions.gpSetEdgeKind(_gpCtxEdge, GPPIDEdge.GP_PROCESS)
			gpCv.queue_redraw()
		GP_CTX_SET_UTILITY:
			gpCv.gpActions.gpSetEdgeKind(_gpCtxEdge, GPPIDEdge.GP_UTILITY)
			gpCv.queue_redraw()
		GP_CTX_SET_SIGNAL:
			gpCv.gpActions.gpSetEdgeKind(_gpCtxEdge, GPPIDEdge.GP_SIGNAL, "ELECTRIC")
			gpCv.queue_redraw()
		GP_CTX_RESNAP_ENDS:
			gpCv.gpActions.gpSnapEdgeEnds(_gpCtxEdge, gpCv.gpDefLookupCallable())
			gpCv.queue_redraw()
		GP_CTX_CLEAR_VERTICES:
			gpCv.gpActions.gpSetEdgeRouting(_gpCtxEdge, [])
			gpCv.queue_redraw()
		GP_CTX_TRACE_STREAM:
			gpCv.gpBinder.gpTraceLayer.gpRequest(_gpCtxEdge)
		GP_CTX_RENUMBER:
			gpCv.gpActions.gpRenumberEdges()
			gpCv.queue_redraw()
		GP_CTX_AUTO_CONNECT:
			gpCv.gpRequestAutoConnect()
			gpCv.queue_redraw()
		GP_CTX_DELETE_BUMP:
			if _gpCtxBumpEid != "" and _gpCtxBumpAi >= 0:
				gpCv.gpEdgeGrips.gpDeleteBump(_gpCtxBumpEid, _gpCtxBumpAi)
				_gpCtxBumpEid = ""
				_gpCtxBumpAi = -1
			gpCv.queue_redraw()
		GP_CTX_ADD_ANCHOR:
 # Create the orange corner at the remembered right-click position on the remembered edge.
 # 在记下的边、记下的右键落点处生成橙色角点。
			if _gpCtxEdge != "" and _gpCtxBumpWorld != Vector2.ZERO:
				gpCv.gpEdgeGrips.gpStartBump(_gpCtxEdge, _gpCtxBumpWorld)
				_gpCtxBumpWorld = Vector2.ZERO
				_gpCtxEdge = ""
			gpCv.queue_redraw()
		GP_CTX_DETACH:
 # Take the selected parts off their hosts, keeping them exactly where they are on screen
 # (GPDetachNodesCommand bakes the derived transform).
 # 把选中的部件从其宿主上卸下，并让它们在屏幕上精确停在原处（GPDetachNodesCommand 会烘焙
 # 推导变换）。
			gpCv.gpRequestDetachSelected()
			gpCv.queue_redraw()
		_:
 # The dynamic "添加附件" items live at GP_CTX_ATTACH_BASE + index, so they must be matched by a
 # range test rather than by a fixed id. Anything below the base is genuinely unknown and ignored.
 # 动态的「添加附件」条目位于 GP_CTX_ATTACH_BASE + 下标，故只能按范围匹配、无法用固定 id。
 # 低于该基值的 id 属真正的未知项，直接忽略。
			if gpId >= GP_CTX_ATTACH_BASE:
				gpOnAttachChoice(gpId - GP_CTX_ATTACH_BASE)


# ============================ P2: 添加附件 / 卸载附件 ============================
# ==================== P2: attach / detach ====================
# Build the "添加附件 ▶" submenu: ONE entry per part type that can go on this host right now. A type
# with no free compatible anchor is DISABLED with a reason instead of hidden — hiding it would make
# the user believe the part does not exist at all (规划 §15.3 step 2).
# 构建「添加附件 ▶」子菜单：能为当前宿主实际挂上的每种部件各一项。没有空闲兼容锚点的类型被
# **置灰并给出原因**而非隐藏 —— 隐藏会让用户以为该部件根本不存在（规划 §15.3 第 2 步）。
func _gpBuildAttachSubmenu(gpMenu: PopupMenu, gpNodeHit: String) -> void:
	# Reset first: a previous menu's host must never leak into this one (same rule the bump fields
	# follow in gpOnRightDown()).
	# 先清零：上一个菜单的宿主绝不能泄漏到本次（与 gpOnRightDown() 中鼓包字段同一规则）。
	_gpAttachHost = ""
	_gpAttachChoices.clear()
	if gpCv.gpGraph == null:
		return
	var gpHostUid: String = gpNodeHit if gpNodeHit != "" else gpCv.gpSelectedId
	var gpHostNode: GPPIDNode = gpCv.gpGraph.gpGetNode(gpHostUid)
	if gpHostNode == null:
		return
	var gpHostDef: GPSymbolDef = gpCv.gpDefFor(gpHostNode.gpSymbolId)
	if gpHostDef == null or gpHostDef.gpAttachPoints.is_empty():
		return
	var gpLookup: Callable = gpCv.gpDefLookupCallable()
	# Sorted by id inside the resolver, so the submenu order is stable frame to frame.
	# 在解析器内按 id 排序，故子菜单顺序逐帧稳定。
	var gpCands: Array[GPSymbolDef] = GPMountResolver.gpMountableDefs(GPSymbolLibrary.gpDefaultDefs())
	if gpCands.is_empty():
		return
	var gpSub: PopupMenu = PopupMenu.new()
	# An explicit name: add_submenu_item() refers to the child by NAME, and Godot's auto-generated
	# child names are not under our control.
	# 显式命名：add_submenu_item() 按**名字**引用子节点，而 Godot 自动生成的名字不受我们控制。
	gpSub.name = "gp_attach_sub"
	for gpChild in gpCands:
		var gpFree: Array[String] = GPMountResolver.gpFreeAnchorsForDef(gpCv.gpGraph, gpLookup,
			gpHostUid, gpChild)
		_gpAttachChoices.append({"symbol_id": gpChild.gpId, "free": gpFree})
		var gpActionId: int = GP_CTX_ATTACH_BASE + _gpAttachChoices.size() - 1
		# The display name is an i18n KEY for DEXPI-pack symbols ("dexpi.dgeneral008"), so the
		# label must go through the translator exactly as the palette item's tooltip does. Used
		# raw, the submenu read "dexpi.dgeneral008" instead of "接管嘴 / Nozzle".
		# 显示名对 DEXPI 包的图元而言是 i18n **键**（"dexpi.dgeneral008"），故标签必须与调色板
		# 条目的 tooltip 一样经翻译器。直接使用会让子菜单显示 "dexpi.dgeneral008" 而非「接管嘴」。
		var gpRaw: String = gpChild.gpDisplayName if gpChild.gpDisplayName != "" else gpChild.gpId
		var gpLabel: String = I18n.gpTr(gpRaw)
		gpSub.add_item(gpLabel, gpActionId)
		var gpAt: int = gpSub.get_item_index(gpActionId)
		gpSub.set_item_disabled(gpAt, gpFree.is_empty())
		if gpFree.is_empty():
			gpSub.set_item_tooltip(gpAt, I18n.gpTr("canvas.ctx_attach_no_room"))
	_gpAttachHost = gpHostUid
	gpSub.id_pressed.connect(gpOnContext)
	gpMenu.add_child(gpSub)
	gpMenu.add_submenu_item(I18n.gpTr("canvas.ctx_attach"), gpSub.name)


# How many nodes the "卸载附件" action would actually act on: the mounted ones among the selection
# (or the right-clicked node when it is not in the selection). The item is offered only when it can
# do something, so the menu never presents a dead entry.
# 「卸载附件」实际会作用到几个节点：选择集中的挂载项（右键节点不在选择集中时则取该节点）。
# 仅在确有效果时才提供该条目，菜单绝不呈现死条目。
func _gpDetachTargetCount(gpNodeHit: String) -> int:
	if gpCv.gpGraph == null:
		return 0
	var gpIds: Array[String] = []
	if gpNodeHit != "" and not gpCv.gpSelection.has(gpNodeHit):
		gpIds = [gpNodeHit]
	else:
		gpIds = gpCv.gpSelection
	var gpCount: int = 0
	for gpId in gpIds:
		var gpN: GPPIDNode = gpCv.gpGraph.gpGetNode(gpId)
		if gpN != null and gpN.gpIsMounted():
			gpCount += 1
	return gpCount


# Dispatch one "添加附件" choice: attach the chosen type to the free compatible anchor NEAREST to
# where the user right-clicked (the first declared one when no position is known), then hand the
# new node straight to the positioning drag, so it lands correctly FIRST and the user only ever
# nudges from there (规划 §15.3 steps 3-4) — no aiming required to get it onto the host.
# 分派一个「添加附件」选择：把所选类型挂到距**右键位置最近**的空闲兼容锚点（无位置信息时取
# 声明顺序的第一个），随后把新节点直接交给拖动定位。于是它先落对位置，用户只需从那里微调
#（规划 §15.3 第 3-4 步）—— 无需瞄准即可贴上宿主。
func gpOnAttachChoice(gpChoiceIdx: int) -> void:
	if gpChoiceIdx < 0 or gpChoiceIdx >= _gpAttachChoices.size() or _gpAttachHost == "":
		return
	var gpChoice: Dictionary = _gpAttachChoices[gpChoiceIdx]
	var gpFree: Array[String] = gpChoice["free"]
	if gpFree.is_empty():
		return
	# The nearest-anchor pick lives in the resolver so it stays testable and the menu stays thin.
	# 最近锚点的挑选放在解析器里，保持可测且菜单层足够薄。
	var gpBest: String = GPMountResolver.gpNearestAnchorName(gpCv.gpGraph, gpCv.gpDefLookupCallable(),
		_gpAttachHost, gpFree, _gpAttachWorld)
	gpCv.gpRequestAttachAndPosition(str(gpChoice["symbol_id"]), _gpAttachHost, gpBest)
	gpCv.queue_redraw()


# ============================ 放到连线上 ============================
# ==================== Dropped-on-a-line choice ====================
# GPPlaceTool calls this after a placement lands on an existing pipe. Two outcomes are offered:
# route the pipe AROUND the new symbol, or SPLIT it into two feeding through the symbol's ports.
# GPPlaceTool 在「放置落点压到既有管线」后调用本函数。提供两个结果：让管线绕开新图元，
# 或把它拆成两根经图元端口穿过。
# [param gpSymNid] instance id of the just-placed symbol / 刚放置图元的实例 id
# [param gpEdgeId] id of the pipe running under it / 从其下方穿过的那条管线 id
func gpPromptDropOnEdge(gpSymNid: String, gpEdgeId: String) -> void:
	_gpDropSymNid = gpSymNid
	_gpDropEdgeId = gpEdgeId
	var gpM: PopupMenu = PopupMenu.new()
	gpM.add_item(I18n.gpTr("canvas.ctx_drop_reroute"), GP_CTX_DROP_REROUTE)
	gpM.add_item(I18n.gpTr("canvas.ctx_drop_split"), GP_CTX_DROP_SPLIT)
	gpM.id_pressed.connect(_gpOnDropContext)
	gpCv.add_child(gpM)
	# The cursor is at the drop point right now, so anchor the menu at the pointer.
	# 此刻光标正位于落点，故把菜单锚定在指针处。
	GPPopupHelper.gpPopupAtMouse(gpM, gpCv)
	gpM.popup_hide.connect(gpM.queue_free)


# Dispatch the drop choice. Splitting can be refused (symbol has <2 ports) -> then explain why.
# 分派「落到连线」的选择。拆分可能被拒（图元端口 <2）——此时说明原因。
func _gpOnDropContext(gpId: int) -> void:
	if gpId == GP_CTX_DROP_REROUTE:
		gpCv.gpEdgeGrips.gpRerouteAround(_gpDropEdgeId, _gpDropSymNid)
	elif gpId == GP_CTX_DROP_SPLIT:
		if not gpCv.gpEdgeGrips.gpSplitThroughSymbol(_gpDropEdgeId, _gpDropSymNid):
			_gpRefuseDrop()
	gpCv.queue_redraw()
	_gpDropSymNid = ""
	_gpDropEdgeId = ""


# A symbol with fewer than two ports cannot be spliced into a pipe — tell the user to add ports.
# 端口少于两个的图元无法串进管线 —— 提示用户去增加端点。
func _gpRefuseDrop() -> void:
	var gpDlg: AcceptDialog = AcceptDialog.new()
	gpDlg.title = I18n.gpTr("canvas.ctx_drop_title")
	gpDlg.dialog_text = I18n.gpTr("canvas.ctx_drop_needs_ports")
	# Informational notice, not a modal gate: never claim root's single exclusive seat (the 2026-12-30 collision holder). 纯提示框而非模态闸：绝不申请 root 单一 exclusive 席位。
	gpDlg.exclusive = false
	gpCv.add_child(gpDlg)
	gpDlg.popup_centered()
	# Free on either outcome, else the dialog leaks and keeps the canvas alive. 两种结局都释放，否则对话框泄漏并使画布无法释放。
	gpDlg.confirmed.connect(gpDlg.queue_free)
	gpDlg.popup_hide.connect(gpDlg.queue_free)


# Stage 3: resolve the grid CELL (if any) under a world right-click on node gpNodeId.
# Returns {"key": String, "row": int, "col": int}; an empty key means the node is not a
# GENERATOR:grid table or the point misses the grid. Geometry comes from the SAME registry
# the renderer paints (one source, no drift).
# 阶段 3：解析右键落在 gpNodeId 节点上的 grid **格子**（若有）。返回
# {"key": String, "row": int, "col": int}；key 为空表示该节点不是 GENERATOR:grid 表格、
# 或该点在格网之外。几何取自渲染所用的**同一个**注册表（单一来源，零漂移）。
func _gpResolveCell(gpWorld: Vector2, gpNodeId: String) -> Dictionary:
	var gpMiss: Dictionary = {"key": "", "row": -1, "col": -1}
	if gpCv.gpGraph == null:
		return gpMiss
	var gpN: GPPIDNode = gpCv.gpGraph.gpGetNode(gpNodeId)
	if gpN == null:
		return gpMiss
	var gpDef: GPSymbolDef = gpCv.gpDefFor(gpN.gpSymbolId)
	if gpDef == null or GPSymbolGeneratorRegistry.gpGeneratorId(gpDef.gpGeometrySource) != "grid":
		return gpMiss
	var gpOrigin: Vector2 = GPPortResolver.gpNodeWorldOrigin(gpCv.gpGraph,
		gpCv.gpDefLookupCallable(), gpN)
	var gpKey: String = GPSymbolGeneratorRegistry.gpCellAt(gpDef, gpN, gpWorld - gpOrigin)
	if gpKey == "":
		return gpMiss
	var gpParts: PackedStringArray = gpKey.trim_prefix(
		GPSymbolGeneratorRegistry.GP_CELL_PREFIX).split("_")
	return {"key": gpKey, "row": int(gpParts[0]), "col": int(gpParts[1])}
