# ============================================================================
# 属性模板编辑对话框（次级窗口）—— 符号编辑器「属性模板」按钮弹出。
# 编辑图元的符号级属性模板（GPPropertySchema）：字段的增、删、改（键 / 显示名 / 类型 /
# 默认值 / 分组 / 单位 / 枚举选项 / 必填），确认后写回宿主持有的工作 schema。
# A secondary dialog opened from the symbol editor's "property fields" button.
# Edits a symbol's TYPE-LAYER property template (GPPropertySchema): add / delete / edit fields
# (key / label / kind / default / group / unit / enum options / required); on confirm the result
# is written back into the host-owned working schema.
#
# 设计要点 / Design notes:
# 1. 双层不变式（GPPropertySchema 头注）：实例只存「值」，模板改动自动同步全项目 —— 本对话框
#    只改「类型层」，绝不触碰任何实例取值。
#    Two-layer invariant: instances store VALUES only. This dialog edits the TYPE layer only.
# 2. 撤销语义：对话框内部在**副本**上编辑，点「确定」才整体写回宿主引用；「取消」零变更。
#    Cancel-safe: all edits happen on an internal COPY; the host schema is written back only on OK.
# 3. 保留键执法：GPPropertySchema.gpIsReservedKey（dn/tag/cell_*/gp_*/_* 等）与重复键在确认时
#    统一拒绝并指名键 —— 诚实失败纪律（D3 系列）。
#    Reserved and duplicate keys are refused at confirm, naming the offending key.
# 4. ADR-48 弹窗准则：创建即隐藏、GPWindowFit 居中弹出、内容根 FULL_RECT、
#    X 键铁律 —— close_requested 构建后立即接线。
#    ADR-48 window rules honoured; close_requested wired the instant the body exists.
# 5. gpAttachButton：宿主（make_symbol_dialog，预算表钉死只减不增）以**一行**接入按钮；
#    按钮计数随确认自动刷新。宿主经 load() 调用本脚本以维持惰性加载（同 coordinator 惯例）。
#    gpAttachButton lets the (line-frozen) host attach the button in ONE call; the host calls
#    this script via load() to keep lazy loading.
# Copyright © 2026 Jonson Wang
# ============================================================================

class_name GPSymbolSchemaDialog
extends Window

# Emitted after the host schema has been written back (host refreshes its button count).
# 宿主 schema 写回完成后发出（宿主据此刷新按钮计数）。
signal gpConfirmed

# Kind display keys, indexed by GPPropertyDef.GPKind order.
# 类型显示键，按 GPPropertyDef.GPKind 枚举顺序排列。
const GP_KIND_KEYS: Array[String] = [
	"schema_dialog.kind_string",
	"schema_dialog.kind_int",
	"schema_dialog.kind_float",
	"schema_dialog.kind_bool",
	"schema_dialog.kind_enum",
	"schema_dialog.kind_text",
	"schema_dialog.kind_multilang",
]

# The HOST-owned working schema; written back IN PLACE on OK only.
# 宿主持有的工作 schema；仅在点「确定」时就地写回。
var gpSchema: GPPropertySchema = null

# Internal editing copy — every keystroke lands here, never on gpSchema before OK.
# 内部编辑副本 —— 所有编辑落在这里，确认前绝不触碰 gpSchema。
var _gpWork: GPPropertySchema = null

# -- widgets / 控件 --
var _gpList: ItemList = null
var _gpKeyEdit: LineEdit = null
var _gpLabelEdit: LineEdit = null
var _gpDefaultEdit: LineEdit = null
var _gpGroupEdit: LineEdit = null
var _gpUnitEdit: LineEdit = null
var _gpOptionsEdit: LineEdit = null
var _gpKindBtn: OptionButton = null
var _gpRequired: CheckBox = null
var _gpHint: Label = null
var _gpSel: int = -1

# True once the user typed ANYTHING into the form since the last populate. The add flow
# needs this to tell "edit the selected field" apart from "type a brand-new field first,
# THEN press 添加" — the latter must convert, not discard (the first-add bug).
# 自上次填充后用户是否在表单里输入过任何内容。「添加」流程据此区分「编辑选中字段」与
# 「先输入新字段内容、再按添加」—— 后者必须**转换**而不是丢弃（即首添 bug）。
var _gpDirty: bool = false


# Validate a candidate key against the OTHER declared keys. Returns "" when acceptable,
# else the i18n key of the refusal (empty / reserved / duplicate) — static so tests can
# pin the rule without instantiating any UI.
# 校验候选技术键。可接受返回 ""，否则返回拒绝文案的 i18n 键（空 / 保留字 / 重复）——
# 静态方法，测试无需实例化任何 UI 即可钉住规则。
static func gpValidateKey(gpKey: String, gpOtherKeys: Array[String]) -> String:
	var gpK: String = gpKey.strip_edges()
	if gpK == "":
		return "schema_dialog.err_empty_key"
	if GPPropertySchema.gpIsReservedKey(gpK):
		return "schema_dialog.err_reserved"
	if gpOtherKeys.has(gpK):
		return "schema_dialog.err_duplicate"
	return ""


# All-in-one host integration: build the button, wire press -> open this dialog as a child
# Window of gpHost, wire confirm -> refresh the count in the button text.
# 宿主一体化接入：构建按钮；按下 → 以 gpHost 子窗口弹出本对话框；确认 → 刷新按钮计数。
static func gpAttachButton(gpHost: Window, gpSchema: GPPropertySchema) -> Button:
	var gpB: Button = Button.new()
	gpB.text = "%s (%d)" % [I18n.gpTr("make_symbol.attrs"), _gpCountOf(gpSchema)]
	gpB.pressed.connect(func() -> void:
		var gpDlg: GPSymbolSchemaDialog = GPSymbolSchemaDialog.gpOpen(gpHost, gpSchema)
		gpDlg.gpConfirmed.connect(func() -> void:
			gpB.text = "%s (%d)" % [I18n.gpTr("make_symbol.attrs"), _gpCountOf(gpSchema)]))
	return gpB


static func _gpCountOf(gpSchema: GPPropertySchema) -> int:
	return gpSchema.gpFields.size() if gpSchema != null else 0


# Open (static convenience): embed into gpOwner, build, show fitted. ADR-48 honoured.
# 打开（静态便捷方法）：嵌入 gpOwner，构建后按内容适配显示。遵守 ADR-48。
static func gpOpen(gpOwner: Window, gpSchema: GPPropertySchema) -> GPSymbolSchemaDialog:
	var gpDlg: GPSymbolSchemaDialog = GPSymbolSchemaDialog.new()
	gpDlg.gpSchema = gpSchema
	gpDlg._gpWork = GPPropertySchema.new()
	if gpSchema != null:
		gpDlg._gpWork.gpFromDict(gpSchema.gpToDict())
	gpOwner.add_child(gpDlg)
	gpDlg._gpBuild()
	GPWindowFit.gpPopupContentFitted(gpDlg, gpOwner, Vector2i(430, 420), Vector2i(660, 760))
	return gpDlg


func _ready() -> void:
	title = I18n.gpTr("schema_dialog.title")
	exclusive = true


# Build the dialog body: field list + edit form + hint + actions. Content root is FULL_RECT;
# close_requested is wired the instant the body exists (X = cancel).
# 构建对话框主体：字段列表 + 编辑表单 + 提示 + 操作行。内容根 FULL_RECT；
# 主体一就位即接线 close_requested（X 即取消）。
func _gpBuild() -> void:
	var gpRoot: VBoxContainer = VBoxContainer.new()
	gpRoot.name = "Root"
	gpRoot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(gpRoot)
	# Top area: field list (left) + form grid (right). / 顶部：字段列表（左）+ 编辑表单（右）。
	var gpTop: HBoxContainer = HBoxContainer.new()
	gpTop.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpTop.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gpTop.add_theme_constant_override("separation", 10)
	gpRoot.add_child(gpTop)
	_gpList = ItemList.new()
	_gpList.custom_minimum_size = Vector2(190.0, 300.0)
	_gpList.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_gpList.select_mode = ItemList.SELECT_SINGLE
	gpTop.add_child(_gpList)
	gpTop.add_child(_gpNewForm())
	_gpHint = Label.new()
	_gpHint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_gpHint.custom_minimum_size = Vector2(0.0, 30.0)
	_gpHint.add_theme_color_override("font_color", Color(0.85, 0.45, 0.2))
	gpRoot.add_child(_gpHint)
	_gpBuildActions(gpRoot)
	# X-key iron law: wire close_requested the moment the body exists — X = cancel.
	# X 键铁律：主体一就位即接线 close_requested —— X 即取消。
	close_requested.connect(_gpOnCancel)
	_gpReloadList()


# The edit form: two-column grid of label + editor for each field attribute.
# 编辑表单：每个字段属性一行「标签 + 编辑器」的两列网格。
func _gpNewForm() -> GridContainer:
	var gpGrid: GridContainer = GridContainer.new()
	gpGrid.columns = 2
	gpGrid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpGrid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gpGrid.add_theme_constant_override("h_separation", 8)
	gpGrid.add_theme_constant_override("v_separation", 6)
	_gpKeyEdit = _gpAddRow(gpGrid, I18n.gpTr("schema_dialog.key"))
	_gpLabelEdit = _gpAddRow(gpGrid, I18n.gpTr("schema_dialog.label"))
	_gpKindBtn = OptionButton.new()
	for gpK in GP_KIND_KEYS:
		_gpKindBtn.add_item(I18n.gpTr(gpK))
	_gpGridAdd(gpGrid, I18n.gpTr("schema_dialog.kind"), _gpKindBtn)
	_gpDefaultEdit = _gpAddRow(gpGrid, I18n.gpTr("schema_dialog.default"))
	_gpGroupEdit = _gpAddRow(gpGrid, I18n.gpTr("schema_dialog.group"))
	_gpUnitEdit = _gpAddRow(gpGrid, I18n.gpTr("schema_dialog.unit"))
	_gpOptionsEdit = _gpAddRow(gpGrid, I18n.gpTr("schema_dialog.options"))
	_gpRequired = CheckBox.new()
	_gpRequired.text = I18n.gpTr("schema_dialog.required")
	_gpGridAdd(gpGrid, "", _gpRequired)
	# Dirty tracking: any user edit arms the form, populate disarms it (see _gpOnAdd).
	# 脏标记：任何用户输入即置位，填充即复位（见 _gpOnAdd）。
	for gpE: LineEdit in [_gpKeyEdit, _gpLabelEdit, _gpDefaultEdit, _gpGroupEdit,
			_gpUnitEdit, _gpOptionsEdit]:
		gpE.text_changed.connect(func(_gpT: String) -> void: _gpDirty = true)
	_gpKindBtn.item_selected.connect(func(_gpI: int) -> void: _gpDirty = true)
	_gpRequired.toggled.connect(func(_gpOn: bool) -> void: _gpDirty = true)
	return gpGrid


func _gpAddRow(gpGrid: GridContainer, gpLabel: String) -> LineEdit:
	var gpE: LineEdit = LineEdit.new()
	gpE.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gpGridAdd(gpGrid, gpLabel, gpE)
	return gpE


func _gpGridAdd(gpGrid: GridContainer, gpLabel: String, gpW: Control) -> void:
	if gpLabel != "":
		var gpL: Label = Label.new()
		gpL.text = gpLabel
		gpGrid.add_child(gpL)
	else:
		gpGrid.add_child(Control.new())
	gpGrid.add_child(gpW)


# Action row: add / delete on the left, OK / cancel on the right; added to the ROOT so it
# never scrolls out of reach.
# 操作行：左「添加 / 删除」，右「确定 / 取消」；加在**根**上，永不滚出可见区。
func _gpBuildActions(gpRoot: VBoxContainer) -> void:
	var gpAct: HBoxContainer = HBoxContainer.new()
	gpAct.add_theme_constant_override("separation", 8)
	var gpAdd: Button = Button.new()
	gpAdd.text = I18n.gpTr("schema_dialog.add")
	var gpDel: Button = Button.new()
	gpDel.text = I18n.gpTr("schema_dialog.delete")
	gpDel.disabled = true
	var gpSpacer: Control = Control.new()
	gpSpacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var gpCancel: Button = Button.new()
	gpCancel.text = I18n.gpTr("schema_dialog.cancel")
	var gpOk: Button = Button.new()
	gpOk.text = I18n.gpTr("schema_dialog.ok")
	gpAct.add_child(gpAdd)
	gpAct.add_child(gpDel)
	gpAct.add_child(gpSpacer)
	gpAct.add_child(gpCancel)
	gpAct.add_child(gpOk)
	gpRoot.add_child(gpAct)
	gpAdd.pressed.connect(_gpOnAdd)
	gpDel.pressed.connect(_gpOnDelete)
	gpCancel.pressed.connect(_gpOnCancel)
	gpOk.pressed.connect(_gpOnOk)
	gpDel.set_meta("btn", true)
	_gpList.item_selected.connect(_gpOnSelect)
	# Keep the delete button in a member-ish reach via meta: simplest honest way to enable /
	# disable it with the selection without another member var.
	# 用 meta 让删除按钮随选择可用 / 禁用，避免再添一个成员变量。
	_gpList.set_meta("delete_btn", gpDel)


# Reload the field list from the working schema, preserving the selection when possible.
# 由工作 schema 重载字段列表，尽量保持原选择。
func _gpReloadList() -> void:
	var gpKeep: int = _gpSel
	_gpList.clear()
	for gpI in range(_gpWork.gpFields.size()):
		var gpF: GPPropertyDef = _gpWork.gpFields[gpI]
		var gpLabel: String = gpF.gpLabel if gpF.gpLabel != "" else gpF.gpKey
		_gpList.add_item("%s · %s" % [gpF.gpKey, gpLabel])
	if gpKeep >= 0 and gpKeep < _gpWork.gpFields.size():
		_gpList.select(gpKeep)
	elif _gpWork.gpFields.size() > 0:
		_gpList.select(0)
	var gpSelArr: PackedInt32Array = _gpList.get_selected_items()
	_gpSel = -1 if gpSelArr.is_empty() else int(gpSelArr[0])
	var gpDel: Button = _gpList.get_meta("delete_btn") as Button
	gpDel.disabled = _gpSel < 0
	_gpPopulateForm()


# Push the selected field's values into the form (empty form when nothing is selected).
# Populating DISARMS the dirty flag: whatever is in the form now mirrors the model.
# 把选中字段的值填进表单（无选中时清空表单）。填充**复位**脏标记：
# 此刻表单内容与模型一致。
func _gpPopulateForm() -> void:
	_gpDirty = false
	if _gpSel < 0 or _gpSel >= _gpWork.gpFields.size():
		_gpKeyEdit.text = ""
		_gpLabelEdit.text = ""
		_gpDefaultEdit.text = ""
		_gpGroupEdit.text = ""
		_gpUnitEdit.text = ""
		_gpOptionsEdit.text = ""
		_gpKindBtn.select(0)
		_gpRequired.button_pressed = false
		return
	var gpF: GPPropertyDef = _gpWork.gpFields[_gpSel]
	_gpKeyEdit.text = gpF.gpKey
	_gpLabelEdit.text = gpF.gpLabel
	_gpDefaultEdit.text = str(gpF.gpDefault)
	_gpGroupEdit.text = gpF.gpGroup
	_gpUnitEdit.text = gpF.gpUnit
	_gpOptionsEdit.text = ", ".join(PackedStringArray(gpF.gpOptions))
	_gpKindBtn.select(clampi(gpF.gpKind, 0, GP_KIND_KEYS.size() - 1))
	_gpRequired.button_pressed = gpF.gpRequired


# Apply the form onto the selected working field (called before switching / mutating / OK).
# 把表单内容写回选中的工作字段（切换选择 / 增删 / 确定之前调用）。
func _gpApplyForm() -> void:
	if _gpSel < 0 or _gpSel >= _gpWork.gpFields.size():
		return
	var gpF: GPPropertyDef = _gpWork.gpFields[_gpSel]
	gpF.gpKey = _gpKeyEdit.text.strip_edges().to_lower().replace(" ", "_")
	gpF.gpLabel = _gpLabelEdit.text.strip_edges()
	gpF.gpDefault = _gpDefaultEdit.text
	gpF.gpGroup = _gpGroupEdit.text.strip_edges()
	gpF.gpUnit = _gpUnitEdit.text.strip_edges()
	gpF.gpKind = _gpKindBtn.selected
	gpF.gpRequired = _gpRequired.button_pressed
	var gpOpts: Array[String] = []
	for gpRaw in _gpOptionsEdit.text.split(","):
		var gpO: String = gpRaw.strip_edges()
		if gpO != "":
			gpOpts.append(gpO)
	gpF.gpOptions = gpOpts


func _gpOnSelect(gpIdx: int) -> void:
	_gpApplyForm()
	_gpSel = gpIdx
	_gpPopulateForm()


# Whether a working field is an UNTOUCHED auto key (field_N with EVERY attribute — kind
# included — at its default). Static + pure so tests can pin the rule without any UI.
# 工作字段是否为「原封未动」的自动键（field_N 且**所有**属性 —— 含类型 —— 全为默认）。
# 静态纯函数，测试无需任何 UI 即可钉住规则。
static func gpIsPristineAuto(gpF: GPPropertyDef) -> bool:
	if not gpF.gpKey.begins_with("field_") or not gpF.gpKey.substr(6).is_valid_int():
		return false
	return gpF.gpLabel == "" and str(gpF.gpDefault) == "" and gpF.gpGroup == "" \
			and gpF.gpUnit == "" and gpF.gpOptions.is_empty() and not gpF.gpRequired \
			and gpF.gpKind == GPPropertyDef.GPKind.GP_STRING


func _gpOnAdd() -> void:
	# A DIRTY form over a PRISTINE auto field (or over no selection at all) means the user
	# typed the NEW field's content BEFORE pressing 添加 — CONVERT it instead of discarding.
	# This is the first-add bug fix: previously the typed values were wiped by the populate
	# below and only a bare field_N survived; the second attempt worked because the values
	# then landed on an already-selected field via _gpApplyForm.
	# 「已编辑的表单」覆盖在「原封未动的自动字段」（或无选中）上，意味着用户在按「添加」
	# **之前**就已输入新字段内容 —— 转换它而不是丢弃。这正是首添 bug 的修复：
	# 此前输入被下方填充清空、只剩裸 field_N；第二次「成功」只是因为内容经 _gpApplyForm
	# 落在了已选中的字段上。
	var gpConv: bool = _gpSel >= 0 and _gpSel < _gpWork.gpFields.size() \
			and gpIsPristineAuto(_gpWork.gpFields[_gpSel])
	if _gpDirty and (gpConv or _gpSel < 0):
		if _gpSel < 0:
			_gpAppendAutoField()
			_gpSel = _gpWork.gpFields.size() - 1
		_gpApplyForm()
		_gpDirty = false
		_gpReloadList()
		return
	# Default path: commit pending edits onto the selected field, then append a fresh
	# default field and jump to it.
	# 默认路径：把未提交的编辑写回选中字段，再追加一个新默认字段并跳过去。
	_gpApplyForm()
	_gpAppendAutoField()
	_gpReloadList()
	# Jump to the NEW field directly (populate, not apply): _gpOnSelect would first apply the
	# still-shown PREVIOUS field's form values onto the fresh field and clobber it.
	# 直接跳到新字段（填充而非回写）：_gpOnSelect 会先把表单里残留的**上一个**字段值
	# 回写到新字段上，把它覆盖掉。
	_gpSel = _gpWork.gpFields.size() - 1
	_gpList.select(_gpSel)
	_gpPopulateForm()


# Append one fresh auto-keyed field: field_1, field_2, ... first free.
# 追加一个新自动键字段：field_1、field_2、… 取首个空闲键。
func _gpAppendAutoField() -> void:
	var gpN: int = _gpWork.gpFields.size() + 1
	while _gpWork.gpFieldByKey("field_%d" % gpN) != null:
		gpN += 1
	var gpF: GPPropertyDef = GPPropertyDef.new()
	gpF.gpKey = "field_%d" % gpN
	_gpWork.gpFields.append(gpF)


func _gpOnDelete() -> void:
	if _gpSel < 0 or _gpSel >= _gpWork.gpFields.size():
		return
	_gpWork.gpFields.remove_at(_gpSel)
	_gpSel = -1
	_gpReloadList()


func _gpOnCancel() -> void:
	queue_free()


# Confirm: apply the form, validate EVERY key (empty / reserved / duplicate), then write the
# working copy back into the host schema IN PLACE and close. Refusal names the offending key.
# 确定：写回表单 → 全键校验（空 / 保留字 / 重复）→ 工作副本**就地**写回宿主 schema 并关闭。
# 拒绝时点名违规键（诚实失败纪律）。
func _gpOnOk() -> void:
	_gpApplyForm()
	var gpSeen: Array[String] = []
	for gpF in _gpWork.gpFields:
		var gpErr: String = gpValidateKey(gpF.gpKey, gpSeen)
		if gpErr != "":
			_gpHint.text = "%s: %s" % [I18n.gpTr(gpErr), gpF.gpKey]
			return
		gpSeen.append(gpF.gpKey)
	if gpSchema != null:
		gpSchema.gpFromDict(_gpWork.gpToDict())
	gpConfirmed.emit()
	queue_free()
