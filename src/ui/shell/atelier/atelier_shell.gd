class_name GPAtelierShell
extends Control
# Copyright © 2026 Jonson Wang
# The SYMBOL ATELIER — the first standalone application of the multi-app shell (ADR-55 D1/D2,
# batch 1A): symbol editing, the knowledge codex and the symbol library as one gamified
# full-screen app. Entered from the Project Center via the boot router; fully independent of
# the drawing app (main.tscn). Built pure-code like GPProjectManager (no tscn — the screen is
# constructed at swap time and torn down at the next navigation).
# 图元工坊 —— 多应用外壳的第一个独立应用（ADR-55 D1/D2，批次 1A）：图元编辑、知识图鉴与
# 图元库合一的游戏化全屏应用。经 boot 路由器自项目中心进入；与绘图应用（main.tscn）完全
# 独立。纯代码构建（同 GPProjectManager，无 tscn —— 换屏时构造、下次导航时拆除）。
#
# S2 PIN DISCIPLINE / S2 钉纪律:
# This file is a SCREEN, not a coordinator: it holds NO shell-contract member (the S2 detector
# treats any ui/shell file holding the narrow host type as a coordinator that must declare it).
# Navigation goes ONLY through the boot router (ADR-55 D3 channel ①) — the back button emits
# gpExitRequested and the router answers.
# 本文件是一块**屏幕**而非协调者：不持有任何外壳契约成员（S2 检测器把 ui/shell 下持有窄
# 宿主类型的文件一律按协调者要求声明）。导航**只**经 boot 路由器（ADR-55 D3 通道①）——
# 返回按钮发出 gpExitRequested，由路由器应答。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# Fired by the back button; the boot router swaps back to the Project Center.
# 由返回按钮发出；boot 路由器据此换回项目中心。
signal gpExitRequested

var gpTabs: TabContainer = null
var gpBackBtn: Button = null
var gpCodexView: GPAtelierCodexView = null
var gpEditorView: GPAtelierEditorView = null
var gpCardView: GPAtelierCardView = null
var gpLibraryView: GPAtelierLibraryView = null
var _gpTitle: Label = null


func _ready() -> void:
	gpBuild()


# Build the whole screen. IDEMPOTENT — tests call this explicitly because under the headless
# runner (tests/run_core_tests.gd) nodes added during _initialize never enter the tree, so
# _ready does not fire there; at real runtime _ready is the only caller.
# 构建整屏。**幂等** —— 测试显式调用：headless 运行器（run_core_tests.gd）在 _initialize
# 期间加入的节点不会真正进树，_ready 在那里不触发；真实运行时只有 _ready 调用它。
func gpBuild() -> void:
	if gpTabs != null:
		return
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var gpV: VBoxContainer = VBoxContainer.new()
	gpV.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gpV.add_theme_constant_override("separation", 8)
	add_child(gpV)
	# Top bar: title + spacer + back. The exit path is EXPLICIT (ADR-55 D6 risk 1: no route
	# dead ends — the corner exit is the atelier's only way out).
	# 顶栏：标题 + 弹性占位 + 返回。出口路径**显式**（ADR-55 D6 风险 1：路由永无死角 ——
	# 右上出口是工坊唯一的离开方式）。
	var gpBar: HBoxContainer = HBoxContainer.new()
	gpV.add_child(gpBar)
	_gpTitle = Label.new()
	gpBar.add_child(_gpTitle)
	var gpSpacer: Control = Control.new()
	gpSpacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpBar.add_child(gpSpacer)
	gpBackBtn = Button.new()
	gpBackBtn.focus_mode = Control.FOCUS_NONE
	gpBackBtn.pressed.connect(_gpOnBack)
	gpBar.add_child(gpBackBtn)
	gpTabs = TabContainer.new()
	gpTabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gpV.add_child(gpTabs)
	# View order and _gpRetranslate's tab-title order are IN LOCKSTEP — a mismatch is the
	# exact tab-misregistration bug class the KnowledgeTab fix documented (2026-12-25).
	# 视图顺序与 _gpRetranslate 的标签标题顺序**严格锁步** —— 错位正是知识卡标签修复记录
	# 的那类 bug（2026-12-25）。
	gpCodexView = GPAtelierCodexView.new()
	gpTabs.add_child(gpCodexView)
	gpEditorView = GPAtelierEditorView.new()
	gpTabs.add_child(gpEditorView)
	gpCardView = GPAtelierCardView.new()
	gpTabs.add_child(gpCardView)
	gpLibraryView = GPAtelierLibraryView.new()
	gpTabs.add_child(gpLibraryView)
	# Live interop: a pack written in the forge refreshes the codex tab immediately (same
	# session, no reopen needed — the codex aggregate is cheap to re-collect).
	# 即时互通：卡牌制作写包后图鉴标签**立即**刷新（同一会话，无需重开 —— 图鉴聚合的重新
	# 收集开销极低）。
	gpCardView.gpSaved.connect(_gpOnPackSaved)
	_gpRetranslate()
	I18n.gpLocaleChanged.connect(_gpOnLocaleChanged)


func _exit_tree() -> void:
	I18n.gpLocaleChanged.disconnect(_gpOnLocaleChanged)


func _gpOnLocaleChanged(_gpLocale: String) -> void:
	_gpRetranslate()


func _gpRetranslate() -> void:
	_gpTitle.text = I18n.gpTr("atelier.title")
	gpBackBtn.text = I18n.gpTr("atelier.back")
	# Tab titles are set BY INDEX — keep this order aligned with the add_child block above.
	# 标签标题**按索引**设置 —— 与上方 add_child 块保持对齐。
	gpTabs.set_tab_title(0, I18n.gpTr("atelier.tab_codex"))
	gpTabs.set_tab_title(1, I18n.gpTr("atelier.tab_editor"))
	gpTabs.set_tab_title(2, I18n.gpTr("atelier.tab_card"))
	gpTabs.set_tab_title(3, I18n.gpTr("atelier.tab_library"))


func _gpOnPackSaved(_gpPackName: String, _gpCardCount: int) -> void:
	gpCodexView.gpRebuild()


func _gpOnBack() -> void:
	gpExitRequested.emit()


# ADR-55 1D: the boot router delivers the drawing app's hand-off payload here (a DTO snapshot,
# plain dict only — D3). The editor tab is selected and the payload loaded; a refused payload
# (no drawable geometry) is covered by the view's OWN honest hint (self-contained in
# gpLoadEditPayload). The current_tab setter only takes effect IN TREE — at real runtime the
# boot router has already added this shell (add_child runs _ready), so the selection lands.
# ADR-55 1D：boot 路由器把绘图应用的移交载荷送到这里（DTO 快照，纯字典 —— D3）。选中编辑
# 标签并载入载荷；被拒载荷由**视图自己**的诚实提示兜底（自洽于 gpLoadEditPayload）。
# current_tab 赋值仅在**树内**生效 —— 真实运行时 boot 路由器已 add_child 本外壳（_ready
# 同步跑完），选签必然落位。
func gpOpenEditorWith(gpPayload: Dictionary) -> void:
	gpBuild()
	if gpTabs == null or gpEditorView == null:
		return
	gpTabs.current_tab = 1
	gpEditorView.gpLoadEditPayload(gpPayload)


# Tab-name -> index, IN LOCKSTEP with the add_child order above (codex=0, editor=1, card=2,
# library=3). PURE — headless-assertable; an unknown name is -1 (callers ignore it honestly).
# 标签名 -> 索引，与上方 add_child 顺序**严格锁步**（codex=0，editor=1，card=2，library=3）。
# **纯函数** —— headless 可断言；未知名返回 -1（调用方诚实忽略）。
static func gpTabIndexFor(gpName: String) -> int:
	match gpName:
		"codex":
			return 0
		"editor":
			return 1
		"card":
			return 2
		"library":
			return 3
	return -1


# Select a tab by name (the boot router's gpEnterAtelier({}, "codex") lands here). The
# current_tab setter only takes effect IN TREE — same discipline as gpOpenEditorWith.
# 按名选标签（boot 路由器的 gpEnterAtelier({}, "codex") 落到这里）。current_tab 赋值仅在
# **树内**生效 —— 与 gpOpenEditorWith 同一纪律。
func gpShowTab(gpName: String) -> void:
	gpBuild()
	var gpIdx: int = gpTabIndexFor(gpName)
	if gpTabs == null or gpIdx < 0:
		return
	gpTabs.current_tab = gpIdx
