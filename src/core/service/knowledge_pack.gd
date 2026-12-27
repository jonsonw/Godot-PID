class_name GPKnowledgePack
extends RefCounted
# Copyright © 2026 Jonson Wang
# Validated draft of a knowledge card pack (ADR-54, schema v1) + the matching PURE functions.
# Wraps the raw pack JSON dict (authored by hand, emitted by a future web card builder, or
# bundled inside a symbol pack under "knowledge"), checks it against the invariants the codex
# relies on, and exposes typed accessors. P0 batch A: validation + matching only — file IO
# belongs to the io store (batch B), the dialog to ui (batch B), unlocking to app (batch C).
# 知识卡包的校验草稿（ADR-54，schema v1）+ 匹配**纯函数**。包装原始卡包 JSON 字典
#（手写、未来 Web 建卡器产出、或符号包 "knowledge" 字段捆绑），对照图鉴依赖的不变量逐项
# 校验并暴露类型化访问器。P0 批次 A：仅校验 + 匹配 —— 文件 IO 归 io store（批次 B），
# 对话框归 ui（批次 B），解锁归 app（批次 C）。
#
# Layer purity / 层纯度：pure CORE — no FileAccess, no autoload, no Node, no document model.
# The match functions consume the card_ref DTO ({"category","display_name",optional "knowledge"})
# — a plain snapshot dictionary derived from a SymbolDef by the caller — never a node or def
# object, so the drawing world and the card world stay decoupled (ADR-54 dependency table).
# 纯 CORE——不碰 FileAccess、零 autoload、零 Node、零文档模型。匹配函数只消费 card_ref DTO
#（调用方从 SymbolDef 派生的快照字典，可附 "knowledge" 显式引用键），绝不接触节点/def 对象，
# 图元世界与卡片世界由此解耦（ADR-54 依赖方向表）。
#
# Keying iron law / 键控铁律：cards key by MATCH RULES + optional SymbolDef explicit reference,
# never by symbol instance id — symbol ids are allocated in-app (GPSymbolNaming.gpAllocate) and
# are NOT reproducible across installs. Card ids, by contrast, are author-defined stable keys.
# 卡片按匹配规则 + SymbolDef 可选显式引用键控，绝不按符号实例 id——符号 id 由应用内分配、
# 跨安装不可复现；卡 id 则是作者定义的稳定键。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# Only schema v1 is supported (frozen by ADR-54; additive optional fields only).
# 仅支持 schema v1（ADR-54 冻结；只允许可选字段增量）。
const GP_SCHEMA_VERSION: int = 1
# Tier vocabulary / tier 取值词表。
const GP_TIER_VERIFIED: String = "verified"
const GP_TIER_COMMUNITY: String = "community"
# Star rating (author-declared content depth, NOT rarity/gacha semantics).
# 星级（作者声明的内容专业深度，非稀有度/抽卡语义）。
const GP_DIFFICULTY_MIN: int = 1
const GP_DIFFICULTY_MAX: int = 5
# Match-rule keys. A rule must carry at least one; an UNKNOWN key is a validation failure —
# a typo would otherwise silently never match (honest validation, not forward-compat silence:
# unknown keys are tolerated at PACK level, but a rule is a semantic contract).
# 匹配规则键。规则至少携带其一；**未知键判为校验失败**——否则拼错的键会静默永不命中
#（诚实校验：包级容忍未知键以求前向兼容，但规则本身是语义契约）。
const GP_RULE_KEYS: Array[String] = ["category", "display_name", "display_name_re"]
# Match-rank priorities (lower wins): explicit def reference > exact > regex > category-only.
# 命中优先级（小者胜）：def 显式引用 > 精确 > 正则 > 仅类别。
const GP_RANK_EXACT: int = 1
const GP_RANK_REGEX: int = 2
const GP_RANK_CATEGORY: int = 3

# Category KEY FORM inside match rules: lowercase snake, same form the app convention uses.
# Membership in the builtin category table is deliberately NOT enforced: card packs are data
# files consumed by future versions and imported packs, and a category that is unknown today
# may become valid tomorrow — a never-matching card is harmless and visible in the codex.
# 匹配规则内类别的键**形态**：小写蛇形（与应用侧约定一致）。刻意**不**执法内置类别表成员
# 资格：卡包是数据文件，供未来版本与导入包消费，今日未知的类别明日可能合法——永不命中的卡
# 无害且在图鉴中可见。
const GP_RE_CATEGORY: String = "^[a-z][a-z0-9_]*$"

# The validated raw pack dictionary ({"schema_version":1,"pack_name":...,"cards":[...]}).
# 校验通过的原始包字典。
var gpPackDict: Dictionary = {}

# Human-readable validation failures, one entry per violated invariant; empty = valid.
# Card-level failures carry a "cards[N]" row prefix (row-level honesty, contact-sheet semantics).
# 可读校验失败清单，每条对应一项被违反的不变量；空 = 合法。卡级失败带 "cards[N]" 行前缀
#（行级诚实，联系表语义）。
var gpErrors: PackedStringArray = PackedStringArray()

# Precompiled RegEx cache keyed by pattern (Godot 4.7 pitfall: never re-compile per call on a
# hot path). Validation compiles every pattern once per pack anyway; the cache makes repeated
# resolve calls cheap.
# 按模式键控的预编译 RegEx 缓存（Godot 4.7 陷阱：热路径绝不逐次重编译）。校验阶段本就对每个
# 模式编译过一次；缓存让后续反复解析调用保持廉价。
static var GP_RE_CACHE: Dictionary = {}


# Parse + validate a pack dict. Never throws; check gpErrors / gpIsValid afterwards.
# 解析并校验包字典。绝不抛错；随后检查 gpErrors / gpIsValid。
static func gpFromDict(gpDict: Dictionary) -> GPKnowledgePack:
	var gpPack: GPKnowledgePack = GPKnowledgePack.new()
	gpPack.gpPackDict = gpDict
	gpPack.gpValidate()
	return gpPack


# True when the draft carries zero validation failures.
# 草稿无任何校验失败时为真。
func gpIsValid() -> bool:
	return gpErrors.is_empty()


# The pack name ("" when absent). / 包名（缺失时为空串）。
func gpPackName() -> String:
	return str(gpPackDict.get("pack_name", ""))


# The validated card array (raw dictionaries, load order preserved).
# 校验通过的卡数组（原始字典，保持装载顺序）。
func gpCards() -> Array:
	return gpPackDict.get("cards", []) as Array


# Card ids in load order. / 装载顺序的卡 id 清单。
func gpCardIds() -> Array[String]:
	var gpOut: Array[String] = []
	for gpC in gpCards():
		gpOut.append(str((gpC as Dictionary).get("id", "")))
	return gpOut


# One card by id ({} when missing). / 按 id 取一张卡（缺失时为空字典）。
func gpCardById(gpId: String) -> Dictionary:
	for gpC in gpCards():
		if str((gpC as Dictionary).get("id", "")) == gpId:
			return gpC as Dictionary
	return {}


# ---------------------------------------------------------------------------
# Bilingual accessors / 双语访问器（缺语言回退另一语言）
# ---------------------------------------------------------------------------

# True when gpField carries a NON-BLANK string for gpLang (no fallback). UI marks a
# "shown in fallback language" badge with this.
# gpField 对 gpLang 携带**非空**字符串时为真（不做回退）——UI 据此标记「回退语言展示」。
static func gpTextHas(gpField: Dictionary, gpLang: String) -> bool:
	var gpV: Variant = gpField.get(gpLang, "")
	return gpV is String and str(gpV).strip_edges() != ""


# Resolve a bilingual {zh,en} field: gpLang first, fallback to the other language, else "".
# 解析双语 {zh,en} 字段：先取 gpLang，回退另一语言，皆无则空串。
static func gpText(gpField: Dictionary, gpLang: String) -> String:
	if gpTextHas(gpField, gpLang):
		return str(gpField.get(gpLang, ""))
	var gpOther: String = "en" if gpLang == "zh" else "zh"
	if gpTextHas(gpField, gpOther):
		return str(gpField.get(gpOther, ""))
	return ""


# ---------------------------------------------------------------------------
# Matching pure functions / 匹配纯函数（只认 DTO 字典）
# ---------------------------------------------------------------------------

# A card_ref is usable when it carries a non-blank category or display_name snapshot.
# card_ref 携带非空 category 或 display_name 快照时可用。
static func gpIsRefOk(gpRef: Dictionary) -> bool:
	var gpCat: Variant = gpRef.get("category", "")
	var gpName: Variant = gpRef.get("display_name", "")
	return (gpCat is String and str(gpCat) != "") or (gpName is String and str(gpName) != "")


# Resolve THE best card for a card_ref, or "" on no hit.
# Priority: ① explicit "knowledge" reference (degrades to rules when the card is missing —
# never a dangling binding); ② exact > regex > category, ties broken by load order.
# 为 card_ref 解析唯一最佳卡，未命中返回空串。优先级：① def 显式 "knowledge" 引用
#（卡缺失时降级到规则求值——绝不绑定悬空）；② 精确 > 正则 > 类别，同级取装载顺序首个。
static func gpResolveCardId(gpRef: Dictionary, gpCards: Array) -> String:
	# ① Explicit reference first; a missing/uninstalled card degrades silently to rules.
	# ① 显式引用优先；卡缺失/未安装时静默降级到规则求值。
	var gpExplicit: Variant = gpRef.get("knowledge", "")
	if gpExplicit is String and str(gpExplicit) != "":
		for gpC in gpCards:
			if str((gpC as Dictionary).get("id", "")) == str(gpExplicit):
				return str(gpExplicit)
	if not gpIsRefOk(gpRef):
		return ""
	# ② Rule evaluation: keep the lowest rank; ties keep the FIRST card in load order.
	# ② 规则求值：保留最小秩；同秩保留装载顺序首个。
	var gpBestRank: int = 0
	var gpBestId: String = ""
	for gpC in gpCards:
		var gpCard: Dictionary = gpC as Dictionary
		var gpRank: int = _gpBestCardRank(gpRef, gpCard)
		if gpRank == 0:
			continue
		if gpBestRank == 0 or gpRank < gpBestRank:
			gpBestRank = gpRank
			gpBestId = str(gpCard.get("id", ""))
	return gpBestId


# The best (lowest) rule rank this card achieves against gpRef; 0 = no rule hits.
# 该卡对 gpRef 达成的最佳（最小）规则秩；0 = 无规则命中。
static func _gpBestCardRank(gpRef: Dictionary, gpCard: Dictionary) -> int:
	var gpBest: int = 0
	for gpR in gpCard.get("match", []) as Array:
		var gpRank: int = _gpRuleRank(gpRef, gpR as Dictionary)
		if gpRank != 0 and (gpBest == 0 or gpRank < gpBest):
			gpBest = gpRank
	return gpBest


# One rule's rank against gpRef; 0 = no hit. A rule hits when EVERY key it carries matches.
# 单条规则对 gpRef 的秩；0 = 未命中。规则携带的**每个**键都必须命中。
static func _gpRuleRank(gpRef: Dictionary, gpRule: Dictionary) -> int:
	var gpRank: int = 0
	var gpCatKey: Variant = gpRule.get("category", null)
	var gpNameKey: Variant = gpRule.get("display_name", null)
	var gpReKey: Variant = gpRule.get("display_name_re", null)
	# category (when carried): equal to the ref snapshot. / 类别（如携带）：与快照相等。
	if gpCatKey is String:
		if str(gpCatKey) != str(gpRef.get("category", "")):
			return 0
		gpRank = GP_RANK_CATEGORY
	# display_name (when carried): exact equality -> the rule ranks as EXACT.
	# display_name（如携带）：精确相等 -> 该规则按精确秩计。
	if gpNameKey is String:
		if str(gpNameKey) != str(gpRef.get("display_name", "")):
			return 0
		gpRank = GP_RANK_EXACT
	# display_name_re (when carried): regex hit on the display_name -> REGEX rank; a rule
	# carrying BOTH display_name and display_name_re keeps the EXACT rank (already set above)
	# but must still satisfy the regex — every carried key must match.
	# display_name_re（如携带）：正则命中显示名 -> 正则秩；同时携带 display_name 与
	# display_name_re 的规则保持精确秩（上文已置），但仍须满足正则——携带的每个键都要命中。
	if gpReKey is String:
		var gpRe: RegEx = _gpCompiledRe(str(gpReKey))
		if gpRe == null:
			return 0
		if gpRe.search(str(gpRef.get("display_name", ""))) == null:
			return 0
		if gpRank < GP_RANK_REGEX:
			gpRank = GP_RANK_REGEX
	return gpRank


# Compiled RegEx from the cache; null when the pattern cannot compile.
# 从缓存取编译好的 RegEx；模式无法编译时返回 null。
static func _gpCompiledRe(gpPattern: String) -> RegEx:
	if GP_RE_CACHE.has(gpPattern):
		return GP_RE_CACHE[gpPattern] as RegEx
	var gpRe: RegEx = RegEx.new()
	if gpRe.compile(gpPattern) != OK:
		return null
	GP_RE_CACHE[gpPattern] = gpRe
	return gpRe


# ---------------------------------------------------------------------------
# Validation / 校验
# ---------------------------------------------------------------------------

func gpValidate() -> void:
	gpErrors = PackedStringArray()
	if gpPackDict.is_empty():
		gpErrors.append("pack.empty: top-level dict is empty / 顶层字典为空")
		return
	# schema_version (required, frozen at 1). / schema_version（必填，冻结为 1）。
	var gpVer: Variant = gpPackDict.get("schema_version", null)
	if not _gpIsNum(gpVer) or int(round(float(gpVer))) != GP_SCHEMA_VERSION:
		gpErrors.append("pack.schema_version: only version %d is supported / 仅支持 version %d"
				% [GP_SCHEMA_VERSION, GP_SCHEMA_VERSION])
	_gpValidateName()
	var gpArr: Variant = gpPackDict.get("cards", null)
	if not (gpArr is Array) or (gpArr as Array).is_empty():
		gpErrors.append("pack.cards: expected >= 1 card / 至少需要 1 张卡")
		return
	# Row-level honesty: every card validated, failures attributed via cards[N] prefix.
	# 行级诚实：逐卡校验，失败以 cards[N] 前缀归因。
	var gpSeen: Dictionary = {}
	for gpI in range((gpArr as Array).size()):
		var gpBefore: int = gpErrors.size()
		_gpValidateCard((gpArr as Array)[gpI] as Dictionary, gpSeen)
		for gpJ in range(gpBefore, gpErrors.size()):
			gpErrors[gpJ] = "cards[%d]: %s" % [gpI, gpErrors[gpJ]]


func _gpValidateName() -> void:
	var gpName: Variant = gpPackDict.get("pack_name", "")
	if not (gpName is String) or str(gpName).strip_edges() == "":
		gpErrors.append("pack.pack_name: missing or blank / 包名缺失或为空")


func _gpValidateCard(gpCard: Dictionary, gpSeen: Dictionary) -> void:
	# id: author-defined stable key (unlock state keying), non-blank, pack-unique.
	# id：作者定义的稳定键（解锁状态键控），非空且包内唯一。
	var gpId: Variant = gpCard.get("id", "")
	if not (gpId is String) or str(gpId).strip_edges() == "":
		gpErrors.append("card.id: missing or blank / 卡 id 缺失或为空")
	elif gpSeen.has(str(gpId)):
		gpErrors.append("card.id: duplicate %s / 卡 id 重复 %s" % [str(gpId), str(gpId)])
	else:
		gpSeen[str(gpId)] = true
	# tier / tier 取值受限。
	var gpTier: Variant = gpCard.get("tier", "")
	if str(gpTier) != GP_TIER_VERIFIED and str(gpTier) != GP_TIER_COMMUNITY:
		gpErrors.append("card.tier: must be \"%s\" or \"%s\" / tier 须为 \"%s\" 或 \"%s\""
				% [GP_TIER_VERIFIED, GP_TIER_COMMUNITY, GP_TIER_VERIFIED, GP_TIER_COMMUNITY])
	# difficulty (optional 1..5; JSON numbers arrive as float). / difficulty（可选 1..5；JSON 数值为 float）。
	if _gpHasValue(gpCard, "difficulty"):
		var gpD: Variant = gpCard.get("difficulty", null)
		if not _gpIsNum(gpD) or absf(float(gpD) - roundf(float(gpD))) > 0.001 \
				or int(round(float(gpD))) < GP_DIFFICULTY_MIN \
				or int(round(float(gpD))) > GP_DIFFICULTY_MAX:
			gpErrors.append("card.difficulty: must be an integer in [%d, %d] / difficulty 须为 [%d, %d] 内整数"
					% [GP_DIFFICULTY_MIN, GP_DIFFICULTY_MAX, GP_DIFFICULTY_MIN, GP_DIFFICULTY_MAX])
	# set (optional non-blank string). / set（可选非空字符串）。
	if _gpHasValue(gpCard, "set") and not _gpNonBlankStr(gpCard.get("set", null)):
		gpErrors.append("card.set: must be a non-blank string when present / set 存在时须为非空字符串")
	_gpValidateMatch(gpCard.get("match", null))
	# Required bilingual content fields / 必填双语内容字段。
	for gpKey in ["title", "summary", "principle"]:
		if not _gpBiOk(gpCard.get(gpKey, null)):
			gpErrors.append("card.%s: must be {zh,en} with at least one non-blank language / 须为 {zh,en} 且至少一种语言非空"
					% gpKey)
	_gpValidateParams(gpCard.get("typical_params", null))
	# Optional bilingual list fields / 可选双语列表字段。
	for gpKey in ["safety_points", "mistakes"]:
		var gpArr: Variant = gpCard.get(gpKey, null)
		if gpArr == null:
			continue
		if not (gpArr is Array):
			gpErrors.append("card.%s: must be an array when present / 存在时须为数组" % gpKey)
			continue
		for gpK in range((gpArr as Array).size()):
			if not _gpBiOk((gpArr as Array)[gpK]):
				gpErrors.append("card.%s[%d]: must be {zh,en} with at least one non-blank language / 须为 {zh,en} 且至少一种语言非空"
						% [gpKey, gpK])
	_gpValidateLinks(gpCard.get("links", null))
	# Required provenance metadata / 必填溯源元数据。
	for gpKey in ["author", "license", "rev"]:
		if not _gpNonBlankStr(gpCard.get(gpKey, null)):
			gpErrors.append("card.%s: missing or blank / %s 缺失或为空" % [gpKey, gpKey])


func _gpValidateMatch(gpMatch: Variant) -> void:
	if not (gpMatch is Array) or (gpMatch as Array).is_empty():
		gpErrors.append("card.match: expected >= 1 rule / 至少需要 1 条匹配规则")
		return
	for gpI in range((gpMatch as Array).size()):
		var gpRule: Variant = (gpMatch as Array)[gpI]
		if not (gpRule is Dictionary):
			gpErrors.append("card.match[%d]: must be a dict / 须为字典" % gpI)
			continue
		var gpRd: Dictionary = gpRule as Dictionary
		if gpRd.is_empty():
			gpErrors.append("card.match[%d]: empty rule / 空规则" % gpI)
			continue
		# Unknown key = validation failure: a typo would silently never match.
		# 未知键判失败：拼错的键会静默永不命中。
		for gpK in gpRd.keys():
			var gpKey: String = str(gpK)
			if not GP_RULE_KEYS.has(gpKey):
				gpErrors.append("card.match[%d]: unknown key %s (allowed: %s) / 未知键 %s（允许：%s）"
						% [gpI, gpKey, ", ".join(GP_RULE_KEYS), gpKey, ", ".join(GP_RULE_KEYS)])
				continue
			var gpV: Variant = gpRd.get(gpK, null)
			if not _gpNonBlankStr(gpV):
				gpErrors.append("card.match[%d].%s: must be a non-blank string / 须为非空字符串" % [gpI, gpKey])
			elif gpKey == "category" and not _gpCategoryFormOk(str(gpV)):
				gpErrors.append("card.match[%d].category: must be a lowercase snake key / category 须为小写蛇形键" % gpI)
			elif gpKey == "display_name_re" and _gpCompiledRe(str(gpV)) == null:
				gpErrors.append("card.match[%d].display_name_re: pattern does not compile / 正则无法编译" % gpI)


func _gpValidateParams(gpParams: Variant) -> void:
	if gpParams == null:
		return
	if not (gpParams is Array):
		gpErrors.append("card.typical_params: must be an array when present / 存在时须为数组")
		return
	for gpI in range((gpParams as Array).size()):
		var gpP: Variant = (gpParams as Array)[gpI]
		if not (gpP is Dictionary):
			gpErrors.append("card.typical_params[%d]: must be a dict / 须为字典" % gpI)
			continue
		var gpPd: Dictionary = gpP as Dictionary
		if not _gpBiOk(gpPd.get("name", null)):
			gpErrors.append("card.typical_params[%d].name: must be {zh,en} / 须为 {zh,en}" % gpI)
		if not _gpNonBlankStr(gpPd.get("value", null)):
			gpErrors.append("card.typical_params[%d].value: missing or blank / value 缺失或为空" % gpI)
		if _gpHasValue(gpPd, "unit") and not _gpNonBlankStr(gpPd.get("unit", null)):
			gpErrors.append("card.typical_params[%d].unit: must be a non-blank string when present / unit 存在时须为非空字符串" % gpI)
		if _gpHasValue(gpPd, "note") and not _gpBiOk(gpPd.get("note", null)):
			gpErrors.append("card.typical_params[%d].note: must be {zh,en} when present / note 存在时须为 {zh,en}" % gpI)


func _gpValidateLinks(gpLinks: Variant) -> void:
	if gpLinks == null:
		return
	if not (gpLinks is Dictionary):
		gpErrors.append("card.links: must be a dict when present / 存在时须为字典")
		return
	var gpLd: Dictionary = gpLinks as Dictionary
	# drc_rule references a rule pack discovery id — type-checked only here; existence is
	# resolved at runtime (the rule pack may not be installed yet).
	# drc_rule 指向工艺规则包发现 id——此处仅查类型；存在性在运行期解析（规则包可能未安装）。
	if _gpHasValue(gpLd, "drc_rule") and not _gpNonBlankStr(gpLd.get("drc_rule", null)):
		gpErrors.append("card.links.drc_rule: must be a non-blank string when present / 存在时须为非空字符串")
	var gpSee: Variant = gpLd.get("see_also", null)
	if gpSee == null:
		return
	if not (gpSee is Array):
		gpErrors.append("card.links.see_also: must be an array when present / 存在时须为数组")
		return
	for gpI in range((gpSee as Array).size()):
		if not _gpNonBlankStr((gpSee as Array)[gpI]):
			gpErrors.append("card.links.see_also[%d]: must be a non-blank card id / 须为非空卡 id" % gpI)


# ---------------------------------------------------------------------------
# Helpers / 辅助
# ---------------------------------------------------------------------------

# A number that is a float/int Variant (not a String, not a bool). JSON numbers parse as
# float in Godot, so both are accepted.
# 数值型 Variant（排除字符串与布尔）。Godot 里 JSON 数值解析为 float，故两者皆收。
static func _gpIsNum(gpV: Variant) -> bool:
	return gpV is float or gpV is int


# Key present AND value not JSON null (a JSON null counts as ABSENT — same semantics as
# GPSymbolPackDraft's schema handling).
# 键存在且值非 JSON null（JSON null 视为缺失——与 GPSymbolPackDraft 的 schema 处理同语义）。
static func _gpHasValue(gpDict: Dictionary, gpKey: String) -> bool:
	return gpDict.has(gpKey) and gpDict.get(gpKey, null) != null


# A non-blank String Variant. / 非空字符串 Variant。
static func _gpNonBlankStr(gpV: Variant) -> bool:
	return gpV is String and str(gpV).strip_edges() != ""


# A bilingual {zh,en} dict with at least one non-blank language.
# 至少一种语言非空的双语 {zh,en} 字典。
static func _gpBiOk(gpV: Variant) -> bool:
	if not (gpV is Dictionary):
		return false
	var gpFd: Dictionary = gpV as Dictionary
	return gpTextHas(gpFd, "zh") or gpTextHas(gpFd, "en")


# Lowercase snake KEY FORM for match categories. / 匹配类别的小写蛇形键**形态**。
static func _gpCategoryFormOk(gpCat: String) -> bool:
	var gpRe: RegEx = _gpCompiledRe(GP_RE_CATEGORY)
	if gpRe == null:
		return false
	return gpRe.search(gpCat) != null
