class_name GPKnowledgeCardPanel
extends VBoxContainer
# Copyright © 2026 Jonson Wang
# The knowledge-card TAB inside InspectorTabs (ADR-54 batch C, REVISED per user review
# 2026-12-25: the card view must be an INDEPENDENT TAB + INDEPENDENT VIEW, not a button).
# Each tab keeps its own view: PropTab = properties of the selection, this tab = the
# knowledge card bound to the same selection. It refreshes on selection change via the
# event bus and renders three honest states:
#   empty  — nothing selected;
#   locked — a card resolves but is not yet unlocked (silhouette + "place to unlock",
#            the collecting-game loop, never paywalled);
#   open   — unlocked: the full bilingual card face.
# It ALSO carries the codex BOOT REGISTRATION duties formerly on the removed button: the
# node lives in main.tscn, so _ready() runs once at startup — the only legal place (ui sees
# app classes AND autoloads) to wire the app-layer static listener to Settings persistence
# without touching the frozen composition root (main_window.gd sits exactly on its budget row).
# InspectorTabs 内的「知识卡」标签页（ADR-54 批次 C，按 2026-12-25 用户审查修订：知识卡必须
# 是**独立标签 + 独立视图**，而非一个按钮）。各标签各有视图：属性页展示选中图元的属性，
# 本页展示**同一选中**所绑定的知识卡。经事件总线随选中变化刷新，渲染三种诚实状态：
#   空态 —— 无选中；
#   锁态 —— 解析到卡但尚未解锁（剪影 + 「放置该类图元解锁」，收集玩法，绝不付费）；
#   开态 —— 已解锁：完整双语卡面。
# 本页同时承接原（已移除）按钮的图鉴**启动注册**职责：节点挂在 main.tscn，_ready() 在启动
# 时执行一次——这是唯一合法落点（ui 层同时可见 app 类与 autoload），把 app 层静态监听器接
# 到 Settings 持久化，而不必改动冻结的组合根（main_window.gd 恰在其预算行上）。
#
# WHY NOT inside inspector.gd / 为何不进 inspector.gd：
# inspector.gd is FROZEN at its ADR-47 budget row; a sibling tab node in main.tscn costs the
# frozen file ZERO lines. / inspector.gd **冻结**在其预算行上；main.tscn 的兄弟 tab 节点让
# 冻结文件零行改动。
#
# Layers / 层级：ui → {app, autoload, core, io} all legal. The unlock service is app (no
# autoload touch); persistence happens HERE. / 解锁服务属 app（不碰 autoload）；持久化发生在**这里**。

var _gpDetail: RichTextLabel
var _gpOpenBtn: Button


func _ready() -> void:
	# Tab title, set by the panel itself (main_window._gpRefreshStaticText only covers 0..2;
	# this tab is index 3+). / 标题由本页自设（main_window 的静态刷新只覆盖 0..2，本页 index ≥3）。
	var gpTabs: TabContainer = get_parent() as TabContainer
	if gpTabs != null:
		gpTabs.set_tab_title(get_index(), I18n.gpTr("codex.tab_knowledge"))
	# Card text area. / 卡面文本区。
	_gpDetail = RichTextLabel.new()
	_gpDetail.bbcode_enabled = true
	_gpDetail.fit_content = true
	_gpDetail.selection_enabled = true
	_gpDetail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_gpDetail.custom_minimum_size = Vector2(0.0, 120.0)
	add_child(_gpDetail)
	# "Open in the codex" footer. / 底部「在图鉴中打开」。
	var gpFooter: HBoxContainer = HBoxContainer.new()
	gpFooter.alignment = BoxContainer.ALIGNMENT_END
	add_child(gpFooter)
	_gpOpenBtn = Button.new()
	_gpOpenBtn.text = I18n.gpTr("codex.panel_open_codex")
	_gpOpenBtn.focus_mode = Control.FOCUS_NONE
	_gpOpenBtn.pressed.connect(_gpOnOpenCodex)
	gpFooter.add_child(_gpOpenBtn)
	# ONE registration covers EVERY canvas's command stack (class-level static registry).
	# 一次注册覆盖**全部画布**的命令栈（类级静态注册表）。
	GPCommandStack.gpAddAppliedListener(_gpOnApplied)
	# Bus wiring: selection drives the view; unlock re-renders; locale re-renders + retitles.
	# 总线接线：选中驱动视图；解锁重渲染；语言切换重渲染并重设标题。
	var gpBus: GPEventBus = _gpHostBus()
	gpBus.gpSelectionChanged.connect(_gpOnSelectionChanged)
	gpBus.gpCardUnlocked.connect(_gpOnCardUnlocked)
	I18n.gpLocaleChanged.connect(_gpOnLocaleChanged)
	_gpRefresh()


# Teardown hygiene: freed nodes must never stay in a global registry (stale callable = leak).
# 拆除卫生：已释放节点绝不能留在全局注册表里（悬空 Callable＝泄漏）。
func _exit_tree() -> void:
	GPCommandStack.gpRemoveAppliedListener(_gpOnApplied)


func _gpOnSelectionChanged(_gpIds: Array[String]) -> void:
	# Deferred: the inspector may refresh its gpCurrentNode AFTER us on the same signal.
	# 延迟一帧：同一信号上 inspector 可能在我们之后才刷新 gpCurrentNode。
	call_deferred("_gpRefresh")


func _gpOnCardUnlocked(_gpCardId: String) -> void:
	_gpRefresh()


func _gpOnLocaleChanged(_gpLocale: String) -> void:
	var gpTabs: TabContainer = get_parent() as TabContainer
	if gpTabs != null:
		gpTabs.set_tab_title(get_index(), I18n.gpTr("codex.tab_knowledge"))
	_gpOpenBtn.text = I18n.gpTr("codex.panel_open_codex")
	_gpRefresh()


# The placement funnel: resolve -> persist -> notify. Silent no-op on no resolution (ADR-54).
# 放置汇接点：解析 -> 持久化 -> 通知。未解析时静默无操作（ADR-54）。
func _gpOnApplied(gpCmd: GPCommand, gpCtx: GPCommandContext) -> void:
	var gpPayload: Dictionary = GPKnowledgeUnlockService.gpOnCommandApplied(gpCmd, gpCtx)
	if gpPayload.is_empty():
		return
	var gpReport: Dictionary = GPKnowledgeStore.gpCollectAll()
	var gpPacks: Array = gpReport.get("packs", []) as Array
	var gpCardId: String = GPKnowledgeUnlockService.gpResolvePayload(gpPayload, gpPacks)
	gpPayload["card_id"] = gpCardId
	if gpCardId != "":
		if not Settings.gpUnlockedCards.has(gpCardId):
			Settings.gpUnlockedCards.append(gpCardId)
		if not Settings.gpCodexUnseen.has(gpCardId):
			Settings.gpCodexUnseen.append(gpCardId)
		Settings.gpSave()
		_gpHostBus().gpCardUnlocked.emit(gpCardId)
	_gpHostBus().gpSymbolPlaced.emit(gpPayload)


func _gpOnOpenCodex() -> void:
	var gpHost: GPShellHost = _gpFindHost()
	if gpHost == null:
		return
	var gpRef: Dictionary = _gpCurrentPayload()
	if gpRef.is_empty():
		GPKnowledgeCodex.gpOpen(gpHost)
	else:
		GPKnowledgeCodex.gpOpenForRef(gpHost, gpRef)


func _gpRefresh() -> void:
	if _gpDetail == null:
		return
	var gpLang: String = I18n.gpLocale
	var gpPayload: Dictionary = _gpCurrentPayload()
	if gpPayload.is_empty():
		_gpDetail.text = I18n.gpTr("codex.panel_empty")
		_gpOpenBtn.visible = false
		return
	var gpReport: Dictionary = GPKnowledgeStore.gpCollectAll()
	var gpPacks: Array = gpReport.get("packs", []) as Array
	var gpCardId: String = GPKnowledgeUnlockService.gpResolvePayload(gpPayload, gpPacks)
	if gpCardId == "":
		_gpDetail.text = I18n.gpTr("codex.panel_no_card")
		_gpOpenBtn.visible = false
		return
	var gpCard: Dictionary = _gpFindCard(gpPacks, gpCardId)
	if gpCard.is_empty():
		# Resolved but not found in any loaded pack — a stale id; treat as no card.
		# 解析到但任何已装载卡包里都找不到——陈旧 id；按无卡处理。
		_gpDetail.text = I18n.gpTr("codex.panel_no_card")
		_gpOpenBtn.visible = false
		return
	if Settings.gpUnlockedCards.has(gpCardId):
		_gpDetail.text = GPKnowledgeCodex.gpDetailBB(gpCard, gpLang)
		_gpOpenBtn.visible = true
	else:
		_gpDetail.text = gpLockedBB(gpCard, gpLang)
		_gpOpenBtn.visible = false


# The LOCKED card face as BBCode. PURE — string in, string out; headless-testable.
# The collecting-game loop: title + tier show THROUGH the lock; the body stays a silhouette.
# NEVER paywalled — unlocking is by placing the matching symbol (ADR-54 D5 red lines).
# 锁态卡面（BBCode）。**纯函数**——字符串进、字符串出；headless 可测。
# 收集玩法：标题 + tier 透过锁可见；正文保持剪影。**绝不付费**——解锁方式是放置匹配图元
#（ADR-54 D5 红线）。
static func gpLockedBB(gpCard: Dictionary, gpLang: String) -> String:
	var gpTitle: String = GPKnowledgePack.gpText(
			gpCard.get("title", {}) as Dictionary, gpLang)
	var gpTier: String = str(gpCard.get("tier", ""))
	# The hint honours the card's own "unlock_hint" (milestone cards unlock by BEHAVIOR,
	# not placement — W20 stage 1); the generic placement hint is the fallback.
	# 提示优先用卡自带的 "unlock_hint"（成就卡靠**行为**解锁而非放置 —— W20 阶段 1）；
	# 通用放置提示为缺省回退。
	var gpHint: String = GPKnowledgePack.gpText(
			gpCard.get("unlock_hint", {}) as Dictionary, gpLang)
	if gpHint == "":
		gpHint = I18n.gpTr("codex.panel_locked_hint")
	return "[b]%s[/b]\n%s %s\n\n[i]%s[/i]" % [gpTitle,
			GPKnowledgeCodex.gpTierGem(gpTier), GPKnowledgeCodex.gpTierLabel(gpTier),
			gpHint]


func _gpFindCard(gpPacks: Array, gpCardId: String) -> Dictionary:
	for gpPack in gpPacks:
		for gpCard in (gpPack as GPKnowledgePack).gpCards():
			if str((gpCard as Dictionary).get("id", "")) == gpCardId:
				return gpCard as Dictionary
	return {}


func _gpCurrentPayload() -> Dictionary:
	var gpHost: GPShellHost = _gpFindHost()
	if gpHost == null or gpHost.gpInspector == null \
			or gpHost.gpInspector.gpCurrentNode == null:
		return {}
	return GPKnowledgeUnlockService.gpPayloadForNode(gpHost.gpInspector.gpCurrentNode)


# The app-wide bus (one per document manager, injected into every canvas).
# 全应用总线（每文档管理器一条，注入全部画布）。
func _gpHostBus() -> GPEventBus:
	var gpHost: GPShellHost = _gpFindHost()
	if gpHost != null and gpHost.gpDocManager != null:
		return gpHost.gpDocManager.gpBus
	return GPEventBus.new()


# Walk up the scene tree to the shell host (main.tscn root). / 沿场景树上溯到外壳宿主（main.tscn 根）。
func _gpFindHost() -> GPShellHost:
	var gpN: Node = get_parent()
	while gpN != null and not (gpN is GPShellHost):
		gpN = gpN.get_parent()
	return gpN as GPShellHost
