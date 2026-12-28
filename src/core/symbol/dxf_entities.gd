class_name GPDxfEntities
extends RefCounted

# Copyright © 2026 Jonson Wang
# Pure static evaluators for the DXF entity families added in the W20 0A batch: SPLINE
# (weighted de Boor), TEXT/MTEXT info, ATTDEF info and the ATTDEF -> property-schema mapping.
# Mirrors the py-side authorities EXACTLY — the parity contract lives on each function:
#   gpSplinePath      <-> tools/dxf2svg.py _spline_to_path (uniform parameter grid n=24)
#   gpTextInfo        <-> tools/dxf2svg.py _text_element + svg_to_gpsym.py <text> branch
#   gpAttdefInfo      <-> tools/dxf2svg.py ATTDEF meta branch
#   gpSchemaFromAttrs <-> tools/make_symbol_pack.py _schema_from_attrs
# W20 0A 批次新增 DXF 实体族的纯静态求值器：SPLINE（加权 de Boor）、TEXT/MTEXT 信息、
# ATTDEF 信息与 ATTDEF -> 属性 schema 映射。与 py 侧权威逐条镜像 —— parity 契约随函数注明。
#
# Lives in CORE: no FileAccess, no autoload, no Node.
# 位于 CORE：不碰 FileAccess、零 autoload、零 Node。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

const GP_SPLINE_SAMPLES: int = 24  # must match dxf2svg._spline_to_path(n=24) / 须与 py 侧一致
const GP_EPS: float = 1e-6


# ---------------------------------------------------------------------------
# SPLINE — weighted de Boor / 加权 de Boor
# ---------------------------------------------------------------------------

# Evaluate one SPLINE entity into a sampled open path appended to gpPaths (y-flipped at
# emit like every converter). Uniform parameter grid over [knots[deg], knots[n_ctrl]],
# n = GP_SPLINE_SAMPLES — mirrors dxf2svg._spline_to_path. Group codes: 10/20 control
# points (ordered), 40 knots (ordered), 41 weights (ordered), 71 degree, 70 flags.
# Missing knots -> uniform clamped vector; missing weights -> 1.0; degree < 1, too few
# control points or an empty knot domain is an honest skip (nothing appended).
# 把一条 SPLINE 实体求值为采样开放路径追加进 gpPaths（输出时翻转 y，与所有转换器一致）。
# 节点域 [knots[deg], knots[n_ctrl]] 上的均匀参数网格，n = GP_SPLINE_SAMPLES —— 镜像
# dxf2svg._spline_to_path。组码：10/20 控制点（有序）、40 节点（有序）、**41 权重**（有序 ——
# DXF 权重码是 41 而非 42；42 是节点容差；经 ezdxf 1.4.5 往返实测）、71 次数、70 旗标。
# 节点缺失 -> 均匀钳位向量；权重缺失 -> 1.0；次数 < 1、控制点不足或
# 节点域为空为诚实跳过（不追加）。
static func gpSplinePath(gpPairs: Array, gpPaths: Array) -> void:
	var gpCtrl: Array = []      # [[x, y], ...] in DXF order / 按 DXF 顺序
	var gpKnots: Array = []     # [float, ...]
	var gpWeights: Array = []   # [float, ...]
	var gpDeg: int = 0
	for gpPair in gpPairs:
		var gpArr: Array = gpPair as Array
		var gpCode: int = int(gpArr[0])
		var gpVal: String = str(gpArr[1])
		match gpCode:
			10:
				gpCtrl.append([gpVal.to_float(), 0.0])
			20:
				if not gpCtrl.is_empty():
					(gpCtrl[gpCtrl.size() - 1] as Array)[1] = gpVal.to_float()
			40:
				gpKnots.append(gpVal.to_float())
			41:
				# DXF SPLINE weights are group code 41 — 42 is the knot tolerance (verified
				# against ezdxf 1.4.5 round-trips; the py authority reads the same slot via
				# e.weights).
				# DXF SPLINE 权重是组码 41 —— 42 是节点容差（经 ezdxf 1.4.5 往返实测；py 权威
				# 经 e.weights 读同一槽位）。
				gpWeights.append(gpVal.to_float())
			71:
				gpDeg = gpVal.to_int()
	if gpDeg < 1 or gpCtrl.size() <= gpDeg:
		return  # honest skip: no evaluatable spline / 诚实跳过：无可求值样条
	var gpN: int = gpCtrl.size()
	var gpKnotList: Array = gpKnots if gpKnots.size() == gpN + gpDeg + 1 \
			else _gpClampedKnots(gpN, gpDeg)
	var gpWeightList: Array = gpWeights if gpWeights.size() == gpN \
			else _gpOnes(gpN)
	var gpT0: float = float(gpKnotList[gpDeg])
	var gpT1: float = float(gpKnotList[gpN])
	if gpT1 - gpT0 <= GP_EPS:
		return  # empty knot domain / 节点域为空
	var gpPts: Array = []
	for gpI in range(GP_SPLINE_SAMPLES):
		var gpT: float = gpT0 + (gpT1 - gpT0) * float(gpI) / float(GP_SPLINE_SAMPLES - 1)
		var gpEval: Vector2 = _gpDeBoor(gpDeg, gpCtrl, gpWeightList, gpKnotList, gpT)
		gpPts.append([gpEval.x, -gpEval.y])
	gpPaths.append({"pts": gpPts, "closed": false})


# Uniform clamped knot vector — mirrors dxf2svg._clamped_knots.
# 均匀钳位节点向量 —— 镜像 dxf2svg._clamped_knots。
static func _gpClampedKnots(gpN: int, gpDeg: int) -> Array:
	var gpOut: Array = []
	for gpI in range(gpN + gpDeg + 1):
		if gpI <= gpDeg:
			gpOut.append(0.0)
		elif gpI < gpN:
			gpOut.append(float(gpI - gpDeg))
		else:
			gpOut.append(float(gpN - gpDeg))
	return gpOut


static func _gpOnes(gpN: int) -> Array:
	var gpOut: Array = []
	for gpI in range(gpN):
		gpOut.append(1.0)
	return gpOut


# Weighted de Boor evaluation — mirrors dxf2svg._de_boor (same span search, same
# degenerate-denominator and degenerate-weight guards).
# 加权 de Boor 求值 —— 镜像 dxf2svg._de_boor（同跨度搜索、同退化分母与退化权重护栏）。
static func _gpDeBoor(gpDeg: int, gpPts: Array, gpWeights: Array, gpKnots: Array,
		gpT: float) -> Vector2:
	var gpN: int = gpPts.size()
	var gpK: int = gpDeg
	while gpK < gpN - 1 and gpT >= float(gpKnots[gpK + 1]):
		gpK += 1
	var gpDx: Array = []
	var gpDy: Array = []
	var gpDw: Array = []
	for gpJ in range(gpDeg + 1):
		var gpIdx: int = gpK - gpDeg + gpJ
		var gpP: Array = gpPts[gpIdx] as Array
		var gpW: float = float(gpWeights[gpIdx])
		gpDx.append(float(gpP[0]) * gpW)
		gpDy.append(float(gpP[1]) * gpW)
		gpDw.append(gpW)
	for gpR in range(1, gpDeg + 1):
		for gpJ in range(gpDeg, gpR - 1, -1):
			var gpI: int = gpK - gpDeg + gpJ
			var gpDen: float = float(gpKnots[gpI + gpDeg + 1 - gpR]) - float(gpKnots[gpI])
			var gpAlpha: float = 0.0 if absf(gpDen) < 1e-12 \
					else (gpT - float(gpKnots[gpI])) / gpDen
			gpDx[gpJ] = (1.0 - gpAlpha) * float(gpDx[gpJ - 1]) + gpAlpha * float(gpDx[gpJ])
			gpDy[gpJ] = (1.0 - gpAlpha) * float(gpDy[gpJ - 1]) + gpAlpha * float(gpDy[gpJ])
			gpDw[gpJ] = (1.0 - gpAlpha) * float(gpDw[gpJ - 1]) + gpAlpha * float(gpDw[gpJ])
	if float(gpDw[gpDeg]) <= 1e-12:
		return Vector2.ZERO  # degenerate weight / 退化权重
	return Vector2(float(gpDx[gpDeg]) / float(gpDw[gpDeg]),
			float(gpDy[gpDeg]) / float(gpDw[gpDeg]))


# ---------------------------------------------------------------------------
# TEXT / MTEXT — 文字信息
# ---------------------------------------------------------------------------

# One TEXT or MTEXT entity -> {"pos": [x, -y], "text": str, "size": height, "rot": -deg}.
# rot is the FLIPPED-space angle (DXF y-up CCW degrees negated by the y-flip — same
# flip-cancellation rule as the ARC sweep), so the painter draws it as-is in y-down space.
# MTEXT assembles its text from ordered code-3 chunks plus the final code-1 chunk.
# Degenerate (blank text or height <= eps) honestly returns {}.
# 一条 TEXT 或 MTEXT 实体 -> {"pos": [x, -y], "text": 字符串, "size": 高度, "rot": -度数}。
# rot 是**翻转空间**角度（DXF y-up 逆时针度数被 y 翻转取反 —— 与 ARC sweep 同一翻转相消
# 规则），painter 因此在 y-down 空间原样使用。MTEXT 文本由有序组码 3 块 + 末块组码 1 拼装。
# 退化（空白文本或高度 <= eps）诚实返回 {}。
static func gpTextInfo(gpPairs: Array, gpIsMText: bool) -> Dictionary:
	var gpText: String = ""
	var gpHeight: float = 0.0
	var gpRotDeg: float = 0.0
	var gpX: float = 0.0
	var gpY: float = 0.0
	for gpPair in gpPairs:
		var gpArr: Array = gpPair as Array
		var gpCode: int = int(gpArr[0])
		var gpVal: String = str(gpArr[1])
		match gpCode:
			1:
				gpText += gpVal
			3:
				if gpIsMText:
					gpText += gpVal
			10:
				gpX = gpVal.to_float()
			20:
				gpY = gpVal.to_float()
			40:
				gpHeight = gpVal.to_float()
			50:
				gpRotDeg = gpVal.to_float()
	if gpText.strip_edges() == "" or gpHeight <= GP_EPS:
		return {}  # honest skip / 诚实跳过
	return {
		"pos": [gpX, -gpY],
		"text": gpText,
		"size": gpHeight,
		"rot": -gpRotDeg,
	}


# ---------------------------------------------------------------------------
# ATTDEF — 属性定义
# ---------------------------------------------------------------------------

# One ATTDEF entity -> {"tag", "prompt", "default", "pos": [x, y] raw DXF, "height",
# "invisible"} (pos is RAW y-up like the py meta arrays; the tag is the schema anchor,
# not geometry). Codes: 2 tag, 3 prompt, 1 default text, 10/20 insert, 40 height,
# 70 flags (bit 1 = invisible).
# 一条 ATTDEF 实体 -> {"tag", "prompt", "default", "pos": [x, y] 原始 DXF, "height",
# "invisible"}（pos 为原始 y-up，与 py 元数据数组一致；tag 是 schema 锚点而非几何）。
# 组码：2 tag、3 prompt、1 缺省文本、10/20 插入点、40 高度、70 旗标（位 1 = 不可见）。
static func gpAttdefInfo(gpPairs: Array) -> Dictionary:
	var gpTag: String = ""
	var gpPrompt: String = ""
	var gpDefault: String = ""
	var gpHeight: float = 0.0
	var gpFlags: int = 0
	for gpPair in gpPairs:
		var gpArr: Array = gpPair as Array
		var gpCode: int = int(gpArr[0])
		var gpVal: String = str(gpArr[1])
		match gpCode:
			1:
				gpDefault = gpVal
			2:
				gpTag = gpVal
			3:
				gpPrompt = gpVal
			40:
				gpHeight = gpVal.to_float()
			70:
				gpFlags = gpVal.to_int()
	if gpTag.strip_edges() == "":
		return {}  # honest skip: a tagless ATTDEF anchors nothing / 诚实跳过：无 tag 不成锚
	return {
		"tag": gpTag,
		"prompt": gpPrompt,
		"default": gpDefault,
		"height": gpHeight,
		"invisible": (gpFlags & 1) == 1,
	}


# ---------------------------------------------------------------------------
# ATTDEF list -> property schema / ATTDEF 列表 -> 属性 schema
# ---------------------------------------------------------------------------

# ATTDEF info list -> GPPropertySchema dict, mirroring tools/make_symbol_pack.py
# _schema_from_attrs EXACTLY: key = tag lowercased with [^a-z0-9]+ collapsed to "_" and
# trimmed, label = prompt (or the raw tag when blank), default = the default text,
# duplicates by normalized key dropped (the draft schema refuses duplicates).
# ATTDEF 信息列表 -> GPPropertySchema 字典，与 tools/make_symbol_pack.py 的
# _schema_from_attrs **逐条镜像**：key = tag 小写、[^a-z0-9]+ 折叠为 "_" 并去首尾；
# label = prompt（空则用原始 tag）；default = 缺省文本；归一后同键的重复项丢弃
#（草稿 schema 拒绝重复键）。
static func gpSchemaFromAttrs(gpAttrs: Array) -> Dictionary:
	var gpFields: Array = []
	var gpSeen: Dictionary = {}
	for gpA in gpAttrs:
		var gpAd: Dictionary = gpA as Dictionary
		var gpTag: String = str(gpAd.get("tag", "")).strip_edges()
		if gpTag == "":
			continue
		var gpKey: String = _gpAttrKey(gpTag)
		if gpKey == "" or gpSeen.has(gpKey):
			continue
		gpSeen[gpKey] = true
		var gpPrompt: String = str(gpAd.get("prompt", ""))
		gpFields.append({
			"key": gpKey,
			"label": gpPrompt if gpPrompt != "" else gpTag,
			"default": str(gpAd.get("default", "")),
		})
	return {"version": 1, "fields": gpFields}


# GD mirror of the CLI's re.sub(r"[^a-z0-9]+", "_", tag.lower()).strip("_").
# CLI 正则 key 归一的 GD 镜像。
static func _gpAttrKey(gpTag: String) -> String:
	var gpLower: String = gpTag.to_lower()
	var gpRe: RegEx = RegEx.new()
	if gpRe.compile("[^a-z0-9]+") != OK:
		return ""
	var gpKey: String = gpRe.sub(gpLower, "_", true)
	while gpKey.begins_with("_"):
		gpKey = gpKey.substr(1)
	while gpKey.ends_with("_"):
		gpKey = gpKey.substr(0, gpKey.length() - 1)
	return gpKey
