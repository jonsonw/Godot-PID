class_name GPAtelierCardView
extends Control
# Copyright © 2026 Jonson Wang
# The CARD FORGE view of the atelier (ADR-55 batches 1C + 2B): FORM-FIRST card authoring —
# pack header fields, a drag-reorderable card list, and per-card FORM DIALOGS — with the raw
# JSON editor demoted to an opt-in "Advanced JSON" pane. The user review (2026-12-25) called
# the JSON-only forge "too programmatic": dialogs + drag are the primary face now.
# 工坊的卡牌制作视图（ADR-55 批次 1C + 2B）：**表单优先** —— 包头字段 + 可拖拽排序的卡牌
# 列表 + 逐卡表单对话框；裸 JSON 编辑器降级为可选的「高级 JSON」面板。用户审查
#（2026-12-25）认为纯 JSON 工坊「太程序化」：对话框 + 拖拽是现在的主面。
#
# ONE AUTHORITY, STILL / 权威不变：
# Every invariant is STILL enforced by the ONE core validator (GPKnowledgePack — the SAME
# validator the codex and the io store run). The form builds a dict, then the pack dict goes
# through gpFromDict like any hand-written JSON; save is gated on the last valid pack. The
# form NEVER freezes a second copy of the schema in widgets — the dialog shows validator
# errors verbatim.
# 每条不变量仍由**唯一** core 校验器执法（GPKnowledgePack —— 图鉴与 io store 跑的是**同一
# 份**）。表单只产字典，包字典照走 gpFromDict，与手写 JSON 无异；保存以最近合法包为闸。
# 表单绝不在控件里冻结第二份 schema —— 对话框原样透传校验器错误。
#
# AI SEAM / AI 缝口（planned, not built — user review 2026-12-25）:
# gpTemplateDict() and the dialog's gpBuildCardDict() are PURE dict-in/dict-out functions; a
# future AI bridge can call them to draft cards without touching any widget. No fake button
# ships today (honest UI).
# gpTemplateDict() 与对话框的 gpBuildCardDict() 都是**纯**字典进/字典出函数；未来的 AI 桥接
# 可直接调它们起草卡，无需触碰任何控件。今天不放假按钮（诚实 UI）。
#
# S2 pin: this file is a screen — no shell-contract member, no canvas/document imports.
# S2 钉：本文件是屏幕 —— 无外壳契约成员，零画布 / 文档引入。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# Fired after a successful write (the shell uses it to refresh the codex tab live).
# 成功写入后发出（外壳据此即时刷新图鉴标签）。
signal gpSaved(gpPackName: String, gpCardCount: int)

# Output directory (io channel key). Injectable so tests write to a sandbox dir instead of the
# user's real collection; production defaults to the store's standalone channel.
# 输出目录（io 通道键）。可注入：测试写沙箱目录而非用户真实收藏；生产缺省为 store 的独立通道。
var gpOutputDir: String = GPKnowledgeStore.GP_DIR

var gpCode: CodeEdit = null
var gpSaveBtn: Button = null
var _gpStatus: Label = null
# The pack dict that passed the last validation ({} = nothing valid yet). Save rides ONLY this.
# 最近一次校验通过的包字典（{} = 尚无合法内容）。保存**只**认它。
var _gpLastValid: Dictionary = {}
# The LIVE working pack dict — single source of truth for the form; gpCode mirrors it as JSON.
# 活动工作包字典 —— 表单的**唯一**状态源；gpCode 是它的 JSON 镜像。
var _gpPackDict: Dictionary = {}
var _gpCardsBox: VBoxContainer = null
var _gpPackNameEdit: LineEdit = null
var _gpAuthorEdit: LineEdit = null
var _gpLicenseEdit: LineEdit = null
var _gpCountLabel: Label = null
var _gpSyncing: bool = false


func _ready() -> void:
	gpBuild()


# Build the view. IDEMPOTENT — tests call this explicitly (headless _initialize never fires
# _ready); at real runtime _ready is the only caller.
# 构建本视图。**幂等** —— 测试显式调用（headless _initialize 不触发 _ready）；真实运行时
# 只有 _ready 调用它。
func gpBuild() -> void:
	if _gpPackNameEdit != null:
		return
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var gpV: VBoxContainer = VBoxContainer.new()
	gpV.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gpV.add_theme_constant_override("separation", 6)
	add_child(gpV)
	var gpIntro: Label = Label.new()
	gpIntro.text = I18n.gpTr("atelier.card_intro")
	gpIntro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	gpV.add_child(gpIntro)
	# Pack header: name / author / license — plain fields, no dialogs needed.
	# 包头：包名 / 作者 / 许可证 —— 普通字段，无需对话框。
	var gpHead: HBoxContainer = HBoxContainer.new()
	gpHead.add_theme_constant_override("separation", 8)
	gpV.add_child(gpHead)
	_gpPackNameEdit = _gpField(I18n.gpTr("atelier.forge_pack_name"), gpHead, 0.34)
	_gpAuthorEdit = _gpField(I18n.gpTr("atelier.forge_author"), gpHead, 0.33)
	_gpLicenseEdit = _gpField(I18n.gpTr("atelier.forge_license"), gpHead, 0.33)
	_gpLicenseEdit.text = "CC-BY-4.0"
	# Body: the draggable card list (left) + actions + honest status (right).
	# 主体：可拖拽卡牌列表（左）+ 操作 + 诚实状态（右）。
	var gpBody: HBoxContainer = HBoxContainer.new()
	gpBody.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gpBody.add_theme_constant_override("separation", 8)
	gpV.add_child(gpBody)
	var gpLeft: VBoxContainer = VBoxContainer.new()
	gpLeft.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpLeft.size_flags_stretch_ratio = 0.62
	gpLeft.add_theme_constant_override("separation", 4)
	gpBody.add_child(gpLeft)
	var gpScroll: ScrollContainer = ScrollContainer.new()
	gpScroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gpScroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	gpLeft.add_child(gpScroll)
	_gpCardsBox = VBoxContainer.new()
	_gpCardsBox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gpCardsBox.add_theme_constant_override("separation", 4)
	gpScroll.add_child(_gpCardsBox)
	var gpAdd: Button = Button.new()
	gpAdd.text = I18n.gpTr("atelier.forge_add_card")
	gpAdd.focus_mode = Control.FOCUS_NONE
	gpAdd.pressed.connect(_gpOnAddCard)
	gpLeft.add_child(gpAdd)
	var gpRight: VBoxContainer = VBoxContainer.new()
	gpRight.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpRight.size_flags_stretch_ratio = 0.38
	gpRight.add_theme_constant_override("separation", 6)
	gpBody.add_child(gpRight)
	var gpTemplate: Button = Button.new()
	gpTemplate.text = I18n.gpTr("atelier.card_template_btn")
	gpTemplate.pressed.connect(_gpOnTemplate)
	gpRight.add_child(gpTemplate)
	var gpValidate: Button = Button.new()
	gpValidate.text = I18n.gpTr("atelier.card_validate_btn")
	gpValidate.pressed.connect(_gpOnValidate)
	gpRight.add_child(gpValidate)
	gpSaveBtn = Button.new()
	gpSaveBtn.text = I18n.gpTr("atelier.card_save_btn")
	gpSaveBtn.disabled = true
	gpSaveBtn.pressed.connect(_gpOnSave)
	gpRight.add_child(gpSaveBtn)
	_statusField()
	gpRight.add_child(_gpStatus)
	# Advanced JSON pane: opt-in, off by default (the form is the face; JSON is the hatch).
	# 高级 JSON 面板：可选、默认收起（表单是主面；JSON 是逃生舱）。
	var gpAdv: Button = Button.new()
	gpAdv.text = I18n.gpTr("atelier.forge_advanced")
	gpAdv.focus_mode = Control.FOCUS_NONE
	gpRight.add_child(gpAdv)
	gpCode = CodeEdit.new()
	gpCode.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gpCode.placeholder_text = "{\"schema_version\": 1, ...}"
	gpCode.visible = false
	gpRight.add_child(gpCode)
	gpAdv.pressed.connect(func() -> void: gpCode.visible = not gpCode.visible)
	gpCode.text_changed.connect(_gpOnJsonEdited)
	# Start from a valid template: the forge should never open on a syntax error.
	# 以合法模板起步：工坊打开时绝不该是一屏语法错误。
	_gpOnTemplate()


func _statusField() -> void:
	_gpStatus = Label.new()
	_gpStatus.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_gpStatus.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_gpStatus.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_gpStatus.add_theme_color_override("font_color", Color(0.75, 0.78, 0.85))


# One labeled header field. / 一个带头部的包字段。
func _gpField(gpLabel: String, gpRow: HBoxContainer, gpRatio: float) -> LineEdit:
	var gpBox: VBoxContainer = VBoxContainer.new()
	gpBox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpBox.size_flags_stretch_ratio = gpRatio
	gpRow.add_child(gpBox)
	var gpL: Label = Label.new()
	gpL.text = gpLabel
	gpBox.add_child(gpL)
	var gpE: LineEdit = LineEdit.new()
	gpBox.add_child(gpE)
	gpE.text_changed.connect(_gpOnHeaderChanged)
	return gpE


# The starter template: a minimal pack that PASSES the core validator by construction. Pure
# static — tests assert its validity directly, so a schema drift breaks the test, not the user.
# 起步模板：构造即通过 core 校验器的最小卡包。纯静态 —— 测试直接断言其合法性：schema 漂移
# 会先弄红测试，而不是弄坏用户。
static func gpTemplateDict() -> Dictionary:
	return {
		"schema_version": 1,
		"pack_name": "my_first_pack",
		"cards": [
			{
				"id": "my_card_1",
				"tier": "community",
				"difficulty": 3,
				"set": "starter",
				"match": [{"category": "general"}],
				"title": {"zh": "卡牌标题", "en": "Card title"},
				"summary": {"zh": "一句话摘要", "en": "One-line summary"},
				"principle": {"zh": "原理说明", "en": "Working principle"},
				"typical_params": [
					{"name": {"zh": "参数名", "en": "Param"}, "value": "0-100", "unit": "unit"}
				],
				"safety_points": [{"zh": "安全要点", "en": "Safety point"}],
				"mistakes": [{"zh": "常见误区", "en": "Common mistake"}],
				"links": {"see_also": []},
				"author": "作者名 / Your Name",
				"license": "CC-BY-4.0",
				"rev": "1",
			}
		],
	}


# Validate the editor text against the schema v1 authority. Returns the error list (empty =
# valid); on success the pack dict is retained as the ONLY thing save will write.
# 以 schema v1 权威校验编辑器文本。返回错误清单（空 = 合法）；通过时保留包字典，作为保存
# **唯一**会写的内容。
func gpValidateText(gpText: String) -> Array[String]:
	_gpLastValid = {}
	var gpOut: Array[String] = []
	var gpJson: Variant = JSON.parse_string(gpText)
	if not (gpJson is Dictionary):
		# null = syntax error; anything else non-dict = wrong top-level shape. Both honest.
		# null = 语法错误；其他非字典 = 顶层形态错误。两者都如实上报。
		gpOut.append(I18n.gpTr("atelier.card_syntax_err"))
		return gpOut
	var gpPack: GPKnowledgePack = GPKnowledgePack.gpFromDict(gpJson as Dictionary)
	for gpE in gpPack.gpErrors:
		gpOut.append(str(gpE))
	if gpPack.gpIsValid():
		_gpLastValid = gpPack.gpPackDict
	return gpOut


# Write the last-validated pack into gpDir. Returns the written path ("" = nothing valid or the
# write failed). The file stem is sanitized from pack_name — the validator guarantees a non-blank
# name, never a filesystem-safe one.
# 把最近校验通过的包写入 gpDir。返回写入路径（"" = 无合法内容或写失败）。文件名主干由
# pack_name 净化而来 —— 校验器只保证包名非空，从不保证文件系统安全。
func gpSaveTo(gpDir: String) -> String:
	if _gpLastValid.is_empty():
		return ""
	var gpStem: String = _gpSafeStem(str(_gpLastValid.get("pack_name", "")))
	var gpPath: String = gpDir.path_join("%s.json" % gpStem)
	if not GPFileGateway.gpWriteText(gpPath, JSON.stringify(_gpLastValid, "", true)):
		return ""
	return gpPath


# Filename stem: keep [A-Za-z0-9_-], fold everything else to '_', "" -> "untitled_pack".
# 文件名主干：保留 [A-Za-z0-9_-]，其余折叠为 '_'；空串回退 "untitled_pack"。
static func _gpSafeStem(gpName: String) -> String:
	var gpRe: RegEx = RegEx.new()
	if gpRe.compile("[^A-Za-z0-9_-]") == OK:
		gpName = gpRe.sub(gpName.strip_edges(), "_", true)
	return "untitled_pack" if gpName.strip_edges() == "" else gpName


func _gpOnTemplate() -> void:
	_gpPackDict = gpTemplateDict()
	_gpSyncFormFromDict()
	_gpRevalidate()


# Header fields -> the pack dict. / 包头字段 -> 包字典。
func _gpOnHeaderChanged(_gpText: String) -> void:
	_gpPackDict["pack_name"] = _gpPackNameEdit.text
	_gpPackDict["schema_version"] = 1
	var gpCards: Array = _gpPackDict.get("cards", []) as Array
	for gpC in gpCards:
		var gpCard: Dictionary = gpC as Dictionary
		gpCard["author"] = _gpAuthorEdit.text
		gpCard["license"] = _gpLicenseEdit.text
	_gpRevalidate()


# The Advanced JSON pane edited by hand: parse + validate, and adopt the dict ONLY when valid
# (a broken edit never destroys the form state — honest two-way sync with a guard).
# 手编高级 JSON 面板：解析 + 校验，**合法才收养**字典（坏编辑绝不摧毁表单状态 —— 带闸的
# 诚实双向同步）。
func _gpOnJsonEdited() -> void:
	if _gpSyncing:
		return
	var gpErrs: Array[String] = gpValidateText(gpCode.text)
	if gpErrs.is_empty():
		_gpPackDict = _gpLastValid.duplicate(true)
		_gpSyncFormFromDict(false)
		gpSaveBtn.disabled = false
		gpStatusSet(I18n.gpTr("atelier.card_valid") % _gpCardCount())
		return
	gpSaveBtn.disabled = true
	gpStatusSet("\n".join(gpErrs))


func _gpCardCount() -> int:
	return (_gpPackDict.get("cards", []) as Array).size()


# Form state -> JSON mirror (guarded so the mirror write never re-enters the parser).
# 表单状态 -> JSON 镜像（带闸：镜像写回绝不重入解析器）。
func _gpSyncJsonFromDict() -> void:
	_gpSyncing = true
	gpCode.text = JSON.stringify(_gpPackDict, "\t")
	_gpSyncing = false


# JSON mirror -> form state (headers + card rows). gpRebuildRows=false when the caller just
# came FROM the rows (avoids freeing widgets mid-drag).
# JSON 镜像 -> 表单状态（包头 + 卡行）。调用方刚来自卡行时 gpRebuildRows=false（避免拖拽中
# 拆控件）。
func _gpSyncFormFromDict(gpRebuildRows: bool = true) -> void:
	if not _gpPackDict.has("schema_version"):
		_gpPackDict["schema_version"] = 1
	_gpPackNameEdit.text = str(_gpPackDict.get("pack_name", ""))
	var gpCards: Array = _gpPackDict.get("cards", []) as Array
	var gpFirst: Dictionary = (gpCards[0] if not gpCards.is_empty() else {}) as Dictionary
	if _gpAuthorEdit.text.strip_edges() == "":
		_gpAuthorEdit.text = str(gpFirst.get("author", ""))
	if _gpLicenseEdit.text.strip_edges() == "":
		_gpLicenseEdit.text = str(gpFirst.get("license", "CC-BY-4.0"))
	if gpRebuildRows:
		_gpRebuildRows()
	_gpSyncJsonFromDict()


# The card rows: one row per card, drag-reorderable (order lands as cards[N] order). 卡行：每卡一行，可拖拽排序（顺序落为 cards[N] 顺序）。
func _gpRebuildRows() -> void:
	for gpC in _gpCardsBox.get_children():
		_gpCardsBox.remove_child(gpC)
		(gpC as Node).free()
	var gpCards: Array = _gpPackDict.get("cards", []) as Array
	for gpI in range(gpCards.size()):
		_gpCardsBox.add_child(_gpMakeRow(gpCards[gpI] as Dictionary, gpI))
	if _gpCountLabel != null:
		_gpCountLabel.free()
	_gpCountLabel = null
	if gpCards.is_empty():
		var gpEmpty: Label = Label.new()
		gpEmpty.text = I18n.gpTr("atelier.forge_empty")
		_gpCardsBox.add_child(gpEmpty)


func _gpMakeRow(gpCard: Dictionary, gpIndex: int) -> Control:
	var gpPanel: PanelContainer = PanelContainer.new()
	var gpRow: HBoxContainer = HBoxContainer.new()
	gpRow.add_theme_constant_override("separation", 6)
	gpPanel.add_child(gpRow)
	var gpTitle: Label = Label.new()
	gpTitle.text = "%s %s · %s" % [GPKnowledgeCodex.gpTierGem(str(gpCard.get("tier", ""))),
			GPKnowledgePack.gpText(gpCard.get("title", {}) as Dictionary, I18n.gpLocale),
			GPKnowledgeCodex.gpStars(gpCard)]
	gpTitle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gpTitle.clip_text = true
	gpRow.add_child(gpTitle)
	var gpEdit: Button = Button.new()
	gpEdit.text = I18n.gpTr("atelier.forge_edit")
	gpEdit.focus_mode = Control.FOCUS_NONE
	gpEdit.pressed.connect(_gpOnEditCard.bind(gpIndex))
	gpRow.add_child(gpEdit)
	var gpDel: Button = Button.new()
	gpDel.text = I18n.gpTr("atelier.forge_delete")
	gpDel.focus_mode = Control.FOCUS_NONE
	gpDel.pressed.connect(_gpOnDeleteCard.bind(gpIndex))
	gpRow.add_child(gpDel)
	# Drag-to-reorder: forwarding MUST sit on the ROW HBox — it has mouse_filter STOP and
	# covers the row, so a forwarding panel underneath never sees a mouse event and the drag
	# silently never starts (batch-2C real-machine lesson). Drop = insert before that row.
	# 拖拽排序：转发**必须**挂行 HBox —— 它 mouse_filter STOP 且覆盖整行，垫下的面板永远
	# 收不到鼠标事件，拖拽静默无法起手（批次 2C 实机教训）。落下 = 插到该行之前。
	gpRow.set_drag_forwarding(
			Callable(self, "_gpRowDragData").bind(gpIndex),
			Callable(self, "_gpRowCanDrop").bind(gpIndex),
			Callable(self, "_gpRowDrop").bind(gpIndex))
	return gpPanel


# Drag forwarders: Godot calls with (position[, data]) and APPENDS the bound index — every
# signature must lead with position or the arity mismatches and drag dies SILENTLY (headless gates cannot catch it). Godot 以 (position[, data]) 调用并**追加**绑定下标 —— 签名必须以 position 打头，否则拖拽静默死亡（headless 门禁抓不到）。
func _gpRowDragData(_gpPos: Vector2, gpIndex: int) -> Variant:
	var gpPrev: PanelContainer = PanelContainer.new()
	var gpL: Label = Label.new()
	var gpCard: Dictionary = (_gpPackDict.get("cards", []) as Array)[gpIndex] as Dictionary
	gpL.text = GPKnowledgePack.gpText(gpCard.get("title", {}) as Dictionary, I18n.gpLocale)
	gpPrev.add_child(gpL)
	gpPrev.modulate = Color(1.0, 1.0, 1.0, 0.85)
	# Preview needs an ACTIVE drag session. / 预览需**活动**拖拽会话（headless 没有）。
	if get_viewport() != null and get_viewport().gui_is_dragging():
		set_drag_preview(gpPrev)
	return {"gp_card_index": gpIndex}


func _gpRowCanDrop(_gpPos: Vector2, gpData: Variant, _gpIndex: int) -> bool:
	return gpData is Dictionary and (gpData as Dictionary).has("gp_card_index")


func _gpRowDrop(_gpPos: Vector2, gpData: Variant, gpIndex: int) -> void:
	_gpMoveCard(int((gpData as Dictionary).get("gp_card_index", -1)), gpIndex)


# Move cards[from] before cards[to]: PURE index math + one rebuild. 把 cards[from] 移到 cards[to] 之前：纯索引运算 + 一次重建。
func _gpMoveCard(gpFrom: int, gpTo: int) -> void:
	var gpCards: Array = _gpPackDict.get("cards", []) as Array
	if gpFrom < 0 or gpFrom >= gpCards.size() or gpTo < 0 or gpTo > gpCards.size() \
			or gpFrom == gpTo:
		return
	var gpCard: Dictionary = gpCards[gpFrom] as Dictionary
	gpCards.remove_at(gpFrom)
	gpCards.insert(gpTo if gpTo < gpFrom else gpTo - 1, gpCard)
	_gpRevalidate()


func _gpOnAddCard() -> void:
	var gpDlg: GPAtelierCardFormDialog = GPAtelierCardFormDialog.new()
	get_window().add_child(gpDlg)
	gpDlg.gpOpenNew(_gpDefaultAuthor(), _gpDefaultLicense())


func _gpOnEditCard(gpIndex: int) -> void:
	var gpCards: Array = _gpPackDict.get("cards", []) as Array
	if gpIndex < 0 or gpIndex >= gpCards.size():
		return
	var gpDlg: GPAtelierCardFormDialog = GPAtelierCardFormDialog.new()
	get_window().add_child(gpDlg)
	gpDlg.gpCardCommitted.connect(_gpOnCardCommitted.bind(gpIndex))
	gpDlg.gpOpenEdit(gpCards[gpIndex] as Dictionary)


func _gpOnCardCommitted(gpCard: Dictionary, gpIndex: int) -> void:
	var gpCards: Array = _gpPackDict.get("cards", []) as Array
	if gpIndex >= 0 and gpIndex < gpCards.size():
		gpCards[gpIndex] = gpCard
	else:
		gpCards.append(gpCard)
	_gpRevalidate()


func _gpOnDeleteCard(gpIndex: int) -> void:
	var gpCards: Array = _gpPackDict.get("cards", []) as Array
	if gpIndex < 0 or gpIndex >= gpCards.size():
		return
	gpCards.remove_at(gpIndex)
	_gpRevalidate()


func _gpDefaultAuthor() -> String:
	return _gpAuthorEdit.text if _gpAuthorEdit.text.strip_edges() != "" else "作者名 / Your Name"


func _gpDefaultLicense() -> String:
	return _gpLicenseEdit.text if _gpLicenseEdit.text.strip_edges() != "" else "CC-BY-4.0"


# The ONE validation seam for FORM changes: pack dict -> JSON mirror -> schema v1 authority
# -> save gate. / 表单改动的**唯一**校验缝：包字典 -> JSON 镜像 -> schema v1 权威 -> 保存闸。
func _gpRevalidate() -> void:
	if not _gpPackDict.has("pack_name"):
		_gpPackDict["pack_name"] = _gpPackNameEdit.text
	_gpSyncFormFromDict(true)
	var gpErrs: Array[String] = gpValidateText(gpCode.text)
	if gpErrs.is_empty():
		gpSaveBtn.disabled = false
		gpStatusSet(I18n.gpTr("atelier.card_valid") % _gpCardCount())
		return
	gpSaveBtn.disabled = true
	gpStatusSet("\n".join(gpErrs))


# The VALIDATE button: the user sees the JSON pane — validate EXACTLY that text, and on a
# pass adopt it back into the form state (honest two-way). Never re-syncs the text first:
# the pane is the thing being judged.
# 「校验」按钮：用户看到的是 JSON 面板 —— **原样**校验该文本，通过时回收到表单状态（诚实
# 双向）。绝不先重写文本：面板才是被裁决的对象。
func _gpOnValidate() -> void:
	var gpErrs: Array[String] = gpValidateText(gpCode.text)
	if gpErrs.is_empty():
		_gpPackDict = _gpLastValid.duplicate(true)
		_gpSyncFormFromDict(true)
		gpSaveBtn.disabled = false
		gpStatusSet(I18n.gpTr("atelier.card_valid") % _gpCardCount())
		return
	gpSaveBtn.disabled = true
	gpStatusSet("\n".join(gpErrs))


func _gpOnSave() -> void:
	if _gpLastValid.is_empty():
		return
	var gpDir: String = gpOutputDir
	var gpPath: String = gpDir.path_join("%s.json" % _gpSafeStem(str(_gpLastValid.get("pack_name", ""))))
	var gpOverwrote: bool = GPFileGateway.gpFileExists(gpPath)
	var gpWritten: String = gpSaveTo(gpDir)
	if gpWritten == "":
		gpStatusSet(I18n.gpTr("atelier.card_save_failed") % gpPath)
		return
	var gpCount: int = (_gpLastValid.get("cards", []) as Array).size()
	var gpKey: String = "atelier.card_overwrote" if gpOverwrote else "atelier.card_saved"
	gpStatusSet(I18n.gpTr(gpKey) % [gpPath, gpCount])
	gpSaved.emit(str(_gpLastValid.get("pack_name", "")), gpCount)


# Status write-through (public so tests read what the user reads — one truth).
# 状态写入直通（公开：测试读取的与用户看到的是**同一条**真相）。
func gpStatusSet(gpText: String) -> void:
	_gpStatus.text = gpText
