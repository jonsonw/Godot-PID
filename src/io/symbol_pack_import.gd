class_name GPSymbolPackImport
extends RefCounted
# Copyright © 2026 Jonson Wang
# The io half of the symbol import path (ADR-51 D3): read a source file into a validated
# draft, and persist a confirmed pack into user://symbol_packs/. This is the ONLY place the
# import path touches FileAccess — core drafts and the UI dialog both stay file-blind.
# 图元导入路径的 io 半边（ADR-51 D3）：把源文件读成校验过的草稿，把确认后的包落盘到
# user://symbol_packs/。导入路径只有此处碰 FileAccess —— core 草稿与 UI 对话框都不碰文件。
#
# Two accepted source forms / 两种可接受的源文件：
# - .json : a pack produced by tools/make_symbol_pack.py (id empty at draft stage — the
#   naming iron law) or authored by hand.
#   .json：tools/make_symbol_pack.py 产出的包（草稿阶段 id 必空 —— 命名铁律）或手写包。
# - .svg  : a plain drawing; parsed in-app by GPSvgSymbolParser into the same normalized
#   shape spec, with ZERO ports (D3: DXF POINT → ports shipped; SVG → add ports after
#   import) and a default category the dialog lets the user change.
#   .svg：普通图形文件；由 GPSvgSymbolParser 在应用内解析为同一归一化形状规格，
#   端口为 0（D3：DXF POINT → 带端口；SVG → 导入后补端口），类别缺省、对话框可改。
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
# "import.parse_failed"（JSON 非法）、"svg.*"（解析器透传）、"import.invalid"
#（草稿不变量被违——detail 逐条列出）。
static func gpReadSource(gpPath: String) -> GPIOResult:
	var gpText: String = GPFileGateway.gpReadText(gpPath)
	if gpText == "":
		return GPIOResult.gpFailure("import.read_failed", "symbol_import.err_read", gpPath)
	var gpLower: String = gpPath.to_lower()
	if gpLower.ends_with(".svg"):
		return _gpFromSvg(gpText, _gpStem(gpPath))
	if gpLower.ends_with(".json"):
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
