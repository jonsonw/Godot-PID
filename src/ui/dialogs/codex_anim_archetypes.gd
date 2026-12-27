class_name GPCodexAnimArchetypes
extends RefCounted
# Copyright © 2026 Jonson Wang
# The WORKING-PRINCIPLE animation archetype authority (ADR-55 batch 4A, spec §6B.1-①): one
# parameterized, NORMALIZED 0..1-coordinate drawer per craft family. A card never animates its
# symbol geometry — the archetype IS the principle diagram (volute + rotating impeller + flowing
# arrows for a pump), so every card of a family plays with zero per-symbol authoring cost.
# **运转原理**动画原型权威（ADR-55 批次 4A，规格 §6B.1-①）：每类工艺一个参数化的、**归一化
# 0..1 坐标**绘制器。卡绝不对符号几何做动画 —— 原型**就是**原理图（泵 = 蜗壳 + 旋转叶轮 +
# 流动箭头），同族卡全部可播，零逐符号作者成本。
#
# Discipline ⑥ (spec §6B.3): the animation is a RENDER-LAYER TIME FUNCTION — only drawing
# parameters (rotation angle / phase) vary with time; geometry specs and data pin faces are
# NEVER touched. Pure static authority: no Node state, headless-testable.
# 纪律⑥（规格 §6B.3）：动画是**渲染层时间函数** —— 只有绘制参数（旋转角 / 相位）随时间
# 变化；几何 spec 与数据钉面**绝不**被触碰。纯静态权威：零 Node 状态，headless 可测。
#
# Schema v1 compatibility: `archetype` (string) and `speed` (float) are OPTIONAL card fields;
# unknown pack keys are tolerated by GPKnowledgePack, and a card with neither simply has NO
# archetype (the honest no-animation state — never a made-up guess).
# schema v1 兼容：`archetype`（字符串）与 `speed`（浮点）是卡的**可选**字段；GPKnowledgePack
# 容忍包级未知键，两者皆缺的卡就是**没有**原型（诚实的无动画态 —— 绝不瞎猜）。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# Registered archetype keys. / 已注册原型键。
const GP_PUMP: String = "pump"
const GP_GATE: String = "gate"
const GP_CHECK: String = "check"
const GP_AGITATOR: String = "agitator"
const GP_EXCHANGER: String = "exchanger"
const GP_COMPRESSOR: String = "compressor"

# Registry: archetype key -> the CATEGORY that maps to it when the card does not declare one
# explicitly. ONLY strong category↔family correspondences ride the map (valve's dominant
# cards are gates; heat's are exchangers) — a weak category (tank is NOT always an agitator,
# "valve" is not always a check valve, pumps/compressors differ) maps to NOTHING: an explicit
# `archetype` card field is the honest route there. A guess IS a fake animation.
# 注册表：原型键 -> 未显式声明时映射到它的**类别**。只有**强**类别↔家族对应才进映射
#（valve 的主导卡种是闸阀；heat 的是换热器）—— 弱类别（tank 不见得是搅拌罐、"valve" 不见得
# 是止回阀、泵与压缩机是两族）一律**不**映射：那里诚实的路由是卡的显式 `archetype` 字段。
# 瞎猜就是假动画。
const GP_CATEGORY_MAP: Dictionary = {"pump": GP_PUMP, "valve": GP_GATE, "heat": GP_EXCHANGER}

# The FULL registry of playable archetype keys — INCLUDING the declaration-only ones that no
# category hosts. Registration and category mapping are DIFFERENT axes: a key is playable iff
# it rides this list; a category maps iff it rides GP_CATEGORY_MAP.
# 可播放原型键的**完整**注册清单 —— **包含**无类别宿主的仅显式键。注册与类别映射是**两条
# 不同的轴**：键可播放 ⇔ 在本清单中；类别可映射 ⇔ 在 GP_CATEGORY_MAP 中。
const GP_ARCHETYPES: Array[String] = [GP_PUMP, GP_GATE, GP_CHECK, GP_AGITATOR,
		GP_EXCHANGER, GP_COMPRESSOR]

# Playback speed clamp (spec §6B.1: speed is a multiplier, sane bounds keep it a multiplier).
# 播放速度夹取（规格 §6B.1：speed 是倍率，合理边界保住「倍率」语义）。
const GP_SPEED_MIN: float = 0.25
const GP_SPEED_MAX: float = 4.0

# Theme-aware line/accent colors (deep = current, light = wired-dormant, same policy as the
# materials authority — one flip point when a light theme lands).
# 主题感知的线条/强调色（深 = 当前生效，浅 = 已接线休眠，与材质权威同一策略 —— 浅色主题
# 落地时翻转一点）。
const GP_COL_LINE_DARK: Color = Color(0.78, 0.80, 0.86)
const GP_COL_LINE_LIGHT: Color = Color(0.22, 0.24, 0.30)
const GP_COL_ACCENT_DARK: Color = Color(0.95, 0.72, 0.29)
const GP_COL_ACCENT_LIGHT: Color = Color(0.72, 0.50, 0.12)
const GP_COL_DIM_DARK: Color = Color(0.45, 0.47, 0.55)
const GP_COL_DIM_LIGHT: Color = Color(0.55, 0.58, 0.66)


# The registered archetype for a card: an explicit `archetype` field WINS — registered plays,
# but an EXPLICIT yet unregistered declaration is an honest blank with NO category fallback
# (a card whose author named a different archetype must never ride a DIFFERENT one — that
# would be a fake animation, discipline ⑥'s honesty). Without any declaration, the FIRST
# match category that maps through the registry; else "" (honest no-animation).
# 卡的已注册原型：显式 `archetype` 字段**恒优先** —— 已注册即播放；**显式**但未注册的声明
# 则是诚实空白且**绝不**回落类别映射（作者点名了别的原型的卡绝不能骑**另一个**原型 —— 那是
# 假动画，纪律⑥的诚实性）。全然无声明时取第一条经注册表映射命中的匹配类别；皆无 = ""
#（诚实的无动画）。
static func gpArchetypeForCard(gpCard: Dictionary) -> String:
	var gpDeclared: Variant = gpCard.get("archetype", "")
	if gpDeclared is String and str(gpDeclared) != "":
		if GP_ARCHETYPES.has(str(gpDeclared)):
			return str(gpDeclared)
		return ""
	for gpR in gpCard.get("match", []) as Array:
		var gpCat: String = str((gpR as Dictionary).get("category", ""))
		if GP_CATEGORY_MAP.has(gpCat):
			return str(GP_CATEGORY_MAP[gpCat])
	return ""


# The card's playback speed multiplier, clamped to sane bounds; a missing/non-numeric value
# rides the neutral 1.0.
# 卡的播放速度倍率，夹取到合理边界；缺失 / 非数值走中性 1.0。
static func gpSpeedForCard(gpCard: Dictionary) -> float:
	var gpV: Variant = gpCard.get("speed", 1.0)
	if not (gpV is float or gpV is int):
		return 1.0
	return clampf(float(gpV), GP_SPEED_MIN, GP_SPEED_MAX)


# The pure phase function: normalized [0,1) cycle position for a wall-clock time at a speed
# multiplier. Negative time normalizes too (fposmod), so no caller can crash the drawer.
# **纯**相位函数：给定墙钟时间与速度倍率的归一化 [0,1) 周期位置。负时间同样归一化
#（fposmod），任何调用方都无法把绘制器砸崩。
static func gpPhaseAt(gpTimeSec: float, gpSpeed: float) -> float:
	return fposmod(gpTimeSec * gpSpeed, 1.0)


# True when the key is a registered archetype (the full playable list — declaration-only keys
# included). / 键是已注册原型时为真（**完整**可播放清单 —— 含仅显式键）。
static func gpIsRegistered(gpKey: String) -> bool:
	return GP_ARCHETYPES.has(gpKey)


# Draw ONE frame of the named archetype into a Control at phase gpPhase (normalized [0,1)),
# scaled across gpSize in normalized 0..1 coordinates. Unknown key = honest blank (no crash,
# no fake content).
# 在 Control 上以相位 gpPhase（归一化 [0,1)）绘制指定原型的**一帧**，跨 gpSize 按 0..1 归一
# 坐标缩放。未知键 = 诚实的空白（不崩、不放假内容）。
static func gpDraw(gpC: Control, gpKey: String, gpPhase: float, gpSize: Vector2) -> void:
	if gpC == null or gpSize.x <= 0.0 or gpSize.y <= 0.0:
		return
	if gpKey == GP_PUMP:
		_gpDrawPump(gpC, gpPhase, gpSize)
	elif gpKey == GP_GATE:
		_gpDrawGate(gpC, gpPhase, gpSize)
	elif gpKey == GP_CHECK:
		_gpDrawCheck(gpC, gpPhase, gpSize)
	elif gpKey == GP_AGITATOR:
		_gpDrawAgitator(gpC, gpPhase, gpSize)
	elif gpKey == GP_EXCHANGER:
		_gpDrawExchanger(gpC, gpPhase, gpSize)
	elif gpKey == GP_COMPRESSOR:
		_gpDrawCompressor(gpC, gpPhase, gpSize)


# Theme palette for every drawer (shared resolution). / 全部绘制器共用的主题色解析。
static func _gpPalette() -> Array[Color]:
	var gpDark: bool = GPCodexCardMaterials.gpThemeIsDark()
	return [GP_COL_LINE_DARK if gpDark else GP_COL_LINE_LIGHT,
			GP_COL_ACCENT_DARK if gpDark else GP_COL_ACCENT_LIGHT,
			GP_COL_DIM_DARK if gpDark else GP_COL_DIM_LIGHT]


# -- Centrifugal pump / 离心泵 ------------------------------------------------------------
# Volute casing (outer circle + discharge nozzle top) + ROTATING impeller (6 blades driven by
# the phase) + scrolling flow arrows (suction bottom, discharge top). The impeller rotation is
# a DRAWING-LAYER reconstruction (discipline ⑥) — never a transform of any symbol geometry.
# 蜗壳（外圆 + 顶部排出口）+ **旋转**叶轮（6 片叶片由相位驱动）+ 滚动流向箭头（底部吸入、
# 顶部排出）。叶轮旋转是**绘制层**重构（纪律⑥）—— 绝不对任何符号几何做变换。
static func _gpDrawPump(gpC: Control, gpPhase: float, gpSize: Vector2) -> void:
	var gpPal: Array[Color] = _gpPalette()
	var gpLine: Color = gpPal[0]
	var gpAccent: Color = gpPal[1]
	var gpDim: Color = gpPal[2]
	var gpCx: float = gpSize.x * 0.5
	var gpCy: float = gpSize.y * 0.56
	var gpR: float = minf(gpSize.x, gpSize.y) * 0.34
	# Volute casing + hub. / 蜗壳 + 轮毂。
	gpC.draw_arc(Vector2(gpCx, gpCy), gpR, 0.0, TAU, 64, gpLine, 2.0, true)
	gpC.draw_circle(Vector2(gpCx, gpCy), gpR * 0.14, gpLine)
	# Discharge nozzle on top. / 顶部排出口。
	var gpNozzleW: float = gpR * 0.5
	gpC.draw_polyline(PackedVector2Array([
		Vector2(gpCx - gpNozzleW * 0.5, gpCy - gpR),
		Vector2(gpCx - gpNozzleW * 0.5, gpCy - gpR - gpR * 0.42),
		Vector2(gpCx + gpNozzleW * 0.5, gpCy - gpR - gpR * 0.42),
		Vector2(gpCx + gpNozzleW * 0.5, gpCy - gpR)]), gpLine, 2.0, true)
	# Rotating impeller: 6 blades from hub toward the rim, angle driven by the phase.
	# 旋转叶轮：6 片自轮毂向轮缘的叶片，角度由相位驱动。
	for gpI: int in range(6):
		var gpAng: float = gpPhase * TAU + TAU * float(gpI) / 6.0
		var gpDir: Vector2 = Vector2(cos(gpAng), sin(gpAng))
		gpC.draw_line(Vector2(gpCx, gpCy) + gpDir * gpR * 0.14,
				Vector2(gpCx, gpCy) + gpDir * gpR * 0.86, gpAccent, 3.0, true)
	# Scrolling flow dashes: suction bottom -> center, center -> discharge top. The dash
	# offset rides the SAME phase, so flow speed visibly tracks the speed multiplier.
	# 滚动流向虚线：底部吸入 -> 中心，中心 -> 顶部排出。虚线偏移与**同一**相位绑定，
	# 流速直观跟随速度倍率。
	_gpFlowLine(gpC, Vector2(gpCx, gpSize.y - gpR * 0.1), Vector2(gpCx, gpCy),
			gpPhase, gpAccent, gpDim)
	_gpFlowLine(gpC, Vector2(gpCx, gpCy), Vector2(gpCx, gpCy - gpR - gpR * 0.5),
			gpPhase, gpAccent, gpDim)


# One dashed flow line whose dash offset rides the phase (scrolling arrows without any Node).
# 一条虚线流向线，虚线偏移随相位滚动（零 Node 即成「箭头滚动」）。
static func _gpFlowLine(gpC: Control, gpFrom: Vector2, gpTo: Vector2, gpPhase: float,
		gpCol: Color, gpDim: Color) -> void:
	var gpLen: float = gpFrom.distance_to(gpTo)
	if gpLen < 2.0:
		return
	var gpDir: Vector2 = (gpTo - gpFrom) / gpLen
	var gpDash: float = 14.0
	var gpGap: float = 9.0
	var gpPeriod: float = gpDash + gpGap
	# The offset rides the phase in FULL periods — seamless loop, no dash popping.
	# 偏移按**整**周期随相位滚动 —— 无缝循环，虚线无跳变。
	var gpOff: float = gpPhase * gpPeriod
	var gpT: float = -gpOff
	while gpT < gpLen:
		var gpA: float = maxf(gpT, 0.0)
		var gpB: float = minf(gpT + gpDash, gpLen)
		if gpB > gpA:
			gpC.draw_line(gpFrom + gpDir * gpA, gpFrom + gpDir * gpB, gpCol, 2.5, true)
		gpT += gpPeriod
	# A faint guide under the dashes keeps the path readable at rest.
	# 虚线下的淡导引线让路径在静止时也可读。
	gpC.draw_line(gpFrom, gpTo, Color(gpDim.r, gpDim.g, gpDim.b, 0.28), 1.0, true)


# -- Gate valve / 闸阀 ------------------------------------------------------------------------
# Horizontal pipe + the P&ID gate symbol (two opposed triangles) + a GATE SLIDING up/down
# inside the body, phase-driven, with flow dashes streaming through while the gate is raised.
# 水平管线 + P&ID 闸阀符号（对顶三角）+ 阀体内**随相位升降**的闸板 —— 闸板抬起时流动虚线
# 穿阀而过。
static func _gpDrawGate(gpC: Control, gpPhase: float, gpSize: Vector2) -> void:
	var gpPal: Array[Color] = _gpPalette()
	var gpLine: Color = gpPal[0]
	var gpAccent: Color = gpPal[1]
	var gpDim: Color = gpPal[2]
	var gpCx: float = gpSize.x * 0.5
	var gpCy: float = gpSize.y * 0.5
	var gpR: float = minf(gpSize.x, gpSize.y) * 0.30
	# Pipe through the body. / 穿阀体的管线。
	gpC.draw_line(Vector2(gpCx - gpR * 2.1, gpCy), Vector2(gpCx + gpR * 2.1, gpCy), gpLine, 2.0, true)
	# Opposed triangles (the gate-symbol reading). / 对顶三角（闸阀符号语义）。
	var gpTriH: float = gpR * 0.95
	var gpTriW: float = gpR * 0.62
	gpC.draw_polyline(PackedVector2Array([
		Vector2(gpCx - gpTriW, gpCy + gpTriH), Vector2(gpCx, gpCy),
		Vector2(gpCx + gpTriW, gpCy + gpTriH)]), gpLine, 2.0, true)
	gpC.draw_polyline(PackedVector2Array([
		Vector2(gpCx - gpTriW, gpCy - gpTriH), Vector2(gpCx, gpCy),
		Vector2(gpCx + gpTriW, gpCy - gpTriH)]), gpLine, 2.0, true)
	# Bonnet + rising stem. / 阀盖 + 升降阀杆。
	gpC.draw_line(Vector2(gpCx, gpCy - gpTriH), Vector2(gpCx, gpCy - gpTriH - gpR * 0.5),
			gpLine, 2.0, true)
	gpC.draw_line(Vector2(gpCx - gpR * 0.45, gpCy - gpTriH - gpR * 0.5),
			Vector2(gpCx + gpR * 0.45, gpCy - gpTriH - gpR * 0.5), gpLine, 2.0, true)
	# The gate: lift = |sin| shaped by the phase — raises, dwells, closes. The gate is
	# ACCENT-colored so the motion reads instantly.
	# 闸板：抬升 = 由相位塑形的 |sin| —— 升起、停驻、落座。闸板用**强调色**让运动一眼可读。
	var gpLift: float = absf(sin(gpPhase * TAU)) * gpTriH * 0.9
	gpC.draw_line(Vector2(gpCx, gpCy - gpLift), Vector2(gpCx, gpCy + gpTriH * 0.9),
			gpAccent, 3.5, true)
	# Flow rides through only while the gate is meaningfully open.
	# 闸板有效开启时流动才穿阀而过。
	if gpLift > gpTriH * 0.25:
		_gpFlowLine(gpC, Vector2(gpCx - gpR * 2.1, gpCy),
				Vector2(gpCx + gpR * 2.1, gpCy), gpPhase, gpAccent, gpDim)


# -- Check valve / 止回阀 ----------------------------------------------------------------------
# Horizontal pipe + body + a HINGED FLAP swinging open with the flow and falling shut against
# it (phase-shaped swing) + one-way flow dashes. The one-way reading IS the principle.
# 水平管线 + 阀体 + 随流向**摆开、逆流落座**的铰接阀瓣（相位塑形摆角）+ 单向流动虚线。
# 「单向」语义**就是**原理。
static func _gpDrawCheck(gpC: Control, gpPhase: float, gpSize: Vector2) -> void:
	var gpPal: Array[Color] = _gpPalette()
	var gpLine: Color = gpPal[0]
	var gpAccent: Color = gpPal[1]
	var gpDim: Color = gpPal[2]
	var gpCx: float = gpSize.x * 0.5
	var gpCy: float = gpSize.y * 0.5
	var gpR: float = minf(gpSize.x, gpSize.y) * 0.32
	gpC.draw_line(Vector2(gpCx - gpR * 2.0, gpCy), Vector2(gpCx + gpR * 2.0, gpCy), gpLine, 2.0, true)
	# Body arc (the check-valve reading). / 阀体弧（止回阀语义）。
	gpC.draw_arc(Vector2(gpCx, gpCy), gpR * 0.85, PI, TAU, 32, gpLine, 2.0, true)
	# Hinged flap at the left seat: swing angle = phase-shaped, never past horizontal.
	# 左阀座的铰接阀瓣：摆角由相位塑形，绝不过水平。
	var gpHinge: Vector2 = Vector2(gpCx - gpR * 0.85, gpCy)
	var gpSwing: float = absf(sin(gpPhase * TAU)) * (PI * 0.45)
	var gpTip: Vector2 = gpHinge + Vector2(cos(-gpSwing), sin(-gpSwing)) * gpR * 1.6
	gpC.draw_line(gpHinge, gpTip, gpAccent, 3.5, true)
	gpC.draw_circle(gpHinge, gpR * 0.09, gpLine)
	# Seat bump the flap lands on. / 阀瓣落座的阀座凸台。
	gpC.draw_line(Vector2(gpCx - gpR * 0.85, gpCy - gpR * 0.18),
			Vector2(gpCx - gpR * 0.85, gpCy + gpR * 0.18), gpLine, 2.0, true)
	# One-way flow: LEFT → RIGHT always (through the flap's hinge side).
	# 单向流动：恒为左 → 右（穿过阀瓣铰侧）。
	_gpFlowLine(gpC, Vector2(gpCx - gpR * 2.0, gpCy),
			Vector2(gpCx + gpR * 2.0, gpCy), gpPhase, gpAccent, gpDim)


# -- Agitated vessel / 搅拌罐 -------------------------------------------------------------------
# Vessel outline + rotating top drive wheel + shaft + blades swinging around the shaft +
# a LIQUID SURFACE whose sine ripple scrolls with the phase + circulation flow.
# 罐体轮廓 + 顶部旋转驱动轮 + 搅拌轴 + 绕轴摆动的桨叶 + **随相位滚动的正弦液面** + 循环流向。
static func _gpDrawAgitator(gpC: Control, gpPhase: float, gpSize: Vector2) -> void:
	var gpPal: Array[Color] = _gpPalette()
	var gpLine: Color = gpPal[0]
	var gpAccent: Color = gpPal[1]
	var gpDim: Color = gpPal[2]
	var gpCx: float = gpSize.x * 0.5
	var gpCy: float = gpSize.y * 0.52
	var gpR: float = minf(gpSize.x, gpSize.y) * 0.30
	# Vessel: straight walls + dished bottom. / 罐体：直壁 + 碟形底。
	var gpW: float = gpR * 1.5
	gpC.draw_polyline(PackedVector2Array([
		Vector2(gpCx - gpW, gpCy - gpR), Vector2(gpCx - gpW, gpCy + gpR * 0.7),
		Vector2(gpCx, gpCy + gpR), Vector2(gpCx + gpW, gpCy + gpR * 0.7),
		Vector2(gpCx + gpW, gpCy - gpR)]), gpLine, 2.0, true)
	# Drive wheel on top, rotating (a spoke pair makes the rotation readable).
	# 顶部驱动轮旋转（一对辐条让旋转可读）。
	var gpWheel: Vector2 = Vector2(gpCx, gpCy - gpR - gpR * 0.28)
	gpC.draw_arc(gpWheel, gpR * 0.22, 0.0, TAU, 32, gpLine, 2.0, true)
	for gpI: int in range(2):
		var gpAng: float = gpPhase * TAU + PI * float(gpI)
		gpC.draw_line(gpWheel, gpWheel + Vector2(cos(gpAng), sin(gpAng)) * gpR * 0.22,
				gpAccent, 2.5, true)
	# Shaft down into the vessel. / 搅拌轴伸入罐内。
	var gpShaftTop: Vector2 = Vector2(gpCx, gpCy - gpR)
	gpC.draw_line(gpWheel, Vector2(gpCx, gpCy + gpR * 0.45), gpLine, 2.5, true)
	# Blades swinging around the shaft (phase-driven angles). / 绕轴摆动的桨叶（相位驱动角）。
	for gpI: int in range(3):
		var gpAng: float = gpPhase * TAU + TAU * float(gpI) / 3.0
		var gpDir: Vector2 = Vector2(cos(gpAng), sin(gpAng) * 0.35)
		gpC.draw_line(Vector2(gpCx, gpCy + gpR * 0.45),
				Vector2(gpCx, gpCy + gpR * 0.45) + gpDir * gpR * 0.85, gpAccent, 3.0, true)
	# Liquid surface: a sine ripple scrolling with the phase. / 液面：随相位滚动的正弦波纹。
	var gpLiqY: float = gpCy - gpR * 0.1
	var gpPts: PackedVector2Array = PackedVector2Array()
	for gpI: int in range(33):
		var gpX: float = gpCx - gpW + (gpW * 2.0) * float(gpI) / 32.0
		gpPts.append(Vector2(gpX, gpLiqY + sin(gpX * 0.09 + gpPhase * TAU) * gpR * 0.06))
	gpC.draw_polyline(gpPts, gpAccent, 1.8, true)
	# Circulation: down the wall, along the bottom, up the shaft (the agitator loop).
	# 循环流动：沿壁而下、沿底而行、沿轴而上（搅拌循环）。
	_gpFlowLine(gpC, Vector2(gpCx + gpW * 0.8, gpLiqY), Vector2(gpCx, gpCy + gpR * 0.62),
			gpPhase, gpDim, gpDim)
	_gpFlowLine(gpC, Vector2(gpCx - gpW * 0.8, gpLiqY), Vector2(gpCx - gpR * 0.1, gpCy + gpR * 0.45),
			gpPhase, gpAccent, gpDim)


# -- Shell-and-tube heat exchanger / 管壳式换热器 -----------------------------------------------
# Shell outline + tube bundle (three passes) + TWO counter-flowing streams: tube-side dashes
# run left→right while shell-side dashes run right→left — the counter-current reading IS
# the principle.
# 壳体轮廓 + 管束（三程）+ **两股逆向流动**：管程虚线左→右，壳程虚线右→左 —— 「逆流」语义
# **就是**原理。
static func _gpDrawExchanger(gpC: Control, gpPhase: float, gpSize: Vector2) -> void:
	var gpPal: Array[Color] = _gpPalette()
	var gpLine: Color = gpPal[0]
	var gpAccent: Color = gpPal[1]
	var gpDim: Color = gpPal[2]
	var gpCx: float = gpSize.x * 0.5
	var gpCy: float = gpSize.y * 0.5
	var gpR: float = minf(gpSize.x, gpSize.y) * 0.30
	var gpHalf: float = gpR * 1.7
	# Shell: flat body + dished heads. / 壳体：平直段 + 两端碟形封头。
	gpC.draw_polyline(PackedVector2Array([
		Vector2(gpCx - gpHalf * 0.75, gpCy - gpR), Vector2(gpCx + gpHalf * 0.75, gpCy - gpR)]),
		gpLine, 2.0, true)
	gpC.draw_polyline(PackedVector2Array([
		Vector2(gpCx - gpHalf * 0.75, gpCy + gpR), Vector2(gpCx + gpHalf * 0.75, gpCy + gpR)]),
		gpLine, 2.0, true)
	gpC.draw_arc(Vector2(gpCx - gpHalf * 0.75, gpCy), gpR, PI * 0.5, PI * 1.5, 24, gpLine, 2.0, true)
	gpC.draw_arc(Vector2(gpCx + gpHalf * 0.75, gpCy), gpR, PI * 1.5, PI * 0.5, 24, gpLine, 2.0, true)
	# Tube bundle: three tube passes. / 管束：三程管。
	var gpTubeYs: Array[float] = [gpCy - gpR * 0.45, gpCy, gpCy + gpR * 0.45]
	for gpTy: float in gpTubeYs:
		gpC.draw_line(Vector2(gpCx - gpHalf * 0.75, gpTy),
				Vector2(gpCx + gpHalf * 0.75, gpTy), gpDim, 1.6, true)
	# Nozzles: tube-side left in / right out; shell-side top in / bottom out.
	# 接管：管程左进右出；壳程顶进底出。
	gpC.draw_line(Vector2(gpCx - gpHalf * 0.75 - gpR * 0.55, gpCy),
			Vector2(gpCx - gpHalf * 0.75, gpCy), gpLine, 2.0, true)
	gpC.draw_line(Vector2(gpCx + gpHalf * 0.75, gpCy),
			Vector2(gpCx + gpHalf * 0.75 + gpR * 0.55, gpCy), gpLine, 2.0, true)
	gpC.draw_line(Vector2(gpCx, gpCy - gpR - gpR * 0.5), Vector2(gpCx, gpCy - gpR), gpLine, 2.0, true)
	gpC.draw_line(Vector2(gpCx, gpCy + gpR), Vector2(gpCx, gpCy + gpR + gpR * 0.5), gpLine, 2.0, true)
	# Tube-side stream: left → right through the bundle (accent).
	# 管程流动：左 → 右穿管束（强调色）。
	_gpFlowLine(gpC, Vector2(gpCx - gpHalf * 0.75 - gpR * 0.55, gpCy),
			Vector2(gpCx + gpHalf * 0.75 + gpR * 0.55, gpCy), gpPhase, gpAccent, gpDim)
	# Shell-side stream: right → left across the shell (dim) — the COUNTER direction.
	# 壳程流动：右 → 左横穿壳程（弱色）—— **逆向**。
	_gpFlowLine(gpC, Vector2(gpCx, gpCy - gpR - gpR * 0.3),
			Vector2(gpCx + gpHalf * 0.55, gpCy - gpR * 0.62), 1.0 - gpPhase, gpDim, gpDim)
	_gpFlowLine(gpC, Vector2(gpCx - gpHalf * 0.55, gpCy + gpR * 0.62),
			Vector2(gpCx, gpCy + gpR + gpR * 0.3), 1.0 - gpPhase, gpDim, gpDim)


# -- Reciprocating compressor / 往复式压缩机 -----------------------------------------------------
# Cylinder + PISTON reciprocating on a phase triangle-wave + inlet dashes on the suction
# stroke, discharge dashes on the compression stroke — the breathing cycle IS the principle.
# 气缸 + 按**相位三角波往复**的活塞 + 吸气冲程进气虚线、压缩冲程排气虚线 —— 「呼吸循环」
# **就是**原理。
static func _gpDrawCompressor(gpC: Control, gpPhase: float, gpSize: Vector2) -> void:
	var gpPal: Array[Color] = _gpPalette()
	var gpLine: Color = gpPal[0]
	var gpAccent: Color = gpPal[1]
	var gpDim: Color = gpPal[2]
	var gpCx: float = gpSize.x * 0.5
	var gpCy: float = gpSize.y * 0.5
	var gpR: float = minf(gpSize.x, gpSize.y) * 0.30
	# Cylinder bore. / 气缸内腔。
	var gpBoreW: float = gpR * 0.9
	var gpBoreH: float = gpR * 1.5
	gpC.draw_rect(Rect2(gpCx - gpBoreW * 0.5, gpCy - gpBoreH * 0.5, gpBoreW, gpBoreH),
			gpLine, false, 2.0)
	# Valved nozzles: suction top-left, discharge top-right.
	# 配管口：左上吸入、右上排出。
	gpC.draw_line(Vector2(gpCx - gpBoreW * 0.5, gpCy - gpBoreH * 0.5),
			Vector2(gpCx - gpBoreW * 0.5, gpCy - gpBoreH * 0.5 - gpR * 0.45), gpLine, 2.0, true)
	gpC.draw_line(Vector2(gpCx + gpBoreW * 0.5, gpCy - gpBoreH * 0.5),
			Vector2(gpCx + gpBoreW * 0.5, gpCy - gpBoreH * 0.5 - gpR * 0.45), gpLine, 2.0, true)
	# Piston: triangle-wave displacement, phase-driven. The rod rides to the crank below.
	# 活塞：按相位三角波位移。连杆伸向下方曲轴。
	var gpStroke: float = absf(fposmod(gpPhase * 2.0, 1.0) * 2.0 - 1.0)
	var gpPistonY: float = gpCy - gpBoreH * 0.5 + (gpBoreH * 0.62) * gpStroke
	gpC.draw_rect(Rect2(gpCx - gpBoreW * 0.42, gpPistonY, gpBoreW * 0.84, gpBoreH * 0.22),
			gpAccent, true)
	# Crank + rod (a rotating crank pin drives the rod — the mechanism reads as driven).
	# 曲轴 + 连杆（旋转曲柄销驱动连杆 —— 机构语义「有动力驱动」）。
	var gpCrank: Vector2 = Vector2(gpCx, gpCy + gpBoreH * 0.5 + gpR * 0.5)
	var gpPin: Vector2 = gpCrank + Vector2(cos(gpPhase * TAU), sin(gpPhase * TAU)) * gpR * 0.3
	gpC.draw_line(gpCrank + Vector2(gpR * 0.34, 0), gpCrank - Vector2(gpR * 0.34, 0), gpLine, 2.0, true)
	gpC.draw_arc(gpCrank, gpR * 0.34, 0.0, TAU, 32, gpLine, 2.0, true)
	gpC.draw_line(Vector2(gpCx, gpPistonY + gpBoreH * 0.22), gpPin, gpAccent, 2.5, true)
	# Suction (top-left, INTO the bore) on the rising stroke; discharge (top-right, OUT of
	# the bore) on the falling stroke — the phase direction picks the branch.
	# 上升冲程吸气（左上，入缸）；下降冲程排气（右上，出缸）—— 相位方向选择分支。
	if gpStroke < 0.5:
		_gpFlowLine(gpC, Vector2(gpCx - gpBoreW * 0.9, gpCy - gpBoreH * 0.5 - gpR * 0.45),
				Vector2(gpCx - gpBoreW * 0.25, gpCy - gpBoreH * 0.25), gpPhase, gpAccent, gpDim)
	else:
		_gpFlowLine(gpC, Vector2(gpCx + gpBoreW * 0.25, gpCy - gpBoreH * 0.3),
				Vector2(gpCx + gpBoreW * 0.9, gpCy - gpBoreH * 0.5 - gpR * 0.45),
				gpPhase, gpAccent, gpDim)
