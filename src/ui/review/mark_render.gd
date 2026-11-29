class_name GPMarkRender
extends RefCounted
# Copyright © 2026 Jonson Wang
#
# The red-pen mark RENDER DECISIONS (2026-11-29 binding ruling): whether a mark draws at
# all, in which ink, and with which balloon tag — extracted from GPMarkLayer so the layer
# stays inside its ADR-47 line budget. All static; the CanvasItem that owns draw_* and the
# canvas that owns the world<->screen conversion are passed in explicitly.
# 红笔标注的**渲染决策**（2026-11-29 挂靠拍板）：一笔标注画不画、用什么墨、带不带气泡号
# 牌 —— 自 GPMarkLayer 抽出，使层保持 ADR-47 行预算内。全部静态；持有 draw_* 的 CanvasItem
# 与负责世界↔屏幕换算的画布均显式传入。
#
# The per-mark VISIBILITY / INK law (the 2026-11-26 layer ruling, refined per-mark by the
# 2026-11-29 binding):
#   edit mode                       -> always draw (the reviewer must see what they edit);
#   bound + closed                  -> hide (its loop is shut — unless the layer toggle ON);
#   bound + rejected                -> draw GRAY, always visible (2026-11-29 ruling: the
#                                      designer must see WHY it was rejected);
#   unbound                         -> hide iff the sheet is loop-closed and layer OFF.
# 逐笔**可见性 / 墨色**法则（2026-11-26 图层拍板，2026-11-29 挂靠细化）：
#   编辑模式                        -> 恒画（校审者必须看得见自己正在编辑的东西）；
#   已挂靠 + closed                 -> 隐藏（闭环已关 —— 图层开关打开除外）；
#   已挂靠 + rejected               -> **灰墨**恒显（2026-11-29 拍板：设计者要看拒绝原因）；
#   未挂靠                          -> 图纸闭环且图层关闭时隐藏。
#
# Balloons are SCREEN-CONSTANT (r=11 px) — a UI affordance like the selection rim, not ink.
# 气泡**屏幕恒定**（r=11 px）—— 与选中描边同类的可及性 UI，不是墨水。
#
# Coding rule: every variable declares its type explicitly; every function is static.
# 编码规范：所有变量显式声明类型；函数全部静态。

# The gray ink of a REJECTED comment's marks (2026-11-29 ruling).
# rejected 意见标注的**灰墨**（2026-11-29 拍板）。
const GP_GRAY_INK: Color = Color(0.55, 0.55, 0.55, 0.85)

# Balloon look (screen px). / 气泡外观（屏幕像素）。
const GP_BALLOON_R: float = 11.0
const GP_BALLOON_FONT: int = 11


# Draw ONE mark under the binding law; returns the normalized mark ({} when refused or
# hidden — the caller uses the id only). gpBind = GPReviewCoordinator.gpBindingMap().
# 按挂靠法则绘制一条标注；返回归一化标注（被拒 / 隐藏时为 {} —— 调用方只用其 id）。
# gpBind = GPReviewCoordinator.gpBindingMap()。
static func gpDrawMark(gpCi: CanvasItem, gpCanvas: GPCanvas2D, gpM: Dictionary,
		gpBind: Dictionary, gpEditMode: bool, gpLayerOn: bool,
		gpSheetClosed: bool) -> Dictionary:
	# Normalize again so hand-edited archives can never crash the renderer.
	# 再次归一化，使手改存档永远无法击穿渲染器。
	var gpNorm: Dictionary = GPReviewMark.gpNormalize(gpM)
	if gpNorm.is_empty():
		return {}
	var gpMid: String = str(gpNorm.get("id", ""))
	var gpState: String = ""
	var gpNo: int = 0
	if gpBind.has(gpMid):
		var gpB: Dictionary = gpBind[gpMid] as Dictionary
		gpState = str(gpB.get("state", ""))
		gpNo = int(gpB.get("no", 0))
	# The visibility law (see header). / 可见性法则（见文件头）。
	if not gpEditMode:
		if gpState == GPReviewComment.GP_STATE_CLOSED and not gpLayerOn:
			return {}
		if gpState == "" and gpSheetClosed and not gpLayerOn:
			return {}
	# The ink: rejected marks go gray (the designer must read the refusal), everything
	# else keeps the red pen. / 墨色：rejected 变灰（设计者要读到拒绝），其余保持红笔。
	var gpInk: Color = GPMarkEdit.GP_PEN_COLOR
	if gpState == GPReviewComment.GP_STATE_REJECTED and not gpEditMode:
		gpInk = GP_GRAY_INK
	var gpPts: Array = GPMarkEdit.gpScreenPts(gpNorm, gpCanvas)
	GPMarkEdit.gpDrawStroke(gpCi, gpCanvas, gpPts, str(gpNorm.get("kind", "")), gpInk)
	if str(gpNorm.get("kind", "")) == GPReviewMark.GP_KIND_TEXT:
		GPMarkEdit.gpDrawText(gpCi, gpCanvas, gpPts[0] as Vector2,
			str(gpNorm.get("text", "")), gpInk)
	if gpNo > 0:
		gpDrawBalloon(gpCi, gpCanvas, gpNorm, gpNo, gpInk)
	return gpNorm


# The balloon tag at the mark's bbox center: a white disc with a colored rim and the
# R-number. Screen-constant. / 笔迹包围盒中心的气泡号牌：白底彩边圆盘 + R 号。屏幕恒定。
static func gpDrawBalloon(gpCi: CanvasItem, gpCanvas: GPCanvas2D, gpNorm: Dictionary,
		gpNo: int, gpRim: Color) -> void:
	var gpC: Array = GPReviewMark.gpStrokeCenter(gpNorm)
	if gpC.is_empty():
		return
	var gpP: Array = gpC[0] as Array
	var gpCenter: Vector2 = gpCanvas.gpScreenFromWorld(
		Vector2(float(gpP[0]), float(gpP[1])))
	gpCi.draw_circle(gpCenter, GP_BALLOON_R, Color.WHITE)
	gpCi.draw_circle(gpCenter, GP_BALLOON_R, gpRim, false, 1.5, true)
	var gpLabel: String = GPReviewComment.gpNoLabel(gpNo)
	var gpFont: Font = ThemeDB.fallback_font
	var gpW: float = gpFont.get_string_size(gpLabel, HORIZONTAL_ALIGNMENT_LEFT,
		-1, GP_BALLOON_FONT).x
	gpCi.draw_string(gpFont, gpCenter + Vector2(-gpW * 0.5, 4.0), gpLabel,
		HORIZONTAL_ALIGNMENT_LEFT, -1, GP_BALLOON_FONT, gpRim)
