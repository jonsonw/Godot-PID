class_name GPSymbolPackDraft
extends RefCounted
# Copyright © 2026 Jonson Wang
# Validated draft of an imported custom symbol pack (ADR-51 D2/D3). Wraps the raw pack JSON
# dict emitted by tools/make_symbol_pack.py (or authored by hand), checks it against the
# invariants the app relies on, and exposes typed accessors for the import dialog. The id stays
# EMPTY at draft stage — ids are allocated in-app via GPSymbolNaming.gpAllocate at confirmation
# time (naming iron law: ids are never hand-written or derived from file names).
# 自定义图元包导入草稿（ADR-51 D2/D3，校验先行）。包装 make_symbol_pack.py 产出的原始包 JSON
# 字典（或手写文件），对照应用依赖的不变量逐项校验，并为导入对话框暴露类型化访问器。
# 草稿阶段 id 恒为空——id 在应用内确认时经 GPSymbolNaming.gpAllocate 分配（命名铁律：
# id 绝不手写、绝不从文件名推导）。
#
# Layer purity / 层纯度：pure CORE — no FileAccess, no autoload, no Node. File reading happens
# in the io importer (D3); this class only judges dictionaries.
# 纯 CORE——不碰 FileAccess、零 autoload、零 Node。读文件属 io 导入器（D3）；本类只审字典。

# Category key form: lowercase snake (the APP convention — GPSymbolCategories keys and what
# the real CLI packs carry, e.g. "valve", "fitting"). Membership in the authoritative category
# list is enforced separately (see _gpCategoryOk).
# 类别键形态：小写蛇形（应用侧约定 —— GPSymbolCategories 的键与真实 CLI 包所携，如
# "valve"、"fitting"）。权威类别表的成员资格另行执法（见 _gpCategoryOk）。
const GP_RE_CATEGORY: String = "^[a-z][a-z0-9_]*$"
const GP_SIZE_MIN: float = 4.0
const GP_SIZE_MAX: float = 500.0
const GP_UNIT_EPS: float = 1e-3   # pos/dir tolerance for the 0..1 box / 0..1 框的容差

# The validated raw pack dictionary ({"name": ..., "symbols": [...]}).
# 校验通过的原始包字典（{"name": ..., "symbols": [...]}）。
var gpPackDict: Dictionary = {}

# Human-readable validation failures, one entry per violated invariant; empty = valid.
# 可读校验失败清单，每条对应一项被违反的不变量；空 = 合法。
var gpErrors: PackedStringArray = PackedStringArray()


# Parse + validate a pack dict. Never throws; check gpErrors / gpIsValid afterwards.
# 解析并校验包字典。绝不抛错；随后检查 gpErrors / gpIsValid。
static func gpFromDict(gpDict: Dictionary) -> GPSymbolPackDraft:
	var gpDraft: GPSymbolPackDraft = GPSymbolPackDraft.new()
	gpDraft.gpPackDict = gpDict
	gpDraft.gpValidate()
	return gpDraft


# Parse + validate a MULTI-symbol pack (the library-split DXF source). The exactly-1 store
# rule does NOT apply: this draft is a transient carrier for the wizard's batch contact
# sheet, where each block lands as its own row and row validity is judged per-row there —
# a weak row shows red, it never dead-ends the whole sheet (same semantics as the SVG batch).
# 解析并校验**多 symbol** 包（图元库 DXF 块拆分源）。「恰好 1 个」的存储契约**不适用**：
# 本草稿是向导批量联系表的瞬态载体，每块自成一行、行合法性在行级裁决 —— 弱行标红，
# 绝不让整表死路（与 SVG 批量同语义）。
static func gpFromMultiDict(gpDict: Dictionary) -> GPSymbolPackDraft:
	var gpDraft: GPSymbolPackDraft = GPSymbolPackDraft.new()
	gpDraft.gpPackDict = gpDict
	gpDraft.gpValidateMulti()
	return gpDraft


# True when the draft carries zero validation failures.
# 草稿无任何校验失败时为真。
func gpIsValid() -> bool:
	return gpErrors.is_empty()


# The single symbol entry this draft carries (one pack = one symbol per the store contract).
# 草稿携带的唯一符号条目（按存储契约：一个包 = 一个符号）。
func gpSymbol() -> Dictionary:
	var gpArr: Array = gpPackDict.get("symbols", [])
	if gpArr.is_empty():
		return {}
	return gpArr[0] as Dictionary


# Convenience accessors used by the import dialog. / 导入对话框使用的便捷访问器。
func gpDisplayName() -> String:
	return str(gpSymbol().get("display_name", ""))


func gpCategory() -> String:
	return str(gpSymbol().get("category", ""))


func gpDefaultSize() -> float:
	# Accepts the scalar or [w, h] form (see _gpSizeOk); the width side wins for a pair.
	# 接受标量或 [w, h] 形态（见 _gpSizeOk）；数对取宽度一侧。
	var gpV: Variant = gpSymbol().get("default_size", 100.0)
	if gpV is Array:
		var gpArr: Array = gpV as Array
		if gpArr.size() >= 2 and _gpIsNum(gpArr[0]):
			return float(gpArr[0])
		return 100.0
	return float(gpV)


func gpShape() -> Dictionary:
	return gpSymbol().get("shape", {}) as Dictionary


func gpPorts() -> Array:
	return gpSymbol().get("ports", []) as Array


func gpSchema() -> Dictionary:
	return gpSymbol().get("schema", {}) as Dictionary


# ---------------------------------------------------------------------------
# Validation / 校验
# ---------------------------------------------------------------------------

func gpValidate() -> void:
	gpErrors = PackedStringArray()
	if gpPackDict.is_empty():
		gpErrors.append("pack.empty: top-level dict is empty / 顶层字典为空")
		return
	_gpValidateName()
	var gpArr: Variant = gpPackDict.get("symbols", null)
	if not (gpArr is Array) or (gpArr as Array).size() != 1:
		# Store contract: one file = one pack = one symbol (symbol_pack_store keying).
		# 存储契约：一个文件 = 一个包 = 一个符号（symbol_pack_store 键控方式）。
		gpErrors.append("pack.symbols: expected exactly 1 symbol / 必须且仅能包含 1 个符号")
		return
	_gpValidateSymbol(gpArr[0] as Dictionary)


# Multi-symbol validation: pack name + EVERY symbol row validated individually, each failure
# attributed to its row via a symbols[N] prefix (row-level honesty, contact-sheet semantics).
# 多 symbol 校验：包名 + 逐行校验每个 symbol，失败以 symbols[N] 前缀归因到行
# （行级诚实 —— 联系表语义）。
func gpValidateMulti() -> void:
	gpErrors = PackedStringArray()
	if gpPackDict.is_empty():
		gpErrors.append("pack.empty: top-level dict is empty / 顶层字典为空")
		return
	_gpValidateName()
	var gpArr: Variant = gpPackDict.get("symbols", null)
	if not (gpArr is Array) or (gpArr as Array).is_empty():
		gpErrors.append("pack.symbols: expected >= 1 symbol / 至少需要 1 个符号")
		return
	for gpI in range((gpArr as Array).size()):
		var gpBefore: int = gpErrors.size()
		_gpValidateSymbol((gpArr as Array)[gpI] as Dictionary)
		for gpJ in range(gpBefore, gpErrors.size()):
			gpErrors[gpJ] = "symbols[%d]: %s" % [gpI, gpErrors[gpJ]]


func _gpValidateName() -> void:
	var gpName: Variant = gpPackDict.get("name", "")
	if not (gpName is String) or str(gpName).strip_edges() == "":
		gpErrors.append("pack.name: missing or blank / 包名缺失或为空")


func _gpValidateSymbol(gpSym: Dictionary) -> void:
	# Iron law: draft-stage id must be empty; allocation happens in-app at confirmation.
	# 铁律：草稿阶段 id 必须为空；分配发生在应用内确认环节。
	var gpId: Variant = gpSym.get("id", "")
	if not (gpId is String) or str(gpId) != "":
		gpErrors.append("symbol.id: must be empty at draft stage (ids are allocated in-app)"
				+ " / 草稿阶段 id 必须为空串（id 由应用内分配）")
	var gpDisplay: Variant = gpSym.get("display_name", "")
	if not (gpDisplay is String) or str(gpDisplay).strip_edges() == "":
		gpErrors.append("symbol.display_name: missing or blank / 显示名缺失或为空")
	var gpCat: Variant = gpSym.get("category", "")
	if not (gpCat is String) or _gpCategoryOk(str(gpCat)) == false:
		gpErrors.append("symbol.category: must be a lowercase key in the category table"
				+ " / 类别须为类别表内的小写键")
	# Size accepts BOTH forms: a scalar (square envelope) or a [w, h] pair — the Python CLI
	# (make_symbol_pack.py) emits the pair form, hand-written packs often use the scalar.
	# 尺寸接受两种形态：标量（正方形包络）或 [w, h] 数对 —— Python CLI（make_symbol_pack.py）
	# 产出数对形态，手写包常用标量。
	var gpSize: Variant = gpSym.get("default_size", null)
	if not _gpSizeOk(gpSize):
		gpErrors.append("symbol.default_size: must be a number or [w, h] pair in [%.0f, %.0f]"
				% [GP_SIZE_MIN, GP_SIZE_MAX] + " / 默认尺寸须为区间内数值或 [w, h] 数对")
	_gpValidateShape(gpSym.get("shape", {}) as Dictionary)
	_gpValidatePorts(gpSym.get("ports", []) as Array)
	# A JSON `null` schema (what the CLI emits when the block has no attributes) counts as
	# ABSENT — casting null into the typed parameter would be a runtime error, not a
	# validation failure.
	# JSON 的 `null` schema（CLI 对无属性块产出者）视为**缺失** —— 把 null 强转进类型化参数
	# 是运行期错误，而非一次校验失败。
	var gpSchemaIn: Variant = gpSym.get("schema", null)
	if gpSchemaIn is Dictionary:
		_gpValidateSchema(gpSchemaIn as Dictionary)


func _gpValidateShape(gpShape: Dictionary) -> void:
	if gpShape.is_empty():
		gpErrors.append("shape.empty: no shape dict / 缺少形状字典")
		return
	var gpNPaths: int = (gpShape.get("paths", []) as Array).size()
	var gpNCircles: int = (gpShape.get("circles", []) as Array).size()
	var gpNRects: int = (gpShape.get("rects", []) as Array).size()
	if gpNPaths + gpNCircles + gpNRects == 0:
		gpErrors.append("shape.empty: at least one primitive required / 至少需要一个基元")
		return
	for gpP in gpShape.get("paths", []) as Array:
		var gpPts: Array = (gpP as Dictionary).get("pts", []) as Array
		if gpPts.size() < 2:
			gpErrors.append("shape.path: needs >= 2 points / 路径至少 2 个点")
			break
		var gpBad: bool = false
		for gpPt in gpPts:
			if not _gpIsPt2(gpPt):
				gpBad = true
				break
		if gpBad:
			gpErrors.append("shape.path: point must be [x, y] numbers / 点须为 [x, y] 数值")
			break
	for gpC in gpShape.get("circles", []) as Array:
		var gpCd: Dictionary = gpC as Dictionary
		if not _gpIsPt2(gpCd.get("c", null)) or not _gpIsNum(gpCd.get("r", null)) \
				or float(gpCd.get("r", 0.0)) <= 0.0:
			gpErrors.append("shape.circle: c must be [x, y] and r > 0 / 圆心须为 [x, y] 且半径为正")
			break
	for gpRd in gpShape.get("rects", []) as Array:
		var gpRr: Dictionary = gpRd as Dictionary
		if not _gpIsPt2(gpRr.get("pos", null)) or not _gpIsPt2(gpRr.get("size", null)) \
				or float((gpRr.get("size", [0.0, 0.0]) as Array)[0]) <= 0.0 \
				or float((gpRr.get("size", [0.0, 0.0]) as Array)[1]) <= 0.0:
			gpErrors.append("shape.rect: pos [x,y] and positive size [w,h] required"
					+ " / 矩形须有 pos [x,y] 与正尺寸 [w,h]")
			break


func _gpValidatePorts(gpPorts: Array) -> void:
	var gpSeen: Dictionary = {}
	for gpP in gpPorts:
		var gpPd: Dictionary = gpP as Dictionary
		var gpName: Variant = gpPd.get("name", "")
		if not (gpName is String) or str(gpName).strip_edges() == "":
			gpErrors.append("port.name: missing or blank / 端口名缺失或为空")
			return
		if gpSeen.has(str(gpName)):
			gpErrors.append("port.name: duplicate %s / 端口名重复 %s" % [str(gpName), str(gpName)])
			return
		gpSeen[str(gpName)] = true
		var gpPos: Variant = gpPd.get("pos", null)
		if not _gpIsPt2(gpPos):
			gpErrors.append("port.pos: must be [x, y] numbers / 端口位置须为 [x, y] 数值")
			return
		var gpArr: Array = gpPos as Array
		if float(gpArr[0]) < -GP_UNIT_EPS or float(gpArr[0]) > 1.0 + GP_UNIT_EPS \
				or float(gpArr[1]) < -GP_UNIT_EPS or float(gpArr[1]) > 1.0 + GP_UNIT_EPS:
			gpErrors.append("port.pos: values must lie in the 0..1 unit box / 端口位置须在 0..1 框内")
			return
		var gpDir: Variant = gpPd.get("dir", null)
		if not _gpIsPt2(gpDir):
			gpErrors.append("port.dir: must be [dx, dy] numbers / 端口方向须为 [dx, dy] 数值")
			return
		var gpD: Array = gpDir as Array
		var gpLen: float = sqrt(float(gpD[0]) * float(gpD[0]) + float(gpD[1]) * float(gpD[1]))
		if gpLen <= GP_UNIT_EPS or gpLen > 1.0 + GP_UNIT_EPS:
			gpErrors.append("port.dir: must be a non-zero unit-ish vector / 端口方向须为非零单位向量")


func _gpValidateSchema(gpSchema: Dictionary) -> void:
	var gpVersion: Variant = gpSchema.get("version", null)
	if not _gpIsNum(gpVersion) or int(gpVersion) != 1:
		gpErrors.append("schema.version: only version 1 is supported / 仅支持 version 1")
		return
	var gpSeen: Dictionary = {}
	for gpF in gpSchema.get("fields", []) as Array:
		var gpFd: Dictionary = gpF as Dictionary
		var gpKey: Variant = gpFd.get("key", "")
		if not (gpKey is String) or str(gpKey).strip_edges() == "":
			gpErrors.append("schema.field: key missing or blank / 字段 key 缺失或为空")
			return
		if gpSeen.has(str(gpKey)):
			gpErrors.append("schema.field: duplicate key %s / 字段 key 重复 %s"
					% [str(gpKey), str(gpKey)])
			return
		gpSeen[str(gpKey)] = true


# ---------------------------------------------------------------------------
# Helpers / 辅助
# ---------------------------------------------------------------------------

func _gpCategoryOk(gpCat: String) -> bool:
	# Double gate: the KEY FORM is lowercase snake, and the KEY ITSELF must exist in the
	# authoritative category table. GPSymbolNaming.gpCategoryCode() upper-cases whatever it
	# gets, so a category outside the table would mint ids in a family the palette never
	# shows — the form check alone cannot catch that; membership can.
	# 双重闸：键**形态**为小写蛇形，且键**本身**必须存在于权威类别表。gpCategoryCode() 会把
	# 任何输入大写化，表外类别会在「面板永不显示的族」里铸 id —— 单看形态抓不住，成员资格能。
	var gpRe: RegEx = RegEx.new()
	if gpRe.compile(GP_RE_CATEGORY) != OK:
		return false
	if gpRe.search(gpCat) == null:
		return false
	return GPSymbolCategories.gpCategoryList().has(gpCat)


# A size in one of the two accepted forms, within [GP_SIZE_MIN, GP_SIZE_MAX] on BOTH axes.
# 两种可接受形态之一的尺寸，两条轴都在 [GP_SIZE_MIN, GP_SIZE_MAX] 内。
func _gpSizeOk(gpV: Variant) -> bool:
	if _gpIsNum(gpV):
		return float(gpV) >= GP_SIZE_MIN and float(gpV) <= GP_SIZE_MAX
	if not (gpV is Array):
		return false
	var gpArr: Array = gpV as Array
	if gpArr.size() != 2:
		return false
	if not (_gpIsNum(gpArr[0]) and _gpIsNum(gpArr[1])):
		return false
	return _gpSizeOk(float(gpArr[0])) and _gpSizeOk(float(gpArr[1]))


# A number that is a float/int Variant (not a String, not a bool).
# 数值型 Variant（排除字符串与布尔）。
static func _gpIsNum(gpV: Variant) -> bool:
	if gpV is float or gpV is int:
		return true
	return false


# [x, y] with both entries numeric. / 两个元素均为数值的 [x, y]。
static func _gpIsPt2(gpV: Variant) -> bool:
	if not (gpV is Array):
		return false
	var gpArr: Array = gpV as Array
	if gpArr.size() != 2:
		return false
	return _gpIsNum(gpArr[0]) and _gpIsNum(gpArr[1])
