class_name GPSvgMath
extends RefCounted
# Copyright © 2026 Jonson Wang
# Math/transform half of the SVG import parser (ADR-51 D2): affine matrix composition and
# application, attribute reading, number extraction, arc endpoint->center sampling, and Bézier
# evaluation. Pure functions only — no FileAccess, no autoload, no Node. Split from
# GPSvgSymbolParser so both stay under the 500-line file budget (ADR-47).
# SVG 导入解析器的数学/变换半边（ADR-51 D2）：仿射矩阵复合与应用、属性读取、数字提取、
# 弧端点->圆心采样与贝塞尔求值。纯函数——不碰 FileAccess、零 autoload、零 Node。
# 从 GPSvgSymbolParser 拆出，使两者都保持在 500 行文件预算之内（ADR-47）。

const GP_EPS: float = 1e-6
const GP_ARC_STEPS: int = 18        # arc samples, matches the Python tool / 弧采样数，与 Python 工具一致

const GP_RE_TRANSFORM: String = "([a-zA-Z]+)\\s*\\(([^)]*)\\)"
const GP_RE_NUMBER: String = "[-+]?(?:\\d*\\.\\d+|\\d+)(?:[eE][-+]?\\d+)?"


# ---------------------------------------------------------------------------
# Attributes / 属性
# ---------------------------------------------------------------------------

# Safe attribute read (get_named_attribute_value errors on missing keys).
# 安全读取属性（get_named_attribute_value 对缺失键会报引擎错误）。
static func gpAttr(gpReader: XMLParser, gpKey: String) -> String:
	for gpI in range(gpReader.get_attribute_count()):
		if gpReader.get_attribute_name(gpI) == gpKey:
			return gpReader.get_attribute_value(gpI)
	return ""


# ---------------------------------------------------------------------------
# Numbers / 数字
# ---------------------------------------------------------------------------

# Extract every numeric literal from a string (SVG number grammar, incl. exponents).
# 提取字符串中的全部数字字面量（SVG 数字文法，含指数）。
static func gpNums(gpText: String) -> Array:
	var gpRe: RegEx = RegEx.new()
	if gpRe.compile(GP_RE_NUMBER) != OK:
		return []
	var gpOut: Array = []
	for gpHit in gpRe.search_all(gpText):
		gpOut.append(float((gpHit as RegExMatch).get_string(0)))
	return gpOut


static func gpFirstNum(gpText: String) -> float:
	var gpArr: Array = gpNums(gpText)
	if gpArr.is_empty():
		return 0.0
	return float(gpArr[0])


static func gpN(gpArr: Array, gpIdx: int, gpDefault: float = 0.0) -> float:
	if gpIdx < gpArr.size():
		return float(gpArr[gpIdx])
	return gpDefault


# ---------------------------------------------------------------------------
# Affine transforms / 仿射变换
# ---------------------------------------------------------------------------

# Parse the transform attribute into a composed matrix [a,b,c,d,e,f] (SVG order). Subset:
# translate / scale / rotate(含圆心) / matrix. Mirrors the Python tool's _parse_transform.
# 解析 transform 属性为复合矩阵 [a,b,c,d,e,f]（SVG 顺序）。子集：translate / scale /
# rotate(含圆心) / matrix，与 Python 工具的 _parse_transform 一致。
static func gpAttrTransform(gpReader: XMLParser) -> Array:
	var gpRaw: String = gpAttr(gpReader, "transform")
	var gpM: Array = [1.0, 0.0, 0.0, 1.0, 0.0, 0.0]
	if gpRaw == "":
		return gpM
	var gpRe: RegEx = RegEx.new()
	if gpRe.compile(GP_RE_TRANSFORM) != OK:
		return gpM
	for gpHit in gpRe.search_all(gpRaw):
		var gpName: String = str((gpHit as RegExMatch).get_string(1))
		var gpNumsArr: Array = gpNums(str((gpHit as RegExMatch).get_string(2)))
		match gpName:
			"translate":
				gpM = gpMul(gpM, [1.0, 0.0, 0.0, 1.0, gpN(gpNumsArr, 0), gpN(gpNumsArr, 1)])
			"scale":
				var gpSx: float = gpN(gpNumsArr, 0, 1.0)
				var gpSy: float = gpN(gpNumsArr, 1, gpSx)
				gpM = gpMul(gpM, [gpSx, 0.0, 0.0, gpSy, 0.0, 0.0])
			"rotate":
				var gpAng: float = deg_to_rad(gpN(gpNumsArr, 0))
				var gpCx: float = gpN(gpNumsArr, 1)
				var gpCy: float = gpN(gpNumsArr, 2)
				gpM = gpMul(gpM, [1.0, 0.0, 0.0, 1.0, gpCx, gpCy])
				gpM = gpMul(gpM, [cos(gpAng), sin(gpAng), -sin(gpAng), cos(gpAng), 0.0, 0.0])
				gpM = gpMul(gpM, [1.0, 0.0, 0.0, 1.0, -gpCx, -gpCy])
			"matrix":
				if gpNumsArr.size() >= 6:
					gpM = gpMul(gpM, [float(gpNumsArr[0]), float(gpNumsArr[1]),
							float(gpNumsArr[2]), float(gpNumsArr[3]), float(gpNumsArr[4]),
							float(gpNumsArr[5])])
			_:
				pass  # skewX/skewY out of the documented subset / 斜切不在文档化子集内
	return gpM


# Compose m∘n (apply n first, then m) in [a,b,c,d,e,f] form. Mirrors the Python tool's _mul.
# 复合 m∘n（先 n 后 m），[a,b,c,d,e,f] 形式，与 Python 工具的 _mul 一致。
static func gpMul(gpM: Array, gpN2: Array) -> Array:
	if gpM.size() != 6:
		return [1.0, 0.0, 0.0, 1.0, 0.0, 0.0]
	if gpN2.size() != 6:
		return gpM.duplicate()
	return [
		gpM[0] * gpN2[0] + gpM[2] * gpN2[1],
		gpM[1] * gpN2[0] + gpM[3] * gpN2[1],
		gpM[0] * gpN2[2] + gpM[2] * gpN2[3],
		gpM[1] * gpN2[2] + gpM[3] * gpN2[3],
		gpM[0] * gpN2[4] + gpM[2] * gpN2[5] + gpM[4],
		gpM[1] * gpN2[4] + gpM[3] * gpN2[5] + gpM[5],
	]


static func gpApply(gpM: Array, gpX: float, gpY: float) -> Array:
	return [gpM[0] * gpX + gpM[2] * gpY + gpM[4], gpM[1] * gpX + gpM[3] * gpY + gpM[5]]


static func gpApplyV(gpM: Array, gpP: Vector2) -> Array:
	return [gpM[0] * gpP.x + gpM[2] * gpP.y + gpM[4], gpM[1] * gpP.x + gpM[3] * gpP.y + gpM[5]]


# Apply a matrix to a flat [x0, y0, x1, y1, ...] number list (polyline points attribute).
# 将矩阵应用于扁平 [x0, y0, x1, y1, ...] 数字串（polyline 的 points 属性）。
static func gpApplyAll(gpFlatNums: Array, gpM: Array) -> Array:
	var gpOut: Array = []
	var gpI: int = 0
	while gpI + 1 < gpFlatNums.size():
		gpOut.append(gpApply(gpM, float(gpFlatNums[gpI]), float(gpFlatNums[gpI + 1])))
		gpI += 2
	return gpOut


# Radius scaling under a transform: uniform scale -> |a|-equivalent via sqrt(|det|) (documented
# approximation for the non-uniform case). / 变换下的半径缩放：经 sqrt(|det|) 表达（非均匀情形
# 属文档化近似）。
static func gpRadiusScale(gpM: Array) -> float:
	var gpDet: float = absf(gpM[0] * gpM[3] - gpM[1] * gpM[2])
	return sqrt(maxf(gpDet, GP_EPS))


# ---------------------------------------------------------------------------
# Arc sampling (SVG spec F.6) / 弧采样（SVG 规范 F.6）
# ---------------------------------------------------------------------------

# Endpoint -> center parameterization; returns seg+1 samples INCLUDING the arc start point
# (which duplicates the current point), matching tools/svg_to_gpsym.py exactly.
# 端点 -> 圆心参数化；返回 seg+1 个采样点（含与当前点重复的弧起点），与 tools/svg_to_gpsym.py
# 完全一致。
static func gpArcPoints(gpP0: Vector2, gpRx: float, gpRy: float, gpRotDeg: float,
		gpLarge: bool, gpSweep: bool, gpP1: Vector2) -> Array:
	if gpRx <= GP_EPS or gpRy <= GP_EPS:
		return [gpP1]
	var gpRx2: float = absf(gpRx)
	var gpRy2: float = absf(gpRy)
	var gpPhi: float = deg_to_rad(gpRotDeg)
	var gpCosP: float = cos(gpPhi)
	var gpSinP: float = sin(gpPhi)
	var gpDx: float = (gpP0.x - gpP1.x) / 2.0
	var gpDy: float = (gpP0.y - gpP1.y) / 2.0
	var gpX1: float = gpCosP * gpDx + gpSinP * gpDy
	var gpY1: float = -gpSinP * gpDx + gpCosP * gpDy
	var gpLam: float = (gpX1 * gpX1) / (gpRx2 * gpRx2) + (gpY1 * gpY1) / (gpRy2 * gpRy2)
	if gpLam > 1.0:
		var gpS: float = sqrt(gpLam)
		gpRx2 *= gpS
		gpRy2 *= gpS
	var gpSign: float = 1.0 if (gpLarge != gpSweep) else -1.0
	var gpNum: float = gpRx2 * gpRx2 * gpRy2 * gpRy2 - gpRx2 * gpRx2 * gpY1 * gpY1 \
			- gpRy2 * gpRy2 * gpX1 * gpX1
	var gpDen: float = gpRx2 * gpRx2 * gpY1 * gpY1 + gpRy2 * gpRy2 * gpX1 * gpX1
	var gpCo: float = 0.0
	if gpDen > GP_EPS:
		gpCo = gpSign * sqrt(maxf(gpNum / gpDen, 0.0))
	var gpCx0: float = gpCo * gpRx2 * gpY1 / gpRy2
	var gpCy0: float = -gpCo * gpRy2 * gpX1 / gpRx2
	var gpCx: float = gpCosP * gpCx0 - gpSinP * gpCy0 + (gpP0.x + gpP1.x) / 2.0
	var gpCy: float = gpSinP * gpCx0 + gpCosP * gpCy0 + (gpP0.y + gpP1.y) / 2.0
	var gpTheta: float = gpAngle((gpX1 - gpCx0) / gpRx2, (gpY1 - gpCy0) / gpRy2)
	var gpDt: float = gpAngle((-gpX1 - gpCx0) / gpRx2, (-gpY1 - gpCy0) / gpRy2) - gpTheta
	if not gpSweep and gpDt > 0.0:
		gpDt = gpDt - TAU
	elif gpSweep and gpDt < 0.0:
		gpDt = gpDt + TAU
	var gpOut: Array = []
	for gpI in range(GP_ARC_STEPS + 1):
		var gpT: float = gpTheta + gpDt * float(gpI) / float(GP_ARC_STEPS)
		var gpEx: float = gpCosP * gpRx2 * cos(gpT) - gpSinP * gpRy2 * sin(gpT) + gpCx
		var gpEy: float = gpSinP * gpRx2 * cos(gpT) + gpCosP * gpRy2 * sin(gpT) + gpCy
		gpOut.append(Vector2(gpEx, gpEy))
	return gpOut


# atan2 in [0, 2*pi), same branch convention as the Python tool's ang().
# atan2 映射到 [0, 2*pi)，与 Python 工具的 ang() 同一分支约定。
static func gpAngle(gpUx: float, gpUy: float) -> float:
	var gpA: float = atan2(gpUy, gpUx)
	if gpA < 0.0:
		gpA += TAU
	return gpA


# ---------------------------------------------------------------------------
# Bézier evaluation / 贝塞尔求值
# ---------------------------------------------------------------------------

static func gpCubic(gpP0: Vector2, gpP1: Vector2, gpP2: Vector2, gpP3: Vector2,
		gpT: float) -> Vector2:
	var gpU: float = 1.0 - gpT
	return gpU * gpU * gpU * gpP0 + 3.0 * gpU * gpU * gpT * gpP1 \
			+ 3.0 * gpU * gpT * gpT * gpP2 + gpT * gpT * gpT * gpP3


static func gpQuad(gpP0: Vector2, gpP1: Vector2, gpP2: Vector2, gpT: float) -> Vector2:
	var gpU: float = 1.0 - gpT
	return gpU * gpU * gpP0 + 2.0 * gpU * gpT * gpP1 + gpT * gpT * gpP2
