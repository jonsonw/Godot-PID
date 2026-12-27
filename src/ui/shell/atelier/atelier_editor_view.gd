class_name GPAtelierEditorView
extends Control
# Copyright © 2026 Jonson Wang
# The fullscreen SYMBOL EDITOR view of the atelier (ADR-55 batch 1B): the BEDIT-style drawing
# surface hosted in its own tab. The working model, tools, undo/redo and command stack are
# GPSymbolEditor — the SAME instance contract the Make-Symbol dialog uses (zero logic copied);
# this file only assembles the bands around it. Saving delegates to GPSymbolSaveService (the
# ONE save authority shared with the drawing app), and a CLI-style pack draft can be opened
# into the editor (shape + ports + category + schema prefilled).
# 工坊的全屏图元编辑视图（ADR-55 批次 1B）：BEDIT 风格绘制面进入自己的标签页。工作模型、
# 工具、撤销 / 重做与命令栈都是 GPSymbolEditor —— 与「生成图元」对话框**同一份**实例契约
#（零逻辑复制）；本文件只围绕它装配各控件带。保存委托 GPSymbolSaveService（与绘图应用共用
# 的**唯一**保存权威），CLI 风格的符号包草稿可载入编辑器（几何 + 端口 + 类别 + 模板预填）。
#
# S2 pin: this file is a screen — no shell-contract member, no canvas/document imports.
# S2 钉：本文件是屏幕 —— 无外壳契约成员，零画布 / 文档引入。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

var gpEditor: GPSymbolEditor = null
var gpNameEdit: LineEdit = null
var gpSaveBtn: Button = null
var _gpPreview: Control = null
var _gpCatBtn: OptionButton = null
var _gpCatKeys: Array[String] = []
var _gpDisplayEdit: LineEdit = null
var _gpToolBtns: Array[Button] = []
var _gpUndoBtn: Button = null
var _gpRedoBtn: Button = null
var _gpPortPanel: GPPortEditorPanel = null
var _gpDelShape: Button = null
var _gpShapeHint: Label = null
var _gpHint: Label = null
var _gpSchema: GPPropertySchema = GPPropertySchema.new()
var _gpFileDialog: FileDialog = null

const GP_PREVIEW_MIN: Vector2 = Vector2(0.0, 300.0)


func _ready() -> void:
	gpBuild()


# Build the view. IDEMPOTENT — tests call this explicitly (headless _initialize never fires
# _ready); at real runtime _ready is the only caller.
# 构建本视图。**幂等** —— 测试显式调用（headless _initialize 不触发 _ready）；真实运行时
# 只有 _ready 调用它。
func gpBuild() -> void:
	if gpEditor != null:
		return
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Own the editor and wire its signals BEFORE any band builds against it (the dialog's
	# lesson: model before UI).
	# 先持有编辑器并接好信号，再装配任何控件带（对话框的教训：模型先于 UI）。
	gpEditor = GPSymbolEditor.new()
	gpEditor.gpChanged.connect(_gpOnEditorChanged)
	gpEditor.gpToolChanged.connect(_gpOnToolChanged)
	var gpV: VBoxContainer = VBoxContainer.new()
	gpV.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gpV.add_theme_constant_override("separation", 6)
	add_child(gpV)
	# Band 1: tool row. / 带 1：工具行。
	gpV.add_child(_gpNewToolRow())
	# Band 2: the drawing surface, expandable. / 带 2：绘制面，可扩展。
	var gpPanel: PanelContainer = PanelContainer.new()
	gpPanel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gpV.add_child(gpPanel)
	_gpPreview = _gpNewPreview()
	gpPanel.add_child(_gpPreview)
	# Band 3: identity (category / name / display). / 带 3：身份（类别 / 名称 / 显示名）。
	gpV.add_child(_gpNewIdentityBand())
	# Band 4: port + shape panels side by side. / 带 4：端口与图形面板并排。
	var gpEdRow: HBoxContainer = HBoxContainer.new()
	gpEdRow.add_theme_constant_override("separation", 8)
	gpEdRow.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_gpPortPanel = GPPortEditorPanel.new()
	_gpPortPanel.gpBuild(gpEditor)
	gpPortPanelMount(gpEdRow)
	gpEdRow.add_child(_gpNewShapePanel())
	gpV.add_child(gpEdRow)
	# Band 5: actions (draft open + save) + hint. / 带 5：操作（打开草稿 + 保存）+ 提示。
	gpV.add_child(_gpNewActionBand())
	_gpRefreshUndoButtons()
	_gpRefreshSave()


func gpPortPanelMount(gpRow: HBoxContainer) -> void:
	_gpPortPanel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpRow.add_child(_gpPortPanel)


# Tool row: the same six tools as the dialog, undo / redo beside them (steering wheel next to
# the tool that drew the mistake).
# 工具行：与对话框相同的六个工具，撤销 / 重做并排（方向盘就挨着画错的那个工具）。
func _gpNewToolRow() -> HBoxContainer:
	var gpRow: HBoxContainer = HBoxContainer.new()
	gpRow.add_theme_constant_override("separation", 4)
	var gpLabels: Array[String] = [
		I18n.gpTr("make_symbol.tool_select"),
		I18n.gpTr("make_symbol.tool_port"),
		I18n.gpTr("make_symbol.tool_line"),
		I18n.gpTr("make_symbol.tool_rect"),
		I18n.gpTr("make_symbol.tool_circle"),
		I18n.gpTr("make_symbol.tool_poly"),
	]
	for gpI in range(gpLabels.size()):
		var gpB: Button = Button.new()
		gpB.toggle_mode = true
		gpB.text = gpLabels[gpI]
		gpB.size_flags_horizontal = Control.SIZE_EXPAND_FILL
 # Bind the loop index by value so every button keeps its own tool.
 # 用 .bind 把循环索引按值固定，使每个按钮保留各自的工具。
		gpB.pressed.connect(gpEditor.gpSetTool.bind(gpI))
		_gpToolBtns.append(gpB)
		gpRow.add_child(gpB)
	var gpGap: Control = Control.new()
	gpGap.custom_minimum_size = Vector2(10.0, 0.0)
	gpRow.add_child(gpGap)
	_gpUndoBtn = Button.new()
	_gpUndoBtn.text = I18n.gpTr("make_symbol.undo")
	_gpUndoBtn.disabled = true
	_gpUndoBtn.pressed.connect(func() -> void: gpEditor.gpUndo())
	gpRow.add_child(_gpUndoBtn)
	_gpRedoBtn = Button.new()
	_gpRedoBtn.text = I18n.gpTr("make_symbol.redo")
	_gpRedoBtn.disabled = true
	_gpRedoBtn.pressed.connect(func() -> void: gpEditor.gpRedo())
	gpRow.add_child(_gpRedoBtn)
	return gpRow


# Interactive drawing surface: draws + forwards input to the editor (same pattern as the dialog).
# 可交互绘制面：绘制并把输入转发给编辑器（与对话框同一范式）。
func _gpNewPreview() -> Control:
	var gpC: Control = Control.new()
	gpC.custom_minimum_size = GP_PREVIEW_MIN
	gpC.clip_contents = true
	gpC.mouse_filter = Control.MOUSE_FILTER_STOP
	gpC.draw.connect(func() -> void: gpEditor.gpDraw(gpC))
	gpC.gui_input.connect(func(gpEv: InputEvent) -> void: gpEditor.gpOnInput(gpEv))
	return gpC


# Category dropdown + internal name (id source) + display name + type-layer template button.
# 类别下拉 + 内部名称（id 来源）+ 显示名 + 类型层模板按钮。
func _gpNewIdentityBand() -> HBoxContainer:
	var gpRow: HBoxContainer = HBoxContainer.new()
	gpRow.add_theme_constant_override("separation", 6)
	var gpCatLabel: Label = Label.new()
	gpCatLabel.text = I18n.gpTr("make_symbol.category") + ":"
	gpRow.add_child(gpCatLabel)
	_gpCatKeys = GPSymbolCategories.gpCategoryList()
	_gpCatBtn = OptionButton.new()
	for gpC in _gpCatKeys:
		_gpCatBtn.add_item(I18n.gpTr(gpC))
	_gpCatBtn.selected = _gpCatKeys.find("general") if _gpCatKeys.find("general") >= 0 else 0
	gpRow.add_child(_gpCatBtn)
	_gpCatBtn.item_selected.connect(func(_gpI: int) -> void: gpEditor.gpSetCategory(_gpCurrentCat()))
	var gpNameLabel: Label = Label.new()
	gpNameLabel.text = I18n.gpTr("make_symbol.name") + ":"
	gpRow.add_child(gpNameLabel)
	gpNameEdit = LineEdit.new()
	gpNameEdit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpRow.add_child(gpNameEdit)
	var gpDispLabel: Label = Label.new()
	gpDispLabel.text = I18n.gpTr("make_symbol.display_name") + ":"
	gpRow.add_child(gpDispLabel)
	_gpDisplayEdit = LineEdit.new()
	_gpDisplayEdit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpRow.add_child(_gpDisplayEdit)
	gpRow.add_child(_gpNewSchemaButton())
	return gpRow


# Property-template button. Lazily loads the schema dialog script (startup discipline: never
# parse the 406-line dialog subtree for a button the user may never press); the owner Window is
# resolved at PRESS time (this view is a Control — no Window at headless build time).
# 属性模板按钮。惰性加载 schema 对话框脚本（启动纪律：用户可能永不点击的按钮不去解析其
# 406 行子树）；宿主 Window 在**按压时**解析（本视图是 Control —— headless 构建期没有 Window）。
func _gpNewSchemaButton() -> Button:
	var gpB: Button = Button.new()
	gpB.text = "%s (%d)" % [I18n.gpTr("make_symbol.attrs"), _gpSchema.gpFields.size()]
	gpB.pressed.connect(func() -> void:
		var gpWin: Window = get_window()
		if gpWin == null:
			return
		# Deliberately UNTYPED locals: naming the dialog class would defeat the lazy load.
		# 刻意不用类型标注：点名对话框类会使惰性加载失效。
		var gpDlgScript: GDScript = load("res://src/ui/dialogs/symbol_editor/symbol_schema_dialog.gd") as GDScript
		var gpDlg = gpDlgScript.gpOpen(gpWin, _gpSchema)
		gpDlg.gpConfirmed.connect(func() -> void:
			gpB.text = "%s (%d)" % [I18n.gpTr("make_symbol.attrs"), _gpSchema.gpFields.size()]))
	return gpB


# Glyph-geometry panel: delete the selected primitive + a status hint.
# 图形面板：删除选中图元 + 状态提示。
func _gpNewShapePanel() -> PanelContainer:
	var gpPanel: PanelContainer = PanelContainer.new()
	var gpBox: VBoxContainer = VBoxContainer.new()
	gpBox.add_theme_constant_override("separation", 4)
	var gpTitle: Label = Label.new()
	gpTitle.text = I18n.gpTr("make_symbol.shapes")
	gpBox.add_child(gpTitle)
	_gpDelShape = Button.new()
	_gpDelShape.text = I18n.gpTr("make_symbol.delete_shape")
	_gpDelShape.disabled = true
	_gpDelShape.pressed.connect(func() -> void: gpEditor.gpDeleteSelectedShape())
	gpBox.add_child(_gpDelShape)
	_gpShapeHint = Label.new()
	_gpShapeHint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_gpShapeHint.custom_minimum_size = Vector2(0.0, 28.0)
	gpBox.add_child(_gpShapeHint)
	gpPanel.add_child(gpBox)
	return gpPanel


# Action band: draft open + save + hint. / 操作带：打开草稿 + 保存 + 提示。
func _gpNewActionBand() -> HBoxContainer:
	var gpRow: HBoxContainer = HBoxContainer.new()
	gpRow.add_theme_constant_override("separation", 6)
	var gpOpen: Button = Button.new()
	gpOpen.text = I18n.gpTr("atelier.editor_open_draft")
	gpOpen.pressed.connect(_gpOnOpenDraft)
	gpRow.add_child(gpOpen)
	gpSaveBtn = Button.new()
	gpSaveBtn.text = I18n.gpTr("atelier.editor_save_btn")
	gpSaveBtn.disabled = true
	gpSaveBtn.pressed.connect(_gpOnSave)
	gpRow.add_child(gpSaveBtn)
	_gpHint = Label.new()
	_gpHint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_gpHint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gpHint.add_theme_color_override("font_color", Color(0.85, 0.45, 0.2))
	gpRow.add_child(_gpHint)
	gpNameEdit.text_changed.connect(func(_gpT: String) -> void: _gpRefreshSave())
	return gpRow


# Draft open: the project-center FileDialog discipline (lazy single instance, 1-param method
# connects DIRECTLY to file_selected, popup shows it — no visible gymnastics needed).
# 打开草稿：项目中心的 FileDialog 纪律（惰性单实例，单参方法**直接**连 file_selected，
# popup 负责显示 —— 无需任何 visible 体操）。
func _gpOnOpenDraft() -> void:
	var gpWin: Window = get_window()
	if gpWin == null:
		return
	if _gpFileDialog == null:
		_gpFileDialog = FileDialog.new()
		_gpFileDialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		_gpFileDialog.access = FileDialog.ACCESS_FILESYSTEM
		_gpFileDialog.filters = PackedStringArray(["*.json"])
		_gpFileDialog.file_selected.connect(_gpOnDraftPicked)
		gpWin.add_child(_gpFileDialog)
	_gpFileDialog.popup_centered(Vector2i(720, 480))


func _gpOnDraftPicked(gpPath: String) -> void:
	var gpText: String = GPFileGateway.gpReadText(gpPath)
	var gpJson: Variant = JSON.parse_string(gpText) if gpText != "" else null
	var gpDict: Dictionary = (gpJson as Dictionary) if gpJson is Dictionary else {}
	if not gpLoadDraftDict(gpDict):
		gpHintSet(I18n.gpTr("atelier.editor_draft_err") % gpPath)
		return
	gpHintSet(I18n.gpTr("atelier.editor_draft_ok") % gpPath)


# Load a CLI-style pack draft dict into the editor (shape + ports + category + display + schema).
# Returns false when the draft carries no drawable geometry — honest, never a half-loaded state.
# 把 CLI 风格的符号包草稿字典载入编辑器（几何 + 端口 + 类别 + 显示名 + 模板）。草稿不含可绘制
# 几何时返回 false —— 诚实，绝不留半载状态。
func gpLoadDraftDict(gpDict: Dictionary) -> bool:
	var gpArr: Array = gpDict.get("symbols", []) as Array
	if gpArr.is_empty() or not (gpArr[0] is Dictionary):
		return false
	var gpSym: Dictionary = gpArr[0] as Dictionary
	var gpShapes: Array[GPShape] = GPShapeSpec.gpFromSpec(gpSym.get("shape", {}) as Dictionary)
	if gpShapes.is_empty():
		return false
	var gpPorts: Array[GPPort] = GPPortSpec.gpFromDicts(gpSym.get("ports", []) as Array)
	gpEditor.gpInit(gpShapes, gpPorts)
	var gpCat: String = str(gpSym.get("category", "general"))
	var gpIdx: int = _gpCatKeys.find(gpCat)
	if gpIdx >= 0:
		_gpCatBtn.selected = gpIdx
	gpEditor.gpSetCategory(_gpCurrentCat())
	gpNameEdit.text = str(gpSym.get("display_name", ""))
	_gpDisplayEdit.text = str(gpSym.get("display_name", ""))
	var gpSd: Variant = gpSym.get("schema", null)
	if gpSd is Dictionary and (gpSd as Dictionary).has("fields"):
		_gpSchema = GPPropertySchema.new()
		_gpSchema.gpFromDict(gpSd as Dictionary)
	_gpRefreshSave()
	return true


# ADR-55 1D: load the DTO snapshot the drawing app handed over via the boot router. ONE payload
# format serves BOTH entry kinds — a def edit (source_id set; save overwrites by the save
# service's name+category rule) and a shape promote (empty source; save allocates a fresh id).
# A builtin's glyphs arrive with an EMPTY name: built-ins are read-only (D3), so the user names
# the copy themselves and the save allocates a new user id — nothing is registered behind
# their back, and the protection refusal stays reachable for name collisions.
# ADR-55 1D：载入绘图应用经 boot 路由器移交的 DTO 快照。**单一**载荷格式服务两种入口 ——
# 图元编辑（source_id 非空；保存按保存服务的名称+类别规则覆盖）与图形提升（source 为空；
# 保存分配全新 id）。内置图元的几何以**空名**到达：内置只读（D3），副本由用户亲自命名，
# 保存即分配新的用户 id —— 绝不在用户背后注册任何东西，撞名时内置保护拒绝依然可达。
func gpLoadEditPayload(gpPayload: Dictionary) -> bool:
	var gpShapes: Array[GPShape] = GPShapeSpec.gpFromSpec(gpPayload.get("shape", {}) as Dictionary)
	if gpShapes.is_empty():
		# Self-contained honesty: the refusal names itself on the hint line, whoever drives
		# the load (the shell hand-off, a test, a future entry path).
		# 自洽诚实：拒绝在提示行自报家门，无论驱动者是谁（外壳移交、测试、将来入口）。
		gpHintSet(I18n.gpTr("atelier.editor_payload_err"))
		return false
	var gpPorts: Array[GPPort] = GPPortSpec.gpFromDicts(gpPayload.get("ports", []) as Array)
	gpEditor.gpInit(gpShapes, gpPorts)
	var gpCat: String = str(gpPayload.get("category", "general"))
	var gpIdx: int = _gpCatKeys.find(gpCat)
	if gpIdx >= 0:
		_gpCatBtn.selected = gpIdx
	gpEditor.gpSetCategory(_gpCurrentCat())
	gpNameEdit.text = str(gpPayload.get("name", ""))
	_gpDisplayEdit.text = str(gpPayload.get("display_name", ""))
	var gpSd: Variant = gpPayload.get("schema", null)
	if gpSd is Dictionary and (gpSd as Dictionary).has("fields"):
		_gpSchema = GPPropertySchema.new()
		_gpSchema.gpFromDict(gpSd as Dictionary)
	_gpRefreshSave()
	# Outcome on the SAME hint line the save reports to — one truth surface.
	# 结果写在保存上报的**同一条**提示行上 —— 唯一真相面。
	if gpPayload.has("source_id") and str(gpPayload.get("source_id", "")) != "":
		gpHintSet(I18n.gpTr("atelier.editor_payload_ok") % str(gpPayload.get("source_id")))
	else:
		gpHintSet(I18n.gpTr("atelier.editor_payload_promote"))
	return true


# Save through the ONE authority; the hint reports the outcome verbatim (created id / overwrite
# target / refusal reason). The model is KEPT — the atelier is a workshop, not a fire-and-forget
# dialog.
# 经**唯一**权威保存；提示原样上报结果（创建的 id / 覆盖目标 / 拒绝原因）。模型**保留** ——
# 工坊是工作台，不是一锤子对话框。
func _gpOnSave() -> void:
	var gpResult: Dictionary = GPSymbolSaveService.gpSave(gpNameEdit.text,
			_gpDisplayEdit.text, _gpCurrentCat(),
			gpEditor.gpShapes, gpEditor.gpAuthorPorts(), _gpSchema)
	gpHintSet(str(gpResult.get("hint", "")))


# ---- delegation glue (UI <-> GPSymbolEditor) ----
# 委托胶水层（UI <-> GPSymbolEditor）

func _gpOnEditorChanged() -> void:
	if _gpPreview != null:
		_gpPreview.queue_redraw()
	if _gpPortPanel != null:
		_gpPortPanel.gpSync()
	_gpSyncShapePanel()
	_gpRefreshUndoButtons()


func _gpOnToolChanged(gpKind: int) -> void:
	for gpI in range(_gpToolBtns.size()):
		_gpToolBtns[gpI].button_pressed = (gpI == gpKind)


func _gpSyncShapePanel() -> void:
	if _gpDelShape == null or gpEditor == null:
		return
	if gpEditor.gpSelShape >= 0 and gpEditor.gpSelShape < gpEditor.gpShapes.size():
		_gpDelShape.disabled = false
		_gpShapeHint.text = I18n.gpTr("make_symbol.shape_selected") % (gpEditor.gpSelShape + 1)
	else:
		_gpDelShape.disabled = true
		_gpShapeHint.text = I18n.gpTr("make_symbol.no_shape_selected") % gpEditor.gpShapes.size()


func _gpRefreshUndoButtons() -> void:
	if _gpUndoBtn == null or gpEditor == null:
		return
	var gpLabel: String = gpEditor.gpUndoLabel()
	_gpUndoBtn.disabled = not gpEditor.gpCanUndo()
	_gpUndoBtn.text = I18n.gpTr("make_symbol.undo") if gpLabel == "" else "%s (%s)" % [
		I18n.gpTr("make_symbol.undo"), gpLabel]
	_gpRedoBtn.disabled = not gpEditor.gpCanRedo()


func _gpRefreshSave() -> void:
	if gpSaveBtn == null or gpNameEdit == null:
		return
	gpSaveBtn.disabled = gpNameEdit.text.strip_edges() == ""
	if gpSaveBtn.disabled:
		gpHintSet(I18n.gpTr("make_symbol.name_empty"))


func _gpCurrentCat() -> String:
	if _gpCatBtn != null and _gpCatBtn.selected >= 0 and _gpCatBtn.selected < _gpCatKeys.size():
		return _gpCatKeys[_gpCatBtn.selected]
	return "general"


# Hint write-through (public so tests read what the user reads — one truth).
# 提示写入直通（公开：测试读取的与用户看到的是**同一条**真相）。
func gpHintSet(gpText: String) -> void:
	_gpHint.text = gpText
