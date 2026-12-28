class_name GPDxfBlocks
extends RefCounted
# Copyright © 2026 Jonson Wang
# BLOCKS-section collector + recursive INSERT expansion for the in-app DXF block-splitting
# import path (W18 追加，用户实测需求：拖入库型 DXF -> 每块一个条目 -> 批量生成图元).
# Semantics mirror the py-side authority tools/dxf2svg.py default mode: one symbol per named
# BLOCK; anonymous "*" blocks and SKIP_PREFIXES ("__", "A$") blocks are skipped; nested
# INSERTs are recursively flattened with their transforms applied (ezdxf
# disassemble.recursive_decompose equivalent); empty blocks yield nothing.
# BLOCKS 段收集器 + 递归 INSERT 展开（应用内 DXF 块拆分导入路径，W18 追加）。语义对齐
# py 侧权威 tools/dxf2svg.py 缺省模式：每个命名块一个图元；"*" 匿名块与 SKIP_PREFIXES
# （"__"、"A$"）块跳过；嵌套 INSERT 递归展平并应用变换（等价 ezdxf
# disassemble.recursive_decompose）；空块不产出。
#
# Transform domain / 变换域：
# All geometry stays in the raw DXF y-up domain at this layer — entity group codes are
# transformed IN PLACE (points (10,20)/(11,21) affinely, radius 40 by the uniform scale,
# ARC angles 50/51 by the rotation), so the existing conversion functions in
# GPDxfSymbolParser consume expanded entities exactly like modelspace ones and the y-flip
# stays a single concern at their emit time. Non-uniform INSERT scale (41 != 42) cannot keep
# CIRCLE/ARC circle semantics and is honestly skipped (counted, not silent).
# 本层所有几何保持 DXF y-up 原始域 —— 实体组码**就地变换**（点 (10,20)/(11,21) 仿射、半径
# 40 乘等比缩放、ARC 角 50/51 加旋转），GPDxfSymbolParser 既有转换函数于是像消费模型空间
# 实体一样消费展开实体，y 翻转仍只在它们的输出时刻单一关注。非等比 INSERT 缩放（41 != 42）
# 无法保持 CIRCLE/ARC 圆语义，诚实跳过（计数，绝不静默）。
#
# Lives in CORE: no FileAccess, no autoload, no Node.
# 位于 CORE：不碰 FileAccess、零 autoload、零 Node。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

const GP_SKIP_PREFIXES: Array[String] = ["*", "__", "A$"]
const GP_MAX_DEPTH: int = 16

# Skipped-INSERT accounting returned alongside the expansion: {nonuniform: int, missing: int,
# arrayed: int}. / 展开时一并返回的跳过计数：{nonuniform, missing, arrayed}。
const GP_SKIP_KEYS: Array[String] = ["nonuniform", "missing", "arrayed"]


# ---------------------------------------------------------------------------
# BLOCKS section / BLOCKS 段
# ---------------------------------------------------------------------------

# Collect the BLOCKS section as {blockName: {"base": [bx, by], "ents": [entity, ...]}} where
# each entity is an ordered [[code, value], ...] array starting with its (0, TYPE) pair and
# "base" is the block's origin point (group codes 10/20 on the BLOCK header) — INSERT
# expansion MUST subtract it before applying the reference transform (DXF semantics:
# p_world = insert + R*S*(p_block - base)). The BLOCK header pair itself is NOT part of an
# entity list; skipped-prefix blocks are consumed but not stored.
# 收集 BLOCKS 段为 {块名: {"base": [bx, by], "ents": [实体, ...]}}，实体为有序
# [[组码, 值], ...] 数组、以 (0, TYPE) 对开头；"base" 为块基点（BLOCK 头组码 10/20）——
# INSERT 展开必须在应用引用变换**之前**减去它（DXF 语义：p_world = insert + R*S*(p_block -
# base)）。BLOCK 头对不进实体表；命中跳过前缀的块照常消费但不入库。
static func gpCollect(gpPairs: Array) -> Dictionary:
	var gpOut: Dictionary = {}
	var gpSection: String = ""
	var gpPendingSection: bool = false
	var gpName: String = ""
	var gpIgnored: bool = false
	var gpBaseX: float = 0.0
	var gpBaseY: float = 0.0
	var gpBaseDone: bool = false   # base must be read BEFORE the first entity / 基点须在首个实体前读取
	var gpRaw: Array = []          # raw pairs: BLOCK header + entities, split on flush / 原始对：BLOCK 头 + 实体，冲刷时切分
	for gpPair in gpPairs:
		var gpArr: Array = gpPair as Array
		var gpCode: int = int(gpArr[0])
		var gpVal: String = str(gpArr[1])
		if gpCode == 0:
			if gpVal == "SECTION":
				gpPendingSection = true
				gpSection = ""
				gpRaw = []
			elif gpVal == "ENDSEC":
				# Defensive flush (a missing ENDBLK must not swallow the section end).
				# 防御性冲刷（缺 ENDBLK 不得吞掉段尾）。
				if gpSection == "BLOCKS" and gpName != "" and not gpIgnored:
					_gpFlush(gpOut, gpName, gpBaseX, gpBaseY, gpRaw)
				gpSection = ""
				gpPendingSection = false
				gpName = ""
				gpRaw = []
			elif gpSection == "BLOCKS":
				if gpVal == "BLOCK":
					if gpName != "" and not gpIgnored:
						_gpFlush(gpOut, gpName, gpBaseX, gpBaseY, gpRaw)
					gpRaw = [[gpCode, gpVal]]
					gpName = ""
					gpIgnored = false
					gpBaseX = 0.0
					gpBaseY = 0.0
					gpBaseDone = false
				elif gpVal == "ENDBLK":
					if gpName != "" and not gpIgnored:
						_gpFlush(gpOut, gpName, gpBaseX, gpBaseY, gpRaw)
					gpName = ""
					gpIgnored = false
					gpRaw = []
				elif gpName != "":
					gpRaw.append([gpCode, gpVal])
					gpBaseDone = true  # an entity header ends the base-point window / 实体头终止基点窗口
				else:
					gpRaw = []
			else:
				gpRaw = []
		elif gpCode == 2 and gpPendingSection:
			# Section name right after 0/SECTION. / 紧跟 0/SECTION 的段名。
			gpSection = gpVal
			gpPendingSection = false
		elif gpSection == "BLOCKS" and gpCode == 2 and gpName == "" \
				and gpRaw.size() == 1 and str((gpRaw[0] as Array)[1]) == "BLOCK":
			# The BLOCK header's own name pair. / BLOCK 头自身的名字对。
			gpName = gpVal
			for gpPfx in GP_SKIP_PREFIXES:
				if gpVal.begins_with(gpPfx):
					gpIgnored = true
					break
		elif gpSection == "BLOCKS" and gpName != "" and not gpBaseDone \
				and (gpCode == 10 or gpCode == 20):
			# BLOCK header base point (codes 10/20 right after the header, before entities).
			# BLOCK 头基点（组码 10/20 紧跟头之后、位于实体之前）。
			if gpCode == 10:
				gpBaseX = gpVal.to_float()
			else:
				gpBaseY = gpVal.to_float()
		elif gpSection == "BLOCKS" and gpName != "":
			gpRaw.append([gpCode, gpVal])
	if gpSection == "BLOCKS" and gpName != "" and not gpIgnored:
		_gpFlush(gpOut, gpName, gpBaseX, gpBaseY, gpRaw)
	return gpOut


# Split one block's raw pairs (BLOCK header + entities) into {"base":…, "ents":[entity,…]}.
# The base point is taken from the header zone (before the first entity header); every
# 0-code pair after the header starts a new entity.
# 把一个块的原始对（BLOCK 头 + 实体）切分为 {"base":…, "ents":[实体,…]}。基点取自头部区
#（首个实体头之前）；头之后每个 0 码对开启一个新实体。
static func _gpFlush(gpOut: Dictionary, gpName: String, gpBaseX: float, gpBaseY: float,
		gpRaw: Array) -> void:
	var gpEnts: Array = []
	var gpCur: Array = []
	for gpI in range(1, gpRaw.size()):  # skip the (0, BLOCK) header / 跳过 (0, BLOCK) 头
		var gpPair: Array = gpRaw[gpI] as Array
		if int(gpPair[0]) == 0:
			if not gpCur.is_empty():
				gpEnts.append(gpCur)
			gpCur = [gpPair]
		elif not gpCur.is_empty():
			# Only pairs inside an entity — leftover BLOCK-header pairs (70/10/20/30/3/1 that
			# follow the consumed name pair) never start an entity.
			# 只收实体内的对 —— 名字对之后的 BLOCK 头残余组码（70/10/20/30/3/1）绝不开启实体。
			gpCur.append(gpPair)
	if not gpCur.is_empty():
		gpEnts.append(gpCur)
	if gpEnts.is_empty():
		return  # header-only block (no drawable entity stream) / 仅头部的块（无实体流）
	gpOut[gpName] = {"base": [gpBaseX, gpBaseY], "ents": gpEnts}


# ---------------------------------------------------------------------------
# Recursive INSERT expansion / 递归 INSERT 展开
# ---------------------------------------------------------------------------

# Flatten one block's entity list: nested INSERTs are expanded depth-first with their
# transform applied to every child entity's group codes (child's block base point subtracted
# first — DXF: p_world = insert + R*S*(p_block - base)); plain entities pass through
# untouched. gpSkips accumulates honest skip counters (see GP_SKIP_KEYS).
# 展平一个块的实体表：嵌套 INSERT 深度优先展开并把变换应用到每个子实体的组码（先减子块
# 基点 —— DXF 语义：p_world = insert + R*S*(p_block - base)）；普通实体原样透传。
# gpSkips 累积诚实跳过计数（见 GP_SKIP_KEYS）。
static func gpExpand(gpEnts: Array, gpBlocks: Dictionary, gpDepth: int,
		gpSkips: Dictionary) -> Array:
	var gpOut: Array = []
	for gpEnt in gpEnts:
		var gpPairs: Array = gpEnt as Array
		var gpType: String = str((gpPairs[0] as Array)[1]).to_upper()
		if gpType != "INSERT":
			gpOut.append(gpEnt)
			continue
		if gpDepth >= GP_MAX_DEPTH:
			continue  # reference cycle guard / 引用环防护
		var gpName: String = _gpTag(gpPairs, 2)
		if not gpBlocks.has(gpName):
			gpSkips["missing"] = int(gpSkips.get("missing", 0)) + 1
			continue
		var gpCols: int = _gpTag(gpPairs, 70, "1").to_int()
		var gpRows: int = _gpTag(gpPairs, 71, "1").to_int()
		if gpCols > 1 or gpRows > 1:
			gpSkips["arrayed"] = int(gpSkips.get("arrayed", 0)) + 1
			continue
		var gpSx: float = _gpTag(gpPairs, 41, "1.0").to_float()
		var gpSy: float = _gpTag(gpPairs, 42, "1.0").to_float()
		if absf(gpSx - gpSy) > 1e-9:
			gpSkips["nonuniform"] = int(gpSkips.get("nonuniform", 0)) + 1
			continue
		var gpChild: Dictionary = gpBlocks[gpName] as Dictionary
		var gpChildBase: Array = gpChild.get("base", [0.0, 0.0]) as Array
		var gpT: Dictionary = {
			"tx": _gpTag(gpPairs, 10, "0.0").to_float(),
			"ty": _gpTag(gpPairs, 20, "0.0").to_float(),
			"bx": float(gpChildBase[0]),
			"by": float(gpChildBase[1]),
			"s": gpSx,
			"rot": _gpTag(gpPairs, 50, "0.0").to_float(),
		}
		for gpSub in gpExpand(gpChild.get("ents", []) as Array, gpBlocks, gpDepth + 1, gpSkips):
			gpOut.append(_gpXform(gpSub as Array, gpT))
	return gpOut


# Apply one INSERT transform to an entity's group codes, in the DXF y-up domain:
# p' = R(rot) * S * (p - base) + t (uniform scale only; see class header).
# 在 DXF y-up 域把一次 INSERT 变换应用到实体组码：p' = R(rot) * S * (p - base) + t
#（仅等比缩放）。
static func _gpXform(gpPairs: Array, gpT: Dictionary) -> Array:
	var gpType: String = str((gpPairs[0] as Array)[1]).to_upper()
	# 2026-12-28 (W20 0A): the whitelist grows to the full drawable set — SPLINE's 10/20
	# control points transform affinely (knots 40 / weights 42 pass through), ELLIPSE's
	# center + major-axis ENDPOINT transform (ratio 40 / params 41/42 pass under uniform
	# scale + rotation), TEXT/MTEXT get point + height-scaled + rotation-shifted treatment.
	# ATTDEF stays metadata-only (its TAG anchors the schema, not geometry).
	# 2026-12-28（W20 0A）：白名单扩至全部可绘制实体 —— SPLINE 的 10/20 控制点仿射变换
	#（节点 40 / 权重 42 原样透传），ELLIPSE 的中心 + 长轴**端点**变换（比率 40 / 参数 41/42
	# 在等比缩放 + 旋转下不变），TEXT/MTEXT 按点变换 + 高度缩放 + 角度加旋转处理。
	# ATTDEF 仍仅元数据（TAG 锚定 schema，非几何）。
	if not (gpType in ["LINE", "CIRCLE", "ARC", "LWPOLYLINE", "ELLIPSE", "SPLINE",
			"TEXT", "MTEXT"]):
		return gpPairs  # non-geometry entities pass through / 非几何实体透传
	var gpRot: float = deg_to_rad(float(gpT.get("rot", 0.0)))
	var gpCos: float = cos(gpRot)
	var gpSin: float = sin(gpRot)
	var gpS: float = float(gpT.get("s", 1.0))
	var gpTx: float = float(gpT.get("tx", 0.0))
	var gpTy: float = float(gpT.get("ty", 0.0))
	var gpBx: float = float(gpT.get("bx", 0.0))
	var gpBy: float = float(gpT.get("by", 0.0))
	var gpOpenCode: int = 0  # the pending 10/11 code awaiting its 20/21 partner / 等待 20/21 配对的 10/11 组码
	var gpX: float = 0.0
	var gpOut: Array = []
	for gpPair in gpPairs:
		var gpArr: Array = gpPair as Array
		var gpCode: int = int(gpArr[0])
		var gpVal: String = str(gpArr[1])
		match gpCode:
			10, 11:
				gpX = gpVal.to_float() - gpBx
				gpOpenCode = gpCode
			20, 21:
				if gpOpenCode == 0:
					gpOut.append([gpCode, gpVal])  # orphan y — pass through / 无配对 x —— 原样透传
					continue
				# The pair completes here: rotate+scale+translate around the child base.
				# 配对在此完成：绕子块基点旋转 + 缩放 + 平移。
				var gpY: float = gpVal.to_float() - gpBy
				var gpX2: float = gpCos * gpS * gpX - gpSin * gpS * gpY + gpTx
				var gpY2: float = gpSin * gpS * gpX + gpCos * gpS * gpY + gpTy
				gpOut.append([gpOpenCode, _gpNum(gpX2)])
				gpOut.append([gpCode, _gpNum(gpY2)])
				gpOpenCode = 0
			40:
				# Radius-like code: scaled only where the code IS a radius (CIRCLE/ARC) or a
				# text height (TEXT/MTEXT); SPLINE knots and ELLIPSE ratios pass untouched.
				# 半径类组码：仅在码义为半径（CIRCLE/ARC）或文字高度（TEXT/MTEXT）时缩放；
				# SPLINE 节点与 ELLIPSE 比率原样透传。
				if gpType in ["CIRCLE", "ARC", "TEXT", "MTEXT"]:
					gpOut.append([gpCode, _gpNum(gpS * gpVal.to_float())])
				else:
					gpOut.append([gpCode, gpVal])
			50, 51:
				# ARC angles and text rotations rotate with the insert.
				# ARC 角与文字旋转角随插入旋转。
				if gpType == "ARC" or (gpType in ["TEXT", "MTEXT"] and gpCode == 50):
					gpOut.append([gpCode, _gpNum(gpVal.to_float() + float(gpT.get("rot", 0.0)))])
				else:
					gpOut.append([gpCode, gpVal])
			_:
				gpOut.append([gpCode, gpVal])
	if gpOpenCode != 0:
		pass  # dangling 10/11 without 20/21: malformed entity — kept as-is minus the point
	return gpOut


# ---------------------------------------------------------------------------
# Small helpers / 小工具
# ---------------------------------------------------------------------------

# First value for a group code within one entity (or fallback). / 实体内某组码的首个值（或回退）。
static func _gpTag(gpPairs: Array, gpCode: int, gpFallback: String = "") -> String:
	for gpPair in gpPairs:
		var gpArr: Array = gpPair as Array
		if int(gpArr[0]) == gpCode:
			return str(gpArr[1])
	return gpFallback


# Compact float text (no trailing zeros) to keep transformed entities readable.
# 紧凑浮点文本（无尾零），保持变换后的实体可读。
static func _gpNum(gpV: float) -> String:
	return ("%f" % gpV).rstrip("0").rstrip(".")
