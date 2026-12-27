extends "res://tests/gp_test.gd"
# Headless regression tests for GPKnowledgePack (ADR-54, P0 batch A): schema v1 validation
# with row-level attribution, bilingual fallback, and the matching pure functions over the
# card_ref DTO (explicit reference > exact > regex > category, load-order tie-break).
# GPKnowledgePack 的 headless 回归测试（ADR-54，P0 批次 A）：schema v1 校验（行级归因）、
# 双语回退、以及 card_ref DTO 之上的匹配纯函数（显式引用 > 精确 > 正则 > 类别，装载序同秩裁决）。
# Purity contract: the suite exercises the pack as PLAIN DICTIONARIES — no FileAccess, no
# autoload, no Node — mirroring how io/ui/app will consume it.
# 纯度契约：套件以**纯字典**驱动卡包——零 FileAccess、零 autoload、零 Node——与 io/ui/app
# 的消费方式一致。


# A minimal VALID card (all required fields). / 一张最小**合法**卡（全部必填字段）。
func _gpValidCard(gpId: String, gpMatch: Array) -> Dictionary:
	return {
		"id": gpId,
		"tier": "community",
		"match": gpMatch,
		"title": {"zh": "卡 " + gpId, "en": "Card " + gpId},
		"summary": {"zh": "概述", "en": "summary"},
		"principle": {"zh": "原理", "en": "principle"},
		"author": "Jonson Wang", "license": "CC-BY-4.0", "rev": "2026-12-24",
	}


# A minimal VALID pack wrapping the given cards. / 包裹给定卡的最小**合法**包。
func _gpValidPack(gpCards: Array) -> Dictionary:
	return {"schema_version": 1, "pack_name": "gp-knowledge-core-v1", "cards": gpCards}


# ---- Validation: acceptance / 校验：合法包 ----

func gpTestValidPackAccepts() -> void:
	var gpPack: GPKnowledgePack = GPKnowledgePack.gpFromDict(_gpValidPack([
		_gpValidCard("card-pump-centrifugal", [{"category": "pump", "display_name": "离心泵"}]),
		_gpValidCard("card-tank-atmospheric", [{"display_name_re": "罐"}]),
	]))
	gpCheck(gpPack.gpIsValid(), "a full valid pack should validate clean: %s" % gpPack.gpErrors)
	gpEq(gpPack.gpPackName(), "gp-knowledge-core-v1", "pack name accessor")
	gpEq(gpPack.gpCardIds().size(), 2, "two cards survive validation")


# ---- Validation: top level / 校验：顶层 ----

func gpTestSchemaVersionFrozen() -> void:
	var gpPack: GPKnowledgePack = GPKnowledgePack.gpFromDict(_gpValidPack([_gpValidCard("a", [{"category": "pump"}])]))
	gpPack.gpPackDict["schema_version"] = 2
	gpPack.gpValidate()
	gpCheck(not gpPack.gpIsValid(), "schema_version 2 must be rejected")
	gpCheck(gpPack.gpErrors[0].contains("schema_version"), "failure names the field")

	var gpPack2: GPKnowledgePack = GPKnowledgePack.gpFromDict({"pack_name": "x", "cards": []})
	gpCheck(not gpPack2.gpIsValid(), "missing schema_version must be rejected")


func gpTestEmptyAndNamelessPackRejected() -> void:
	var gpPack: GPKnowledgePack = GPKnowledgePack.gpFromDict({})
	gpCheck(not gpPack.gpIsValid(), "an empty dict is rejected")
	gpCheck(gpPack.gpErrors[0].contains("pack.empty"), "failure names the empty pack")
	var gpPack2: GPKnowledgePack = GPKnowledgePack.gpFromDict(
		{"schema_version": 1, "pack_name": "  ", "cards": [_gpValidCard("a", [{"category": "pump"}])]})
	gpCheck(not gpPack2.gpIsValid(), "a blank pack_name is rejected")

	var gpPack3: GPKnowledgePack = GPKnowledgePack.gpFromDict({"schema_version": 1, "pack_name": "x", "cards": []})
	gpCheck(not gpPack3.gpIsValid(), "an empty cards array is rejected")


# ---- Validation: card fields with row attribution / 校验：卡字段与行归因 ----

func gpTestCardIdRequiredUniqueAndAttributed() -> void:
	var gpC0: Dictionary = _gpValidCard("", [{"category": "pump"}])
	var gpC1: Dictionary = _gpValidCard("dup", [{"category": "pump"}])
	var gpC2: Dictionary = _gpValidCard("dup", [{"category": "pump"}])
	var gpPack: GPKnowledgePack = GPKnowledgePack.gpFromDict(_gpValidPack([gpC0, gpC1, gpC2]))
	gpCheck(not gpPack.gpIsValid(), "blank + duplicate ids must be rejected")
	gpCheck(gpPack.gpErrors[0].begins_with("cards[0]:"), "blank id attributes to row 0")
	gpCheck(gpPack.gpErrors[1].begins_with("cards[2]:"), "duplicate id attributes to row 2, not row 1")


func gpTestTierRestricted() -> void:
	var gpC: Dictionary = _gpValidCard("a", [{"category": "pump"}])
	gpC["tier"] = "rare"
	var gpPack: GPKnowledgePack = GPKnowledgePack.gpFromDict(_gpValidPack([gpC]))
	gpCheck(not gpPack.gpIsValid(), "an unknown tier must be rejected")
	gpCheck(gpPack.gpErrors[0].contains("card.tier"), "failure names card.tier")


func gpTestDifficultyBounds() -> void:
	for gpBad in [0, 6, 2.5]:
		var gpC: Dictionary = _gpValidCard("a", [{"category": "pump"}])
		gpC["difficulty"] = gpBad
		var gpPack: GPKnowledgePack = GPKnowledgePack.gpFromDict(_gpValidPack([gpC]))
		gpCheck(not gpPack.gpIsValid(), "difficulty %s out of 1..5 must be rejected" % str(gpBad))
	var gpGood: Dictionary = _gpValidCard("a", [{"category": "pump"}])
	gpGood["difficulty"] = 4
	var gpPack2: GPKnowledgePack = GPKnowledgePack.gpFromDict(_gpValidPack([gpGood]))
	gpCheck(gpPack2.gpIsValid(), "integer difficulty 4 is accepted: %s" % gpPack2.gpErrors)


func gpTestMatchRulesValidated() -> void:
	# Empty rule / 空规则。
	var gpPack: GPKnowledgePack = GPKnowledgePack.gpFromDict(_gpValidPack([_gpValidCard("a", [{}])]))
	gpCheck(not gpPack.gpIsValid(), "an empty match rule is rejected")
	# Unknown key — a typo would silently never match / 未知键——拼错会静默永不命中。
	var gpC: Dictionary = _gpValidCard("a", [{"categorie": "pump"}])
	var gpPack2: GPKnowledgePack = GPKnowledgePack.gpFromDict(_gpValidPack([gpC]))
	gpCheck(not gpPack2.gpIsValid(), "an unknown rule key is rejected (no silent dead rules)")
	gpCheck(gpPack2.gpErrors[0].contains("unknown key"), "failure names the unknown key")
	# Non-compiled regex / 无法编译的正则。
	var gpC2: Dictionary = _gpValidCard("a", [{"display_name_re": "塔(?!"}])
	var gpPack3: GPKnowledgePack = GPKnowledgePack.gpFromDict(_gpValidPack([gpC2]))
	gpCheck(not gpPack3.gpIsValid(), "a non-compiling regex is rejected")
	# Bad category form / 类别形态非法。
	var gpC3: Dictionary = _gpValidCard("a", [{"category": "Pump"}])
	var gpPack4: GPKnowledgePack = GPKnowledgePack.gpFromDict(_gpValidPack([gpC3]))
	gpCheck(not gpPack4.gpIsValid(), "an uppercase category key form is rejected")


func gpTestBilingualAndMetadataRequired() -> void:
	var gpC: Dictionary = _gpValidCard("a", [{"category": "pump"}])
	gpC["summary"] = {"zh": "  ", "en": ""}
	var gpPack: GPKnowledgePack = GPKnowledgePack.gpFromDict(_gpValidPack([gpC]))
	gpCheck(not gpPack.gpIsValid(), "a blank-both-languages summary is rejected")

	var gpC2: Dictionary = _gpValidCard("a", [{"category": "pump"}])
	gpC2.erase("author")
	var gpPack2: GPKnowledgePack = GPKnowledgePack.gpFromDict(_gpValidPack([gpC2]))
	gpCheck(not gpPack2.gpIsValid(), "missing author is rejected")

	var gpC3: Dictionary = _gpValidCard("a", [{"category": "pump"}])
	gpC3["safety_points"] = [{"zh": "  ", "en": ""}]
	var gpPack3: GPKnowledgePack = GPKnowledgePack.gpFromDict(_gpValidPack([gpC3]))
	gpCheck(not gpPack3.gpIsValid(), "a blank safety point is rejected")

	var gpC4: Dictionary = _gpValidCard("a", [{"category": "pump"}])
	gpC4["typical_params"] = [{"name": {"zh": "扬程", "en": "Head"}, "value": "5–80", "unit": "m",
		"note": {"zh": "", "en": ""}}]
	var gpPack4: GPKnowledgePack = GPKnowledgePack.gpFromDict(_gpValidPack([gpC4]))
	gpCheck(not gpPack4.gpIsValid(), "a blank-both note in typical_params is rejected")


# ---- Bilingual fallback / 双语回退 ----

func gpTestBilingualFallback() -> void:
	gpEq(GPKnowledgePack.gpText({"zh": "扬程", "en": "Head"}, "zh"), "扬程", "zh resolved directly")
	gpEq(GPKnowledgePack.gpText({"zh": "扬程", "en": "Head"}, "en"), "Head", "en resolved directly")
	gpEq(GPKnowledgePack.gpText({"zh": "扬程"}, "en"), "扬程", "en falls back to zh")
	gpEq(GPKnowledgePack.gpText({"en": "Head"}, "zh"), "Head", "zh falls back to en")
	gpEq(GPKnowledgePack.gpText({"zh": "", "en": ""}, "zh"), "", "blank-both yields empty string")
	gpCheck(GPKnowledgePack.gpTextHas({"zh": "x"}, "zh"), "gpTextHas true for own language")
	gpCheck(not GPKnowledgePack.gpTextHas({"zh": "x"}, "en"), "gpTextHas false marks the fallback")
	gpCheck(not GPKnowledgePack.gpTextHas({}, "zh"), "gpTextHas false on missing field")


# ---- Matching: explicit reference / 匹配：显式引用 ----

func gpTestExplicitReferenceWins() -> void:
	var gpCards: Array = [
		_gpValidCard("card-pump-exact", [{"category": "pump", "display_name": "离心泵"}]),
		_gpValidCard("card-bundled", [{"category": "pump"}]),
	]
	# The def carries an explicit reference -> the exact-rule card must NOT win.
	# def 携带显式引用 -> 精确规则卡不得胜出。
	var gpRef: Dictionary = {"category": "pump", "display_name": "离心泵", "knowledge": "card-bundled"}
	gpEq(GPKnowledgePack.gpResolveCardId(gpRef, gpCards), "card-bundled",
		"the explicit def reference beats the exact match")


func gpTestExplicitReferenceDegradesWhenCardMissing() -> void:
	# The referenced card is not installed -> fall back to rules, never a dangling binding.
	# 被引用的卡未安装 -> 回退规则求值，绝不绑定悬空。
	var gpCards: Array = [
		_gpValidCard("card-pump-exact", [{"category": "pump", "display_name": "离心泵"}]),
	]
	var gpRef: Dictionary = {"category": "pump", "display_name": "离心泵", "knowledge": "card-gone"}
	gpEq(GPKnowledgePack.gpResolveCardId(gpRef, gpCards), "card-pump-exact",
		"a missing explicit reference degrades to rule evaluation")


# ---- Matching: rank ordering / 匹配：秩序 ----

func gpTestExactBeatsRegexBeatsCategory() -> void:
	var gpCards: Array = [
		_gpValidCard("card-family", [{"display_name_re": "泵"}]),
		_gpValidCard("card-generic", [{"category": "pump"}]),
		_gpValidCard("card-exact", [{"category": "pump", "display_name": "离心泵"}]),
	]
	var gpRef: Dictionary = {"category": "pump", "display_name": "离心泵"}
	gpEq(GPKnowledgePack.gpResolveCardId(gpRef, gpCards), "card-exact", "exact beats regex+category")

	var gpCards2: Array = [
		_gpValidCard("card-family", [{"display_name_re": "泵"}]),
		_gpValidCard("card-generic", [{"category": "pump"}]),
	]
	gpEq(GPKnowledgePack.gpResolveCardId(gpRef, gpCards2), "card-family", "regex beats category")

	var gpCards3: Array = [_gpValidCard("card-generic", [{"category": "pump"}])]
	gpEq(GPKnowledgePack.gpResolveCardId(gpRef, gpCards3), "card-generic", "category-only still matches")

	gpEq(GPKnowledgePack.gpResolveCardId({"category": "tank", "display_name": "储罐"}, gpCards), "",
		"no hit yields an empty id")


func gpTestLoadOrderBreaksTies() -> void:
	var gpFirst: Dictionary = _gpValidCard("card-first", [{"category": "pump"}])
	var gpSecond: Dictionary = _gpValidCard("card-second", [{"category": "pump"}])
	gpEq(GPKnowledgePack.gpResolveCardId({"category": "pump", "display_name": "离心泵"},
		[gpFirst, gpSecond]), "card-first", "same rank keeps the first card in load order")
	gpEq(GPKnowledgePack.gpResolveCardId({"category": "pump", "display_name": "离心泵"},
		[gpSecond, gpFirst]), "card-second", "reversing the order reverses the tie-break")


func gpTestMultiRuleCardTakesBestRank() -> void:
	# One card carrying BOTH a generic and an exact rule competes at its BEST rank.
	# 同卡携带泛化与精确两条规则时，按其**最佳**秩参战。
	var gpHybrid: Dictionary = _gpValidCard("card-hybrid",
		[{"category": "pump"}, {"category": "pump", "display_name": "离心泵"}])
	var gpPureExact: Dictionary = _gpValidCard("card-pure", [{"category": "pump"}])
	var gpRef: Dictionary = {"category": "pump", "display_name": "离心泵"}
	gpEq(GPKnowledgePack.gpResolveCardId(gpRef, [gpPureExact, gpHybrid]), "card-hybrid",
		"the hybrid card competes at exact rank and wins")


func gpTestEveryCarriedKeyMustMatch() -> void:
	# A rule with category + regex matches ONLY when both hit.
	# 携带类别 + 正则的规则仅在两者同时命中时才命中。
	var gpCards: Array = [_gpValidCard("card-regex-pump", [{"category": "pump", "display_name_re": "泵"}])]
	gpEq(GPKnowledgePack.gpResolveCardId({"category": "pump", "display_name": "离心泵"}, gpCards),
		"card-regex-pump", "category+regex hit together")
	gpEq(GPKnowledgePack.gpResolveCardId({"category": "tank", "display_name": "离心泵"}, gpCards),
		"", "regex hit alone is NOT enough: the category gate fails the rule")
	gpEq(GPKnowledgePack.gpResolveCardId({"category": "pump", "display_name": "储罐"}, gpCards),
		"", "category hit alone is NOT enough: the regex gate fails the rule")


func gpTestInvalidRefYieldsEmpty() -> void:
	var gpCards: Array = [_gpValidCard("card-generic", [{"category": "pump"}])]
	gpEq(GPKnowledgePack.gpResolveCardId({}, gpCards), "", "an empty ref resolves to nothing")
	gpEq(GPKnowledgePack.gpResolveCardId({"category": "", "display_name": ""}, gpCards), "",
		"a blank-both ref resolves to nothing")


# ---- Purity: regex cache consistency / 纯度：正则缓存一致性 ----

func gpTestRegexCacheStable() -> void:
	var gpA: RegEx = GPKnowledgePack._gpCompiledRe("^泵")
	var gpB: RegEx = GPKnowledgePack._gpCompiledRe("^泵")
	gpCheck(gpA == gpB, "the cache returns the same compiled instance")
	gpCheck(GPKnowledgePack._gpCompiledRe("塔(?!") == null, "an uncompilable pattern yields null")
