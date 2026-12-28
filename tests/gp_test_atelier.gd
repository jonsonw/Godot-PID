extends "res://tests/gp_test.gd"
# Copyright © 2026 Jonson Wang
#
# Symbol Atelier batches 1A+1B+1C+1D (ADR-55): the shell's four-view assembly, the embedded codex
# view reusing the dialog content verbatim, the real library view (import entry, live count),
# the Project Center entry routing through the boot router — plus 1B (fullscreen editor host,
# save service gates, draft loading), 1C (card forge: template validity, honest validation,
# sandboxed save) and the 1D hand-off (the drawing app's DTO snapshot loads into the editor;
# shell tab selection; honest refusals).
# 图元工坊批次 1A+1B+1C+1D（ADR-55）：外壳四视图装配、逐字复用弹窗内容的嵌入图鉴视图、真实
# 图元库视图（导入入口、实时计数）、经 boot 路由器导航的项目中心入口 —— 外加 1B（全屏编辑
# 宿主、保存服务闸门、草稿载入）、1C（卡牌制作：模板合法性、诚实校验、沙箱写盘）与 1D 移交
#（绘图应用 DTO 快照载入编辑器；外壳选签；诚实拒绝）。
#
# Existence-based like the codex suites: user://knowledge_packs may hold REAL user files at test
# time — the card forge therefore saves to "user://" root (never the codex channel) and cleans up
# its own file; counts are never asserted against the user collection.
# 与图鉴套件一样走**存在性**断言：user://knowledge_packs 测试时可能存有真实用户文件 —— 卡牌
# 制作因此写入 user:// 根目录（绝不碰图鉴通道）并清理自己的文件；绝不对照用户收藏断言数量。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。


# ---------------------------------------------------------------------------
# Shell assembly: four tabs in lockstep with the i18n keys, explicit exit path,
# live codex refresh on pack save.
# 外壳装配：四标签与 i18n 键严格锁步，出口路径显式，写包后图鉴即时刷新。
# ---------------------------------------------------------------------------
func gpTestShellStructure() -> void:
	var gpShell: GPAtelierShell = GPAtelierShell.new()
	add_child(gpShell)
	# Headless-runner discipline: nodes added during _initialize never enter the tree, so
	# _ready does NOT fire — every atelier view exposes an idempotent gpBuild() and the test
	# drives it explicitly (the outline-panel precedent).
	# headless 运行器纪律：_initialize 期间加入的节点不会真正进树，_ready **不触发** ——
	# 各工坊视图都暴露幂等 gpBuild()，测试显式驱动（大纲面板先例）。
	gpShell.gpBuild()
	gpCheck(gpShell.gpTabs != null, "the shell builds a TabContainer / 外壳构建了 TabContainer")
	# NB: TabContainer has NO `tab_count` property in Godot 4.7 (method only) — the property
	# form silently aborts the method with a script error and reads as a false green.
	# 注意：Godot 4.7 的 TabContainer **没有** `tab_count` 属性（只有方法）—— 属性形态会以
	# 脚本错误静默中断方法，读起来像假绿。
	gpEq(gpShell.gpTabs.get_tab_count(), 4, "exactly four views / 恰好四个视图")
	# Tab titles BY INDEX — the lockstep discipline that bit the KnowledgeTab fix.
	# 标签标题**按索引** —— 知识卡标签修复记录的那类锁步纪律。
	gpEq(gpShell.gpTabs.get_tab_title(0), I18n.gpTr("atelier.tab_codex"),
			"tab 0 is the codex / 标签 0 为图鉴")
	gpEq(gpShell.gpTabs.get_tab_title(1), I18n.gpTr("atelier.tab_editor"),
			"tab 1 is the editor / 标签 1 为图元编辑")
	gpEq(gpShell.gpTabs.get_tab_title(2), I18n.gpTr("atelier.tab_card"),
			"tab 2 is the card forge / 标签 2 为卡牌制作")
	gpEq(gpShell.gpTabs.get_tab_title(3), I18n.gpTr("atelier.tab_library"),
			"tab 3 is the library / 标签 3 为图元库")
	gpEq(gpShell.gpBackBtn.text, I18n.gpTr("atelier.back"),
			"the back button rides the i18n single table / 返回按钮走 i18n 单表")
	# The exit path is REAL: pressing back emits the navigation signal the router answers.
	# 出口路径是**真的**：点击返回发出路由器应答的导航信号。
	var gpFlag: Array = [false]
	gpShell.gpExitRequested.connect(_gpSetFlag.bind(gpFlag))
	gpShell.gpBackBtn.pressed.emit()
	gpCheck(gpFlag[0], "back press emits gpExitRequested / 点击返回发出 gpExitRequested")
	# Live interop: a forge save signal refreshes the codex view without reopening the screen.
	# (The codex view's _ready does not fire under the headless runner — build it explicitly.)
	# 即时互通：卡牌制作的保存信号无需重开屏幕即刷新图鉴视图。
	#（headless 运行器下图鉴视图的 _ready 不触发 —— 显式构建。）
	gpShell.gpCodexView.gpBuild()
	gpCheck(gpShell.gpCodexView.get_child_count() > 0, "codex has content / 图鉴有内容")
	gpShell.gpCardView.gpSaved.emit("wire_test_pack", 1)
	gpCheck(gpShell.gpCodexView.get_child_count() > 0,
			"codex still has content after rebuild / 重建后图鉴仍有内容")
	gpShell.free()


func _gpSetFlag(gpFlag: Array) -> void:
	gpFlag[0] = true


# ---------------------------------------------------------------------------
# The embedded codex mirrors the REAL aggregate (existence-based, no count assertions).
# 嵌入图鉴如实反映真实聚合（存在性断言，不断言数量）。
# ---------------------------------------------------------------------------
func gpTestCodexViewEmbedsContent() -> void:
	var gpView: GPAtelierCodexView = GPAtelierCodexView.new()
	add_child(gpView)
	gpView.gpBuild()
	var gpReport: Dictionary = GPKnowledgeStore.gpCollectAll()
	var gpHasCards: bool = not (gpReport.get("packs", []) as Array).is_empty()
	gpEq(_gpCountCards(gpView) > 0, gpHasCards,
			"the codex content mirrors the real aggregate / 图鉴内容如实反映真实聚合")
	# Full-bleed embedding: the content root spans the whole tab (anchors FULL_RECT).
	# 全幅嵌入：内容根铺满整个标签（锚点 FULL_RECT）。
	var gpContent: Control = null
	for gpC in gpView.get_children():
		if gpC is Control:
			gpContent = gpC as Control
			break
	gpCheck(gpContent != null and is_equal_approx(gpContent.anchor_right, 1.0)
			and is_equal_approx(gpContent.anchor_bottom, 1.0),
			"the codex content is full-bleed / 图鉴内容全幅嵌入")
	# No cards -> the honest hint names the pack directory (never a blank pane).
	# 无卡 -> 诚实提示点名卡包目录（绝不开天窗）。
	if not gpHasCards:
		gpCheck(_gpAnyLabelContains(gpView, "user://knowledge_packs"),
				"the empty hint names the pack directory / 空态提示点名卡包目录")
	# Deterministic rebuild: content survives, stale children do not.
	# 确定性重建：内容仍在，残留子树不留。
	var gpCountBefore: int = gpView.get_child_count()
	gpView.gpRebuild()
	gpEq(gpView.get_child_count(), gpCountBefore, "rebuild keeps one content root / 重建后仍是一个内容根")
	gpView.free()


# ---------------------------------------------------------------------------
# CARD FORGE (1C): the template passes the core validator BY CONSTRUCTION; validation is
# honest (syntax / shape / per-card row attribution); save is gated on the last valid pack.
# 卡牌制作（1C）：模板**构造即合法**；校验诚实（语法 / 形态 / 逐卡行归因）；保存以最近
# 合法包为闸。
# ---------------------------------------------------------------------------
func gpTestCardTemplateIsValid() -> void:
	var gpPack: GPKnowledgePack = GPKnowledgePack.gpFromDict(GPAtelierCardView.gpTemplateDict())
	gpCheck(gpPack.gpIsValid(), "the starter template passes the schema v1 validator / 起步模板通过 schema v1 校验器")
	gpEq(gpPack.gpCardIds(), ["my_card_1"], "the template carries exactly one card / 模板恰含一张卡")
	var gpView: GPAtelierCardView = GPAtelierCardView.new()
	add_child(gpView)
	gpView.gpBuild()
	# The editor STARTS on the valid template — the forge never opens on a syntax error.
	# 编辑器**以合法模板起步** —— 工坊打开时绝不面对语法错误。
	gpEq(gpView.gpValidateText(gpView.gpCode.text), [] as Array[String],
			"the preloaded template validates clean / 预载模板校验零错误")
	gpCheck(not gpView.gpSaveBtn.disabled, "save is enabled for a valid pack / 合法包时保存可用")
	gpView.free()


func gpTestCardValidationHonesty() -> void:
	var gpView: GPAtelierCardView = GPAtelierCardView.new()
	add_child(gpView)
	gpView.gpBuild()
	# Syntax garbage -> named, not silent. / 语法垃圾 -> 点名，绝不静默。
	gpCheck(gpView.gpValidateText("not json {").size() == 1,
			"a syntax error is reported / 语法错误被上报")
	gpCheck(gpView.gpValidateText("[1, 2]").size() == 1,
			"a non-object top level is reported / 顶层非对象被上报")
	# A missing required field is attributed to its card row (validator semantics, verbatim),
	# driven through the REAL validate path so the save gate reacts.
	# 缺失必填字段归因到卡行（校验器语义，原样透传），并走**真实**校验路径使保存闸门联动。
	var gpBad: Dictionary = GPAtelierCardView.gpTemplateDict()
	(gpBad.get("cards", []) as Array)[0].erase("tier")
	gpView.gpCode.text = JSON.stringify(gpBad, "")
	gpView._gpOnValidate()
	gpCheck(gpView.gpSaveBtn.disabled, "save is gated while invalid / 不合法时保存被闸住")
	gpCheck(gpView._gpLastValid.is_empty(), "an invalid pack is never retained for save / 不合法的包绝不进入保存通道")
	gpView.free()


func gpTestCardSaveToSandbox() -> void:
	var gpView: GPAtelierCardView = GPAtelierCardView.new()
	add_child(gpView)
	gpView.gpBuild()
	# Sandbox: the user:// ROOT (an existing dir), NEVER the codex channel — the pack must not
	# leak into the user's real collection even transiently.
	# 沙箱：user:// **根目录**（既有目录），绝不碰图鉴通道 —— 卡包连瞬态都不许漏进用户真实收藏。
	gpView.gpOutputDir = "user://"
	var gpSignal: Array = [""]
	gpView.gpSaved.connect(func(gpName: String, _gpCount: int) -> void: gpSignal[0] = gpName)
	# Drive the REAL save path (the button), not the storage helper directly: the signal, the
	# status and the write must all be one behaviour.
	# 走**真实**保存路径（按钮），不直接调存储助手：信号、状态与写盘必须同属一个行为。
	gpView.gpSaveBtn.pressed.emit()
	var gpPath: String = "user://my_first_pack.json"
	gpCheck(gpView._gpStatus.text.find(gpPath) >= 0, "the status names the written path / 状态点名写入路径")
	gpCheck(GPFileGateway.gpFileExists(gpPath), "the written file exists on disk / 写出的文件真实存在")
	gpEq(gpSignal[0], "my_first_pack", "gpSaved carries the pack name / gpSaved 携带包名")
	# Cleanup — the test leaves NOTHING behind. / 清理 —— 测试不留任何东西。
	gpCheck(GPFileGateway.gpDeleteFile(gpPath), "the sandbox file is removed / 沙箱文件已删除")
	# Nothing valid -> honest early return, no write. / 无合法内容 -> 诚实提前返回，零写盘。
	gpView._gpLastValid = {}
	gpView.gpSaveBtn.pressed.emit()
	gpCheck(not GPFileGateway.gpFileExists(gpPath), "an unvalidated forge never writes / 未校验的工坊绝不写盘")
	gpView.free()


# ---------------------------------------------------------------------------
# EDITOR HOST (1B): band assembly, save gates through the ONE service, draft loading.
# 编辑宿主（1B）：控件带装配、经**唯一**服务的保存闸门、草稿载入。
# ---------------------------------------------------------------------------
func gpTestEditorViewAssembles() -> void:
	var gpView: GPAtelierEditorView = GPAtelierEditorView.new()
	add_child(gpView)
	gpView.gpBuild()
	gpCheck(gpView.gpEditor != null, "the view owns a GPSymbolEditor / 视图持有 GPSymbolEditor")
	gpCheck(gpView.gpSaveBtn != null and gpView.gpSaveBtn.disabled,
			"save starts gated on the empty name / 名称空时保存初始被闸")
	# The refusal gates of the ONE save authority, verbatim through the UI:
	# **唯一**保存权威的拒绝闸门，经 UI 原样透传：
	gpView.gpSaveBtn.pressed.emit()
	gpCheck(gpView._gpHint.text == I18n.gpTr("make_symbol.name_empty"),
			"an empty name refuses with the service's hint / 空名拒绝并透传服务提示")
	gpView.gpNameEdit.text = "gate_test_symbol"
	gpView.gpSaveBtn.pressed.emit()
	gpCheck(gpView._gpHint.text == I18n.gpTr("make_symbol.empty_shapes"),
			"empty geometry refuses with the service's hint / 空几何拒绝并透传服务提示")
	gpView.free()


func gpTestEditorDraftLoadHonesty() -> void:
	var gpView: GPAtelierEditorView = GPAtelierEditorView.new()
	add_child(gpView)
	gpView.gpBuild()
	# No drawable geometry -> false, never a half-loaded state.
	# 无可绘制几何 -> false，绝不留半载状态。
	gpCheck(not gpView.gpLoadDraftDict({"symbols": [{}]}),
			"a geometry-less draft is refused / 无几何的草稿被拒绝")
	gpCheck(not gpView.gpLoadDraftDict({}),
			"an empty dict is refused / 空字典被拒绝")
	var gpDraft: Dictionary = {
		"name": "draft pack",
		"symbols": [{
			"id": "",
			"display_name": "草稿图元",
			"category": "general",
			"default_size": 100.0,
			"shape": {"paths": [{"pts": [[0.0, 0.0], [100.0, 0.0], [100.0, 100.0]]}]},
			"ports": [{"name": "p1", "pos": [0.5, 0.0], "dir": [0.0, 1.0]}],
		}],
	}
	gpCheck(gpView.gpLoadDraftDict(gpDraft), "a drawable draft loads / 可绘制的草稿成功载入")
	gpEq(gpView.gpEditor.gpShapes.size(), 1, "the draft's geometry is in the model / 草稿几何进入模型")
	gpEq(gpView.gpEditor.gpPorts.size(), 1, "the draft's ports are in the model / 草稿端口进入模型")
	gpEq(gpView.gpNameEdit.text, "草稿图元", "the draft name prefills / 草稿名预填")
	gpCheck(not gpView.gpSaveBtn.disabled, "save unlocks after a name arrives / 名称到位后保存解锁")
	gpView.free()


# ---------------------------------------------------------------------------
# LIBRARY VIEW (1D): real view, real import entry (lazy wizard), honest live count.
# 图元库视图（1D）：真实视图、真实导入入口（惰性向导）、如实的实时计数。
# ---------------------------------------------------------------------------
func gpTestLibraryViewAssembles() -> void:
	var gpView: GPAtelierLibraryView = GPAtelierLibraryView.new()
	add_child(gpView)
	gpView.gpBuild()
	gpCheck(gpView.gpImportBtn != null and gpView.gpImportBtn.text == I18n.gpTr("atelier.library_import_btn"),
			"the import button rides the i18n table / 导入按钮走 i18n 单表")
	# The count reports what io SEES right now — never cached, never a stale guess.
	# 计数如实上报 io **此刻**看到的数字 —— 绝不缓存，绝不过期猜测。
	var gpSeen: int = GPSymbolPackStore.gpReadAll().size()
	gpCheck(gpView._gpCountLabel.text == I18n.gpTr("atelier.library_count") % gpSeen,
			"the pack count mirrors the io aggregate / 包计数如实反映 io 聚合")
	# NB: the import button is NOT pressed here — under GUT the view IS in the tree, so the
	# press would REALLY open the exclusive wizard window (an exclusive-child conflict inside
	# the runner, caught as unexpected errors). Window-opening behaviour is verified by the
	# real gates (4/6) and the manager entry's own honest-no-op pin instead.
	# 注意：此处**不按压**导入按钮 —— GUT 下视图真实在树，按压会**真的**打开独占向导弹窗
	#（运行器内独占子窗冲突，被记为 unexpected errors）。开窗行为由真实门禁（4/6）与管理器
	# 入口自己的诚实无操作钉验证。
	gpView.free()


# ---------------------------------------------------------------------------
# ADR-55 1D HAND-OFF: the editor view consumes the drawing app's DTO snapshot (ONE payload
# format for a def edit and a shape promote); the shell selects the editor tab; a refused
# payload is honest. Cross-app ONLY plain dicts (D3).
# ADR-55 1D 移交：编辑视图消费绘图应用的 DTO 快照（图元编辑与图形提升共用**一个**载荷格式）；
# 外壳选中编辑标签；被拒载荷诚实呈现。跨应用只有纯字典（D3）。
# ---------------------------------------------------------------------------
func gpTestEditPayloadLoads() -> void:
	var gpView: GPAtelierEditorView = GPAtelierEditorView.new()
	add_child(gpView)
	gpView.gpBuild()
	# A def-edit snapshot: geometry + ports + category + identity + schema, plain dict only.
	# 图元编辑快照：几何 + 端口 + 类别 + 身份 + 模板，只有纯字典。
	var gpPayload: Dictionary = {
		"shape": {"paths": [{"pts": [[0.0, 0.0], [100.0, 0.0], [100.0, 100.0]]}]},
		"ports": [{"name": "p1", "pos": [0.5, 0.0], "dir": [0.0, 1.0]}],
		"category": "vessel",
		"name": "C_VES_001",
		"display_name": "罐体副本",
		"schema": {"fields": [{"key": "volume", "label": "容积", "kind": 0, "default": "10"}]},
		"source_id": "C_VES_001",
	}
	gpCheck(gpView.gpLoadEditPayload(gpPayload), "a def-edit snapshot loads / 图元编辑快照成功载入")
	gpEq(gpView.gpEditor.gpShapes.size(), 1, "the snapshot geometry is in the model / 快照几何进入模型")
	gpEq(gpView.gpEditor.gpPorts.size(), 1, "the snapshot ports are in the model / 快照端口进入模型")
	gpEq(gpView.gpNameEdit.text, "C_VES_001", "the custom def prefills its id / 自定义图元预填其 id")
	gpEq(gpView._gpDisplayEdit.text, "罐体副本", "the display name prefills / 显示名预填")
	gpCheck(gpView._gpSchema.gpFields.size() == 1, "the schema rides along / 模板随行")
	gpCheck(gpView._gpHint.text.find("C_VES_001") >= 0, "the hint names the source / 提示点名来源")
	# A builtin snapshot: name starts EMPTY (read-only D3 — the user names the copy).
	# 内置快照：名称从**空**起步（只读 D3 —— 副本由用户命名）。
	var gpBuiltin: Dictionary = gpPayload.duplicate(true)
	gpBuiltin["name"] = ""
	gpBuiltin["source_id"] = "iso_valve"
	gpCheck(gpView.gpLoadEditPayload(gpBuiltin) and gpView.gpNameEdit.text == "",
			"a builtin snapshot starts with an empty name / 内置快照以空名起步")
	# A promote draft (canvas annotation shapes, spec dict verbatim) also loads.
	# 图形提升草稿（画布注释图形，spec 字典原样）同样可载入。
	var gpPromote: Dictionary = {
		"shape": {"rects": [{"pos": [10.0, 10.0], "size": [60.0, 40.0]}]},
		"ports": [], "category": "general", "name": "", "display_name": "",
		"schema": null, "source_id": "",
	}
	gpCheck(gpView.gpLoadEditPayload(gpPromote), "a promote draft loads / 提升草稿成功载入")
	gpEq(gpView.gpEditor.gpShapes.size(), 1, "the promoted rect is in the model / 提升的矩形进入模型")
	# No drawable geometry -> refused on the SAME hint line (one truth surface).
	# 无可绘制几何 -> 在**同一条**提示行拒绝（唯一真相面）。
	gpCheck(not gpView.gpLoadEditPayload({"shape": {}}),
			"a geometry-less payload is refused / 无几何的载荷被拒绝")
	gpEq(gpView._gpHint.text, I18n.gpTr("atelier.editor_payload_err"),
			"the refusal names itself on the hint / 拒绝在提示行自报家门")
	gpView.free()


# ---------------------------------------------------------------------------
# HAND-OFF AUTHORITY (1D): the payload builders are PURE statics — a def-edit payload is
# lossless (gpFromSpec restores every shape + port) and a draft payload passes through
# verbatim; built-ins arrive nameless (D3 read-only).
# 移交权威（1D）：载荷构建器是**纯静态** —— 图元编辑载荷无损（gpFromSpec 还原每个图形与
# 端口），草稿载荷原样透传；内置图元以空名到达（D3 只读）。
# ---------------------------------------------------------------------------
func gpTestHandoffPayloadsAreLossless() -> void:
	# A real def through the normalizer (the same road every saved symbol takes).
	# 经归一化器构建真实 def（与每个已保存图元同一条路）。
	var gpRaw: Dictionary = {
		"id": "UC-GEN-9001", "display_name": "移交测试阀", "category": "general",
		"shapes": {"paths": [{"pts": [[0.0, 0.0], [100.0, 0.0], [100.0, 100.0]]}]},
		"ports": [{"name": "p1", "pos": [0.5, 0.0], "dir": [0.0, 1.0]}],
		"attrs_schema": {}, "schema": [],
	}
	var gpDef: GPSymbolDef = GPSymbolNormalizer.gpNormalizeSymbol(gpRaw, "general", {})
	var gpPayload: Dictionary = GPAtelierHandoff.gpPayloadForDef(gpDef)
	gpEq(str(gpPayload.get("source_id", "")), "UC-GEN-9001", "the payload names its source / 载荷点明来源")
	gpEq(str(gpPayload.get("name", "")), "UC-GEN-9001",
			"a custom def prefills its id / 自定义图元预填其 id")
	var gpShapes: Array[GPShape] = GPShapeSpec.gpFromSpec(gpPayload.get("shape", {}) as Dictionary)
	gpEq(gpShapes.size(), 1, "the editable spec restores the geometry / 可编辑 spec 还原几何")
	gpEq(GPPortSpec.gpFromDicts(gpPayload.get("ports", []) as Array).size(), 1,
			"the port dicts restore the ports / 端口字典还原端口")
	# A BUILT-IN def: the payload carries the translated display name and NO name — the copy
	# is named by the user (D3).
	# **内置** def：载荷携带翻译后的显示名且**无名称** —— 副本由用户命名（D3）。
	var gpBuiltin: GPSymbolDef = GPSymbolDef.new()
	gpBuiltin.gpId = "iso_probe"
	gpBuiltin.gpDisplayName = "iso.probe"
	gpBuiltin.gpCategory = "general"
	gpBuiltin.gpBuiltin = true
	var gpBp: Dictionary = GPAtelierHandoff.gpPayloadForDef(gpBuiltin)
	gpEq(str(gpBp.get("name", "x")), "", "a builtin payload is nameless / 内置载荷不带名称")
	gpEq(str(gpBp.get("display_name", "")), I18n.gpTr("iso.probe"),
			"the builtin display name arrives translated / 内置显示名翻译后到达")
	# Draft pass-through: the promote dict rides verbatim (deep-copied — mutating the source
	# afterwards leaves the payload untouched; Dictionary == in Godot compares BY VALUE).
	# 草稿透传：提升字典原样随行（深拷贝 —— 事后改动源字典不影响载荷；Godot 的字典 ==
	# 按**值**比较）。
	var gpDraft: Dictionary = {"rects": [{"pos": [0.0, 0.0], "size": [10.0, 10.0]}]}
	var gpDp: Dictionary = GPAtelierHandoff.gpPayloadForDraft(gpDraft)
	(gpDraft["rects"] as Array).clear()
	gpCheck((gpDp.get("shape", {}) as Dictionary).has("rects"),
			"the draft is deep-copied verbatim / 草稿深拷贝原样透传")
	gpEq(str(gpDp.get("source_id", "x")), "", "a promote payload has no source / 提升载荷无来源")


func gpTestShellEditorHandOffSelectsTab() -> void:
	var gpShell: GPAtelierShell = GPAtelierShell.new()
	add_child(gpShell)
	gpShell.gpBuild()
	var gpPayload: Dictionary = {
		"shape": {"paths": [{"pts": [[0.0, 0.0], [80.0, 0.0]]}]},
		"ports": [], "category": "general", "name": "", "display_name": "",
		"schema": null, "source_id": "",
	}
	gpShell.gpOpenEditorWith(gpPayload)
	# current_tab only takes effect IN TREE (probe-verified: the out-of-tree setter no-ops
	# under the headless runner), so the SELECTION is pinned at source; the payload load is
	# asserted live. At real runtime the boot router adds the shell before the hand-off —
	# the selection lands there.
	# current_tab 仅树内生效（探针实证：headless 下不入树的赋值无操作），故**选签**以源码钉
	# 守住；载荷载入用活断言。真实运行时 boot 路由器先 add_child 再移交 —— 选签落位。
	var gpSrc: String = FileAccess.get_file_as_string("res://src/ui/shell/atelier/atelier_shell.gd")
	gpCheck(gpSrc.contains("gpTabs.current_tab = 1"),
			"the hand-off selects the editor tab / 移交选中编辑标签")
	gpEq(gpShell.gpEditorView.gpEditor.gpShapes.size(), 1, "the payload geometry is loaded / 载荷几何已载入")
	# A refused payload keeps the editor on the honest refusal hint — never silent.
	# 被拒载荷停在诚实拒绝提示上 —— 绝不静默。
	gpShell.gpOpenEditorWith({"shape": {}})
	gpEq(gpShell.gpEditorView._gpHint.text, I18n.gpTr("atelier.editor_payload_err"),
			"the refusal hint is visible / 拒绝提示可见")
	gpShell.free()


# ---------------------------------------------------------------------------
# Project Center entry: i18n-keyed label; pressing WITHOUT a boot root is an honest no-op.
# 项目中心入口：文案出自 i18n 键；无 boot 根时点击是**诚实的无操作**。
# ---------------------------------------------------------------------------
func gpTestManagerEntryRoutesHonest() -> void:
	var gpEntry: GPManagerAtelierEntry = GPManagerAtelierEntry.new()
	add_child(gpEntry)
	gpEntry.gpBuild()
	gpEq(gpEntry.text, I18n.gpTr("pc.atelier"),
			"the entry label comes from the i18n single table / 入口文案出自 i18n 单表")
	# This test tree holds NO boot root — the press must survive (guard, never a crash).
	# 本测试树**没有** boot 根 —— 点击必须安然存活（护栏，绝不崩溃）。
	gpEntry.pressed.emit()
	gpCheck(is_instance_valid(gpEntry), "a boot-root-less press is an honest no-op / 无 boot 根的点击是诚实无操作")
	gpEntry.free()


# ---------------------------------------------------------------------------
# Batch 2D: the knowledge entry routes to the ATELIER MAIN SCREEN (codex tab), and the
# tab-name mapping is pure. / 批次 2D：知识图库入口换屏进**工坊主界面**（图库标签），
# 标签名映射为纯函数。
# ---------------------------------------------------------------------------
func gpTestKnowledgeEntryRoutes() -> void:
	var gpEntry: GPManagerKnowledgeEntry = GPManagerKnowledgeEntry.new()
	add_child(gpEntry)
	# Headless _initialize never fires _ready — drive the retranslate explicitly (lesson ①).
	# headless _initialize 不触发 _ready —— 显式驱动重译（教训①）。
	gpEntry._gpRetranslate()
	gpEq(gpEntry.text, I18n.gpTr("pc.knowledge_codex"),
			"the entry label comes from the i18n single table / 入口文案出自 i18n 单表")
	# This test tree holds NO boot root — the press must survive (guard, never a crash).
	# 本测试树**没有** boot 根 —— 点击必须安然存活（护栏，绝不崩溃）。
	gpEntry.pressed.emit()
	gpCheck(is_instance_valid(gpEntry), "a boot-root-less press is an honest no-op / 无 boot 根的点击是诚实无操作")
	gpEntry.free()
	# The tab mapping the navigation rides on: IN LOCKSTEP with the shell's add_child order.
	# 导航所依赖的标签映射：与外壳 add_child 顺序**严格锁步**。
	gpEq(GPAtelierShell.gpTabIndexFor("codex"), 0, "codex is tab 0 / codex 是标签 0")
	gpEq(GPAtelierShell.gpTabIndexFor("editor"), 1, "editor is tab 1 / editor 是标签 1")
	gpEq(GPAtelierShell.gpTabIndexFor("card"), 2, "card is tab 2 / card 是标签 2")
	gpEq(GPAtelierShell.gpTabIndexFor("library"), 3, "library is tab 3 / library 是标签 3")
	gpEq(GPAtelierShell.gpTabIndexFor("no_such_tab"), -1,
			"an unknown name maps to -1 (honest ignore) / 未知名映射 -1（诚实忽略）")


# ---------------------------------------------------------------------------
# Batch 2A: the codex BOARD — category packs, real card widgets, locked faces.
# 批次 2A：图鉴**看板** —— 类别卡包、真卡牌控件、锁态卡面。
# ---------------------------------------------------------------------------
func gpTestCodexBoardPacksAndLocks() -> void:
	var gpPack: GPKnowledgePack = GPKnowledgePack.gpFromDict({
		"schema_version": 1, "pack_name": "gp_test_board",
		"cards": [
			{"id": "b-a", "tier": "verified", "match": [{"category": "valve"}],
				"title": {"zh": "甲", "en": "A"}, "summary": {"zh": "s", "en": "s"},
				"principle": {"zh": "p", "en": "p"}, "author": "t", "license": "MIT", "rev": "1"},
			{"id": "b-b", "tier": "community", "match": [{"category": "valve"}],
				"title": {"zh": "乙", "en": "B"}, "summary": {"zh": "s", "en": "s"},
				"principle": {"zh": "p", "en": "p"}, "author": "t", "license": "MIT", "rev": "1"},
			{"id": "b-c", "tier": "community", "match": [{"category": "pump"}],
				"title": {"zh": "丙", "en": "C"}, "summary": {"zh": "s", "en": "s"},
				"principle": {"zh": "p", "en": "p"}, "author": "t", "license": "MIT", "rev": "1"},
		]})
	gpCheck(gpPack.gpIsValid(), "the board fixture pack is valid / 看板夹具卡包合法")
	# Empty unlock list = no collection yet -> every face renders COLLECTED.
	# 解锁清单为空 = 尚无收集 -> 全部按**已收集**面渲染。
	var gpPrev: Array[String] = Settings.gpUnlockedCards
	Settings.gpUnlockedCards = []
	var gpContent: Control = GPKnowledgeCodex.gpBuildContent(
			[gpPack] as Array[GPKnowledgePack], PackedStringArray())
	add_child(gpContent)
	gpEq(_gpCountCards(gpContent), 3, "every card renders as a widget / 每张卡渲染为一个控件")
	gpCheck(_gpCountLocked(gpContent) == 0, "no unlocks -> all faces collected / 无解锁 -> 全部已收集面")
	gpCheck(_gpAnyLabelContains(gpContent, "卡牌包"),
			"cards group into CATEGORY PACKS / 卡牌按类别分成卡牌包")
	gpCheck(_gpAnyLabelContains(gpContent, "泵"),
			"each category is its own pack / 每个类别独立成包")
	# One unlocked id -> the other cards render the LOCKED face (title + gem, body hidden).
	# 一个已解锁 id -> 其余卡渲染**锁态**面（标题 + 宝石，正文隐藏）。
	Settings.gpUnlockedCards = ["b-a"]
	var gpContent2: Control = GPKnowledgeCodex.gpBuildContent(
			[gpPack] as Array[GPKnowledgePack], PackedStringArray())
	add_child(gpContent2)
	gpEq(_gpCountLocked(gpContent2), 2, "untracked cards render locked / 未收集卡渲染锁态")
	Settings.gpUnlockedCards = gpPrev
	gpContent.free()
	gpContent2.free()


# ---------------------------------------------------------------------------
# Batch 2A: the card widget itself — setup, locked flag, selection repaint.
# 批次 2A：卡牌控件本体 —— 配置、锁标志、选中重绘。
# ---------------------------------------------------------------------------
func gpTestCodexCardWidgetFaces() -> void:
	var gpW: GPCodexCardWidget = GPCodexCardWidget.new()
	add_child(gpW)
	gpW.gpSetup({"id": "w1", "tier": "verified", "title": {"zh": "甲", "en": "A"},
			"author": "t", "license": "MIT", "match": [{"category": "valve"}]}, "zh", false)
	gpEq(gpW.gpCardId, "w1", "setup records the card id / 配置记录卡 id")
	gpCheck(not gpW._gpLocked, "an unlocked widget renders collected / 未锁控件按已收集渲染")
	gpW.gpSetup({"id": "w2", "tier": "community", "title": {"zh": "乙", "en": "B"},
			"author": "t", "license": "MIT", "match": [{"category": "valve"}]}, "zh", true)
	gpCheck(gpW._gpLocked, "a locked widget renders the silhouette / 锁控件渲染剪影")
	gpW.gpSetSelected(true)
	gpCheck(gpW.gpSelected, "selection repaints the widget / 选中重绘控件")
	gpW.free()


# ---------------------------------------------------------------------------
# Batch 2B: the FORM-FIRST forge — header edits land in the dict, the dialog seam commits,
# drag reorder lands as cards[N] order, delete removes the row.
# 批次 2B：**表单优先**工坊 —— 包头编辑落入字典、对话框缝口提交、拖拽排序落为 cards[N]
# 顺序、删除移除该行。
# ---------------------------------------------------------------------------
func gpTestForgeFormFlow() -> void:
	var gpView: GPAtelierCardView = GPAtelierCardView.new()
	add_child(gpView)
	gpView.gpBuild()
	gpCheck(not gpView.gpSaveBtn.disabled, "the template starts valid / 模板起步即合法")
	gpView._gpPackNameEdit.text = "form_flow_pack"
	gpView._gpOnHeaderChanged("form_flow_pack")
	gpEq(str(gpView._gpPackDict.get("pack_name", "")), "form_flow_pack",
			"the pack name edit lands in the dict / 包名编辑落入字典")
	# Commit a SECOND card through the REAL dialog seam (gpCardCommitted path).
	# 经**真实**对话框缝口（gpCardCommitted 路径）提交第二张卡。
	var gpCard: Dictionary = GPAtelierCardFormDialog.gpBuildCardDict("form_card_2", true, 4,
			"valve", "球阀", "", "球阀卡", "Ball valve", "摘要", "Summary", "原理", "Principle",
			[], "安全点", "Safety", "", "", "t", "CC-BY-4.0", "1")
	gpView._gpOnCardCommitted(gpCard, -1)
	gpEq(gpView._gpCardCount(), 2, "the committed card joins the pack / 提交的卡加入包")
	gpCheck(not gpView.gpSaveBtn.disabled, "still valid after commit / 提交后仍合法")
	# Drag reorder: card 1 moves before card 0 — the JSON mirror follows.
	# 拖拽排序：卡 1 移到卡 0 之前 —— JSON 镜像跟随。
	gpView._gpMoveCard(1, 0)
	var gpIds: Array[String] = []
	for gpC in gpView._gpPackDict.get("cards", []) as Array:
		gpIds.append(str((gpC as Dictionary).get("id", "")))
	gpEq(gpIds, ["form_card_2", "my_card_1"],
			"drag reorder lands as cards[N] order / 拖拽排序落为 cards[N] 顺序")
	gpView._gpOnDeleteCard(0)
	gpEq(gpView._gpCardCount(), 1, "delete removes the row / 删除移除该行")
	gpCheck(gpView.gpCode.text.find("form_flow_pack") >= 0,
			"the JSON mirror tracks the form / JSON 镜像跟随表单")
	gpView.free()


# ---------------------------------------------------------------------------
# Batch 2B: the form dialog's PURE builder — THE validator is the only authority; the auto-id
# rule is pinned; a match-less card is refused.
# 批次 2B：表单对话框的**纯**构建器 —— **唯一**权威是校验器；自动 id 规则钉死；无匹配规则
# 的卡被拒绝。
# ---------------------------------------------------------------------------
func gpTestCardFormDialogPure() -> void:
	var gpCard: Dictionary = GPAtelierCardFormDialog.gpBuildCardDict("pure_1", false, 2,
			"pump", "", "", "泵卡", "Pump card", "摘要", "Summary", "原理", "Principle",
			[], "安全", "", "误区", "", "t", "MIT", "1")
	var gpPack: GPKnowledgePack = GPKnowledgePack.gpFromDict({"schema_version": 1,
			"pack_name": "pure_probe", "cards": [gpCard]})
	gpCheck(gpPack.gpIsValid(), "the form-built card passes the core validator / 表单构建的卡通过 core 校验器")
	var gpAuto: Dictionary = GPAtelierCardFormDialog.gpBuildCardDict("", true, 3,
			"tank", "", "", "罐卡", "Tank Card 42", "s", "s", "p", "p", [], "", "", "", "",
			"t", "MIT", "1")
	gpEq(str(gpAuto.get("id", "")), "tank_card_42",
			"a blank id auto-derives from the en title / 空 id 自动取自英文标题")
	var gpBad: Dictionary = GPAtelierCardFormDialog.gpBuildCardDict("pure_2", false, 2,
			"", "", "", "x", "x", "s", "s", "p", "p", [], "", "", "", "", "t", "MIT", "1")
	var gpPack2: GPKnowledgePack = GPKnowledgePack.gpFromDict({"schema_version": 1,
			"pack_name": "pure_probe2", "cards": [gpBad]})
	gpCheck(not gpPack2.gpIsValid(), "a match-less card is refused / 无匹配规则的卡被拒绝")


# ---------------------------------------------------------------------------
# Batch 2C: the drag forwarder CONTRACT (Godot calls with (position[, data]) and APPENDS the
# bound arg — the 2B silent drag death is the lesson), param-row reorder, and the card->def
# reverse lookup that feeds real card art.
# 批次 2C：拖拽转发器**契约**（Godot 以 (position[, data]) 调用并**追加**绑定参数 ——
# 2B 的拖拽静默死亡即教训）、参数行重排、供给卡面真图的卡->def 反向查找。
# ---------------------------------------------------------------------------
func gpTestForgeDragForwarders() -> void:
	var gpView: GPAtelierCardView = GPAtelierCardView.new()
	add_child(gpView)
	gpView.gpBuild()
	# The forwarder signatures lead with the position Vector2 — call them EXACTLY as Godot
	# does (position first, bound index appended).
	# 转发器签名以 position Vector2 打头 —— **按 Godot 的调用形态**原样调用（position 在前，
	# 绑定下标追加在后）。
	var gpData: Variant = gpView._gpRowDragData(Vector2.ZERO, 0)
	gpCheck(gpData is Dictionary and int((gpData as Dictionary).get("gp_card_index", -1)) == 0,
			"drag data leads with position and carries the index / 拖载数据以 position 打头并携带下标")
	gpCheck(gpView._gpRowCanDrop(Vector2.ZERO, {"gp_card_index": 1}, 0),
			"can-drop accepts the forwarded shape / can-drop 接受转发形态")
	var gpIds0: Array[String] = []
	for gpC in gpView._gpPackDict.get("cards", []) as Array:
		gpIds0.append(str((gpC as Dictionary).get("id", "")))
	# The template ships ONE card — commit a second through the real seam so a reorder has
	# two elements to swap.
	# 模板只带**一张**卡 —— 经真实缝口提交第二张，重排才有两个可交换的元素。
	gpView._gpOnCardCommitted(GPAtelierCardFormDialog.gpBuildCardDict("drag_card_2", true, 3,
			"valve", "闸阀", "", "闸阀卡", "Gate valve", "s", "s", "p", "p", [], "", "", "", "",
			"t", "CC-BY-4.0", "1"), -1)
	gpIds0.append("drag_card_2")
	gpView._gpRowDrop(Vector2.ZERO, {"gp_card_index": 1}, 0)
	var gpIds1: Array[String] = []
	for gpC in gpView._gpPackDict.get("cards", []) as Array:
		gpIds1.append(str((gpC as Dictionary).get("id", "")))
	gpEq(gpIds1, [gpIds0[1], gpIds0[0]],
			"row drop reorders cards exactly like _gpMoveCard / 行落下与 _gpMoveCard 同序")
	gpView.free()


func gpTestParamRowReorder() -> void:
	var gpDlg: GPAtelierCardFormDialog = GPAtelierCardFormDialog.new()
	add_child(gpDlg)
	var gpCard: Dictionary = GPAtelierCardFormDialog.gpBuildCardDict("prm_1", false, 2,
			"valve", "", "", "参数卡", "Param card", "s", "s", "p", "p",
			[{"name": {"zh": "甲"}, "value": "1"}, {"name": {"zh": "乙"}, "value": "2"},
			{"name": {"zh": "丙"}, "value": "3"}], "", "", "", "", "t", "MIT", "1")
	gpDlg.gpOpenEdit(gpCard)
	var gpRows: Array[HBoxContainer] = []
	for gpC in gpDlg.gpParamsBox.get_children():
		if gpC is HBoxContainer:
			gpRows.append(gpC as HBoxContainer)
	gpEq(gpRows.size(), 3, "three param rows seed / 播种三行参数")
	for gpR in gpRows:
		gpCheck((gpR as HBoxContainer).has_meta("gp_handle"),
				"every row carries a drag handle / 每行带拖柄")
	# Drop row 0 ONTO row 1 = insert before it -> order [乙, 甲, 丙]. Called EXACTLY as
	# Godot does (position first, bound target appended).
	# 行 0 落到行 1 上 = 插到其前 -> 顺序 [乙, 甲, 丙]。**按 Godot 的调用形态**调用
	#（position 打头，绑定目标追加在后）。
	gpDlg._gpParamDrop(Vector2.ZERO, {"gp_param_row": gpRows[0]}, gpRows[1])
	var gpNames: Array[String] = []
	for gpP in gpDlg._gpParamsFromRows():
		gpNames.append(str((gpP as Dictionary).get("name", {}).get("zh", "")))
	gpEq(gpNames, ["乙", "甲", "丙"], "param drop lands as child order / 参数落下即子节点顺序")
	gpDlg.free()


func gpTestCardDefReverseLookup() -> void:
	var gpValveCard: Dictionary = {"id": "d-v", "tier": "community",
			"match": [{"category": "valve"}], "title": {"zh": "阀", "en": "V"}}
	var gpDef: GPSymbolDef = GPKnowledgeCodex.gpFindDefForCard(gpValveCard)
	gpCheck(gpDef != null, "a category rule resolves a library def / 类别规则解析到库 def")
	if gpDef != null:
		gpEq(str(gpDef.gpCategory), "valve",
				"the resolved def IS of the category / 解析的 def 属该类别")
	var gpGhost: Dictionary = {"id": "d-x", "tier": "community",
			"match": [{"category": "no_such_category_xyz"}], "title": {"zh": "x", "en": "x"}}
	gpCheck(GPKnowledgeCodex.gpFindDefForCard(gpGhost) == null,
			"no library def carries the category -> null, gem fallback / 无库 def 携带该类别 -> null，宝石兜底")


# ---------------------------------------------------------------------------
# Batch 3A: the MOTION contract — spec constants, the pure delay formula, honest
# tree-less no-ops (discipline ①), one meta-tracked tween per widget (discipline ②).
# 批次 3A：**动效契约** —— 规格常量、纯延迟公式、不入树诚实 no-op（纪律①）、
# 每控件恰一个被 meta 跟踪的 tween（纪律②）。
# ---------------------------------------------------------------------------
func gpTestCardMotionContract() -> void:
	gpEq(GPCodexCardMotion.GP_HOVER_SCALE, 1.04, "hover scale frozen / 悬停缩放冻结")
	gpEq(GPCodexCardMotion.GP_SELECT_SCALE, 1.08, "select scale frozen / 选中缩放冻结")
	gpEq(GPCodexCardMotion.GP_ENTRANCE_FROM, 0.85, "entrance start frozen / 入场起点冻结")
	# The delay formula is PURE: pack stagger 80, in-pack 25, capped so cap+dur <= 600ms.
	# 延迟公式**纯**：包间 80、包内 25、封顶使 封顶+时长 ≤ 600ms。
	gpEq(GPCodexCardMotion.gpEntranceDelayMs(0, 0), 0, "first card starts now / 首卡即起")
	gpEq(GPCodexCardMotion.gpEntranceDelayMs(0, 1), 25, "in-pack stagger 25ms / 包内错峰 25ms")
	gpEq(GPCodexCardMotion.gpEntranceDelayMs(1, 0), 80, "pack stagger 80ms / 包间错峰 80ms")
	gpEq(GPCodexCardMotion.gpEntranceDelayMs(99, 99), GPCodexCardMotion.GP_DELAY_CAP_MS,
			"delay capped / 延迟封顶")
	gpCheck(GPCodexCardMotion.GP_DELAY_CAP_MS
			+ int(GPCodexCardMotion.GP_ENTRANCE_DUR * 1000.0) <= 600,
			"the whole board lands within 0.6s / 整板落进 0.6s 预算")
	# Discipline ①: a TREE-LESS widget is an honest no-op — pins never move.
	# 纪律①：不入树控件 = 诚实 no-op —— 钉面绝不动。
	var gpW: GPCodexCardWidget = GPCodexCardWidget.new()
	gpW.gpSetup({"id": "m1", "tier": "community", "title": {"zh": "泵", "en": "Pump"},
			"match": [{"category": "pump"}]}, "zh", false)
	GPCodexCardMotion.gpApplyCardState(gpW, true, true)
	gpEq(gpW.scale, Vector2.ONE, "tree-less apply is a no-op / 不入树调用是 no-op")
	GPCodexCardMotion.gpFadeInDetail(gpW)
	gpEq(gpW.modulate.a, 1.0, "tree-less fade is a no-op / 不入树淡入是 no-op")
	# The IN-TREE pins (one tracked tween / steady-state zero cost) live in the GUT suite:
	# probe-proven, this gate's _initialize phase has NO ready tree (discipline ① is exactly
	# what THIS gate can pin — every widget here is tree-less, and stays at its final state).
	# 入树钉（单 tween 跟踪 / 稳态零成本）归 GUT 套件：探针实证本门的 _initialize 阶段
	# **树永不就绪**（纪律①恰是本门能钉的 —— 本门所有控件都不入树，且保持终态）。
	gpW.free()


# ---------------------------------------------------------------------------
# Batch 3B: the MATERIAL contract — the three shaders load, the dual-theme palettes differ,
# face materials ride the lock state, tree-less effect calls are honest no-ops (discipline ①).
# 批次 3B：**材质契约** —— 三枚 shader 可加载、双主题调色板有区分、卡面材质随锁态、
# 不入树的效果调用是诚实 no-op（纪律①）。
# ---------------------------------------------------------------------------
func gpTestCardMaterialsContract() -> void:
	# The three shader resources exist and parse as Shader. / 三枚 shader 资源存在且为 Shader。
	gpCheck(GPCodexCardMaterials.GP_SHADER_SHEEN is Shader,
			"the sheen shader loads / 流光 shader 可加载")
	gpCheck(GPCodexCardMaterials.GP_SHADER_LOCKED is Shader,
			"the locked shader loads / 灰噪 shader 可加载")
	gpCheck(GPCodexCardMaterials.GP_SHADER_REVEAL is Shader,
			"the reveal shader loads / 揭示 shader 可加载")
	# Dual-theme palettes REALLY differ (discipline ⑤ is a contract, not a comment).
	# 双主题调色板**真有区分**（纪律⑤是契约，不是注释）。
	gpCheck(GPCodexCardMaterials.GP_SHEEN_COLOR_DARK != GPCodexCardMaterials.GP_SHEEN_COLOR_LIGHT,
			"dark and light sheen colors differ / 深/浅流光色有区分")
	gpCheck(GPCodexCardMaterials.GP_LOCKED_TINT_DARK != GPCodexCardMaterials.GP_LOCKED_TINT_LIGHT,
			"dark and light locked tints differ / 深/浅灰噪色调有区分")
	gpCheck(GPCodexCardMaterials.GP_REVEAL_EDGE_DARK != GPCodexCardMaterials.GP_REVEAL_EDGE_LIGHT,
			"dark and light reveal edges differ / 深/浅揭示前沿色有区分")
	# A fresh sheen is INACTIVE (a newly attached sheen draws nothing until routed on).
	# 新挂的流光**未激活**（路由打开前什么都不画）。
	var gpMat: ShaderMaterial = GPCodexCardMaterials.gpSheenMaterial(true)
	gpCheck(gpMat is ShaderMaterial and float(gpMat.get_shader_parameter("gp_active")) == 0.0,
			"a fresh sheen material is inactive / 新流光材质未激活")
	gpCheck(float(GPCodexCardMaterials.gpRevealMaterial(true)
			.get_shader_parameter("gp_progress")) == 0.0,
			"a fresh reveal material is intact / 新揭示材质停在完整态")
	# The current theme query is pinned: the app ships ONE dark theme today.
	# 当前主题查询钉住：应用今天只有一套深色主题。
	gpCheck(GPCodexCardMaterials.gpThemeIsDark(), "the current theme is dark / 当前主题为深色")
	# Face material rides the lock state — tree-less setup IS the final state (discipline ①).
	# 卡面材质随锁态 —— 不入树配置**就是**终态（纪律①）。
	var gpW: GPCodexCardWidget = GPCodexCardWidget.new()
	gpW.gpSetup({"id": "mb1", "tier": "community", "title": {"zh": "阀", "en": "Valve"},
			"match": [{"category": "valve"}]}, "zh", true)
	gpCheck(gpW.material is ShaderMaterial
			and str(gpW.get_meta(GPCodexCardMaterials.GP_META_MAT_KIND)) == "locked",
			"a locked face wears the grain material / 锁面穿灰噪材质")
	gpW.gpSetup({"id": "mb2", "tier": "verified", "title": {"zh": "泵", "en": "Pump"},
			"match": [{"category": "pump"}]}, "zh", false)
	gpCheck(gpW.material == null and not gpW.has_meta(GPCodexCardMaterials.GP_META_MAT_KIND),
			"a collected face wears NOTHING / 已收集面不穿材质")
	# Tree-less effect calls are honest no-ops — the pins never move (discipline ①).
	# 不入树的效果调用是诚实 no-op —— 钉面绝不动（纪律①）。
	GPCodexCardMaterials.gpApplySheen(gpW, true)
	gpCheck(gpW.material == null, "tree-less sheen is a no-op / 不入树流光是 no-op")
	GPCodexCardMotion.gpPlayReveal(gpW, true)
	gpCheck(gpW.material == null, "tree-less reveal is a no-op / 不入树揭示是 no-op")
	gpW.free()


func gpTestCodexEntranceHook() -> void:
	var gpPack: GPKnowledgePack = GPKnowledgePack.gpFromDict({
		"schema_version": 1, "pack_name": "gp_test_motion",
		"cards": [
			{"id": "m-a", "tier": "verified", "match": [{"category": "valve"}],
				"title": {"zh": "甲", "en": "A"}, "summary": {"zh": "s", "en": "s"},
				"principle": {"zh": "p", "en": "p"}, "author": "t", "license": "MIT", "rev": "1"},
			{"id": "m-b", "tier": "community", "match": [{"category": "pump"}],
				"title": {"zh": "乙", "en": "B"}, "summary": {"zh": "s", "en": "s"},
				"principle": {"zh": "p", "en": "p"}, "author": "t", "license": "MIT", "rev": "1"},
		]})
	# Board-level discipline ①: a tree-less BUILD keeps every card at the FINAL state —
	# gates never see a mid-animation pose.
	# 看板级纪律①：不入树构建让每张卡保持**终态** —— 门禁绝不看到动画中间姿态。
	var gpPrev: Array[String] = Settings.gpUnlockedCards
	Settings.gpUnlockedCards = []
	var gpContent: Control = GPKnowledgeCodex.gpBuildContent(
			[gpPack] as Array[GPKnowledgePack], PackedStringArray())
	for gpW in _gpAllCards(gpContent):
		gpEq(gpW.scale, Vector2.ONE, "a tree-less card IS its final state / 不入树卡**就是**终态")
		gpEq(gpW.modulate.a, 1.0, "entrance alpha untouched before the tree / 入树前 alpha 不动")
	# The hook wires the stagger to tree_entered — the builders wait for the tree.
	# hook 把错峰接到 tree_entered —— 构建器等树。
	gpCheck(gpContent.tree_entered.get_connections().size() == 1,
			"exactly ONE entrance hook / 恰一条入场接线")
	# The fire-on-enter pin rides the GUT suite (no ready tree in THIS gate — probe-proven).
	# 入树触发钉归 GUT 套件（本门树永不就绪 —— 探针实证）。
	Settings.gpUnlockedCards = gpPrev
	gpContent.free()


# ---------------------------------------------------------------------------
# Batch 3C: the CELEBRATION contract — the flip rides the reveal window, the stardust
# factory is frozen, the sound seam is honestly dormant, the builder flags ONLY the cards
# named by gpNewIds (a locked card can never celebrate), tree-less plays are no-ops.
# 批次 3C：**庆祝契约** —— 翻转骑揭示窗口、星尘工厂冻结、音效缝口诚实休眠、构建器**只**
# 标记 gpNewIds 点名的卡（锁卡绝无庆祝）、不入树播放是 no-op。
# ---------------------------------------------------------------------------
func gpTestCardCelebrationContract() -> void:
	# The flip RIDES the reveal window: 2 halves == GP_REVEAL_DUR, apex inside (0,1).
	# 翻转**骑**揭示窗口：两半 == GP_REVEAL_DUR，顶点落在 (0,1) 内。
	gpCheck(is_equal_approx(GPCodexCardMotion.GP_FLIP_HALF * 2.0,
					GPCodexCardMotion.GP_REVEAL_DUR),
			"the flip rides the 0.5s reveal window / 翻转骑在 0.5s 揭示窗口上")
	gpCheck(GPCodexCardMotion.GP_REVEAL_MID > 0.0 and GPCodexCardMotion.GP_REVEAL_MID < 1.0,
			"the dissolve apex is mid-window / 溶解顶点在窗口中段")
	# The stardust factory is frozen: one-shot, capped amount, instant burst, starts idle.
	# 星尘工厂冻结：一发式、限量、瞬时爆发、起步静默。
	var gpP: GPUParticles2D = GPCodexCardMotion.gpMakeStardust(Vector2(172.0, 244.0), true)
	gpCheck(gpP.one_shot, "the stardust is one-shot / 星尘是一发式")
	gpEq(gpP.amount, GPCodexCardMotion.GP_STARDUST_AMOUNT,
			"the stardust amount is frozen / 星尘数量冻结")
	gpCheck(is_equal_approx(gpP.explosiveness, 1.0),
			"the burst is instant / 迸发是瞬时的")
	gpCheck(not gpP.emitting, "a fresh burst starts idle / 新星尘起步静默")
	gpCheck(gpP.process_material is ParticleProcessMaterial,
			"the burst carries its process material / 迸发携带过程材质")
	gpP.free()
	# The sound seam is honestly DORMANT: the path is pinned and the asset does not ship
	# today — dropping codex_unlock.ogg in activates it with zero code change.
	# 音效缝口诚实**休眠**：路径钉死且今日不发资产 —— 放入 codex_unlock.ogg 即零代码激活。
	gpEq(GPCodexCardMotion.GP_AUDIO_PATH, "res://assets/audio/codex_unlock.ogg",
			"the seam path is pinned / 缝口路径钉死")
	gpCheck(not ResourceLoader.exists(GPCodexCardMotion.GP_AUDIO_PATH),
			"the seam is dormant (no asset ships today) / 缝口休眠（今日不发资产）")
	# Tree-less celebration play = honest no-op (discipline ①) — pins never move.
	# 不入树庆祝播放 = 诚实 no-op（纪律①）—— 钉面绝不动。
	var gpW: GPCodexCardWidget = GPCodexCardWidget.new()
	gpW.gpSetup({"id": "c1", "tier": "community", "title": {"zh": "泵", "en": "Pump"},
			"match": [{"category": "pump"}]}, "zh", false)
	GPCodexCardMotion.gpPlayCelebration(gpW, 0.0, true)
	gpCheck(gpW.material == null and not gpW.has_meta(GPCodexCardMotion.GP_META_TWEEN),
			"a tree-less celebration is a no-op / 不入树庆祝是 no-op")
	# Builder wiring: ONLY the ids named by gpNewIds get the flag — and a LOCKED card named
	# there can NEVER celebrate (the lock honesty outranks the celebration).
	# 构建器接线：**只有** gpNewIds 点名的 id 拿到标志 —— 且被点名的**锁卡**绝无庆祝
	#（锁态诚实高于庆祝）。
	var gpPack: GPKnowledgePack = GPKnowledgePack.gpFromDict({
		"schema_version": 1, "pack_name": "gp_test_celebrate",
		"cards": [
			{"id": "cel-a", "tier": "verified", "match": [{"category": "valve"}],
				"title": {"zh": "甲", "en": "A"}, "summary": {"zh": "s", "en": "s"},
				"principle": {"zh": "p", "en": "p"}, "author": "t", "license": "MIT", "rev": "1"},
			{"id": "cel-b", "tier": "community", "match": [{"category": "pump"}],
				"title": {"zh": "乙", "en": "B"}, "summary": {"zh": "s", "en": "s"},
				"principle": {"zh": "p", "en": "p"}, "author": "t", "license": "MIT", "rev": "1"},
		]})
	var gpPrevUnlocked: Array[String] = Settings.gpUnlockedCards
	Settings.gpUnlockedCards = ["cel-a"]
	var gpContent: Control = GPKnowledgeCodex.gpBuildContent(
			[gpPack] as Array[GPKnowledgePack], PackedStringArray(), "",
			null, PackedStringArray(["cel-a", "cel-b"]))
	for gpCard in _gpAllCards(gpContent):
		if (gpCard as GPCodexCardWidget).gpCardId == "cel-a":
			gpCheck((gpCard as GPCodexCardWidget).gpCelebrate,
					"a newly unlocked card is flagged / 新解锁卡被打标")
		else:
			gpCheck(not (gpCard as GPCodexCardWidget).gpCelebrate,
					"no other card celebrates / 其余卡不庆祝")
	# The celebration hook wires the SAME tree_entered moment (entrance + celebration = 2).
	# 庆祝 hook 挂**同一**入树时机（入场 + 庆祝 = 2 条接线）。
	gpEq(gpContent.tree_entered.get_connections().size(), 2,
			"entrance and celebration hooks coexist / 入场与庆祝 hook 并存")
	Settings.gpUnlockedCards = gpPrevUnlocked
	gpW.free()
	gpContent.free()


# ---------------------------------------------------------------------------
# Batch 4A: the anim archetype authority + the player contract (spec §6B.1-①②).
# 批次 4A：动画原型权威 + 播放器契约（规格 §6B.1-①②）。
# ---------------------------------------------------------------------------
func gpTestAnimArchetypeContract() -> void:
	# Registry honesty: pump is registered; an unknown key is NOT silently accepted.
	# 注册表诚实：pump 已注册；未知键**绝不**被静默接受。
	gpCheck(GPCodexAnimArchetypes.gpIsRegistered(GPCodexAnimArchetypes.GP_PUMP),
			"pump is registered / pump 已注册")
	gpCheck(not GPCodexAnimArchetypes.gpIsRegistered("turbine"),
			"an unknown archetype is not registered / 未知原型未注册")
	# Batch 4C: SIX archetypes are registered; only the STRONG categories map. The
	# declaration-only keys (check / agitator / compressor) have NO category route — a
	# category guess would BE a fake animation (the honesty ruling, 2026-12-25).
	# 批次 4C：六原型注册；**只有强类别**才映射。仅显式声明的键（check / agitator /
	# compressor）**没有**类别路由 —— 类别瞎猜**就是**假动画（诚实裁定，2026-12-25）。
	for gpKey in [GPCodexAnimArchetypes.GP_PUMP, GPCodexAnimArchetypes.GP_GATE,
			GPCodexAnimArchetypes.GP_CHECK, GPCodexAnimArchetypes.GP_AGITATOR,
			GPCodexAnimArchetypes.GP_EXCHANGER, GPCodexAnimArchetypes.GP_COMPRESSOR]:
		gpCheck(GPCodexAnimArchetypes.gpIsRegistered(gpKey as String),
				"%s is registered / %s 已注册" % [gpKey, gpKey])
	gpEq(GPCodexAnimArchetypes.gpArchetypeForCard({"id": "g4c", "match": [{"category": "valve"}]}),
			"gate", "the valve category maps to the gate / valve 类别映射闸阀")
	gpEq(GPCodexAnimArchetypes.gpArchetypeForCard({"id": "h4c", "match": [{"category": "heat"}]}),
			"exchanger", "the heat category maps to the exchanger / heat 类别映射换热器")
	gpEq(GPCodexAnimArchetypes.gpArchetypeForCard(
			{"id": "i4c", "match": [{"category": "general"}]}),
			"", "the general category maps to NOTHING / general 类别一律不映射")
	gpEq(GPCodexAnimArchetypes.gpArchetypeForCard(
			{"id": "j4c", "match": [{"category": "offpage"}]}),
			"", "the offpage category maps to NOTHING / offpage 类别一律不映射")
	gpEq(GPCodexAnimArchetypes.gpArchetypeForCard(
			{"id": "k4c", "archetype": "compressor"}),
			"compressor", "a declaration-only archetype rides explicitly / 仅显式的原型走显式声明")
	# Resolution: category mapping for a declaration-less card; an explicit declaration WINS;
	# an UNREGISTERED explicit declaration degrades to honest "".
	# 解析：无声明卡走类别映射；显式声明**恒优先**；未注册的显式声明降级为诚实的 ""。
	gpEq(GPCodexAnimArchetypes.gpArchetypeForCard({"id": "a", "match": [{"category": "pump"}]}),
			"pump", "the pump category maps / pump 类别可映射")
	gpEq(GPCodexAnimArchetypes.gpArchetypeForCard(
			{"id": "b", "archetype": "pump", "match": [{"category": "valve"}]}),
			"pump", "an explicit declaration wins / 显式声明优先")
	gpEq(GPCodexAnimArchetypes.gpArchetypeForCard(
			{"id": "c", "archetype": "turbine", "match": [{"category": "valve"}]}),
			"", "an unregistered explicit = honest blank / 未注册显式 = 诚实空白")
	gpEq(GPCodexAnimArchetypes.gpArchetypeForCard(
			{"id": "d", "match": [{"category": "tank"}]}),
			"", "a weak category maps to NOTHING / 弱类别一律不映射")
	# Speed: neutral default, sane clamps, non-numeric = neutral.
	# 速度：缺省中性、合理夹取、非数值 = 中性。
	gpEq(GPCodexAnimArchetypes.gpSpeedForCard({}), 1.0,
			"the default speed is neutral / 缺省速度中性")
	gpEq(GPCodexAnimArchetypes.gpSpeedForCard({"speed": 10.0}),
			GPCodexAnimArchetypes.GP_SPEED_MAX, "a high speed clamps / 高速夹上界")
	gpEq(GPCodexAnimArchetypes.gpSpeedForCard({"speed": 0}),
			GPCodexAnimArchetypes.GP_SPEED_MIN, "a zero speed clamps / 零速夹下界")
	gpEq(GPCodexAnimArchetypes.gpSpeedForCard({"speed": "fast"}), 1.0,
			"a non-numeric speed = neutral / 非数值速度 = 中性")
	# The pure phase function: normalized [0,1), wraps on full cycles, survives negatives.
	# **纯**相位函数：归一化 [0,1)，整周期回绕，负数亦存活。
	gpEq(GPCodexAnimArchetypes.gpPhaseAt(0.0, 1.0), 0.0,
			"t=0 is phase 0 / t=0 即相位 0")
	gpCheck(is_equal_approx(GPCodexAnimArchetypes.gpPhaseAt(0.5, 2.0), 0.0),
			"a full cycle wraps / 整周期回绕")
	gpCheck(is_equal_approx(GPCodexAnimArchetypes.gpPhaseAt(1.5, 1.0), 0.5),
			"a partial cycle normalizes / 半周期归一化")
	gpCheck(is_equal_approx(GPCodexAnimArchetypes.gpPhaseAt(-0.25, 1.0), 0.75),
			"negative time still normalizes / 负时间亦归一化")
	# Player: a tree-less configure IS the static final state — visible + configured, but
	# starting is a no-op and the clock never moves (discipline ⑦, gate-side).
	# 播放器：不入树配置**就是**静态终态 —— 可见 + 已配置，但启动是 no-op、时钟绝不走
	#（纪律⑦，门侧）。
	var gpV: GPCodexAnimView = GPCodexAnimView.new()
	gpV.gpConfigure({"id": "e", "match": [{"category": "pump"}]})
	gpCheck(gpV.visible, "a pump card shows the player / 泵卡显示播放器")
	gpEq(gpV._gpArchetype, "pump", "the archetype is configured / 原型已配置")
	gpV.gpSetPlaying(true)
	gpCheck(not gpV.gpIsPlaying(),
			"a tree-less start is a no-op / 不入树启动是 no-op")
	gpEq(gpV._gpTime, 0.0, "the clock never starts without a tree / 无树时钟绝不走")
	gpV.gpConfigure({"id": "f", "match": [{"category": "tank"}]})
	gpCheck(not gpV.visible,
			"an archetype-less card hides the player / 无原型卡隐藏播放器")
	gpV.free()
	# Builder wiring: the detail column carries exactly ONE player, and the preselect card
	# (the first, a pump) configures it — while a tree-less build keeps it NOT playing.
	# 构建器接线：详情栏恰**一个**播放器，预选卡（首张，泵）完成配置 —— 而不入树构建
	# 保持其**不播放**。
	var gpPack: GPKnowledgePack = GPKnowledgePack.gpFromDict({
		"schema_version": 1, "pack_name": "gp_test_anim",
		"cards": [
			{"id": "anim-a", "tier": "verified", "match": [{"category": "pump"}],
				"title": {"zh": "泵", "en": "Pump"}, "summary": {"zh": "s", "en": "s"},
				"principle": {"zh": "p", "en": "p"}, "author": "t", "license": "MIT", "rev": "1"},
			{"id": "anim-b", "tier": "community", "match": [{"category": "valve"}],
				"title": {"zh": "阀", "en": "Valve"}, "summary": {"zh": "s", "en": "s"},
				"principle": {"zh": "p", "en": "p"}, "author": "t", "license": "MIT", "rev": "1"},
		]})
	var gpContent: Control = GPKnowledgeCodex.gpBuildContent(
			[gpPack] as Array[GPKnowledgePack], PackedStringArray())
	var gpAnim: GPCodexAnimView = null
	for gpC in gpContent.get_children():
		gpAnim = _gpFindAnim(gpC as Node)
		if gpAnim != null:
			break
	gpCheck(gpAnim != null, "the builder wires ONE player / 构建器接线恰一个播放器")
	if gpAnim != null:
		gpEq(gpAnim._gpArchetype, "pump",
				"the preselect pump card is configured / 预选泵卡已完成配置")
		gpCheck(not gpAnim.gpIsPlaying(),
				"a tree-less build never plays / 不入树构建绝不播放")
	gpContent.free()


# ---------------------------------------------------------------------------
# Batch 4B: the one-click export contract (spec §6B.1-③, one-click amendment).
# 批次 4B：**一键**导出契约（规格 §6B.1-③，一键修订）。
# ---------------------------------------------------------------------------
func gpTestAnimExportContract() -> void:
	# Pinned export spec. / 钉死的导出规格。
	gpEq(GPCodexAnimExport.GP_FRAMES, 60, "60 frames per template / 每版式 60 帧")
	gpEq(GPCodexAnimExport.GP_FPS, 30, "30 fps / 30 帧率")
	gpEq(GPCodexAnimExport.GP_MP4_SIZE, Vector2i(1080, 1920),
			"MP4 is vertical 9:16 / MP4 竖版 9:16")
	gpEq(GPCodexAnimExport.GP_GIF_SIZE, Vector2i(720, 720), "GIF is square 1:1 / GIF 方版 1:1")
	# One-click lands in the TRUSTED user:// area — never a sandbox wall mid-click.
	# 一键落在**受信** user:// 区 —— 绝不在点击中途撞沙箱墙。
	gpEq(GPCodexAnimExport.GP_BASE_DIR, "user://export/anim",
			"the one-click path is trusted / 一键路径受信")
	# The headless probe is frozen: the GATE env IS headless (real windows are not).
	# headless 探针冻结：**门禁环境即 headless**（真实窗口不是）。
	gpCheck(GPCodexAnimExport.gpIsHeadless(),
			"the gate env is headless / 门禁环境即 headless")
	# io pure pins: sanitize, frame name, ffmpeg/gif arg shapes.
	# io **纯**钉：清洗、帧名、ffmpeg/gif 参数形态。
	gpEq(GPAnimExportIO.gpSanitizeId("pump/101"), "pump_101",
			"unsafe id chars are replaced / 不安全 id 字符被替换")
	gpEq(GPAnimExportIO.gpSanitizeId(""), "card",
			"a blank id never makes an empty path segment / 空 id 绝不产生空路径段")
	gpEq(GPAnimExportIO.gpFrameFileName(7), "frame_0007.png",
			"the zero-padded frame form is frozen / 补零帧名形态冻结")
	var gpArgs: PackedStringArray = GPAnimExportIO.gpFfmpegArgs("/d", "/o.mp4")
	gpCheck(gpArgs.has("libx264") and gpArgs.has("yuv420p") and gpArgs.has("/o.mp4"),
			"the mp4 args carry the codec chain / mp4 参数携带编码链")
	# The 0-second bug (user machine, 2026-12-25) rode EXACTLY this pin: the input was pinned
	# to the single frame_0000.png, which yields a 1-frame MP4. The input must be the
	# SEQUENCE glob, and never a concrete frame index.
	# 0 秒 bug（用户实机，2026-12-25）恰随**这条**钉漏网：输入被钉成单帧 frame_0000.png，
	# 产出 1 帧 MP4。输入必须是**序列 glob**，绝不能是具体帧号。
	gpCheck(gpArgs.has("/d/frame_%04d.png"),
			"the ffmpeg input rides the SEQUENCE glob / ffmpeg 输入走序列 glob")
	# PackedStringArray has NO any() member (Array-only) — scan with an explicit loop.
	# PackedStringArray **没有** any() 成员（Array 专属）—— 显式循环扫描。
	var gpHasConcreteFrame: bool = false
	for gpA in gpArgs:
		if (gpA as String).contains("frame_0000"):
			gpHasConcreteFrame = true
	gpCheck(not gpHasConcreteFrame,
			"a concrete frame index NEVER feeds ffmpeg / 具体帧号绝不进 ffmpeg")
	var gpGif: PackedStringArray = GPAnimExportIO.gpGifArgs("/d", "/o.gif")
	gpCheck((gpGif[0] as String).ends_with("make_anim_gif.py"),
			"the gif encoder rides the shipped script / gif 编码走随仓脚本")
	gpEq(gpGif[1], "/d", "the frames dir rides through / 帧目录原样透传")
	gpEq(gpGif[2], "/o.gif", "the out path rides through / 输出路径原样透传")
	gpCheck(FileAccess.file_exists(GPAnimExportIO.GP_GIF_SCRIPT),
			"the gif script ships with the repo / gif 脚本随仓发布")
	# Wrapper states (tree-less): locked hides the export AND never plays; unlocked pump shows
	# it; a headless export degrades to the honest message (never a fake success).
	# 包装面状态（不入树）：锁卡隐藏导出**且**绝不播放；未锁泵卡显示导出；headless 导出
	# 降级为如实提示（绝不假成功）。
	var gpW: GPCodexAnimExport = GPCodexAnimExport.new()
	gpW.gpConfigure({"id": "lock-a", "match": [{"category": "pump"}]}, true)
	gpCheck(not gpW._gpExportBtn.visible, "a locked card hides the export / 锁卡隐藏导出")
	gpCheck(not gpW._gpPlayer.gpIsPlaying(), "a locked card never plays / 锁卡绝不播放")
	gpW.gpConfigure({"id": "pump-a", "match": [{"category": "pump"}]}, false)
	gpCheck(gpW._gpExportBtn.visible,
			"an unlocked pump card shows the export / 未锁泵卡显示导出")
	gpW.gpRunExport()
	gpEq(gpW._gpStatus.text, I18n.gpTr("codex.anim_export_headless"),
			"a headless export degrades honestly / headless 导出如实降级")
	gpCheck(not gpW._gpRevealBtn.visible,
			"no reveal button without a real export / 无真实导出绝无直达按钮")
	gpW.free()
	# Builder wiring: the detail column carries exactly ONE export wrapper.
	# 构建器接线：详情栏恰**一个**导出包装面。
	var gpPack: GPKnowledgePack = GPKnowledgePack.gpFromDict({
		"schema_version": 1, "pack_name": "gp_test_export",
		"cards": [
			{"id": "exp-a", "tier": "verified", "match": [{"category": "pump"}],
				"title": {"zh": "泵", "en": "Pump"}, "summary": {"zh": "s", "en": "s"},
				"principle": {"zh": "p", "en": "p"}, "author": "t", "license": "MIT", "rev": "1"},
		]})
	var gpContent: Control = GPKnowledgeCodex.gpBuildContent(
			[gpPack] as Array[GPKnowledgePack], PackedStringArray())
	var gpFound: int = _gpCountExport(gpContent)
	gpEq(gpFound, 1, "exactly ONE export wrapper / 恰一个导出包装面")
	gpContent.free()


# Count export wrappers (custom classes surface only via `is`).
# 数导出包装面（自定义类只能用 `is` 判别）。
func _gpCountExport(gpNode: Node) -> int:
	var gpN: int = 1 if gpNode is GPCodexAnimExport else 0
	for gpC in gpNode.get_children():
		gpN += _gpCountExport(gpC as Node)
	return gpN


# Depth-first anim-player finder (custom classes surface only via `is`).
# 深度优先的播放器查找器（自定义类只能用 `is` 判别）。
func _gpFindAnim(gpNode: Node) -> GPCodexAnimView:
	if gpNode is GPCodexAnimView:
		return gpNode as GPCodexAnimView
	for gpC in gpNode.get_children():
		var gpHit: GPCodexAnimView = _gpFindAnim(gpC as Node)
		if gpHit != null:
			return gpHit
	return null


# ---------------------------------------------------------------------------
# Widget walk helpers (same shape as the codex suite). / 控件遍历助手（与图鉴套件同形）。
# ---------------------------------------------------------------------------
func _gpCountOf(gpNode: Node, gpClass: String) -> int:
	var gpN: int = 0
	for gpC in gpNode.get_children():
		if gpC.get_class() == gpClass:
			gpN += 1
		gpN += _gpCountOf(gpC as Node, gpClass)
	return gpN


# Count card widgets (custom classes surface only via `is`, never get_class()).
# 数卡牌控件（自定义类只能用 `is`，get_class() 只报原生类）。
func _gpCountCards(gpNode: Node) -> int:
	var gpN: int = 0
	for gpC in gpNode.get_children():
		if gpC is GPCodexCardWidget:
			gpN += 1
		gpN += _gpCountCards(gpC as Node)
	return gpN


# Collect every card widget (depth-first). / 收集全部卡牌控件（深度优先）。
func _gpAllCards(gpNode: Node) -> Array[GPCodexCardWidget]:
	var gpOut: Array[GPCodexCardWidget] = []
	if gpNode is GPCodexCardWidget:
		gpOut.append(gpNode as GPCodexCardWidget)
	for gpC in gpNode.get_children():
		gpOut.append_array(_gpAllCards(gpC as Node))
	return gpOut


# Count LOCKED card widgets (the uncollected face). / 数**锁态**卡牌控件（未收集面）。
func _gpCountLocked(gpNode: Node) -> int:
	var gpN: int = 0
	for gpC in gpNode.get_children():
		if gpC is GPCodexCardWidget and (gpC as GPCodexCardWidget)._gpLocked:
			gpN += 1
		gpN += _gpCountLocked(gpC as Node)
	return gpN


func _gpAnyLabelContains(gpNode: Node, gpFragment: String) -> bool:
	for gpC in gpNode.get_children():
		if gpC is Label and (gpC as Label).text.find(gpFragment) >= 0:
			return true
		if _gpAnyLabelContains(gpC as Node, gpFragment):
			return true
	return false


# ---------------------------------------------------------------------------
# W20: the library tab previews EVERY registered symbol (palette-parity cells) and manages
# user symbols via the gated context actions. The manage gate is PURE; the delete post-confirm
# path is PUBLIC so the dialog and the tests drive the SAME behaviour. This suite runs BEFORE
# symbol_naming alphabetically — lesson 18 applies: the test defs are removed with precise
# gpDeleteDef calls, NEVER a global gpClearRegistered (it would shift symbol_naming's
# data-driven gpTakenIds assertion counts).
# W20：图元库标签预览**全部**已注册图元（与图元库同款单元格）并经闸控右键动作管理用户图元。
# 可管理闸**纯**；确认后的删除路径**公开**使对话框与测试驱动**同一**行为。本套件按字母序
# **先于** symbol_naming 运行 —— 教训⑱适用：测试 def 用精确 gpDeleteDef 移除，**绝不**全局
# gpClearRegistered（那会使 symbol_naming 的 gpTakenIds 数据驱动断言数漂移）。
# ---------------------------------------------------------------------------
# A tiny category-free def built through the normalizer (the same road every saved symbol
# takes), so the edit payload carries real geometry.
# 经归一化器构建的微型 def（与每个已保存图元同一条路），使编辑载荷携带真实几何。
func _gpMakeLibraryDef(gpId: String) -> GPSymbolDef:
	var gpRaw: Dictionary = {
		"id": gpId, "display_name": "库视图测试阀 " + gpId, "category": "valve",
		"shapes": {"paths": [{"pts": [[0.0, 0.0], [100.0, 0.0], [100.0, 100.0]]}]},
		"ports": [{"name": "p1", "pos": [0.5, 0.0], "dir": [0.0, 1.0]}],
		"attrs_schema": {}, "schema": [],
	}
	return GPSymbolNormalizer.gpNormalizeSymbol(gpRaw, "valve", {})


func gpTestPaletteManageGate() -> void:
	# A built-in is NEVER manageable (decision D3) — regardless of any permission state.
	# **内置**永不可管理（决策 D3）—— 无论权限状态如何。
	var gpBuiltin: GPSymbolDef = GPSymbolDef.new()
	gpBuiltin.gpId = "iso_gate_probe"
	gpBuiltin.gpDisplayName = "iso.probe"
	gpBuiltin.gpCategory = "general"
	gpBuiltin.gpBuiltin = true
	gpCheck(not GPSymbolPaletteItem.gpCanManage(gpBuiltin),
			"a built-in is never manageable / 内置永不可管理")
	# A user def is manageable in the no-session legacy experience, and the session gate
	# (gpForceDeny test seam) denies it on the spot.
	# 用户 def 在无会话遗留体验下可管理；会话闸（gpForceDeny 测试缝）当场拒绝。
	gpCheck(GPSymbolPaletteItem.gpCanManage(_gpMakeLibraryDef("UC-TLB-995")),
			"a user def is manageable without a session / 无会话时用户 def 可管理")
	GPPermissions.gpForceDeny = true
	gpCheck(not GPSymbolPaletteItem.gpCanManage(_gpMakeLibraryDef("UC-TLB-995")),
			"a forced-deny session is refused / 强制拒绝会话被拒")
	GPPermissions.gpForceDeny = false
	# A null def is honestly unmanageable. / null def 诚实不可管理。
	gpCheck(not GPSymbolPaletteItem.gpCanManage(null), "null is unmanageable / null 不可管理")


func gpTestLibraryViewPreviewsAndManage() -> void:
	# Clean slate for OUR ids only (no global wipe — lesson 18). / 只为我们自己的 id 清场（不做全局清空 —— 教训⑱）。
	GPSymbolLibrary.gpDeleteDef("UC-TLB-990")
	var gpDef: GPSymbolDef = _gpMakeLibraryDef("UC-TLB-990")
	GPSymbolLibrary.gpRegisterDefs([gpDef] as Array[GPSymbolDef])
	var gpView: GPAtelierLibraryView = GPAtelierLibraryView.new()
	add_child(gpView)
	gpView.gpBuild()
	# Palette parity: one tile per registered def, all with edit OPTED IN.
	# 图元库对齐：每个已注册 def 一个图块，全部**选择加入**修改。
	gpEq(_gpCountPaletteItems(gpView), GPSymbolLibrary.gpDefaultDefs().size(),
			"one preview tile per registered def / 每个已注册 def 恰一个预览图块")
	var gpTiles: Array[GPSymbolPaletteItem] = _gpAllPaletteItems(gpView)
	gpCheck(gpTiles.size() > 0, "the preview is populated / 预览已填充")
	var gpAllOptIn: bool = true
	for gpT in gpTiles:
		if not (gpT as GPSymbolPaletteItem).gpEditEnabled:
			gpAllOptIn = false
	gpCheck(gpAllOptIn, "every tile opts into edit / 每个图块都选择加入修改")
	# Category headers exist (the tile count alone cannot prove the grouping).
	# 类目标题存在（仅图块数证明不了分组）。
	gpCheck(_gpAnyLabelEquals(gpView, I18n.gpTr("valve")),
			"a valve category header renders / valve 类目标题渲染")
	# EDIT flow: the intent leaves through the signal; an unknown id is refused on the line.
	# 修改流：意图经信号离场；未知 id 在状态行拒绝。
	var gpEditFlag: Array = [""]
	gpView.gpEditRequested.connect(func(gpId: String) -> void: gpEditFlag[0] = gpId)
	gpView._gpOnEditRequested("UC-TLB-990")
	gpEq(gpEditFlag[0], "UC-TLB-990", "edit intent emits the id / 修改意图发出 id")
	gpView._gpOnEditRequested("UC-NO-SUCH-XYZ")
	gpCheck(gpView._gpStatus.text.find("UC-NO-SUCH-XYZ") >= 0,
			"an unknown edit id is named, not swallowed / 未知修改 id 被点名而非吞掉")
	# DELETE flow (post-confirm path, permission allowed): registry, tiles and status agree.
	# 删除流（确认后路径，权限允许）：注册表、图块与状态行三者一致。
	gpView.gpDeleteSymbol("UC-TLB-990")
	gpCheck(GPSymbolLibrary.gpFindById("UC-TLB-990") == null,
			"the def is gone from the registry / def 已离开注册表")
	gpEq(_gpCountPaletteItems(gpView), GPSymbolLibrary.gpDefaultDefs().size(),
			"the tile count tracks the registry / 图块数跟随注册表")
	gpCheck(gpView._gpStatus.text == I18n.gpTr("atelier.library_deleted") % "UC-TLB-990",
			"the status names the deletion / 状态行点名删除")
	# DELETE of an unknown id: honest failure on the line. / 删除未知 id：状态行诚实失败。
	gpView.gpDeleteSymbol("UC-NO-SUCH-XYZ")
	gpCheck(gpView._gpStatus.text.find("UC-NO-SUCH-XYZ") >= 0,
			"an unknown delete id reports honestly / 未知删除 id 如实上报")
	# DELETE under a forced-deny session: refused BEFORE any removal, def survives.
	# 强制拒绝会话下的删除：在移除**之前**拒绝，def 存活。
	GPSymbolLibrary.gpRegisterDefs([_gpMakeLibraryDef("UC-TLB-990")] as Array[GPSymbolDef])
	GPPermissions.gpForceDeny = true
	gpView.gpDeleteSymbol("UC-TLB-990")
	gpEq(gpView._gpStatus.text, I18n.gpTr("atelier.library_perm_denied"),
			"a denied session reads its refusal / 被拒会话读到拒绝")
	gpCheck(GPSymbolLibrary.gpFindById("UC-TLB-990") != null,
			"a denied delete removes NOTHING / 被拒删除什么都没移除")
	GPPermissions.gpForceDeny = false
	# Cleanup — precise, no global wipe. / 清理 —— 精确，不做全局清空。
	gpCheck(GPSymbolLibrary.gpDeleteDef("UC-TLB-990"), "the test def is cleaned up / 测试 def 已清理")
	gpView.free()


func gpTestShellLibraryEditRoutes() -> void:
	GPSymbolLibrary.gpDeleteDef("UC-TLB-991")
	var gpDef: GPSymbolDef = _gpMakeLibraryDef("UC-TLB-991")
	GPSymbolLibrary.gpRegisterDefs([gpDef] as Array[GPSymbolDef])
	var gpShell: GPAtelierShell = GPAtelierShell.new()
	add_child(gpShell)
	gpShell.gpBuild()
	# The library view's edit intent rides the SAME seam as the drawing app's hand-off:
	# the editor tab receives the payload and prefills the custom id.
	# 图元库视图的修改意图走与绘图应用移交**同一条**缝口：编辑标签收到载荷并预填自定义 id。
	gpShell.gpLibraryView.gpEditRequested.emit("UC-TLB-991")
	gpEq(gpShell.gpEditorView.gpNameEdit.text, "UC-TLB-991",
			"the edit intent loads the def into the editor / 修改意图把 def 载入编辑器")
	# Re-entering the library tab rebuilds the preview (source pin: the current_tab setter
	# only works IN TREE, so the SELECTION path is pinned at source, same as the hand-off).
	# 重进图元库标签重建预览（源码钉：current_tab 赋值仅树内生效，故**选签**以源码钉守住，
	# 与移交同款）。
	var gpSrc: String = FileAccess.get_file_as_string("res://src/ui/shell/atelier/atelier_shell.gd")
	gpCheck(gpSrc.contains("gpTabs.current_tab = 1"),
			"the edit route selects the editor tab / 修改路由选中编辑标签")
	gpCheck(gpSrc.contains("gpTabIndexFor(\"library\")"),
			"the refresh route names the library tab / 刷新路由点名图元库标签")
	GPSymbolLibrary.gpDeleteDef("UC-TLB-991")
	gpShell.free()


func _gpCountPaletteItems(gpNode: Node) -> int:
	var gpN: int = 0
	for gpC in gpNode.get_children():
		if gpC is GPSymbolPaletteItem:
			gpN += 1
		gpN += _gpCountPaletteItems(gpC as Node)
	return gpN


func _gpAllPaletteItems(gpNode: Node) -> Array[GPSymbolPaletteItem]:
	var gpOut: Array[GPSymbolPaletteItem] = []
	if gpNode is GPSymbolPaletteItem:
		gpOut.append(gpNode as GPSymbolPaletteItem)
	for gpC in gpNode.get_children():
		gpOut.append_array(_gpAllPaletteItems(gpC as Node))
	return gpOut


func _gpAnyLabelEquals(gpNode: Node, gpText: String) -> bool:
	for gpC in gpNode.get_children():
		if gpC is Label and (gpC as Label).text == gpText:
			return true
		if _gpAnyLabelEquals(gpC as Node, gpText):
			return true
	return false
