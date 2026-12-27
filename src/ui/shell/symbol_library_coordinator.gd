class_name GPSymbolLibraryCoordinator
extends RefCounted
# Copyright © 2026 Jonson Wang
# Symbol library cascade delete, swap/rename, drift reconciliation and user packs
# 图元库级联删除、替换与重命名、漂移对账与用户包
#
# WHY THIS EXISTS / 为何存在：
# GPMainWindow was carrying many unrelated responsibilities in one file; this coordinator
# owns the "Symbol library cascade delete, swap/rename, drift reconciliation" use case end to
# end, so the root keeps only assembly — the sibling relays live in the GPShellHost contract.
# GPMainWindow 曾把多类互不相关的职责压在同一文件里；本协调者端到端接管「图元库级联删除、
# 替换与重命名、漂移对账」这一用例，使根类只保留装配 —— 兄弟中继已在 GPShellHost 契约里。
#
# ADR-55 1D MIGRATION / ADR-55 1D 迁移记录：
# Every SYMBOL-AUTHORING entry (new / edit / import / promote, and the Make-Symbol dialog
# hosting) moved to the SYMBOL ATELIER: the drawing app routes the canvas edit request to the
# shell contract relay gpOpenAtelierForSymbol / gpOpenAtelierForDraft (DTO snapshot via the
# boot router) and the coordinator keeps only library CONSUMPTION concerns (swap, delete,
# drift, orphans).
# 全部**图元创建 / 编辑**入口（新建 / 编辑 / 导入 / 提升，以及「生成图元」对话框宿主）已迁至
# **图元工坊**：绘图应用把画布编辑请求路由到外壳契约中继 gpOpenAtelierForSymbol /
# gpOpenAtelierForDraft（DTO 快照经 boot 路由器），本协调者只保留图元库**消费**侧关注点
#（替换、删除、漂移、孤儿值）。
#
# Interaction / 交互方式：
# - the root creates this coordinator and injects itself as gpHost (composition root);
# 根类创建本协调者并把自身注入为 gpHost（组合根装配）；
# - the root forwards menu / toolbar actions here, never the other way round — this class
# does not reach back into menus or the ribbon;
# 根类把菜单/工具栏动作转发到此处，绝不反向 —— 本类不回指菜单或 Ribbon；
# - UI refresh goes through gpHost.gpSetState() / the docks the root owns.
# UI 刷新经由 gpHost.gpSetState() 及根类持有的停靠栏完成。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# The SHELL CONTRACT, not the scene root: this type declares every member a coordinator
# may touch, so an undeclared reach is a parse error at gate 5 instead of a code review miss.
# **外壳契约**，而非场景根类：该类型声明了协调者可以触碰的每个成员，故未声明的伸手在门 5
# 就是解析错误，而不是评审疏忽。
var gpHost: GPShellHost = null

# drop the orphaned values of one instance, on the user's explicit request.
# 按用户明确请求，清除某个实例上的孤儿值。
func gpOnCleanOrphans(gpNodeId: String) -> void:
	var gpCanvas: GPCanvas2D = gpHost.gpActiveCanvas()
	if gpCanvas == null or gpCanvas.gpGraph == null:
		return
	var gpNode: GPPIDNode = gpHost.gpNodeFor(gpNodeId)
	if gpNode == null:
		return
	var gpDef: GPSymbolDef = gpHost.gpDefFor(gpNode.gpSymbolId)
	var gpSchema: GPPropertySchema = gpDef.gpSchema if gpDef != null else null
	var gpRemoved: int = GPPropertyResolver.gpCleanOrphans(gpNode, gpSchema)
	if gpRemoved <= 0:
		return
	gpCanvas.gpGraph.gpNotifyChanged()
	gpCanvas.queue_redraw()
	gpHost.gpRefreshSelection()
	gpHost.gpSetState("lib.orphans_cleaned", [gpRemoved])


# React to an attribute edit in the edge form: route each key to the matching undoable
# intent on the edit service, then repaint and rebuild the form (so kind-dependent fields
# like signal_type vs dn/medium/insulation show or hide according to the new kind).
# 响应边表单中的属性编辑：把每个键路由到编辑服务上对应的可撤销意图，随后重绘并重建表单
#（使依赖类型的字段——signal_type 与 dn/medium/insulation——按新类型正确显隐）。

# reconcile a freshly opened drawing against the CURRENT library. Renamed fields carry
# their values across; deleted fields leave ORPHANS that are kept (never swept) and merely
# counted, so the user decides whether to clean them.
# 把刚打开的图纸与**当前**图元库对账。改名字段带着取值迁移；删除字段留下孤儿值
# —— 保留（绝不自动清扫）并只做计数，是否清理由用户决定。
func gpReconcileLibraryDrift(gpGraph: GPPIDGraph) -> void:
	if gpGraph == null:
		return
	var gpLive: Dictionary = GPPropertyResolver.gpFingerprintsFor(gpHost.gpDefs)
	var gpDrift: Array[String] = GPPropertyResolver.gpDriftedSymbols(
		gpLive, gpGraph.gpSchemaFingerprints)
	# Adopt the live fingerprints: from here on this drawing is "as of this library".
	# 采用当前指纹：从此本图纸即「对应此版本的库」。
	gpGraph.gpSchemaFingerprints = gpLive.duplicate()
	if gpDrift.is_empty():
		return
	var gpMigrated: int = GPPropertyResolver.gpMigrateGraph(gpGraph, gpHost.gpDefs)
	var gpOrphans: int = GPPropertyResolver.gpOrphanCount(gpGraph, gpHost.gpDefs)
	gpHost.gpSetState("lib.drift", [gpDrift.size(), gpMigrated, gpOrphans])

# Hand the live library to the inspector so its "更换图元" dropdown follows every reload.
# 把活动库交给属性面板，使其「更换图元」下拉跟随每次库重载。
func gpSyncInspectorDefs() -> void:
	if gpHost.gpInspector != null:
		gpHost.gpInspector.gpDefs = gpHost.gpDefs

# connection survive; only gpSymbolId changes. Missing ports are downgraded to the node
# centre rather than severed, and the count is surfaced as a warning.
# 缺失的端口降级到图元中心而非被切断，并把数量以警告形式告知用户。
func gpOnSymbolSwap(gpNodeId: String, gpNewSymbolId: String) -> void:
	var gpCanvas: GPCanvas2D = gpHost.gpActiveCanvas()
	if gpCanvas == null or gpCanvas.gpGraph == null:
		return
	var gpNewDef: GPSymbolDef = gpHost.gpDefFor(gpNewSymbolId)
	if gpNewDef == null:
		gpHost.gpSetState("swap.no_such_symbol", [gpNewSymbolId])
		return
	if not gpCanvas.gpActions.gpReplaceSymbol(gpNodeId, gpNewDef):
		return
	gpCanvas.queue_redraw()
	gpHost.gpRefreshSelection()
	# "Allowed but warned" (decided: the pipes still connect, they just lost the
	# exact nozzle they were drawn onto — the user decides whether to re-seat them.
	# 「允许但警告」拍板）：管路仍然连通，只是失去了原本吸附的管口
	# —— 是否重新落位由用户决定。
	var gpDowngraded: Array[String] = gpCanvas.gpActions.gpLastSwapWarning
	if gpDowngraded.size() > 0:
		gpHost.gpSetState("swap.warn_ports", [gpDowngraded.size()])
	else:
		gpHost.gpSetState("swap.done", [I18n.gpTr(gpNewDef.gpDisplayName, gpNewDef.gpDisplayName)])

# Delete a symbol from the library and re-render the left palette. gpDefs() shares identity
# with the live library array, so it already shrank; gpPopulate() re-renders the views.
# 从图元库删除图元并重渲染左侧图元库。gpDefs() 与活动库数组共享身份、已随之缩减；gpPopulate() 重渲染。
func gpDeleteSymbolAndRefresh(gpId: String) -> void:
	GPSymbolLibrary.gpDeleteDef(gpId)
	gpHost.gpLeftDock.gpPopulate(gpHost.gpDefs)
	gpHost.gpSetState("status.symbol_deleted", [gpId])


# ============================ canvas changes ============================
# ============================ 画布变化 ============================
# React to graph changes by refreshing the inspector for the current selection.
# 图变化时刷新当前选中的属性面板。

# Remove every placed instance of the symbol from all sheets (and their edges), then delete
# it from the library and refresh the palette.
# 从所有图纸移除该图元的全部已放置实例（及其连线），再从图元库删除并重渲染图元库。
func gpCascadeDeleteSymbol(gpId: String) -> void:
	for gpC in gpHost.gpCenter.gpAllCanvases():
		if gpC.gpGraph != null:
			var gpRemoved: int = gpC.gpGraph.gpRemoveSymbolInstances(gpId)
			if gpRemoved > 0:
				gpC.gpClearSelection()
				gpC.queue_redraw()
 # signal, and the canvas now binds that signal and funnels it to the bus.
 # 该信号并汇入总线。此前 UI 必须记得「代数据层」发射一次。
	gpDeleteSymbolAndRefresh(gpId)

# Ask the user to confirm deletion when the symbol is in use on the canvas. Cascade removal
# of placed instances happens only after the user confirms (no silent data loss).
# 图元正在画布使用时，征求删除确认。仅在用户确认后才级联清理画布实例（避免静默丢数据）。
func gpConfirmCascadeDelete(gpId: String, gpTotal: int) -> void:
	var gpDlg: ConfirmationDialog = ConfirmationDialog.new()
	gpDlg.title = I18n.gpTr("symbol_lib.delete_title")
	gpDlg.dialog_text = I18n.gpTr("symbol_lib.delete_used_confirm") % [gpTotal]
	# Confirmed carries no argument, so capture gpId in the callback. Free the dialog either way.
	# confirmed 信号不带参数，故在回调中捕获 gpId。无论确认或取消都释放对话框。
	gpDlg.confirmed.connect(func():
		gpCascadeDeleteSymbol(gpId)
		gpDlg.queue_free()
	)
	gpDlg.canceled.connect(gpDlg.queue_free)
	gpHost.add_child(gpDlg)
	gpDlg.popup_centered()

func gpOnSymbolDeleteRequested(gpId: String) -> void:
	var gpTotal: int = 0
	for gpC in gpHost.gpCenter.gpAllCanvases():
		if gpC.gpGraph != null:
			gpTotal += gpC.gpGraph.gpCountSymbolInstances(gpId)
	if gpTotal == 0:
		gpDeleteSymbolAndRefresh(gpId)
		return
	gpConfirmCascadeDelete(gpId, gpTotal)
