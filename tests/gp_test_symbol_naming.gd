class_name GPSymbolNamingTest
extends GPGTest
# Copyright © 2026 Jonson Wang
# Guards the project-wide symbol id rule v2 (L/D/UC - category - sequence, ADR-53).
# 守护项目级图元 id 规则 v2（L/D/UC - 类别码 - 序号，ADR-53）。
#
# Three things are defended here / 这里守住三件事：
#   1. the rule itself — parse / validate / allocate / batch behave as documented
#      规则本身 —— 解析 / 校验 / 分配 / 批量分配的行为与文档一致
#   2. the migration — pre-v2 no-separator ids translate, unknown ids pass through
#      迁移 —— v2 前无分隔符 id 可翻译，未知 id 原样通过
#   3. the DATA still follows the rule — every built-in def must carry a canonical v2 id, and
#      the legacy alias table must match the map the generator wrote to disk
#      数据仍符合规则 —— 每个内置图元都须持有 v2 规范 id，且旧 id 别名表须与生成器落盘的映射一致


func gpTestCanonicalIdsValidate() -> void:
	for gpId in ["L-VALVE-001", "D-PUMP-002", "UC-GENERAL-001", "L-INSTRUMENT-009",
			"L-GENERAL-012", "UC-VALVE-1000", "L-TANK-001"]:
		gpCheck(GPSymbolNaming.gpIsValid(gpId), "canonical id accepted: %s" % gpId)


func gpTestMalformedIdsRejected() -> void:
	# Wrong source, short sequence, lower case, empty, trailing junk, digits in the category,
	# and the pre-v2 no-separator form (it is a LEGACY form now, never canonical).
	# 来源码错误、序号位数不足、小写、空串、尾部多余字符、类别码含数字，
	# 以及 v2 前无分隔符形态（它现在是**旧形态**，绝非规范形态）。
	for gpId in ["X-VALVE-001", "L-VALVE-01", "l-valve-001", "", "L-VALVE-00A",
			"L-VALVE001", "P_CentrifugalPump_001", "LVALVE001", "UC-VALVE-001extra",
			"UC-VALV-E-001"]:
		gpCheck(not GPSymbolNaming.gpIsValid(gpId), "malformed id rejected: %s" % gpId)


func gpTestLegacyFormIsRecognisedButNeverCanonical() -> void:
	# Pre-v2 no-separator ids stay recognizable (read-only compatibility) but must never
	# pass the canonical validator — new allocations can only mint v2 ids.
	# v2 前无分隔符 id 保持可识别（只读兼容），但绝不能通过规范校验 —— 新分配只能铸 v2 id。
	for gpId in ["CVALVE001", "DPUMP001", "LHEAT002", "LGENERAL012"]:
		gpCheck(GPSymbolNaming.gpIsLegacy(gpId), "legacy form recognised: %s" % gpId)
		gpCheck(not GPSymbolNaming.gpIsValid(gpId), "legacy form is NOT canonical: %s" % gpId)


func gpTestParseSplitsTheThreeParts() -> void:
	var gpP: Dictionary = GPSymbolNaming.gpParse("L-INSTRUMENT-009")
	gpEq(gpP.get("source", ""), "L", "source code parsed")
	gpEq(gpP.get("category", ""), "INSTRUMENT", "category code parsed")
	gpEq(gpP.get("seq", -1), 9, "sequence parsed as a number")
	var gpW: Dictionary = GPSymbolNaming.gpParse("UC-VALVE-1000")
	gpEq(gpW.get("source", ""), "UC", "two-letter source parsed (registry longest-match)")
	gpEq(gpW.get("seq", -1), 1000, "widened 4-digit sequence parsed")
	gpEq(GPSymbolNaming.gpParse("nonsense"), {}, "unparseable id yields an empty dict")
	gpEq(GPSymbolNaming.gpParse("CVALVE001"), {}, "legacy id is not canonical-parseable")


func gpTestCategoryCode() -> void:
	gpEq(GPSymbolNaming.gpCategoryCode("valve"), "VALVE", "plain category upper-cased")
	gpEq(GPSymbolNaming.gpCategoryCode("instrument"), "INSTRUMENT", "long category kept whole")
	gpEq(GPSymbolNaming.gpCategoryCode("instrument_signal"), "INSTRUMENTSIGNAL",
		"underscore dropped so the code stays one token")
	gpEq(GPSymbolNaming.gpCategoryCode(""), "GENERAL", "empty category falls back")
	gpEq(GPSymbolNaming.gpCategoryCode("离心泵"), "GENERAL",
		"CJK-only category falls back (no ASCII letters)")


func gpTestPrefix() -> void:
	gpEq(GPSymbolNaming.gpPrefix("L", "valve"), "L-VALVE-", "library valve prefix")
	gpEq(GPSymbolNaming.gpPrefix("UC", "tank"), "UC-TANK-", "two-letter user prefix")
	gpEq(GPSymbolNaming.gpPrefix("D", "pump"), "D-PUMP-", "developer pack prefix")


func gpTestRegistryIsTheSingleAuthority() -> void:
	# The regex accepts exactly the registry's sources and nothing else — including the
	# two-letter UC token (only possible when the pattern is derived from the registry).
	# 正则只接受注册表内的来源 —— 包括两字母 UC（只有从注册表推导才可能做到）。
	gpEq(GPSymbolNaming.GP_SOURCES.size(), 3, "registry holds exactly three sources")
	gpCheck(GPSymbolNaming.GP_SOURCES.has("L"), "library source registered")
	gpCheck(GPSymbolNaming.GP_SOURCES.has("D"), "developer source registered")
	gpCheck(GPSymbolNaming.GP_SOURCES.has("UC"), "user source registered")


func gpTestAllocateStartsAt001() -> void:
	var gpTaken: Array[String] = []
	gpEq(GPSymbolNaming.gpAllocate("UC", "valve", gpTaken), "UC-VALVE-001",
		"an empty family starts at 001")


func gpTestAllocateContinuesAfterTheHighest() -> void:
	var gpTaken: Array[String] = ["L-VALVE-001", "L-VALVE-002", "L-VALVE-008"]
	gpEq(GPSymbolNaming.gpAllocate("L", "valve", gpTaken), "L-VALVE-009",
		"allocation continues after the HIGHEST sequence, not after the count")


func gpTestAllocateNeverReusesARetiredNumber() -> void:
	# L-VALVE-001 was deleted. Reusing its number would make an old *.pid.json resolve to a
	# DIFFERENT symbol that now occupies 001 — the whole reason the sequence is monotonic.
	# L-VALVE-001 已被删除。复用其号码会让旧 *.pid.json 解析到「现在占用 001」的另一个图元
	# —— 这正是序号必须单调递增的理由。
	var gpTaken: Array[String] = ["L-VALVE-002", "L-VALVE-003"]
	gpEq(GPSymbolNaming.gpAllocate("L", "valve", gpTaken), "L-VALVE-004",
		"the gap at 001 is NOT reused")


func gpTestAllocateWidensBeyond999() -> void:
	# Elastic sequence: 999 is no longer a ceiling — the family grows a digit with zero
	# migration, and the widened tail is still scanned by gpMaxSeq (a fixed-width filter
	# here would mint DUPLICATES).
	# 弹性序号：999 不再是天花板 —— 族升一位、存量零迁移，且升宽后的尾段仍被 gpMaxSeq
	# 扫描（此处若按定宽过滤会铸出**重复 id**）。
	var gpFull: Array[String] = ["UC-VALVE-999"]
	gpEq(GPSymbolNaming.gpAllocate("UC", "valve", gpFull), "UC-VALVE-1000",
		"exhausting 999 widens to 4 digits instead of refusing")
	var gpMixed: Array[String] = ["UC-VALVE-999", "UC-VALVE-1000"]
	gpEq(GPSymbolNaming.gpAllocate("UC", "valve", gpMixed), "UC-VALVE-1001",
		"mixed-width family keeps counting from the true max")


func gpTestAllocateRefusesUnknownSource() -> void:
	var gpTaken: Array[String] = []
	gpEq(GPSymbolNaming.gpAllocate("X", "valve", gpTaken), "", "unknown source code refused")
	gpEq(GPSymbolNaming.gpAllocate("C", "valve", gpTaken), "",
		"the pre-v2 source letter C is retired and never allocated again")


func gpTestMaxSeqIgnoresOtherFamilies() -> void:
	var gpTaken: Array[String] = ["L-VALVE-007", "UC-PUMP-002", "L-INSTRUMENT-009", "L-GENERAL-001"]
	gpEq(GPSymbolNaming.gpMaxSeq("L-VALVE-", gpTaken), 7, "library valve family max")
	gpEq(GPSymbolNaming.gpMaxSeq("UC-PUMP-", gpTaken), 2, "user pump family max")
	gpEq(GPSymbolNaming.gpMaxSeq("UC-TANK-", gpTaken), 0, "unknown family reports zero")
	gpEq(GPSymbolNaming.gpMaxSeq("L-INSTRUMENT-", gpTaken), 9, "long category family max")


func gpTestBatchAllocateStaysUniqueWithinTheBatch() -> void:
	# The W18 wizard batch path depends on this: one atomic call, each id absorbed
	# immediately — no duplicates WITHIN the batch, and the taken set grows by exactly COUNT.
	# W18 向导批量路径依赖此入口：一次原子调用、每个 id 即时并入 —— 批内绝不重号，
	# 且 taken 集合恰好增长 COUNT 个。
	var gpTaken: Array[String] = []
	var gpOut: Array[String] = GPSymbolNaming.gpAllocateBatch("UC", "valve", 3, gpTaken)
	gpEq(gpOut.size(), 3, "batch allocates the requested count")
	gpEq(gpOut[0], "UC-VALVE-001", "batch first id")
	gpEq(gpOut[1], "UC-VALVE-002", "batch second id")
	gpEq(gpOut[2], "UC-VALVE-003", "batch third id")
	gpEq(gpTaken.size(), 3, "taken set absorbed every batch id")
	var gpAgain: Array[String] = GPSymbolNaming.gpAllocateBatch("UC", "valve", 2, gpTaken)
	gpEq(gpAgain[0], "UC-VALVE-004", "a second batch continues the family")
	gpEq(gpAgain[1], "UC-VALVE-005", "and stays unique against the first batch")
	var gpEmpty: Array[String] = GPSymbolNaming.gpAllocateBatch("X", "valve", 3, gpTaken)
	gpEq(gpEmpty.size(), 0, "unknown source yields an empty batch")
	var gpWide: Array[String] = GPSymbolNaming.gpAllocateBatch("UC", "valve", 2,
		["UC-VALVE-999"] as Array[String])
	gpEq(gpWide[0], "UC-VALVE-1000", "batch crosses the 999 boundary by widening")
	gpEq(gpWide[1], "UC-VALVE-1001", "and keeps counting across widths")


func gpTestLegacyNameIdsMigrate() -> void:
	gpEq(GPSymbolNaming.gpMigrate("centrifugal_pump"), "L-PUMP-001",
		"the centrifugal pump kept its identity across the v2 rule change")
	gpEq(GPSymbolNaming.gpMigrate("vessel_with_dished_heads"), "L-TANK-001", "vessel migrated")
	gpEq(GPSymbolNaming.gpMigrate("ball_valve"), "L-VALVE-002", "ball valve migrated")


func gpTestNoSeparatorIdsMigrateToV2() -> void:
	# Pre-v2 ids translate by generic prefix rewrite: D folds into L (DEXPI is a built-in),
	# C folds into UC (user custom); L keeps its letter and gains the dashes.
	# v2 前 id 经通用前缀改写翻译：D 并入 L（DEXPI 是内置），C 并入 UC（用户自定义）；
	# L 保留字母、补上分隔符。
	gpEq(GPSymbolNaming.gpMigrate("DVALVE001"), "L-VALVE-001", "DEXPI D id folds into L")
	gpEq(GPSymbolNaming.gpMigrate("DPUMP002"), "L-PUMP-002", "DEXPI pump migrated")
	gpEq(GPSymbolNaming.gpMigrate("CVALVE001"), "UC-VALVE-001", "user C id folds into UC")
	gpEq(GPSymbolNaming.gpMigrate("CPUMP003"), "UC-PUMP-003", "custom pump migrated")
	gpEq(GPSymbolNaming.gpMigrate("LHEAT002"), "L-HEAT-002", "library id gains dashes")
	gpEq(GPSymbolNaming.gpMigrate("LGENERAL012"), "L-GENERAL-012", "library general migrated")


func gpTestUnknownIdsPassThroughUnchanged() -> void:
	# User symbols authored before any rule have no alias; silently renumbering them would
	# break that user's saved files.
	# 任何规则之前用户自建的图元没有别名条目；静默重新编号会破坏该用户的存档。
	gpEq(GPSymbolNaming.gpMigrate("my_valve"), "my_valve", "user symbol left alone")
	gpEq(GPSymbolNaming.gpMigrate("离心泵"), "离心泵", "CJK user symbol left alone")
	gpCheck(not GPSymbolNaming.gpIsLegacy("my_valve"), "user symbol is not flagged legacy")
	gpEq(GPSymbolNaming.gpMigrate("L-VALVE-001"), "L-VALVE-001", "v2 ids pass through untouched")


func gpTestLegacyLookupFindsTheRenamedSymbol() -> void:
	# The whole point of the alias table + prefix rewrite: an old *.pid.json must still open.
	# 别名表 + 前缀改写的全部意义：旧 *.pid.json 必须仍能打开。
	var gpD: GPSymbolDef = GPSymbolLibrary.gpFindById("centrifugal_pump")
	gpCheck(gpD != null, "a pre-rule id still resolves through the library")
	if gpD != null:
		gpEq(gpD.gpId, "L-PUMP-001", "and resolves to the v2-renamed definition")
	var gpOld: GPSymbolDef = GPSymbolLibrary.gpFindById("DPUMP001")
	gpCheck(gpOld != null, "a pre-v2 no-separator id still resolves")
	if gpOld != null:
		gpEq(gpOld.gpId, "L-PUMP-001", "pre-v2 D id resolves to the same v2 definition")


func gpTestEveryBuiltinDefFollowsTheRule() -> void:
	var gpDefs: Array[GPSymbolDef] = GPSymbolPackDexpi.gpDefs()
	gpCheck(gpDefs.size() > 0, "the DEXPI C01 pack is not empty")
	for gpD in gpDefs:
		gpCheck(GPSymbolNaming.gpIsValid(gpD.gpId), "built-in id follows v2: %s" % gpD.gpId)
		gpEq(GPSymbolNaming.gpParse(gpD.gpId).get("source", ""), "L",
			"DEXPI symbols live in the Library namespace (ADR-53): %s" % gpD.gpId)


func gpTestBuiltinIdsAreUnique() -> void:
	var gpSeen: Array[String] = []
	for gpD in GPSymbolPackDexpi.gpDefs():
		gpCheck(not gpSeen.has(gpD.gpId), "no duplicate id in the pack: %s" % gpD.gpId)
		gpSeen.append(gpD.gpId)


func gpTestTakenIdsAreMigrationNormalized() -> void:
	# gpTakenIds feeds allocation: no id it reports may still carry the pre-v2 no-separator
	# spelling, so a legacy id still registered in the library can never collide with a
	# fresh allocation. (The library also holds non-symbol template ids like "TEXT:*" —
	# they are not legacy symbol ids and pass the check trivially.)
	# gpTakenIds 供给分配：其报告的 id 绝不允许仍是 v2 前无分隔符拼写，使库内仍以旧拼写
	# 注册的 id 绝不可能与新分配撞号。（库内还有 "TEXT:*" 等非图元模板 id —— 它们不是
	# 旧图元 id，天然通过检查。）
	for gpId in GPSymbolLibrary.gpTakenIds():
		gpCheck(not GPSymbolNaming.gpIsLegacy(gpId), "taken id is not legacy-spelled: %s" % gpId)


func gpTestAliasTableMatchesTheGeneratedMap() -> void:
	# The generator writes assets/symbol_packs/dexpi/legacy_id_map.json on every run.
	# If that map and the compiled-in table drifted, an old file would resolve differently
	# in a fresh build than in the generator's own output.
	# 生成器每次运行都会写出 assets/symbol_packs/dexpi/legacy_id_map.json。
	# 若该映射与编译进代码的常量表脱节，旧文件在新构建中的解析结果就会与生成器输出不一致。
	var gpPath: String = "res://assets/symbol_packs/dexpi/legacy_id_map.json"
	if not FileAccess.file_exists(gpPath):
		gpCheck(false, "legacy id map is missing: %s" % gpPath)
		return
	var gpF: FileAccess = FileAccess.open(gpPath, FileAccess.READ)
	if gpF == null:
		gpCheck(false, "legacy id map cannot be read")
		return
	var gpText: String = gpF.get_as_text()
	gpF.close()
	var gpParsed: Variant = JSON.parse_string(gpText)
	if not (gpParsed is Dictionary):
		gpCheck(false, "legacy id map is not a JSON object")
		return
	var gpMap: Dictionary = gpParsed as Dictionary
	gpEq(gpMap.size(), GPSymbolNaming.GP_LEGACY_ALIASES.size(),
		"the map and the compiled table hold the same number of aliases")
	for gpOld in gpMap.keys():
		gpEq(GPSymbolNaming.gpMigrate(gpOld), String(gpMap[gpOld]),
			"alias agrees for %s" % gpOld)
