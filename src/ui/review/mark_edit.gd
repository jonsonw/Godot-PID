class_name GPMarkEdit
extends RefCounted
# Copyright © 2026 Jonson Wang
#
# Pure GEOMETRY helpers for the mark EDIT session (selection / hit test / handles / drag).
# All static, all stateless — GPMarkLayer owns every piece of state; the canvas is passed
# in explicitly wherever a world<->screen conversion is needed. Extracted so the layer
# stays under the ADR-47 file budget.
# 红笔**编辑几何**助手（选中 / 命中 / 手柄 / 拖拽）。全部静态、全部无状态 —— 状态归
# GPMarkLayer 所有；需要世界↔屏幕换算处显式传入画布。抽出此文件使层保持 ADR-47 行预算内。
#
# All hit / handle math is in SCREEN space (the pointer's space); point arrays passed in
# or out of mark dicts stay in WORLD space.
# 命中与手柄计算都在**屏幕系**（指针的空间）；进出标注字典的点列一律**世界系**。
#
# Coding rule: every variable declares its type explicitly; every function is static.
# 编码规范：所有变量显式声明类型；函数全部静态。

# Hit tolerance, screen px. / 命中容差（屏幕像素）。
const GP_TOL: float = 8.0
# Handle half-size, screen px. / 手柄半边长（屏幕像素）。
const GP_HANDLE: float = 5.0
# Text look constants — MUST mirror the renderer (font px at zoom 1, baseline drop, pad).
# One look, decided once; the renderer and the hit test share it.
# 文字外观常量 —— 渲染与命中共用，只定一次。
const GP_TEXT_FONT: int = 16
const GP_TEXT_DROP: float = 14.0
const GP_TEXT_PAD: float = 2.0
# The red pen's ink constants (WORLD units — multiplied by the live zoom when drawn).
# 红笔墨水常量（**世界单位** —— 绘制时乘实时缩放）。
const GP_PEN_COLOR: Color = Color(0.85, 0.1, 0.1, 0.9)
const GP_PEN_WIDTH: float = 2.5
const GP_HEAD_LEN: float = 14.0
const GP_HEAD_W: float = 5.0


# Distance from p to segment ab. / 点 p 到线段 ab 的距离。
static func gpDistToSeg(gpP: Vector2, gpA: Vector2, gpB: Vector2) -> float:
	var gpAb: Vector2 = gpB - gpA
	var gpLen2: float = gpAb.length_squared()
	if gpLen2 == 0.0:
		return gpP.distance_to(gpA)
	var gpT: float = clampf((gpP - gpA).dot(gpAb) / gpLen2, 0.0, 1.0)
	return gpP.distance_to(gpA + gpAb * gpT)


# Min distance from p to a polyline (screen pts). / 点 p 到折线（屏幕点列）的最小距离。
static func gpStrokeDist(gpScrPts: Array, gpP: Vector2) -> float:
	if gpScrPts.is_empty():
		return INF
	if gpScrPts.size() == 1:
		return gpP.distance_to(gpScrPts[0] as Vector2)
	var gpBest: float = INF
	for gpI in range(1, gpScrPts.size()):
		gpBest = minf(gpBest, gpDistToSeg(gpP,
			gpScrPts[gpI - 1] as Vector2, gpScrPts[gpI] as Vector2))
	return gpBest


# One mark's points converted to screen space. / 一条标注的点列换算到屏幕系。
static func gpScreenPts(gpM: Dictionary, gpCanvas: GPCanvas2D) -> Array:
	var gpOut: Array = []
	var gpNorm: Dictionary = GPReviewMark.gpNormalize(gpM)
	if gpNorm.is_empty():
		return gpOut
	for gpRawP in gpNorm.get("pts", []) as Array:
		var gpP: Array = gpRawP as Array
		gpOut.append(gpCanvas.gpScreenFromWorld(Vector2(float(gpP[0]), float(gpP[1]))))
	return gpOut


# One text mark's on-screen bbox (2026-11-26 ruling: text was unselectable — the old hit
# test measured the single anchor point, which the text BODY never covers). The rect is
# computed from the same constants the renderer draws with.
# 一条文字标注的屏幕包围盒（2026-11-26 拍板：文字选不中 —— 旧命中只量**单锚点**，文字
# 本体永远盖不住）。矩形用与渲染器相同的常量计算。
static func gpTextRect(gpM: Dictionary, gpCanvas: GPCanvas2D) -> Rect2:
	var gpNorm: Dictionary = GPReviewMark.gpNormalize(gpM)
	if gpNorm.is_empty() or str(gpNorm.get("kind", "")) != GPReviewMark.GP_KIND_TEXT:
		return Rect2()
	var gpPts: Array = gpNorm.get("pts", []) as Array
	if gpPts.is_empty():
		return Rect2()
	var gpP: Array = gpPts[0] as Array
	var gpAnchor: Vector2 = gpCanvas.gpScreenFromWorld(
		Vector2(float(gpP[0]), float(gpP[1])))
	var gpZoom: float = maxf(gpCanvas.gpViewZoom, 0.01)
	var gpFont: Font = ThemeDB.fallback_font
	var gpW: float = gpFont.get_string_size(str(gpNorm.get("text", "")),
		HORIZONTAL_ALIGNMENT_LEFT, -1, int(GP_TEXT_FONT * gpZoom)).x
	return Rect2(gpAnchor + Vector2(-GP_TEXT_PAD, (GP_TEXT_DROP - GP_TEXT_FONT) * gpZoom),
		Vector2(gpW + GP_TEXT_PAD * 2.0, GP_TEXT_FONT * 1.3 * gpZoom))


# The topmost mark under a screen point (reverse order = draw order); "" when none.
# Text marks hit by BODY (bbox), strokes by distance to the polyline.
# 命中某条标注（自顶向下 = 绘制序的逆序）；未中返回 ""。文字标注按**本体**（包围盒）
# 命中，笔迹按折线距离命中。
static func gpHitMark(gpMarks: Array, gpSheetId: String, gpCanvas: GPCanvas2D,
		gpPos: Vector2) -> String:
	var gpSheet: Array = GPReviewMark.gpForSheet(gpMarks, gpSheetId)
	for gpI in range(gpSheet.size() - 1, -1, -1):
		var gpM: Dictionary = gpSheet[gpI] as Dictionary
		if str(gpM.get("kind", "")) == GPReviewMark.GP_KIND_TEXT:
			if gpTextRect(gpM, gpCanvas).has_point(gpPos):
				return str(gpM.get("id", ""))
			continue
		if gpStrokeDist(gpScreenPts(gpM, gpCanvas), gpPos) <= GP_TOL:
			return str(gpM.get("id", ""))
	return ""


# Endpoint handles (screen) of an editable mark: both ends for line / arrow, the single
# anchor for text. Freehand carries no handles — it moves as a whole.
# 可编辑标注的端点手柄（屏幕系）：直线 / 箭头两端、文字单锚点。自由笔无手柄 —— 只能整体拖移。
static func gpHandles(gpM: Dictionary, gpCanvas: GPCanvas2D) -> Array:
	var gpNorm: Dictionary = GPReviewMark.gpNormalize(gpM)
	if gpNorm.is_empty() or str(gpNorm.get("kind", "")) == GPReviewMark.GP_KIND_FREEHAND:
		return []
	return gpScreenPts(gpM, gpCanvas)


# Index of the handle under pos (-1 = none). / pos 压住的手柄序号（-1 = 无）。
static func gpHandleAt(gpHandles: Array, gpPos: Vector2) -> int:
	for gpI in range(gpHandles.size()):
		if gpPos.distance_to(gpHandles[gpI] as Vector2) <= GP_TOL:
			return gpI
	return -1


# Translate every point. / 平移全部点。
static func gpTranslated(gpWorldPts: Array, gpDelta: Vector2) -> Array:
	var gpOut: Array = []
	for gpRawP in gpWorldPts:
		gpOut.append((gpRawP as Vector2) + gpDelta)
	return gpOut


# Replace the point at gpIdx. / 替换 gpIdx 处的点。
static func gpWithPoint(gpWorldPts: Array, gpIdx: int, gpV: Vector2) -> Array:
	var gpOut: Array = gpWorldPts.duplicate()
	if gpIdx >= 0 and gpIdx < gpOut.size():
		gpOut[gpIdx] = gpV
	return gpOut


# World-space Vector2 points of one mark (normalized). / 一条标注的世界系 Vector2 点列（已归一化）。
static func gpWorldPts(gpM: Dictionary) -> Array:
	var gpOut: Array = []
	var gpNorm: Dictionary = GPReviewMark.gpNormalize(gpM)
	for gpRawP in gpNorm.get("pts", []) as Array:
		var gpP: Array = gpRawP as Array
		gpOut.append(Vector2(float(gpP[0]), float(gpP[1])))
	return gpOut


# Selection adornments as RECT PRIMITIVES in LOCAL (screen) space: freehand = one outline
# rect around the bbox; other kinds = one white-filled + one rim rect per endpoint. The
# layer only draws — the geometry math lives here.
# 选中装饰为**本地（屏幕）系**的矩形图元：自由笔 = 包围盒描边矩形；其它笔型 = 每端点
# 白底 + 红边两个矩形。层只管画 —— 几何计算住这里。
static func gpSelPrims(gpM: Dictionary, gpCanvas: GPCanvas2D, gpRim: Color) -> Array:
	var gpPts: Array = gpWorldPts(gpM)
	if gpPts.is_empty():
		return []
	var gpOut: Array = []
	var gpNorm: Dictionary = GPReviewMark.gpNormalize(gpM)
	if str(gpNorm.get("kind", "")) == GPReviewMark.GP_KIND_FREEHAND:
		var gpMin: Vector2 = gpCanvas.gpScreenFromWorld(gpPts[0] as Vector2)
		var gpMax: Vector2 = gpMin
		for gpRawP in gpPts:
			var gpS: Vector2 = gpCanvas.gpScreenFromWorld(gpRawP as Vector2)
			gpMin = Vector2(minf(gpMin.x, gpS.x), minf(gpMin.y, gpS.y))
			gpMax = Vector2(maxf(gpMax.x, gpS.x), maxf(gpMax.y, gpS.y))
		gpOut.append({"rect": Rect2(gpMin - Vector2(4.0, 4.0),
			gpMax - gpMin + Vector2(8.0, 8.0)), "color": gpRim, "filled": false})
		return gpOut
	for gpRawP2 in gpPts:
		var gpS2: Vector2 = gpCanvas.gpScreenFromWorld(gpRawP2 as Vector2)
		var gpRect: Rect2 = Rect2(gpS2 - Vector2(GP_HANDLE, GP_HANDLE),
			Vector2(GP_HANDLE * 2.0, GP_HANDLE * 2.0))
		gpOut.append({"rect": gpRect, "color": Color.WHITE, "filled": true})
		gpOut.append({"rect": gpRect, "color": gpRim, "filled": false})
	# Text: the BODY bbox outline first (2026-11-26 ruling — select what you SEE), then
	# the anchor handle for repositioning.
	# 文字：先画**本体**包围盒描边（2026-11-26 拍板 —— 选中所见），再画锚点手柄供移位。
	if str(gpNorm.get("kind", "")) == GPReviewMark.GP_KIND_TEXT:
		gpOut.append({"rect": gpTextRect(gpM, gpCanvas), "color": gpRim, "filled": false})
	return gpOut


# Whether two point lists differ enough to count as an edit. / 两份点列差异是否足以算作修改。
static func gpMoved(gpA: Array, gpB: Array) -> bool:
	if gpA.size() != gpB.size():
		return true
	for gpI in range(gpA.size()):
		if (gpA[gpI] as Vector2).distance_to(gpB[gpI] as Vector2) > 0.01:
			return true
	return false


# ---- ink drawing / 墨水绘制 ----
# The renderer primitives, here so mark_layer stays under the ADR-47 budget. INK SCALES
# WITH THE DRAWING (world units × live zoom — the same fix the symbols got); selection
# adornments stay SCREEN-constant (UI affordances, not ink). gpCi is the layer that owns
# draw_*; gpCanvas supplies the zoom.
# 渲染原语住这里，使 mark_layer 保持 ADR-47 预算内。**墨水随图纸缩放**（世界单位 × 实时
# 缩放 —— 图元同款修法）；选中装饰**屏幕恒定**（可及性 UI，不是墨水）。gpCi 是持有 draw_*
# 的层；gpCanvas 供给缩放。

static func gpZoomOf(gpCanvas: GPCanvas2D) -> float:
	return maxf(gpCanvas.gpViewZoom, 0.01)


static func gpDrawStroke(gpCi: CanvasItem, gpCanvas: GPCanvas2D, gpPts: Array,
		gpKind: String, gpInk: Color = GP_PEN_COLOR) -> void:
	if gpPts.size() < 2:
		return
	var gpW: float = GP_PEN_WIDTH * gpZoomOf(gpCanvas)
	match gpKind:
		GPReviewMark.GP_KIND_ARROW:
			gpDrawArrowHead(gpCi, gpCanvas, gpPts[0] as Vector2, gpPts[1] as Vector2, gpInk)
			gpCi.draw_line(gpPts[0] as Vector2, gpPts[1] as Vector2, gpInk, gpW, true)
		_:
			for gpI in range(1, gpPts.size()):
				gpCi.draw_line(gpPts[gpI - 1] as Vector2, gpPts[gpI] as Vector2,
					gpInk, gpW, true)


static func gpDrawArrowHead(gpCi: CanvasItem, gpCanvas: GPCanvas2D, gpA: Vector2,
		gpB: Vector2, gpInk: Color = GP_PEN_COLOR) -> void:
	var gpDir: Vector2 = (gpB - gpA).normalized()
	if gpDir == Vector2.ZERO:
		return
	var gpZoom: float = gpZoomOf(gpCanvas)
	var gpSide: Vector2 = Vector2(-gpDir.y, gpDir.x)
	var gpLen: float = GP_HEAD_LEN * gpZoom
	var gpW: float = GP_HEAD_W * gpZoom
	gpCi.draw_colored_polygon(PackedVector2Array([
		gpB, gpB - gpDir * gpLen + gpSide * gpW, gpB - gpDir * gpLen - gpSide * gpW,
	]), gpInk)


static func gpDrawText(gpCi: CanvasItem, gpCanvas: GPCanvas2D, gpAt: Vector2,
		gpText: String, gpInk: Color = GP_PEN_COLOR) -> void:
	# The font size is chosen from the LIVE zoom (world-constant ink) — the very sizing
	# scheme the symbol tags use; oversampling keeps the glyphs crisp at every zoom.
	# ThemeDB.fallback_font — the SAME font gpTextRect measures with; hit and glyphs
	# must never disagree.
	# 字号由**实时缩放**选定（世界恒定墨水）—— 正是位号文字的字号方案；过采样保证字形
	# 任意缩放下清晰。ThemeDB.fallback_font —— 与 gpTextRect 测量**同一字体**。
	var gpZoom: float = gpZoomOf(gpCanvas)
	gpCi.draw_string(ThemeDB.fallback_font,
		gpAt + Vector2(0.0, GP_TEXT_DROP * gpZoom), gpText,
		HORIZONTAL_ALIGNMENT_LEFT, -1, int(GP_TEXT_FONT * gpZoom), gpInk)
