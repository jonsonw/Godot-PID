class_name GPHudProgressBar
extends Control

# Copyright © 2026 Jonson Wang
# Shared segmented progress bar (2026-12-30, W20 track 2 / phase 5): ONE control for BOTH
# gamification surfaces — the tutorial's big course bar (§6a) and the readiness mini bar in
# the status strip (§6b) — parameterised by segment count and size. Minecraft-XP-bar look:
# discrete lit segments, a pulse on completion, zero new palette (GPChromeStyle only).
# 分段进度条共用控件（2026-12-30，W20 轨道2 / 阶段5）：教程大课程条（§6a）与状态条
# 就绪度迷你条（§6b）**同一个**控件——按段数与尺寸参数化。Minecraft XP 条观感：
# 离散点亮分段、完成脉冲；配色零新增（只用 GPChromeStyle）。
#
# Motion discipline (design §6b / GPRenderStyle precedent): the pulse is fire-and-forget
# on THIS control only — it never touches the document, the command stack or redraw of
# anything else.
# 动效纪律（方案 §6b / GPRenderStyle 先例）：脉冲只在本控件 fire-and-forget——
# 绝不触碰文档、命令栈或任何其他控件的重绘。
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

const GP_GAP: float = 2.0
const GP_TRACK: Color = GPChromeStyle.GP_BORDER
const GP_FILL: Color = GPChromeStyle.GP_ACCENT
const GP_FLASH: Color = Color(1.0, 1.0, 1.0, 1.0)

# Segment count (one segment = one criterion / one tutorial course).
# 段数（一段 = 一条准则 / 一门教程课程）。
var gpSegments: int = 5

# Fill ratio 0..1. / 填充比例 0..1。
var gpRatio: float = 0.0

# One-shot pulse factor, driven by a tween; 1.0 right after gpPulse(), decays to 0.
# 一次性脉冲系数，由补间驱动；gpPulse() 后即 1.0，衰减回 0。
var _gpFlash: float = 0.0

var _gpFlashTween: Tween = null


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(110.0, 10.0)


# Configure segments + size in one call (the tutorial bar and the mini bar differ only
# here). ⚠️ the parameter is NOT named gpSegments — it would shadow the member.
# 一次调用配置段数与尺寸（教程大条与迷你条仅此处不同）。⚠️ 参数**不得**命名为
# gpSegments——会遮蔽成员。
func gpConfigure(gpCount: int, gpMinSize: Vector2) -> void:
	gpSegments = maxi(gpCount, 1)
	custom_minimum_size = gpMinSize


# Set the fill ratio (clamped). No animation on the way there — engineering software
# lands values in the same frame (same conclusion as the HUD panel rounds).
# ⚠️ the parameter is NOT named gpRatio — it would shadow the member and the assignment
# would land on the parameter itself.
# 设置填充比例（钳制）。过程不补间——工程软件数值当帧落位（与 HUD 面板轮次同一结论）。
# ⚠️ 参数**不得**命名为 gpRatio——会遮蔽成员，赋值落到参数自身。
func gpSetRatio(gpValue: float) -> void:
	gpRatio = clampf(gpValue, 0.0, 1.0)
	queue_redraw()


# One completion pulse: a white sweep that decays over 0.6s. Re-arming restarts cleanly.
# 一次完成脉冲：白色扫过 0.6s 衰减。重复触发时干净重启。
func gpPulse() -> void:
	if _gpFlashTween != null and _gpFlashTween.is_valid():
		_gpFlashTween.kill()
	_gpFlash = 1.0
	_gpFlashTween = create_tween()
	_gpFlashTween.tween_method(_gpSetFlash, 1.0, 0.0, 0.6)


func _gpSetFlash(gpValue: float) -> void:
	_gpFlash = gpValue
	queue_redraw()


func _draw() -> void:
	var gpSize: Vector2 = size
	if gpSize.x <= 0.0 or gpSize.y <= 0.0:
		return
	# Track. / 底轨。
	draw_rect(Rect2(Vector2.ZERO, gpSize), GP_TRACK)
	# Discrete segments: the filled count is floor-based, the boundary segment fills
	# fractionally so the bar moves smoothly while staying segmented.
	# 离散分段：整段数向下取整，边界段按分数填充——条保持分段感又平滑推进。
	var gpSegW: float = (gpSize.x - GP_GAP * float(gpSegments - 1)) / float(gpSegments)
	var gpFill: float = gpRatio * float(gpSegments)
	for gpI: int in gpSegments:
		var gpX: float = float(gpI) * (gpSegW + GP_GAP)
		var gpFrac: float = clampf(gpFill - float(gpI), 0.0, 1.0)
		if gpFrac <= 0.0:
			continue
		draw_rect(Rect2(Vector2(gpX, 0.0), Vector2(gpSegW * gpFrac, gpSize.y)), GP_FILL)
	if _gpFlash > 0.001:
		var gpC: Color = GP_FLASH
		gpC.a = _gpFlash * 0.7
		draw_rect(Rect2(Vector2.ZERO, gpSize), gpC)
