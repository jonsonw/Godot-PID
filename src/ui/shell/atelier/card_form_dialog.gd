class_name GPAtelierCardFormDialog
extends Window
# Copyright © 2026 Jonson Wang
# ONE knowledge card as a FORM DIALOG (ADR-55 batch 2B): "simple drag + dialog input" instead
# of raw JSON. Fields map 1:1 onto schema v1; the dict rides the SAME core authority
# (GPKnowledgePack) — no second schema copy, errors surface VERBATIM. AI SEAM: gpBuildCardDict
# is PURE — a future bridge drafts via it (no fake button today). ADR-48: created HIDDEN,
# X wired IMMEDIATELY, non-exclusive.
# 一张知识卡的**表单对话框**（ADR-55 批次 2B）：「简单拖拽 + 对话框输入」而非裸 JSON。字段与
# schema v1 一一对应；字典走**同一** core 权威（GPKnowledgePack）—— 不冻结第二份 schema，
# 错误**原样**透传。AI 缝口：gpBuildCardDict 纯函数 —— 未来桥接经它起草（今天不放假按钮）。
# ADR-48：创建即隐藏、X **立即**接线、非独占。
#
# S2 pin: dialog-face widget — no shell-contract member, no canvas imports.
# S2 钉：弹窗面控件 —— 无外壳契约成员，零画布引入。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# Emitted when OK passes validation. / 确定并通过校验时发射。
signal gpCardCommitted(gpCard: Dictionary)

const GP_MIN: Vector2i = Vector2i(560, 640)

var gpIdEdit: LineEdit = null
var gpTierBtn: OptionButton = null
var gpDifficulty: SpinBox = null
var gpCategoryEdit: LineEdit = null
var gpDisplayNameEdit: LineEdit = null
var gpDisplayNameReEdit: LineEdit = null
var gpTitleZh: LineEdit = null
var gpTitleEn: LineEdit = null
var gpSummaryZh: LineEdit = null
var gpSummaryEn: LineEdit = null
var gpPrincipleZh: TextEdit = null
var gpPrincipleEn: TextEdit = null
var gpSafetyZh: TextEdit = null
var gpSafetyEn: TextEdit = null
var gpMistakesZh: TextEdit = null
var gpMistakesEn: TextEdit = null
var gpAuthorEdit: LineEdit = null
var gpLicenseEdit: LineEdit = null
var gpRevEdit: LineEdit = null
var gpParamsBox: VBoxContainer = null
var gpOkBtn: Button = null
var _gpErrLabel: Label = null
# Ids already used by OTHER cards in the pack (duplicate guard at the dialog level; the pack
# validator remains the final authority).
# 包内**其他**卡已占用的 id（对话框级查重；包校验器仍是最终权威）。
var _gpTakenIds: Array[String] = []


# Build the form (pure construction; show via gpOpenNew / gpOpenEdit). 纯构建；经 gpOpenNew/gpOpenEdit 显示。
func _init() -> void:
	title = I18n.gpTr("atelier.form_title_new")
	visible = false
	close_requested.connect(queue_free)
	min_size = GP_MIN
	var gpScroll: ScrollContainer = ScrollContainer.new()
	gpScroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(gpScroll)
	var gpV: VBoxContainer = VBoxContainer.new()
	gpV.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpV.add_theme_constant_override("separation", 6)
	gpScroll.add_child(gpV)
	gpIdEdit = _gpLine(I18n.gpTr("atelier.form_id"), gpV)
	gpTierBtn = OptionButton.new()
	gpTierBtn.add_item(I18n.gpTr("codex.tier_community"))
	gpTierBtn.add_item(I18n.gpTr("codex.tier_verified"))
	_gpConnect(gpTierBtn)
	_gpLabeled(I18n.gpTr("atelier.form_tier"), gpTierBtn, gpV)
	gpDifficulty = SpinBox.new()
	gpDifficulty.min_value = GPKnowledgePack.GP_DIFFICULTY_MIN
	gpDifficulty.max_value = GPKnowledgePack.GP_DIFFICULTY_MAX
	gpDifficulty.value = 2
	_gpConnect(gpDifficulty)
	_gpLabeled(I18n.gpTr("atelier.form_difficulty"), gpDifficulty, gpV)
	# Match rules: category from the builtin palette keys (editable — packs may target future
	# categories), plus the optional exact/regex display-name legs.
	# 匹配规则：类别用内置调色板键起手（可编辑 —— 卡包可面向未来类别），外加可选的精确 /
	# 正则显示名两腿。
	_gpMatchBox(gpV)
	gpTitleZh = _gpBiRow(I18n.gpTr("atelier.form_title"), gpV)[0] as LineEdit
	gpTitleEn = _gpBiRow(I18n.gpTr("atelier.form_title") + " EN", gpV)[0] as LineEdit
	gpSummaryZh = _gpBiRow(I18n.gpTr("atelier.form_summary"), gpV)[0] as LineEdit
	gpSummaryEn = _gpBiRow(I18n.gpTr("atelier.form_summary") + " EN", gpV)[0] as LineEdit
	var gpP: Array = _gpBiArea(I18n.gpTr("atelier.form_principle"), gpV)
	gpPrincipleZh = gpP[0] as TextEdit
	gpPrincipleEn = gpP[1] as TextEdit
	_gpParamsSection(gpV)
	var gpS: Array = _gpBiArea(I18n.gpTr("atelier.form_safety"), gpV)
	gpSafetyZh = gpS[0] as TextEdit
	gpSafetyEn = gpS[1] as TextEdit
	var gpM: Array = _gpBiArea(I18n.gpTr("atelier.form_mistakes"), gpV)
	gpMistakesZh = gpM[0] as TextEdit
	gpMistakesEn = gpM[1] as TextEdit
	gpAuthorEdit = _gpLine(I18n.gpTr("atelier.forge_author"), gpV)
	gpLicenseEdit = _gpLine(I18n.gpTr("atelier.forge_license"), gpV)
	gpRevEdit = _gpLine("rev", gpV)
	gpRevEdit.text = "1"
	_gpErrLabel = Label.new()
	_gpErrLabel.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_gpErrLabel.modulate = Color(0.9, 0.55, 0.45)
	gpV.add_child(_gpErrLabel)
	var gpBtns: HBoxContainer = HBoxContainer.new()
	gpBtns.alignment = BoxContainer.ALIGNMENT_END
	gpV.add_child(gpBtns)
	var gpCancel: Button = Button.new()
	gpCancel.text = I18n.gpTr("atelier.form_cancel")
	gpCancel.pressed.connect(queue_free)
	gpBtns.add_child(gpCancel)
	gpOkBtn = Button.new()
	gpOkBtn.text = I18n.gpTr("atelier.form_ok")
	gpOkBtn.disabled = true
	gpOkBtn.pressed.connect(_gpOnOk)
	gpBtns.add_child(gpOkBtn)


func _gpConnect(gpCtl: Control) -> void:
	if gpCtl is LineEdit:
		(gpCtl as LineEdit).text_changed.connect(_gpOnChanged)
	elif gpCtl is TextEdit:
		(gpCtl as TextEdit).text_changed.connect(_gpOnChanged)
	elif gpCtl is SpinBox:
		(gpCtl as SpinBox).value_changed.connect(_gpOnChanged)
	elif gpCtl is OptionButton:
		(gpCtl as OptionButton).item_selected.connect(_gpOnChanged)


func _gpLabeled(gpText: String, gpCtl: Control, gpV: VBoxContainer) -> void:
	var gpL: Label = Label.new()
	gpL.text = gpText
	gpV.add_child(gpL)
	gpV.add_child(gpCtl)


func _gpLine(gpLabel: String, gpV: VBoxContainer) -> LineEdit:
	var gpE: LineEdit = LineEdit.new()
	_gpLabeled(gpLabel, gpE, gpV)
	_gpConnect(gpE)
	return gpE


# One-line bilingual pair -> [zh_edit, en_edit]. / 一行式双语对 -> [zh 输入, en 输入]。
func _gpBiRow(gpLabel: String, gpV: VBoxContainer) -> Array:
	var gpZh: LineEdit = _gpLine(gpLabel + "（中）", gpV)
	var gpEn: LineEdit = _gpLine(gpLabel + "（英）· " + I18n.gpTr("atelier.form_en_hint"), gpV)
	return [gpZh, gpEn]


# A multi-line bilingual pair -> [zh_area, en_area]. / 多行式双语对 -> [中文框, 英文框]。
func _gpBiArea(gpLabel: String, gpV: VBoxContainer) -> Array:
	var gpZh: TextEdit = TextEdit.new()
	gpZh.custom_minimum_size = Vector2(0.0, 56.0)
	_gpLabeled(gpLabel + "（中）", gpZh, gpV)
	_gpConnect(gpZh)
	var gpEn: TextEdit = TextEdit.new()
	gpEn.custom_minimum_size = Vector2(0.0, 56.0)
	_gpLabeled(gpLabel + "（英）· " + I18n.gpTr("atelier.form_en_hint"), gpEn, gpV)
	_gpConnect(gpEn)
	return [gpZh, gpEn]


func _gpMatchBox(gpV: VBoxContainer) -> VBoxContainer:
	var gpBox: VBoxContainer = VBoxContainer.new()
	gpBox.add_theme_constant_override("separation", 4)
	gpV.add_child(gpBox)
	var gpHead: Label = Label.new()
	gpHead.text = I18n.gpTr("atelier.form_match")
	gpBox.add_child(gpHead)
	var gpCatRow: HBoxContainer = HBoxContainer.new()
	gpBox.add_child(gpCatRow)
	var gpCatL: Label = Label.new()
	gpCatL.text = I18n.gpTr("atelier.form_category")
	gpCatRow.add_child(gpCatL)
	gpCategoryEdit = LineEdit.new()
	gpCategoryEdit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpCatRow.add_child(gpCategoryEdit)
	var gpSuggest: OptionButton = OptionButton.new()
	for gpK in ["general", "valve", "pump", "tank", "instrument"]:
		gpSuggest.add_item(I18n.gpTr("codex.cat_%s" % gpK))
	gpSuggest.item_selected.connect(func(gpI: int) -> void:
		gpCategoryEdit.text = ["general", "valve", "pump", "tank", "instrument"][gpI]
		_gpOnChanged(0))
	gpCatRow.add_child(gpSuggest)
	gpDisplayNameEdit = LineEdit.new()
	var gpDnL: Label = Label.new()
	gpDnL.text = I18n.gpTr("atelier.form_display_name")
	gpBox.add_child(gpDnL)
	gpBox.add_child(gpDisplayNameEdit)
	_gpConnect(gpDisplayNameEdit)
	gpDisplayNameReEdit = LineEdit.new()
	var gpReL: Label = Label.new()
	gpReL.text = I18n.gpTr("atelier.form_display_name_re")
	gpBox.add_child(gpReL)
	gpBox.add_child(gpDisplayNameReEdit)
	_gpConnect(gpDisplayNameReEdit)
	_gpConnect(gpCategoryEdit)
	return gpBox


func _gpParamsSection(gpV: VBoxContainer) -> void:
	var gpL: Label = Label.new()
	gpL.text = I18n.gpTr("atelier.form_params")
	gpV.add_child(gpL)
	gpParamsBox = VBoxContainer.new()
	gpParamsBox.add_theme_constant_override("separation", 4)
	gpV.add_child(gpParamsBox)
	var gpAdd: Button = Button.new()
	gpAdd.text = I18n.gpTr("atelier.form_add_param")
	gpAdd.focus_mode = Control.FOCUS_NONE
	gpAdd.pressed.connect(_gpAddParamRow.bind({}, true))
	gpV.add_child(gpAdd)


func _gpAddParamRow(gpSeed: Dictionary, gpRevalidate: bool) -> void:
	var gpRow: HBoxContainer = HBoxContainer.new()
	gpRow.add_theme_constant_override("separation", 4)
	gpParamsBox.add_child(gpRow)
	gpRow.add_child(_gpParamDragHandle(gpRow))
	var gpName: LineEdit = LineEdit.new()
	gpName.placeholder_text = I18n.gpTr("atelier.form_param_name")
	gpName.text = GPKnowledgePack.gpText(gpSeed.get("name", {}) as Dictionary, "zh")
	gpName.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpRow.add_child(gpName)
	_gpConnect(gpName)
	var gpVal: LineEdit = LineEdit.new()
	gpVal.placeholder_text = I18n.gpTr("atelier.form_param_value")
	gpVal.text = str(gpSeed.get("value", ""))
	gpVal.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpRow.add_child(gpVal)
	_gpConnect(gpVal)
	var gpUnit: LineEdit = LineEdit.new()
	gpUnit.placeholder_text = I18n.gpTr("atelier.form_param_unit")
	gpUnit.text = str(gpSeed.get("unit", ""))
	gpUnit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpRow.add_child(gpUnit)
	_gpConnect(gpUnit)
	var gpDel: Button = Button.new()
	gpDel.text = "×"
	gpDel.focus_mode = Control.FOCUS_NONE
	gpDel.pressed.connect(gpRow.queue_free)
	gpRow.add_child(gpDel)
	if gpRevalidate:
		_gpOnChanged(0)


# One param row's drag handle: LineEdits swallow mouse events, so reordering rides a dedicated
# handle; drop = move_child (params read rows in child order -> typical_params order).
# 参数行拖柄：LineEdit 吞鼠标事件，重排走专用拖柄；落下 = move_child（按子节点顺序读取 -> 即 typical_params 顺序）。
func _gpParamDragHandle(gpRow: HBoxContainer) -> Control:
	var gpHandle: Label = Label.new()
	gpHandle.text = "≡"
	gpHandle.tooltip_text = I18n.gpTr("atelier.form_drag_hint")
	gpHandle.mouse_filter = Control.MOUSE_FILTER_STOP
	gpHandle.set_drag_forwarding(
			Callable(self, "_gpParamDragData").bind(gpRow),
			Callable(self, "_gpParamCanDrop"),
			Callable(self, "_gpParamDrop").bind(gpRow))
	# set_drag_preview is a CONTROL method — the Window forwarder rides the handle.
	# set_drag_preview 是 **Control** 方法 —— Window 转发器借拖柄设预览。
	gpRow.set_meta("gp_handle", gpHandle)
	return gpHandle


# Forwarder signatures: Godot appends the bound row AFTER (position[, data]) — position first.
# 转发器签名：Godot 把绑定行**追加**在 (position[, data]) 后 —— position 打头。
func _gpParamDragData(_gpPos: Vector2, gpRow: HBoxContainer) -> Variant:
	var gpPrev: Label = Label.new()
	gpPrev.text = I18n.gpTr("atelier.form_param_name")
	gpPrev.modulate = Color(1.0, 1.0, 1.0, 0.85)
	var gpHandle: Control = gpRow.get_meta("gp_handle", null) as Control
	# Preview needs an ACTIVE drag session (headless calls have none). / 预览需**活动**拖拽会话（headless 没有）。
	if gpHandle != null and get_viewport() != null and get_viewport().gui_is_dragging():
		gpHandle.set_drag_preview(gpPrev)
	return {"gp_param_row": gpRow}


func _gpParamCanDrop(_gpPos: Vector2, gpData: Variant) -> bool:
	return gpData is Dictionary and (gpData as Dictionary).has("gp_param_row")


func _gpParamDrop(_gpPos: Vector2, gpData: Variant, gpTarget: HBoxContainer) -> void:
	var gpSrc: Variant = (gpData as Dictionary).get("gp_param_row", null)
	if not (gpSrc is HBoxContainer) or gpSrc == gpTarget or gpTarget.get_parent() != gpParamsBox:
		return
	if (gpSrc as Node).get_parent() != gpParamsBox:
		return
	# Drop ON a row = insert before it (same semantics as the forge card list).
	# 落在某行上 = 插到其前（与卡牌制作列表同一语义）。
	gpParamsBox.move_child(gpSrc as Node, gpTarget.get_index())
	_gpOnChanged(0)


# New-card mode with pack defaults. / 新卡模式，携带包默认值。
func gpOpenNew(gpAuthor: String, gpLicense: String) -> void:
	title = I18n.gpTr("atelier.form_title_new")
	gpAuthorEdit.text = gpAuthor
	gpLicenseEdit.text = gpLicense
	_gpAddParamRow({}, false)
	_gpOnChanged(0)
	popup_centered()


# Edit mode: fields seeded from the existing dict; the id stays (a changed id breaks
# see_also links — the pack validator is the backstop).
# 编辑模式：字段由既有字典播种；id 不变（改 id 断 see_also 链 —— 包校验器兜底）。
func gpOpenEdit(gpCard: Dictionary) -> void:
	title = I18n.gpTr("atelier.form_title_edit")
	gpIdEdit.text = str(gpCard.get("id", ""))
	gpTierBtn.select(1 if str(gpCard.get("tier", "")) == GPKnowledgePack.GP_TIER_VERIFIED else 0)
	var gpD: Variant = gpCard.get("difficulty", null)
	gpDifficulty.value = float(gpD) if gpD is float or gpD is int else (
			3.0 if gpTierBtn.selected == 1 else 2.0)
	var gpMatch: Array = gpCard.get("match", []) as Array
	var gpRule: Dictionary = (gpMatch[0] if not gpMatch.is_empty() else {}) as Dictionary
	gpCategoryEdit.text = str(gpRule.get("category", ""))
	gpDisplayNameEdit.text = str(gpRule.get("display_name", ""))
	gpDisplayNameReEdit.text = str(gpRule.get("display_name_re", ""))
	gpTitleZh.text = GPKnowledgePack.gpText(gpCard.get("title", {}) as Dictionary, "zh")
	gpTitleEn.text = str((gpCard.get("title", {}) as Dictionary).get("en", ""))
	gpSummaryZh.text = GPKnowledgePack.gpText(gpCard.get("summary", {}) as Dictionary, "zh")
	gpSummaryEn.text = str((gpCard.get("summary", {}) as Dictionary).get("en", ""))
	gpPrincipleZh.text = GPKnowledgePack.gpText(gpCard.get("principle", {}) as Dictionary, "zh")
	gpPrincipleEn.text = str((gpCard.get("principle", {}) as Dictionary).get("en", ""))
	_gpSeedParams(gpCard.get("typical_params", []) as Array)
	_gpSeedList(gpSafetyZh, gpSafetyEn, gpCard.get("safety_points", []) as Array)
	_gpSeedList(gpMistakesZh, gpMistakesEn, gpCard.get("mistakes", []) as Array)
	gpAuthorEdit.text = str(gpCard.get("author", ""))
	gpLicenseEdit.text = str(gpCard.get("license", ""))
	gpRevEdit.text = str(gpCard.get("rev", ""))
	_gpOnChanged(0)
	popup_centered()


func _gpSeedParams(gpParams: Array) -> void:
	if gpParams.is_empty():
		_gpAddParamRow({}, false)
		return
	for gpP in gpParams:
		_gpAddParamRow(gpP as Dictionary, false)


func _gpSeedList(gpZh: TextEdit, gpEn: TextEdit, gpArr: Array) -> void:
	var gpZ: PackedStringArray = PackedStringArray()
	var gpE: PackedStringArray = PackedStringArray()
	for gpItem in gpArr:
		gpZ.append(GPKnowledgePack.gpText(gpItem as Dictionary, "zh"))
		gpE.append(str((gpItem as Dictionary).get("en", "")))
	gpZh.text = "\n".join(gpZ)
	gpEn.text = "\n".join(gpE)


# Which card ids are taken by OTHER cards (dup guard UX). / 哪些 id 已被其他卡占用（查重 UX）。
func gpSetTakenIds(gpIds: Array[String]) -> void:
	_gpTakenIds = gpIds
	_gpOnChanged(0)


func _gpOnChanged(_gpArg: Variant = 0) -> void:
	var gpCard: Dictionary = gpBuildCardDict(gpIdEdit.text, gpTierBtn.selected == 1,
			int(gpDifficulty.value), gpCategoryEdit.text, gpDisplayNameEdit.text,
			gpDisplayNameReEdit.text, gpTitleZh.text, gpTitleEn.text, gpSummaryZh.text,
			gpSummaryEn.text, gpPrincipleZh.text, gpPrincipleEn.text, _gpParamsFromRows(),
			gpSafetyZh.text, gpSafetyEn.text, gpMistakesZh.text, gpMistakesEn.text,
			gpAuthorEdit.text, gpLicenseEdit.text, gpRevEdit.text)
	var gpProbe: GPKnowledgePack = GPKnowledgePack.gpFromDict({
		"schema_version": 1, "pack_name": "_probe", "cards": [gpCard]})
	var gpErrs: Array[String] = []
	for gpE in gpProbe.gpErrors:
		# Strip the row prefix — this dialog IS the row. / 剥掉行前缀 —— 本对话框就是那一行。
		gpErrs.append(str(gpE).replace("cards[0]: ", ""))
	var gpId: String = str(gpCard.get("id", ""))
	if gpId != "" and _gpTakenIds.has(gpId):
		gpErrs.append("card.id: duplicate %s / 卡 id 重复 %s" % [gpId, gpId])
	if gpErrs.is_empty():
		gpOkBtn.disabled = false
		_gpErrLabel.text = ""
		return
	gpOkBtn.disabled = true
	_gpErrLabel.text = "\n".join(gpErrs)


func _gpParamsFromRows() -> Array:
	var gpOut: Array = []
	for gpC in gpParamsBox.get_children():
		if not (gpC is HBoxContainer):
			continue
		# Children lead with the drag handle — collect the LineEdits, not fixed indexes.
		# 子节点以拖柄打头 —— 收集 LineEdit，不用固定下标。
		var gpEdits: Array[LineEdit] = []
		for gpSub in (gpC as HBoxContainer).get_children():
			if gpSub is LineEdit:
				gpEdits.append(gpSub as LineEdit)
		if gpEdits.size() < 3:
			continue
		var gpName: String = gpEdits[0].text
		var gpVal: String = gpEdits[1].text
		var gpUnit: String = gpEdits[2].text
		if gpName.strip_edges() == "" and gpVal.strip_edges() == "":
			continue
		var gpP: Dictionary = {"name": _gpBi(gpName, ""), "value": gpVal}
		if gpUnit.strip_edges() != "":
			gpP["unit"] = gpUnit
		gpOut.append(gpP)
	return gpOut


static func _gpLines(gpZh: String, gpEn: String) -> Array:
	var gpZ: PackedStringArray = gpZh.split("\n")
	var gpE: PackedStringArray = gpEn.split("\n")
	var gpOut: Array = []
	for gpI in range(gpZ.size()):
		if str(gpZ[gpI]).strip_edges() == "":
			continue
		var gpD: Dictionary = {"zh": str(gpZ[gpI])}
		if gpI < gpE.size() and str(gpE[gpI]).strip_edges() != "":
			gpD["en"] = str(gpE[gpI])
		gpOut.append(gpD)
	return gpOut


static func _gpBi(gpZh: String, gpEn: String) -> Dictionary:
	var gpD: Dictionary = {"zh": gpZh}
	if gpEn.strip_edges() != "":
		gpD["en"] = gpEn
	return gpD


func _gpOnOk() -> void:
	_gpOnChanged()
	if gpOkBtn.disabled:
		return
	var gpCard: Dictionary = gpBuildCardDict(gpIdEdit.text, gpTierBtn.selected == 1,
			int(gpDifficulty.value), gpCategoryEdit.text, gpDisplayNameEdit.text,
			gpDisplayNameReEdit.text, gpTitleZh.text, gpTitleEn.text, gpSummaryZh.text,
			gpSummaryEn.text, gpPrincipleZh.text, gpPrincipleEn.text, _gpParamsFromRows(),
			gpSafetyZh.text, gpSafetyEn.text, gpMistakesZh.text, gpMistakesEn.text,
			gpAuthorEdit.text, gpLicenseEdit.text, gpRevEdit.text)
	gpCardCommitted.emit(gpCard)
	queue_free()


# The PURE card-dict builder — the AI seam. Plain args in, dict out, zero widgets; blank
# optionals omitted. Id auto-derives from the en then zh title (folded to snake); empty titles
# give "card_untitled" — the validator is the backstop either way.
# **纯**卡字典构建器 —— AI 缝口。普通参数进、字典出、零控件；可选空项省略。id 自动取英文、
# 再中文标题（折叠蛇形）；标题皆空回退 "card_untitled" —— 校验器兜底。
static func gpBuildCardDict(gpId: String, gpVerified: bool, gpDifficulty: int,
		gpCategory: String, gpDisplayName: String, gpDisplayNameRe: String,
		gpTitleZh: String, gpTitleEn: String, gpSummaryZh: String, gpSummaryEn: String,
		gpPrincipleZh: String, gpPrincipleEn: String, gpParams: Array,
		gpSafetyZh: String, gpSafetyEn: String, gpMistakesZh: String, gpMistakesEn: String,
		gpAuthor: String, gpLicense: String, gpRev: String) -> Dictionary:
	var gpCard: Dictionary = {
		"id": _gpAutoId(gpId, gpTitleEn, gpTitleZh),
		"tier": GPKnowledgePack.GP_TIER_VERIFIED if gpVerified else GPKnowledgePack.GP_TIER_COMMUNITY,
		"difficulty": clampi(gpDifficulty, GPKnowledgePack.GP_DIFFICULTY_MIN,
				GPKnowledgePack.GP_DIFFICULTY_MAX),
		"match": _gpMatchRules(gpCategory, gpDisplayName, gpDisplayNameRe),
		"title": _gpBi(gpTitleZh, gpTitleEn),
		"summary": _gpBi(gpSummaryZh, gpSummaryEn),
		"principle": _gpBi(gpPrincipleZh, gpPrincipleEn),
		"author": gpAuthor,
		"license": gpLicense,
		"rev": gpRev,
	}
	if not gpParams.is_empty():
		gpCard["typical_params"] = gpParams
	if gpSafetyZh.strip_edges() != "":
		gpCard["safety_points"] = _gpLines(gpSafetyZh, gpSafetyEn)
	if gpMistakesZh.strip_edges() != "":
		gpCard["mistakes"] = _gpLines(gpMistakesZh, gpMistakesEn)
	return gpCard


static func _gpAutoId(gpId: String, gpTitleEn: String, gpTitleZh: String) -> String:
	if gpId.strip_edges() != "":
		return gpId.strip_edges()
	var gpSeed: String = gpTitleEn if gpTitleEn.strip_edges() != "" else gpTitleZh
	var gpFold: RegEx = RegEx.new()
	var gpHasAlnum: RegEx = RegEx.new()
	if gpFold.compile("[^a-z0-9_]") == OK:
		gpSeed = gpFold.sub(gpSeed.to_lower().strip_edges().replace(" ", "_"), "_", true)
	# A fold that leaves only underscores is still nameless. / 折叠后只剩下划线依然无名。
	if gpHasAlnum.compile("[a-z0-9]") == OK and gpHasAlnum.search(gpSeed) != null:
		return gpSeed
	return "card_untitled"


static func _gpMatchRules(gpCategory: String, gpDisplayName: String,
		gpDisplayNameRe: String) -> Array:
	var gpOut: Array = []
	if gpCategory.strip_edges() != "":
		gpOut.append({"category": gpCategory.strip_edges()})
	if gpDisplayName.strip_edges() != "":
		gpOut.append({"display_name": gpDisplayName.strip_edges()})
	if gpDisplayNameRe.strip_edges() != "":
		gpOut.append({"display_name_re": gpDisplayNameRe.strip_edges()})
	return gpOut
