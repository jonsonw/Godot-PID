class_name GPDxfSymbolParser
extends RefCounted
# Copyright © 2026 Jonson Wang
# Pure DXF-subset -> shape-spec parser for the in-app DXF import path (W18 task 4, ADR-52 D3
# skeleton). Two entries / 两个入口:
#   gpParse       — modelspace ENTITIES section as ONE spec (tools/dxf2svg.py --modelspace).
#   gpParseBlocks — one spec per named BLOCK (tools/dxf2svg.py default mode; nested INSERTs
#                   flattened via GPDxfBlocks; 2026-12-16 追加，用户实测库型 DXF 需求).
# Both emit the SAME normalized 0..SIZE shape spec the Python CLI produces, so GPShapeSpec
# and symbol_view consume DXF and SVG identically. SPLINE / TEXT / MTEXT parse via
# GPDxfEntities (W20 0A: de Boor paths + the shape-spec "texts" form); ATTDEF attributes
# collect as symbol metadata (payload "attrs", mapped to schema fields by io).
# DXF 子集 -> 形状规格的纯解析器（W18 任务 4）。两入口：gpParse（模型空间整段一份规格，
# 对应 --modelspace）；gpParseBlocks（每命名块一份规格，对应缺省块拆分模式，嵌套 INSERT 经
# GPDxfBlocks 展平，2026-12-16 追加）。两路均产出与 Python CLI 相同的 0..SIZE 归一化形状
# 规格。SPLINE / TEXT / MTEXT 经 GPDxfEntities 解析（W20 0A：de Boor 路径 + 形状规格的
# texts 形态）；ATTDEF 属性作为图元元数据收集（载荷 "attrs"，io 侧映射为 schema 字段）。
#
# Sampling contract (py parity) / 采样契约（py 侧一致）：
# Every arc — ARC entity or LWPOLYLINE bulge segment — is flattened into GP_ARC_SAMPLES
# straight segments INCLUDING the start point as sample 0. tools/svg_to_gpsym.py samples each
# SVG A segment the same way (seg=18), so both sides emit identical point arrays for the same
# fixture; tests/fixtures/dxf_parity_golden.json is the pinned py-side reference. The first
# sample duplicates the segment start exactly like the py M+19 convention.
# 每段弧 —— ARC 实体或 LWPOLYLINE bulge 段 —— 展平为 GP_ARC_SAMPLES 段直线，且**首样本即
# 起点**。tools/svg_to_gpsym.py 对 SVG A 段的采样方式相同（seg=18），双侧对同一夹具产出
# 相同点列；tests/fixtures/dxf_parity_golden.json 为钉住的 py 侧参考。首样本与起点重复，
# 与 py 的 M+19 约定一致。
#
# Coordinate convention / 坐标约定：
# DXF is y-up; every point is flipped (y' = -y) at emit time — same as tools/dxf2svg.py.
# The flipped shape still RENDERS identically to the original DXF drawing on the y-down
# canvas (flip + y-down display cancel out), which is also why a DXF CCW arc needs SVG
# sweep=0 — the py-side sweep bug this parser's parity pin caught was fixed 2026-12-16.
# DXF 为 y 向上；每个点在输出时翻转（y' = -y）—— 与 tools/dxf2svg.py 相同。翻转后的形状
# 在 y-down 画布上与原 DXF 图**渲染一致**（翻转与 y-down 显示相消）；这也是 DXF 逆时针弧
# 对应 SVG sweep=0 的原因 —— parity 钉抓出的 py 侧 sweep bug 已于 2026-12-16 修复。
#
# Lives in CORE: no FileAccess, no autoload, no Node.
# 位于 CORE：不碰 FileAccess、零 autoload、零 Node。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

const GP_SIZE_DEFAULT: float = 100.0
const GP_ARC_SAMPLES: int = 18      # must match svg_to_gpsym._arc_to_points(seg=18) / 须与 py 侧一致
const GP_ELLIPSE_SAMPLES: int = 20  # must match dxf2svg._ellipse_to_path(n=20) / 须与 py 侧一致
const GP_EPS: float = 1e-6


# ---------------------------------------------------------------------------
# Public entry / 公共入口
# ---------------------------------------------------------------------------

# Parse a DXF text into a normalized shape spec. Payload = {"paths":[], "circles":[], "rects":[]}.
# Codes: "dxf.parse_failed" (no ENTITIES section at all), "dxf.no_geometry" (section exists
# but nothing drawable / degenerate bbox).
# 将 DXF 文本解析为归一化形状规格。载荷 = {"paths":[], "circles":[], "rects":[]}。
# 失败码："dxf.parse_failed"（连 ENTITIES 段都没有）、"dxf.no_geometry"（段存在但无可绘制
# 内容/包围盒退化）。
static func gpParse(gpDxfText: String, gpSize: float = GP_SIZE_DEFAULT) -> GPIOResult:
	var gpPairs: Array = _gpPairs(gpDxfText)
	var gpEnts: Array = _gpEntities(gpPairs)
	if gpEnts.is_empty() and not _gpHasEntities(gpPairs):
		return GPIOResult.gpFailure("dxf.parse_failed", "dxf.parse_failed", "")
	var gpGeo: Dictionary = _gpConvert(gpEnts)
	var gpPaths: Array = gpGeo.get("paths", []) as Array
	var gpCircles: Array = gpGeo.get("circles", []) as Array
	if gpPaths.is_empty() and gpCircles.is_empty():
		# Texts/attrs alone are metadata — a text-only drawing stays an honest no_geometry
		# (the py chain also skips a block whose sampled point set is empty).
		# 纯文字/属性即元数据 —— 纯文字图纸仍是诚实 no_geometry（py 管道对采样点集为空的
		# 块同样跳过）。
		return GPIOResult.gpFailure("dxf.no_geometry", "dxf.no_geometry", "")
	var gpNorm: Dictionary = _gpNormalize(gpPaths, gpCircles,
			gpGeo.get("texts", []) as Array, gpSize)
	if gpNorm.is_empty():
		return GPIOResult.gpFailure("dxf.no_geometry", "dxf.no_geometry", "")
	# attrs ride the payload TOP-LEVEL (never inside the persisted shape): io maps them to
	# the symbol's schema fields. / attrs 挂载荷**顶层**（绝不进持久化形状）：io 侧映射为
	# 图元的 schema 字段。
	gpNorm["attrs"] = gpGeo.get("attrs", []) as Array
	return GPIOResult.gpSuccessWith(gpNorm, "dxf.parsed")


# Block-splitting entry (library DXFs): one shape spec per named BLOCK, nested INSERTs
# flattened with transforms applied (mirrors tools/dxf2svg.py default mode + SKIP_PREFIXES).
# Payload = [{"name": blockName, "shape": spec}, ...]; skipped-prefix and empty/degenerate
# blocks yield nothing, matching the py authority. Failure codes: "dxf.parse_failed" (no
# BLOCKS section at all), "dxf.no_geometry" (blocks exist but none carries drawable
# geometry). gpSkips rides the payload so callers can surface honest counts.
# 块拆分入口（图元库 DXF）：每个命名块一个形状规格，嵌套 INSERT 展平并应用变换（镜像
# tools/dxf2svg.py 缺省模式 + SKIP_PREFIXES）。载荷 = [{"name": 块名, "shape": 规格}, ...]；
# 命中跳过前缀与空/退化块不产出，与 py 权威一致。失败码："dxf.parse_failed"（连 BLOCKS 段
# 都没有）、"dxf.no_geometry"（有块但无一含可绘制几何）。gpSkips 随载荷返回供调用方诚实呈现。
# 命名块存在但无一可绘制 —— 诚实拒绝（不得掩盖）。三种失败码语义：
# "dxf.parse_failed"（连 BLOCKS 段都没有，纯图纸）、"dxf.no_blocks"（段在但**零命名块** ——
# 只有匿名/空块，普通图纸形态；io 层据此回退模型空间）、"dxf.no_geometry"（有命名块但
# 无一含可绘制几何，诚实拒绝不回退）。gpSkips 随载荷返回供调用方诚实呈现。
static func gpParseBlocks(gpDxfText: String, gpSize: float = GP_SIZE_DEFAULT) -> GPIOResult:
	var gpPairs: Array = _gpPairs(gpDxfText)
	if not _gpHasSection(gpPairs, "BLOCKS"):
		return GPIOResult.gpFailure("dxf.parse_failed", "dxf.parse_failed", "")
	var gpBlocks: Dictionary = GPDxfBlocks.gpCollect(gpPairs)
	if gpBlocks.is_empty():
		# The section exists but holds NO named block (anonymous-only / header-only) — a
		# plain drawing shape; the io layer falls back to the modelspace parse.
		# 段存在但零命名块（仅匿名/仅头部的块）—— 普通图纸形态；io 层据此回退模型空间。
		return GPIOResult.gpFailure("dxf.no_blocks", "dxf.no_blocks", "")
	var gpSkips: Dictionary = {"nonuniform": 0, "missing": 0, "arrayed": 0}
	var gpOut: Array = []
	for gpName in gpBlocks:
		var gpBlock: Dictionary = gpBlocks[gpName] as Dictionary
		var gpEnts: Array = GPDxfBlocks.gpExpand(gpBlock.get("ents", []) as Array,
			gpBlocks, 0, gpSkips)
		var gpGeo: Dictionary = _gpConvert(gpEnts)
		var gpNorm: Dictionary = _gpNormalize(gpGeo.get("paths", []) as Array,
			gpGeo.get("circles", []) as Array, gpGeo.get("texts", []) as Array, gpSize)
		if gpNorm.is_empty():
			continue  # empty / metadata-only block — same as py / 空/纯元数据块 —— 与 py 一致
		gpOut.append({"name": str(gpName), "shape": gpNorm,
				"attrs": gpGeo.get("attrs", []) as Array})
	if gpOut.is_empty():
		return GPIOResult.gpFailure("dxf.no_geometry", "dxf.no_geometry", "")
	return GPIOResult.gpSuccessWith({"symbols": gpOut, "skips": gpSkips}, "dxf.parsed_blocks")


# Shared entity -> raw-geometry conversion (y-flipped at emit, pre-normalization). Texts
# join the "texts" form (y-flipped pos, raw height/rot), ATTDEFs the "attrs" metadata list.
# 共用的实体 -> 原始几何转换（输出时翻转 y、归一化之前）。文字进 texts 形态（pos 翻转、
# 高度/角度原样），ATTDEF 进 attrs 元数据表。
static func _gpConvert(gpEnts: Array) -> Dictionary:
	var gpPaths: Array = []
	var gpCircles: Array = []
	var gpTexts: Array = []
	var gpAttrs: Array = []
	for gpEnt in gpEnts:
		var gpEntPairs: Array = gpEnt as Array
		var gpType: String = str((gpEntPairs[0] as Array)[1]).to_upper()
		match gpType:
			"LINE":
				_gpLine(gpEntPairs, gpPaths)
			"CIRCLE":
				_gpCircle(gpEntPairs, gpCircles)
			"ARC":
				_gpArc(gpEntPairs, gpPaths)
			"LWPOLYLINE":
				_gpLwPolyline(gpEntPairs, gpPaths)
			"ELLIPSE":
				_gpEllipse(gpEntPairs, gpPaths)
			"SPLINE":
				GPDxfEntities.gpSplinePath(gpEntPairs, gpPaths)
			"TEXT", "MTEXT":
				var gpInfo: Dictionary = GPDxfEntities.gpTextInfo(gpEntPairs,
						gpType == "MTEXT")
				if not gpInfo.is_empty():
					gpTexts.append(gpInfo)
			"ATTDEF":
				var gpAttr: Dictionary = GPDxfEntities.gpAttdefInfo(gpEntPairs)
				if not gpAttr.is_empty():
					gpAttrs.append(gpAttr)
			_:
				pass  # INSERT/... -> skipped here / 在此跳过
	return {"paths": gpPaths, "circles": gpCircles, "texts": gpTexts, "attrs": gpAttrs}


# ---------------------------------------------------------------------------
# Group-code stream / 组码流
# ---------------------------------------------------------------------------

# True when the pair stream contains a SECTION header with the given name (0/SECTION + 2/NAME).
# 组码流含指定段头（0/SECTION + 2/NAME）时为真。
static func _gpHasSection(gpPairs: Array, gpName: String) -> bool:
	var gpWantName: bool = false
	for gpPair in gpPairs:
		var gpArr: Array = gpPair as Array
		var gpCode: int = int(gpArr[0])
		var gpVal: String = str(gpArr[1])
		if gpCode == 0 and gpVal == "SECTION":
			gpWantName = true
		elif gpCode == 2 and gpWantName:
			if gpVal == gpName:
				return true
			gpWantName = false
	return false


# True when the pair stream contains any ENTITIES section header (0/SECTION + 2/ENTITIES).
# 组码流含任意 ENTITIES 段头（0/SECTION + 2/ENTITIES）时为真。
static func _gpHasEntities(gpPairs: Array) -> bool:
	return _gpHasSection(gpPairs, "ENTITIES")


# Split the raw text into [code:int, value:String] pairs. Malformed lines are skipped, not
# fatal — a hand-saved DXF must still parse as far as its well-formed prefix allows. Blank
# lines are KEPT by the split (2026-12-16 fix: empty group-code VALUES, e.g. the BLOCK
# header's codes 3/1, previously vanished and shifted the whole stream by one line) and are
# only ever consumed as values — a blank line at a code slot is skipped singly.
# 将原始文本切分为 [组码:int, 值:String] 对。畸形行跳过而非致命 —— 手工另存的 DXF 仍可在其
# 良构前缀范围内被解析。空行**保留**（2026-12-16 修复：空组码值 —— 如 BLOCK 头的组码 3/1 ——
# 此前被吞并使整条组码流错位一行），且只作为值被消费；出现在组码槽位的空行单独跳过。
static func _gpPairs(gpDxfText: String) -> Array:
	var gpLines: PackedStringArray = gpDxfText.split("\n", true)
	var gpOut: Array = []
	var gpI: int = 0
	while gpI + 1 < gpLines.size():
		var gpCodeText: String = gpLines[gpI].strip_edges()
		if gpCodeText == "":
			gpI += 1  # a blank line can never be a group code / 空行绝不可能成为组码
			continue
		var gpCode: int = gpCodeText.to_int()
		if gpCodeText != str(gpCode):
			gpI += 2  # not an integer group code: skip the pair / 非整数组码：跳过该对
			continue
		gpOut.append([gpCode, gpLines[gpI + 1].strip_edges()])
		gpI += 2
	return gpOut


# Collect the modelspace ENTITIES section as an array of entities, each an ordered
# [[code, value], ...] array starting with its (0, TYPE) pair. BLOCKS-section geometry is
# intentionally not collected (W18 skeleton scope; block splitting + INSERT expansion W19).
# 收集模型空间 ENTITIES 段为实体数组，每个实体为有序 [[组码, 值], ...] 数组、以其 (0, TYPE)
# 对开头。BLOCKS 段几何刻意不收集（W18 骨架范围；块拆分与 INSERT 展开属 W19）。
static func _gpEntities(gpPairs: Array) -> Array:
	var gpOut: Array = []
	var gpSection: String = ""
	var gpCur: Array = []
	for gpPair in gpPairs:
		var gpCode: int = int((gpPair as Array)[0])
		var gpVal: String = (gpPair as Array)[1] as String
		if gpCode == 0:
			if gpVal == "SECTION":
				if gpSection == "ENTITIES" and not gpCur.is_empty():
					gpOut.append(gpCur)
				gpSection = ""
				gpCur = []
			elif gpVal == "ENDSEC":
				# The LAST entity before ENDSEC must flush too — dropping it silently
				# loses the final symbol geometry (caught by the parity fixture 2026-12-16).
				# ENDSEC 前的**最后一个**实体也必须冲刷 —— 静默丢弃会丢掉收尾几何
				#（2026-12-16 由 parity 夹具抓出）。
				if gpSection == "ENTITIES" and not gpCur.is_empty():
					gpOut.append(gpCur)
				gpSection = ""
				gpCur = []
			elif gpSection == "ENTITIES":
				if not gpCur.is_empty():
					gpOut.append(gpCur)
				gpCur = [[gpCode, gpVal]]
			else:
				gpCur = []
		elif gpCode == 2 and gpSection == "":
			# Only the known section names may claim the slot — a stray code-2 (e.g. a BLOCK
			# name) must not turn garbage into a section.
			# 仅已知段名可占位 —— 杂散 code-2（如 BLOCK 名）不得把垃圾变成段。
			if gpVal in ["HEADER", "CLASSES", "TABLES", "BLOCKS", "ENTITIES", "OBJECTS"]:
				gpSection = gpVal  # section name right after 0/SECTION / 紧跟 0/SECTION 的段名
			gpCur = []
		elif gpSection == "ENTITIES" and not gpCur.is_empty():
			gpCur.append([gpCode, gpVal])
	if gpSection == "ENTITIES" and not gpCur.is_empty():
		gpOut.append(gpCur)
	return gpOut


# First value for a group code within one entity (or fallback). / 实体内某组码的首个值（或回退）。
static func _gpFirst(gpPairs: Array, gpCode: int, gpFallback: String = "") -> String:
	for gpPair in gpPairs:
		var gpArr: Array = gpPair as Array
		if int(gpArr[0]) == gpCode:
			return str(gpArr[1])
	return gpFallback


# ---------------------------------------------------------------------------
# Entity conversion (all emitted points are already y-flipped) / 实体转换（输出点均已翻转）
# ---------------------------------------------------------------------------

static func _gpLine(gpPairs: Array, gpPaths: Array) -> void:
	var gpA: Array = [_gpFirst(gpPairs, 10).to_float(), -_gpFirst(gpPairs, 20).to_float()]
	var gpB: Array = [_gpFirst(gpPairs, 11).to_float(), -_gpFirst(gpPairs, 21).to_float()]
	gpPaths.append({"pts": [gpA, gpB], "closed": false})


static func _gpCircle(gpPairs: Array, gpCircles: Array) -> void:
	var gpR: float = _gpFirst(gpPairs, 40).to_float()
	if gpR <= GP_EPS:
		return
	var gpC: Array = [_gpFirst(gpPairs, 10).to_float(), -_gpFirst(gpPairs, 20).to_float()]
	gpCircles.append({"c": gpC, "r": gpR})


# ARC: CCW from start_angle (50) to end_angle (51), degrees, DXF y-up. Sampled CCW in y-up
# space; the flip maps the grid onto the py-side recovered-arc grid (decreasing theta in
# flipped space, sweep=0). delta==0 is undefined in DXF and skipped (py emits a degenerate
# 20-point identical path — an honest divergence, documented here).
# ARC：自 start_angle（50）逆时针至 end_angle（51），角度制，DXF y 向上。在 y-up 空间逆时针
# 采样；翻转把采样网格映到 py 侧恢复弧的网格（翻转空间 theta 递减，sweep=0）。delta==0 在
# DXF 中未定义，跳过（py 会产出 20 点全同的退化路径 —— 诚实分歧，在此记录）。
static func _gpArc(gpPairs: Array, gpPaths: Array) -> void:
	var gpCx: float = _gpFirst(gpPairs, 10).to_float()
	var gpCy: float = _gpFirst(gpPairs, 20).to_float()
	var gpR: float = _gpFirst(gpPairs, 40).to_float()
	if gpR <= GP_EPS:
		return
	var gpA0: float = _gpFirst(gpPairs, 50).to_float()
	var gpDelta: float = fposmod(_gpFirst(gpPairs, 51).to_float() - gpA0, 360.0)
	if gpDelta < GP_EPS:
		return
	var gpPts: Array = []
	for gpI in range(GP_ARC_SAMPLES + 1):
		var gpA: float = deg_to_rad(gpA0 + gpDelta * float(gpI) / float(GP_ARC_SAMPLES))
		gpPts.append([gpCx + gpR * cos(gpA), -(gpCy + gpR * sin(gpA))])
	# py M convention: the start point leads the array AND repeats as sample 0
	# (M + 19 arc samples = 20 pts, pts[0] == pts[1]). / py 的 M 约定：起点打头且样本 0
	# 重复它（M + 19 个弧样本 = 20 点，pts[0] == pts[1]）。
	gpPts.insert(0, gpPts[0])
	gpPaths.append({"pts": gpPts, "closed": false})


# LWPOLYLINE: ordered 10/20 vertex pairs, per-vertex 42 bulge (applies to the segment STARTING
# at that vertex), 70 flags bit 1 = closed. Same segment walk as tools/dxf2svg.py: closed walks
# ALL n segments, open walks n-1. A closed polyline whose last point equals its first keeps
# py's Z semantics (no duplicate append; closed=true).
# LWPOLYLINE：有序 10/20 顶点对，逐顶点 42 bulge（作用于**自该顶点出发**的段），70 旗标位 1 =
# 闭合。与 tools/dxf2svg.py 相同的段遍历：闭合走全部 n 段，开放走 n-1 段。末点等于首点的闭合
# 折线沿用 py 的 Z 语义（不重复追加首点；closed=true）。
static func _gpLwPolyline(gpPairs: Array, gpPaths: Array) -> void:
	var gpVerts: Array = []  # [[x, y, bulge], ...] in DXF order / 按 DXF 顺序
	for gpPair in gpPairs:
		var gpArr: Array = gpPair as Array
		var gpCode: int = int(gpArr[0])
		if gpCode == 10:
			gpVerts.append([str(gpArr[1]).to_float(), 0.0, 0.0])
		elif gpCode == 20 and not gpVerts.is_empty():
			(gpVerts[gpVerts.size() - 1] as Array)[1] = str(gpArr[1]).to_float()
		elif gpCode == 42 and not gpVerts.is_empty():
			(gpVerts[gpVerts.size() - 1] as Array)[2] = str(gpArr[1]).to_float()
	if gpVerts.size() < 2:
		return
	var gpClosed: bool = int(_gpFirst(gpPairs, 70, "0")) & 1 == 1
	var gpPts: Array = []
	var gpN: int = gpVerts.size()
	# py M convention: the first vertex leads the array; every bulge segment re-emits its
	# start as sample 0 (a mid-path bulge therefore duplicates the current point — identical
	# to the CLI's M + A-sample-0 behavior).
	# py 的 M 约定：首顶点打头；每段 bulge 把其起点重复为样本 0（路径中段的 bulge 因此
	# 重复当前点 —— 与 CLI 的 M + A 样本 0 行为完全一致）。
	var gpV0: Array = gpVerts[0] as Array
	gpPts.append([float(gpV0[0]), -float(gpV0[1])])
	var gpLast: int = gpN - 1 if gpClosed else gpN - 2
	for gpI in range(gpLast + 1):
		var gpSeg0: Array = gpVerts[gpI] as Array
		var gpSeg1: Array = gpVerts[(gpI + 1) % gpN] as Array
		var gpB: float = float(gpSeg0[2])
		if absf(gpB) <= 1e-9:
			gpPts.append([float(gpSeg1[0]), -float(gpSeg1[1])])
		else:
			_gpBulgeArc(gpSeg0, gpSeg1, gpB, gpPts)
	if gpClosed:
		var gpFirst: Array = gpPts[0] as Array
		var gpEnd: Array = gpPts[gpPts.size() - 1] as Array
		if Vector2(float(gpEnd[0]), float(gpEnd[1])).distance_to(
				Vector2(float(gpFirst[0]), float(gpFirst[1]))) > GP_EPS:
			gpPts.append(gpFirst)
		gpPaths.append({"pts": gpPts, "closed": true})
	elif gpPts.size() >= 2:
		gpPaths.append({"pts": gpPts, "closed": false})


# One bulge segment, sampled like the py pipeline recovers it: uniform-angle grid over the
# signed included angle ang = 4*atan(bulge) (b>0 CCW in DXF y-up). Center sits on the LEFT of
# the travel direction for b>0. Every sample is y-flipped at push time.
# 一段 bulge 弧，按 py 管道恢复方式采样：带符号夹角 ang = 4*atan(bulge) 上的均匀角度网格
#（b>0 在 DXF y-up 中逆时针）。b>0 时圆心位于行进方向**左侧**。每个样本推出时翻转 y。
static func _gpBulgeArc(gpV0: Array, gpV1: Array, gpB: float, gpPts: Array) -> void:
	var gpP0 := Vector2(float(gpV0[0]), float(gpV0[1]))
	var gpP1 := Vector2(float(gpV1[0]), float(gpV1[1]))
	var gpAng: float = 4.0 * atan(gpB)
	var gpChord: float = gpP0.distance_to(gpP1)
	if absf(gpAng) <= GP_EPS or gpChord <= GP_EPS:
		gpPts.append([-gpP1.x, -gpP1.y])
		return
	var gpR: float = gpChord / (2.0 * sin(absf(gpAng) / 2.0))
	var gpMid: Vector2 = (gpP0 + gpP1) / 2.0
	var gpU: Vector2 = (gpP1 - gpP0) / gpChord
	var gpApothem: float = gpR * cos(absf(gpAng) / 2.0)
	var gpNLeft := Vector2(-gpU.y, gpU.x)
	var gpC: Vector2 = gpMid + gpNLeft * gpApothem if gpB > 0.0 else gpMid - gpNLeft * gpApothem
	var gpA0: float = atan2(gpP0.y - gpC.y, gpP0.x - gpC.x)
	for gpI in range(GP_ARC_SAMPLES + 1):
		var gpA: float = gpA0 + gpAng * float(gpI) / float(GP_ARC_SAMPLES)
		gpPts.append([gpC.x + gpR * cos(gpA), -(gpC.y + gpR * sin(gpA))])


# ELLIPSE: center (10/20), major-axis ENDPOINT relative to center (11/21), ratio (40),
# start/end param (41/42, radians, CCW in DXF y-up). Uniform parameter sampling over
# GP_ELLIPSE_SAMPLES — mirrors the py explicit branch in tools/dxf2svg.py (2026-12-18: the
# old ezdxf flatten fallback sampled by absolute distance, unreproducible in GD). End param
# below start wraps +TAU; a full ellipse (span == TAU) closes (last sample == first).
# ELLIPSE：中心（10/20）、长轴**端点**（相对中心，11/21）、比率（40）、起止参数（41/42，
# 弧度制，DXF y-up 逆时针）。均匀参数采样 GP_ELLIPSE_SAMPLES 点 —— 镜像 tools/dxf2svg.py 的
# 显式分支（2026-12-18：原 ezdxf flatten 兜底按绝对距离采样，GD 无法复现）。终参低于起参时
# +TAU 续圈；整椭圆（跨 == TAU）闭合（末样本 == 首样本）。
static func _gpEllipse(gpPairs: Array, gpPaths: Array) -> void:
	var gpCx: float = _gpFirst(gpPairs, 10).to_float()
	var gpCy: float = _gpFirst(gpPairs, 20).to_float()
	var gpAx: float = _gpFirst(gpPairs, 11).to_float()
	var gpAy: float = _gpFirst(gpPairs, 21).to_float()
	var gpA: float = sqrt(gpAx * gpAx + gpAy * gpAy)
	if gpA <= GP_EPS:
		return
	var gpB: float = gpA * clampf(_gpFirst(gpPairs, 40, "1.0").to_float(), GP_EPS, 1.0)
	var gpTh: float = atan2(gpAy, gpAx)
	var gpT0: float = _gpFirst(gpPairs, 41, "0.0").to_float()
	var gpT1: float = _gpFirst(gpPairs, 42, str(TAU)).to_float()
	while gpT1 < gpT0:
		gpT1 += TAU
	var gpSpan: float = gpT1 - gpT0
	if gpSpan <= GP_EPS:
		return
	var gpPts: Array = []
	for gpI in range(GP_ELLIPSE_SAMPLES):
		var gpT: float = gpT0 + gpSpan * float(gpI) / float(GP_ELLIPSE_SAMPLES - 1)
		var gpX: float = gpCx + gpA * cos(gpT) * cos(gpTh) - gpB * sin(gpT) * sin(gpTh)
		var gpY: float = gpCy + gpA * cos(gpT) * sin(gpTh) + gpB * sin(gpT) * cos(gpTh)
		gpPts.append([gpX, -gpY])
	if absf(gpSpan - TAU) <= 1e-6:
		gpPaths.append({"pts": gpPts, "closed": true})
	else:
		gpPaths.append({"pts": gpPts, "closed": false})


# ---------------------------------------------------------------------------
# Normalization / 归一化
# ---------------------------------------------------------------------------

# Same fit as GPSvgSymbolParser._gpNormalize and tools/svg_to_gpsym._collect: uniform scale
# by the max bbox side, centered in the 0..SIZE box. DXF has no rect primitive in the
# skeleton set, so rects stays empty. Texts normalize with the SAME scale/offset but never
# contribute to the bbox (mirroring the py chain, where only geometry samples feed it).
# 与 GPSvgSymbolParser._gpNormalize 及 tools/svg_to_gpsym._collect 同一拟合：按包围盒最长边
# 等比缩放、在 0..SIZE 框内居中。骨架实体集无 DXF 矩形基元，rects 恒空。文字与几何用**同一**
# 缩放/偏移归一，但绝不进包围盒（镜像 py 管道 —— 只有几何采样喂入包围盒）。
static func _gpNormalize(gpPaths: Array, gpCircles: Array, gpTexts: Array,
		gpSize: float) -> Dictionary:
	var gpMin := Vector2(INF, INF)
	var gpMax := Vector2(-INF, -INF)
	for gpP in gpPaths:
		for gpPt in (gpP as Dictionary).get("pts", []):
			var gpV: Array = gpPt as Array
			gpMin = gpMin.min(Vector2(float(gpV[0]), float(gpV[1])))
			gpMax = gpMax.max(Vector2(float(gpV[0]), float(gpV[1])))
	for gpC in gpCircles:
		var gpCd: Dictionary = gpC as Dictionary
		var gpCc: Array = gpCd.get("c", [0.0, 0.0]) as Array
		var gpR: float = float(gpCd.get("r", 0.0))
		gpMin = gpMin.min(Vector2(float(gpCc[0]) - gpR, float(gpCc[1]) - gpR))
		gpMax = gpMax.max(Vector2(float(gpCc[0]) + gpR, float(gpCc[1]) + gpR))
	var gpW: float = gpMax.x - gpMin.x
	var gpH: float = gpMax.y - gpMin.y
	if gpW <= GP_EPS or gpH <= GP_EPS:
		return {}
	var gpBox: float = maxf(gpSize, 1.0)
	var gpS: float = minf(gpBox / gpW, gpBox / gpH)
	var gpOffX: float = (gpBox - gpW * gpS) / 2.0 - gpMin.x * gpS
	var gpOffY: float = (gpBox - gpH * gpS) / 2.0 - gpMin.y * gpS
	var gpOutPaths: Array = []
	for gpP in gpPaths:
		var gpPd: Dictionary = gpP as Dictionary
		var gpPts: Array = []
		for gpPt in gpPd.get("pts", []):
			var gpV: Array = gpPt as Array
			gpPts.append([gpS * float(gpV[0]) + gpOffX, gpS * float(gpV[1]) + gpOffY])
		gpOutPaths.append({"pts": gpPts, "closed": bool(gpPd.get("closed", false))})
	var gpOutCircles: Array = []
	for gpC in gpCircles:
		var gpCd: Dictionary = gpC as Dictionary
		var gpCc: Array = gpCd.get("c", [0.0, 0.0]) as Array
		gpOutCircles.append({
			"c": [gpS * float(gpCc[0]) + gpOffX, gpS * float(gpCc[1]) + gpOffY],
			"r": gpS * float(gpCd.get("r", 0.0)),
		})
	var gpOutTexts: Array = []
	for gpT in gpTexts:
		var gpTd: Dictionary = gpT as Dictionary
		var gpTc: Array = gpTd.get("pos", [0.0, 0.0]) as Array
		gpOutTexts.append({
			"pos": [gpS * float(gpTc[0]) + gpOffX, gpS * float(gpTc[1]) + gpOffY],
			"text": str(gpTd.get("text", "")),
			"size": gpS * float(gpTd.get("size", 0.0)),
			"rot": float(gpTd.get("rot", 0.0)),
		})
	return {"paths": gpOutPaths, "circles": gpOutCircles, "rects": [], "texts": gpOutTexts}
