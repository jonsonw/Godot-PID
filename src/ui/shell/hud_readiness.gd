class_name GPHudReadiness
extends HBoxContainer

# Copyright © 2026 Jonson Wang
# Drawing-readiness widget for the HUD status strip (2026-12-30, W20 track 2 / phase 5
# increment 1): a mini segmented bar + a percent label + a multi-line tooltip that lists
# every criterion. LOW-INTENSITY by design (design §6b): it repaints only when the graph
# changes (debounced upstream in GPHudCoordinator), pulses ONLY on the <100% → 100%
# state flip, and never nags — a broken criterion degrades the bar silently.
# HUD 状态条的图纸就绪度控件（2026-12-30，W20 轨道2 / 阶段5 增量1）：迷你分段条 +
# 百分比标签 + 逐准则明细的多行提示。**低强度**是设计要求（方案 §6b）：只在图变化时
# 重绘（上游 GPHudCoordinator 防抖），仅在 <100% → 100% 状态翻转时脉冲，从不打扰——
# 准则被改坏时进度条**静默**回落。
#
# Increment 2: click toggles a DETAIL PANEL (top_level — floats above the status chip
# without touching the chip's manual layout; a plain Control, NOT a Window, so ADR-48's
# exclusive-seat discipline does not apply and nothing can steal modal focus from the
# canvas).
# 增量2：点击展开**明细浮层**（top_level —— 悬于状态 chip 之上而不触碰其手工布局；
# 普通 Control 而非 Window，不适用 ADR-48 独占席位纪律，也绝不从画布抢走模态焦点）。
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

var gpBar: GPHudProgressBar = null
var gpPct: Label = null

# Detail panel + the last report it mirrors (rebuilt on every gpUpdate while visible).
# 明细浮层与其镜像的最近报告（可见期间每次 gpUpdate 重建）。
var _gpDetail: PanelContainer = null
var _gpLastReport: Dictionary = {}


func _init() -> void:
	add_theme_constant_override("separation", 6)
	mouse_filter = Control.MOUSE_FILTER_STOP
	gpBar = GPHudProgressBar.new()
	gpBar.gpConfigure(3, Vector2(96.0, 9.0))
	add_child(gpBar)
	gpPct = Label.new()
	gpPct.text = "0%"
	add_child(gpPct)
	tooltip_text = I18n.gpTr("readiness.title")
	gui_input.connect(_gpOnInput)


# Refresh from an aggregator report (GPDrawingReadiness.gpEvaluate output, frozen shape).
# The segment count follows the criteria count, so new criteria light up new segments
# without any change here. Tooltip = title + one line per criterion (✓ lit / – dim).
# 依聚合报告刷新（GPDrawingReadiness.gpEvaluate 输出，形态冻结）。段数随准则数走，
# 新增准则自动点亮新段，此处零改动。提示 = 标题 + 每准则一行（✓ 点亮 / – 熄灭）。
func gpUpdate(gpReport: Dictionary) -> void:
	var gpCriteria: Array = gpReport.get("criteria", []) as Array
	gpBar.gpConfigure(gpCriteria.size(), Vector2(96.0, 9.0))
	gpBar.gpSetRatio(float(gpReport.get("ratio", 0.0)))
	gpPct.text = "%d%%" % int(round(float(gpReport.get("ratio", 0.0)) * 100.0))
	tooltip_text = _gpTooltip(gpCriteria)
	_gpLastReport = gpReport.duplicate(true)
	if _gpDetail != null and _gpDetail.visible:
		_gpRebuildDetail()


# Completion pulse (state-flip only — the coordinator decides). / 完成脉冲
#（仅状态翻转时由协调者触发）。
func gpPulse() -> void:
	gpBar.gpPulse()


# Click toggle. / 点击开合。
func gpToggleDetail() -> void:
	if _gpDetail == null:
		_gpBuildDetail()
	_gpDetail.visible = not _gpDetail.visible
	if _gpDetail.visible:
		_gpRebuildDetail()
		_gpPlaceDetail.call_deferred()


func _gpOnInput(gpEvent: InputEvent) -> void:
	if gpEvent is InputEventMouseButton:
		var gpMb: InputEventMouseButton = gpEvent as InputEventMouseButton
		if gpMb.button_index == MOUSE_BUTTON_LEFT and gpMb.pressed:
			gpToggleDetail()


# Build the floating panel once: chrome-styled, top-level (global coordinates), above the
# status chip. / 构建浮层一次：chrome 同款样式、top_level（全局坐标）、悬于状态 chip 上方。
func _gpBuildDetail() -> void:
	_gpDetail = PanelContainer.new()
	_gpDetail.top_level = true
	_gpDetail.z_index = 100
	_gpDetail.add_theme_stylebox_override("panel",
		GPChromeStyle.gpStyleFor(GPChromeStyle.GP_CHROME_BG, 15))
	var gpV: VBoxContainer = VBoxContainer.new()
	gpV.name = "Rows"
	gpV.add_theme_constant_override("separation", 2)
	_gpDetail.add_child(gpV)
	add_child(_gpDetail)
	_gpDetail.visible = false


# Rebuild the rows: title line + one row per criterion (✓/– label + its own ratio).
# 重建行：标题行 + 每准则一行（✓/– 标签 + 该准则自身的比例）。
func _gpRebuildDetail() -> void:
	var gpV: VBoxContainer = _gpDetail.get_node("Rows") as VBoxContainer
	for gpChild: Node in gpV.get_children():
		gpChild.queue_free()
	var gpTitle: Label = Label.new()
	gpTitle.text = I18n.gpTr("readiness.title")
	gpV.add_child(gpTitle)
	for gpC: Dictionary in _gpLastReport.get("criteria", []) as Array:
		var gpMark: String = "✓" if float(gpC.get("ratio", 0.0)) >= 1.0 else "–"
		var gpRow: Label = Label.new()
		gpRow.text = "%s %s  %d%%" % [gpMark,
			I18n.gpTr("readiness.criteria." + str(gpC.get("id", ""))),
			int(round(float(gpC.get("ratio", 0.0)) * 100.0))]
		gpV.add_child(gpRow)


# Park the panel right ABOVE this widget (the status chip hugs the screen bottom).
# 停靠在本控件**正上方**（状态 chip 贴近屏幕底缘）。
func _gpPlaceDetail() -> void:
	if _gpDetail == null or not _gpDetail.visible:
		return
	var gpH: float = maxf(_gpDetail.size.y, _gpDetail.get_combined_minimum_size().y)
	_gpDetail.global_position = get_global_position() + Vector2(-6.0, -gpH - 10.0)


func _gpTooltip(gpCriteria: Array) -> String:
	var gpLines: Array[String] = [I18n.gpTr("readiness.title")]
	for gpC: Dictionary in gpCriteria:
		var gpMark: String = "✓" if float(gpC.get("ratio", 0.0)) >= 1.0 else "–"
		gpLines.append("%s %s" % [gpMark,
			I18n.gpTr("readiness.criteria." + str(gpC.get("id", "")))])
	return "\n".join(gpLines)
