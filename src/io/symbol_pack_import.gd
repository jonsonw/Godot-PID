class_name GPSymbolPackImport
extends RefCounted
# Copyright © 2026 Jonson Wang
# The io half of the symbol import path (ADR-51 D3): read a source file into a validated
# draft, and persist a confirmed pack into user://symbol_packs/. This is the ONLY place the
# import path touches FileAccess — core drafts and the UI dialog both stay file-blind.
# 图元导入路径的 io 半边（ADR-51 D3）：把源文件读成校验过的草稿，把确认后的包落盘到
# user://symbol_packs/。导入路径只有此处碰 FileAccess —— core 草稿与 UI 对话框都不碰文件。
#
# Two accepted source forms / 三种可接受的源文件：
# - .json : a pack produced by tools/make_symbol_pack.py (id empty at draft stage — the
#   naming iron law) or authored by hand.
#   .json：tools/make_symbol_pack.py 产出的包（草稿阶段 id 必空 —— 命名铁律）或手写包。
# - .svg  : a plain drawing; parsed in-app by GPSvgSymbolParser into the same normalized
#   shape spec, with ZERO ports (D3: DXF POINT → ports shipped; SVG → add ports after
#   import) and a default category the dialog lets the user change.
#   .svg：普通图形文件；由 GPSvgSymbolParser 在应用内解析为同一归一化形状规格，
#   端口为 0（D3：DXF POINT → 带端口；SVG → 导入后补端口），类别缺省、对话框可改。
# - .dxf  : a CAD drawing (W18 task 4 skeleton); parsed in-app by GPDxfSymbolParser —
#   modelspace ENTITIES, LINE/CIRCLE/ARC/LWPOLYLINE only (W19: INSERT/ATTDEF/SPLINE,
#   block splitting), ZERO ports (POINT → ports lands W19), default category.
#   .dxf：CAD 图形（W18 任务 4 骨架）；由 GPDxfSymbolParser 应用内解析 —— 仅模型空间
#   ENTITIES 的 LINE/CIRCLE/ARC/LWPOLYLINE（W19：INSERT/ATTDEF/SPLINE、块拆分），
#   端口为 0（POINT → 端口 W19 落地），类别缺省。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# Persisted user pack directory — mirrors GPSymbolPackStore.GP_DIR (the store owns the
# format; this class only writes one file into it).
# 用户包落盘目录 —— 与 GPSymbolPackStore.GP_DIR 同源（存储契约归 store；本类只写一个文件进去）。
const GP_PACK_DIR: String = "user://symbol_packs"


# Read a .json pack or .svg drawing into a validated GPSymbolPackDraft.
# 把 .json 包或 .svg 图形读成校验过的 GPSymbolPackDraft。
# Failure codes: "import.read_failed" (unreadable/empty), "import.unsupported" (suffix),
# "import.parse_failed" (malformed JSON), "svg.*" (parser passthrough), "import.invalid"
# (draft invariant violations — the detail lists them, one per invariant).
# 失败码："import.read_failed"（不可读/为空）、"import.unsupported"（后缀）、
# "import.parse_failed"（JSON 非法）、"svg.*"/"dxf.*"（解析器透传）、"import.invalid"
#（草稿不变量被违——detail 逐条列出）。
static func gpReadSource(gpPath: String) -> GPIOResult:
	var gpText: String = GPFileGateway.gpReadText(gpPath)
	if gpText == "":
		return GPIOResult.gpFailure("import.read_failed", "symbol_import.err_read", gpPath)
	var gpLower: String = gpPath.to_lower()
	if gpLower.ends_with(".svg"):
		return _gpFromSvg(gpText, _gpStem(gpPath))
	if gpLower.ends_with(".dxf"):
		return _gpFromDxf(gpText, _gpStem(gpPath))
	if gpLower.ends_with(".json"):
		return _gpFromJson(gpText)
	# Content sniff for extension-less / disguised files: a leading { routes to the JSON pack
	# reader; everything else stays honestly unsupported (the wizard routes by extension
	# FIRST — this is the io-side last resort, never a security judgement).
	# 无扩展名/伪装文件的内容嗅探：首字符 { 走 JSON 包读取；其余保持诚实拒绝
	#（向导**先**按扩展名路由 —— 此处是 io 侧兜底，绝非安全判断）。
	if gpText.strip_edges().begins_with("{"):
		return _gpFromJson(gpText)
	return GPIOResult.gpFailure("import.unsupported", "symbol_import.err_unsupported", gpPath)


# Persist a CONFIRMED pack (one symbol) under user://symbol_packs/<id>.json. The id is the
# in-app allocated C-rule id — substituted here, never trusted from the source file.
# 把确认后的包（单图元）落盘到 user://symbol_packs/<id>.json。id 是应用内分配的 C 规则
# id —— 在此替换写入，绝不采信源文件里的 id。
# The symbol's default_size is normalized to the [w, h] pair GPSymbolDef.gpFromDict consumes,
# so a scalar hand-written pack cannot crash the loader after a round-trip.
# 图元的 default_size 归一为 GPSymbolDef.gpFromDict 消费的 [w, h] 数对，使手写标量包
# 经一次落盘往返后不再能让载入器崩溃。
static func gpPersist(gpPackDict: Dictionary, gpId: String) -> GPIOResult:
	var gpSyms: Array = gpPackDict.get("symbols", []) as Array
	if gpSyms.is_empty():
		return GPIOResult.gpFailure("import.invalid", "symbol_import.err_invalid", "pack.symbols")
	var gpOut: Dictionary = gpPackDict.duplicate(true)
	var gpSym: Dictionary = (gpSyms[0] as Dictionary).duplicate(true)
	gpSym["id"] = gpId
	gpSym["default_size"] = _gpSizePair(gpSym.get("default_size", 100.0))
	gpOut["pack_id"] = "user_%s" % gpId
	gpOut["symbols"] = [gpSym]
	var gpPath: String = "%s/%s.json" % [GP_PACK_DIR, gpId]
	if not GPFileGateway.gpWriteText(gpPath, JSON.stringify(gpOut, "", true)):
		return GPIOResult.gpFailure("import.write_failed", "symbol_import.err_write", gpPath)
	return GPIOResult.gpSuccessWith(gpPath, "symbol_import.done")


# Persist a CONFIRMED MULTI-symbol pack (one file, DP-1) under
# user://symbol_packs/user_<first id>.json. Every symbol must ALREADY carry a valid v2 id
# (allocated by GPSymbolNaming in the UI layer) — io never trusts or invents ids, it only
# verifies. Uniqueness within the pack is checked here so a UI bug cannot write a
# double-allocated id silently.
# 把确认后的**多图元**包（单文件，DP-1）落盘到 user://symbol_packs/user_<首 id>.json。
# 每个 symbol 必须**已**携带合法 v2 id（由 UI 层经 GPSymbolNaming 分配）—— io 绝不信任
# 或捏造 id，只做校验。包内 id 唯一性在此把关，UI 侧 bug 不可能把重复分配的 id 静默写盘。
static func gpPersistMulti(gpPackDict: Dictionary) -> GPIOResult:
	var gpSyms: Array = gpPackDict.get("symbols", []) as Array
	if gpSyms.is_empty():
		return GPIOResult.gpFailure("import.invalid", "symbol_import.err_invalid", "pack.symbols")
	var gpOut: Dictionary = gpPackDict.duplicate(true)
	var gpSeen: Dictionary = {}
	var gpClean: Array = []
	for gpV in gpSyms:
		var gpSym: Dictionary = (gpV as Dictionary).duplicate(true)
		var gpSymId: String = str(gpSym.get("id", ""))
		if not GPSymbolNaming.gpIsValid(gpSymId):
			return GPIOResult.gpFailure("import.invalid", "symbol_import.err_invalid",
				"symbol.id:" + gpSymId)
		if gpSeen.has(gpSymId):
			return GPIOResult.gpFailure("import.invalid", "symbol_import.err_invalid",
				"symbol.id.duplicate:" + gpSymId)
		gpSeen[gpSymId] = true
		gpSym["default_size"] = _gpSizePair(gpSym.get("default_size", 100.0))
		gpClean.append(gpSym)
	var gpPackId: String = "user_%s" % str((gpClean[0] as Dictionary).get("id"))
	gpOut["pack_id"] = gpPackId
	gpOut["symbols"] = gpClean
	var gpPath: String = "%s/%s.json" % [GP_PACK_DIR, gpPackId]
	if not GPFileGateway.gpWriteText(gpPath, JSON.stringify(gpOut, "", true)):
		return GPIOResult.gpFailure("import.write_failed", "symbol_import.err_write", gpPath)
	return GPIOResult.gpSuccessWith(gpPath, "symbol_import.done")


# ---------------------------------------------------------------------------
# Internals / 内部
# ---------------------------------------------------------------------------

static func _gpFromSvg(gpText: String, gpStemName: String) -> GPIOResult:
	var gpParsed: GPIOResult = GPSvgSymbolParser.gpParse(gpText, 100.0)
	if not gpParsed.gpIsOk():
		# Parser codes/keys pass through unchanged: the dialog and the status line already
		# know how to render them.
		# 解析器的码/键原样透传：对话框与状态行本就会渲染它们。
		return GPIOResult.gpFailure(gpParsed.gpCode, gpParsed.gpMessageKey, gpParsed.gpDetail)
	# One-symbol pack shape, mirroring the CLI contract (empty id, one shape, zero ports).
	# 单图元包结构，镜像 CLI 契约（id 空、单一形状、零端口）。
	var gpPack: Dictionary = {
		"name": gpStemName,
		"symbols": [{
			"id": "",
			"display_name": gpStemName,
			"category": "general",
			"default_size": [100.0, 100.0],
			"shape": gpParsed.gpPayload,
			"ports": [],
			"schema": {"version": 1, "fields": []},
		}],
	}
	return _gpDraftResult(gpPack)


# DXF source: a LIBRARY DXF (named BLOCKs, modelspace INSERTs) splits into one symbol per
# block via GPDxfSymbolParser.gpParseBlocks; a plain drawing (no usable blocks) falls back to
# the modelspace single-symbol parse. Both wrap with the same CLI contract as the SVG path
# (empty id, zero ports, default category). Honest skip counts from the block expander ride
# the result detail (never into the persisted pack dict).
# DXF 源：**图元库型** DXF（命名块 + 模型空间 INSERT 引用）经 gpParseBlocks 每块拆一个
# symbol；普通图纸（无可用块）回退模型空间单 symbol 解析。两者均按与 SVG 路径相同的 CLI 契约
# 包装（id 空、零端口、类别缺省）。块展开的诚实跳过计数随结果 detail 返回（绝不进持久化包）。
static func _gpFromDxf(gpText: String, gpStemName: String) -> GPIOResult:
	# Route priority — MODELSPACE FIRST (2026-12-18 inversion, user file PID_TL_2-2.dxf):
	# a drawing whose modelspace carries DIRECT drawable entities (LINE/ARC/CIRCLE/
	# LWPOLYLINE/ELLIPSE) is ONE symbol of that geometry. Leftover named blocks (junk a CAD
	# template leaves behind — e.g. a 3-line terminator arrow in an unused block) must NOT
	# hijack the import. Block split applies ONLY when the modelspace has no drawable direct
	# entity at all (library style: modelspace = pure INSERT references).
	# 路由优先级 —— **模型空间优先**（2026-12-18 反转，用户文件 PID_TL_2-2.dxf 实测）：
	# 模型空间含**直接**可绘制实体（LINE/ARC/CIRCLE/LWPOLYLINE/ELLIPSE）的图纸整图就是
	# **一个**图元。残留命名块（CAD 模板遗留垃圾 —— 如弃用块里的三线终止箭头）不得劫持导入。
	# 仅当模型空间完全没有可绘制直画实体（图元库形态：模型空间 = 纯 INSERT 引用）才走块拆分。
	var gpParsed: GPIOResult = GPDxfSymbolParser.gpParse(gpText, 100.0)
	if gpParsed.gpIsOk():
		# W20 0A: the payload carries top-level "attrs" (ATTDEF metadata) — they map to the
		# symbol's schema fields (same normalization/dedupe as the CLI) and NEVER persist
		# inside the shape dict.
		# W20 0A：载荷顶层携带 "attrs"（ATTDEF 元数据）—— 映射为图元的 schema 字段
		#（与 CLI 同一归一化/去重），绝不持久化进形状字典。
		var gpPayload: Dictionary = gpParsed.gpPayload as Dictionary
		var gpShape: Dictionary = gpPayload.duplicate(true)
		var gpAttrs: Array = gpShape.get("attrs", []) as Array
		gpShape.erase("attrs")
		return _gpDraftResult({
			"name": gpStemName,
			"symbols": [{
				"id": "",
				"display_name": gpStemName,
				"category": "general",
				"default_size": [100.0, 100.0],
				"shape": gpShape,
				"ports": [],
				"schema": GPDxfEntities.gpSchemaFromAttrs(gpAttrs),
			}],
		})
	var gpBlocks: GPIOResult = GPDxfSymbolParser.gpParseBlocks(gpText, 100.0)
	if not gpBlocks.gpIsOk():
		# Both paths honestly failed: surface the more specific block-split verdict when
		# named blocks exist but none is drawable ("dxf.no_geometry"); otherwise the
		# modelspace verdict ("dxf.parse_failed" / "dxf.no_geometry") stands.
		# 两路都诚实失败：有命名块但无一可绘制时呈现块拆分的更具体判定（"dxf.no_geometry"）；
		# 其余以模型空间判定（"dxf.parse_failed" / "dxf.no_geometry"）为准。
		if str(gpBlocks.gpCode) == "dxf.no_geometry":
			return GPIOResult.gpFailure(gpBlocks.gpCode, gpBlocks.gpMessageKey, gpBlocks.gpDetail)
		return GPIOResult.gpFailure(gpParsed.gpCode, gpParsed.gpMessageKey, gpParsed.gpDetail)
	var gpPayload: Dictionary = gpBlocks.gpPayload as Dictionary
	var gpSyms: Array = []
	for gpEntry in gpPayload.get("symbols", []) as Array:
		var gpE: Dictionary = gpEntry as Dictionary
		# W20 0A: per-block ATTDEF metadata -> that symbol's schema fields (CLI parity).
		# W20 0A：逐块 ATTDEF 元数据 -> 该图元的 schema 字段（与 CLI 一致）。
		gpSyms.append({
			"id": "",
			"display_name": str(gpE.get("name")),
			"category": "general",
			"default_size": [100.0, 100.0],
			"shape": gpE.get("shape"),
			"ports": [],
			"schema": GPDxfEntities.gpSchemaFromAttrs(gpE.get("attrs", []) as Array),
		})
	var gpRes: GPIOResult
	if (gpSyms as Array).size() == 1:
		gpRes = _gpDraftResult({"name": gpStemName, "symbols": gpSyms})
	else:
		# Library split: a MULTI-symbol pack rides gpFromMultiDict — the exactly-1 store
		# rule does not apply to this transient batch carrier; the wizard's contact sheet
		# re-validates each row and marks weak rows red (never a dead end, DP-2 spirit).
		# 图元库拆分：多 symbol 包走 gpFromMultiDict —— 「恰好 1 个」的存储契约不适用于
		# 此瞬态批量载体；向导联系表逐行重校验、弱行标红（绝不死路，DP-2 精神）。
		gpRes = GPIOResult.gpSuccessWith(
				GPSymbolPackDraft.gpFromMultiDict({"name": gpStemName, "symbols": gpSyms}),
				"symbol_import.loaded")
	if gpRes.gpIsOk():
		var gpSkips: Dictionary = gpPayload.get("skips", {}) as Dictionary
		var gpTotal: int = int(gpSkips.get("nonuniform", 0)) + int(gpSkips.get("missing", 0)) \
			+ int(gpSkips.get("arrayed", 0))
		if gpTotal > 0:
			gpRes.gpDetail = "skips:%d" % gpTotal
	return gpRes


static func _gpFromJson(gpText: String) -> GPIOResult:
	# JSON.new().parse() reports failure as a return code WITHOUT the engine-level error
	# spam JSON.parse_string prints for malformed input — rejected files keep the gate log
	# quiet. / JSON.new().parse() 以返回码呈报失败，不像 JSON.parse_string 对畸形输入那样
	# 打印引擎级错误刷屏 —— 拒收文件时门禁日志保持安静。
	var gpJsonObj: JSON = JSON.new()
	if gpJsonObj.parse(gpText) != OK:
		return GPIOResult.gpFailure("import.parse_failed", "symbol_import.err_parse", "")
	var gpJson: Variant = gpJsonObj.data
	if not (gpJson is Dictionary):
		return GPIOResult.gpFailure("import.parse_failed", "symbol_import.err_parse", "")
	return _gpDraftResult(gpJson as Dictionary)


# Validate and wrap: both source paths converge on the same draft-or-failure tail.
# 校验并包装：两条源路径汇入同一「草稿或失败」尾段。
static func _gpDraftResult(gpPackDict: Dictionary) -> GPIOResult:
	var gpDraft: GPSymbolPackDraft = GPSymbolPackDraft.gpFromDict(gpPackDict)
	if not gpDraft.gpIsValid():
		var gpDetail: String = ""
		for gpErr in gpDraft.gpErrors:
			if gpDetail != "":
				gpDetail += " | "
			gpDetail += gpErr
		return GPIOResult.gpFailure("import.invalid", "symbol_import.err_invalid", gpDetail)
	return GPIOResult.gpSuccessWith(gpDraft, "symbol_import.loaded")


# File stem without directories or the final suffix (display-name seed for SVG imports).
# 去掉目录与末段后缀的文件名主干（SVG 导入的显示名种子）。
static func _gpStem(gpPath: String) -> String:
	var gpBase: String = gpPath.get_file()
	var gpDot: int = gpBase.rfind(".")
	if gpDot > 0:
		gpBase = gpBase.substr(0, gpDot)
	return gpBase


# Normalize a size Variant into the [w, h] float pair. A scalar becomes a square; a malformed
# value falls back to the 100 unit box rather than crashing the pack loader.
# 把尺寸 Variant 归一为 [w, h] 浮点数对。标量变正方形；畸形值回落 100 单位框，
# 绝不让包载入器崩溃。
static func _gpSizePair(gpV: Variant) -> Array:
	if gpV is Array:
		var gpArr: Array = gpV as Array
		if gpArr.size() >= 2 and (gpArr[0] is float or gpArr[0] is int) \
				and (gpArr[1] is float or gpArr[1] is int):
			return [float(gpArr[0]), float(gpArr[1])]
		return [100.0, 100.0]
	if gpV is float or gpV is int:
		var gpS: float = float(gpV)
		return [gpS, gpS]
	return [100.0, 100.0]
