class_name GPKnowledgeCodex
extends RefCounted
# Copyright © 2026 Jonson Wang
# The KNOWLEDGE CODEX dialog (ADR-54 D3, P0 batch B): an independent meta-surface listing every
# installed knowledge card, styled as a card game codex (tier badge + depth stars + sections).
# **知识图鉴**弹窗（ADR-54 D3，P0 批次 B）：一块**独立元界面**，列出全部已安装知识卡，
# 按卡牌游戏图鉴风格呈现（tier 徽记 + 专业深度星数 + 内容分区）。
#
# INDEPENDENCE / 独立性（ADR-54 D3 — the codex works with NO drawing open）: data comes straight
# from GPKnowledgeStore (io) — no sheet, no canvas, no document model. / 数据直取 GPKnowledgeStore（io）—— 零图纸、零画布、零文档模型；依赖方向表禁止本文件引入画布/文档类，本文件也从不引入。
#
# ADR-48 disciplines / ADR-48 四纪律: created hidden (Window.visible defaults TRUE — explicit),
# X wired IMMEDIATELY, content root FULL_RECT, shown via gpPopupContentFitted. / 创建即隐藏（Window.visible 默认 TRUE —— 必须显式）、创建后**立即**接线 X（close_requested -> queue_free）、内容根 FULL_RECT、显示恒走 gpPopupContentFitted。
#
# Card-game red lines (ADR-54 D5) / 卡牌化红线（ADR-54 D5）: no gacha, no rarity — stars mean
# AUTHOR-DECLARED CONTENT DEPTH; tier is triple-encoded (label + stars; the gem icon arrives
# with batch C theming). Only this dialog is gamified. / 不做抽卡、无稀有度 —— 星级 = 作者声明的**内容专业深度**；tier 三重编码（文字标签 + 星数；宝石图标随批次 C 主题化落地）。游戏化仅限本弹窗。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# Logical size floor / ceiling handed to gpPopupContentFitted.
# 交给 gpPopupContentFitted 的逻辑尺寸下限 / 上限。
const GP_MIN: Vector2i = Vector2i(820, 560)
const GP_MAX: Vector2i = Vector2i(1280, 880)


# Open the codex over the shell host. Rebuilt per open; no state survives (no lambda captures).
# ADR-54 batch C: opening the codex MARKS THE COLLECTION SEEN — unseen ids clear (the red-dot
# badge drains) and the menu badge refreshes via the contract's gpMenuBar. / 在外壳宿主上打开图鉴。按次重建；无状态存活（不用 lambda 捕获）。ADR-54 批次 C：打开图鉴即**视为已读** —— 未读 id 清空（红点徽标退去），并经契约的 gpMenuBar 刷新菜单徽标。
static func gpOpen(gpHost: GPShellHost) -> void:
	# Batch 3C: capture unseen ids BEFORE gpMarkSeen drains them — they name the cards that
	# newly crossed the unlock boundary and will celebrate on open. / 批次 3C：在 gpMarkSeen 排空**之前**捕获未读 ids —— 它们点名新近跨过解锁边界、打开即庆祝的卡。
	var gpNew: PackedStringArray = Settings.gpCodexUnseen.duplicate()
	gpMarkSeen(gpHost)
	gpOpenOnWindow(gpHost.get_window(), gpHost, gpNew)


# ADR-54 batch C, command gp_open_codex_for_ref (GPKnowledgeUnlockService.GP_CMD_OPEN_FOR_REF):
# open the codex and PRESELECT the card resolved from a card_ref DTO. No resolution -> the codex
# opens normally on the first card (never a dead entry). / ADR-54 批次 C，命令 gp_open_codex_for_ref（GPKnowledgeUnlockService.GP_CMD_OPEN_FOR_REF）：打开图鉴并**预选**由 card_ref DTO 解析到的卡。未解析 -> 图鉴照常打开在第一张卡（绝无死入口）。
static func gpOpenForRef(gpHost: GPShellHost, gpRef: Dictionary) -> void:
	var gpNew: PackedStringArray = Settings.gpCodexUnseen.duplicate()
	gpMarkSeen(gpHost)
	var gpReport: Dictionary = GPKnowledgeStore.gpCollectAll()
	var gpPacks: Array[GPKnowledgePack] = gpReport.get("packs", []) as Array[GPKnowledgePack]
	var gpCardId: String = GPKnowledgeUnlockService.gpResolvePayload(gpRef, gpPacks)
	var gpWin: Window = gpBuild(gpPacks,
			gpReport.get("skipped", PackedStringArray()) as PackedStringArray, gpCardId,
			gpHost, gpNew)
	gpHost.add_child(gpWin)
	GPWindowFit.gpPopupContentFitted(gpWin, gpHost.get_window(), GP_MIN, GP_MAX)


# Open over ANY host window (ADR-54 revision: the codex is a META surface — the project manager
# screen hosts it too). No shell contract available there: no menu badge to refresh (the manager
# has no menu bar), so seen-marking reduces to Settings only. / 在**任意宿主窗口**上打开（ADR-54 修订：图鉴是元界面——项目中心页同样承载）。该宿主无外壳契约：无菜单徽标可刷（管理器没有菜单栏），已读标记退化为仅 Settings。
static func gpOpenOnWindow(gpWin: Window, gpHost: GPShellHost = null,
		gpNewIds: PackedStringArray = PackedStringArray()) -> void:
	var gpReport: Dictionary = GPKnowledgeStore.gpCollectAll()
	var gpPanel: Window = gpBuild(gpReport.get("packs", []) as Array[GPKnowledgePack],
			gpReport.get("skipped", PackedStringArray()) as PackedStringArray, "",
			gpHost, gpNewIds)
	if gpHost != null:
		gpHost.add_child(gpPanel)
	else:
		gpWin.add_child(gpPanel)
	GPWindowFit.gpPopupContentFitted(gpPanel, gpWin, GP_MIN, GP_MAX)


# Mark the collection seen (batch C): clear unseen, persist, refresh the menu badge. Public
# since ADR-55 1A: the atelier's codex view drains the same unseen set (no host -> no menu
# badge to refresh, exactly like the manager-hosted dialog). / 视为已读（批次 C）：清空未读、持久化、刷新菜单徽标。ADR-55 1A 起公开：工坊的图鉴视图排空同一未读集合（无宿主 -> 无菜单徽标可刷，与管理器宿主弹窗同语义）。
static func gpMarkSeen(gpHost: GPShellHost) -> void:
	if Settings.gpCodexUnseen.is_empty() and Settings.gpUnlockedCards.is_empty():
		return
	Settings.gpCodexUnseen.clear()
	Settings.gpSave()
	if gpHost != null and gpHost.gpMenuBar != null:
		gpHost.gpMenuBar.gpRefreshCodexBadge()


# Build the whole window WITHOUT showing it (pure construction, headless-testable). The caller
# owns showing: add to a tree, then GPWindowFit.gpPopupContentFitted. gpPreselectId (batch C): a
# card id to select instead of the first row (gp_open_codex_for_ref); "" or unknown = first. / 构建整窗但**不显示**（纯构建，headless 可测）。显示归调用方：先入树，再 GPWindowFit.gpPopupContentFitted。gpPreselectId（批次 C）：替代首行的预选卡 id（gp_open_codex_for_ref）；"" / 未知 = 首行。
static func gpBuild(gpPacks: Array[GPKnowledgePack], gpSkipped: PackedStringArray,
		gpPreselectId: String = "", gpHost: GPShellHost = null,
		gpNewIds: PackedStringArray = PackedStringArray()) -> Window:
	var gpWin: Window = Window.new()
	gpWin.title = I18n.gpTr("codex.title")
	# X-KEY IRON LAW: wire the native close the moment the window exists — X never auto-closes.
	# **X 键铁律**：窗口一存在即接线原生关闭 —— 原生 X 从不自动关窗。
	gpWin.close_requested.connect(gpWin.queue_free)
	gpWin.unresizable = false
	# ADR-48: Window.visible defaults to TRUE — created-hidden must be explicit or a half-built
	# body can flash on screen.
	# ADR-48：Window.visible 默认为 TRUE —— 创建即隐藏必须显式，否则半成品主体会闪现。
	gpWin.visible = false
	gpWin.min_size = GP_MIN
	gpWin.add_child(gpBuildContent(gpPacks, gpSkipped, gpPreselectId, gpHost, gpNewIds))
	return gpWin


# Build the CONTENT root WITHOUT any Window wrapper — the EMBEDDING face of the codex (ADR-55
# 1A): the atelier's codex view hosts this exact content full-bleed inside its shell tab. Same
# discipline as the dialog face: pure construction, headless-testable, no state. / 仅构建**内容根**、不包 Window —— 图鉴的**嵌入面**（ADR-55 1A）：工坊的图鉴视图把这份内容全幅嵌入外壳标签页。与弹窗面同一纪律：纯构建、headless 可测、无状态。
static func gpBuildContent(gpPacks: Array[GPKnowledgePack], gpSkipped: PackedStringArray,
		gpPreselectId: String = "", gpHost: GPShellHost = null,
		gpNewIds: PackedStringArray = PackedStringArray()) -> Control:
	var gpRoot: Control = Control.new()
	gpRoot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gpRoot.custom_minimum_size = Vector2(800.0, 540.0)
	var gpV: VBoxContainer = VBoxContainer.new()
	gpV.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gpV.add_theme_constant_override("separation", 8)
	gpRoot.add_child(gpV)

	# Flatten packs -> display entries in load order: {"card": Dictionary, "pack": pack}.
	# 拍平卡包 -> 按装载顺序的展示条目：{"card": Dictionary, "pack": pack}。
	var gpLang: String = I18n.gpLocale
	var gpEntries: Array = []
	var gpCount: int = 0
	for gpPack in gpPacks:
		for gpC in gpPack.gpCards():
			gpEntries.append({"card": gpC, "pack": gpPack})
			gpCount += 1
	var gpHead: Label = Label.new()
	gpHead.text = I18n.gpTr("codex.count") % [gpCount, gpPacks.size()]
	gpV.add_child(gpHead)

	# Empty state: honest "nothing installed" + where packs live. Never a blank window.
	# 空态：诚实的「什么都没装」+ 卡包落点。绝不开天窗。
	if gpCount == 0:
		var gpEmpty: VBoxContainer = VBoxContainer.new()
		gpEmpty.size_flags_vertical = Control.SIZE_EXPAND_FILL
		gpEmpty.alignment = BoxContainer.ALIGNMENT_CENTER
		gpV.add_child(gpEmpty)
		var gpEmptyTitle: Label = Label.new()
		gpEmptyTitle.text = I18n.gpTr("codex.empty_title")
		gpEmptyTitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		gpEmpty.add_child(gpEmptyTitle)
		var gpHint: Label = Label.new()
		gpHint.text = I18n.gpTr("codex.empty_hint")
		gpHint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		gpHint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		gpHint.custom_minimum_size = Vector2(560.0, 0.0)
		gpHint.modulate = Color(0.62, 0.62, 0.68)
		gpEmpty.add_child(gpHint)
		_gpAddSkippedFooter(gpV, gpSkipped)
		return gpRoot

	# Body: the card BOARD (left) + card detail (right). The board groups cards into CATEGORY
	# PACKS — each category renders as a card-game pack header + a grid of real card widgets
	# (ADR-55 batch 2A), replacing the plain ItemList (user review 2026-12-25: too plain).
	# 主体：卡牌**看板**（左）+ 卡详情（右）。看板把卡按类别分成**卡牌包** —— 每个类别渲染为
	# 包头 + 真卡牌控件网格（ADR-55 批次 2A），替换朴素 ItemList（用户审查 2026-12-25：太素）。
	var gpBody: HBoxContainer = HBoxContainer.new()
	gpBody.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gpBody.add_theme_constant_override("separation", 12)
	gpV.add_child(gpBody)
	var gpBoard: ScrollContainer = ScrollContainer.new()
	gpBoard.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpBoard.size_flags_stretch_ratio = 0.66
	gpBoard.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gpBody.add_child(gpBoard)
	var gpSections: VBoxContainer = VBoxContainer.new()
	gpSections.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpSections.add_theme_constant_override("separation", 10)
	gpBoard.add_child(gpSections)
	# Batch 4B: the player rides INSIDE the one-click export wrapper (player + export button +
	# honest status + Finder reveal); a card without an archetype hides the whole thing.
	# 批次 4B：播放器内嵌于**一键导出**包装面（播放器 + 导出按钮 + 诚实状态 + Finder 直达）；
	# 无原型的卡整个隐藏。
	var gpDetailCol: VBoxContainer = VBoxContainer.new()
	gpDetailCol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpDetailCol.size_flags_stretch_ratio = 0.34
	gpDetailCol.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gpBody.add_child(gpDetailCol)
	var gpAnim: GPCodexAnimExport = GPCodexAnimExport.new()
	gpDetailCol.add_child(gpAnim)
	var gpAnimTitle: Label = Label.new()
	gpAnimTitle.text = I18n.gpTr("codex.anim_title")
	gpAnimTitle.modulate = Color(0.62, 0.62, 0.68)
	gpDetailCol.add_child(gpAnimTitle)
	var gpDetail: RichTextLabel = RichTextLabel.new()
	gpDetail.bbcode_enabled = true
	gpDetail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpDetail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gpDetailCol.add_child(gpDetail)
	# Pack grouping: first-occurrence order of each card's FIRST match category. One pack
	# header + one GridContainer per category; unlocked state rides Settings (an empty unlock
	# list means no collection yet -> everything renders collected, honest for new users).
	# 卡包分组：按各卡首条匹配类别的首现顺序。每类别一个包头 + 一个网格；解锁态读 Settings
	#（解锁清单为空 = 尚无收集 -> 全部按已收集渲染，对新手诚实）。
	var gpWidgets: Array[GPCodexCardWidget] = []
	var gpCatOrder: PackedStringArray = PackedStringArray()
	var gpCatCards: Dictionary = {}
	for gpI in range(gpEntries.size()):
		var gpCard: Dictionary = (gpEntries[gpI] as Dictionary).get("card", {}) as Dictionary
		var gpCats: PackedStringArray = _gpCategories(gpCard)
		var gpCat: String = gpCats[0] if not gpCats.is_empty() else "general"
		if not gpCatOrder.has(gpCat):
			gpCatOrder.append(gpCat)
		var gpArr: Array = gpCatCards.get(gpCat, []) as Array
		gpArr.append(gpI)
		gpCatCards[gpCat] = gpArr
	var gpUnlocked: Array[String] = Settings.gpUnlockedCards
	# Batch 3A: one motion group per category pack, in first-occurrence order (the stagger
	# rhythm rides this order). / 批次 3A：每类别包一个动效组，按首现顺序（错峰节奏随此序）。
	var gpGroups: Array = []
	# Batch 3C: [widget, delay_ms] pairs for cards that NEWLY crossed the unlock boundary
	# since the last visit (gpNewIds) — they celebrate INSTEAD of the plain entrance. / 批次 3C：自上次打开以来新近跨过解锁边界的卡的 [控件, 延迟ms] 对（gpNewIds）—— 以庆祝**替代**普通入场。
	var gpCelebratePairs: Array = []
	var gpPkgNo: int = 0
	for gpCat: String in gpCatOrder:
		var gpArr: Array = gpCatCards.get(gpCat, []) as Array
		var gpPackHead: Label = Label.new()
		gpPackHead.text = I18n.gpTr("codex.pack_label") % [_gpCategoryLabel(gpCat), gpArr.size()]
		gpSections.add_child(gpPackHead)
		var gpGrid: GridContainer = GridContainer.new()
		gpGrid.columns = 4
		gpGrid.add_theme_constant_override("h_separation", 10)
		gpGrid.add_theme_constant_override("v_separation", 10)
		gpSections.add_child(gpGrid)
		var gpPackWidgets: Array[GPCodexCardWidget] = []
		for gpJ in range(gpArr.size()):
			var gpIdx: int = gpArr[gpJ]
			var gpCard: Dictionary = (gpEntries[gpIdx] as Dictionary).get("card",
					{}) as Dictionary
			var gpCardId: String = str(gpCard.get("id", ""))
			var gpLocked: bool = not gpUnlocked.is_empty() and not gpUnlocked.has(gpCardId)
			var gpW: GPCodexCardWidget = GPCodexCardWidget.new()
			gpW.gpSetup(gpCard, gpLang, gpLocked, gpFindDefForCard(gpCard))
			gpW.gpIndex = gpIdx
			# Batch 3C: the flag rides the SAME lock honesty — a locked card never celebrates;
			# the pair's delay mirrors the entrance rhythm it replaces. / 批次 3C：标志与**同一**锁态诚实绑定 —— 锁卡绝无庆祝；对内延迟沿用其**替代**的入场节奏。
			gpW.gpCelebrate = not gpLocked and gpNewIds.has(gpCardId)
			gpW.gpPicked.connect(_gpOnCardPicked.bind(gpWidgets, gpEntries, gpDetail, gpAnim,
					gpLang))
			gpWidgets.append(gpW)
			if gpW.gpCelebrate:
				gpCelebratePairs.append([gpW, GPCodexCardMotion.gpEntranceDelayMs(gpPkgNo, gpJ)])
			else:
				gpPackWidgets.append(gpW)
			gpGrid.add_child(gpW)
		gpGroups.append(gpPackWidgets)
		gpPkgNo += 1
	# Batch 3A: the stagger fires when the root ENTERS a tree — until then every card IS its
	# final state (discipline ①). / 批次 3A：错峰在根**入树**时触发 —— 入树前每张卡**就是**终态（纪律①）。
	GPCodexCardMotion.gpHookEntrance(gpRoot, gpGroups)
	# Batch 3C: the celebration hook rides the SAME tree-entered moment. / 批次 3C：庆祝 hook 挂**同一**入树时机。
	GPCodexCardMotion.gpHookCelebration(gpRoot, gpCelebratePairs)	# Selection -> detail, via bind (no lambda capture: R7 discipline). A locked card shows
	# the LOCKED face (title + gem + hint, never the body) — same discipline as the canvas
	# knowledge panel's gpLockedBB.
	# 选中 -> 详情，经 bind 接线（不用 lambda 捕获：R7 纪律）。未收集卡显示**锁态卡面**
	#（标题 + 宝石 + 提示，绝不泄漏正文）—— 与画布知识卡面板 gpLockedBB 同纪律。
	# Show the PRESELECTED card (gp_open_codex_for_ref) or the FIRST one immediately: an empty
	# right pane on open reads as "broken".
	# 立即展示**预选**卡（gp_open_codex_for_ref）或第一张：右侧空窗读起来像「坏了」。
	var gpSel: int = 0
	if gpPreselectId != "":
		for gpI in range(gpEntries.size()):
			if str(((gpEntries[gpI] as Dictionary).get("card", {}) as Dictionary)
					.get("id", "")) == gpPreselectId:
				gpSel = gpI
				break
	if not gpWidgets.is_empty():
		_gpOnCardPicked(gpWidgets[gpSel], gpWidgets, gpEntries, gpDetail, gpAnim, gpLang)
	# Batch C: the narrow locate funnel (GPKnowledgeUnlockService.GP_CMD_LOCATE_INSTANCES).
	# Selects every matching node on the ACTIVE canvas — honest single-sheet scope.
	# 批次 C：窄定位漏斗（GPKnowledgeUnlockService.GP_CMD_LOCATE_INSTANCES）。
	# 在**当前活动画布**上选中全部匹配节点 —— 诚实限定单图纸范围。
	var gpLocateRow: HBoxContainer = HBoxContainer.new()
	gpV.add_child(gpLocateRow)
	var gpLocateBtn: Button = Button.new()
	gpLocateBtn.text = I18n.gpTr("codex.locate_btn")
	gpLocateBtn.focus_mode = Control.FOCUS_NONE
	gpLocateBtn.disabled = gpWidgets.is_empty()
	gpLocateRow.add_child(gpLocateBtn)
	var gpLocateInfo: Label = Label.new()
	gpLocateInfo.modulate = Color(0.62, 0.62, 0.68)
	gpLocateRow.add_child(gpLocateInfo)
	gpLocateBtn.pressed.connect(_gpOnLocate.bind(gpHost, gpWidgets, gpEntries, gpLocateInfo))
	_gpAddSkippedFooter(gpV, gpSkipped)
	return gpRoot


# The localized label of a match category; an unknown key falls back to the KEY ITSELF
# (honest — never a made-up name for a category we do not know).
# 匹配类别的本地化标签；未知键回退为**键名本身**（诚实 —— 绝不给我们不认识的类别编名字）。
static func _gpCategoryLabel(gpCat: String) -> String:
	return I18n.gpTr("codex.cat_%s" % gpCat, gpCat)


# Reverse lookup: the FIRST library def (load order) that matches THIS card's rules. The match
# semantics are NOT re-implemented — a def snapshot {category, display_name} rides the SAME
# core resolver (GPKnowledgePack.gpResolveCardId), so card art can never disagree with unlock.
# 反向查找：匹配本卡规则的**首个**库 def（装载顺序）。匹配语义**绝不**重写 —— def 快照
# {category, display_name} 走**同一** core 解析器（GPKnowledgePack.gpResolveCardId），
# 卡面图与解锁判定永不打架。
static func gpFindDefForCard(gpCard: Dictionary) -> GPSymbolDef:
	for gpD in GPSymbolLibrary.gpDefaultDefs():
		var gpHit: String = GPKnowledgePack.gpResolveCardId({
				"category": str(gpD.gpCategory),
				"display_name": str(gpD.gpDisplayName)}, [gpCard])
		if gpHit != "" and gpHit == str(gpCard.get("id", "")):
			return gpD
	return null


# Card-widget selection handler: exclusive highlight + the detail pane. A locked card gets
# the locked face (never leaks summary/principle).
# 卡牌控件选中处理：唯一高亮 + 详情栏。未收集卡走锁态卡面（绝不泄漏 summary/principle）。
static func _gpOnCardPicked(gpWidget: GPCodexCardWidget, gpWidgets: Array[GPCodexCardWidget],
		gpEntries: Array, gpDetail: RichTextLabel, gpAnim: GPCodexAnimExport,
		gpLang: String) -> void:
	for gpW in gpWidgets:
		(gpW as GPCodexCardWidget).gpSetSelected((gpW as GPCodexCardWidget) == gpWidget)
	# Batch 3A: the detail fades in on every user selection (a tree-less preselect call is
	# the motion authority's honest no-op — no fade on construction).
	# 批次 3A：每次**用户**选中详情淡入（不入树的预选调用是动效权威的诚实 no-op ——
	# 构建期不淡入）。
	GPCodexCardMotion.gpFadeInDetail(gpDetail)
	var gpCard: Dictionary = (gpEntries[gpWidget.gpIndex] as Dictionary).get("card",
			{}) as Dictionary
	# Batch 4A/4B: the export wrapper follows the selection — locked cards NEVER play (the
	# archetype IS the principle diagram; the locked face must not leak it, same discipline as
	# gpLockedBB). / 批次 4A/4B：导出包装面随选中 —— **锁卡绝不播放**（原型**就是**原理图，锁面绝不泄漏——与 gpLockedBB 同纪律）。
	gpAnim.gpConfigure(gpCard, gpWidget._gpLocked)
	if gpWidget._gpLocked:
		gpDetail.text = GPKnowledgeCardPanel.gpLockedBB(gpCard, gpLang)
		return
	gpDetail.text = gpDetailBB(gpCard, gpLang)


# Locate handler (command gp_locate_card_instances): resolve every matching node on the active
# canvas and select them; pan to the first hit. Zero hits -> an honest inline note, never silence.
# 定位处理（命令 gp_locate_card_instances）：在活动画布解析全部匹配节点并选中；平移至首个命中。
# 零命中 -> 内联如实说明，绝不无声。
static func _gpOnLocate(gpHost: GPShellHost, gpWidgets: Array[GPCodexCardWidget],
		gpEntries: Array, gpInfo: Label) -> void:
	gpInfo.text = ""
	# Manager-hosted codex (no shell host): locating needs an active sheet — say so honestly.
	# 管理器宿主的图鉴（无外壳宿主）：定位需要活动图纸 —— 如实说明。
	if gpHost == null:
		gpInfo.text = I18n.gpTr("codex.locate_no_sheet")
		return
	# The selected card = the highlighted widget. None highlighted -> honest note.
	# 选中卡 = 高亮的卡牌控件。无高亮 -> 如实说明。
	var gpIdx: int = -1
	for gpW in gpWidgets:
		if (gpW as GPCodexCardWidget).gpSelected:
			gpIdx = (gpW as GPCodexCardWidget).gpIndex
			break
	if gpIdx < 0 or gpIdx >= gpEntries.size():
		gpInfo.text = I18n.gpTr("codex.locate_no_card")
		return
	var gpCard: Dictionary = (gpEntries[gpIdx] as Dictionary).get("card", {}) as Dictionary
	var gpCanvas: GPCanvas2D = gpHost.gpActiveCanvas()
	if gpCanvas == null or gpCanvas.gpGraph == null:
		gpInfo.text = I18n.gpTr("codex.locate_no_canvas")
		return
	var gpIds: Array[String] = []
	for gpN in gpCanvas.gpGraph.gpNodes:
		var gpPayload: Dictionary = GPKnowledgeUnlockService.gpPayloadForNode(
				gpN as GPPIDNode)
		if gpPayload.is_empty():
			continue
		if GPKnowledgePack.gpResolveCardId(gpPayload, [gpCard]) == str(gpCard.get("id", "")):
			gpIds.append(str((gpN as GPPIDNode).gpInstanceId))
	if gpIds.is_empty():
		gpInfo.text = I18n.gpTr("codex.locate_none")
		return
	gpCanvas.gpSetSelection(gpIds)
	var gpFirst: GPPIDNode = gpCanvas.gpGraph.gpGetNode(gpIds[0])
	if gpFirst != null and gpCanvas.gpViewController != null:
		gpCanvas.gpViewController.gpPanToWorld(gpFirst.gpPosition)
	gpInfo.text = I18n.gpTr("codex.locate_found") % gpIds.size()


# Honest failure footer: name every skipped pack file + its first error (visible only when
# something actually failed — an empty report must not look like an error).
# 诚实失败脚注：逐个点名被跳过的卡包文件与其首条错误（仅真有失败时可见——空报告不得看起来
# 像报错）。
static func _gpAddSkippedFooter(gpV: VBoxContainer, gpSkipped: PackedStringArray) -> void:
	if gpSkipped.is_empty():
		return
	var gpFoot: Label = Label.new()
	gpFoot.text = "%s\n%s" % [I18n.gpTr("codex.skipped") % gpSkipped.size(),
			"\n".join(gpSkipped)]
	gpFoot.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	gpFoot.custom_minimum_size = Vector2(560.0, 0.0)
	gpFoot.modulate = Color(0.72, 0.55, 0.35)
	gpV.add_child(gpFoot)


# The tier gem glyph (batch C theming). NOT a rarity symbol — it encodes the SAME tier as the
# label beside it (ADR-54 D5: triple encoding, never a gacha visual).
# tier 宝石字形（批次 C 主题化）。**不是**稀有度符号 —— 它与旁边的标签编码同一 tier
#（ADR-54 D5：三重编码，绝不做抽卡视觉）。
static func gpTierGem(gpTier: String) -> String:
	if gpTier == GPKnowledgePack.GP_TIER_VERIFIED:
		return "◆"
	return "◇"


# Tier label (third leg of the triple encoding; stars are the second, the gem comes in batch C).
# tier 文字标签（三重编码的第三重；星数是第二重，宝石随批次 C）。
static func gpTierLabel(gpTier: String) -> String:
	if gpTier == GPKnowledgePack.GP_TIER_VERIFIED:
		return I18n.gpTr("codex.tier_verified")
	return I18n.gpTr("codex.tier_community")


# The detail pane content as BBCode. PURE — string in, string out; headless-testable.
# 详情栏内容（BBCode）。**纯函数**——字符串进、字符串出；headless 可测。
static func gpDetailBB(gpCard: Dictionary, gpLang: String) -> String:
	var gpOut: String = ""
	# Title banner + fallback-language badge (ADR-54 D2: UI marks a shown-in-fallback card).
	# 标题横幅 + 回退语言徽记（ADR-54 D2：UI 标记「以回退语言展示」）。
	var gpTitleField: Dictionary = gpCard.get("title", {}) as Dictionary
	var gpTitle: String = GPKnowledgePack.gpText(gpTitleField, gpLang)
	gpOut += "[b]%s[/b]" % gpTitle
	if not GPKnowledgePack.gpTextHas(gpTitleField, gpLang):
		gpOut += "  [i](%s)[/i]" % gpLang.to_upper()
	# Tier gem + label + depth stars + category badges — the identity line.
	# tier 宝石 + 标签 + 专业深度星数 + 类别徽记 —— 身份行。
	var gpTier: String = str(gpCard.get("tier", ""))
	gpOut += "\n%s %s · %s" % [gpTierGem(gpTier), gpTierLabel(gpTier), gpStars(gpCard)]
	var gpCats: PackedStringArray = _gpCategories(gpCard)
	if not gpCats.is_empty():
		gpOut += " · %s" % ", ".join(gpCats)
	# Summary. / 摘要。
	gpOut += "\n\n[b]%s[/b]\n%s" % [I18n.gpTr("codex.section_summary"),
			GPKnowledgePack.gpText(gpCard.get("summary", {}) as Dictionary, gpLang)]
	# Principle. / 原理。
	gpOut += "\n\n[b]%s[/b]\n%s" % [I18n.gpTr("codex.section_principle"),
			GPKnowledgePack.gpText(gpCard.get("principle", {}) as Dictionary, gpLang)]
	# Typical parameters: "name — value unit (note)". / 典型参数："名称 — 值 单位（备注）"。
	var gpParams: Array = gpCard.get("typical_params", []) as Array
	if not gpParams.is_empty():
		gpOut += "\n\n[b]%s[/b]" % I18n.gpTr("codex.section_params")
		for gpP in gpParams:
			var gpPd: Dictionary = gpP as Dictionary
			var gpLine: String = "• %s — %s" % [
					GPKnowledgePack.gpText(gpPd.get("name", {}) as Dictionary, gpLang),
					str(gpPd.get("value", ""))]
			if str(gpPd.get("unit", "")) != "":
				gpLine += " %s" % str(gpPd.get("unit", ""))
			if gpPd.has("note"):
				gpLine += "（%s）" % GPKnowledgePack.gpText(
						gpPd.get("note", {}) as Dictionary, gpLang)
			gpOut += "\n%s" % gpLine
	# Optional bilingual lists. / 可选双语列表。
	gpOut += _gpBiListBB(gpCard, "safety_points", "codex.section_safety", gpLang)
	gpOut += _gpBiListBB(gpCard, "mistakes", "codex.section_mistakes", gpLang)
	# Provenance footer. / 溯源脚注。
	gpOut += "\n\n[i]%s · %s · rev %s[/i]" % [str(gpCard.get("author", "")),
			str(gpCard.get("license", "")), str(gpCard.get("rev", ""))]
	return gpOut


# One optional bilingual list as a BBCode section. / 一节可选双语列表的 BBCode。
static func _gpBiListBB(gpCard: Dictionary, gpKey: String, gpI18nKey: String,
		gpLang: String) -> String:
	var gpArr: Variant = gpCard.get(gpKey, null)
	if not (gpArr is Array) or (gpArr as Array).is_empty():
		return ""
	var gpOut: String = "\n\n[b]%s[/b]" % I18n.gpTr(gpI18nKey)
	for gpItem in gpArr as Array:
		gpOut += "\n• %s" % GPKnowledgePack.gpText(gpItem as Dictionary, gpLang)
	return gpOut


# Depth stars: author-declared difficulty (default community=2 / verified=3), clamped 1..5.
# PUBLIC since ADR-55 batch 2A: the codex card widget reuses this (no cross-private call).
# CONTENT DEPTH, never rarity (ADR-54 D5 red line ⑤).
# 专业深度星数：作者声明的 difficulty（缺省 community=2 / verified=3），夹取 1..5。
# ADR-55 批次 2A 起公开：图鉴卡牌控件复用（避免跨私有调用）。
# 这是**内容深度**，绝非稀有度（ADR-54 D5 红线⑤）。
static func gpStars(gpCard: Dictionary) -> String:
	var gpN: int = 3 if str(gpCard.get("tier", "")) == GPKnowledgePack.GP_TIER_VERIFIED else 2
	var gpV: Variant = gpCard.get("difficulty", null)
	if gpV is float or gpV is int:
		gpN = clampi(int(round(float(gpV))), GPKnowledgePack.GP_DIFFICULTY_MIN,
				GPKnowledgePack.GP_DIFFICULTY_MAX)
	return "★".repeat(gpN) + "☆".repeat(GPKnowledgePack.GP_DIFFICULTY_MAX - gpN)


# The card's match categories (deduped, load order). / 该卡匹配规则里的类别（去重，保持顺序）。
static func _gpCategories(gpCard: Dictionary) -> PackedStringArray:
	var gpOut: PackedStringArray = PackedStringArray()
	for gpR in gpCard.get("match", []) as Array:
		var gpCat: String = str((gpR as Dictionary).get("category", ""))
		if gpCat != "" and not gpOut.has(gpCat):
			gpOut.append(gpCat)
	return gpOut
