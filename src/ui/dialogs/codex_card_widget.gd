class_name GPCodexCardWidget
extends Control
# Copyright © 2026 Jonson Wang
# ONE KNOWLEDGE CARD rendered as a real card-game card (ADR-55 batch 2A): colored frame +
# tinted art panel + name banner + gem/stars identity row + provenance footer. The visual
# language follows the user's reference: VERIFIED = amber frame + golden gem, COMMUNITY =
# teal frame + blue gem, LOCKED (uncollected) = dashed gray frame + "?" silhouette. The gem
# and stars still encode tier + CONTENT DEPTH only (ADR-54 D5 red lines: no gacha, no rarity).
# 一张知识卡按**真卡牌**呈现（ADR-55 批次 2A）：彩框 + 着色图面 + 名牌横幅 + 宝石/星数身份行 +
# 溯源脚注。视觉语言对齐用户参考图：认证 = 琥珀金框 + 金宝石；社区 = 青蓝框 + 蓝宝石；
# 未收集 = 灰虚线框 + 「?」剪影。宝石与星数仍只编码 tier 与**内容深度**（ADR-54 D5 红线：
# 不抽卡、无稀有度）。
#
# The widget is PURE PRESENTATION: it reads the card dict + a locked flag, draws itself, and
# emits gpPicked on click. No store, no Settings write, no pack logic.
# 本控件是**纯呈现**：只读卡字典 + 锁标志，自绘并点击发射 gpPicked。不碰 store、不写
# Settings、零卡包逻辑。
#
# S2 pin: this file is a dialog-face widget — no shell-contract member, no canvas imports.
# S2 钉：本文件是弹窗面控件 —— 无外壳契约成员，零画布引入。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# Fired on left click (the board routes it to the detail pane).
# 左键点击发射（看板据此路由到详情栏）。
signal gpPicked(gpWidget: GPCodexCardWidget)

const GP_CARD_SIZE: Vector2 = Vector2(172.0, 244.0)
# Palette — amber/teal/gray from the reference sheet. / 调色 —— 参考图的琥珀/青蓝/灰。
const GP_FRAME_VERIFIED: Color = Color(0.80, 0.62, 0.18)
const GP_ART_VERIFIED: Color = Color(0.99, 0.95, 0.86)
const GP_FRAME_COMMUNITY: Color = Color(0.36, 0.58, 0.76)
const GP_ART_COMMUNITY: Color = Color(0.90, 0.95, 0.99)
const GP_FRAME_LOCKED: Color = Color(0.60, 0.62, 0.66)
const GP_ART_LOCKED: Color = Color(0.92, 0.93, 0.95)
const GP_BANNER_LOCKED: Color = Color(0.66, 0.69, 0.73)
const GP_TEXT_ON_BANNER: Color = Color(1.0, 1.0, 1.0)
const GP_TEXT_MUTED: Color = Color(0.42, 0.44, 0.50)
const GP_SELECT_ACCENT: Color = Color(0.98, 0.98, 1.0)

var gpCardId: String = ""
var gpIndex: int = -1
var gpSelected: bool = false
var _gpCard: Dictionary = {}
var _gpLang: String = "zh"
var _gpLocked: bool = false
var _gpHover: bool = false
# Real symbol art (ADR-55 batch 2C): the spec of the FIRST library def matching the card, or
# {} when no def matches / the card is locked (locked keeps the "?" silhouette).
# 真实符号图面（ADR-55 批次 2C）：匹配本卡的首个库 def 的 spec；无匹配 def 或锁态时为
# {}（锁态保持「?」剪影）。
var _gpArtSpec: Dictionary = {}
# Batch 3C: this card NEWLY crossed the unlock boundary since the last codex visit — the
# builder flags it and the motion authority celebrates on tree entry (flip + dissolve +
# stardust INSTEAD of the plain entrance). Re-setup clears it.
# 批次 3C：本卡自上次打开图鉴以来**新近**跨过解锁边界 —— 构建器打标，动效权威在入树时
# 庆祝（翻转 + 溶解 + 星尘**替代**普通入场）。重配即清除。
var gpCelebrate: bool = false


# Configure one card face. Idempotent-safe (setup again = redraw with new data).
# 配置一张卡面。可重复调用（重配 = 用新数据重绘）。
func gpSetup(gpCard: Dictionary, gpLang: String, gpLocked: bool,
		gpDef: GPSymbolDef = null) -> void:
	_gpCard = gpCard
	_gpLang = gpLang
	_gpLocked = gpLocked
	gpCardId = str(gpCard.get("id", ""))
	_gpArtSpec = {}
	if not gpLocked and gpDef != null:
		_gpArtSpec = GPShapeSpec.gpBuild(gpDef.gpShapes)
	custom_minimum_size = GP_CARD_SIZE
	mouse_filter = Control.MOUSE_FILTER_STOP
	# Batch 3B: the FACE material rides the lock state — locked wears the low-frequency
	# grain constantly, collected wears NOTHING (sheen attaches only during hover/selected,
	# rest = zero GPU cost, spec §6A.2 discipline ②). Re-setup strips any stale effect AND
	# any stale celebration flag (batch 3C).
	# 批次 3B：**卡面材质随锁态** —— 锁卡低频常驻灰噪，已收集卡**不穿**材质（流光仅在
	# 悬停/选中期间挂上，静止 = 零 GPU 成本，规格 §6A.2 纪律②）。重配剥离任何残留效果
	# 与残留庆祝标志（批次 3C）。
	gpCelebrate = false
	remove_meta(GPCodexCardMaterials.GP_META_MAT_KIND)
	material = null
	if _gpLocked:
		material = GPCodexCardMaterials.gpLockedMaterial(
				GPCodexCardMaterials.gpThemeIsDark())
		set_meta(GPCodexCardMaterials.GP_META_MAT_KIND, GPCodexCardMaterials.GP_KIND_LOCKED)
	if mouse_entered.get_connections().is_empty():
		mouse_entered.connect(_gpOnHover.bind(true))
		mouse_exited.connect(_gpOnHover.bind(false))
		resized.connect(_gpOnResized)
	queue_redraw()


# Scale pivots on the card CENTER — hover/entrance zoom must not walk sideways.
# scale 以卡**中心**为轴 —— 悬停/入场的缩放不得横向漂移。
func _gpOnResized() -> void:
	pivot_offset = size * 0.5


# Selection state (the board owns exclusive selection; this repaints AND rides the motion
# authority — batch 3A). / 选中态（看板持有唯一选中权；本方法重绘并走动效权威 —— 批次 3A）。
func gpSetSelected(gpOn: bool) -> void:
	if gpSelected != gpOn:
		gpSelected = gpOn
		GPCodexCardMotion.gpApplyCardState(self, _gpHover, gpSelected)
		# Batch 3B: the sheen rides the SAME state source (hover or selected), LOCKED cards
		# are refused — grain never sparkles (ADR-54: collection state, not rarity).
		# 批次 3B：流光与**同一状态源**联动（悬停或选中）；锁卡被拒 —— 灰噪绝不闪光
		#（ADR-54：收集状态，非稀有度）。
		GPCodexCardMaterials.gpApplySheen(self, (gpSelected or _gpHover) and not _gpLocked)
		queue_redraw()


func _gpOnHover(gpInside: bool) -> void:
	_gpHover = gpInside
	GPCodexCardMotion.gpApplyCardState(self, _gpHover, gpSelected)
	# Batch 3B: sheen attach/restore rides the hover edge (tree-less calls are the
	# materials authority's honest no-op — headless pins never see a mid-effect face).
	# 批次 3B：流光的挂/还原随悬停沿触发（不入树调用是材质权威的诚实 no-op ——
	# headless 钉面绝看不到效果中间态）。
	GPCodexCardMaterials.gpApplySheen(self, (gpSelected or _gpHover) and not _gpLocked)
	queue_redraw()


func _gui_input(gpEvent: InputEvent) -> void:
	if gpEvent is InputEventMouseButton and (gpEvent as InputEventMouseButton).pressed \
			and (gpEvent as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		gpPicked.emit(self)
		accept_event()


func _draw() -> void:
	var gpW: float = size.x if size.x > 1.0 else GP_CARD_SIZE.x
	var gpH: float = size.y if size.y > 1.0 else GP_CARD_SIZE.y
	var gpRect: Rect2 = Rect2(Vector2(1.5, 1.5), Vector2(gpW - 3.0, gpH - 3.0))
	var gpFrame: Color = GP_FRAME_LOCKED if _gpLocked else (
			GP_FRAME_VERIFIED if str(_gpCard.get("tier", "")) == GPKnowledgePack.GP_TIER_VERIFIED
			else GP_FRAME_COMMUNITY)
	# Hover/selected feedback lifts the frame brightness. / 悬停/选中提亮边框。
	var gpBright: float = 1.15 if (gpSelected or _gpHover) else 1.0
	gpFrame = gpFrame.lightened(0.15 * (gpBright - 1.0) * 4.0)
	if _gpLocked:
		_gpDrawDashedRect(gpRect, GP_FRAME_LOCKED, 3.0)
	else:
		draw_style_box(_gpBox(gpFrame, gpFrame, 12.0), gpRect.grow(1.5))
	# Art panel with the tier gem (or the "?" silhouette when locked).
	# 图面：tier 宝石（未收集时为「?」剪影）。
	var gpArt: Rect2 = Rect2(gpRect.position + Vector2(8.0, 8.0),
			Vector2(gpRect.size.x - 16.0, gpRect.size.y * 0.50))
	draw_style_box(_gpBox(gpFrame, GP_ART_LOCKED if _gpLocked
			else (GP_ART_VERIFIED if gpFrame == GP_FRAME_VERIFIED else GP_ART_COMMUNITY),
			8.0), gpArt)
	var gpFont: Font = ThemeDB.fallback_font
	# Real symbol art when a def matched (line-art: fill = the art panel itself, stroke =
	# the frame color deepened); the tier gem stays the fallback + the identity-row leg.
	# 有匹配 def 时画**真实符号**（线稿风：填充 = 图面底色本身，描边 = 加深的框色）；
	# tier 宝石仍是兜底 + 身份行的一重编码。
	if not _gpArtSpec.is_empty():
		GPSymbolPainter.gpDrawShape(self, _gpArtSpec, gpArt.grow(-6.0),
				GP_ART_VERIFIED if gpFrame == GP_FRAME_VERIFIED else GP_ART_COMMUNITY,
				gpFrame.darkened(0.35), 1.5)
	else:
		var gpGlyph: String = "?" if _gpLocked else GPKnowledgeCodex.gpTierGem(
				str(_gpCard.get("tier", "")))
		var gpGemColor: Color = GP_FRAME_LOCKED if _gpLocked else gpFrame
		draw_string(gpFont, Vector2(gpArt.position.x, gpArt.position.y + gpArt.size.y * 0.68),
				gpGlyph, HORIZONTAL_ALIGNMENT_CENTER, gpArt.size.x, 52, gpGemColor)
	# Name banner. / 名牌横幅。
	var gpTitle: String = GPKnowledgePack.gpText(
			_gpCard.get("title", {}) as Dictionary, _gpLang)
	var gpBanner: Rect2 = Rect2(Vector2(gpRect.position.x + 10.0,
			gpArt.position.y + gpArt.size.y + 6.0),
			Vector2(gpRect.size.x - 20.0, 30.0))
	draw_style_box(_gpBox(gpFrame, GP_BANNER_LOCKED if _gpLocked else gpFrame, 8.0), gpBanner)
	draw_string(gpFont, gpBanner.position + Vector2(0.0, 21.0),
			"?" if _gpLocked else gpTitle, HORIZONTAL_ALIGNMENT_CENTER,
			gpBanner.size.x, 15, GP_TEXT_ON_BANNER)
	# Identity row: gem + stars + tier label (or "★n · 未收集" when locked).
	# 身份行：宝石 + 星数 + tier 标签（未收集时「★n · 未收集」）。
	var gpIdY: float = gpBanner.position.y + gpBanner.size.y + 16.0
	var gpStars: String = GPKnowledgeCodex.gpStars(_gpCard)
	var gpLine: String = "%s %s %s" % [GPKnowledgeCodex.gpTierGem(str(_gpCard.get("tier", ""))),
			gpStars, GPKnowledgeCodex.gpTierLabel(str(_gpCard.get("tier", "")))]
	if _gpLocked:
		gpLine = "%s · %s" % [gpStars, I18n.gpTr("codex.uncollected")]
	draw_string(gpFont, Vector2(gpRect.position.x, gpIdY), gpLine,
			HORIZONTAL_ALIGNMENT_CENTER, gpRect.size.x, 13, GP_TEXT_MUTED)
	# Provenance footer (author · license), or the unlock hint when locked. The hint honours
	# the card's own "unlock_hint" (milestone cards unlock by BEHAVIOR, not placement —
	# W20 stage 1) and falls back to the generic "place to unlock".
	# 溯源脚注（作者 · 许可证）；未收集时为解锁提示。提示优先用卡自带的 "unlock_hint"
	#（成就卡靠**行为**解锁而非放置 —— W20 阶段 1），缺省回退通用「放置后解锁」。
	var gpFoot: String = "%s · %s" % [
			str(_gpCard.get("author", "")), str(_gpCard.get("license", ""))]
	if _gpLocked:
		var gpHint: String = GPKnowledgePack.gpText(
				_gpCard.get("unlock_hint", {}) as Dictionary, _gpLang)
		gpFoot = gpHint if gpHint != "" else I18n.gpTr("codex.locked_hint")
	draw_string(gpFont, Vector2(gpRect.position.x, gpIdY + 18.0), gpFoot,
			HORIZONTAL_ALIGNMENT_CENTER, gpRect.size.x, 11, GP_TEXT_MUTED)


# A StyleBoxFlat with the given border + bg + corner radius (one helper, many faces).
# 给定边框/底色/圆角的 StyleBoxFlat（一个助手，多处卡面）。
func _gpBox(gpBorder: Color, gpBg: Color, gpRadius: float) -> StyleBoxFlat:
	var gpSb: StyleBoxFlat = StyleBoxFlat.new()
	gpSb.border_color = gpBorder
	gpSb.set_border_width_all(3)
	gpSb.bg_color = gpBg
	gpSb.set_corner_radius_all(int(gpRadius))
	return gpSb


# A dashed rectangle stroke (the uncollected frame). Straight segments only — good enough
# at card scale and honest about being a silhouette.
# 虚线矩形描边（未收集框）。仅直线段 —— 卡牌尺度下足够，剪影语义诚实。
func _gpDrawDashedRect(gpRect: Rect2, gpColor: Color, gpWidth: float) -> void:
	var gpDash: float = 7.0
	var gpGap: float = 5.0
	var gpCorners: Array = [
		[gpRect.position, Vector2(gpRect.end.x, gpRect.position.y)],
		[Vector2(gpRect.end.x, gpRect.position.y), gpRect.end],
		[gpRect.end, Vector2(gpRect.position.x, gpRect.end.y)],
		[Vector2(gpRect.position.x, gpRect.end.y), gpRect.position],
	]
	for gpEdge: Array in gpCorners:
		var gpA: Vector2 = gpEdge[0] as Vector2
		var gpB: Vector2 = gpEdge[1] as Vector2
		var gpLen: float = (gpB - gpA).length()
		var gpDir: Vector2 = (gpB - gpA).normalized()
		var gpT: float = 0.0
		while gpT < gpLen:
			var gpSeg: float = minf(gpDash, gpLen - gpT)
			draw_line(gpA + gpDir * gpT, gpA + gpDir * (gpT + gpSeg), gpColor, gpWidth)
			gpT += gpDash + gpGap
