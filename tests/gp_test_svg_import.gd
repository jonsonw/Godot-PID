extends "res://tests/gp_test.gd"
# SVG import core pipeline tests (ADR-51 D2): parser semantics, normalization contract, pack
# draft validation, Python/GDScript parity pins, and core purity (zero autoload).
# SVG 导入 core 管线测试（ADR-51 D2）：解析器语义、归一化契约、包草稿校验、Python/GDScript
# 抽样比对钉与 core 纯度（零 autoload）。

# Copyright © 2026 Jonson Wang

# Parity fixture: tests/fixtures/svg_parity_sample.svg, parsed by BOTH tools/svg_to_gpsym.py
# (authoritative expectations, see the pinned numbers below) and GPSvgSymbolParser (the values
# asserted here). If the fixture changes, re-run:
#   python3 tools/svg_to_gpsym.py <dir-with-fixture> --out /tmp/out.json --size 100
# and re-pin the numbers. Tolerances: python rounds to 3 decimals; sampling counts match.
# 比对夹具：tests/fixtures/svg_parity_sample.svg，同时被 tools/svg_to_gpsym.py（权威期望值，
# 见下方钉住的数字）与 GPSvgSymbolParser 解析（此处断言的值）。夹具变更后须重跑上述命令并
# 重新钉值。容差说明：python 保留 3 位小数；采样段数两侧一致。

const GP_PARITY_FIXTURE: String = "res://tests/fixtures/svg_parity_sample.svg"
# DXF parity fixture shared with gp_test_dxf_parser.gd (W18 task 4 io wiring).
# 与 gp_test_dxf_parser.gd 共用的 DXF parity 夹具（W18 任务 4 io 接线）。
const GP_DXF_FIXTURE: String = "res://tests/fixtures/dxf_parity_sample.dxf"
const GP_DXF_BLOCKS_FIXTURE: String = "res://tests/fixtures/dxf_parity_blocks.dxf"


# Parser basics: a closed path through a translate+scale group survives with correct geometry.
# 解析基础：经 translate+scale 组的闭合路径几何正确存活。
func gpTestParseClosedPathWithTransform() -> void:
	_gpResetCounters()
	var gpSvg: String = """
	<svg xmlns="http://www.w3.org/2000/svg">
	  <g transform="translate(10,20) scale(2)">
	    <path d="M 0 0 L 10 0 L 10 5 Z"/>
	  </g>
	</svg>"""
	var gpRes: GPIOResult = GPSvgSymbolParser.gpParse(gpSvg, 100.0)
	gpCheck(gpRes.gpIsOk(), "parse succeeds")
	var gpShape: Dictionary = gpRes.gpPayload as Dictionary
	var gpPaths: Array = gpShape.get("paths", []) as Array
	gpCheck(gpPaths.size() == 1, "one subpath collected")
	if gpPaths.size() == 1:
		var gpPts: Array = (gpPaths[0] as Dictionary).get("pts", []) as Array
		gpCheck(gpPts.size() == 4, "Z closes back to start (4 pts)")
		# Raw geometry: M(0,0)->(10,20), L(10,0)->(30,20), L(10,5)->(30,30); bbox 20x10
		# -> scale 5, offset (-50,-75); verified against the live parser (probe-confirmed).
		# 原始几何：M(0,0)->(10,20)，L(10,0)->(30,20)，L(10,5)->(30,30)；包围盒 20x10
		# -> 等比 5，偏移 (-50,-75)；与解析器实跑值核对一致。
		var gpFirst: Array = gpPts[0] as Array
		gpApprox(float(gpFirst[0]), 0.0, 1e-3, "transformed x survives translate+scale")
		gpApprox(float(gpFirst[1]), 25.0, 1e-3, "transformed y survives translate+scale")
		var gpSecond: Array = gpPts[1] as Array
		gpApprox(float(gpSecond[0]), 100.0, 1e-3, "long side fills the box")


# Circles stay circles after normalization (never flattened), radius scales uniformly.
# 圆归一化后仍是圆（绝不折线化），半径等比缩放。
func gpTestCircleStaysCircle() -> void:
	_gpResetCounters()
	var gpSvg: String = """
	<svg xmlns="http://www.w3.org/2000/svg">
	  <g transform="translate(10,10) scale(2)"><circle cx="10" cy="5" r="3"/></g>
	</svg>"""
	var gpRes: GPIOResult = GPSvgSymbolParser.gpParse(gpSvg, 100.0)
	gpCheck(gpRes.gpIsOk(), "parse succeeds")
	var gpShape: Dictionary = gpRes.gpPayload as Dictionary
	gpCheck((gpShape.get("paths", []) as Array).is_empty(), "circle emits no polyline path")
	var gpCircles: Array = gpShape.get("circles", []) as Array
	gpCheck(gpCircles.size() == 1, "one circle primitive kept")
	if gpCircles.size() == 1:
		var gpCd: Dictionary = gpCircles[0] as Dictionary
		# Raw: c=(30,20) r=6 -> uniform scale 100/12, centered.
		# 原始：c=(30,20) r=6 -> 等比 100/12，居中。
		var gpS: float = 100.0 / 12.0
		var gpC: Array = gpCd.get("c", [0.0, 0.0]) as Array
		gpApprox(float(gpC[0]), 50.0, 1e-3, "circle center x centered")
		gpApprox(float(gpC[1]), 50.0, 1e-3, "circle center y centered")
		gpApprox(float(gpCd.get("r", 0.0)), 6.0 * gpS, 1e-3, "radius scaled uniformly")


# Relative commands and implicit repetition: "L 10 0 10 5" continues the run.
# 相对命令与隐式重复："L 10 0 10 5" 同命令延续。
func gpTestRelativeAndImplicitRepeat() -> void:
	_gpResetCounters()
	var gpSvg: String = """
	<svg xmlns="http://www.w3.org/2000/svg">
	  <path d="M 5 5 l 10 0 0 10 -10 0 z"/>
	</svg>"""
	var gpRes: GPIOResult = GPSvgSymbolParser.gpParse(gpSvg, 100.0)
	gpCheck(gpRes.gpIsOk(), "parse succeeds")
	var gpShape: Dictionary = gpRes.gpPayload as Dictionary
	var gpPaths: Array = gpShape.get("paths", []) as Array
	gpCheck(gpPaths.size() == 1, "one closed subpath")
	if gpPaths.size() == 1:
		var gpPts: Array = (gpPaths[0] as Dictionary).get("pts", []) as Array
		gpCheck(gpPts.size() == 5, "square: 4 corners + repeated start")
		var gpBBox: Rect2 = _gpPtsBox(gpPts)
		gpApprox(gpBBox.size.x, 100.0, 1e-3, "relative square normalized to full box width")
		gpApprox(gpBBox.size.y, 100.0, 1e-3, "relative commands build the full square")
		gpApprox(gpBBox.position.y, 0.0, 1e-3, "square starts at the box top")


# M mid-path flushes the previous subpath OPEN; Z flushes CLOSED. Two commands -> two paths.
# 路径中段的 M 以开放态冲刷上一子路径；Z 以闭合态冲刷。两条命令 -> 两条路径。
func gpTestSubpathFlushSemantics() -> void:
	_gpResetCounters()
	var gpSvg: String = """
	<svg xmlns="http://www.w3.org/2000/svg">
	  <path d="M 0 0 L 10 10 M 20 0 L 30 10"/>
	</svg>"""
	var gpRes: GPIOResult = GPSvgSymbolParser.gpParse(gpSvg, 200.0)
	var gpShape: Dictionary = gpRes.gpPayload as Dictionary
	var gpPaths: Array = gpShape.get("paths", []) as Array
	gpCheck(gpPaths.size() == 2, "M mid-path starts a second subpath")
	if gpPaths.size() == 2:
		gpCheck(bool((gpPaths[0] as Dictionary).get("closed", true)) == false, "flushed subpath stays open")
	var gpSvg2: String = """
	<svg xmlns="http://www.w3.org/2000/svg">
	  <path d="M 0 0 L 10 0 L 10 10 Z L 20 20"/>
	</svg>"""
	var gpRes2: GPIOResult = GPSvgSymbolParser.gpParse(gpSvg2, 200.0)
	var gpShape2: Dictionary = gpRes2.gpPayload as Dictionary
	var gpPaths2: Array = gpShape2.get("paths", []) as Array
	gpCheck(gpPaths2.size() == 2, "Z completes the subpath; the next command starts a new one")
	if gpPaths2.size() == 2:
		gpCheck(bool((gpPaths2[0] as Dictionary).get("closed", false)) == true, "Z-flushed subpath is closed")


# Bezier sampling: C endpoints exact, interior samples dense; S reflects the last control.
# 贝塞尔采样：C 端点精确、内部采样密集；S 反射上一控制点。
func gpTestBezierSampling() -> void:
	_gpResetCounters()
	var gpSvg: String = """
	<svg xmlns="http://www.w3.org/2000/svg">
	  <path d="M 0 0 C 10 0 20 10 30 10 S 50 20 60 10"/>
	</svg>"""
	var gpRes: GPIOResult = GPSvgSymbolParser.gpParse(gpSvg, 100.0)
	gpCheck(gpRes.gpIsOk(), "parse succeeds")
	var gpShape: Dictionary = gpRes.gpPayload as Dictionary
	var gpPaths: Array = gpShape.get("paths", []) as Array
	gpCheck(gpPaths.size() == 1, "one subpath")
	if gpPaths.size() == 1:
		var gpPts: Array = (gpPaths[0] as Dictionary).get("pts", []) as Array
		# Two curve segments x 12 samples each = 24 pts + implicit start = 25.
		# 两段曲线各 12 采样 = 24 点 + 隐式起点 = 25。
		gpCheck(gpPts.size() == 25, "12 samples per curve segment + start point")


# Arc endpoint parameterization: endpoint lands exactly, sample count matches the Python tool.
# 弧端点参数化：端点精确落位，采样数与 Python 工具一致。
func gpTestArcSampling() -> void:
	_gpResetCounters()
	var gpSvg: String = """
	<svg xmlns="http://www.w3.org/2000/svg">
	  <path d="M 0 0 A 20 20 0 0 1 20 0"/>
	</svg>"""
	var gpRes: GPIOResult = GPSvgSymbolParser.gpParse(gpSvg, 100.0)
	var gpShape: Dictionary = gpRes.gpPayload as Dictionary
	var gpPaths: Array = gpShape.get("paths", []) as Array
	gpCheck(gpPaths.size() == 1, "one subpath")
	if gpPaths.size() == 1:
		var gpPts: Array = (gpPaths[0] as Dictionary).get("pts", []) as Array
		gpCheck(gpPts.size() == 20, "19 arc samples incl. start + M point (Python tool parity)")
		# Sweep 1 with rx=ry: midpoint is the arc apex, must lie BELOW the chord (y-down SVG).
		# sweep=1 且 rx=ry：中点为弧顶，必须位于弦下方（SVG y 向下）。
		var gpMid: Array = gpPts[9] as Array
		gpCheck(float(gpMid[1]) < float(gpPts[0][1]), "sweep-1 arc bulges upward (y-down SVG)")


# Normalization contract: aspect preserved (max side fills the box), content centered.
# 归一化契约：等比缩放（长边撑满框），内容居中。
func gpTestNormalizationCentersAndFits() -> void:
	_gpResetCounters()
	var gpSvg: String = """
	<svg xmlns="http://www.w3.org/2000/svg">
	  <rect x="0" y="0" width="60" height="20"/>
	</svg>"""
	var gpRes: GPIOResult = GPSvgSymbolParser.gpParse(gpSvg, 100.0)
	var gpShape: Dictionary = gpRes.gpPayload as Dictionary
	var gpRects: Array = gpShape.get("rects", []) as Array
	gpCheck(gpRects.size() == 1, "axis-aligned rect stays a rect")
	if gpRects.size() == 1:
		var gpRd: Dictionary = gpRects[0] as Dictionary
		var gpPos: Array = gpRd.get("pos", [0.0, 0.0]) as Array
		var gpSz: Array = gpRd.get("size", [0.0, 0.0]) as Array
		gpApprox(float(gpSz[0]), 100.0, 1e-3, "long side fills the box")
		gpApprox(float(gpSz[1]), 100.0 / 3.0, 1e-3, "aspect preserved")
		gpApprox(float(gpPos[0]), 0.0, 1e-3, "x starts at 0")
		gpApprox(float(gpPos[1]), (100.0 - 100.0 / 3.0) / 2.0, 1e-3, "y centered")


# Malformed / empty input fails with an honest code (never a silent {}).
# 非法/空输入以诚实失败码拒绝（绝不静默返回空）。
func gpTestRejectsMalformedAndEmpty() -> void:
	_gpResetCounters()
	var gpRes: GPIOResult = GPSvgSymbolParser.gpParse("<svg><path d=\"M 0 0\"/></svg>", 100.0)
	gpCheck(gpRes.gpIsOk() == false, "single-point path yields no drawable geometry")
	gpCheck(gpRes.gpCode != "", "failure carries a machine-readable code")
	var gpRes2: GPIOResult = GPSvgSymbolParser.gpParse("not-xml-at-all", 100.0)
	gpCheck(gpRes2.gpIsOk() == false, "garbage input rejected")


# ---------------------------------------------------------------------------
# Python/GDScript parity pins / Python 与 GDScript 抽样比对钉
# ---------------------------------------------------------------------------

# Same fixture, same numbers as tools/svg_to_gpsym.py (re-pin if the fixture changes; see header).
# 同一夹具、与 tools/svg_to_gpsym.py 相同的数字（夹具变更须重钉；见文件头说明）。
func gpTestPythonParityPins() -> void:
	_gpResetCounters()
	var gpFa: FileAccess = FileAccess.open(GP_PARITY_FIXTURE, FileAccess.READ)
	gpCheck(gpFa != null, "parity fixture readable")
	if gpFa == null:
		return
	var gpSvg: String = gpFa.get_as_text()
	gpFa.close()
	var gpRes: GPIOResult = GPSvgSymbolParser.gpParse(gpSvg, 100.0)
	gpCheck(gpRes.gpIsOk(), "fixture parses")
	var gpShape: Dictionary = gpRes.gpPayload as Dictionary
	var gpPaths: Array = gpShape.get("paths", []) as Array
	var gpCircles: Array = gpShape.get("circles", []) as Array
	var gpRects: Array = gpShape.get("rects", []) as Array
	gpCheck(gpPaths.size() == 4, "parity: 4 paths")
	gpCheck(gpCircles.size() == 1, "parity: 1 circle")
	gpCheck(gpRects.size() == 1, "parity: 1 rect")
	if gpPaths.size() == 4:
		var gpP0: Dictionary = gpPaths[0] as Dictionary
		gpCheck(bool(gpP0.get("closed", false)) == true, "parity: path0 closed")
		var gpPts0: Array = gpP0.get("pts", []) as Array
		gpCheck(gpPts0.size() == 5, "parity: path0 has 5 pts")
		if gpPts0.size() == 5:
			var gpA: Array = gpPts0[0] as Array
			gpApprox(float(gpA[0]), 37.952, 2e-3, "parity: path0 first x")
			gpApprox(float(gpA[1]), 45.783, 2e-3, "parity: path0 first y")
		var gpP3: Dictionary = gpPaths[3] as Dictionary
		var gpPts3: Array = gpP3.get("pts", []) as Array
		gpCheck(gpPts3.size() == 20, "parity: arc path has M + 18 samples")
		if gpPts3.size() == 20:
			var gpB: Array = gpPts3[0] as Array
			var gpC: Array = gpPts3[19] as Array
			gpApprox(float(gpB[0]), 19.88, 2e-3, "parity: arc start x")
			gpApprox(float(gpB[1]), 100.0, 2e-3, "parity: arc start y")
			gpApprox(float(gpC[0]), 31.928, 2e-3, "parity: arc end x")
			gpApprox(float(gpC[1]), 100.0, 2e-3, "parity: arc end y")
	if gpCircles.size() == 1:
		var gpCd: Dictionary = gpCircles[0] as Dictionary
		var gpCC: Array = gpCd.get("c", [0.0, 0.0]) as Array
		gpApprox(float(gpCC[0]), 43.976, 2e-3, "parity: circle cx")
		gpApprox(float(gpCC[1]), 3.614, 2e-3, "parity: circle cy")
		gpApprox(float(gpCd.get("r", 0.0)), 3.614, 2e-3, "parity: circle r")
	if gpRects.size() == 1:
		var gpRd: Dictionary = gpRects[0] as Dictionary
		var gpPos: Array = gpRd.get("pos", [0.0, 0.0]) as Array
		var gpSz: Array = gpRd.get("size", [0.0, 0.0]) as Array
		gpApprox(float(gpPos[0]), 31.928, 2e-3, "parity: rect pos x")
		gpApprox(float(gpPos[1]), 21.687, 2e-3, "parity: rect pos y")
		gpApprox(float(gpSz[0]), 12.048, 2e-3, "parity: rect w")
		gpApprox(float(gpSz[1]), 7.229, 2e-3, "parity: rect h")


# ---------------------------------------------------------------------------
# Pack draft validation / 包草稿校验
# ---------------------------------------------------------------------------

# A CLI-shaped pack dict passes with zero errors; accessors expose the fields.
# CLI 形态的包字典零错误通过；访问器暴露各字段。
func gpTestDraftAcceptsCliPack() -> void:
	_gpResetCounters()
	var gpDraft: GPSymbolPackDraft = GPSymbolPackDraft.gpFromDict({
		"name": "VALVE_BALL",
		"symbols": [{
			"id": "",
			"display_name": "Ball Valve",
			"category": "valve",
			"default_size": 12.0,
			"shape": {"paths": [{"pts": [[0.0, 0.0], [100.0, 100.0]], "closed": false}],
				"circles": [{"c": [50.0, 50.0], "r": 21.875}], "rects": []},
			"ports": [
				{"name": "P1", "pos": [0.0, 0.5], "dir": [-1.0, 0.0]},
				{"name": "P2", "pos": [1.0, 0.5], "dir": [1.0, 0.0]},
			],
			"schema": {"version": 1, "fields": [{"key": "SIZE", "label": "Size"}]},
		}],
	})
	gpCheck(gpDraft.gpIsValid(), "CLI-shaped pack validates clean")
	gpCheck(gpDraft.gpErrors.size() == 0, "no validation errors")
	gpCheck(gpDraft.gpDisplayName() == "Ball Valve", "display accessor")
	gpCheck(gpDraft.gpCategory() == "valve", "category accessor")
	gpCheck(absf(gpDraft.gpDefaultSize() - 12.0) < 1e-9, "size accessor")
	gpCheck(gpDraft.gpPorts().size() == 2, "ports accessor")


# Negative cases: every invariant is enforced (id iron law, unit box, geometry non-empty...).
# 反向用例：每条不变量都被执法（id 铁律、单位框、几何非空……）。
func gpTestDraftRejectsViolations() -> void:
	_gpResetCounters()
	# id must be empty at draft stage / 草稿阶段 id 必须为空
	var gpD1: GPSymbolPackDraft = GPSymbolPackDraft.gpFromDict(_gpMiniPack("C0001"))
	gpCheck(gpD1.gpIsValid() == false, "hand-written id rejected (naming iron law)")
	gpCheck(_gpHasErr(gpD1, "symbol.id"), "id violation named")
	# port outside the 0..1 box / 端口越出 0..1 框
	var gpPack: Dictionary = _gpMiniPack("")
	var gpSym: Dictionary = gpPack["symbols"][0] as Dictionary
	gpSym["ports"] = [{"name": "P1", "pos": [1.2, 0.5], "dir": [1.0, 0.0]}]
	var gpD2: GPSymbolPackDraft = GPSymbolPackDraft.gpFromDict(gpPack)
	gpCheck(_gpHasErr(gpD2, "port.pos"), "port outside unit box rejected")
	# empty shape / 空形状
	gpPack = _gpMiniPack("")
	gpSym = gpPack["symbols"][0] as Dictionary
	gpSym["shape"] = {"paths": [], "circles": [], "rects": []}
	var gpD3: GPSymbolPackDraft = GPSymbolPackDraft.gpFromDict(gpPack)
	gpCheck(_gpHasErr(gpD3, "shape.empty"), "empty geometry rejected")
	# category outside the table / 类别不在权威表中（形态合法但成员非法——混合大小写）
	gpPack = _gpMiniPack("")
	gpSym = gpPack["symbols"][0] as Dictionary
	gpSym["category"] = "Valve"
	var gpD4: GPSymbolPackDraft = GPSymbolPackDraft.gpFromDict(gpPack)
	gpCheck(_gpHasErr(gpD4, "symbol.category"), "mixed-case category rejected")
	# size out of range / 尺寸越界
	gpPack = _gpMiniPack("")
	gpSym = gpPack["symbols"][0] as Dictionary
	gpSym["default_size"] = 1000.0
	var gpD5: GPSymbolPackDraft = GPSymbolPackDraft.gpFromDict(gpPack)
	gpCheck(_gpHasErr(gpD5, "symbol.default_size"), "oversized default_size rejected")
	# multiple symbols in one pack / 一个包含多个符号
	gpPack = _gpMiniPack("")
	gpPack["symbols"] = [_gpMiniPack("")["symbols"][0], _gpMiniPack("")["symbols"][0]]
	var gpD6: GPSymbolPackDraft = GPSymbolPackDraft.gpFromDict(gpPack)
	gpCheck(_gpHasErr(gpD6, "pack.symbols"), "multi-symbol pack rejected (store contract)")
	# duplicate port names / 端口重名
	gpPack = _gpMiniPack("")
	gpSym = gpPack["symbols"][0] as Dictionary
	gpSym["ports"] = [
		{"name": "P1", "pos": [0.0, 0.5], "dir": [-1.0, 0.0]},
		{"name": "P1", "pos": [1.0, 0.5], "dir": [1.0, 0.0]},
	]
	var gpD7: GPSymbolPackDraft = GPSymbolPackDraft.gpFromDict(gpPack)
	gpCheck(_gpHasErr(gpD7, "port.name"), "duplicate port name rejected")
	# empty top-level dict / 空顶层字典
	var gpD8: GPSymbolPackDraft = GPSymbolPackDraft.gpFromDict({})
	gpCheck(gpD8.gpIsValid() == false, "empty dict rejected")
	gpCheck(_gpHasErr(gpD8, "pack.empty"), "empty dict error named")


# Core purity钉: parser and draft must never reference autoloads or the io/file layer. Source is
# comment-stripped first — bilingual comments legitimately MENTION the forbidden classes.
# core 纯度钉：解析器与草稿绝不引用 autoload 或 io/文件层。扫描前先剥离注释——双语注释里合法
# 地「提到」这些禁用类。
func gpTestCorePurity() -> void:
	_gpResetCounters()
	var gpForbidden: Array[String] = [
		"I18n", "GPSettings", "GPEventBus", "FileAccess", "DirAccess",
		"get_node(\"/root/", "GPMainWindow", "GPShellHost",
	]
	for gpPath in ["res://src/core/symbol/svg_symbol_parser.gd",
			"res://src/core/symbol/svg_math.gd",
			"res://src/core/symbol/symbol_pack_draft.gd"]:
		var gpFa: FileAccess = FileAccess.open(gpPath, FileAccess.READ)
		gpCheck(gpFa != null, "source readable: " + gpPath.get_file())
		if gpFa == null:
			continue
		var gpSrc: String = gpFa.get_as_text()
		gpFa.close()
		var gpCode: String = _gpStripComments(gpSrc)
		for gpTok in gpForbidden:
			gpCheck(gpCode.find(gpTok) == -1,
					"%s must not reference %s" % [gpPath.get_file(), gpTok])


# ---------------------------------------------------------------------------
# D3: io importer + dialog window pins / D3：io 导入器与对话框窗口准则钉
# ---------------------------------------------------------------------------

# The REAL CLI pack form: default_size as a [w, h] pair, a JSON-null schema, and the extra
# "inferred" key on ports — all three must validate clean (D2 shipped scalar-only; the real
# 20260826 packs exposed the gap at D3 integration).
# 真实 CLI 包形态：default_size 为 [w, h] 数对、JSON null schema、端口携带额外的 "inferred"
# 键 —— 三者都必须零错误通过（D2 只支持标量；真实的 20260826 包在 D3 集成时暴露了缺口）。
func gpTestDraftAcceptsRealCliForm() -> void:
	_gpResetCounters()
	var gpDraft: GPSymbolPackDraft = GPSymbolPackDraft.gpFromDict({
		"name": "AIR_FILTER",
		"symbols": [{
			"id": "",
			"display_name": "Air Filter",
			"category": "general",
			"default_size": [12.0, 12.0],
			"shape": {"paths": [{"pts": [[0.0, 0.0], [100.0, 100.0]], "closed": false}],
				"circles": [{"c": [50.0, 50.0], "r": 20.0}], "rects": []},
			"ports": [
				{"name": "P1", "pos": [0.5, 0.0], "dir": [0.0, -1.0], "inferred": true},
				{"name": "P2", "pos": [0.5, 1.0], "dir": [0.0, 1.0], "inferred": true},
			],
			"schema": null,
		}],
	})
	gpCheck(gpDraft.gpIsValid(), "real CLI pack form validates clean")
	gpCheck(_gpHasErr(gpDraft, "schema") == false, "JSON-null schema counts as absent")
	gpCheck(absf(gpDraft.gpDefaultSize() - 12.0) < 1e-9, "pair size accessor takes the width")
	gpCheck(gpDraft.gpPorts().size() == 2, "extra port keys tolerated")


# Size form coverage: both accepted forms, and every malformed variant rejected.
# 尺寸形态覆盖：两种可接受形态，全部畸形变体被拒。
func gpTestDraftSizeForms() -> void:
	_gpResetCounters()
	# scalar inside range / 区间内标量
	var gpA: GPSymbolPackDraft = GPSymbolPackDraft.gpFromDict(_gpMiniPack(""))
	gpCheck(gpA.gpIsValid(), "scalar size accepted")
	# pair inside range / 区间内数对
	var gpPack: Dictionary = _gpMiniPack("")
	var gpSym: Dictionary = gpPack["symbols"][0] as Dictionary
	gpSym["default_size"] = [12.0, 40.0]
	var gpB: GPSymbolPackDraft = GPSymbolPackDraft.gpFromDict(gpPack)
	gpCheck(gpB.gpIsValid(), "[w, h] pair accepted")
	# malformed variants / 畸形变体
	var gpBad: Array = [[12.0], [12.0, 12.0, 12.0], ["a", "b"], [-5.0, 12.0], "12"]
	for gpV in gpBad:
		var gpP: Dictionary = _gpMiniPack("")
		var gpS: Dictionary = gpP["symbols"][0] as Dictionary
		gpS["default_size"] = gpV
		var gpD: GPSymbolPackDraft = GPSymbolPackDraft.gpFromDict(gpP)
		gpCheck(gpD.gpIsValid() == false, "malformed size rejected: %s" % str(gpV))


# io importer: the parity fixture reads as a valid draft with ZERO ports (D3: SVG arrives
# portless; the dialog says so and points at post-import editing).
# io 导入器：比对夹具读成合法草稿且端口为 0（D3：SVG 无端口到达；对话框如实言明并指向
# 导入后补口）。
func gpTestImportReadsSvg() -> void:
	_gpResetCounters()
	var gpRes: GPIOResult = GPSymbolPackImport.gpReadSource(GP_PARITY_FIXTURE)
	gpCheck(gpRes.gpIsOk(), "svg fixture imports")
	if gpRes.gpIsOk():
		var gpDraft: GPSymbolPackDraft = gpRes.gpPayload as GPSymbolPackDraft
		gpCheck(gpDraft != null and gpDraft.gpIsValid(), "imported draft is valid")
		gpCheck(gpDraft.gpPorts().size() == 0, "svg import carries zero ports (D3)")
		gpCheck(gpDraft.gpShape().is_empty() == false, "shape spec non-empty")
		gpCheck(gpDraft.gpDisplayName() == "svg_parity_sample", "stem becomes the display name")


# io importer: a pack JSON file (written through the file gateway into user://, then cleaned
# up) reads into a valid draft.
# io 导入器：包 JSON 文件（经文件网关写入 user://，随后清理）读成合法草稿。
func gpTestImportReadsPackJson() -> void:
	_gpResetCounters()
	var gpTmp: String = "user://gp_import_pack_test.json"
	var gpPack: Dictionary = _gpMiniPack("")
	gpPack["symbols"][0]["ports"] = [
		{"name": "P1", "pos": [0.0, 0.5], "dir": [-1.0, 0.0]},
		{"name": "P2", "pos": [1.0, 0.5], "dir": [1.0, 0.0]},
	]
	gpCheck(GPFileGateway.gpWriteText(gpTmp, JSON.stringify(gpPack, "", true)),
		"temp pack written")
	var gpRes: GPIOResult = GPSymbolPackImport.gpReadSource(gpTmp)
	gpCheck(gpRes.gpIsOk(), "pack json imports")
	if gpRes.gpIsOk():
		var gpDraft: GPSymbolPackDraft = gpRes.gpPayload as GPSymbolPackDraft
		gpCheck(gpDraft != null and gpDraft.gpIsValid(), "imported pack draft is valid")
		gpCheck(gpDraft.gpPorts().size() == 2, "shipped ports survive the file round-trip")
	gpCheck(GPFileGateway.gpDeleteFile(gpTmp), "temp pack cleaned up")


# io importer: honest failures for missing files, unsupported suffixes and malformed JSON.
# io 导入器：文件缺失、后缀不支持、JSON 非法，全部诚实失败。
func gpTestImportHonestFailures() -> void:
	_gpResetCounters()
	var gpRes: GPIOResult = GPSymbolPackImport.gpReadSource("user://gp_import_does_not_exist.json")
	gpCheck(gpRes.gpFailedWith("import.read_failed"), "missing file -> read_failed")
	# The suffix gate fires only on an EXISTING file (unreadable paths report read_failed first).
	# 后缀闸只对**存在**的文件生效（不可读路径先报 read_failed）。
	var gpWrong: String = "user://gp_import_wrong_suffix.txt"
	gpCheck(GPFileGateway.gpWriteText(gpWrong, "anything"), "wrong-suffix temp written")
	var gpRes2: GPIOResult = GPSymbolPackImport.gpReadSource(gpWrong)
	gpCheck(gpRes2.gpFailedWith("import.unsupported"), "unsupported suffix rejected")
	gpCheck(GPFileGateway.gpDeleteFile(gpWrong), "wrong-suffix temp cleaned up")
	var gpTmp: String = "user://gp_import_bad_test.json"
	gpCheck(GPFileGateway.gpWriteText(gpTmp, "{not-json"), "malformed temp written")
	var gpRes3: GPIOResult = GPSymbolPackImport.gpReadSource(gpTmp)
	gpCheck(gpRes3.gpFailedWith("import.parse_failed"), "malformed json -> parse_failed")
	gpCheck(GPFileGateway.gpDeleteFile(gpTmp), "malformed temp cleaned up")


# Persist round-trip: the allocated id REPLACES the draft's id (never trusted from the
# source), the scalar size lands as a [w, h] pair, and the store reads the file back.
# user:// persists across runs, so the test id is cleared BEFORE and AFTER.
# 落盘往返：分配的 id **替换**草稿 id（绝不采信源文件），标量尺寸落盘为 [w, h] 数对，
# store 能读回该文件。user:// 跨运行持久，故测试 id 前后各清场一次。
func gpTestImportPersistRoundTrip() -> void:
	_gpResetCounters()
	var gpTestId: String = "UC-TEST-990"
	gpCheck(GPSymbolPackStore.gpDelete(gpTestId), "pre-clean the test id")
	var gpPack: Dictionary = _gpMiniPack("UC-TRUST-000")
	var gpRes: GPIOResult = GPSymbolPackImport.gpPersist(gpPack, gpTestId)
	gpCheck(gpRes.gpIsOk(), "persist succeeds")
	var gpFound: GPSymbolPack = null
	for gpP in GPSymbolPackStore.gpReadAll():
		if gpP.gpPackId == "user_%s" % gpTestId:
			gpFound = gpP
	gpCheck(gpFound != null, "store reads the persisted pack back")
	if gpFound != null:
		gpCheck(gpFound.gpSymbols.size() == 1, "one symbol in the pack")
		if gpFound.gpSymbols.size() == 1:
			var gpDef: GPSymbolDef = gpFound.gpSymbols[0] as GPSymbolDef
			gpEq(gpDef.gpId, gpTestId, "allocated id substituted (draft id never trusted)")
			gpEq(gpDef.gpDefaultSize, Vector2(12.0, 12.0), "scalar size lands as [w, h]")
	gpCheck(GPSymbolPackStore.gpDelete(gpTestId), "post-clean the test id")


# Window-rule pins (ADR-48 + the X-key iron law) on the import dialog AND the W18 import
# wizard, source-scanned with comments stripped (the bilingual comments legitimately mention
# the patterns).
# 导入对话框与 W18 导入向导的窗口准则钉（ADR-48 + X 键铁律），剥注释后扫源码
#（双语注释合法提及这些模式）。
func gpTestImportDialogWindowPins() -> void:
	_gpResetCounters()
	for gpPath in ["res://src/ui/dialogs/symbol_import_dialog.gd",
			"res://src/ui/dialogs/import_wizard_dialog.gd"]:
		var gpFa: FileAccess = FileAccess.open(gpPath, FileAccess.READ)
		gpCheck(gpFa != null, "dialog source readable: %s" % gpPath)
		if gpFa == null:
			continue
		var gpCode: String = _gpStripComments(gpFa.get_as_text())
		gpFa.close()
		gpCheck(gpCode.find("close_requested.connect(_gpOnCancel)") != -1,
			"X-key iron law: close_requested wired to cancel (%s)" % gpPath)
		gpCheck(gpCode.find("PRESET_FULL_RECT") != -1, "content root is FULL_RECT (%s)" % gpPath)
		gpCheck(gpCode.find("gpPopupContentFitted") != -1,
			"shown through the one ADR-48 entry (unresizable=false inside) (%s)" % gpPath)
		gpCheck(gpCode.find("unresizable = true") == -1, "never resizable (%s)" % gpPath)


# io purity钉: the importer may use GPFileGateway but never autoloads or UI types.
# io 纯度钉：导入器可用 GPFileGateway，但绝不引用 autoload 或 UI 类型。
func gpTestImportIoPurity() -> void:
	_gpResetCounters()
	var gpFa: FileAccess = FileAccess.open("res://src/io/symbol_pack_import.gd", FileAccess.READ)
	gpCheck(gpFa != null, "importer source readable")
	if gpFa == null:
		return
	var gpCode: String = _gpStripComments(gpFa.get_as_text())
	gpFa.close()
	for gpTok in ["I18n", "GPEventBus", "GPMainWindow", "GPShellHost", "extends Window"]:
		gpCheck(gpCode.find(gpTok) == -1, "importer must not reference %s" % gpTok)


# Route-table purity (W18 T2): the core router stays string-only — no FileAccess, no autoloads,
# no widget types. It must be pinnable without any Window.
# 路由表纯度（W18 T2）：core 路由器保持纯字符串 —— 不碰 FileAccess、不引用 autoload、
# 不引用控件类型。必须可在无任何窗口的情况下钉测。
func gpTestImportRoutesPurity() -> void:
	_gpResetCounters()
	var gpFa: FileAccess = FileAccess.open("res://src/core/service/import_routes.gd",
		FileAccess.READ)
	gpCheck(gpFa != null, "route source readable")
	if gpFa == null:
		return
	var gpCode: String = _gpStripComments(gpFa.get_as_text())
	gpFa.close()
	for gpTok in ["FileAccess", "GPFileGateway", "I18n", "Control", "Window"]:
		gpCheck(gpCode.find(gpTok) == -1, "router must not reference %s" % gpTok)


# W17 D3 acceptance fix (2026-12-10): FileDialog.file_selected carries the picked path
# (1 argument) — connecting it DIRECTLY to queue_free (0 args) makes the engine log a
# signature error on every pick. The three D3-era hosts must all wrap it.
# W17 D3 验收修复（2026-12-10）：FileDialog.file_selected 携带所选路径（1 参）—— 直连
# queue_free（0 参）会让引擎在每次选择时刷签名错误。D3 的三个宿主必须全部包装。
func gpTestFileDialogFreeDiscipline() -> void:
	_gpResetCounters()
	var gpRe: RegEx = RegEx.new()
	gpCheck(gpRe.compile("file_selected\\.connect\\(\\s*[A-Za-z_][A-Za-z0-9_]*\\.queue_free\\s*\\)") == OK,
		"discipline regex compiles")
	for gpPath in ["res://src/ui/shell/symbol_library_coordinator.gd",
			"res://src/ui/shell/project_center/manager_symbol_import.gd",
			"res://src/ui/dialogs/encrypt_dialog.gd"]:
		var gpFa: FileAccess = FileAccess.open(gpPath, FileAccess.READ)
		gpCheck(gpFa != null, "host source readable: %s" % gpPath)
		if gpFa == null:
			continue
		var gpCode: String = _gpStripComments(gpFa.get_as_text())
		gpFa.close()
		gpCheck(gpRe.search(gpCode) == null,
			"file_selected must never connect queue_free directly: %s" % gpPath)


# Acceptance fix (2026-12-10): a RAW pack-sourced def must canonicalize to the CATEGORY
# envelope — never the converted pack's nominal square — and the round trip is idempotent.
# 验收修复（2026-12-10）：包源**裸** def 必须归一到**类别包络** —— 绝不是转化包的标称方块
# —— 且往返幂等。
func gpTestCanonicalizeEnvelope() -> void:
	_gpResetCounters()
	var gpRawDef: GPSymbolDef = GPSymbolDef.new()
	gpRawDef.gpFromDict({
		"id": "UC-VALVE-001",
		"display_name": "Tiny",
		"category": "valve",
		"default_size": [12.0, 12.0],
		"shape": {"paths": [{"pts": [[0.0, 0.0], [100.0, 100.0]], "closed": false}],
			"circles": [], "rects": []},
		"ports": [
			{"name": "P1", "pos": [0.5, 0.0], "dir": [0.0, -1.0]},
			{"name": "P2", "pos": [0.5, 1.0], "dir": [0.0, 1.0]},
		],
	})
	var gpEnv: Vector2 = GPSymbolCategories.gpSizeFor("valve", {})
	var gpCanon: GPSymbolDef = GPSymbolLibrary.gpCanonicalize(gpRawDef)
	gpEq(gpCanon.gpDefaultSize, gpEnv, "size = category envelope (never the 12x12 source square)")
	gpEq(gpCanon.gpId, "UC-VALVE-001", "identity kept")
	gpEq(gpCanon.gpPorts.size(), 2, "ports kept")
	if gpCanon.gpPorts.size() == 2:
		var gpP1: GPPort = gpCanon.gpPorts[0] as GPPort
		gpCheck(gpP1.gpPos.distance_to(Vector2(0.5, 0.0)) < 0.01,
			"port P1 stays on the top edge")
	# Idempotent: canonicalizing an already-canonical def changes nothing observable.
	# 幂等：对已规范 def 再归一无可观察变化。
	var gpAgain: GPSymbolDef = GPSymbolLibrary.gpCanonicalize(gpCanon)
	gpEq(gpAgain.gpDefaultSize, gpEnv, "idempotent on an already-canonical def")
	# EXPLICIT size is author intent: untouched passthrough.
	# EXPLICIT 尺寸是作者意图：原样直通。
	gpRawDef.gpSizeMode = GPSymbolDef.GP_SIZE_MODE_EXPLICIT
	gpCheck(GPSymbolLibrary.gpCanonicalize(gpRawDef) == gpRawDef, "EXPLICIT def passes through")


# W18 T3 (DP-1): a multi-symbol batch lands as ONE pack; ids verified (valid v2, unique),
# scalar sizes normalized, the store reads it back — and the wizard route table pins.
# W18 T3（DP-1）：多图元批落为**单包**；id 校验（合法 v2、包内唯一）、标量尺寸归一、store
# 可读回 —— 外加向导路由表钉。
func gpTestImportPersistMultiRoundTrip() -> void:
	_gpResetCounters()
	var gpIds: Array[String] = ["UC-TEST-991", "UC-TEST-992"]
	for gpId in gpIds:
		gpCheck(GPSymbolPackStore.gpDelete(gpId), "pre-clean %s" % gpId)
	var gpPack: Dictionary = _gpMiniPack("")
	var gpSymA: Dictionary = (_gpMiniPack("UC-TEST-991")["symbols"] as Array)[0] as Dictionary
	var gpSymB: Dictionary = (_gpMiniPack("UC-TEST-992")["symbols"] as Array)[0] as Dictionary
	gpPack["symbols"] = [gpSymA, gpSymB]
	var gpRes: GPIOResult = GPSymbolPackImport.gpPersistMulti(gpPack)
	gpCheck(gpRes.gpIsOk(), "multi persist succeeds: " + gpRes.gpToString())
	if not gpRes.gpIsOk():
		for gpId in gpIds:
			GPSymbolPackStore.gpDelete(gpId)
		return
	var gpFound: GPSymbolPack = null
	for gpP in GPSymbolPackStore.gpReadAll():
		if gpP.gpPackId == "user_UC-TEST-991":
			gpFound = gpP
	gpCheck(gpFound != null, "the batch pack is keyed by the FIRST id")
	if gpFound != null:
		gpCheck(gpFound.gpSymbols.size() == 2, "both symbols live in the one pack")
		if gpFound.gpSymbols.size() == 2:
			gpEq((gpFound.gpSymbols[0] as GPSymbolDef).gpId, "UC-TEST-991", "first id intact")
			gpEq((gpFound.gpSymbols[1] as GPSymbolDef).gpId, "UC-TEST-992", "second id intact")
	for gpId in gpIds:
		gpCheck(GPSymbolPackStore.gpDelete(gpId), "post-clean %s" % gpId)


func gpTestImportPersistMultiRejectsBadIds() -> void:
	_gpResetCounters()
	var gpEmpty: Dictionary = _gpMiniPack("")
	gpEmpty["symbols"] = []
	gpCheck(GPSymbolPackImport.gpPersistMulti(gpEmpty).gpFailedWith("import.invalid"),
		"an empty pack must be refused")
	# io NEVER invents ids: a symbol without a valid v2 id is refused outright.
	# io 绝不捏造 id：缺合法 v2 id 的 symbol 直接被拒。
	var gpNoId: Dictionary = _gpMiniPack("")
	gpCheck(GPSymbolPackImport.gpPersistMulti(gpNoId).gpFailedWith("import.invalid"),
		"an empty id must be refused (io never allocates)")
	var gpDup: Dictionary = _gpMiniPack("")
	var gpS1: Dictionary = (_gpMiniPack("UC-TEST-993")["symbols"] as Array)[0] as Dictionary
	var gpS2: Dictionary = (_gpMiniPack("UC-TEST-993")["symbols"] as Array)[0] as Dictionary
	gpDup["symbols"] = [gpS1, gpS2]
	gpCheck(GPSymbolPackImport.gpPersistMulti(gpDup).gpFailedWith("import.invalid"),
		"duplicate ids inside one pack must be refused")


# Content sniff (W18 T2): an extension-less / disguised file with a leading { reads as a JSON
# pack; a plain text file stays honestly unsupported.
# 内容嗅探（W18 T2）：无扩展名/伪装文件首字符 { 按 JSON 包读取；纯文本保持诚实拒绝。
func gpTestImportReadSourceSniffsJsonContent() -> void:
	_gpResetCounters()
	var gpTmp: String = "user://gp_import_sniff_test.dat"
	var gpJson: String = JSON.stringify(_gpMiniPack(""), "", true)
	gpCheck(GPFileGateway.gpWriteText(gpTmp, gpJson), "sniff temp written")
	var gpRes: GPIOResult = GPSymbolPackImport.gpReadSource(gpTmp)
	gpCheck(gpRes.gpIsOk(), "a leading { on an unknown suffix sniffs as a JSON pack")
	gpCheck(GPFileGateway.gpDeleteFile(gpTmp), "sniff temp cleaned up")
	var gpTxt: String = "user://gp_import_sniff_txt.dat"
	gpCheck(GPFileGateway.gpWriteText(gpTxt, "just some text"), "plain temp written")
	var gpRes2: GPIOResult = GPSymbolPackImport.gpReadSource(gpTxt)
	gpCheck(gpRes2.gpFailedWith("import.unsupported"), "non-JSON content stays unsupported")
	gpCheck(GPFileGateway.gpDeleteFile(gpTxt), "plain temp cleaned up")


# Wizard route table (static, string-only): each input class routes exactly once and ANY
# unsupported file blocks the batch honestly.
# 向导路由表（静态、纯字符串）：每类输入恰好一条路由，任一不支持的文件诚实阻断整批。
func gpTestWizardRouteTable() -> void:
	_gpResetCounters()
	var gpR1: Dictionary = GPSymbolImportRoutes.gpRoute(PackedStringArray(["/a/pack.json"]))
	gpEq(str(gpR1["kind"]), "json", "a lone .json routes to the single path")
	var gpR2: Dictionary = GPSymbolImportRoutes.gpRoute(PackedStringArray(["/a/one.SVG"]))
	gpEq(str(gpR2["kind"]), "svg1", "a lone .svg routes to the single path")
	var gpR3: Dictionary = GPSymbolImportRoutes.gpRoute(
		PackedStringArray(["/a/x.svg", "/b/y.svg", "/c/z.svg"]))
	gpEq(str(gpR3["kind"]), "svgn", "N svgs route to the batch path")
	var gpR4: Dictionary = GPSymbolImportRoutes.gpRoute(
		PackedStringArray(["/a/x.svg", "/b/scan.png"]))
	gpEq(str(gpR4["kind"]), "bitmap", "one bitmap blocks the batch honestly")
	var gpR5: Dictionary = GPSymbolImportRoutes.gpRoute(
		PackedStringArray(["/a/x.svg", "/b/y.dwg"]))
	gpEq(str(gpR5["kind"]), "dwg", "dwg routes to the converter guidance")
	var gpR6: Dictionary = GPSymbolImportRoutes.gpRoute(
		PackedStringArray(["/a/pack.json", "/b/x.svg"]))
	gpEq(str(gpR6["kind"]), "mixed", "json+svg mix is named, not guessed")
	var gpR7: Dictionary = GPSymbolImportRoutes.gpRoute(PackedStringArray(["/b/y.pdf"]))
	gpEq(str(gpR7["kind"]), "pdf", "pdf routes to the refusal guidance")


# io reads the DXF parity fixture into a valid one-symbol draft (W18 task 4 wiring): empty id
# (naming iron law), the parsed shape, zero ports, default category.
# io 把 DXF parity 夹具读成合法单图元草稿（W18 任务 4 接线）：id 空（命名铁律）、解析形状、
# 零端口、缺省类别。
func gpTestDxfReadSource() -> void:
	_gpResetCounters()
	var gpRes: GPIOResult = GPSymbolPackImport.gpReadSource(GP_DXF_FIXTURE)
	gpCheck(gpRes.gpIsOk(), "io reads the dxf fixture into a draft")
	if not gpRes.gpIsOk():
		return
	var gpDraft: GPSymbolPackDraft = gpRes.gpPayload as GPSymbolPackDraft
	gpCheck(gpDraft != null and gpDraft.gpIsValid(), "dxf draft validates")
	if gpDraft == null or not gpDraft.gpIsValid():
		return
	gpEq(gpDraft.gpSymbol().get("id", "?"), "", "dxf draft: id empty (naming iron law)")
	gpEq(gpDraft.gpSymbol().get("category", "?"), "general", "dxf draft: default category")
	gpEq((gpDraft.gpShape().get("paths", []) as Array).size(), 4, "dxf draft: 4 paths")
	gpEq((gpDraft.gpShape().get("circles", []) as Array).size(), 1, "dxf draft: 1 circle")
	gpEq(gpDraft.gpPorts().size(), 0, "dxf draft: zero ports (POINT->ports lands W19)")


# Library DXF (named blocks) reads back as ONE MULTI-symbol draft: the exactly-1 store rule
# does NOT apply to this transient batch carrier (2026-12-16 real-file bug — a 2-block valve
# library died on "expected exactly 1 symbol"); the wizard's contact sheet re-validates each
# row via gpRowsFromPack and a weak row shows red, never a dead end.
# 图元库 DXF（命名块）读回为**多 symbol** 草稿：「恰好 1 个」存储契约不适用于此瞬态批量载体
# （2026-12-16 真实文件 bug —— 双块阀门库死于「必须且仅能包含 1 个符号」）；向导联系表经
# gpRowsFromPack 逐行重校验、弱行标红，绝不死路。
func gpTestDxfLibraryMultiBlock() -> void:
	_gpResetCounters()
	var gpRes: GPIOResult = GPSymbolPackImport.gpReadSource(GP_DXF_BLOCKS_FIXTURE)
	gpCheck(gpRes.gpIsOk(), "io reads the library dxf into a multi draft")
	if not gpRes.gpIsOk():
		return
	var gpDraft: GPSymbolPackDraft = gpRes.gpPayload as GPSymbolPackDraft
	gpCheck(gpDraft != null, "payload is a draft")
	if gpDraft == null:
		return
	gpCheck(gpDraft.gpIsValid(), "multi draft validates (>= 1 symbol rule)")
	var gpSyms: Array = gpDraft.gpPackDict.get("symbols", []) as Array
	gpEq(gpSyms.size(), 3, "multi draft: 3 named blocks")
	gpCheck(not gpRes.gpDetail.begins_with("skips:"), "no skips hidden for the clean fixture")
	var gpRows: Array = GPImportBatch.gpRowsFromPack(gpDraft)
	gpEq(gpRows.size(), 3, "rows split 1:1 with symbols")
	for gpR in gpRows:
		var gpRow: Dictionary = gpR as Dictionary
		var gpSub: GPSymbolPackDraft = gpRow.get("draft") as GPSymbolPackDraft
		gpCheck(gpSub != null and gpSub.gpIsValid(), "row '%s' validates" % str(gpRow.get("name")))
	# Row-level honesty: a broken symbol inside the multi pack attributes its failure to
	# symbols[N] and does NOT fail the whole draft's structure.
	# 行级诚实：多包内的坏 symbol 把失败归因到 symbols[N]，不拖垮整包结构。
	var gpBad: GPSymbolPackDraft = GPSymbolPackDraft.gpFromMultiDict({
		"name": "LIB",
		"symbols": [(_gpMiniPack("")["symbols"] as Array)[0], {"id": "", "display_name": ""}],
	})
	gpCheck(not gpBad.gpIsValid(), "multi draft with a broken row is invalid")
	gpCheck(_gpHasErr(gpBad, "symbols[1]"), "failure attributed to symbols[1]")


# Route priority — MODELSPACE FIRST (2026-12-18, user file PID_TL_2-2.dxf): a drawing with
# DIRECT modelspace geometry is ONE symbol of that geometry even when leftover named blocks
# exist (a CAD template's junk arrow block must not hijack the import). A pure-INSERT
# modelspace still falls through to the block split.
# 路由优先级 —— **模型空间优先**（2026-12-18，用户文件 PID_TL_2-2.dxf 实测）：模型空间有
# **直接**几何时整图即一个图元，即便残留命名块存在（CAD 模板的垃圾箭头块不得劫持导入）；
# 纯 INSERT 模型空间仍回退块拆分。
func gpTestDxfRoutePriorityModelsFirst() -> void:
	_gpResetCounters()
	# Mixed: an L of two direct LINEs in modelspace (non-degenerate bbox) + a drawable named
	# block (junk 3-line arrow). / 混合：模型空间 L 形两条直接 LINE（包围盒非退化）+ 可绘制
	# 命名块（垃圾三线箭头）。
	var gpMixed: String = "0\nSECTION\n2\nENTITIES\n0\nLINE\n10\n0.0\n20\n0.0\n11\n100.0\n" \
		+ "21\n0.0\n0\nLINE\n10\n0.0\n20\n0.0\n11\n0.0\n21\n80.0\n0\nENDSEC\n" \
		+ "0\nSECTION\n2\nBLOCKS\n0\nBLOCK\n2\nJUNKARROW\n10\n0.0\n20\n0.0\n30\n0.0\n" \
		+ "0\nLINE\n10\n0.0\n20\n0.0\n11\n10.0\n21\n10.0\n0\nENDBLK\n0\nENDSEC\n0\nEOF\n"
	var gpTmp: String = "user://gp_import_mixed.dxf"
	gpCheck(GPFileGateway.gpWriteText(gpTmp, gpMixed), "mixed dxf written")
	var gpRes: GPIOResult = GPSymbolPackImport.gpReadSource(gpTmp)
	gpCheck(GPFileGateway.gpDeleteFile(gpTmp), "mixed dxf cleaned up")
	gpCheck(gpRes.gpIsOk(), "mixed dxf imports")
	if gpRes.gpIsOk():
		var gpDraft: GPSymbolPackDraft = gpRes.gpPayload as GPSymbolPackDraft
		gpCheck(gpDraft != null and gpDraft.gpIsValid(), "mixed draft validates")
		if gpDraft != null:
			var gpSyms: Array = gpDraft.gpPackDict.get("symbols", []) as Array
			gpEq(gpSyms.size(), 1, "modelspace wins: exactly ONE symbol")
			gpEq(str((gpSyms[0] as Dictionary).get("display_name", "")), "gp_import_mixed",
					"symbol named after the file stem, not the junk block")


# gpText fills a %s slot INSIDE the message template ("校验未通过：<detail>") instead of
# appending a second "key: detail" segment — 12 failure keys carry the slot and were showing
# a literal "%s" to users before this pin (2026-12-16 wizard screenshot).
# gpText 把 detail 填入文案模板内的 %s 槽位（「校验未通过：<detail>」），而非追加成第二段
# —— 12 个失败键均带槽位，此前用户会看到字面 "%s"（2026-12-16 向导截图实证）。
func gpTestIoResultTextSlotSubstitution() -> void:
	_gpResetCounters()
	var gpRes: GPIOResult = GPIOResult.gpFailure("import.invalid", "symbol_import.err_invalid",
			"pack.symbols: expected exactly 1 symbol")
	var gpTxt: String = gpRes.gpText(func(gpKey: String) -> String:
		return "图元包校验未通过：%s" if gpKey == "symbol_import.err_invalid" else gpKey)
	gpCheck(not gpTxt.contains("%s"), "no literal %s survives translation")
	gpCheck(gpTxt.contains("pack.symbols: expected exactly 1 symbol"), "detail substituted in")
	var gpRes2: GPIOResult = GPIOResult.gpFailure("io.x", "plain.key", "the detail")
	var gpTxt2: String = gpRes2.gpText(func(gpKey: String) -> String: return "Plain")
	gpEq(gpTxt2, "Plain: the detail", "slotless keys keep the append form")


# ---------------------------------------------------------------------------
# Helpers / 辅助
# ---------------------------------------------------------------------------

# Minimal valid pack skeleton for mutation-based negative cases.
# 供变异式反向用例使用的最小合法包骨架。
func _gpMiniPack(gpId: String) -> Dictionary:
	return {
		"name": "MINI",
		"symbols": [{
			"id": gpId,
			"display_name": "Mini",
			"category": "general",
			"default_size": 12.0,
			"shape": {"paths": [{"pts": [[0.0, 0.0], [100.0, 100.0]], "closed": false}],
				"circles": [], "rects": []},
			"ports": [],
		}],
	}


func _gpHasErr(gpDraft: GPSymbolPackDraft, gpPrefix: String) -> bool:
	for gpE in gpDraft.gpErrors:
		if str(gpE).begins_with(gpPrefix):
			return true
	return false


func _gpPtsBox(gpPts: Array) -> Rect2:
	var gpMin := Vector2(INF, INF)
	var gpMax := Vector2(-INF, -INF)
	for gpPt in gpPts:
		var gpA: Array = gpPt as Array
		var gpV := Vector2(float(gpA[0]), float(gpA[1]))
		gpMin = gpMin.min(gpV)
		gpMax = gpMax.max(gpV)
	return Rect2(gpMin, gpMax - gpMin)


# Strip # comments (whole-line and trailing) while respecting double-quoted string literals.
# 剥离 # 注释（整行与行尾），同时尊重双引号字符串字面量。
func _gpStripComments(gpSrc: String) -> String:
	var gpOut: String = ""
	for gpLine in gpSrc.split("\n"):
		var gpInStr: bool = false
		var gpKeep: String = ""
		for gpI in range(gpLine.length()):
			var gpCh: String = gpLine[gpI]
			if gpCh == "\"":
				gpInStr = not gpInStr
			elif gpCh == "#" and not gpInStr:
				break
			gpKeep += gpCh
		gpOut += gpKeep + "\n"
	return gpOut
