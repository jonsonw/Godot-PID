class_name GPSymbolNaming
extends RefCounted
# Copyright © 2026 Jonson Wang
# The ONE authoritative definition of the project-wide symbol id rule (v2, ADR-53).
# 项目级图元标识 id 命名规则的唯一权威定义（v2，ADR-53）。
#
# RULE / 规则（v2）
# <来源>-<类别码>-<序号>      source - category code - sequence, dash-separated
# 例 / e.g. L-VALVE-001 · D-PUMP-002 · UC-GENERAL-001
#
# L-VALVE-001  L = 内置库图元（Library，随发行版自带、只读；DEXPI 标准包并入此来源）
# D-PUMP-002   D = 开发者包图元（Development，社区贡献包/作者自制包，随包分发）
# UC-GENERAL-001  UC = 终端用户自定义图元（User Custom，手绘/导入/派生，本机主权）
#
# WHY THREE SOURCES MAP THE THREE-TIER MODEL / 为何三来源对应三层模型：
# L/D/UC mirror the ADR-51 three-tier symbol library (built-in / developer / user) — the id
# itself states provenance. DEXPI no longer gets its own letter: a read-only built-in source
# does not need to name WHICH standard it carries.
# L/D/UC 与 ADR-51 三层图元库（内置/开发者/用户）一一对应 —— id 自报出处。DEXPI 不再独占
# 字母：只读内置来源无需在 id 中标明它携带的是哪套标准。
#
# WHY DASHES / 为何带分隔符：
# "UC" is a TWO-letter source; without a separator "UCVALVE001" is unparseable (source vs
# category is ambiguous). With dashes the id decomposes by field — zero ambiguity, and the
# "category code is a prefix of another" hazard class disappears entirely. Ids stay
# filesystem-safe (letters/digits/dash only).
# "UC" 是两字母来源；无分隔符时 "UCVALVE001" 无法解析（来源与类别粘连）。带分隔符后 id 按
# 字段切分 —— 零歧义，且「类别码互为前缀」隐患整类消失。id 仅含字母/数字/连字符，文件名安全。
#
# SEQUENCE IS NEVER RECYCLED / 序号永不复用（DP-6 铁律）：
# gpAllocate() always returns max(existing)+1 and never fills a gap left by a deleted
# symbol. Reusing a retired number would make an old *.pid.json silently resolve to a
# DIFFERENT symbol that happens to occupy that number now — a data-corruption class bug.
# Same discipline as sheet numbering and review bubbles.
# gpAllocate() 恒返回 max(已有)+1，绝不填补删除留下的空号。复用已退役编号会让旧存档
# 静默指向「恰好占用了该号」的另一个图元 —— 数据损坏级缺陷。与图纸编号、意见气泡同纪律。
#
# ELASTIC SEQUENCE / 弹性序号：
# 3 digits is the MINIMUM width; on exhaustion the sequence grows to 4 digits (999 -> 1000)
# with zero migration — old 3-digit ids stay valid. Capacity per (source, category) family
# is therefore unbounded; it never depends on recycling.
# 3 位是最小宽度；耗尽后序号自动升至 4 位（999 -> 1000），存量零迁移 —— 旧 3 位 id 仍然
# 合法。每（来源×类别）族容量因此不封顶，且绝不依赖回收。
#
# REGISTRY-DRIVEN / 注册表化：
# GP_SOURCES is the single authority; the canonical regex, the allocate whitelist and the
# parser (longest-match) are all DERIVED from it. Adding a future source (Pro/cloud packs)
# is one row + tests — never a three-site edit.
# GP_SOURCES 是唯一权威；规范正则、分配白名单、解析器（最长匹配）全部由它**推导**。未来
# 新增来源（Pro/云端包）= 注册表加一行 + 测试，绝非三处各改。

# Source registry — THE authority. Order matters: longest token first for parsing.
# 来源注册表 —— 唯一权威。顺序有意义：解析时最长词优先。
const GP_SOURCES: Array[String] = ["UC", "L", "D"]

# Source code for built-in (library) symbols. DEXPI standard pack lives here too (ADR-53 D1).
# 内置（图元库）图元来源码。DEXPI 标准包同在此来源（ADR-53 D1）。
const GP_SOURCE_LIBRARY: String = "L"

# Source code for developer packs (community contributions / author-made packs).
# 开发者包来源码（社区贡献包 / 作者自制包）。
const GP_SOURCE_DEVELOPER: String = "D"

# Source code for end-user authored symbols (hand-drawn / imported / derived).
# 终端用户自定义图元来源码（手绘 / 导入 / 派生）。
const GP_SOURCE_USER: String = "UC"

# Minimum width of the sequence field, zero-padded (elastic above it).
# 序号字段最小宽度，零填充（其上弹性）。
const GP_SEQ_MIN_DIGITS: int = 3

# Fallback category code when a category string yields no letters at all.
# 类别字符串完全不含字母时的兜底类别码。
const GP_CATEGORY_FALLBACK: String = "GENERAL"

# Legacy (pre-v2, no-separator) id -> current id for the old ISO 10628 name ids, generated
# by tools/gen_symbol_packs.py (legacy_id_map.json). Targets are v2 L-dash ids.
# 旧（v2 前、无分隔符）ISO 10628 名称 id -> 现 id，由 tools/gen_symbol_packs.py 生成
#（legacy_id_map.json）。目标为 v2 的 L-系 id。
# The table mirrors the LIVE pack (dexpi). Pre-v2 D-prefixed ids (DVALVE001) are NOT listed —
# they are handled by the generic prefix-rewrite rule in gpMigrate.
# 本表镜像**当前生效**的包（dexpi）。v2 前的 D 前缀 id（DVALVE001）不在此列 —— 由
# gpMigrate 的通用前缀改写规则处理。
const GP_LEGACY_ALIASES: Dictionary = {
	"angle_safety_valve_spring_loaded": "L-VALVE-001",
	"arrow_for_inlet_of_essential_substances": "L-GENERAL-001",
	"arrow_for_outlet_of_essential_substances": "L-GENERAL-002",
	"ball_valve": "L-VALVE-002",
	"blind_cover": "L-GENERAL-003",
	"butterfly_valve": "L-VALVE-003",
	"centrifugal_pump": "L-PUMP-001",
	"controlled_actuator": "L-GENERAL-004",
	"direction_of_flow_for_primary_segment": "L-GENERAL-005",
	"direction_of_flow_for_secondary_segment": "L-GENERAL-006",
	"floating_head_tube_bundle_heat_exchanger": "L-HEAT-001",
	"globe_valve": "L-VALVE-004",
	"instrumentation_bubble_central": "L-INSTRUMENT-001",
	"instrumentation_bubble_field": "L-INSTRUMENT-002",
	"manhole": "L-GENERAL-007",
	"nozzle": "L-GENERAL-008",
	"piping_insulated": "L-GENERAL-009",
	"plate_type_heat_exchanger": "L-HEAT-002",
	"reciprocating_pump": "L-PUMP-002",
	"reducer_general": "L-GENERAL-010",
	"slope": "L-GENERAL-011",
	"swing_check_valve": "L-VALVE-005",
	"t_type_connection": "L-GENERAL-012",
	"vessel_with_dished_heads": "L-TANK-001",
}

# Compiled-once validators: v2 canonical form + pre-v2 no-separator legacy form.
# 只编译一次的校验器：v2 规范形态 + v2 前无分隔符旧形态。
static var _gpRe: RegEx = null
static var _gpLegacyRe: RegEx = null


# True when gpId matches the canonical v2 rule (e.g. "L-VALVE-001", "UC-PUMP-003").
# gpId 符合 v2 规范规则（如 "L-VALVE-001"、"UC-PUMP-003"）时为 true。
static func gpIsValid(gpId: String) -> bool:
	return _gpRegex().search(gpId) != null


# True when gpId matches the PRE-v2 no-separator form ("CVALVE001", "DPUMP001").
# gpId 符合 v2 前无分隔符形态（"CVALVE001"、"DPUMP001"）时为 true。
# Read-only compatibility: recognized and translatable, never newly allocated.
# 只读兼容：可识别、可翻译，绝不再据此新增分配。
static func gpIsLegacy(gpId: String) -> bool:
	return _gpLegacyRegex().search(gpId) != null


# Split a canonical v2 id into its parts: {source, category, seq}. Empty dict when invalid.
# 把 v2 规范 id 拆成各部分：{source, category, seq}。非法时返回空字典。
static func gpParse(gpId: String) -> Dictionary:
	var gpM: RegExMatch = _gpRegex().search(gpId)
	if gpM == null:
		return {}
	var gpOut: Dictionary = {}
	gpOut["source"] = gpM.get_string(1)
	gpOut["category"] = gpM.get_string(2)
	gpOut["seq"] = int(gpM.get_string(3))
	return gpOut


# Category code from a GPSymbolDef.gpCategory string: letters only, upper-cased.
# "valve" -> "VALVE", "instrument_signal" -> "INSTRUMENTSIGNAL" (underscore dropped so the
# code stays a single unbroken token — dashes are the FIELD separator and never appear
# inside a code). Falls back to GP_CATEGORY_FALLBACK.
# 由 GPSymbolDef.gpCategory 字符串生成类别码：仅保留字母并大写。
# "valve" -> "VALVE"、"instrument_signal" -> "INSTRUMENTSIGNAL"（去下划线保持单一连续词 ——
# 连字符是**字段**分隔符，绝不出现于码内）。无字母时回退到 GP_CATEGORY_FALLBACK。
static func gpCategoryCode(gpCategory: String) -> String:
	var gpOut: String = ""
	for gpI in range(gpCategory.length()):
		var gpC: String = gpCategory.substr(gpI, 1)
		var gpU: int = gpC.unicode_at(0)
		if (gpU >= 65 and gpU <= 90) or (gpU >= 97 and gpU <= 122):
			gpOut += gpC.to_upper()
	if gpOut == "":
		return GP_CATEGORY_FALLBACK
	return gpOut


# Id prefix for a source + category pair, e.g. ("L", "valve") -> "L-VALVE-".
# 来源 + 类别对的 id 前缀，如 ("L", "valve") -> "L-VALVE-"。
static func gpPrefix(gpSource: String, gpCategory: String) -> String:
	return "%s-%s-" % [gpSource, gpCategoryCode(gpCategory)]


# Highest sequence currently used by a prefix, or 0 when the family is empty.
# Tolerates variable width (>= GP_SEQ_MIN_DIGITS digits) so a widened family is scanned
# correctly — a fixed-width filter here would make max() fall back and MINT DUPLICATES
# (data-corruption class, ADR-53 D3).
# 某前缀当前已用的最大序号；该族为空时返回 0。容忍变宽（≥最小位数的数字尾），使升宽后的
# 族仍被正确扫描 —— 此处若按定宽过滤，max() 会回退并铸出**重复 id**（数据损坏级，ADR-53 D3）。
static func gpMaxSeq(gpPrefixText: String, gpTaken: Array[String]) -> int:
	var gpMax: int = 0
	for gpId in gpTaken:
		if not gpId.begins_with(gpPrefixText):
			continue
		var gpTail: String = gpId.substr(gpPrefixText.length())
		if gpTail.length() < GP_SEQ_MIN_DIGITS:
			continue
		var gpAllDigits: bool = true
		for gpI in range(gpTail.length()):
			var gpU: int = gpTail.unicode_at(gpI)
			if gpU < 48 or gpU > 57:
				gpAllDigits = false
				break
		if not gpAllDigits:
			continue
		gpMax = maxi(gpMax, int(gpTail))
	return gpMax


# Allocate the next FREE id in the family: max(existing) + 1, gaps are never reused.
# Elastic width: 3 digits minimum, growing to 4+ on exhaustion (999 -> 1000).
# 在族内分配下一个可用 id：max(已有) + 1，空号绝不复用。弹性宽度：最小 3 位，耗尽自动
# 升至 4 位以上（999 -> 1000）。
# Returns "" when the source code is unknown (not in GP_SOURCES).
# 来源码不在 GP_SOURCES 中时返回 ""。
static func gpAllocate(gpSource: String, gpCategory: String, gpTaken: Array[String]) -> String:
	if not GP_SOURCES.has(gpSource):
		return ""
	var gpNext: int = gpMaxSeq(gpPrefix(gpSource, gpCategory), gpTaken) + 1
	var gpSeq: String = str(gpNext)
	if gpSeq.length() < GP_SEQ_MIN_DIGITS:
		gpSeq = gpSeq.pad_zeros(GP_SEQ_MIN_DIGITS)
	return "%s-%s-%s" % [gpSource, gpCategoryCode(gpCategory), gpSeq]


# Allocate COUNT ids in one atomic call: each new id is absorbed into the taken set
# immediately — no duplicate ids WITHIN the batch, and preview and confirm share the same
# entry point (ADR-53 D5; the W18 wizard batch path depends on this).
# 一次原子调用分配 COUNT 个 id：每个新 id 即时并入 taken 集合 —— 批内绝不重号，且 id 预览
# 与确认走同一入口（ADR-53 D5；W18 向导批量路径依赖此入口）。
# Returns an empty array when the source is unknown.
# 来源码未知时返回空数组。
static func gpAllocateBatch(gpSource: String, gpCategory: String, gpCount: int, gpTaken: Array[String]) -> Array[String]:
	var gpOut: Array[String] = []
	if not GP_SOURCES.has(gpSource):
		return gpOut
	for gpI: int in range(gpCount):
		var gpId: String = gpAllocate(gpSource, gpCategory, gpTaken)
		if gpId == "":
			break
		gpOut.append(gpId)
		gpTaken.append(gpId)
	return gpOut


# Translate a pre-v2 id into its current v2 id. Three rewrite paths, in order:
# 1. GP_LEGACY_ALIASES (old ISO 10628 name ids -> L-dash ids);
# 2. generic no-separator prefix rewrite: D<CAT><seq> -> L-<CAT>-<seq>, C<CAT><seq> ->
#    UC-<CAT>-<seq>, L<CAT><seq> -> L-<CAT>-<seq> (DEXPI folded into L, user folded into UC);
# 3. unknown ids pass through UNCHANGED — user-authored symbols created before any rule
#    (e.g. "my_valve", "离心泵") have no entry here, and silently rewriting them would break
#    that user's saved files.
# 把 v2 前 id 翻译为现行 v2 id。三条改写路径，按序：
# 1. GP_LEGACY_ALIASES（旧 ISO 10628 名称 id -> L-系 id）；
# 2. 通用无分隔符前缀改写：D<类别><序号> -> L-<类别>-<序号>、C<类别><序号> -> UC-<类别>-<序号>、
#    L<类别><序号> -> L-<类别>-<序号>（DEXPI 并入 L，用户并入 UC）；
# 3. 未知 id **原样返回** —— 任何规则之前用户自建的图元（如 "my_valve"、"离心泵"）在此
#    没有条目，静默改写会破坏该用户的存档。
static func gpMigrate(gpLegacyId: String) -> String:
	if GP_LEGACY_ALIASES.has(gpLegacyId):
		return String(GP_LEGACY_ALIASES[gpLegacyId])
	var gpM: RegExMatch = _gpLegacyRegex().search(gpLegacyId)
	if gpM != null:
		var gpSrc: String = gpM.get_string(1)
		var gpCat: String = gpM.get_string(2)
		var gpSeq: String = gpM.get_string(3)
		var gpNewSrc: String = GP_SOURCE_USER if gpSrc == "C" else GP_SOURCE_LIBRARY
		return "%s-%s-%s" % [gpNewSrc, gpCat, gpSeq]
	return gpLegacyId


# Cached validators (GDScript has no static initialiser, so compile lazily).
# 缓存的校验器（GDScript 无静态初始化器，故惰性编译）。
static func _gpRegex() -> RegEx:
	if _gpRe == null:
		_gpRe = RegEx.new()
		# Derived from the registry: alternation of source tokens, longest first.
		# 由注册表推导：来源词交替，最长优先。
		var gpErr: Error = _gpRe.compile("^(%s)-([A-Z]+)-([0-9]{%d,})$" % ["|".join(GP_SOURCES), GP_SEQ_MIN_DIGITS])
		if gpErr != OK:
			push_error("GPSymbolNaming: regex compile failed (%d)" % gpErr)
	return _gpRe


static func _gpLegacyRegex() -> RegEx:
	if _gpLegacyRe == null:
		_gpLegacyRe = RegEx.new()
		var gpErr: Error = _gpLegacyRe.compile("^([LCD])([A-Z]+)([0-9]{3})$")
		if gpErr != OK:
			push_error("GPSymbolNaming: legacy regex compile failed (%d)" % gpErr)
	return _gpLegacyRe
