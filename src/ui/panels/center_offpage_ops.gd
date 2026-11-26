class_name GPCenterOffPageOps
extends RefCounted
# Copyright © 2026 Jonson Wang
# Off-page (cross-sheet) link table: the store, its published snapshot, and peer navigation.
# 跨图纸（off-page）连接表：store、其发布的快照、以及对端导航。
#
# WHY THIS EXISTS / 为何存在：
# The link table has one owner and three jobs — hold the store (so commands mutate ONE live array),
# publish {sheet id: drawing number} + graphs to GPOffPageIndex (the flags derive their cross
# reference at render time, so nothing repaints by itself when the data moves), and jump to a
# link's peer end. All three were inline in GPCenterArea beside pane layout and tab chrome.
# link 表只有一个主人、三件事 —— 持有 store（使命令改写**同一个**活数组）、把
# {图纸 id: 图号} + 图发布给 GPOffPageIndex（旗标在渲染期推导交叉编号，故数据变化时没有
# 任何东西会自动重绘）、以及跳到 link 的对端。三件事原先都内联在 GPCenterArea 里，与窗格
# 布局和标签装饰混在一起。
#
# Interaction / 交互方式：
# - the root creates this coordinator and injects itself as gpHost (composition root);
# 根类创建本协调者并把自身注入为 gpHost（组合根装配）；
# - this class drives the host only through its public ports (GPCenterArea.gp*);
# 本类只经宿主的公开端口（GPCenterArea.gp*）驱动宿主；
# - the root keeps every public port it had before: outside callers are unchanged.
# 根类保留其原有的每一个公开端口：外部调用方零改动。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

var gpHost: GPCenterArea = null

# The store the commands mutate. Bound BY REFERENCE to the host's live link array in gpBind,
# so "the array the commands write" and "the array the flags read" are the same object.
# 命令改写的 store。在 gpBind 中按引用绑定到宿主的活 link 数组，使「命令写入的数组」与
# 「旗标读取的数组」是同一个对象。
var _gpStore: GPOffPageStore = GPOffPageStore.new()


# The store handle for injection into edit services (edit_service touches it after each
# cross-sheet command).
# 供注入编辑服务的 store 句柄（edit_service 在每条跨图纸命令后 touch 它）。
func gpStoreHandle() -> GPOffPageStore:
	return _gpStore


# Bind the store to the host's live link array and take the incoming table.
# 把 store 绑定到宿主的活 link 数组，并接收传入的表。
# Idempotent re-bind: defends against a caller that runs before the host's _ready (the array
# member initializer is the same array, so this is a no-op in the normal order).
# 幂等重绑：防调用早于宿主的 _ready（数组成员初始化器就是同一数组，正常顺序下这是空操作）。
func gpBind(gpLinks: Array[GPOffPageLink]) -> void:
	_gpStore.gpSetup(gpHost.gpOffPageLinks)
	_gpStore.gpReplaceAll(gpLinks)


# Connect the store's single change signal (called once from the host's _ready).
# 接线 store 的单个变更信号（由宿主的 _ready 调用一次）。
func gpWire() -> void:
	if not _gpStore.gpChanged.is_connected(gpOnLinksChanged):
		_gpStore.gpChanged.connect(gpOnLinksChanged)


# The ONE handler for link-table changes (D03): republish the render snapshot, then mark every
# open canvas dirty through the single canvas change path (gpEmitGraphChanged: signal + dirty +
# repaint + cached-view refresh). Revision is NOT bumped here — the link table is container-level
# data, not one graph's; the collaboration revision (W22) will fold cross_links in with its own
# scheme.
# link 表变化的**唯一**处理器（D03）：重发渲染快照，随后经画布唯一变更路径
# （gpEmitGraphChanged：信号 + 脏标记 + 重绘 + 缓存视图刷新）把所有打开的画布标脏。
# 此处**不**推进 revision —— link 表是容器级数据，不属于任何一张图；协作 revision（W22）
# 会以自己的方案把 cross_links 纳入。
func gpOnLinksChanged(gpReason: String) -> void:
	gpRefreshContext()
	for gpTabRaw in gpHost.gpTabs:
		var gpC: GPCanvas2D = (gpTabRaw as Dictionary).get("canvas") as GPCanvas2D
		if gpC != null and is_instance_valid(gpC):
			gpC.gpEmitGraphChanged(false)


# Undo/redo settled a cross-sheet command (gpCrossSheetHistoryChanged). Same funnel as a data
# change — the link table may have changed shape either way.
# 撤销/重做落定了一条跨图纸命令（gpCrossSheetHistoryChanged）。与数据变更走同一汇流口 ——
# 无论哪种情况 link 表都可能已变形。
func gpOnHistorySettled() -> void:
	gpOnLinksChanged("history")


# Publish {sheet_id: drawing number} + the link table to GPOffPageIndex, then repaint every symbol
# view so the flags re-resolve their reference text (ADR-43 D3: the text is derived at render time,
# so nothing repaints by itself when the DATA behind it changes).
# 把 {sheet_id: 图号} 与 link 表发布给 GPOffPageIndex，然后重绘全部图元视图，使旗标重新解析其
# 交叉编号（ADR-43 D3：文字在渲染期推导，故其背后的**数据**变化时不会有任何东西自动重绘）。
# Called after any change to the tab list, a sheet's number or the link table. Cheap on purpose
# (a dictionary rebuild + a repaint): the alternative — a change notification per touched sheet —
# would be a second source of "when is the snapshot valid", and this one cannot silently drift.
# 在标签列表、某张图纸的图号或 link 表变化后调用。刻意保持廉价（重建一个字典 + 一次重绘）：
# 另一条路是为每张受影响的图纸做变更通知，那会多出一个「快照何时有效」的判定来源，而本方案不可能
# 悄悄脱节。
func gpRefreshContext() -> void:
	var gpNumbers: Dictionary = {}
	var gpGraphs: Dictionary = {}
	var gpIdx: int = 0
	for gpTabRaw in gpHost.gpTabs:
		gpIdx += 1
		var gpSheet: GPSheet = (gpTabRaw as Dictionary).get("sheet") as GPSheet
		if gpSheet == null:
			continue
		# ADR-43 D4 reads the DRAWING NUMBER; a project that never ran the numbering standard has
		# none, and a flag reading "?" on every sheet of a perfectly valid drawing would be a
		# worse answer than the sheet's position ("see sheet 3"). The number therefore wins, and
		# the 1-based tab position is only the fallback — it never enters the document.
		# ADR-43 D4 取**图号**；从未运行编号标准的工程没有图号，而在一张完全有效的图纸上每面旗标都
		# 显示「?」，比显示图纸位置（「见第 3 张图」）更糟。故图号优先，1 起的标签位置仅作回落 ——
		# 它绝不进入文档。
		var gpNo: String = gpSheet.gpNumber.strip_edges()
		gpNumbers[gpSheet.gpId] = gpNo if gpNo != "" else str(gpIdx)
		# The graphs ride along so DERIVED texts can reach the TARGET end's tag (user feedback
		# 2026-11-03) — same by-reference snapshot as the link table.
		# 图随快照一同下发，使**推导**文字能够到**目标端**位号（用户反馈 2026-11-03）
		# —— 与 link 表同一份按引用快照。
		gpGraphs[gpSheet.gpId] = gpSheet.gpGraph
	# CLOSED sheets keep their drawing numbers too: a hidden sheet is still in the project,
	# so flags pointing at it must resolve instead of degrading to "?".
	# 已关闭图纸同样保留图号：隐藏的图纸仍在工程里，指向它的旗标必须能解析而不是降级为 "？"。
	for gpRec in gpHost.gpClosedSheetRecords():
		var gpClosedSheet: GPSheet = gpRec.get("sheet") as GPSheet
		if gpClosedSheet == null:
			continue
		gpIdx += 1
		var gpClosedNo: String = gpClosedSheet.gpNumber.strip_edges()
		gpNumbers[gpClosedSheet.gpId] = gpClosedNo if gpClosedNo != "" else str(gpIdx)
		gpGraphs[gpClosedSheet.gpId] = gpClosedSheet.gpGraph
	# ADR-45 D2d: the served walk needs the symbol-def categories — borrow the active
	# canvas's lookup (one document active at a time; no canvas -> the tag is the only voice).
	# ADR-45 D2d：served 行走需要符号定义类别 —— 借**活动画布**的查找（同一时刻只有一个
	# 活动文档；无画布 → 位号是唯一声音）。
	var gpLookupCanvas: GPCanvas2D = gpHost.gpActiveCanvas()
	var gpLookup: Callable = gpLookupCanvas.gpDefLookupCallable() \
		if gpLookupCanvas != null else Callable()
	GPOffPageIndex.gpSetContext(gpHost.gpOffPageLinks, gpNumbers, gpGraphs, gpLookup)
	for gpTabRaw in gpHost.gpTabs:
		var gpC: GPCanvas2D = (gpTabRaw as Dictionary).get("canvas") as GPCanvas2D
		if gpC != null and is_instance_valid(gpC):
			gpC.gpRefreshSymbolViews()
			gpC.queue_redraw()


# ADR-43 / S3: jump to the PEER end of the link a connector stands for — switch to the peer
# sheet's tab and select the peer connector. Navigation is deliberately NOT an undoable command:
# it changes nothing in any document.
# ADR-43 / S3：跳转到连接符所在 link 的**对端** —— 切到对端图纸的标签页并选中对端连接符。
# 导航刻意**不是**可撤销命令：它不改动任何文档。
func gpJumpToPeer(gpNodeId: String) -> bool:
	var gpLink: GPOffPageLink = GPOffPageIndex.gpLinkForNode(gpNodeId)
	if gpLink == null:
		return false
	var gpPeer: Dictionary = GPOffPageIndex.gpPeerRefOf(gpLink, gpNodeId)
	var gpSheetId: String = str(gpPeer.get(GPOffPageLink.GP_KEY_SHEET, ""))
	var gpPeerNode: String = str(gpPeer.get(GPOffPageLink.GP_KEY_NODE, ""))
	if gpSheetId == "" or gpPeerNode == "":
		return false
	if not gpHost.gpActivateSheet(gpSheetId):
		return false
	var gpC: GPCanvas2D = gpHost.gpActiveCanvas()
	if gpC != null:
		gpC.gpSetSelection([gpPeerNode])
	return true
