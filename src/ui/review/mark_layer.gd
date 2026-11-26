class_name GPMarkLayer
extends Control
# Copyright © 2026 Jonson Wang
#
# The canvas RED-PEN MARK overlay (W15 patch / ADR-49 D3). ONE Control per canvas, attached
# as a child of GPCanvas2D: it draws every mark of the active sheet (converted from world
# coordinates per frame, so zoom / pan never desyncs) and, in EDIT MODE, consumes the mouse.
# 2026-11-26 second ruling: marks are EDITABLE OBJECTS — click selects, drag moves, endpoint
# handles reshape, double-click edits text IN PLACE (LineEdit overlay, no popup window),
# every mutation goes through the dedicated mark stack (GPReviewCoordinator ops) and is
# undoable. Rendering is open to EVERYONE; EDIT MODE is reviewer-only via
# GP_CAP_REVIEW_ANNOTATE. Interaction model / 交互模型:
#   press on empty space  = draw a new stroke (armed tool);
#   press on a mark       = edit intent — click selects, drag moves the whole mark,
#                           a handle drag reshapes (line / arrow / text);
#   double-click on text  = in-place text edit (any tool); text tool clicks text directly.
# 画布**红笔标注** overlay（W15 补丁 / ADR-49 D3）。每张画布一个 Control，挂为 GPCanvas2D
# 的子节点：逐帧绘制活动图纸的全部标注（世界坐标换算，缩放平移不脱靶），**编辑模式**下消费
# 鼠标。2026-11-26 二次拍板：标注升级为**可编辑对象** —— 点选、拖移、端点手柄改形、双击
# **就地**改字（LineEdit 覆盖层，不再弹窗）；一切变更走**专属标注命令栈**（协调器 op），
# 可撤销。渲染对所有人开放；编辑模式仅校审者（GP_CAP_REVIEW_ANNOTATE 执法）。
#
# Layering / 分层纪律: UI-ONLY consumer of GPReviewMark + GPReviewCoordinator; the pure
# edit geometry lives in GPMarkEdit; no lambda captures (R7); anchors via
# set_anchors_and_offsets_preset (R8).
# 本文件是 GPReviewMark 与 GPReviewCoordinator 的**纯 UI** 消费方；纯编辑几何住 GPMarkEdit；
# 无 lambda 捕获（R7）；锚点走 set_anchors_and_offsets_preset（R8）。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# The one look of the red pen — decided here, never stored in archives.
# 红笔的统一外观 —— 在此决定，永不入档。
const GP_PEN_COLOR: Color = Color(0.85, 0.1, 0.1, 0.9)
const GP_PEN_WIDTH: float = 2.5
# Selection highlight. / 选中高亮。
const GP_SEL_COLOR: Color = Color(0.95, 0.75, 0.1, 0.95)

# The host canvas (world<->screen conversion + gpSheet). / 宿主画布（世界↔屏幕换算 + gpSheet）。
var gpCanvas: GPCanvas2D = null

# Edit mode: false = render-only (mouse passes through), true = tools armed.
# 编辑模式：false = 只渲染（鼠标穿透），true = 工具就绪。
var gpEditMode: bool = false

# The armed tool kind. Tool SELECTION lives in the review toolbox. The value "select"
# arms SELECTION ONLY (2026-11-26 ruling: a dedicated select button — clicks on marks
# select them, empty clicks deselect, nothing is ever drawn).
# 当前选中的笔型。笔型**选择**住在校审工具箱。值为 "select" 时**仅选择**（2026-11-26
# 拍板：专用选择键 —— 点标注即选中，点空白取消选中，绝不落笔）。
var gpTool: String = "freehand"

# The SELECT-ONLY mode (gpTool == "select"). / **仅选择**模式（gpTool == "select"）。
func gpIsSelectMode() -> bool:
	return gpTool == "select"

# The selected mark id (validated against the sheet on every use).
# 选中标注的 id（每次使用都对照图纸校验）。
var gpSelectedId: String = ""

# Drag state: "" = idle, "draw" = new stroke, "point" = endpoint drag, "move" = whole move.
# 拖拽状态："" = 空闲，"draw" = 新笔，"point" = 端点拖拽，"move" = 整体拖移。
var _gpDragKind: String = ""
var _gpDragHandle: int = -1
# Working point list (WORLD Vector2) during a drag. / 拖拽期间的工作点列（世界系 Vector2）。
var _gpWorkPts: Array = []
# Original world pts + press point for the move diff. / move 的原始世界点列与按下点。
var _gpMoveOrig: Array = []
var _gpMoveFrom: Vector2 = Vector2.ZERO

# The in-place text editor (a LineEdit overlay — NO popup window, 2026-11-26 ruling).
# 就地文字编辑器（LineEdit 覆盖层 —— **不弹窗**，2026-11-26 拍板）。
var _gpTextEd: LineEdit = null
var _gpTextEdId: String = ""
var _gpTextEdPt: Vector2 = Vector2.ZERO


# Attach (idempotently) a mark layer to a canvas. Returns the layer, or null with no canvas.
# 幂等地把标注层挂到一张画布上。返回该层；无画布时返回 null。
static func gpAttach(gpCanvas: GPCanvas2D) -> GPMarkLayer:
	var gpLayer: GPMarkLayer = gpOf(gpCanvas)
	if gpLayer != null:
		return gpLayer
	if gpCanvas == null:
		return null
	gpLayer = GPMarkLayer.new()
	gpLayer.gpCanvas = gpCanvas
	gpLayer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gpLayer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gpCanvas.add_child(gpLayer)
	return gpLayer


# Query WITHOUT creating: the existing layer or null. Keyboard routing (the canvas
# shortcuts delegate) uses this — it must never side-effect a layer into existence.
# **只查不建**：已有层或 null。键盘路由（画布快捷键委托）用它 —— 绝不能因查询而副作用建层。
static func gpOf(gpCanvas: GPCanvas2D) -> GPMarkLayer:
	if gpCanvas == null:
		return null
	for gpChild in gpCanvas.get_children():
		var gpExisting: GPMarkLayer = gpChild as GPMarkLayer
		if gpExisting != null:
			return gpExisting
	return null


func _ready() -> void:
	# Render follows the camera every frame; marks are few, redraw is cheap.
	# 渲染逐帧跟随相机；标注数量少，重绘开销可忽略。
	set_process(true)


func _process(_gpDelta: float) -> void:
	# Focus self-heal: an open editor must KEEP keyboard focus — a stray focus loss would
	# let typed letters fall through to the app shortcut layer (the reported b/backpack
	# bug). Clicking away commits first (focus_exited), so this only heals true strays.
	# 焦点自愈：打开的编辑器必须**保住键盘焦点** —— 焦点意外丢失会让输入漏进应用快捷键层
	#（用户报告的 b/背包问题）。点开处会先经 focus_exited 提交，故此自愈只处理真正的漂移。
	if _gpTextEd != null and _gpTextEd.visible and not _gpTextEd.has_focus():
		_gpTextEd.grab_focus()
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
		gpSelectedId = ""
		_gpDropDrag()
		_gpCloseTextEd()
	queue_redraw()


# The active sheet id ("" when no sheet). / 活动图纸 id（无图纸时为 ""）。
func gpSheetId() -> String:
	if gpCanvas == null or gpCanvas.gpSheet == null:
		return ""
	return gpCanvas.gpSheet.gpId


# Delete the selected mark (undoable); true when something was deleted.
# 删除选中的标注（可撤销）；有删除返回 true。
func gpDeleteSelected() -> bool:
	var gpSel: Dictionary = _gpSelectedMark()
	if gpSel.is_empty():
		return false
	var gpOk: bool = GPReviewCoordinator.gpDeleteMark(gpSelectedId)
	gpSelectedId = ""
	return gpOk


func _gui_input(gpEvent: InputEvent) -> void:
	if not gpEditMode:
		return
	if gpEvent is InputEventMouseButton:
		var gpMb: InputEventMouseButton = gpEvent as InputEventMouseButton
		if gpMb.button_index != MOUSE_BUTTON_LEFT:
			return
		if gpMb.pressed:
			_gpOnPress(gpMb.position, gpMb.double_click)
		else:
			_gpOnRelease(gpMb.position)
		accept_event()
	elif gpEvent is InputEventMouseMotion:
		var gpMm: InputEventMouseMotion = gpEvent as InputEventMouseMotion
		_gpOnMotion(gpMm.position)


# While the in-place text editor is open, EVERY key is ours — most importantly letters like
# "b" must never fall through to the app shortcut layer (the reported bug: typing b popped
# the symbol backpack). / 就地文字编辑器打开期间，**一切按键归编辑器** —— 最要紧的是「b」
# 这类字母绝不能漏到应用快捷键层（用户报告：输入 b 弹出图元背包）。
func _unhandled_key_input(gpEvent: InputEvent) -> void:
	if _gpTextEd != null and _gpTextEd.visible and gpEvent is InputEventKey:
		var gpKey: InputEventKey = gpEvent as InputEventKey
		if gpKey.pressed and gpKey.keycode == KEY_ESCAPE:
			_gpCloseTextEd()
		get_viewport().set_input_as_handled()


func _gpOnPress(gpLocal: Vector2, gpDouble: bool) -> void:
	var gpWorld: Vector2 = _gpWorld(gpLocal)
	var gpHitId: String = GPMarkEdit.gpHitMark(
		GPReviewCoordinator.gpCommentsMarkups(), gpSheetId(), gpCanvas, gpLocal)
	# The text tool edits text marks directly and creates on empty space.
	# 文字工具：点中文字标就地编辑，点空白就地新建。
	if gpTool == GPReviewMark.GP_KIND_TEXT:
		var gpTextHit: Dictionary = _gpMarkById(gpHitId)
		if not gpTextHit.is_empty() \
				and str(gpTextHit.get("kind", "")) == GPReviewMark.GP_KIND_TEXT:
			_gpOpenTextEd(gpTextHit)
		else:
			_gpOpenTextEd({}, gpWorld)
		return
	# Any tool: double-click on a text mark = in-place edit.
	# 任意工具：双击文字标 = 就地编辑。
	var gpHit: Dictionary = _gpMarkById(gpHitId)
	if gpDouble and not gpHit.is_empty() \
			and str(gpHit.get("kind", "")) == GPReviewMark.GP_KIND_TEXT:
		_gpOpenTextEd(gpHit)
		return
	# Endpoint handles of the selected mark take precedence (reshape) — SELECT MODE ONLY,
	# same rule as body selection. / 已选中笔迹的端点手柄优先（改形）—— **仅选择模式**，
	# 与点选同一规则。
	var gpSel: Dictionary = _gpSelectedMark()
	if gpIsSelectMode() and not gpSel.is_empty():
		var gpHi: int = GPMarkEdit.gpHandleAt(GPMarkEdit.gpHandles(gpSel, gpCanvas), gpLocal)
		if gpHi >= 0:
			_gpDragKind = "point"
			_gpDragHandle = gpHi
			_gpMoveOrig = GPMarkEdit.gpWorldPts(gpSel)
			_gpWorkPts = _gpMoveOrig.duplicate()
			return
	# Body hit: select + whole-move drag — SELECTION ONLY, in select mode (2026-11-26
	# ruling: the draw tools draw, the select button selects; no mode mixing).
	# 点中笔迹：选中并整体拖移 —— **仅选择模式**（2026-11-26 拍板：绘图工具只画，选择键
	# 只选；两种模式不混）。
	if not gpHit.is_empty() and gpIsSelectMode():
		gpSelectedId = str(gpHit.get("id", ""))
		_gpDragKind = "move"
		_gpMoveFrom = gpWorld
		_gpMoveOrig = GPMarkEdit.gpWorldPts(gpHit)
		_gpWorkPts = _gpMoveOrig.duplicate()
		return
	# Empty space (or body hit OUTSIDE select mode): select mode deselects; a draw tool
	# starts a new stroke. / 空白处（或选择模式之外的笔迹）：选择模式取消选中；绘图工具
	# 开始新一笔。
	gpSelectedId = ""
	if gpIsSelectMode():
		return
	_gpDragKind = "draw"
	_gpWorkPts = [gpWorld]


func _gpOnMotion(gpLocal: Vector2) -> void:
	if _gpDragKind == "":
		return
	if _gpDragKind == "draw":
		if gpTool == GPReviewMark.GP_KIND_FREEHAND:
			_gpWorkPts.append(_gpWorld(gpLocal))
		elif gpTool == GPReviewMark.GP_KIND_LINE \
				or gpTool == GPReviewMark.GP_KIND_ARROW:
			# Live preview: the second point tracks the pointer. / 实时预览：第二点跟随指针。
			if not _gpWorkPts.is_empty():
				_gpWorkPts = [_gpWorkPts[0] as Vector2, _gpWorld(gpLocal)]
	elif _gpDragKind == "point":
		_gpWorkPts = GPMarkEdit.gpWithPoint(_gpWorkPts, _gpDragHandle, _gpWorld(gpLocal))
	elif _gpDragKind == "move":
		_gpWorkPts = GPMarkEdit.gpTranslated(_gpMoveOrig, _gpWorld(gpLocal) - _gpMoveFrom)
	accept_event()


func _gpOnRelease(gpLocal: Vector2) -> void:
	if _gpDragKind == "draw":
		match gpTool:
			GPReviewMark.GP_KIND_LINE, GPReviewMark.GP_KIND_ARROW:
				if _gpWorkPts.size() == 2 and (_gpWorkPts[0] as Vector2).distance_to(
						_gpWorkPts[1] as Vector2) >= 2.0:
					_gpCommit(_gpWorkPts)
			_:
				if _gpWorkPts.size() >= 2:
					_gpCommit(_gpWorkPts)
	elif _gpDragKind == "point" or _gpDragKind == "move":
		var gpSel: Dictionary = _gpSelectedMark()
		if not gpSel.is_empty() and GPMarkEdit.gpMoved(_gpMoveOrig, _gpWorkPts):
			var gpAfter: Dictionary = gpSel.duplicate(true)
			gpAfter["pts"] = GPReviewMark.gpSerializePts(_gpWorkPts)
			GPReviewCoordinator.gpUpdateMark(gpSel, gpAfter)
	_gpDropDrag()


func _gpDropDrag() -> void:
	_gpDragKind = ""
	_gpDragHandle = -1
	_gpWorkPts = []
	_gpMoveOrig = []


# Commit a freshly drawn stroke. / 落一笔新画的笔迹。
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


# ---- in-place text editor / 就地文字编辑器 ----

# Open the overlay editor: gpMark non-empty = edit that mark; empty = create at gpNewWorld.
# 打开覆盖编辑器：gpMark 非空 = 编辑该标注；空 = 在 gpNewWorld 新建。
func _gpOpenTextEd(gpMark: Dictionary, gpNewWorld: Vector2 = Vector2.ZERO) -> void:
	_gpCloseTextEd()
	_gpDropDrag()
	if gpMark.is_empty():
		_gpTextEdId = ""
		_gpTextEdPt = gpNewWorld
		_gpEnsureTextEd().text = ""
	else:
		var gpNorm: Dictionary = GPReviewMark.gpNormalize(gpMark)
		if gpNorm.is_empty():
			return
		_gpTextEdId = str(gpNorm.get("id", ""))
		var gpP: Array = (gpNorm.get("pts", []) as Array)[0] as Array
		_gpTextEdPt = Vector2(float(gpP[0]), float(gpP[1]))
		_gpEnsureTextEd().text = str(gpNorm.get("text", ""))
	var gpScr: Vector2 = gpCanvas.gpScreenFromWorld(_gpTextEdPt)
	_gpTextEd.position = gpScr + Vector2(0.0, -13.0)
	_gpTextEd.size = Vector2(220.0, 26.0)
	_gpTextEd.visible = true
	_gpTextEd.grab_focus()
	_gpTextEd.caret_column = _gpTextEd.text.length()


func _gpEnsureTextEd() -> LineEdit:
	if _gpTextEd == null:
		_gpTextEd = LineEdit.new()
		_gpTextEd.visible = false
		_gpTextEd.text_submitted.connect(_gpCommitTextEd)
		_gpTextEd.focus_exited.connect(_gpCommitTextEd)
		add_child(_gpTextEd)
	return _gpTextEd


func _gpCommitTextEd(_gpT: String = "") -> void:
	# focus_exited also fires after we hide the editor — the visibility guard keeps the
	# double commit out. / 我们隐藏编辑器后 focus_exited 仍会触发 —— 可见性守卫挡住二次提交。
	if _gpTextEd == null or not _gpTextEd.visible:
		return
	var gpText: String = _gpTextEd.text.strip_edges()
	var gpEditingId: String = _gpTextEdId
	var gpPt: Vector2 = _gpTextEdPt
	_gpTextEd.visible = false
	_gpTextEdId = ""
	_gpTextEdPt = Vector2.ZERO
	if gpText == "":
		return
	if gpEditingId != "":
		# Edit: same id, new text (undoable). / 编辑：同 id 改字（可撤销）。
		var gpBefore: Dictionary = _gpMarkById(gpEditingId)
		if gpBefore.is_empty() or str(gpBefore.get("text", "")) == gpText:
			return
		var gpAfter: Dictionary = gpBefore.duplicate(true)
		gpAfter["text"] = gpText
		GPReviewCoordinator.gpUpdateMark(gpBefore, gpAfter)
		return
	# Create: one text mark at the anchor. / 新建：锚点处一条文字标注。
	var gpMark: Dictionary = {
		"sheet_id": gpSheetId(),
		"author": GPPermissions.gpSessionUser,
		"at": Time.get_datetime_string_from_system(),
		"kind": GPReviewMark.GP_KIND_TEXT,
		"pts": GPReviewMark.gpSerializePts([gpPt]),
		"text": gpText,
	}
	var gpNorm: Dictionary = GPReviewMark.gpNormalize(gpMark)
	if not gpNorm.is_empty():
		GPReviewCoordinator.gpAddMarkup(gpNorm)


# Closing COMMITS the pending text (never silently discards what was typed). The commit's
# own visibility guard keeps the re-entry (focus_exited after hide) out.
# 关闭即**提交**未决文字（绝不静默丢弃已输入内容）。提交自身的可见性守卫挡住重入
#（隐藏后的 focus_exited）。
func _gpCloseTextEd() -> void:
	_gpCommitTextEd()


# ---- lookups / 查找 ----

func _gpWorld(gpLocal: Vector2) -> Vector2:
	return gpCanvas.gpWorldFromScreen(gpLocal)


func _gpMarkById(gpId: String) -> Dictionary:
	if gpId == "":
		return {}
	for gpRaw in GPReviewCoordinator.gpCommentsMarkups():
		var gpM: Dictionary = gpRaw as Dictionary
		if str(gpM.get("id", "")) == gpId:
			return gpM
	return {}


# The selected mark, validated (missing / other sheet = silently deselected).
# 选中的标注，带校验（已删 / 已切图纸 = 静默取消选中）。
func _gpSelectedMark() -> Dictionary:
	if gpSelectedId == "":
		return {}
	var gpM: Dictionary = _gpMarkById(gpSelectedId)
	if gpM.is_empty() or str(gpM.get("sheet_id", "")) != gpSheetId():
		gpSelectedId = ""
		return {}
	return gpM


# ---- drawing / 绘制 ----

func _draw() -> void:
	if gpCanvas == null or gpCanvas.gpSheet == null:
		return
	var gpSel: Dictionary = _gpSelectedMark()
	var gpMarks: Array = GPReviewMark.gpForSheet(
		GPReviewCoordinator.gpCommentsMarkups(), gpSheetId())
	for gpRaw in gpMarks:
		var gpM: Dictionary = gpRaw as Dictionary
		# A mark being dragged is drawn from its working copy, not the stored one.
		# 拖拽中的标注以工作副本绘制，不画存量形态。
		if (_gpDragKind == "point" or _gpDragKind == "move") \
				and str(gpM.get("id", "")) == gpSelectedId:
			continue
		_gpDrawOne(gpM)
	# The live draft / working shape. / 实时草稿 / 工作形态。
	if _gpDragKind == "draw" and gpTool != GPReviewMark.GP_KIND_TEXT \
			and not _gpWorkPts.is_empty():
		_gpDrawWorkPts(gpTool)
	elif (_gpDragKind == "point" or _gpDragKind == "move") and not _gpWorkPts.is_empty():
		_gpDrawWorkPts(str(gpSel.get("kind", "")))
	# Selection adornments. / 选中装饰。
	if not gpSel.is_empty():
		_gpDrawSelection(gpSel)


func _gpDrawWorkPts(gpKind: String) -> void:
	var gpScr: Array = []
	for gpRawP in _gpWorkPts:
		gpScr.append(gpCanvas.gpScreenFromWorld(gpRawP as Vector2))
	_gpDrawStroke(gpScr, gpKind)


func _gpDrawSelection(gpSel: Dictionary) -> void:
	for gpRaw in GPMarkEdit.gpSelPrims(gpSel, gpCanvas, GP_SEL_COLOR):
		var gpPrim: Dictionary = gpRaw as Dictionary
		draw_rect(gpPrim["rect"] as Rect2, gpPrim["color"] as Color,
			bool(gpPrim["filled"]), 1.5)


func _gpDrawOne(gpM: Dictionary) -> Dictionary:
	# Normalize again so hand-edited archives can never crash the renderer.
	# 再次归一化，使手改存档永远无法击穿渲染器。
	var gpNorm: Dictionary = GPReviewMark.gpNormalize(gpM)
	if gpNorm.is_empty():
		return {}
	var gpPts: Array = GPMarkEdit.gpScreenPts(gpNorm, gpCanvas)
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
