class_name GPTutorialOverlay
extends Control

# Copyright © 2026 Jonson Wang
# Tutorial overlay (stage 1 MVP, design §6a): the top task bar (heading + instruction +
# SEGMENTED progress bar + counter + skip), the spotlight dig-hole mask, and the L1 micro
# toast. Colour discipline: GPChromeStyle only — zero new palette, both themes.
# 教程浮层（阶段1 MVP，方案 §6a）：顶部任务条（标题 + 指导 + **分段**进度条 + 计数 + 跳过）、
# 聚光挖孔遮罩与 L1 微反馈。配色纪律：只用 GPChromeStyle —— 零新配色，双主题通用。
#
# MOUSE DISCIPLINE / 输入纪律: the overlay itself IGNORES the mouse — the player must still
# reach canvas / palette (acting IS the tutorial); only the task bar STOPs clicks. This is
# why it is a plain full-rect Control and NOT a modal (ADR-48 does not apply).
# 浮层自身**忽略**鼠标 —— 玩家必须仍能操作画布 / 图元库（行动即教程）；只有任务条拦截点击。
# 因此它只是全幅普通 Control 而非模态（不适用 ADR-48）。
#
# NO self-driven animation loop (the pipe-tool glow lesson, 2026-12-30): the spotlight is
# static, the toast and the bar pulse are fire-and-forget tweens.
# **不做**自驱动动画回路（管口流光的教训，2026-12-30）：聚光为静态；toast 与进度条脉冲
# 均为 fire-and-forget 补间。
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

signal gpSkipPressed

const GP_HOLE_PAD: float = 70.0

# Seams / 缝口: world -> screen px (the canvas), and the palette dock rect for the
# "library" highlight. / 世界 -> 屏幕像素（画布），以及 "library" 高亮用的图元库栏矩形。
var gpScreenOf: Callable = Callable()
var gpLibraryRect: Callable = Callable()

# Screen-space spotlight hole (empty = no spotlight). / 屏幕空间聚光孔（空 = 无聚光）。
var gpHoleRect: Rect2 = Rect2()

var _gpBar: GPHudProgressBar = null
var _gpTitle: Label = null
var _gpBody: Label = null
var _gpCounter: Label = null
var _gpToast: Label = null
var _gpSkipBtn: Button = null
var _gpToastTween: Tween = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_gpBuild()


func _gpBuild() -> void:
	var gpPanel: PanelContainer = PanelContainer.new()
	var gpSb: StyleBoxFlat = StyleBoxFlat.new()
	var gpBg: Color = GPChromeStyle.GP_DOCK_BG
	gpSb.bg_color = Color(gpBg.r, gpBg.g, gpBg.b, 0.97)
	gpSb.border_color = GPChromeStyle.GP_BORDER
	gpSb.set_border_width_all(1)
	gpSb.set_corner_radius_all(10)
	gpSb.set_content_margin_all(12.0)
	gpSb.content_margin_left = 18.0
	gpSb.content_margin_right = 18.0
	gpPanel.add_theme_stylebox_override("panel", gpSb)
	gpPanel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(gpPanel)
	var gpBox: VBoxContainer = VBoxContainer.new()
	gpBox.add_theme_constant_override("separation", 6)
	gpPanel.add_child(gpBox)
	var gpRow: HBoxContainer = HBoxContainer.new()
	gpRow.add_theme_constant_override("separation", 12)
	gpBox.add_child(gpRow)
	_gpTitle = Label.new()
	_gpTitle.add_theme_font_size_override("font_size", 16)
	gpRow.add_child(_gpTitle)
	_gpBar = GPHudProgressBar.new()
	_gpBar.gpConfigure(1, Vector2(130.0, 11.0))
	_gpBar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	gpRow.add_child(_gpBar)
	_gpCounter = Label.new()
	_gpCounter.add_theme_font_size_override("font_size", 13)
	gpRow.add_child(_gpCounter)
	_gpSkipBtn = Button.new()
	_gpSkipBtn.text = I18n.gpTr("tutorial.skip")
	_gpSkipBtn.pressed.connect(func() -> void: gpSkipPressed.emit())
	gpRow.add_child(_gpSkipBtn)
	_gpBody = Label.new()
	_gpBody.add_theme_font_size_override("font_size", 13)
	_gpBody.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_gpBody.custom_minimum_size = Vector2(420.0, 0.0)
	gpBox.add_child(_gpBody)
	# Top-center: recenter on every sort (the CenterContainer lesson from the intro card).
	# 顶部居中：每次重排自动重新居中（引导卡的 CenterContainer 教训）。
	gpPanel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_gpToast = Label.new()
	_gpToast.add_theme_font_size_override("font_size", 15)
	_gpToast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gpToast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_gpToast.modulate.a = 0.0
	add_child(_gpToast)
	I18n.gpLocaleChanged.connect(_gpOnLocale)


# One-call binding to a controller: texts / progress / toast / spotlight per step, plus the
# skip wiring. The planted-demo note rides the T0 entry (L1 toast, design §6a).
# 一次调用绑定控制器：按步骤刷新文本 / 进度 / toast / 聚光，并接好跳过。示例植入提示
# 搭乘 T0 进入（L1 toast，方案 §6a）。
func gpBindController(gpCtrl: GPTutorialController) -> void:
	gpSkipPressed.connect(gpCtrl.gpSkip)
	gpCtrl.gpStepEntered.connect(func(gpStep: Dictionary, gpIndex: int) -> void:
		gpShowStep(gpStep, gpIndex, gpCtrl.gpDone.size())
		if bool(gpStep.get("plant", false)):
			gpToast(I18n.gpTr("tutorial.planted")))
	gpCtrl.gpStepCompleted.connect(func(gpStep: Dictionary, _gpIndex: int) -> void:
		gpOnCompleted(gpStep, gpCtrl.gpDone.size()))
	gpCtrl.gpFinished.connect(gpOnFinished)
	gpCtrl.gpSkipped.connect(gpOnSkipped)


# Show one step. / 显示一个步骤。
func gpShowStep(gpStep: Dictionary, gpIndex: int, gpDoneCount: int) -> void:
	_gpTitle.text = I18n.gpTr(str(gpStep.get("title", "")))
	_gpBody.text = I18n.gpTr(str(gpStep.get("body", "")))
	_gpCounter.text = "%d/%d" % [gpIndex + 1, GPTutorialSteps.gpCount()]
	_gpBar.gpSetRatio(float(gpDoneCount) / float(GPTutorialSteps.gpCount()))
	_gpRefreshSpot(gpStep)
	visible = true


# L1 completion feedback: progress + pulse + a 1.2s self-fading toast (design §6a).
# L1 完成反馈：进度 + 脉冲 + 1.2s 自散 toast（方案 §6a）。
func gpOnCompleted(gpStep: Dictionary, gpDoneCount: int) -> void:
	_gpBar.gpSetRatio(float(gpDoneCount) / float(GPTutorialSteps.gpCount()))
	_gpBar.gpPulse()
	gpToast(I18n.gpTr("tutorial.done") + "  " + I18n.gpTr(str(gpStep.get("title", ""))))


func gpOnFinished() -> void:
	gpHoleRect = Rect2()
	queue_redraw()
	gpToast(I18n.gpTr("tutorial.finish"))
	if _gpToastTween != null and _gpToastTween.is_valid():
		_gpToastTween.kill()
	_gpToastTween = create_tween()
	_gpToastTween.tween_interval(2.2)
	_gpToastTween.tween_property(_gpToast, "modulate:a", 0.0, 0.6)
	_gpToastTween.tween_callback(hide)


func gpOnSkipped() -> void:
	visible = false


# The L1 toast. / L1 微提示。
func gpToast(gpText: String) -> void:
	_gpToast.text = gpText
	_gpToast.modulate.a = 1.0
	if _gpToastTween != null and _gpToastTween.is_valid():
		_gpToastTween.kill()
	_gpToastTween = create_tween()
	_gpToastTween.tween_interval(1.2)
	_gpToastTween.tween_property(_gpToast, "modulate:a", 0.0, 0.4)


# Spotlight: a world point (the demo symbol) or a UI rect (the library dock). Empty step
# keys clear the hole — a step without a target guides by text alone.
# 聚光：世界点（示例图元）或 UI 矩形（图元库栏）。步骤无对应键时清孔 —— 无目标的步骤
# 只靠文字引导。
func _gpRefreshSpot(gpStep: Dictionary) -> void:
	if str(gpStep.get("highlight", "")) == "library" and gpLibraryRect.is_valid():
		gpHoleRect = gpLibraryRect.call() as Rect2
	elif gpScreenOf.is_valid():
		var gpCenter: Vector2 = gpScreenOf.call(GPTutorialDemo.GP_FOCUS_POS) as Vector2
		gpHoleRect = Rect2(gpCenter - Vector2(GP_HOLE_PAD, GP_HOLE_PAD),
			Vector2(GP_HOLE_PAD, GP_HOLE_PAD) * 2.0)
	else:
		gpHoleRect = Rect2()
	queue_redraw()


func _gpOnLocale(_gpLocale: String) -> void:
	_gpSkipBtn.text = I18n.gpTr("tutorial.skip")


func _draw() -> void:
	if gpHoleRect.size.x <= 0.0 or gpHoleRect.size.y <= 0.0:
		return
	var gpSz: Vector2 = size
	var gpDim: Color = Color(0.0, 0.0, 0.0, 0.42)
	# Four dim slabs around the hole. / 孔四周的四块暗板。
	draw_rect(Rect2(Vector2.ZERO, Vector2(gpSz.x, gpHoleRect.position.y)), gpDim)
	draw_rect(Rect2(Vector2(0.0, gpHoleRect.end.y), Vector2(gpSz.x, gpSz.y - gpHoleRect.end.y)), gpDim)
	draw_rect(Rect2(Vector2(0.0, gpHoleRect.position.y),
		Vector2(gpHoleRect.position.x, gpHoleRect.size.y)), gpDim)
	draw_rect(Rect2(Vector2(gpHoleRect.end.x, gpHoleRect.position.y),
		Vector2(gpSz.x - gpHoleRect.end.x, gpHoleRect.size.y)), gpDim)
	# Breathing-free accent outline: static, screen-constant 2px (animation-loop lesson).
	# 无呼吸的强调描边：静态、屏幕恒定 2px（动画回路教训）。
	draw_rect(gpHoleRect, GPChromeStyle.GP_ACCENT, false, 2.0)
