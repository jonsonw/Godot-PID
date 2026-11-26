class_name GPCenterPaneOps
extends RefCounted
# Copyright © 2026 Jonson Wang
# Multi-view display topology: panes, the layout tree, the pop-out window and the pickers.
# 多视图显示拓扑：窗格、布局树、摘出窗口与选择器。
#
# WHY THIS EXISTS / 为何存在：
# GPCenterArea answers two different questions — "which sheets exist and which is active" (the
# document/model side) and "how are they DISPLAYED" (panes, splits, a floating window, per-pane
# pickers). The second question owned eight pieces of session state and 25 methods, tangled with
# tab bookkeeping in one 1,900-line class. Everything about WHERE a canvas is shown now lives
# here, so the root keeps the sheet collection and the chrome assembly.
# GPCenterArea 在回答两个不同的问题 —— 「有哪些图纸、哪张活动」（文档/模型一侧）与
# 「它们**如何被显示**」（窗格、分隔、浮窗、每窗格选择器）。第二个问题持有 8 项会话状态与
# 25 个方法，却和标签簿记缠在同一个 1,900 行的类里。凡「画布显示在哪儿」现在都归此处，
# 根类只保留图纸集合与头部装配。
#
# WHAT STAYS IN THE ROOT / 根类保留什么：
# gpTabs / gpActive / _gpClosedSheets / gpLayoutMode (the persisted MODE) / the two guards
# (_gpLoading, _gpTabSyncing) / the tab bar and header buttons.
# gpTabs / gpActive / _gpClosedSheets / gpLayoutMode（**持久化的模式**）/ 两个护栏
#（_gpLoading、_gpTabSyncing）/ 标签栏与头部按钮。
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

# The panes of the current layout, left-to-right / top-to-bottom.
# 当前布局的窗格，自左向右 / 自上而下。
var _gpPanes: Array[GPCanvasPane] = []

# Pane i shows tab _gpPaneSheets[i] (GPPaneLayout.GP_EMPTY = empty pane). THE binding
# invariant (ADR-44 D2): a sheet index appears at most once.
# 窗格 i 显示标签 _gpPaneSheets[i]（GPPaneLayout.GP_EMPTY = 空窗格）。**绑定不变量**
#（ADR-44 D2）：一个图纸下标至多出现一次。
var _gpPaneSheets: Array[int] = []

# The pane the docks serve (ADR-44 D4: focus decides).
# 侧栏服务的窗格（ADR-44 D4：焦点决定）。
var _gpActivePane: int = 0

# The layout container inside gpBody; rebuilt on every mode switch.
# gpBody 内的布局容器；每次切换模式重建。
var _gpLayoutRoot: Control = null

# The embedded pop-out window (W13-S7) and the sheet tab it currently hosts (GP_EMPTY = none).
# 嵌入式摘出窗口（W13-S7）与其当前承载的图纸标签（GP_EMPTY = 无）。
var _gpPopWin: Window = null
var _gpPopSheet: int = GPPaneLayout.GP_EMPTY
# The pane that popped the canvas out (its preferential home on return).
# 摘出画布的窗格（归位时的优先去处）。
var _gpPopPane: int = 0

# D7 (ADR-44, 2026-11-05): the EXPAND spacer that holds "+" and the right-side buttons at
# the header's right end while the tab band is hidden in the multi-view workspace.
# D7（ADR-44，2026-11-05）：多视图工作区隐藏标签色带时，把「+」与右侧按钮钉在头部
# 右端的 EXPAND 占位撑条。
var _gpTabSpacer: Control = null


# ==================== construction helpers (called once, from the root) ====================
# ==================== 构建辅助（由根类在装配时调用一次）====================

# Create the layout container inside the canvas body (W13-S6): the pane tree lives HERE.
# 在画布体内创建布局容器（W13-S6）：窗格树住在这里。
func gpCreateLayoutRoot(gpParent: Control) -> void:
	_gpLayoutRoot = Control.new()
	_gpLayoutRoot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gpParent.add_child(_gpLayoutRoot)


# The spacer that mirrors the tab band's EXPAND role while the band is hidden (D7): without
# it, hiding the band would let "+" fall to the header's LEFT edge instead of its right end.
# 标签色带隐藏时接替其 EXPAND 角色的撑条（D7）：缺了它，隐藏色带会让「+」落到头部
# **左**端而不是右端。
func gpBuildTabSpacer() -> Control:
	_gpTabSpacer = Control.new()
	_gpTabSpacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gpTabSpacer.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_gpTabSpacer.visible = false
	return _gpTabSpacer


# ==================== bulk operations owned by the root ====================
# ==================== 由根类驱动的批量操作 ====================

# Start a project load: every pane goes empty. The bindings are assigned ONCE at the end
# (gpResetToReadingOrder), because during the load the tab list is still incomplete.
# 开始载入工程：所有窗格置空。绑定在末尾**一次性**指派（gpResetToReadingOrder），
# 因为载入过程中标签列表仍不完整。
func gpBeginLoad() -> void:
	_gpPaneSheets = []
	for gpI in range(GPPaneLayout.gpPaneCount(gpHost.gpLayoutMode)):
		_gpPaneSheets.append(GPPaneLayout.GP_EMPTY)


# Pane i <- sheet i (clamped to the pane count; extra sheets stay reachable via the tab bar /
# pickers, which is the D2-correct way to see them). The default reading order of ADR-44.
# 窗格 i <- 图纸 i（收窄到窗格数；多出的图纸经标签栏 / 选择器仍可达 —— 那正是 D2 正确的
# 查看方式）。ADR-44 的默认阅读顺序。
func gpResetToReadingOrder() -> void:
	for gpI in range(_gpPanes.size()):
		var gpS: int = gpI if gpI < gpHost.gpTabs.size() else GPPaneLayout.GP_EMPTY
		_gpPaneSheets = GPPaneLayout.gpBind(_gpPaneSheets, gpI, gpS)
		gpAttachPane(gpI, _gpPaneSheets[gpI])
	_gpActivePane = 0
	gpSyncActiveTab()
	gpFillPickers()
	gpRestylePanes()


# Peel a CLOSED sheet out of every view (A1: ONE model call). Panes that showed it go empty,
# later sheets shift down, the window host follows the same shift, then empty panes refill.
# Returns the tab index the ACTIVE pane now shows (GP_EMPTY when nothing).
# 把**已关闭**的图纸从每个视图中剥出（A1：**一次**模型调用）。显示它的窗格变空、其后图纸
# 整体前移、窗口宿主同样前移，空窗格再回填。返回**活动窗格**当前显示的标签下标
#（无则 GP_EMPTY）。
func gpForgetSheet(gpTabIdx: int) -> int:
	var gpClosed: Dictionary = GPViewHostModel.gpAfterSheetClosed(_gpPaneSheets,
		_gpPopSheet, gpTabIdx)
	_gpPaneSheets = gpClosed["bindings"]
	_gpPopSheet = gpClosed["popSheet"]
	_gpPaneSheets = GPViewHostModel.gpRefillAll(_gpPaneSheets, _gpPopSheet,
		gpHost.gpTabs.size())["bindings"]
	for gpI in range(_gpPanes.size()):
		gpAttachPane(gpI, _gpPaneSheets[gpI])
	var gpNew: int = mini(gpTabIdx, gpHost.gpTabs.size() - 1)
	# Prefer to keep the ACTIVE PANE showing something sensible; the tab bar follows it.
	# 优先让**活动窗格**显示合理内容；标签栏跟随它。
	var gpPaneSheet: int = _gpPaneSheets[_gpActivePane] \
		if _gpActivePane < _gpPaneSheets.size() else GPPaneLayout.GP_EMPTY
	if gpPaneSheet < 0 and gpHost.gpTabs.size() > 0:
		_gpPaneSheets = GPPaneLayout.gpBind(_gpPaneSheets, _gpActivePane, gpNew)
		gpAttachPane(_gpActivePane, gpNew)
		gpPaneSheet = gpNew
	gpFillPickers()
	gpRestylePanes()
	return gpPaneSheet


# Bring the popped-out canvas home (W13: a project load replaces every canvas, so the old
# window must come down first).
# 让摘出的画布归位（W13：载入工程会替换全部画布，故旧窗口必须先撤下）。
func gpReturnPopoutIfAny() -> void:
	if _gpPopSheet != GPPaneLayout.GP_EMPTY:
		gpOnPopClosed()


# Detach a closing sheet's canvas from the pop-out window (the window itself stays alive and
# hidden; the pop-state is cleared by the model inside gpForgetSheet).
# 把正在关闭的图纸画布从摘出窗口中摘下（窗口本身保留并隐藏；弹窗状态由 gpForgetSheet
# 内的模型清掉）。
func gpDetachForClose(gpTabIdx: int, gpCanvas: GPCanvas2D) -> void:
	if _gpPopSheet != gpTabIdx or _gpPopWin == null or not is_instance_valid(_gpPopWin):
		return
	# D01: the closed sheet WAS the popped one — hide the window too, or it lingers.
	# D01：被关的正是已摘出的那张 —— 窗口也要随之隐藏，否则留在屏幕上。
	if gpCanvas != null and gpCanvas.get_parent() == _gpPopWin:
		_gpPopWin.remove_child(gpCanvas)
	_gpPopWin.hide()


# Keep the popped-out window's title in step with a rename (D22: every surface that mirrors
# the title must follow, and the window was the last one still showing the stale name).
# 让摘出窗口的标题跟随重命名（D22：镜像标题的每个表面都必须跟随，而窗口是最后一个仍显示
# 旧名的表面）。
func gpSyncPopoutTitle(gpTabIdx: int, gpTitle: String) -> void:
	if _gpPopSheet == gpTabIdx and _gpPopWin != null and is_instance_valid(_gpPopWin):
		_gpPopWin.title = gpTitle


# ==================== W13 multi-view layout (ADR-44) ====================
# ==================== W13 多视图布局（ADR-44）====================

# Switch the layout mode. Only the MODE persists (Settings); the pane<->sheet bindings are
# session state, rebuilt around the SAME canvas instances (ADR-44 D1: no view node is ever
# recreated by a layout switch).
# 切换布局模式。只有**模式**持久化（Settings）；窗格与图纸的绑定是会话状态，围绕**同一批**
# 画布实例重建（ADR-44 D1：切换布局绝不重建任何视图节点）。
func gpSetLayoutMode(gpMode: int) -> void:
	if not GPPaneLayout.gpIsValid(gpMode) or gpMode == gpHost.gpLayoutMode:
		return
	gpHost.gpLayoutMode = gpMode
	Settings.gpLayoutMode = gpMode
	Settings.gpSave()
	gpRebuildLayout()
	# D22: the four header buttons are a RADIO GROUP — the current mode stays visually
	# pressed so the mode is readable without text.
	# D22：头部四按钮是一组**单选** —— 当前模式保持视觉按下态，无文字也能读出模式。
	gpSyncLayoutButtons()


# Keep the layout buttons' pressed state in step with gpHost.gpLayoutMode.
# 使布局按钮的按下态与 gpHost.gpLayoutMode 保持一致。
func gpSyncLayoutButtons() -> void:
	for gpBtn in gpHost.gpLayoutButtons:
		gpBtn.set_pressed_no_signal(int(gpBtn.get_meta("gp_layout_mode", 0)) == gpHost.gpLayoutMode)


# D7 (ADR-44, 2026-11-05): the tab band belongs to the SINGLE-view workspace only. The
# multi-view workspace hides it — the pane pickers are the only navigator there — and the
# spacer keeps "+" and the right-side buttons pinned to the header's right end. The
# DECISION lives in GPPaneLayout.gpShowsTabBar (pure, headless-tested); this is only the
# assignment.
# D7（ADR-44，2026-11-05）：标签色带只属于**单视图**工作区。多视图工作区将其隐藏 ——
# 那里唯一的导航是窗格选择器 —— 撑条则把「+」与右侧按钮钉在头部右端。**判定**住在
# GPPaneLayout.gpShowsTabBar（纯函数、headless 受测）；此处只做赋值。
func gpSyncChromeForMode() -> void:
	var gpShowBar: bool = GPPaneLayout.gpShowsTabBar(gpHost.gpLayoutMode)
	gpHost.gpTabBar.visible = gpShowBar
	if _gpTabSpacer != null:
		_gpTabSpacer.visible = not gpShowBar


# Tear the old pane tree down (detaching — never freeing — the canvases) and build the new
# one around the same instances.
# 拆除旧窗格树（只**摘下**、绝不释放画布），围绕同一批实例建新的。
func gpRebuildLayout() -> void:
	var gpKeep: int = gpHost.gpActive
	for gpP in _gpPanes:
		if is_instance_valid(gpP):
			gpP.gpDetachCanvas()
	if _gpLayoutRoot != null and is_instance_valid(_gpLayoutRoot):
		for gpC in _gpLayoutRoot.get_children():
			_gpLayoutRoot.remove_child(gpC)
			gpC.queue_free()
	_gpPanes.clear()
	var gpCount: int = GPPaneLayout.gpPaneCount(gpHost.gpLayoutMode)
	# A1: resize + refill is ONE model call; the popped sheet stays excluded from the
	# pane pool (the window and a pane would fight over the same canvas).
	# A1：重排 + 回填是**一次**模型调用；已摘出图纸不进窗格池（窗口与窗格会争抢同一画布）。
	var gpLaid: Dictionary = GPViewHostModel.gpResized(_gpPaneSheets, _gpPopSheet,
		gpCount, gpKeep, gpHost.gpTabs.size())
	_gpPaneSheets = gpLaid["bindings"]
	gpBuildLayoutTree(gpHost.gpLayoutMode)
	_gpActivePane = clampi(_gpActivePane, 0, gpCount - 1)
	for gpI in range(_gpPanes.size()):
		gpAttachPane(gpI, _gpPaneSheets[gpI])
	gpSyncActiveTab()
	gpFillPickers()
	gpRestylePanes()
	# D7 (2026-11-05): the header chrome follows the workspace — called HERE (not only in
	# gpSetLayoutMode) so the mode restored from Settings at _ready also lands correctly.
	# D7（2026-11-05）：头部铬件跟随工作区 —— 在**这里**调用（而非只在 gpSetLayoutMode），
	# 使 _ready 从 Settings 恢复的模式同样落对。
	gpSyncChromeForMode()


# The pane tree per mode (ADR-44 D1: nested SPLIT containers — a GridContainer has no
# draggable dividers, which the plan requires).
# 每种模式的窗格树（ADR-44 D1：嵌套 **split** 容器 —— GridContainer 没有可拖动的分隔条，
# 而这是方案的硬要求）。
# ⚠️ The layout root is a PLAIN Control, and a plain Control does NOT manage its children's
# rects — size flags are ignored there. The TOP node of every mode must therefore anchor
# itself to the full rect, or the whole pane tree collapses to its minimum size (one
# 56×22 header strip with a dark void below): the reported "blank canvas after a layout
# switch". Deeper nodes live inside split Containers, where size flags DO work.
# ⚠️ 布局根是**普通** Control，而普通 Control **不**管理子节点矩形 —— size flags 在此被无视。
# 故每种模式的**顶层**节点必须自行锚定满矩形，否则整棵窗格树塌缩到最小尺寸（只剩一条
# 56×22 的头部细条、下方一片黑）：即用户报告的「切换布局后画布空白」。更深层节点住在
# split 容器里，size flags 在那里才生效。
func gpBuildLayoutTree(gpMode: int) -> void:
	var gpTop: Control = null
	match gpMode:
		GPPaneLayout.GP_SINGLE:
			gpTop = gpMakePane()
		GPPaneLayout.GP_SIDE:
			var gpSplit: HSplitContainer = HSplitContainer.new()
			gpSplit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			gpSplit.size_flags_vertical = Control.SIZE_EXPAND_FILL
			gpSplit.add_child(gpMakePane())
			gpSplit.add_child(gpMakePane())
			gpTop = gpSplit
		GPPaneLayout.GP_BIG2:
			# One large pane + two stacked small ones (the plan's "1 big, 2 usable small").
			# 一大窗格 + 上下两小格（方案里的「1 大 2 小可用」）。
			var gpSplit: HSplitContainer = HSplitContainer.new()
			gpSplit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			gpSplit.size_flags_vertical = Control.SIZE_EXPAND_FILL
			gpSplit.add_child(gpMakePane())
			var gpRight: VSplitContainer = VSplitContainer.new()
			gpRight.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			gpRight.size_flags_vertical = Control.SIZE_EXPAND_FILL
			gpRight.add_child(gpMakePane())
			gpRight.add_child(gpMakePane())
			gpSplit.add_child(gpRight)
			gpTop = gpSplit
		GPPaneLayout.GP_GRID:
			var gpSplit: HSplitContainer = HSplitContainer.new()
			gpSplit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			gpSplit.size_flags_vertical = Control.SIZE_EXPAND_FILL
			var gpTopHalf: VSplitContainer = VSplitContainer.new()
			var gpBottom: VSplitContainer = VSplitContainer.new()
			for gpHalf: VSplitContainer in [gpTopHalf, gpBottom]:
				gpHalf.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				gpHalf.size_flags_vertical = Control.SIZE_EXPAND_FILL
				gpHalf.add_child(gpMakePane())
				gpHalf.add_child(gpMakePane())
			gpSplit.add_child(gpTopHalf)
			gpSplit.add_child(gpBottom)
			gpTop = gpSplit
	if gpTop != null:
		_gpLayoutRoot.add_child(gpTop)
		gpTop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


# One pane, wired to the center area's handlers.
# 一个窗格，接好中间区的各处理器。
func gpMakePane() -> GPCanvasPane:
	var gpPane: GPCanvasPane = GPCanvasPane.new()
	gpPane.gpSheetPicked.connect(gpOnPanePick)
	gpPane.gpPaneFocused.connect(gpOnPaneFocused)
	gpPane.gpPopoutRequested.connect(gpPopoutPane)
	_gpPanes.append(gpPane)
	return gpPane


# Bind pane gpPaneIdx to sheet tab gpSheetIdx (GP_EMPTY = detach only). The canvas keeps its
# whole view state — reparenting must not reset a single scroll or zoom.
# 把窗格 gpPaneIdx 绑到图纸标签 gpSheetIdx（GP_EMPTY = 仅摘下）。画布保留全部视图状态 ——
# reparent 不许弄丢任何滚转或缩放。
func gpAttachPane(gpPaneIdx: int, gpSheetIdx: int) -> void:
	if gpPaneIdx < 0 or gpPaneIdx >= _gpPanes.size():
		return
	var gpCv: GPCanvas2D = gpHost.gpCanvasOfTab(gpSheetIdx)
	# D02 guard (second order): a canvas living in the pop-out window must NEVER be
	# re-parented into a pane. The bind level routes popped sheets to gpFocusPopout(),
	# so reaching here means some caller bypassed it — refuse instead of stealing
	# (add_child would auto-reparent the canvas OUT of the window).
	# D02 守卫（二阶）：住在摘出窗口里的画布**绝不**被抢进窗格。绑定层已把已摘出的图纸
	# 路由到 gpFocusPopout()，走到这里说明有调用方绕过了它 —— 拒绝而非抢夺
	#（add_child 会把画布自动 reparent **出**窗口）。
	if gpCv != null and _gpPopWin != null and is_instance_valid(_gpPopWin) \
			and gpCv.get_parent() == _gpPopWin:
		return
	var gpPane: GPCanvasPane = _gpPanes[gpPaneIdx]
	gpPane.gpAttachCanvas(gpCv)
	gpPane.gpSheetIdx = gpSheetIdx


# D05: after a SWAP (or a refill) SEVERAL panes can change content at once — re-home every
# pane from the binding table. gpAttachCanvas is idempotent for panes whose content did not
# change (same canvas = no reparent, just focus rewire).
# D05：交换（或回填）之后**多个**窗格的内容会同时变化 —— 按绑定表把每个窗格重新挂载。
# gpAttachCanvas 对内容未变的窗格是幂等的（同一画布 = 不 reparent，只重接焦点）。
func gpAttachAllPanes() -> void:
	for gpI in range(_gpPanes.size()):
		gpAttachPane(gpI, _gpPaneSheets[gpI] if gpI < _gpPaneSheets.size()
			else GPPaneLayout.GP_EMPTY)


# The canvas showing the sheet with this id — regardless of WHERE it currently lives (a pane
# or the popped-out window): the tab entry holds the SAME canvas instance either way. Used
# by the shell to reach a peer sheet's edit service (cross-sheet tag propagation).
# 显示该 id 图纸的画布 —— 无论它当前住在哪（窗格或摘出窗口）：tab 条目持有的都是**同一个**
# 画布实例。供外壳触达对端图纸的编辑服务（跨图纸编号传播）。
func gpCanvasForSheetId(gpSheetId: String) -> GPCanvas2D:
	if gpSheetId == "":
		return null
	for gpT in gpHost.gpTabs:
		if str(gpT.get("id", "")) == gpSheetId:
			return gpT.get("canvas") as GPCanvas2D
	return null


# Show sheet gpTabIdx in the ACTIVE pane (the tab bar's and gpAddTab's intent). This replaces
# the old stack-only _gpShowOnly: in every mode "switching sheets" means "rebind the active
# pane", and the uniqueness invariant empties whatever other pane showed it.
# 在**活动**窗格中显示图纸 gpTabIdx（标签栏与 gpAddTab 的意图）。它取代旧的单窗 _gpShowOnly：
# 在任何模式下「切换图纸」都意味着「重绑活动窗格」，唯一性不变量会清空其它显示它的窗格。
# Returns true when the request was CONSUMED by the pop-out route (the caller must not emit
# gpActiveChanged again — _gpFocusPopout already did); false when a normal bind happened.
# 请求被摘出路由**消费**时返回 true（调用方不得再发 gpActiveChanged —— _gpFocusPopout 已发过）；
# 发生普通绑定时返回 false。
func gpBindActivePane(gpTabIdx: int) -> bool:
	if gpTabIdx < 0 or gpTabIdx >= gpHost.gpTabs.size():
		gpHost.gpActive = -1
		return false
	# A1 (D02 as a model case): the activation decision goes through the view-host model.
	# "focus_window" means the sheet lives in the WINDOW — focus it, never rebind (a
	# bind+attach would reparent the canvas out of the window, the exact D02 bug shape).
	# EVERY activation route — tab click, DRC jump, jump-to-peer — funnels through here.
	# A1（D02 成为模型 case）：激活决策经视图宿主模型。focus_window 表示图纸住在**窗口**
	# —— 聚焦它，绝不重绑（绑定+挂载会把画布抢出窗口，正是 D02 的病灶形状）。
	# **所有**激活路径 —— 标签点击、DRC 跳转、跳转到对端 —— 都汇入此处。
	var gpAct: Dictionary = GPViewHostModel.gpActivate(_gpPaneSheets, _gpPopSheet,
		_gpActivePane, gpTabIdx)
	if gpAct["action"] == "focus_window":
		gpFocusPopout()
		return true
	_gpPaneSheets = gpAct["bindings"]
	gpAttachPane(_gpActivePane, gpTabIdx)
	gpHost.gpActive = gpTabIdx
	gpFillPickers()
	gpRestylePanes()
	return false


# A pane's canvas gained focus (ADR-44 D4): THIS pane becomes the one the docks serve. If its
# sheet differs from the current active tab, the active tab follows — the tab bar selection
# is kept in sync WITHOUT re-triggering the binding (the sheet is already where it belongs).
# 某窗格的画布获得焦点（ADR-44 D4）：**本窗格**成为侧栏服务的窗格。若其图纸与当前活动标签
# 不同，活动标签跟随 —— 标签栏选择被同步，但**不**重新触发绑定（图纸已经在它该在的地方）。
func gpOnPaneFocused(gpPane: GPCanvasPane) -> void:
	var gpIdx: int = _gpPanes.find(gpPane)
	if gpIdx < 0:
		return
	_gpActivePane = gpIdx
	gpRestylePanes()
	var gpS: int = _gpPaneSheets[gpIdx]
	if gpS != gpHost.gpActive and gpS >= 0:
		gpHost.gpActive = gpS
		gpHost.gpSyncTabBarQuietly(gpS)
		gpHost.gpEmitActiveChanged()


# A pane's picker chose a sheet: rebind THIS pane (D05: if the sheet already shows in
# another pane, the two panes SWAP contents — no pane is ever left blank; only a sheet
# shown nowhere falls back to the plain bind), and make the pane active — the user just
# aimed at it.
# 某窗格的选择器选定了图纸：重绑**本窗格**（D05：若该图纸已显示在另一窗格，两窗格
# **交换**内容 —— 任何窗格都不留白；只有无人显示的图纸才回落普通绑定），并把它设为
# 活动窗格 —— 用户刚刚瞄准了它。
func gpOnPanePick(gpPane: GPCanvasPane, gpSheetIdx: int) -> void:
	var gpIdx: int = _gpPanes.find(gpPane)
	if gpIdx < 0 or gpSheetIdx < 0:
		return
	# Picker items beyond the open tabs are CLOSED sheets: re-open the picked one first
	# (its model was kept alive precisely for this), then bind it like any open sheet.
	# 选择器中超过打开标签数的条目是**已关闭**图纸：先重开被选中的那张（其模型正是为此
	# 保留的），再像任何打开图纸一样绑定。
	if gpSheetIdx >= gpHost.gpTabs.size():
		gpSheetIdx = gpHost.gpReopenClosed(gpSheetIdx - gpHost.gpTabs.size())
		if gpSheetIdx < 0:
			return
	_gpActivePane = gpIdx
	# A1: the binding decision goes through the view-host model (window host included in
	# the uniqueness domain); the model returns the whole new state in one Dictionary.
	# A1：绑定决策经视图宿主模型（窗口宿主纳入唯一性判定域）；模型以一个 Dictionary 返回
	# 整份新状态。
	var gpPick: Dictionary = GPViewHostModel.gpBindOrSwap(_gpPaneSheets, _gpPopSheet,
		gpIdx, gpSheetIdx)
	_gpPaneSheets = gpPick["bindings"]
	# D05: a swap changes BOTH panes — re-home every pane from the binding table.
	# D05：交换会同时改变**两个**窗格 —— 按绑定表重挂载每个窗格。
	gpAttachAllPanes()
	gpHost.gpActive = gpSheetIdx
	gpHost.gpSyncTabBarQuietly(gpSheetIdx)
	gpFillPickers()
	gpRestylePanes()
	gpHost.gpEmitActiveChanged()


# Keep the ACTIVE TAB in step with the active pane's sheet (called from the layout engine).
# 让**活动标签**跟随活动窗格的图纸（由布局引擎调用）。
func gpSyncActiveTab() -> void:
	var gpS: int = _gpPaneSheets[_gpActivePane] if _gpActivePane < _gpPaneSheets.size() \
		else GPPaneLayout.GP_EMPTY
	var gpOld: int = gpHost.gpActive
	gpHost.gpActive = gpS
	if gpS >= 0 and gpHost.gpTabBar.current_tab != gpS:
		gpHost.gpSyncTabBarQuietly(gpS)
	# D04: a layout switch can silently rewrite gpHost.gpActive — the docks (inspector, toolbar,
	# menus) follow gpActiveChanged, so a silent change would leave them editing a sheet
	# that is no longer visible. Emit exactly when the active sheet actually moved.
	# D04：切换布局会静默改写 gpHost.gpActive —— 侧栏（属性面板/工具栏/菜单）跟随
	# gpActiveChanged，不发信号它们就会继续编辑一张已经不可见的图纸。活动页确实移动时
	# 恰好发一次。
	if gpHost.gpActive != gpOld:
		gpHost.gpEmitActiveChanged()


# Accent underline on the active pane only. D22 also drives here: single-view hides the
# pane header (the tab bar duplicates it), and the pop-out button greys out while a canvas
# is already popped out (the second press used to die silently).
# 仅活动窗格佩戴 accent 底线。D22 也经此驱动：单视图隐藏窗格头部（标签栏与之重复），
# 已有画布被摘出时摘出按钮置灰（第二次按下此前会静默失效）。
func gpRestylePanes() -> void:
	for gpI in range(_gpPanes.size()):
		_gpPanes[gpI].gpActive = (gpI == _gpActivePane)
		_gpPanes[gpI].gpSetChromeVisible(_gpPanes.size() > 1)
		var gpPop: bool = _gpPopSheet != GPPaneLayout.GP_EMPTY
		_gpPanes[gpI].gpPopBtn.disabled = gpPop
		_gpPanes[gpI].gpPopBtn.tooltip_text = I18n.gpTr(
			"center.popout_already" if gpPop else "center.popout_tip")


# The picker of every pane: all sheets, own entry selected, entries held by OTHER panes (or
# living in the pop-out window) disabled — the D2 invariant made visible.
# 每个窗格的选择器：列出全部图纸，选中自己的，被**其它**窗格占用（或已在摘出窗口中）的
# 条目禁用 —— 让 D2 不变量可见。
func gpFillPickers() -> void:
	for gpI in range(_gpPanes.size()):
		var gpPane: GPCanvasPane = _gpPanes[gpI]
		gpPane.gpPick.clear()
		var gpSel: int = -1
		for gpS in range(gpHost.gpTabs.size()):
			# D22: the picker caption goes through the SAME title builder as the tab bar —
			# "图号 名称", and follows renames via _gpCommitRename's refresh.
			# D22：选择器标题走与标签栏**同一个**标题构造器 —— 「图号 名称」，并经
			# _gpCommitRename 的刷新跟随重命名。
			var gpTitle: String = gpHost.gpTabTitleOf(gpHost.gpTabs[gpS].get("sheet") as GPSheet)
			gpPane.gpPick.add_item(gpTitle)
			if gpS == gpPane.gpSheetIdx:
				gpSel = gpS
			# Another pane's sheet (or the popped-out one) is not bindable here.
			# 其它窗格的图纸（或已摘出的那张）在此不可绑定。
			if _gpPaneSheets.has(gpS) and gpS != gpPane.gpSheetIdx:
				gpPane.gpPick.set_item_disabled(gpPane.gpPick.item_count - 1, true)
			elif gpS == _gpPopSheet:
				gpPane.gpPick.set_item_disabled(gpPane.gpPick.item_count - 1, true)
		# Closed sheets follow the open ones: picking one RE-OPENS it (hide ≠ delete,
		# user feedback 2026-11-04). They are never disabled — every pane may take one.
		# 已关闭图纸跟在打开图纸之后：选中即**重开**（隐藏 ≠ 删除，用户反馈
		# 2026-11-04）。它们永不禁用 —— 任何窗格都可以认领。
		for gpC in range(gpHost.gpClosedSheetRecords().size()):
			var gpClosed: Dictionary = gpHost.gpClosedSheetRecords()[gpC]
			var gpSheet: GPSheet = gpClosed.get("sheet") as GPSheet
			gpPane.gpPick.add_item(gpHost.gpTabTitleOf(gpSheet))
		if gpSel >= 0:
			gpPane.gpPick.select(gpSel)


# A4 (W12 closure plan §4.4): the canvas under a SCREEN point, for cross-host gestures
# (W13-S8 drag-to-connect). The popped-out window counts too — it is as much a view of a
# sheet as any pane, and with gpContainsScreenPoint it now actually MATCHES (the old
# get_global_rect() compare silently missed every pop-out hit: D12).
# A4（W12 收口方案 §4.4）：屏幕点下的画布，供跨宿主手势（W13-S8 拖拽连线）使用。摘出窗口
# 同样算数 —— 它与任何窗格一样是某张图纸的一个视图，且经 gpContainsScreenPoint 现在**真正
# 能命中**（旧的 get_global_rect() 直接比较会静默漏掉所有弹窗命中：D12）。
func gpCanvasAtScreenPoint(gpScreen: Vector2) -> GPCanvas2D:
	for gpP in _gpPanes:
		var gpCv: GPCanvas2D = gpP.gpCanvas()
		if gpCv != null and gpCv.gpContainsScreenPoint(gpScreen):
			return gpCv
	if _gpPopWin != null and is_instance_valid(_gpPopWin) and _gpPopSheet >= 0:
		var gpCv: GPCanvas2D = gpHost.gpCanvasOfTab(_gpPopSheet)
		if gpCv != null and gpCv.gpContainsScreenPoint(gpScreen):
			return gpCv
	return null


# D18 (user feedback 2026-11-04): whether a sheet is VISIBLE anywhere — a pane or the
# popped-out window. Unknown sheet ids count as invisible (the caller opens nothing).
# D18（用户反馈 2026-11-04）：某图纸是否**正在任何视图**显示 —— 窗格或摘出窗口。未知 id
# 算不可见（调用方不会打开任何东西）。
func gpSheetVisible(gpSheetId: String) -> bool:
	for gpI in range(gpHost.gpTabs.size()):
		var gpSheet: GPSheet = gpHost.gpTabs[gpI].get("sheet") as GPSheet
		if gpSheet == null or gpSheet.gpId != gpSheetId:
			continue
		if gpI == _gpPopSheet:
			return true
		return _gpPaneSheets.has(gpI)
	return false


# D18: open a sheet (by id) in the FIRST EMPTY pane — the one-click "see what just happened
# on the other sheet" answer after a cross-sheet link is created. Returns false when there
# is no empty pane (or the sheet is the popped-out one, which no pane may take).
# D18：把图纸（按 id）打开进**第一个空窗格** —— 跨图纸连接创建后「看看对端发生了什么」的
# 一键答案。无空窗格（或该图纸已被摘出、窗格不得争抢）时返回 false。
func gpOpenSheetInEmptyPane(gpSheetId: String) -> bool:
	# A CLOSED sheet can be answered too: re-open it first, then bind like any open sheet.
	# 已**关闭**的图纸同样要能响应：先重开，再像任何打开图纸一样绑定。
	for gpC in range(gpHost.gpClosedSheetRecords().size()):
		if str(gpHost.gpClosedSheetRecords()[gpC].get("id", "")) == gpSheetId:
			var gpNew: int = gpHost.gpReopenClosed(gpC)
			if gpNew < 0:
				return false
			var gpSlot: int = _gpPaneSheets.find(GPPaneLayout.GP_EMPTY)
			if gpSlot < 0:
				return true  # re-opened at least; no empty pane to bind it into
			_gpPaneSheets = GPPaneLayout.gpBind(_gpPaneSheets, gpSlot, gpNew)
			gpAttachPane(gpSlot, gpNew)
			gpFillPickers()
			gpRestylePanes()
			return true
	for gpI in range(gpHost.gpTabs.size()):
		var gpSheet: GPSheet = gpHost.gpTabs[gpI].get("sheet") as GPSheet
		if gpSheet == null or gpSheet.gpId != gpSheetId:
			continue
		var gpSlot: int = _gpPaneSheets.find(GPPaneLayout.GP_EMPTY)
		if gpSlot < 0:
			return false
		# A1: the popped sheet is refused through the model's pre-flight check (no pane
		# may take what the window already hosts).
		# A1：已摘出图纸经模型预检拒绝（窗口已持有的东西窗格不得争抢）。
		if GPViewHostModel.gpCanBind(_gpPaneSheets, _gpPopSheet, gpSlot, gpI) != "":
			return false
		_gpPaneSheets = GPPaneLayout.gpBind(_gpPaneSheets, gpSlot, gpI)
		gpAttachPane(gpSlot, gpI)
		gpFillPickers()
		gpRestylePanes()
		return true
	return false


# D25 (ADR-46, 2026-11-05): after a cross-sheet link is created, make the PEER sheet
# visible and put the FOCUS there — the user must see the twin they just minted. The
# DECISION (which pane) lives in GPPaneLayout.gpRevealPane (pure); this is only the
# plumbing: mode switch, bind, attach, focus. A closed sheet re-opens first; the popped-out
# sheet counts as visible and focuses its window (A1: a pane never fights the window).
# D25（ADR-46，2026-11-05）：跨图纸连接创建后让**对端图纸**可见并把**焦点**放过去 ——
# 用户必须立刻看到刚铸出的孪生体。**判定**（选哪个窗格）住在 GPPaneLayout.gpRevealPane
#（纯函数）；此处只是管线：模式切换、绑定、挂载、聚焦。已关闭图纸先重开；已摘出图纸
# 视为可见并聚焦其窗口（A1：窗格绝不与窗口争抢画布）。
func gpRevealPeerSheet(gpSheetId: String) -> bool:
	var gpTab: int = -1
	for gpI in range(gpHost.gpTabs.size()):
		var gpSheet: GPSheet = gpHost.gpTabs[gpI].get("sheet") as GPSheet
		if gpSheet != null and gpSheet.gpId == gpSheetId:
			gpTab = gpI
			break
	if gpTab < 0:
		for gpC in range(gpHost.gpClosedSheetRecords().size()):
			if str(gpHost.gpClosedSheetRecords()[gpC].get("id", "")) == gpSheetId:
				gpTab = gpHost.gpReopenClosed(gpC)
				break
	if gpTab < 0:
		return false
	if gpTab == _gpPopSheet:
		gpFocusPopout()
		return true
	if gpHost.gpLayoutMode == GPPaneLayout.GP_SINGLE:
		# User decision: single view becomes SIDE-BY-SIDE (mode 2, fixed) — pane 0 keeps
		# the source sheet (gpResized's gpKeep carries the active tab over) and pane 1
		# receives the peer. The mode change itself saves Settings and rebuilds the panes.
		# 用户拍板：单视图切**左右二分**（模式 2，固定）—— 窗格 0 保持源图纸（gpResized
		# 的 gpKeep 把活动标签带过去），窗格 1 接收对端。模式切换本身会存 Settings 并重建窗格。
		gpSetLayoutMode(GPPaneLayout.GP_SIDE)
		if gpTab == gpHost.gpActive:
			gpFocusPaneAt(0)
			return true
		_gpPaneSheets = GPPaneLayout.gpBind(_gpPaneSheets, 1, gpTab)
		gpAttachPane(1, gpTab)
		gpFillPickers()
		gpRestylePanes()
		gpFocusPaneAt(1)
		return true
	# Multi-view: the pure decision, then the plumbing. ① lands here with no rebind at all.
	# 多视图：纯判定，然后是管线。情形 ① 走到这里完全不用重绑。
	var gpPane: int = GPPaneLayout.gpRevealPane(_gpPaneSheets, _gpActivePane, gpTab)
	if gpPane < 0:
		return false
	if _gpPaneSheets[gpPane] != gpTab:
		# ②/③: bind (the model's pre-flight keeps the popped sheet out of reach) — via
		# gpBindOrSwap so ③ displaces nothing into a blank pane.
		# ②/③：绑定（模型预检保证已摘出图纸够不着）—— 经 gpBindOrSwap 使 ③ 顶走的图纸
		# 不落成空白窗格。
		var gpPick: Dictionary = GPViewHostModel.gpBindOrSwap(_gpPaneSheets, _gpPopSheet,
			gpPane, gpTab)
		_gpPaneSheets = gpPick["bindings"]
	# Idempotent re-home — ① must not TRUST the binding table: a pane whose slot says
	# "shown" but whose canvas was physically detached elsewhere would stay a placeholder
	# forever. Re-homing every pane is a no-op for the ones already correct (D05 contract).
	# 幂等重挂 —— ① **不得信任**绑定表：槽位写着「已显示」但画布在别处被物理摘下的窗格
	# 会永远是占位符。整表重挂对本来正确的窗格是空转（D05 契约）。
	gpAttachAllPanes()
	gpFillPickers()
	gpRestylePanes()
	gpFocusPaneAt(gpPane)
	return true


# D25: make pane gpPaneIdx the ACTIVE pane — real keyboard focus when the canvas can take
# it (the pane's gpPaneFocused then re-enters the same state path), plus the DIRECT emit so
# the focus lands even where a Control focus chain cannot reach (freshly rebuilt panes,
# headless probes). The emit is idempotent: gpOnPaneFocused only syncs state.
# D25：使窗格 gpPaneIdx 成为**活动**窗格 —— 画布能接键盘焦点时给真焦点（窗格的
# gpPaneFocused 随后走同一条状态路径），并**直接**发射使焦点在控件焦点链够不到的地方
#（刚重建的窗格、headless 探针）也能落地。发射是幂等的：gpOnPaneFocused 只做状态同步。
func gpFocusPaneAt(gpIdx: int) -> void:
	if gpIdx < 0 or gpIdx >= _gpPanes.size():
		return
	var gpPane: GPCanvasPane = _gpPanes[gpIdx]
	var gpCv: GPCanvas2D = gpPane.gpCanvas()
	if gpCv != null and gpCv.is_inside_tree() and gpCv.focus_mode != Control.FOCUS_NONE:
		gpCv.grab_focus()
	gpPane.gpEmitFocused()


# D22: menu entries for pop-out / return — the pop-out button greys out while a window is
# open, and single view hides the pane header, so the menu is the always-available entry.
# D22：摘出 / 归位的菜单入口 —— 窗口开着时摘出按钮置灰、单视图隐藏窗格头部，
# 菜单是**永远可用**的入口。
func gpPopoutActive() -> void:
	if _gpActivePane >= 0 and _gpActivePane < _gpPanes.size():
		gpPopoutPane(_gpPanes[_gpActivePane])


func gpReturnPopout() -> void:
	if _gpPopSheet != GPPaneLayout.GP_EMPTY:
		gpOnPopClosed()


# ---- pop-out (W13-S7, ADR-44 D3: EMBEDDED window — one code path on every platform) ----
# ---- 摘出（W13-S7，ADR-44 D3：**嵌入式**窗口 —— 所有平台同一条代码路径）----

# Pop the pane's canvas out into an embedded Window. The pane goes empty (the picker stays
# honest by disabling the popped sheet); closing the window returns the canvas HERE first.
# 把窗格画布摘出到嵌入式 Window。窗格变空（选择器禁用已摘出的图纸以保持诚实）；
# 关闭窗口时画布优先归位**此处**。
func gpPopoutPane(gpPane: GPCanvasPane) -> void:
	var gpIdx: int = _gpPanes.find(gpPane)
	if gpIdx < 0 or _gpPopSheet != GPPaneLayout.GP_EMPTY:
		return
	# A1: the pop-out decision is a model case — the sheet moves to the WINDOW host and
	# the pane empties in the same pure step.
	# A1：摘出决策是模型 case —— 图纸移入**窗口**宿主、窗格清空，同一步纯函数完成。
	var gpPop: Dictionary = GPViewHostModel.gpPopOut(_gpPaneSheets, gpIdx)
	var gpSheetIdx: int = gpPop["poppedSheet"]
	if gpSheetIdx < 0:
		return
	var gpCv: GPCanvas2D = gpPane.gpDetachCanvas()
	if gpCv == null:
		return
	_gpPaneSheets = gpPop["bindings"]
	_gpPopSheet = gpSheetIdx
	_gpPopPane = gpIdx
	gpPane.gpSheetIdx = GPPaneLayout.GP_EMPTY
	if _gpPopWin == null or not is_instance_valid(_gpPopWin):
		_gpPopWin = Window.new()
		# The window hosts ONLY the canvas (ADR-44 D3): no menus, no docks — the main window
		# keeps every tool and all context.
		# 窗口只承载画布（ADR-44 D3）：无菜单、无停靠栏 —— 主窗保留全部工具与上下文。
		_gpPopWin.close_requested.connect(gpOnPopClosed)
		_gpPopWin.min_size = Vector2i(480, 320)
		gpHost.add_child(_gpPopWin)
	_gpPopWin.title = gpHost.gpTabTitleOf(gpHost.gpTabs[gpSheetIdx].get("sheet") as GPSheet)
	_gpPopWin.add_child(gpCv)
	gpCv.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# A click inside the popup must still make its sheet the ACTIVE one (the docks serve it),
	# even though the canvas no longer sits in a pane.
	# 弹窗内点击仍须使其图纸成为**活动**图纸（侧栏服务它），尽管画布已不在窗格中。
	if not gpCv.focus_entered.is_connected(gpOnPopFocused):
		gpCv.focus_entered.connect(gpOnPopFocused)
	_gpPopWin.popup_centered(Vector2i(960, 640))
	gpFillPickers()


# B1/D02: THE single "focus the popped-out sheet" path — the window is raised, the sheet
# becomes the active tab (NO rebind: the canvas lives in the window, not in a pane). Both
# the canvas focus signal and the programmatic activation routes land here, so the
# "focus popup" semantics can never be written twice.
# B1/D02：**唯一**的「聚焦已摘出图纸」路径 —— 窗口置顶，该图纸成为活动标签（**不**重绑：
# 画布住在窗口里，不在窗格中）。画布焦点信号与程序性激活路径都落到这里，「聚焦弹窗」
# 的语义不可能被写第二遍。
func gpFocusPopout() -> void:
	if _gpPopSheet < 0 or _gpPopSheet >= gpHost.gpTabs.size():
		return
	if _gpPopWin != null and is_instance_valid(_gpPopWin):
		if not _gpPopWin.visible:
			# Defensive: a hidden window with a live pop state is the D01 bug shape —
			# recover by showing it instead of leaving the sheet invisible.
			# 防御：隐藏着的窗口却带着活弹窗状态正是 D01 的病灶形状 —— 重新显示以自愈，
			# 而不是让图纸不可见。
			_gpPopWin.show()
		_gpPopWin.move_to_foreground()
	var gpOld: int = gpHost.gpActive
	gpHost.gpActive = _gpPopSheet
	if gpHost.gpActive != gpOld:
		gpHost.gpSyncTabBarQuietly(_gpPopSheet)
		gpHost.gpEmitActiveChanged()


# The popped-out canvas gained focus: route through the SINGLE popout-focus path (B1).
# 被摘出的画布获得焦点：经**唯一**的弹窗聚焦路径转发（B1）。
func gpOnPopFocused() -> void:
	gpFocusPopout()


# The pop-out window closed: return the canvas to its preferential pane (the one that popped
# it; if the layout changed meanwhile, the first pane that can take it). The sheet is NOT
# shown anywhere else in the meantime, so the bind cannot violate D2.
# 摘出窗口被关闭：画布归位到优先窗格（摘出它的那个；期间布局若变过，则退而求第一个能收的
# 窗格）。期间该图纸未在别处显示，故绑定不可能违反 D2。
func gpOnPopClosed() -> void:
	if _gpPopSheet == GPPaneLayout.GP_EMPTY:
		return
	var gpCv: GPCanvas2D = gpHost.gpCanvasOfTab(_gpPopSheet)
	var gpSheetIdx: int = _gpPopSheet
	if _gpPopWin != null and is_instance_valid(_gpPopWin) and gpCv != null \
			and gpCv.get_parent() == _gpPopWin:
		_gpPopWin.remove_child(gpCv)
	# The focus route back into the popup handler must die with the popup state.
	# 指回弹窗处理器的焦点路由必须随弹窗状态一同消亡。
	if gpCv != null and gpCv.focus_entered.is_connected(gpOnPopFocused):
		gpCv.focus_entered.disconnect(gpOnPopFocused)
	_gpPopSheet = GPPaneLayout.GP_EMPTY
	if gpCv == null:
		gpFillPickers()
		return
	var gpHome: int = _gpPopPane if _gpPopPane < _gpPanes.size() else 0
	# A1: the return is ONE model call — swap-or-bind into the home pane (D05 symmetry)
	# plus the refill, with the window slot cleared as part of the same decision.
	# A1：归位是**一次**模型调用 —— 交换或绑定进优先窗格（D05 对称性）加回填，窗口槽位的
	# 清空并入同一决策。
	var gpBack: Dictionary = GPViewHostModel.gpReturn(_gpPaneSheets, gpSheetIdx, gpHome,
		gpHost.gpTabs.size())
	_gpPaneSheets = gpBack["bindings"]
	_gpPopSheet = gpBack["popSheet"]
	# D05: swap-or-bind plus refill can move SEVERAL panes — re-home them all.
	# D05：交换或回填可能同时移动**多个**窗格 —— 全部重挂载。
	gpAttachAllPanes()
	if _gpActivePane == gpHome and gpHost.gpActive != gpSheetIdx:
		gpHost.gpActive = gpSheetIdx
		gpHost.gpSyncTabBarQuietly(gpSheetIdx)
		gpHost.gpEmitActiveChanged()
	gpFillPickers()
	gpRestylePanes()
	# D01: close_requested does NOT close the window automatically (Godot 4.7 docs) —
	# without an explicit hide() the window lingers as an empty shell the user can never
	# dismiss (the reported "关不掉的空窗").
	# D01：close_requested 不会自动关窗（Godot 4.7 文档）—— 不显式 hide() 窗口就以空壳
	# 形式留在屏幕上且永远关不掉（即报告的「关不掉的空窗」）。
	if _gpPopWin != null and is_instance_valid(_gpPopWin):
		_gpPopWin.hide()


