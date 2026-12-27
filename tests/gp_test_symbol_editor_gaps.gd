extends "res://tests/gp_test.gd"
# Copyright © 2026 Jonson Wang
#
# Tests for the four symbol-editor gaps closed in stage A: port purpose (A12), undo visibility
# (A13), the new-symbol entry (A14) and arc promotion (A15).
# 阶段 A 关闭的四处图元编辑器缺口：端口用途（A12）、撤销可见化（A13）、新建图元入口（A14）、
# 圆弧提升（A15）。
#
# WHY THEY SHARE A SUITE / 为何共用一个套件：
# They are one story: a user opens the (previously unreachable) editor from the new-symbol entry,
# draws an arc, marks a port as SIGNAL, undoes a mistake — and expects all four to be true. Split
# across four files the story would be invisible.
# 它们是一个故事：用户从（此前不可达的）新建入口打开编辑器、画一段圆弧、把某个端口标为信号、
# 撤销一次误操作 —— 并期待这四件事同时成立。拆成四个文件，这个故事就看不见了。

const GP_EPS: float = 0.0001


func _gpCtx() -> GPCommandContext:
	return GPCommandContext.new(GPPIDGraph.new(), GPIdGen.new(), null)


# ---------------------------------------------------------------------------
# A12: port purpose is editable and undoable
# A12：端口用途可编辑、可撤销
# ---------------------------------------------------------------------------

func _gpPorts() -> Array[GPPort]:
	var gpP: GPPort = GPPort.new()
	gpP.gpName = "P1"
	gpP.gpType = GPPort.GP_NOZZLE
	var gpOut: Array[GPPort] = [gpP]
	return gpOut


func gpTestPortTypeCommandWritesAndUndoes() -> void:
	var gpPorts: Array[GPPort] = _gpPorts()
	var gpCtx: GPCommandContext = _gpCtx()
	var gpCmd: GPSymbolSetPortTypeCommand = GPSymbolSetPortTypeCommand.new(gpPorts, 0,
		GPPort.GP_SIGNAL)
	gpCheck(gpCmd.gpExecute(gpCtx), "用途写入 / purpose written")
	gpEq(gpPorts[0].gpType, GPPort.GP_SIGNAL, "端口已变为信号 / the port is now a signal port")
	gpCmd.gpUndo(gpCtx)
	gpEq(gpPorts[0].gpType, GPPort.GP_NOZZLE, "撤销还原工艺管口 / undo restores the nozzle")
	gpCmd.gpRedo(gpCtx)
	gpEq(gpPorts[0].gpType, GPPort.GP_SIGNAL, "重做重放信号 / redo replays the signal purpose")


func gpTestPortTypeCommandNoOpRefused() -> void:
	var gpPorts: Array[GPPort] = _gpPorts()
	gpCheck(not GPSymbolSetPortTypeCommand.new(gpPorts, 0, GPPort.GP_NOZZLE).gpExecute(_gpCtx()),
		"同值被拒 / an identical purpose is refused")


func gpTestPortTypeCommandStaleIndexRefused() -> void:
	var gpPorts: Array[GPPort] = _gpPorts()
	gpCheck(not GPSymbolSetPortTypeCommand.new(gpPorts, 3, GPPort.GP_SIGNAL).gpExecute(_gpCtx()),
		"越界下标被拒 / an out-of-range index is refused")
	gpCheck(not GPSymbolSetPortTypeCommand.new(gpPorts, 0, "").gpExecute(_gpCtx()),
		"空用途被拒 / an empty purpose is refused")


func gpTestPortTypeKeysBilingual() -> void:
	for gpKey in ["make_symbol.port_type", "make_symbol.port_type_nozzle",
			"make_symbol.port_type_actuator", "make_symbol.port_type_signal",
			"make_symbol.port_type_terminal"]:
		var gpPair: Dictionary = I18n.GP_STRINGS.get(gpKey, {})
		gpCheck(not gpPair.is_empty(), "键存在 / key present: " + gpKey)
		gpCheck(str(gpPair.get("en", "")) != "", "英文非空 / en non-empty: " + gpKey)


# ---------------------------------------------------------------------------
# A13: the editor's undo stack is reachable and honest
# A13：编辑器的撤销栈可达且诚实
# ---------------------------------------------------------------------------

func gpTestEditorUndoStackReacts() -> void:
	var gpEd: GPSymbolEditor = GPSymbolEditor.new()
	gpEd.gpInit([], [])
	gpCheck(not gpEd.gpCanUndo(), "初始不可撤销 / nothing to undo at first")
	var gpP: GPPort = GPPort.new()
	gpP.gpName = "P1"
	gpEd.gpAddPort(gpP)
	gpCheck(gpEd.gpCanUndo(), "加端口后可撤销 / a port makes undo available")
	gpCheck(gpEd.gpUndoLabel() != "", "撤销标签非空 / the undo label is non-empty")
	gpCheck(gpEd.gpUndo(), "撤销成功 / undo succeeds")
	gpEq(gpEd.gpPorts.size(), 0, "撤销后端口移除 / the port is gone after undo")
	gpCheck(gpEd.gpCanRedo(), "撤销后可重做 / redo is available afterwards")


func gpTestUndoButtonKeysBilingual() -> void:
	for gpKey in ["make_symbol.undo", "make_symbol.redo"]:
		var gpPair: Dictionary = I18n.GP_STRINGS.get(gpKey, {})
		gpCheck(not gpPair.is_empty(), "键存在 / key present: " + gpKey)
		gpCheck(str(gpPair.get("zh", "")) != "", "中文非空 / zh non-empty: " + gpKey)


# ---------------------------------------------------------------------------
# A14 -> ADR-55 1D: the new-symbol entry moved to the ATELIER — the drawing menu carries
# NO symbol-authoring action any more, and the dead words are gone.
# A14 -> ADR-55 1D：新建图元入口已迁**工坊** —— 绘图菜单不再携带任何图元创建动作，死词条已删。
# ---------------------------------------------------------------------------

func gpTestMenuCarriesNewSymbol() -> void:
	# The drawing Insert menu keeps only what the DRAWING consumes (frames); any symbol
	# entry left behind would be a lying dead item (the exact A10 pattern).
	# 绘图「插入」菜单只留绘图本身消费的东西（图框）；残留的图元项就是撒谎的死项
	#（正是 A10 清除的那类）。
	for gpEntry in (GPPIDMenuBar.GP_MENUS["menu.insert"] as Array):
		if gpEntry == null:
			continue
		var gpPair: Array = gpEntry as Array
		if gpPair.size() >= 2:
			gpCheck(str(gpPair[1]).find("symbol") < 0,
					"the Insert menu carries NO symbol entry / 插入菜单不含任何图元项")
	# The moved words are gone from the table; the atelier's own words exist.
	# 被迁走的词条已从单表删除；工坊自己的词条在位。
	gpCheck(not I18n.GP_STRINGS.has("menu.insert_symbol"), "旧菜单词条已删 / the old menu key is gone")
	gpCheck(not I18n.GP_STRINGS.has("menu.symbol_import"), "旧导入词条已删 / the old import key is gone")
	gpCheck(I18n.GP_STRINGS.has("atelier.tab_editor"), "工坊编辑标签词条在位 / the atelier editor tab key exists")


func gpTestDeadCustomEntryIsGone() -> void:
	# The "custom symbol editor: TODO" status key and the toolbar's custom tool must be gone from
	# the table — a dead word is how the old UI lied, and A14 deletes rather than wires the ones
	# that have no feature behind them.
	# 「自定义图元编辑器：待接入」状态词条与工具条的 custom 工具必须从表中消失 —— 死词条正是旧界面
	# 撒谎的方式，而对背后没有功能的那些，A14 选择删除而不是接线。
	gpCheck(not I18n.GP_STRINGS.has("status.custom_pending"), "死状态词条已删 / the dead status key is gone")
	gpCheck(not I18n.GP_STRINGS.has("symbol_lib.tool_custom"), "死工具词条已删 / the dead tool key is gone")


# ---------------------------------------------------------------------------
# A15: arcs survive promotion into a symbol
# A15：圆弧经提升后仍在
# ---------------------------------------------------------------------------

func gpTestArcSurvivesPromotion() -> void:
	var gpShapes: Array[GPShape] = []
	gpShapes.append(GPShape.gpLine(Vector2(0.0, 0.0), Vector2(40.0, 0.0)))
	gpShapes.append(GPShape.gpCircle(Vector2(20.0, 20.0), 5.0))
	# Center (10,30), radius 20 -> start/end on the circle; a quarter sweep.
	# 圆心 (10,30)、半径 20：起止点在圆上，扫掠四分之一圈。
	gpShapes.append(GPShape.gpArc(Vector2(10.0, 30.0), Vector2(30.0, 30.0), Vector2(10.0, 50.0)))
	# The annotation editor is constructed AROUND its canvas (its _init takes it), and
	# gpShapesToDraft() is a pure projection that never touches the canvas — so one bare canvas
	# is enough to exercise the projection.
	# 注释编辑器是**围绕**其画布构造的（_init 接收画布），而 gpShapesToDraft() 是不碰画布的纯投影 ——
	# 故一个裸画布足以驱动该投影。
	var gpCv: GPCanvas2D = GPCanvas2D.new()
	var gpEd: GPAnnotationEditor = GPAnnotationEditor.new(gpCv)
	var gpDraft: Dictionary = gpEd.gpShapesToDraft(gpShapes)
	gpCheck(gpDraft.has("arcs"), "草稿含 arcs 键 / the draft carries an arcs array")
	gpEq((gpDraft.get("arcs", []) as Array).size(), 1, "圆弧未被丢弃 / the arc is not dropped")
	gpEq((gpDraft.get("paths", []) as Array).size(), 1, "直线仍在 / the line is still there")
	gpEq((gpDraft.get("circles", []) as Array).size(), 1, "圆仍在 / the circle is still there")

	# Round-trip through the dialog's own rehydration path.
	# 经对话框自身的还原路径往返一次。
	var gpBack: Array[GPShape] = GPShapeSpec.gpFromSpec(gpDraft)
	var gpArcCount: int = 0
	for gpS in gpBack:
		if gpS.gpKind == GPShape.GPKind.GP_ARC:
			gpArcCount += 1
	gpEq(gpArcCount, 1, "还原后仍有一段圆弧 / one arc survives the round-trip")
	gpCv.free()

# ---------------------------------------------------------------------------
# 属性模板（2026-12-11）：schema 对话框校验 + 归一化透传 + 窗口准则源码钉
# Property template (2026-12-11): schema dialog validation + normalization passthrough
# + window-rules source pins.
# ---------------------------------------------------------------------------

func _gpSource(gpRel: String) -> String:
	var gpF: FileAccess = FileAccess.open("res://" + gpRel, FileAccess.READ)
	return "" if gpF == null else gpF.get_as_text()


func gpTestSchemaKeyValidation() -> void:
	var gpScript: GDScript = load("res://src/ui/dialogs/symbol_editor/symbol_schema_dialog.gd")
	# Typed empty array: an untyped [] does not auto-convert to Array[String] at the call.
	# 类型化空数组：无类型 [] 在调用点不会自动转为 Array[String]。
	var gpNone: Array[String] = []
	gpEq(gpScript.gpValidateKey("", gpNone), "schema_dialog.err_empty_key",
		"空键被拒 / an empty key is refused")
	gpEq(gpScript.gpValidateKey("tag", gpNone), "schema_dialog.err_reserved",
		"保留键被拒 / a reserved key is refused")
	gpEq(gpScript.gpValidateKey("cell_width", gpNone), "schema_dialog.err_reserved",
		"cell_ 前缀被拒 / a cell_-prefixed key is refused")
	gpEq(gpScript.gpValidateKey("gp_1", gpNone), "schema_dialog.err_reserved",
		"gp_ 前缀被拒 / a gp_-prefixed key is refused")
	var gpOthers: Array[String] = ["vendor"]
	gpEq(gpScript.gpValidateKey("vendor", gpOthers), "schema_dialog.err_duplicate",
		"重复键被拒 / a duplicate key is refused")
	gpEq(gpScript.gpValidateKey("  rated_flow  ", gpOthers), "",
		"合法键放行（去首尾空格）/ a legal key passes (edges stripped)")


func gpTestSchemaRidesNormalization() -> void:
	# Two declared fields -> gpRaw["schema"] -> gpNormalizeSymbol -> def.gpSchema, then a
	# def-dict round trip must carry it (persistence path).
	# 两个声明字段 -> gpRaw["schema"] -> 归一化 -> def.gpSchema；def 字典往返必须带走它（持久化路径）。
	var gpF1: GPPropertyDef = GPPropertyDef.new()
	gpF1.gpKey = "vendor"
	gpF1.gpLabel = "Vendor"
	gpF1.gpDefault = "ACME"
	var gpF2: GPPropertyDef = GPPropertyDef.new()
	gpF2.gpKey = "size"
	gpF2.gpKind = GPPropertyDef.GPKind.GP_INT
	gpF2.gpDefault = "80"
	var gpArr: Array[GPPropertyDef] = [gpF1, gpF2]
	var gpSc: GPPropertySchema = GPPropertySchema.new()
	gpSc.gpFields = gpArr
	var gpRaw: Dictionary = {
		"id": "UC-VAL-900", "display_name": "SchemaProbe", "category": "valve",
		"shapes": {}, "ports": [], "attrs_schema": {},
		"schema": gpSc.gpToDict()["fields"],
	}
	var gpDef: GPSymbolDef = GPSymbolNormalizer.gpNormalizeSymbol(gpRaw, "valve", {})
	gpCheck(gpDef.gpSchema != null, "模板随归一化透传 / the schema rides normalization")
	gpEq(gpDef.gpSchema.gpFields.size(), 2, "两字段俱在 / both fields survive")
	gpEq(gpDef.gpSchema.gpFieldByKey("vendor").gpLabel, "Vendor", "字段内容未变 / field content intact")
	gpEq(gpDef.gpSchema.gpFieldByKey("size").gpKind, GPPropertyDef.GPKind.GP_INT,
		"类型保留 / the kind is preserved")
	# Empty / absent schema stays null — legacy symbols unchanged. / 空/缺 schema 保持 null —— 旧图元不变。
	var gpRaw2: Dictionary = {"id": "UC-VAL-901", "display_name": "Bare", "category": "valve",
		"shapes": {}, "ports": [], "attrs_schema": {}}
	gpCheck(GPSymbolNormalizer.gpNormalizeSymbol(gpRaw2, "valve", {}).gpSchema == null,
		"无模板时仍为 null / no template stays null")
	var gpBack: GPSymbolDef = GPSymbolDef.new()
	gpBack.gpFromDict(gpDef.gpToDict())
	gpEq(gpBack.gpSchema.gpFields.size(), 2, "def 字典往返带走模板 / the def round-trip carries the schema")


func gpTestSchemaDialogWiringSourcePinned() -> void:
	var gpDlg: String = _gpSource("src/ui/dialogs/symbol_editor/symbol_schema_dialog.gd")
	gpCheck(gpDlg.contains("close_requested.connect(_gpOnCancel)"),
		"X 键铁律已接线 / the X-key iron law is wired")
	gpCheck(gpDlg.contains("GPWindowFit.gpPopupContentFitted"),
		"居中弹出（ADR-48）/ fitted centered popup (ADR-48)")
	gpCheck(gpDlg.contains("PRESET_FULL_RECT"), "内容根 FULL_RECT / content root FULL_RECT")
	gpCheck(gpDlg.contains("gpValidateKey"),
		"校验为静态可测 / validation is static and testable")
	# ADR-55 1D: the dialog is DELETED — its schema attach duty lives in the atelier editor
	# view, and the edit-entry schema carry moved to the shell contract relay. Pins follow
	# the authority (2026-12-25 discipline).
	# ADR-55 1D：对话框已**删除** —— 其模板按钮职责由工坊编辑视图承载，编辑入口带模板迁至
	# 外壳契约中继。钉跟随权威（2026-12-25 纪律）。
	var gpHost: String = _gpSource("src/ui/shell/atelier/atelier_editor_view.gd")
	gpCheck(gpHost.contains("gpDlgScript.gpOpen(gpWin, _gpSchema)"),
		"宿主一行挂按钮 / the host attaches the button in one call")
	# The OK save flow moved to GPSymbolSaveService (ADR-55 1B) — the pin follows the authority.
	# 确定保存流已迁至 GPSymbolSaveService（ADR-55 1B）—— 钉跟随权威。
	var gpSvc: String = _gpSource("src/ui/dialogs/symbol_editor/symbol_save_service.gd")
	gpCheck(gpSvc.contains("\"schema\": (gpSchema.gpToDict()"),
		"确定时透传模板 / OK passes the template through gpRaw")
	var gpRelay: String = _gpSource("src/ui/shell/atelier/atelier_handoff.gd")
	gpCheck(gpRelay.contains("gpDef.gpSchema.gpToDict()"),
		"编辑入口带入既有模板 / the edit entry carries the existing schema")
	# Regression pin (2026-12-11): the working model must be materialized BEFORE the
	# "property fields" button is built — the button captures the schema at build time; the
	# old order passed null and every schema-dialog OK was a silent no-op.
	# 回归钉（2026-12-11）：工作模型必须先于「属性模板」按钮具象化 —— 按钮在构建期捕获
	# 模板；旧顺序传入 null，次级对话框确定全部静默失效（能加字段、存不了）。
	var gpInitAt: int = gpHost.find("gpEditor = GPSymbolEditor.new()")
	var gpIdentityAt: int = gpHost.find("_gpNewSchemaButton()")
	gpCheck(gpInitAt >= 0 and gpIdentityAt > gpInitAt,
		"模型具象化先于按钮挂载 / the model is materialized before the button attaches")


func gpTestSchemaDialogKeysBilingual() -> void:
	for gpKey in ["make_symbol.attrs", "schema_dialog.title", "schema_dialog.add",
			"schema_dialog.delete", "schema_dialog.key", "schema_dialog.kind_enum",
			"schema_dialog.err_empty_key", "schema_dialog.err_reserved",
			"schema_dialog.err_duplicate"]:
		var gpPair: Dictionary = I18n.GP_STRINGS.get(gpKey, {})
		gpCheck(not gpPair.is_empty(), "键存在 / key present: " + gpKey)
		gpCheck(str(gpPair.get("zh", "")) != "" and str(gpPair.get("en", "")) != "",
			"双语非空 / zh+en non-empty: " + gpKey)


# Regression pin (2026-12-19, first-add bug): the add flow distinguishes "edit the selected
# field" from "type a NEW field into the form, THEN press 添加". The discriminator is
# gpIsPristineAuto — a bare auto key (field_N) with every other attribute at its default.
# If the pristine rule ever loosens, the conversion branch would clobber real fields; if
# it tightens, the first typed add would be discarded again. Pin BOTH directions.
# 回归钉（2026-12-19，首添 bug）：添加流程须区分「编辑选中字段」与「先在表单输入新字段、
# 再按添加」。判别式即 gpIsPristineAuto —— 裸自动键（field_N）且其余属性全为默认。
# 该规则一旦放宽，转换分支会覆盖真实字段；一旦收紧，首添输入又会遭丢弃。两个方向都钉住。
func gpTestSchemaPristineAutoPin() -> void:
	# A fresh auto field is pristine → its form content may be CONVERTED on 添加.
	# 新造的自动字段是「原封」→ 其表单内容可在点「添加」时被转换。
	var gpFresh: GPPropertyDef = GPPropertyDef.new()
	gpFresh.gpKey = "field_1"
	gpCheck(GPSymbolSchemaDialog.gpIsPristineAuto(gpFresh),
		"裸 field_N 是原封 / a bare field_N is pristine")
	# Typing ANY attribute disarms pristine → the default path (apply + append) must run.
	# 任何属性一旦被输入即失「原封」→ 必须走默认路径（回写 + 追加）。
	var gpTyped: GPPropertyDef = GPPropertyDef.new()
	gpTyped.gpKey = "field_1"
	gpTyped.gpLabel = "Pressure"
	gpCheck(not GPSymbolSchemaDialog.gpIsPristineAuto(gpTyped),
		"已填显示名即失原封 / a typed label disarms pristine")
	var gpDefaulted: GPPropertyDef = GPPropertyDef.new()
	gpDefaulted.gpKey = "field_2"
	gpDefaulted.gpDefault = "1.0"
	gpCheck(not GPSymbolSchemaDialog.gpIsPristineAuto(gpDefaulted),
		"已填默认值即失原封 / a typed default disarms pristine")
	var gpKinded: GPPropertyDef = GPPropertyDef.new()
	gpKinded.gpKey = "field_3"
	gpKinded.gpKind = GPPropertyDef.GPKind.GP_ENUM
	gpCheck(not GPSymbolSchemaDialog.gpIsPristineAuto(gpKinded),
		"已改类型即失原封 / a changed kind disarms pristine")
	# A REAL (renamed) field is never pristine → 添加 applies the form and appends a fresh
	# default, never converting the user's existing field.
	# 真实（已改名）字段永非原封 → 点「添加」只回写表单并追加新默认字段，
	# 绝不转换用户既有字段。
	var gpReal: GPPropertyDef = GPPropertyDef.new()
	gpReal.gpKey = "rated_flow"
	gpCheck(not GPSymbolSchemaDialog.gpIsPristineAuto(gpReal),
		"真实字段非原封 / a real renamed field is not pristine")
	var gpFakeAuto: GPPropertyDef = GPPropertyDef.new()
	gpFakeAuto.gpKey = "field_pressure"
	gpCheck(not GPSymbolSchemaDialog.gpIsPristineAuto(gpFakeAuto),
		"field_ 前缀但非数字键非原封 / a field_ prefix with a non-numeric tail is not pristine")
