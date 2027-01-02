class_name GPHudCoordinator
extends Node
# Copyright © 2026 Jonson Wang
# The HUD coordinator (2026-12-29, W20 轨道2): OWNS the HUD mode. It SELF-ASSEMBLES from
# _ready (host = parent): builds the chrome over the classic shell (reparenting the left
# dock / inspector tabs / status bar into floating surfaces — object references stay, so
# every wire built at assembly keeps working), hides the classic chrome rows, routes every
# corner action through the ONE dispatch funnel (gpMenuCoord.gpOnMenu), binds the
# selection bus of every sheet, and drives the property panel's auto slide-in/out.
# HUD 协调者（2026-12-29，W20 轨道2）：HUD 模式的**所有者**。自 _ready 起**自装配**
#（宿主 = 父节点）：在经典外壳之上构建 chrome（把左栏 / 属性标签页 / 状态栏**重挂载**
# 为浮层 —— 对象引用不变，装配期接好的每条连线继续生效），隐藏经典 chrome 行；每枚角标
# 动作都经**同一**分发漏斗（gpMenuCoord.gpOnMenu）路由；绑定每张图纸的选中总线；
# 并按选中驱动属性面板自动滑入 / 滑出。
#
# MODE CONTRACT / 模式契约：HUD is the default (Settings.gpHudMode). `false` keeps the
# classic layout for the whole session — an assembly-time switch, not a runtime toggle,
# so the keyboard paths never have two owners at once.
# 模式契约：HUD 为默认（Settings.gpHudMode）。`false` 让整个会话保留经典布局 ——
# 装配期开关、非运行期切换，键盘路径永不存在双持有者。
#
# SEAMS / 缝口：the only things the ROOT hands over are ONE add_child and the backpack
# toggle as a narrow Callable (same pattern as GPCrossSheetController.gpStateSink) — the
# backpack is root-private furniture and must NOT leak into the shell contract.
# 根类只交出两样：一次 add_child，与一个窄 Callable 形式的背包切换
#（与 GPCrossSheetController.gpStateSink 同款）—— 背包是根类私有的陈设，不得渗入外壳契约。
#
# ADR-47: new feature → new file; the frozen main.tscn and the budget-frozen root stay lean.
# ADR-47：新功能落新文件；固化的 main.tscn 与预算冻结的根类保持精简。
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# The host shell (narrow contract type — undeclared reaches are gate-5 parse errors).
# 宿主外壳（窄契约类型 —— 未声明的伸手在门 5 即解析错误）。
var gpHost: GPShellHost = null

# The backpack toggle seam: injected by the ROOT as Callable(self, "gpToggleBackpack").
# 背包切换缝口：由根类以 Callable(self, "gpToggleBackpack") 注入。
var gpBagToggle: Callable = Callable()

# The HUD chrome view. / HUD chrome 视图。
var gpChrome: GPHudChrome = null

# The ☰ menu overlay. / ☰ 菜单层。
var gpOverlay: GPHudMenuOverlay = null

# Whether HUD assembly actually happened (false when gpHudMode was off).
# HUD 装配是否真的发生（gpHudMode 关闭时为 false）。
var gpActive: bool = false

# The first-run intro card (created hidden; shown only when intro_seen is unset).
# 首跑引导卡（创建即隐藏；仅在 intro_seen 未置位时显示）。
var gpIntro: GPHudIntroCard = null

# Interactive tutorial (stage 1 MVP, design §3): controller + overlay, created on demand.
# 交互式教程（阶段1 MVP，方案 §3）：控制器 + 浮层，按需创建。
var gpTutorial: GPTutorialController = null
var gpTutOverlay: GPTutorialOverlay = null

# M-key all-sheets overview map (created on first press). / M 键全图纸概览地图（首次按下创建）。
var gpSheetMap: GPHudSheetMap = null

# Drawing-readiness mini bar in the status strip (phase 5 increment 1) + its recompute
# state: last ratio for the completion state-flip, and the 300ms debounce flag.
# 状态条内的图纸就绪度迷你条（阶段5 增量1）及其重算状态：完成状态翻转用的上次比例，
# 与 300ms 防抖标记。
var gpReadiness: GPHudReadiness = null
var _gpLastRatio: float = -1.0
var _gpReadinessArmed: bool = false

# Increment 2 — new-edge glow tracking: the LAST graph observed and its edge-id set.
# First sight of a graph (startup / load / sheet switch) arms the set WITHOUT flashing —
# only an edge ADDED to an already-observed sheet sweeps.
# 增量2 —— 新边微光追踪：上次观察的图与其边 id 集。首次见到某图（启动 / 载入 / 切图）
# 只建档**不闪光** —— 只有向已观察图纸**新增**的边才扫光。
var _gpLastGraph: GPPIDGraph = null
var _gpPrevEdgeIds: Dictionary = {}
# Pending creation sweeps: edge id -> retries left. The edge VIEW does not exist in the frame
# its edge enters the graph (the binder materializes views on the NEXT dirty-flag pass), so the
# flash arm must retry a few frames — bounded, or a never-materialized edge would spin forever.
# 待扫光队列：边 id -> 剩余重试次数。边进入图的那一帧其**视图**尚不存在（绑定器在下一轮
# 脏标记处理时才物化视图），故上膛须逐帧重试——有界，否则永不物化的边会无限空转。
const GP_FLASH_RETRIES: int = 30
var _gpPendingFlash: Dictionary = {}


# Self-assembly. The host's _ready has already fetched the static nodes and created the
# first sheet by the time this child node enters (children added mid-_ready get their
# _ready immediately), so gpCenter exists AND the first canvas already fired canvas-ready
# — bind the signal AND the live canvas explicitly.
# 自装配。本子节点入树时（宿主 _ready 执行中、子节点 _ready 立即触发），宿主已取完静态
# 节点并建好首张图纸 —— gpCenter 已存在**且**首画布已发过 canvas-ready，
# 故既接信号、也显式绑当前画布。
func _ready() -> void:
	var gpOwner: Node = get_parent()
	if gpOwner == null or not (gpOwner is GPShellHost):
		return
	gpHost = gpOwner as GPShellHost
	var gpSettings: Object = get_node_or_null("/root/Settings")
	if gpSettings != null and not bool(gpSettings.gpHudMode):
		return
	gpActive = true
	# ---- chrome over the shell: reparent the docks / tabs / status into floating surfaces
	# ---- chrome 覆于外壳：把左栏 / 标签页 / 状态栏重挂载为浮层
	gpChrome = GPHudChrome.new()
	gpChrome.name = "HudChrome"
	gpHost.add_child(gpChrome)
	var gpStatusBar: Control = gpHost.gpSelLabel.get_parent() as Control
	gpChrome.gpBuild(gpStatusBar, gpHost.gpLeftDock)
	gpChrome.gpPropPanel.gpAttachTabs(gpHost.gpTabs)
	# Game-inventory look for the palette: square framed slots + bigger thumbnails.
	# The palette ITEM class is budget-frozen, so the restyle lives in the grid (slot mode)
	# plus one public var per item (thumbnail size) — done here, HUD-mode only.
	# 图元库的游戏背包观感：方形带框槽格 + 更大缩略图。条目类预算冻结，故改观感落网格
	#（槽格模式）+ 每条目一个公开变量（缩略图尺寸）—— 在此执行，仅 HUD 模式。
	_gpApplyBagStyle()
	# ---- hide the classic rows (the nodes STAY in the tree for a possible HUD-off revert)
	# ---- 隐藏经典行（节点**留在树中**，以便将来 HUD 关闭时的还原）
	gpHost.gpMenuBar.visible = false
	gpHost.gpQuickBar.visible = false
	var gpRightDock: Node = gpHost.gpBodySplit.get_node_or_null("RightDock")
	if gpRightDock != null:
		# The tabs were reparented OUT of RightDock; hide the now-empty box so the
		# splitter lays out only the canvas.
		# 标签页已被重挂载出 RightDock；隐藏变空的盒子，分隔器只剩画布一栏。
		(gpRightDock as Control).visible = false
	if gpHost.gpCenter.gpFullBtn != null:
		# The classic fullscreen toggle hides the docks — meaningless once they live in
		# HUD slide panels (and it would hide the palette INSIDE its panel).
		# 经典全屏按钮会隐藏双栏 —— 双栏住进 HUD 滑入面板后语义已失（且会把调色板藏进
		# 它自己的面板里）。
		gpHost.gpCenter.gpFullBtn.visible = false
	# The header's four layout buttons are REDUNDANT in HUD mode: the corner "views" dropdown
	# carries the same layout ids. Hide the row so the top-right HUD cluster owns the corner.
	# 头部四布局按钮在 HUD 模式下**冗余**：角部「视图▾」下拉携带同一批布局 id。隐藏该行，
	# 让右上 HUD 簇独占角落。
	var gpLayBtns: Array[Button] = gpHost.gpCenter.gpLayoutButtons
	if not gpLayBtns.is_empty() and gpLayBtns[0] != null:
		var gpRow: Control = gpLayBtns[0].get_parent() as Control
		if gpRow != null:
			gpRow.visible = false
	# ---- sheet-tab affordance (2027-01-02: the band must LOOK operable — switch by
	# ---- click, rename by double-click, "+" adds a sheet; today it reads as decoration).
	# ---- 图纸栏可供性（2027-01-02：色带要**看起来**可操作 —— 点击切换 / 双击重命名 /
	# ---- 「+」新建；当前观感像装饰）。
	gpHost.gpCenter.gpTabBar.tooltip_text = I18n.gpTr("hud.tabbar_tip")
	for gpN: Node in gpHost.gpCenter.find_children("", "Button", true, false):
		var gpB: Button = gpN as Button
		if gpB != null and gpB.icon != null and gpB.icon.resource_path.ends_with("plus.svg"):
			# The "+" IS the add-sheet entry: enlarge it so it reads as a real button.
			# 「+」即新建图纸入口：放大到一眼读出按钮语义。
			gpB.custom_minimum_size = Vector2(30.0, 26.0)
	# ---- wire the corner actions into the ONE funnel
	# ---- 角部动作接入**同一条**漏斗
	gpChrome.gpHudAction.connect(_gpOnHudAction)
	gpChrome.gpMenuRequested.connect(_gpOpenMenuOverlay)
	# Real entry actions double as the intro-card dismissal (acting IS the tutorial).
	# 真实入口动作同时兼任引导卡的关闭（行动本身就是教程）。
	gpChrome.gpPaletteRequested.connect(func() -> void:
		_gpDismissIntro()
		gpHost.gpMenuCoord.gpToggleCommandPalette())
	if gpBagToggle.is_valid():
		gpChrome.gpBagRequested.connect(func() -> void:
			_gpDismissIntro()
			gpBagToggle.call())
	# 项目 button (merged into the action bar): relay to the boot root's manager swap,
	# which owns the unsaved-work confirmation. / 动作条里的「项目」按钮：中继给 boot root
	# 的换屏入口（未保存确认住在那里）。
	gpChrome.gpManagerRequested.connect(func() -> void:
		var gpBoot: GPBootRoot = gpHost.get_tree().get_first_node_in_group("gp_boot_root") as GPBootRoot
		if gpBoot != null:
			gpBoot.gpShowManager())
	gpChrome.gpWorkbenchToggled.connect(_gpOnWorkbenchToggled)
	# M-key sheet map: lazily created on first press (see _gpEnsureSheetMap).
	# M 键图纸地图：首次按下时惰性创建（见 _gpEnsureSheetMap）。
	gpChrome.gpSheetMapRequested.connect(_gpOnSheetMapRequested)
	# ---- the ☰ menu overlay (ADR-48: created hidden, close_requested connected NOW)
	# ---- ☰ 菜单层（ADR-48：创建即隐藏，close_requested **立即**连接）
	gpOverlay = GPHudMenuOverlay.new()
	gpOverlay.gpBuild()
	gpHost.add_child(gpOverlay)
	gpOverlay.close_requested.connect(gpOverlay.hide)
	gpOverlay.gpActionPicked.connect(gpHost.gpMenuCoord.gpOnMenu)
	gpOverlay.gpEditOpening.connect(_gpRefreshOverlayEditMenu)
	# ---- the first-run intro card (built into the chrome, owned here)
	# ---- 首跑引导卡（建入 chrome，归此所有）
	gpIntro = GPHudIntroCard.new()
	gpChrome.add_child(gpIntro)
	gpIntro.gpStartPressed.connect(_gpDismissIntro)
	# ---- drawing readiness (phase 5 inc 1): mini bar parks in the status strip, first
	# ---- sheet evaluated immediately so the bar is never blank at startup.
	# ---- 图纸就绪度（阶段5 增量1）：迷你条停入状态条，首张图纸**立即**评估，
	# ---- 启动时进度条不留空。
	gpReadiness = GPHudReadiness.new()
	gpChrome.gpStatusBox.add_child(gpReadiness)
	var gpUi: Dictionary = (get_node("/root/Settings") as Object).gpHudUi as Dictionary
	if not bool(gpUi.get("intro_seen", false)):
		gpIntro.visible = true
	# The intro card's PRIMARY path is the interactive tutorial (design §3).
	# 引导卡的**主**路径即交互式教程（方案 §3）。
	gpIntro.gpTutorialPressed.connect(_gpStartTutorial)
	# ---- selection bus: every FUTURE sheet via the signal, the FIRST sheet explicitly
	# ---- 选中总线：未来图纸走信号，首张图纸显式绑
	gpHost.gpCenter.gpOnCanvasReady.connect(gpBindCanvas)
	var gpFirst: GPCanvas2D = gpHost.gpActiveCanvas()
	if gpFirst != null:
		gpBindCanvas(gpFirst)
		_gpOnGraphChanged(gpFirst.gpGraph)
	# Stage 1 MVP tutorial: auto-RESUME only a mid-way run (断点续学); a fresh or skipped
	# state waits for an explicit entry (intro card / ☰ help menu).
	# 阶段1 MVP 教程：只自动**续学**进行到一半的运行；全新或已跳过状态等待显式入口
	#（引导卡 / ☰ 帮助菜单）。
	_gpResumeTutorialIfPending()
	# ---- DRC all-green → readiness pulse (may not exist yet — retry deferred).
	# ---- DRC 全绿 → 就绪度脉冲（可能尚未构建——延迟重试一次）。
	_gpConnectDrc.call_deferred()


# Bind a sheet's selection bus to the property panel's auto slide.
# 把图纸的选中总线接到属性面板的自动滑入/滑出。
func gpBindCanvas(gpCanvas: GPCanvas2D) -> void:
	if not gpActive or gpCanvas == null:
		return
	var gpBus: GPEventBus = gpCanvas.gpEvents
	if not gpBus.gpSelectionChanged.is_connected(_gpOnSelectionChanged):
		gpBus.gpSelectionChanged.connect(_gpOnSelectionChanged)
	# The readiness bar listens to the SAME per-sheet bus (one connection per canvas).
	# 就绪度条监听**同一条**每图纸总线（每画布一条连接）。
	if not gpBus.gpGraphChanged.is_connected(_gpOnGraphChanged):
		gpBus.gpGraphChanged.connect(_gpOnGraphChanged)
	# 警示②: the tutorial's acceptance hooks must follow the sheet — rebind every switch.
	# 警示②：教程的验收钩子必须跟随图纸 —— 每次切换都重挂。
	if gpTutorial != null:
		gpTutorial.gpBindBus(gpBus)


# Graph changed → new-edge glow sweep (IMMEDIATE, not debounced — the sweep must feel
# simultaneous with the stroke) + debounced readiness recompute (300ms merge, design §6b:
# big sheets must not re-aggregate per stroke). Completion pulse + the "first_ready"
# milestone fire ONLY on the <100% → 100% flip.
# 图变化 → 新边微光扫过（**即时**、不防抖——扫光须与落笔同步）+ 防抖的就绪度重算
#（300ms 合并，方案 §6b：大图不得逐笔画重复聚合）。完成脉冲与「竣工」里程碑**只在**
# <100% → 100% 翻转时触发。
func _gpOnGraphChanged(gpGraph: GPPIDGraph) -> void:
	if gpReadiness == null or gpGraph == null:
		return
	_gpFlashNewEdges(gpGraph)
	if _gpReadinessArmed:
		return
	_gpReadinessArmed = true
	get_tree().create_timer(0.3).timeout.connect(func() -> void:
		_gpReadinessArmed = false
		var gpCanvas: GPCanvas2D = gpHost.gpActiveCanvas()
		if gpCanvas == null or gpReadiness == null:
			return
		var gpReport: Dictionary = GPDrawingReadiness.gpEvaluate(gpCanvas.gpGraph)
		gpReadiness.gpUpdate(gpReport)
		var gpRatio: float = float(gpReport.get("ratio", 0.0))
		if gpRatio >= 1.0 and _gpLastRatio >= 0.0 and _gpLastRatio < 1.0:
			gpReadiness.gpPulse()
			# Gamification loop: full readiness IS a milestone (ADR-54 channel; idempotent
			# + ghost-gated, so re-firing is a silent no-op).
			# 游戏化闭环：就绪度满格即里程碑（ADR-54 通道；幂等 + 幽灵闸，重复触发静默）。
			GPKnowledgeMilestones.gpUnlock(GPKnowledgeMilestones.GP_M_READY,
				gpCanvas.gpEvents)
		_gpLastRatio = gpRatio)


# Diff the observed edge-id set; sweep ONLY newly added edges on an ALREADY-observed sheet.
# Tracking the last graph only (not a per-graph map) — switching sheets re-arms without
# flashing, and no stale graph reference can leak.
# 对边 id 集做差；仅向**已观察**图纸新增的边扫光。只追踪上一张图（而非逐图映射）——
# 切图即重新建档且不闪光，也绝不会泄漏过期图引用。
func _gpFlashNewEdges(gpGraph: GPPIDGraph) -> void:
	var gpCur: Dictionary = {}
	for gpE: GPPIDEdge in gpGraph.gpEdges:
		gpCur[gpE.gpInstanceId] = true
	if gpGraph != _gpLastGraph:
		_gpLastGraph = gpGraph
		_gpPrevEdgeIds = gpCur
		_gpPendingFlash.clear()
		return
	var gpNewIds: Dictionary = {}
	for gpId: String in gpCur.keys():
		if not _gpPrevEdgeIds.has(gpId):
			gpNewIds[gpId] = true
	_gpPrevEdgeIds = gpCur
	if gpNewIds.is_empty():
		return
	for gpId: String in gpNewIds.keys():
		_gpPendingFlash[gpId] = GP_FLASH_RETRIES
	# The views do not exist yet in THIS frame — drain deferred, retrying a few frames.
	# 本帧视图尚不存在——延迟冲洗，并逐帧重试数次。
	_gpDrainFlash.call_deferred()


# Arm gpFlash on every view that has materialized; still-missing ids decay their retry budget
# and re-arm one more frame. Fully bounded: nothing can outlive GP_FLASH_RETRIES frames.
# 对每个已物化的视图上膛 gpFlash；仍缺失者扣减重试预算再等一帧。完全有界：任何条目
# 都活不过 GP_FLASH_RETRIES 帧。
func _gpDrainFlash() -> void:
	if _gpPendingFlash.is_empty():
		return
	var gpCanvas: GPCanvas2D = gpHost.gpActiveCanvas()
	if gpCanvas != null:
		for gpN: Node in gpCanvas.find_children("", "GPEdgeView", true, false):
			var gpV: GPEdgeView = gpN as GPEdgeView
			if gpV != null and _gpPendingFlash.has(gpV.gpEdgeId):
				gpV.gpFlash()
				_gpPendingFlash.erase(gpV.gpEdgeId)
	var gpDead: Array[String] = []
	for gpId: String in _gpPendingFlash.keys():
		_gpPendingFlash[gpId] = int(_gpPendingFlash[gpId]) - 1
		if int(_gpPendingFlash[gpId]) <= 0:
			gpDead.append(gpId)
	for gpId: String in gpDead:
		_gpPendingFlash.erase(gpId)
	if not _gpPendingFlash.is_empty():
		_gpDrainFlash.call_deferred()


# DRC all-green → readiness pulse (the DRC presenter emits ONLY on an explicit clean run).
# DRC 全绿 → 就绪度脉冲（DRC 呈现器仅在显式运行的干净结果上发射）。
func _gpOnDrcAllGreen() -> void:
	if gpReadiness != null:
		gpReadiness.gpPulse()


# Bind the DRC presenter whenever it exists (it may be built after this coordinator in the
# host's _ready order — retry once deferred).
# 只要 DRC 呈现器存在即绑定（宿主 _ready 顺序中它可能晚于本协调者构建——延迟一次重试）。
func _gpConnectDrc() -> void:
	var gpDrc: GPDrcPresenter = gpHost.gpDrc
	if gpDrc != null and not gpDrc.gpAllGreen.is_connected(_gpOnDrcAllGreen):
		gpDrc.gpAllGreen.connect(_gpOnDrcAllGreen)


# A generic corner action (zoom / grid / minimap / layouts / settings / file shortcuts):
# route through the SAME dispatcher the menus and the quick bar use — zero new routing.
# 通用角部动作（缩放 / 网格 / 小地图 / 布局 / 设置 / 文件快捷键）：经菜单与命令工具栏
# **同一个**分发器路由 —— 零新路由。
func _gpOnHudAction(gpId: String) -> void:
	gpHost.gpMenuCoord.gpOnMenu(gpId)


func _gpOpenMenuOverlay() -> void:
	if gpOverlay == null or gpChrome == null:
		return
	gpOverlay.gpOpenAt(gpChrome.gpMenuBtnAnchor())


# Mirror of gpRefreshEditMenu for the OVERLAY's own popups (the classic bar's popups are
# hidden, so refreshing them is harmless but pointless — refresh the visible surface).
# 面向**菜单层自身**弹出菜单的 gpRefreshEditMenu 镜像（经典栏弹出菜单已隐藏，刷新无害
# 但无意义 —— 刷可见的那一面）。
func _gpRefreshOverlayEditMenu() -> void:
	var gpCanvas: GPCanvas2D = gpHost.gpActiveCanvas()
	var gpCanUndo: bool = gpCanvas != null and gpCanvas.gpCanUndo()
	var gpCanRedo: bool = gpCanvas != null and gpCanvas.gpCanRedo()
	gpOverlay.gpSetActionEnabled("edit_undo", gpCanUndo)
	gpOverlay.gpSetActionEnabled("edit_redo", gpCanRedo)


# Selection bus → property panel. Non-empty = slide in (and show the property tab);
# empty = slide out unless pinned.
# 选中总线 → 属性面板。非空 = 滑入（并切到属性页）；空 = 未钉住则滑出。
func _gpOnSelectionChanged(gpIds: Array[String]) -> void:
	if gpChrome == null or gpChrome.gpPropPanel == null:
		return
	if gpIds.size() > 0:
		if not gpChrome.gpPropPanel.gpIsOpen:
			gpChrome.gpPropPanel.gpSlideIn()
		gpHost.gpTabs.current_tab = 0
	elif not gpChrome.gpPropPanel.gpPinned and gpChrome.gpPropPanel.gpIsOpen:
		gpChrome.gpPropPanel.gpSlideOut()


# F2 workbench feedback lands in the bottom status strip (the reparented status bar).
# F2 工作台反馈落到底部状态条（重挂载的状态栏）。
func _gpOnWorkbenchToggled(gpOn: bool) -> void:
	gpHost.gpSetState("hud.workbench_on" if gpOn else "hud.workbench_off")


# Flip every palette grid into slot mode and enlarge each item's thumbnail (HUD-only look;
# classic mode never reaches here). Walking the reparented dock keeps the budget-frozen
# toolbar / palette-item classes untouched.
# 把每张图元网格切到槽格模式并放大缩略图（仅 HUD 观感；经典模式走不到这里）。遍历
# 重挂载后的左栏，预算冻结的工具栏 / 条目类零改动。
func _gpApplyBagStyle() -> void:
	for gpNode: Node in gpHost.gpLeftDock.find_children("", "GPSymbolGrid", true, false):
		var gpGrid: GPSymbolGrid = gpNode as GPSymbolGrid
		gpGrid.gpSlotMode = true
		# Re-derive min size + re-sort + repaint: the flag changes cell geometry, and the
		# grids were laid out long before this flip.
		# 重算最小尺寸 + 重排 + 重绘：该标记改变单元几何，而网格早在置位前就已排版。
		gpGrid.update_minimum_size()
		gpGrid.queue_sort()
		gpGrid.queue_redraw()
	for gpNode: Node in gpHost.gpLeftDock.find_children("", "GPSymbolPaletteItem", true, false):
		var gpItem: GPSymbolPaletteItem = gpNode as GPSymbolPaletteItem
		gpItem.gpThumbnailSize = Vector2(32.0, 32.0)
		gpItem.queue_redraw()


# Dismiss the intro card once and persist the flag (idempotent — every entry action calls).
# 关闭引导卡并持久化标记（幂等 —— 每个入口动作都会调用）。
func _gpDismissIntro() -> void:
	if gpIntro == null or not gpIntro.visible:
		return
	gpIntro.visible = false
	var gpSettings: Object = get_node("/root/Settings")
	var gpUi: Dictionary = gpSettings.gpHudUi as Dictionary
	gpUi["intro_seen"] = true
	gpSettings.gpSave()


# ---- interactive tutorial (stage 1 MVP, design §3) ----
# ---- 交互式教程（阶段1 MVP，方案 §3）----

# Entry from the intro card (the PRIMARY path). / 引导卡入口（**主**路径）。
func _gpStartTutorial() -> void:
	_gpDismissIntro()
	_gpEnsureTutorial()
	if gpTutorial != null:
		gpTutorial.gpStart()


# Auto-resume a mid-way run (fresh / skipped / graduate states stay silent).
# 续学到一半的运行（全新 / 已跳过 / 已毕业状态保持沉默）。
func _gpResumeTutorialIfPending() -> void:
	var gpState: Dictionary = (get_node("/root/Settings") as Object).gpHudUi.get(
		GPTutorialController.GP_KEY, {}) as Dictionary
	var gpDone: Array = gpState.get("done_steps", []) as Array
	if bool(gpState.get("skipped", false)) or gpDone.is_empty() \
			or gpDone.size() >= GPTutorialSteps.gpCount():
		return
	_gpEnsureTutorial()
	if gpTutorial != null:
		gpTutorial.gpStart()


# Create the controller + overlay and wire the seams ONCE (idempotent). The tutorial itself
# stays canvas-blind: planting, camera and spotlight arrive as narrow Callables.
# 一次性创建控制器 + 浮层并接好缝口（幂等）。教程自身对画布**零认知**：植入、运镜与聚光
# 全部以窄 Callable 到来。
func _gpEnsureTutorial() -> void:
	if gpTutorial != null:
		return
	var gpCanvas: GPCanvas2D = gpHost.gpActiveCanvas()
	if gpCanvas == null:
		return
	gpTutorial = GPTutorialController.new()
	add_child(gpTutorial)
	gpTutorial.gpBus = gpCanvas.gpEvents
	gpTutorial.gpPlantFn = func() -> void: GPTutorialDemo.gpPlant(gpCanvas.gpActions)
	gpTutorial.gpCamFit = func() -> void:
		if gpCanvas.gpSheet != null:
			gpCanvas.gpViewController.gpFitSheet(gpCanvas.gpSheet.gpWidthMM,
				gpCanvas.gpSheet.gpHeightMM)
	gpTutorial.gpCamFocus = func(gpW: Vector2) -> void:
		gpCanvas.gpViewController.gpPanToWorld(gpW)
	gpTutOverlay = GPTutorialOverlay.new()
	add_child(gpTutOverlay)
	gpTutOverlay.gpScreenOf = func(gpW: Vector2) -> Vector2:
		return gpCanvas.gpScreenFromWorld(gpW)
	gpTutOverlay.gpLibraryRect = func() -> Rect2:
		return gpHost.gpLeftDock.get_global_rect()
	gpTutOverlay.gpBindController(gpTutorial)


# ---- M-key all-sheets map (HUD 增量 6B) ----
# ---- M 键全图纸概览地图（HUD 增量 6B）----

# M key → lazily create the map, then toggle. Idempotent: one instance per session.
# M 键 → 惰性创建地图后切换。幂等：每会话一实例。
func _gpOnSheetMapRequested() -> void:
	_gpEnsureSheetMap().gpToggle()


# Wire the four Callable seams ONCE; the map itself stays shell-blind.
# 四条 Callable 缝口一次接好；地图自身对外壳零认知。
func _gpEnsureSheetMap() -> GPHudSheetMap:
	if gpSheetMap != null and is_instance_valid(gpSheetMap):
		return gpSheetMap
	gpSheetMap = GPHudSheetMap.new()
	gpSheetMap.name = "HudSheetMap"
	gpSheetMap.gpSetup(Callable(gpHost.gpCenter, "gpToSheets"),
		Callable(self, "_gpActiveSheetId"), Callable(gpHost, "gpDefsSnapshot"),
		Callable(gpHost.gpCenter, "gpActivateSheet"))
	gpHost.add_child(gpSheetMap)
	return gpSheetMap


# Active sheet id for the map's "you are here" marker. / 地图「你在这里」标记用的当前图纸 id。
func _gpActiveSheetId() -> String:
	var gpSheet: GPSheet = gpHost.gpCenter.gpActiveSheet()
	return "" if gpSheet == null else gpSheet.gpId
