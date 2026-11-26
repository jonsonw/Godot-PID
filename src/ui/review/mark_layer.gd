class_name GPMarkLayer
extends Control
# Copyright © 2026 Jonson Wang
#
# The canvas RED-PEN MARK overlay (W15 patch / ADR-49 D3). ONE Control per canvas, attached
# as a child of GPCanvas2D: it draws every mark of the active sheet (converted from world
# coordinates per frame, so zoom / pan never desyncs) and, in EDIT MODE, consumes the mouse
# to raise new marks. Rendering is open to EVERYONE (a designer must see the reviewer's pen);
# EDIT MODE (drawing / clearing) is reviewer-only, enforced here via GP_CAP_REVIEW_ANNOTATE.
# 画布**红笔标注** overlay（W15 补丁 / ADR-49 D3）。每张画布一个 Control，挂为 GPCanvas2D
# 的子节点：逐帧把活动图纸的全部标注从世界坐标换算绘制（缩放平移永不脱靶）；**编辑模式**
# 下消费鼠标提出新标注。**渲染对所有人开放**（设计者必须看到校审者的红笔）；编辑模式
#（画 / 清除）仅校审者 —— 经 GP_CAP_REVIEW_ANNOTATE 在此执法。
#
# Layering / 分层纪律: this is a UI-ONLY consumer of the core model (GPReviewMark) and the
# session state (GPReviewCoordinator); the io layer never sees this file. No lambda captures
# (R7: member Callables only); anchors via set_anchors_and_offsets_preset (R8).
# 本文件是 core 模型（GPReviewMark）与会话状态（GPReviewCoordinator）的 **纯 UI** 消费方；
# io 层永不见此文件。无 lambda 捕获（R7：只用成员 Callable）；锚点走
# set_anchors_and_offsets_preset（R8）。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# The one look of the red pen — decided here, never stored in archives.
# 红笔的统一外观 —— 在此决定，永不入档。
const GP_PEN_COLOR: Color = Color(0.85, 0.1, 0.1, 0.9)
const GP_PEN_WIDTH: float = 2.5

# The host canvas (world<->screen conversion + gpSheet). / 宿主画布（世界↔屏幕换算 + gpSheet）。
var gpCanvas: GPCanvas2D = null

# Edit mode: false = render-only (mouse passes through), true = drawing tools armed.
# 编辑模式：false = 只渲染（鼠标穿透），true = 绘图工具就绪。
var gpEditMode: bool = false

# The armed tool kind. / 当前选中的笔型。
var gpTool: String = "freehand"

# Draft points of the stroke in progress (world coords). / 进行中笔迹的草稿点（世界系）。
var _gpDraft: Array = []

# Draft start point for line / arrow. / 直线 / 箭头的草稿起点。
var _gpDraftStart: Vector2 = Vector2.ZERO

# The toolbar row. / 工具条行。
var _gpBar: HBoxContainer = null

# The text-input window (built lazily, ADR-48 discipline). / 文字输入窗（惰性构建，ADR-48 纪律）。
var _gpTextWin: Window = null
var _gpTextEdit: LineEdit = null
var _gpTextPt: Vector2 = Vector2.ZERO


# Attach (idempotently) a mark layer to a canvas. Returns the layer, or null with no canvas.
# 幂等地把标注层挂到一张画布上。返回该层；无画布时返回 null。
static func gpAttach(gpCanvas: GPCanvas2D) -> GPMarkLayer:
	if gpCanvas == null:
		return null
	for gpChild in gpCanvas.get_children():
		var gpExisting: GPMarkLayer = gpChild as GPMarkLayer
		if gpExisting != null:
			return gpExisting
	var gpLayer: GPMarkLayer = GPMarkLayer.new()
	gpLayer.gpCanvas = gpCanvas
	gpLayer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gpLayer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gpLayer.gpBuildBar()
	gpCanvas.add_child(gpLayer)
	return gpLayer


func _ready() -> void:
	# Render follows the camera every frame; marks are few, redraw is cheap.
	# 渲染逐帧跟随相机；标注数量少，重绘开销可忽略。
	set_process(true)


func _process(_gpDelta: float) -> void:
	queue_redraw()


# Enter / exit edit mode. Entering requires the annotate capability; leaving is free.
# 进入 / 退出编辑模式。进入须有批注能力；退出无门槛。
func gpSetEditMode(gpOn: bool) -> void:
	if gpOn:
		if not GPPermissions.gpCanDo("", GPPermissionProvider.GP_CAP_REVIEW_ANNOTATE, ""):
			return
		gpEditMode = true
		mouse_filter = Control.MOUSE_FILTER_STOP
	else:
		gpEditMode = false
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_gpDraft = []
	gpBarVisible(gpEditMode)
	queue_redraw()


# The active sheet id ("" when no sheet). / 活动图纸 id（无图纸时为 ""）。
func gpSheetId() -> String:
	if gpCanvas == null or gpCanvas.gpSheet == null:
		return ""
	return gpCanvas.gpSheet.gpId


func _gui_input(gpEvent: InputEvent) -> void:
	if not gpEditMode:
		return
	if gpEvent is InputEventMouseButton:
		var gpMb: InputEventMouseButton = gpEvent as InputEventMouseButton
		if gpMb.button_index != MOUSE_BUTTON_LEFT:
			return
		if gpMb.pressed:
			_gpOnPress(gpMb.position)
		else:
			_gpOnRelease(gpMb.position)
		accept_event()
	elif gpEvent is InputEventMouseMotion:
		var gpMm: InputEventMouseMotion = gpEvent as InputEventMouseMotion
		if not _gpDraft.is_empty():
			if gpTool == GPReviewMark.GP_KIND_FREEHAND:
				_gpDraft.append(_gpWorld(gpMm.position))
			elif gpTool == GPReviewMark.GP_KIND_LINE \
					or gpTool == GPReviewMark.GP_KIND_ARROW:
				# Live preview: keep updating the second draft point while dragging.
				# 实时预览：拖动过程中持续更新第二个草稿点。
				_gpDraft = [_gpDraftStart, _gpWorld(gpMm.position)]
		accept_event()


func _gpOnPress(gpLocal: Vector2) -> void:
	match gpTool:
		GPReviewMark.GP_KIND_TEXT:
			_gpOpenTextWin(gpLocal)
		GPReviewMark.GP_KIND_LINE, GPReviewMark.GP_KIND_ARROW:
			_gpDraftStart = _gpWorld(gpLocal)
			_gpDraft = [_gpWorld(gpLocal)]
		_:
			_gpDraft = [_gpWorld(gpLocal)]


func _gpOnRelease(gpLocal: Vector2) -> void:
	if gpTool == GPReviewMark.GP_KIND_TEXT:
		return
	var gpEnd: Vector2 = _gpWorld(gpLocal)
	match gpTool:
		GPReviewMark.GP_KIND_LINE, GPReviewMark.GP_KIND_ARROW:
			if gpEnd.distance_to(_gpDraftStart) < 2.0:
				_gpDraft = []
				return
			_gpCommit([_gpDraftStart, gpEnd])
		_:
			if _gpDraft.size() < 2:
				_gpDraft = []
				return
			_gpCommit(_gpDraft.duplicate())
	_gpDraft = []


# Append one committed mark to the session review state. The draft points are Vector2
# (the UI's internal form); gpSerializePts is the ONE bridge into the archive's [x, y]
# law before gpNormalize enforces it.
# 把一条成形的标注写入会话校审状态。草稿点是 Vector2（UI 内部形态）；gpNormalize 执法前
# 由 gpSerializePts 作为**唯一桥梁**转成存档的 [x, y] 形态。
func _gpCommit(gpPts: Array) -> void:
	var gpMark: Dictionary = {
		"sheet_id": gpSheetId(),
		"author": GPPermissions.gpSessionUser,
		"at": Time.get_datetime_string_from_system(),
		"kind": gpTool,
		"pts": GPReviewMark.gpSerializePts(gpPts),
		"text": "",
	}
	var gpNorm: Dictionary = GPReviewMark.gpNormalize(gpMark)
	if gpNorm.is_empty():
		return
	GPReviewCoordinator.gpAddMarkup(gpNorm)


func _gpWorld(gpLocal: Vector2) -> Vector2:
	return gpCanvas.gpWorldFromScreen(gpLocal)


# ---- drawing / 绘制 ----

func _draw() -> void:
	if gpCanvas == null or gpCanvas.gpSheet == null:
		return
	var gpMarks: Array = GPReviewMark.gpForSheet(
		GPReviewCoordinator.gpCommentsMarkups(), gpSheetId())
	for gpRaw in gpMarks:
		_gpDrawOne(gpRaw as Dictionary)
	if not _gpDraft.is_empty() and gpTool != GPReviewMark.GP_KIND_TEXT:
		_gpDrawStroke(_gpDraft, gpTool)


func _gpDrawOne(gpM: Dictionary) -> Dictionary:
	# Normalize again so hand-edited archives can never crash the renderer.
	# 再次归一化，使手改存档永远无法击穿渲染器。
	var gpNorm: Dictionary = GPReviewMark.gpNormalize(gpM)
	if gpNorm.is_empty():
		return {}
	var gpPts: Array = []
	for gpRawP in gpNorm.get("pts", []) as Array:
		var gpP: Array = gpRawP as Array
		gpPts.append(gpCanvas.gpScreenFromWorld(Vector2(float(gpP[0]), float(gpP[1]))))
	_gpDrawStroke(gpPts, str(gpNorm.get("kind", "")))
	if str(gpNorm.get("kind", "")) == GPReviewMark.GP_KIND_TEXT:
		_gpDrawText(gpPts[0] as Vector2, str(gpNorm.get("text", "")))
	return gpNorm


func _gpDrawStroke(gpPts: Array, gpKind: String) -> void:
	if gpPts.size() < 2:
		return
	match gpKind:
		GPReviewMark.GP_KIND_ARROW:
			var gpA: Vector2 = gpPts[0] as Vector2
			var gpB: Vector2 = gpPts[1] as Vector2
			draw_line(gpA, gpB, GP_PEN_COLOR, GP_PEN_WIDTH, true)
			_gpDrawArrowHead(gpA, gpB)
		_:
			for gpI in range(1, gpPts.size()):
				draw_line(gpPts[gpI - 1] as Vector2, gpPts[gpI] as Vector2,
					GP_PEN_COLOR, GP_PEN_WIDTH, true)


func _gpDrawArrowHead(gpA: Vector2, gpB: Vector2) -> void:
	var gpDir: Vector2 = (gpB - gpA).normalized()
	if gpDir == Vector2.ZERO:
		return
	var gpSide: Vector2 = Vector2(-gpDir.y, gpDir.x)
	var gpLen: float = 14.0
	var gpW: float = 5.0
	draw_colored_polygon(PackedVector2Array([
		gpB, gpB - gpDir * gpLen + gpSide * gpW, gpB - gpDir * gpLen - gpSide * gpW,
	]), GP_PEN_COLOR)


func _gpDrawText(gpAt: Vector2, gpText: String) -> void:
	var gpFont: Font = get_theme_default_font()
	draw_string(gpFont, gpAt + Vector2(0.0, 14.0), gpText,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 16, GP_PEN_COLOR)


# ---- text input window / 文字输入窗 ----

func _gpOpenTextWin(gpLocal: Vector2) -> void:
	# ADR-48: build hidden, show via popup_centered, never unresizable.
	# ADR-48：构建即隐藏、popup_centered 显示、永不可不缩放。
	_gpTextPt = _gpWorld(gpLocal)
	if _gpTextWin == null:
		_gpTextWin = Window.new()
		_gpTextWin.title = I18n.gpTr("review.marks_text_title")
		_gpTextWin.unresizable = false
		_gpTextWin.visible = false
		_gpTextWin.min_size = Vector2i(320, 90)
		var gpV: VBoxContainer = VBoxContainer.new()
		gpV.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_gpTextWin.add_child(gpV)
		_gpTextEdit = LineEdit.new()
		_gpTextEdit.placeholder_text = I18n.gpTr("review.marks_text_hint")
		gpV.add_child(_gpTextEdit)
		var gpOk: Button = Button.new()
		gpOk.text = I18n.gpTr("review.marks_text_ok")
		gpOk.pressed.connect(_gpCommitText)
		gpV.add_child(gpOk)
		add_child(_gpTextWin)
	_gpTextEdit.text = ""
	_gpTextWin.popup_centered()
	_gpTextEdit.grab_focus()


func _gpCommitText() -> void:
	var gpText: String = _gpTextEdit.text.strip_edges()
	if gpText != "" and gpCanvas != null:
		var gpMark: Dictionary = {
			"sheet_id": gpSheetId(),
			"author": GPPermissions.gpSessionUser,
			"at": Time.get_datetime_string_from_system(),
			"kind": GPReviewMark.GP_KIND_TEXT,
			"pts": [_gpTextPt],
			"text": gpText,
		}
		var gpNorm: Dictionary = GPReviewMark.gpNormalize(gpMark)
		if not gpNorm.is_empty():
			GPReviewCoordinator.gpAddMarkup(gpNorm)
	_gpTextWin.hide()
	queue_redraw()


# ---- toolbar / 工具条 ----

func gpBuildBar() -> void:
	_gpBar = HBoxContainer.new()
	_gpBar.mouse_filter = Control.MOUSE_FILTER_STOP
	_gpBar.visible = false
	add_child(_gpBar)
	var gpTools: Array = [
		[GPReviewMark.GP_KIND_FREEHAND, "review.marks_tool_freehand"],
		[GPReviewMark.GP_KIND_LINE, "review.marks_tool_line"],
		[GPReviewMark.GP_KIND_ARROW, "review.marks_tool_arrow"],
		[GPReviewMark.GP_KIND_TEXT, "review.marks_tool_text"],
	] as Array
	for gpRawT in gpTools:
		var gpT: Array = gpRawT as Array
		var gpBtn: Button = Button.new()
		gpBtn.text = I18n.gpTr(str(gpT[1]))
		gpBtn.pressed.connect(gpSelectTool.bind(str(gpT[0])))
		_gpBar.add_child(gpBtn)
	var gpClear: Button = Button.new()
	gpClear.text = I18n.gpTr("review.marks_clear")
	gpClear.pressed.connect(gpClearSheet)
	_gpBar.add_child(gpClear)
	var gpExit: Button = Button.new()
	gpExit.text = I18n.gpTr("review.marks_exit")
	gpExit.pressed.connect(gpSetEditMode.bind(false))
	_gpBar.add_child(gpExit)
	# Reposition under the toolbar once the layout settles.
	# 布局稳定后把工具条移到画布顶部。
	_gpBar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_gpBar.position = Vector2(8.0, 8.0)
	_gpBar.offset_top = 8.0
	_gpBar.offset_left = 8.0
	_gpBar.offset_right = -8.0


func gpSelectTool(gpKind: String) -> void:
	gpTool = gpKind


func gpBarVisible(gpOn: bool) -> void:
	if _gpBar != null:
		_gpBar.visible = gpOn


# Clear every mark of the active sheet (reviewer-only; enforced by edit mode + capability).
# 清空活动图纸的全部红笔标注（仅校审者；由编辑模式 + 能力位执法）。
func gpClearSheet() -> void:
	if not GPPermissions.gpCanDo("", GPPermissionProvider.GP_CAP_REVIEW_ANNOTATE, ""):
		return
	GPReviewCoordinator.gpSetMarkups(
		GPReviewMark.gpDropSheet(GPReviewCoordinator.gpCommentsMarkups(), gpSheetId()))
	queue_redraw()
