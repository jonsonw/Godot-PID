class_name GPSymbolImportDialog
extends Window
# Copyright © 2026 Jonson Wang
# The in-app "Import Symbol" dialog (ADR-51 D3). Receives a VALIDATED GPSymbolPackDraft from
# the io importer (GPSymbolPackImport.gpReadSource), previews the glyph with the palette's own
# painter, lets the user adjust the display name and the category, previews the id that WILL be
# allocated (read-only — allocation authority is GPSymbolNaming at confirm time), and on confirm
# allocates the C-rule id, persists through io and registers the def into the live library.
# Import NEVER overwrites: an existing name+category blocks OK (honest refusal, no silent loss).
# 应用内「导入图元」对话框（ADR-51 D3）。接收 io 导入器（GPSymbolPackImport.gpReadSource）
# 产出的已校验 GPSymbolPackDraft，用图元库自带的绘制器预览字形，允许用户改显示名与类别，
# 只读预览「将要分配」的 id（分配权威在确认时的 GPSymbolNaming），确认后分配 C 规则 id、
# 经 io 落盘并把 def 注册进活动图元库。导入绝不覆盖：同名同类别将阻止确定（如实拒绝，无静默丢失）。
#
# Window rules (ADR-48 + the X-key iron law): the dialog is created hidden, shown ONLY through
# gpPopupContentFitted (content-adaptive + unresizable=false + popup centered), the content root
# is FULL_RECT, and close_requested is wired the instant the dialog is built — the native X
# never closes a Godot window by itself, and X here means cancel.
# 窗口准则（ADR-48 + X 键铁律）：对话框创建即隐藏，只经 gpPopupContentFitted 显示
#（按内容定尺寸 + unresizable=false + 居中弹出），内容根 FULL_RECT，构建完成后立即接线
# close_requested —— Godot 原生 X 从不自动关窗，此处 X 即取消。
#
# Port policy (D3): DXF-derived packs ship ports; plain SVG imports arrive with ZERO ports.
# The dialog says so honestly and points at post-import editing instead of embedding a
# half-baked port editor (out of W17 scope by plan).
# 端口策略（D3）：DXF 推断包自带端口；纯 SVG 导入为 0 端口。对话框如实言明，并指向
# 导入后的编辑补口，而非内嵌一个半成品的端口编辑器（方案明确不在 W17 范围）。

# Emitted after the pack is persisted AND registered; carries the allocated id.
# 包落盘并注册完成后发出；携带分配的 id。
signal gpImported(gpSymbolId: String)
# Emitted when the user cancels (or closes the dialog without confirming).
# 用户取消（或未确认关闭）时发出。
signal gpCancelled

# The validated draft from the io importer. / io 导入器产出的已校验草稿。
var gpDraft: GPSymbolPackDraft = null
# Source file path, shown verbatim for provenance. / 来源文件路径，原样展示以便溯源。
var gpSourcePath: String = ""

# -- widgets / 控件 --
var _gpPreview: Control = null
var _gpNameEdit: LineEdit = null
var _gpCatBtn: OptionButton = null
var _gpCatKeys: Array[String] = []
var _gpIdLabel: Label = null
var _gpPortsLabel: Label = null
var _gpHint: Label = null
var _gpOk: Button = null
# True while the delayed close after a successful import is pending (guards the timer).
# 导入成功后的延迟关窗进行中时为真（守护计时器）。
var _gpClosing: bool = false

const GP_PREVIEW_SIZE: Vector2 = Vector2(260.0, 200.0)


# Open the dialog (static convenience): embed into gpOwner, build, show fitted.
# 打开对话框（静态便捷方法）：嵌入 gpOwner，构建后按内容适配显示。
static func gpOpen(gpOwner: Window, gpDraftIn: GPSymbolPackDraft, gpSourcePath: String) -> GPSymbolImportDialog:
	var gpDlg: GPSymbolImportDialog = GPSymbolImportDialog.new()
	gpDlg.gpDraft = gpDraftIn
	gpDlg.gpSourcePath = gpSourcePath
	gpOwner.add_child(gpDlg)
	gpDlg._gpBuild()
	GPWindowFit.gpPopupContentFitted(gpDlg, gpOwner, Vector2i(420, 420), Vector2i(620, 760))
	return gpDlg


func _ready() -> void:
	title = I18n.gpTr("symbol_import.title")
	exclusive = true


# Build the dialog body: preview + identity rows + ports/hint + actions.
# 构建对话框主体：预览 + 身份行 + 端口/提示 + 操作行。
func _gpBuild() -> void:
	var gpRoot: VBoxContainer = VBoxContainer.new()
	gpRoot.name = "Root"
	gpRoot.add_theme_constant_override("separation", 8)
	gpRoot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(gpRoot)
	var gpBody: VBoxContainer = VBoxContainer.new()
	gpBody.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpBody.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gpBody.add_theme_constant_override("separation", 8)
	var gpScroll: ScrollContainer = ScrollContainer.new()
	gpScroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpScroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gpScroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	gpScroll.add_child(gpBody)
	gpRoot.add_child(gpScroll)
	_gpBuildPreview(gpBody)
	_gpBuildIdentity(gpBody)
	_gpBuildPorts(gpBody)
	_gpBuildHint(gpBody)
	_gpBuildActions(gpRoot)
	# X-key iron law: wire close_requested the moment the body exists — X = cancel.
	# X 键铁律：主体一就位即接线 close_requested —— X 即取消。
	close_requested.connect(_gpOnCancel)
	_gpRefreshState()


# Vector preview drawn with the palette's own painter + port dots with direction stubs.
# 用图元库自带绘制器的矢量预览 + 带方向短线的端口点。
func _gpBuildPreview(gpBody: VBoxContainer) -> void:
	var gpPanel: PanelContainer = PanelContainer.new()
	gpPanel.custom_minimum_size = GP_PREVIEW_SIZE
	gpPanel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpBody.add_child(gpPanel)
	_gpPreview = Control.new()
	_gpPreview.name = "Preview"
	_gpPreview.custom_minimum_size = GP_PREVIEW_SIZE
	_gpPreview.clip_contents = true
	_gpPreview.draw.connect(_gpDrawPreview)
	gpPanel.add_child(_gpPreview)


func _gpDrawPreview() -> void:
	if gpDraft == null or _gpPreview == null:
		return
	# White plate first: dark-theme panels turn black strokes invisible (2026-12-18, user
	# report — same fix as the wizard's batch contact sheet).
	# 先铺白底：暗色主题面板会让黑色线条不可见（2026-12-18 用户报告 —— 与向导批量联系表同修）。
	_gpPreview.draw_rect(Rect2(Vector2.ZERO, _gpPreview.size), Color.WHITE)
	var gpSpec: Dictionary = gpDraft.gpShape()
	var gpRect: Rect2 = Rect2(Vector2.ZERO, _gpPreview.size).grow(-14.0)
	var gpCat: String = _gpCurrentCategory()
	var gpFill: Color = GPSymbolPainter.gpCategoryColor(gpCat)
	GPSymbolPainter.gpDrawShape(_gpPreview, gpSpec, gpRect, gpFill,
		Color(0.12, 0.14, 0.18), 1.2)
	# Port dots: normalized 0..1 positions mapped straight into the preview rect; the stub
	# follows the outward dir so a wrong side is visible BEFORE the symbol lands in the pack.
	# 端口点：0..1 归一化位置直接映进预览矩形；短线沿向外方向，错边在落库前就看得见。
	for gpP in gpDraft.gpPorts():
		var gpPd: Dictionary = gpP as Dictionary
		var gpPos: Array = gpPd.get("pos", [0.5, 0.5]) as Array
		var gpDir: Array = gpPd.get("dir", [0.0, -1.0]) as Array
		var gpAt: Vector2 = gpRect.position + Vector2(float(gpPos[0]), float(gpPos[1])) * gpRect.size
		var gpV: Vector2 = Vector2(float(gpDir[0]), float(gpDir[1]))
		if gpV.length() > 0.001:
			_gpPreview.draw_line(gpAt, gpAt + gpV.normalized() * 16.0,
				Color(0.95, 0.62, 0.20), 2.0)
		_gpPreview.draw_circle(gpAt, 5.0, Color(0.30, 0.62, 0.95))


# Display name + category + read-only id preview. / 显示名 + 类别 + 只读 id 预览。
func _gpBuildIdentity(gpBody: VBoxContainer) -> void:
	var gpSource: Label = Label.new()
	gpSource.text = "%s: %s" % [I18n.gpTr("symbol_import.source"), gpSourcePath]
	gpSource.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	gpSource.clip_text = true
	gpBody.add_child(gpSource)
	_gpNameEdit = _gpNewLabeledEdit(gpBody, I18n.gpTr("symbol_import.name"), gpDraft.gpDisplayName())
	var gpCatRow: HBoxContainer = HBoxContainer.new()
	gpCatRow.add_theme_constant_override("separation", 6)
	var gpCatLabel: Label = Label.new()
	gpCatLabel.text = I18n.gpTr("symbol_import.category") + ":"
	gpCatLabel.custom_minimum_size = Vector2(110.0, 0.0)
	gpCatRow.add_child(gpCatLabel)
	_gpCatKeys = GPSymbolCategories.gpCategoryList()
	_gpCatBtn = OptionButton.new()
	for gpC in _gpCatKeys:
		_gpCatBtn.add_item(I18n.gpTr(gpC))
	var gpIdx: int = _gpCatKeys.find(gpDraft.gpCategory())
	_gpCatBtn.selected = gpIdx if gpIdx >= 0 else 0
	_gpCatBtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpCatRow.add_child(_gpCatBtn)
	gpBody.add_child(gpCatRow)
	_gpIdLabel = _gpNewLabelRow(gpBody, I18n.gpTr("symbol_import.id_preview"))
	_gpNameEdit.text_changed.connect(func(_gpT: String) -> void: _gpRefreshState())
	_gpCatBtn.item_selected.connect(func(_gpI: int) -> void:
		_gpRefreshState()
		_gpPreview.queue_redraw())


# Ports count + the honest zero-port guidance (D3). / 端口计数 + 0 端口的如实引导（D3）。
func _gpBuildPorts(gpBody: VBoxContainer) -> void:
	_gpPortsLabel = _gpNewLabelRow(gpBody, I18n.gpTr("symbol_import.ports"))


# Hint line (errors / name clash / done). / 提示行（错误 / 重名 / 完成）。
func _gpBuildHint(gpBody: VBoxContainer) -> void:
	_gpHint = Label.new()
	_gpHint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_gpHint.add_theme_color_override("font_color", Color(0.85, 0.45, 0.2))
	_gpHint.custom_minimum_size = Vector2(0.0, 40.0)
	gpBody.add_child(_gpHint)


# Action row: Cancel + OK. / 操作行：取消 + 确定。
func _gpBuildActions(gpRoot: VBoxContainer) -> void:
	var gpAct: HBoxContainer = HBoxContainer.new()
	gpAct.add_theme_constant_override("separation", 8)
	gpAct.alignment = BoxContainer.ALIGNMENT_END
	var gpCancel: Button = Button.new()
	gpCancel.text = I18n.gpTr("symbol_import.cancel")
	var gpOk: Button = Button.new()
	gpOk.text = I18n.gpTr("symbol_import.ok")
	gpOk.disabled = true
	gpAct.add_child(gpCancel)
	gpAct.add_child(gpOk)
	gpRoot.add_child(gpAct)
	_gpOk = gpOk
	gpCancel.pressed.connect(_gpOnCancel)
	gpOk.pressed.connect(_gpOnOk)


# Labeled static value row (id preview / ports count). / 带标签的静态值行（id 预览 / 端口计数）。
func _gpNewLabelRow(gpParent: VBoxContainer, gpLabel: String) -> Label:
	var gpRow: HBoxContainer = HBoxContainer.new()
	gpRow.add_theme_constant_override("separation", 6)
	var gpL: Label = Label.new()
	gpL.text = gpLabel + ":"
	gpL.custom_minimum_size = Vector2(110.0, 0.0)
	gpRow.add_child(gpL)
	var gpV: Label = Label.new()
	gpV.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpRow.add_child(gpV)
	gpParent.add_child(gpRow)
	return gpV


# Labeled editable row. / 带标签的可编辑行。
func _gpNewLabeledEdit(gpParent: VBoxContainer, gpLabel: String, gpInit: String) -> LineEdit:
	var gpRow: HBoxContainer = HBoxContainer.new()
	gpRow.add_theme_constant_override("separation", 6)
	var gpL: Label = Label.new()
	gpL.text = gpLabel + ":"
	gpL.custom_minimum_size = Vector2(110.0, 0.0)
	gpRow.add_child(gpL)
	var gpE: LineEdit = LineEdit.new()
	gpE.text = gpInit
	gpE.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpRow.add_child(gpE)
	gpParent.add_child(gpRow)
	return gpE


# Category currently selected. / 当前选中的类别。
func _gpCurrentCategory() -> String:
	if _gpCatBtn != null and _gpCatBtn.selected >= 0 and _gpCatBtn.selected < _gpCatKeys.size():
		return _gpCatKeys[_gpCatBtn.selected]
	return "general"


# Enable OK / show the id that WILL be allocated / show the port count.
# 启用确定 / 显示将要分配的 id / 显示端口计数。
# The id preview runs over library ∪ disk taken ids: the manager host may not have loaded the
# user packs into the library yet, so the on-disk ids must count too (a preview id that turns
# out taken at confirm would be a lie).
# id 预览扫「图元库 ∪ 磁盘」已占 id：管理器宿主可能尚未把用户包装进图元库，磁盘 id 也算数
#（预览出的 id 若在确认时已被占用，就是撒谎）。
func _gpRefreshState() -> void:
	if _gpClosing:
		return
	var gpCat: String = _gpCurrentCategory()
	var gpTaken: Array[String] = _gpTakenIds()
	_gpIdLabel.text = GPSymbolNaming.gpAllocate(GPSymbolNaming.GP_SOURCE_USER, gpCat, gpTaken)
	var gpNPorts: int = gpDraft.gpPorts().size()
	if gpNPorts == 0:
		_gpPortsLabel.text = I18n.gpTr("symbol_import.ports_zero")
	else:
		_gpPortsLabel.text = I18n.gpTr("symbol_import.ports_count") % gpNPorts
	var gpName: String = _gpNameEdit.text.strip_edges()
	if gpName == "":
		_gpOk.disabled = true
		_gpHint.text = I18n.gpTr("symbol_import.name_empty")
		return
	# Import never overwrites (unlike Make-Symbol): a name+category clash blocks OK and says
	# so — silently replacing an existing symbol would corrupt every archive referencing it.
	# 导入绝不覆盖（与「生成图元」不同）：名称+类别冲突即阻止确定并言明 —— 静默替换已有
	# 图元会损坏所有引用它的存档。
	if GPSymbolLibrary.gpFindByNameAndCategory(gpName, gpCat) != null:
		_gpOk.disabled = true
		_gpHint.text = I18n.gpTr("symbol_import.name_exists")
		return
	_gpOk.disabled = false
	_gpHint.text = ""


# Every id that counts as taken: the live library plus every persisted user pack on disk.
# 视为已占的全部 id：活动图元库加上磁盘上每个持久化用户包。
func _gpTakenIds() -> Array[String]:
	var gpOut: Array[String] = GPSymbolLibrary.gpTakenIds()
	for gpPack in GPSymbolPackStore.gpReadAll():
		for gpSym in gpPack.gpSymbols:
			if not gpOut.has(gpSym.gpId):
				gpOut.append(gpSym.gpId)
	return gpOut


func _gpOnCancel() -> void:
	if _gpClosing:
		return
	gpCancelled.emit()
	queue_free()


# Confirm: allocate the C-rule id, persist through io, register, emit, close politely.
# 确定：分配 C 规则 id，经 io 落盘，注册，发出信号，体面关窗。
func _gpOnOk() -> void:
	if _gpClosing:
		return
	var gpCat: String = _gpCurrentCategory()
	var gpName: String = _gpNameEdit.text.strip_edges()
	if gpName == "":
		return
	var gpTaken: Array[String] = _gpTakenIds()
	var gpId: String = GPSymbolNaming.gpAllocate(GPSymbolNaming.GP_SOURCE_USER, gpCat, gpTaken)
	if gpId == "":
		_gpHint.text = I18n.gpTr("symbol_import.category_full")
		return
	# Build the RAW def explicitly (never pass the draft through verbatim): the id is the
	# allocated one, the edited name/category win, and the schema key is emitted only as a
	# real dict so the pack loader never sees a JSON null.
	# 显式构建**裸** def（绝不原样透传草稿）：id 用分配值，改名/类别以对话框为准，
	# schema 仅以真字典写出，使包载入器永远见不到 JSON null。
	var gpSymOut: Dictionary = {
		"id": gpId,
		"display_name": gpName,
		"category": gpCat,
		"default_size": [gpDraft.gpDefaultSize(), gpDraft.gpDefaultSize()],
		"shape": gpDraft.gpShape(),
		"ports": gpDraft.gpPorts(),
		"attrs_schema": {},
	}
	var gpSchema: Dictionary = gpDraft.gpSchema()
	if not gpSchema.is_empty():
		gpSymOut["schema"] = gpSchema
	var gpRawDef: GPSymbolDef = GPSymbolDef.new()
	gpRawDef.gpFromDict(gpSymOut)
	# Canonicalize BEFORE anything touches disk or the library: the converted pack's nominal
	# square (default_size 12x12) must never become the placed size — the category envelope
	# does. The persisted file then carries the Make-Symbol form, so what a restart loads is
	# byte-identical to what this session registered (same discipline as _gpPersist there).
	# 在触碰磁盘或图元库**之前**先归一：转化包的标称方块（default_size 12x12）绝不能成为
	# 放置尺寸 —— 类别标称包络才是。落盘文件由此携带「生成图元」同款形态，重启载入的与
	# 本会话注册的逐字节一致（与其 _gpPersist 同一纪律）。
	var gpCanon: GPSymbolDef = GPSymbolLibrary.gpCanonicalize(gpRawDef)
	var gpFilePack: GPSymbolPack = GPSymbolPack.new()
	gpFilePack.gpPackId = "user_%s" % gpId
	gpFilePack.gpName = str(gpDraft.gpPackDict.get("name", gpName))
	gpFilePack.gpVersion = "1.0"
	gpFilePack.gpSymbols.append(gpCanon)
	var gpRes: GPIOResult = GPSymbolPackImport.gpPersist(gpFilePack.gpToDict(), gpId)
	if not gpRes.gpIsOk():
		_gpHint.text = gpRes.gpText(I18n.gpTr)
		return
	GPSymbolLibrary.gpRegisterDefs([gpCanon])
	gpImported.emit(gpId)
	# Delayed close: the user gets one honest beat ("Imported UC-VALVE-001") before the window
	# goes away — immediate teardown after confirm reads as "did anything happen?".
	# 延迟关窗：窗口消失前给用户一个如实的瞬间（「已导入 UC-VALVE-001」）—— 确认后立即拆除
	# 会让人读成「到底发生什么没有？」。
	_gpClosing = true
	_gpOk.disabled = true
	_gpHint.text = I18n.gpTr("symbol_import.done") % gpId
	await get_tree().create_timer(0.9).timeout
	queue_free()
