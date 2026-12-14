class_name GPSvgSymbolParser
extends RefCounted
# Copyright © 2026 Jonson Wang
# Pure SVG-subset -> shape-spec parser for the symbol import path (ADR-51 D2). Accepts the flat
# subset emitted by tools/dxf2svg.py plus hand-authored files: g/path/polyline/polygon/line/
# circle/ellipse/rect, affine transforms (delegated to GPSvgMath), and path sampling for
# M L H V C S Q T A Z. Output is the SAME normalized 0..SIZE shape spec the Python CLI produces
# (paths/circles/rects, aspect preserved, centered), so GPShapeSpec and symbol_view consume both
# identically. Lives in CORE: no FileAccess, no autoload, no Node.
# SVG 子集 -> 形状规格的纯解析器（ADR-51 D2，应用内导入路径）。接受 dxf2svg 产出的扁平子集与
# 手写文件：g/path/polyline/polygon/line/circle/ellipse/rect，仿射变换（委托 GPSvgMath），
# 路径采样 M L H V C S Q T A Z。输出与 Python CLI 相同的 0..SIZE 归一化形状规格（等比缩放、
# 居中），GPShapeSpec 与 symbol_view 对两者无差别消费。位于 CORE：不碰 FileAccess、零 autoload、
# 零 Node。
#
# Coordinate convention / 坐标约定：
# SVG is y-down and so is the G-PID canvas; values pass through unchanged.
# SVG 为 y 向下，G-PID 画布同为 y 向下，坐标原样透传。
#
# Circle fidelity / 圆保真：
# <circle> (and rx==ry ellipse) stays a circle primitive after normalization — never flattened to
# a polyline. Non-uniform transforms scale the radius by sqrt(|det|), a documented approximation.
# <circle>（及 rx==ry 的椭圆）归一化后仍为圆基元——绝不折线化。非均匀变换按 sqrt(|det|) 缩放
# 半径，属文档化的近似。

const GP_SIZE_DEFAULT: float = 100.0
const GP_CURVE_STEPS: int = 12      # Bézier samples per cubic/quadratic segment / 每段贝塞尔采样数
const GP_ELLIPSE_STEPS: int = 32    # non-circular ellipse sampling / 非正圆椭圆采样数
const GP_EPS: float = 1e-6

const GP_RE_PATH_TOKEN: String = "([MmLlHhVvCcSsQqTtAaZz])|(" + GPSvgMath.GP_RE_NUMBER + ")"


# ---------------------------------------------------------------------------
# Public entry / 公共入口
# ---------------------------------------------------------------------------

# Parse an SVG text into a normalized shape spec. Payload = {"paths":[], "circles":[], "rects":[]}.
# Codes: "svg.parse_failed" (malformed XML / nothing drawable), "svg.no_geometry" (degenerate).
# 将 SVG 文本解析为归一化形状规格。载荷 = {"paths":[], "circles":[], "rects":[]}。
# 失败码："svg.parse_failed"（XML 非法/无可绘制内容）、"svg.no_geometry"（退化包围盒）。
static func gpParse(gpSvgText: String, gpSize: float = GP_SIZE_DEFAULT) -> GPIOResult:
	var gpPrims: Dictionary = _gpCollect(gpSvgText)
	if gpPrims.is_empty():
		return GPIOResult.gpFailure("svg.parse_failed", "svg.parse_failed",
				"XMLReader produced no drawable elements")
	var gpNorm: Dictionary = _gpNormalize(gpPrims, gpSize)
	if gpNorm.is_empty():
		return GPIOResult.gpFailure("svg.no_geometry", "svg.no_geometry", "")
	return GPIOResult.gpSuccessWith(gpNorm, "svg.parsed")


# ---------------------------------------------------------------------------
# Element collection / 元素收集
# ---------------------------------------------------------------------------

# Walk the XML with a transform stack; returns raw user-space primitives or {} on XML failure.
# 携变换栈遍历 XML；返回用户空间原始基元，XML 失败时返回 {}。
static func _gpCollect(gpSvgText: String) -> Dictionary:
	var gpReader: XMLParser = XMLParser.new()
	var gpErr: Error = gpReader.open_buffer(gpSvgText.to_utf8_buffer())
	if gpErr != OK:
		return {}
	var gpPaths: Array = []
	var gpCircles: Array = []
	var gpRects: Array = []
	var gpStack: Array = []  # composed matrices, innermost last / 复合矩阵栈，栈顶为最内层
	while gpReader.read() == OK:
		var gpType: int = gpReader.get_node_type()
		if gpType == XMLParser.NODE_ELEMENT:
			var gpM: Array = GPSvgMath.gpAttrTransform(gpReader)
			var gpTop: Array = _gpTopMatrix(gpStack)
			var gpCur: Array = GPSvgMath.gpMul(gpTop, gpM)
			_gpEatElement(gpReader, gpCur, gpPaths, gpCircles, gpRects)
			if not gpReader.is_empty():
				gpStack.append(gpCur)  # container (<g>/<svg>): matrix lives until its end tag
                                       # 容器元素（<g>/<svg>）：矩阵存活到其结束标签
		elif gpType == XMLParser.NODE_ELEMENT_END:
			if not gpStack.is_empty():
				gpStack.pop_back()
	if gpPaths.is_empty() and gpCircles.is_empty() and gpRects.is_empty():
		return {}
	return {"paths": gpPaths, "circles": gpCircles, "rects": gpRects}


# Dispatch one start element into primitive collectors. Unknown elements are ignored.
# 将一个起始元素分派进基元收集器；未知元素忽略。
static func _gpEatElement(gpReader: XMLParser, gpM: Array, gpPaths: Array,
		gpCircles: Array, gpRects: Array) -> void:
	var gpName: String = gpReader.get_node_name()
	match gpName:
		"path":
			var gpD: String = GPSvgMath.gpAttr(gpReader, "d")
			if gpD != "":
				_gpCollectPathD(gpD, gpM, gpPaths)
		"polyline", "polygon":
			var gpPtsAttr: String = GPSvgMath.gpAttr(gpReader, "points")
			if gpPtsAttr != "":
				var gpPts: Array = GPSvgMath.gpApplyAll(GPSvgMath.gpNums(gpPtsAttr), gpM)
				if gpPts.size() >= 2:
					gpPaths.append({"pts": gpPts, "closed": gpName == "polygon"})
		"line":
			var gpA: Array = GPSvgMath.gpApply(gpM,
					GPSvgMath.gpFirstNum(GPSvgMath.gpAttr(gpReader, "x1")),
					GPSvgMath.gpFirstNum(GPSvgMath.gpAttr(gpReader, "y1")))
			var gpB: Array = GPSvgMath.gpApply(gpM,
					GPSvgMath.gpFirstNum(GPSvgMath.gpAttr(gpReader, "x2")),
					GPSvgMath.gpFirstNum(GPSvgMath.gpAttr(gpReader, "y2")))
			gpPaths.append({"pts": [gpA, gpB], "closed": false})
		"circle":
			var gpC: Array = GPSvgMath.gpApply(gpM,
					GPSvgMath.gpFirstNum(GPSvgMath.gpAttr(gpReader, "cx")),
					GPSvgMath.gpFirstNum(GPSvgMath.gpAttr(gpReader, "cy")))
			var gpR: float = GPSvgMath.gpFirstNum(GPSvgMath.gpAttr(gpReader, "r")) \
					* GPSvgMath.gpRadiusScale(gpM)
			if gpR > GP_EPS:
				gpCircles.append({"c": gpC, "r": gpR})
		"ellipse":
			_gpCollectEllipse(gpReader, gpM, gpPaths, gpCircles)
		"rect":
			_gpCollectRect(gpReader, gpM, gpPaths, gpRects)
		_:
			pass  # <g>, <svg>, <title>, <defs>... ignored / 忽略


# Ellipse: rx==ry keeps a circle; otherwise sample the perimeter as a closed path.
# 椭圆：rx==ry 保留为圆；否则将周长采样为闭合路径。
static func _gpCollectEllipse(gpReader: XMLParser, gpM: Array,
		gpPaths: Array, gpCircles: Array) -> void:
	var gpC: Array = GPSvgMath.gpApply(gpM,
			GPSvgMath.gpFirstNum(GPSvgMath.gpAttr(gpReader, "cx")),
			GPSvgMath.gpFirstNum(GPSvgMath.gpAttr(gpReader, "cy")))
	var gpRx: float = GPSvgMath.gpFirstNum(GPSvgMath.gpAttr(gpReader, "rx"))
	var gpRy: float = GPSvgMath.gpFirstNum(GPSvgMath.gpAttr(gpReader, "ry"))
	if gpRx <= GP_EPS or gpRy <= GP_EPS:
		return
	if absf(gpRx - gpRy) <= GP_EPS * maxf(gpRx, gpRy):
		var gpR: float = gpRx * GPSvgMath.gpRadiusScale(gpM)
		gpCircles.append({"c": gpC, "r": gpR})
		return
	var gpS: float = GPSvgMath.gpRadiusScale(gpM)
	var gpPts: Array = []
	for gpI in range(GP_ELLIPSE_STEPS):
		var gpT: float = TAU * float(gpI) / float(GP_ELLIPSE_STEPS)
		var gpP: Array = GPSvgMath.gpApply(gpM, gpRx * cos(gpT), gpRy * sin(gpT))
		gpPts.append(gpP)
	gpPaths.append({"pts": gpPts, "closed": true})


# Rect: kept as a rect primitive under axis-aligned scales; rotated/skewed rects degrade to a
# closed 4-corner path (geometry correct, rect-ness intentionally dropped).
# 矩形：轴对齐缩放下保留矩形基元；带旋转/斜切的矩形退化为四角闭合路径（几何正确，
# 刻意放弃矩形属性）。
static func _gpCollectRect(gpReader: XMLParser, gpM: Array,
		gpPaths: Array, gpRects: Array) -> void:
	var gpX: float = GPSvgMath.gpFirstNum(GPSvgMath.gpAttr(gpReader, "x"))
	var gpY: float = GPSvgMath.gpFirstNum(GPSvgMath.gpAttr(gpReader, "y"))
	var gpW: float = GPSvgMath.gpFirstNum(GPSvgMath.gpAttr(gpReader, "width"))
	var gpH: float = GPSvgMath.gpFirstNum(GPSvgMath.gpAttr(gpReader, "height"))
	if gpW <= GP_EPS or gpH <= GP_EPS:
		return
	var gpAxisAligned: bool = (absf(gpM[1]) <= GP_EPS and absf(gpM[2]) <= GP_EPS
			and gpM[0] > 0.0 and gpM[3] > 0.0)
	if gpAxisAligned:
		var gpPos: Array = GPSvgMath.gpApply(gpM, gpX, gpY)
		gpRects.append({"pos": gpPos, "size": [gpW * gpM[0], gpH * gpM[3]]})
	else:
		var gpPts: Array = [
			GPSvgMath.gpApply(gpM, gpX, gpY),
			GPSvgMath.gpApply(gpM, gpX + gpW, gpY),
			GPSvgMath.gpApply(gpM, gpX + gpW, gpY + gpH),
			GPSvgMath.gpApply(gpM, gpX, gpY + gpH),
		]
		gpPaths.append({"pts": gpPts, "closed": true})


# ---------------------------------------------------------------------------
# Path data / 路径数据
# ---------------------------------------------------------------------------

# Parse the "d" attribute into transformed paths. Self-contained state machine — no lambdas
# (Godot 4.7 lambda captures reset per call; see known pitfalls). Subpath rules follow the SVG
# spec: M starts a subpath (an M mid-subpath flushes the previous one open), Z closes and
# completes it, drawing commands after Z begin a NEW subpath at the restart point, and a
# non-M first command implicitly starts at (0,0).
# 解析 "d" 属性为变换后路径。自包含状态机——不用 lambda（Godot 4.7 lambda 捕获每次调用重置，
# 见已知陷阱清单）。子路径规则遵循 SVG 规范：M 开启子路径（子路径中段的 M 会以开放态冲刷
# 上一段），Z 闭合并完结，Z 后的绘图命令从重启点开启新子路径，非 M 的首命令隐式从 (0,0) 开始。
static func _gpCollectPathD(gpD: String, gpM: Array, gpPaths: Array) -> void:
	var gpRe: RegEx = RegEx.new()
	if gpRe.compile(GP_RE_PATH_TOKEN) != OK:
		return
	var gpMatches: Array = gpRe.search_all(gpD)
	var gpCur := Vector2.ZERO
	var gpStart := Vector2.ZERO
	var gpSub: Array = []          # current subpath pts (transformed) / 当前子路径点集（已变换）
	var gpSubStarted: bool = false
	var gpLastC := Vector2.ZERO    # last cubic control / 上一段三次控制点
	var gpLastQ := Vector2.ZERO    # last quadratic control / 上一段二次控制点
	var gpHasC: bool = false
	var gpHasQ: bool = false

	var gpI: int = 0
	var gpCmd: String = ""
	var gpVals: Array = []
	var gpVi: int = 0
	while gpI <= gpMatches.size():
		var gpTok: String = ""
		if gpI < gpMatches.size():
			var gpHit: RegExMatch = gpMatches[gpI] as RegExMatch
			var gpLetter: String = str(gpHit.get_string(1))
			gpTok = gpLetter if gpLetter != "" else "N"
		gpI += 1
		if gpTok == "N":
			gpVals.append(float((gpMatches[gpI - 1] as RegExMatch).get_string(0)))
			continue
		# A command letter (or end of input) ends the previous command's parameter run.
		# 命令字母（或输入结束）终结上一命令的参数串。
		if gpCmd != "":
			gpVi = 0
			while gpVi < gpVals.size() or gpCmd == "Z" or gpCmd == "z":
				var gpNeed: int = _gpArity(gpCmd)
				if gpNeed == 0:
					gpVi = gpVals.size()  # Z consumes nothing / Z 无参数
				elif gpVi + gpNeed > gpVals.size():
					break  # dangling numbers are dropped / 悬空数字丢弃
				var gpV: Array = gpVals.slice(gpVi, gpVi + gpNeed)
				gpVi += gpNeed
				var gpRel: bool = gpCmd == gpCmd.to_lower() and gpCmd != "Z" and gpCmd != "z"
				var gpR: Array = _gpStepPath(gpCmd, gpV, gpCur, gpStart, gpSub, gpSubStarted,
						gpLastC, gpHasC, gpLastQ, gpHasQ, gpRel, gpM)
				gpCur = gpR[0] as Vector2
				gpStart = gpR[1] as Vector2
				# The step may hand back a COMPLETED subpath dict (M flush / Z close);
				# the no-flush marker is an empty dict and must not be appended.
				# 单步可能交回一个已完结的子路径字典（M 冲刷 / Z 闭合）；空字典是「无冲刷」
				# 标记，不得追加。
				if gpR[2] is Dictionary and not (gpR[2] as Dictionary).is_empty():
					gpPaths.append(gpR[2] as Dictionary)
				gpSub = gpR[3] as Array
				gpSubStarted = bool(gpR[4])
				gpLastC = gpR[5] as Vector2
				gpHasC = bool(gpR[6])
				gpLastQ = gpR[7] as Vector2
				gpHasQ = bool(gpR[8])
				if gpVi >= gpVals.size():
					break
			gpVals = []  # consumed numbers must NOT leak into the next command / 已消费数字不得泄漏到下一命令
		if gpTok != "N" and gpTok != "":
			gpCmd = gpTok
	# End of input: flush the trailing open subpath. / 输入结束：冲刷尾部的开放子路径。
	if gpSub.size() >= 2:
		gpPaths.append({"pts": gpSub, "closed": false})


# Parameter count per path command. / 各路径命令的参数个数。
static func _gpArity(gpCmd: String) -> int:
	match gpCmd:
		"H", "h", "V", "v":
			return 1
		"M", "m", "L", "l", "T", "t":
			return 2
		"C", "c", "Q", "q":
			return 6
		"S", "s":
			return 4
		"A", "a":
			return 7
		_:
			return 0


# Execute one path command instance. Returns [cur, start, flushPath|null, sub, subStarted,
# lastC, hasC, lastQ, hasQ]. flushPath is a completed {"pts","closed"} dict handed to the
# caller exactly once (M mid-subpath flush keeps it OPEN, Z closes it).
# 执行一条路径命令。返回 [cur, start, flushPath|null, sub, subStarted, lastC, hasC, lastQ,
# hasQ]。flushPath 是一次性交回调用方的完结子路径字典（子路径中段的 M 以开放态冲刷，Z 闭合）。
static func _gpStepPath(gpCmd: String, gpV: Array, gpCur: Vector2, gpStart: Vector2,
		gpSub: Array, gpSubStarted: bool, gpLastC: Vector2, gpHasC: bool,
		gpLastQ: Vector2, gpHasQ: bool, gpRel: bool, gpM: Array) -> Array:
	var gpFlush: Dictionary = {}
	match gpCmd:
		"M", "m":
			if gpSubStarted and gpSub.size() >= 2:
				gpFlush = {"pts": gpSub.duplicate(), "closed": false}
			var gpP: Vector2 = Vector2(float(gpV[0]), float(gpV[1]))
			if gpRel:
				gpP = gpCur + gpP
			gpSub = [GPSvgMath.gpApplyV(gpM, gpP)]
			gpSubStarted = true
			gpCur = gpP
			gpStart = gpP
			gpHasC = false
			gpHasQ = false
		"L", "l":
			if not gpSubStarted:
				gpSub = [GPSvgMath.gpApplyV(gpM, gpCur)]  # implicit M / 隐式起点
				gpSubStarted = true
			var gpP: Vector2 = Vector2(float(gpV[0]), float(gpV[1]))
			if gpRel:
				gpP = gpCur + gpP
			gpSub.append(GPSvgMath.gpApplyV(gpM, gpP))
			gpCur = gpP
		"H", "h":
			if not gpSubStarted:
				gpSub = [GPSvgMath.gpApplyV(gpM, gpCur)]
				gpSubStarted = true
			var gpX: float = float(gpV[0])
			if gpRel:
				gpX = gpCur.x + gpX
			gpCur = Vector2(gpX, gpCur.y)
			gpSub.append(GPSvgMath.gpApplyV(gpM, gpCur))
		"V", "v":
			if not gpSubStarted:
				gpSub = [GPSvgMath.gpApplyV(gpM, gpCur)]
				gpSubStarted = true
			var gpY: float = float(gpV[0])
			if gpRel:
				gpY = gpCur.y + gpY
			gpCur = Vector2(gpCur.x, gpY)
			gpSub.append(GPSvgMath.gpApplyV(gpM, gpCur))
		"C", "c":
			if not gpSubStarted:
				gpSub = [GPSvgMath.gpApplyV(gpM, gpCur)]
				gpSubStarted = true
			var gpP0: Vector2 = gpCur
			var gpP1: Vector2 = Vector2(float(gpV[0]), float(gpV[1]))
			var gpP2: Vector2 = Vector2(float(gpV[2]), float(gpV[3]))
			var gpP3: Vector2 = Vector2(float(gpV[4]), float(gpV[5]))
			if gpRel:
				gpP1 = gpCur + gpP1
				gpP2 = gpCur + gpP2
				gpP3 = gpCur + gpP3
			for gpI in range(1, GP_CURVE_STEPS + 1):
				var gpT: float = float(gpI) / float(GP_CURVE_STEPS)
				gpSub.append(GPSvgMath.gpApplyV(gpM,
						GPSvgMath.gpCubic(gpP0, gpP1, gpP2, gpP3, gpT)))
			gpLastC = gpP2
			gpHasC = true
			gpHasQ = false
			gpCur = gpP3
		"S", "s":
			if not gpSubStarted:
				gpSub = [GPSvgMath.gpApplyV(gpM, gpCur)]
				gpSubStarted = true
			var gpP0: Vector2 = gpCur
			var gpP1: Vector2 = gpCur * 2.0 - gpLastC if gpHasC else gpCur
			var gpP2: Vector2 = Vector2(float(gpV[0]), float(gpV[1]))
			var gpP3: Vector2 = Vector2(float(gpV[2]), float(gpV[3]))
			if gpRel:
				gpP2 = gpCur + gpP2
				gpP3 = gpCur + gpP3
			for gpI in range(1, GP_CURVE_STEPS + 1):
				var gpT: float = float(gpI) / float(GP_CURVE_STEPS)
				gpSub.append(GPSvgMath.gpApplyV(gpM,
						GPSvgMath.gpCubic(gpP0, gpP1, gpP2, gpP3, gpT)))
			gpLastC = gpP2
			gpHasC = true
			gpHasQ = false
			gpCur = gpP3
		"Q", "q":
			if not gpSubStarted:
				gpSub = [GPSvgMath.gpApplyV(gpM, gpCur)]
				gpSubStarted = true
			var gpP0: Vector2 = gpCur
			var gpP1: Vector2 = Vector2(float(gpV[0]), float(gpV[1]))
			var gpP2: Vector2 = Vector2(float(gpV[2]), float(gpV[3]))
			if gpRel:
				gpP1 = gpCur + gpP1
				gpP2 = gpCur + gpP2
			for gpI in range(1, GP_CURVE_STEPS + 1):
				var gpT: float = float(gpI) / float(GP_CURVE_STEPS)
				gpSub.append(GPSvgMath.gpApplyV(gpM,
						GPSvgMath.gpQuad(gpP0, gpP1, gpP2, gpT)))
			gpLastQ = gpP1
			gpHasQ = true
			gpHasC = false
			gpCur = gpP2
		"T", "t":
			if not gpSubStarted:
				gpSub = [GPSvgMath.gpApplyV(gpM, gpCur)]
				gpSubStarted = true
			var gpP0: Vector2 = gpCur
			var gpP1: Vector2 = gpCur * 2.0 - gpLastQ if gpHasQ else gpCur
			var gpP2: Vector2 = Vector2(float(gpV[0]), float(gpV[1]))
			if gpRel:
				gpP2 = gpCur + gpP2
			for gpI in range(1, GP_CURVE_STEPS + 1):
				var gpT: float = float(gpI) / float(GP_CURVE_STEPS)
				gpSub.append(GPSvgMath.gpApplyV(gpM,
						GPSvgMath.gpQuad(gpP0, gpP1, gpP2, gpT)))
			gpLastQ = gpP1
			gpHasQ = true
			gpHasC = false
			gpCur = gpP2
		"A", "a":
			if not gpSubStarted:
				gpSub = [GPSvgMath.gpApplyV(gpM, gpCur)]
				gpSubStarted = true
			var gpP1: Vector2 = Vector2(float(gpV[5]), float(gpV[6]))
			if gpRel:
				gpP1 = gpCur + gpP1
			var gpPts: Array = GPSvgMath.gpArcPoints(gpCur, float(gpV[0]), float(gpV[1]),
					float(gpV[2]), float(gpV[3]) > 0.5, float(gpV[4]) > 0.5, gpP1)
			for gpP in gpPts:
				gpSub.append(GPSvgMath.gpApplyV(gpM, gpP as Vector2))
			gpCur = gpP1
			gpHasC = false
			gpHasQ = false
		"Z", "z":
			if gpSub.size() >= 2:
				var gpZSub: Array = gpSub.duplicate()
				gpZSub.append(gpZSub[0])
				gpFlush = {"pts": gpZSub, "closed": true}
				gpSub = []
				gpSubStarted = false
			gpCur = gpStart
		_:
			pass
	return [gpCur, gpStart, gpFlush, gpSub, gpSubStarted, gpLastC, gpHasC, gpLastQ, gpHasQ]


# ---------------------------------------------------------------------------
# Normalization / 归一化
# ---------------------------------------------------------------------------

# Fit the content bbox into a 0..SIZE box, aspect preserved, centered. Circles keep their radius
# (scaled by the uniform factor). Returns {} on degenerate geometry.
# 将内容包围盒等比缩放、居中放入 0..SIZE 框。圆保留半径（按等比因子缩放）。几何退化时返回 {}。
static func _gpNormalize(gpPrims: Dictionary, gpSize: float) -> Dictionary:
	var gpMin := Vector2(INF, INF)
	var gpMax := Vector2(-INF, -INF)
	var gpPaths: Array = gpPrims.get("paths", [])
	var gpCircles: Array = gpPrims.get("circles", [])
	var gpRects: Array = gpPrims.get("rects", [])
	for gpP in gpPaths:
		for gpPt in (gpP as Dictionary).get("pts", []):
			var gpV: Array = gpPt as Array
			var gpVec := Vector2(float(gpV[0]), float(gpV[1]))
			gpMin = gpMin.min(gpVec)
			gpMax = gpMax.max(gpVec)
	for gpC in gpCircles:
		var gpCd: Dictionary = gpC as Dictionary
		var gpCc: Array = gpCd.get("c", [0.0, 0.0]) as Array
		var gpR: float = float(gpCd.get("r", 0.0))
		gpMin = gpMin.min(Vector2(float(gpCc[0]) - gpR, float(gpCc[1]) - gpR))
		gpMax = gpMax.max(Vector2(float(gpCc[0]) + gpR, float(gpCc[1]) + gpR))
	for gpRd in gpRects:
		var gpRr: Dictionary = gpRd as Dictionary
		var gpPos: Array = gpRr.get("pos", [0.0, 0.0]) as Array
		var gpSz: Array = gpRr.get("size", [0.0, 0.0]) as Array
		gpMin = gpMin.min(Vector2(float(gpPos[0]), float(gpPos[1])))
		gpMax = gpMax.max(Vector2(float(gpPos[0]) + float(gpSz[0]),
				float(gpPos[1]) + float(gpSz[1])))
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
	var gpOutRects: Array = []
	for gpRd in gpRects:
		var gpRr: Dictionary = gpRd as Dictionary
		var gpPos: Array = gpRr.get("pos", [0.0, 0.0]) as Array
		var gpSz: Array = gpRr.get("size", [0.0, 0.0]) as Array
		gpOutRects.append({
			"pos": [gpS * float(gpPos[0]) + gpOffX, gpS * float(gpPos[1]) + gpOffY],
			"size": [gpS * float(gpSz[0]), gpS * float(gpSz[1])],
		})
	return {"paths": gpOutPaths, "circles": gpOutCircles, "rects": gpOutRects}


static func _gpTopMatrix(gpStack: Array) -> Array:
	if gpStack.is_empty():
		return [1.0, 0.0, 0.0, 1.0, 0.0, 0.0]
	return gpStack.back() as Array
