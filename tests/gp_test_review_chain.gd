extends "res://tests/gp_test.gd"
# Headless regression tests for the review CHAIN + issue gate + persistence (W15 B3,
# ADR-49 D4): the D4 decision order (no-roster pass / T-7 skip / full chain), the two
# distinct signoff results, T-4 self-review avoidance, per-item refusal codes, the review
# payload's write-side byte stability, and the xlsx record export.
# 校审链 + 出图闸 + 持久化的 headless 回归测试（W15 B3，ADR-49 D4）：判定序（无名单放行 /
# T-7 跳过 / 完整链）、两种签出结果的刻意区分、T-4 自审回避、逐项拒绝码、校审载荷写侧
# 字节稳定，以及 xlsx 记录单导出。

# The dir the xlsx export writes into (user:// is writable headless).
# xlsx 导出写入的目录（user:// 在 headless 下可写）。
const GP_TMP_DIR: String = "user://cache/gp_test_review_chain"


func gpTestDecisionOrder() -> void:
	var gpChain: Dictionary = GPReviewChain.gpDefaultChain()
	var gpNoSign: Array = [] as Array
	var gpNoComments: Array = [] as Array
	# Order 1: no roster AND chain disabled -> PASS untouched.
	# 判定序 1：无名单且链未启用 → 原样放行。
	gpEq(GPReviewChain.gpGate(gpChain, gpNoSign, gpNoComments, "s1", "zhang", false,
		false, [] as Array).size(), 0,
		"no roster + disabled chain must pass EVEN WITH DRC failing")
	# Order 2: chain disabled (T-7), roster present -> DRC only.
	# 判定序 2：链未启用（T-7），有名单 → 只查 DRC。
	var gpDrcOnly: Array[Dictionary] = GPReviewChain.gpGate(gpChain, gpNoSign, gpNoComments,
		"s1", "zhang", false, true, [] as Array)
	gpEq(gpDrcOnly.size(), 1, "disabled chain + roster must check ONLY drc")
	gpEq(str(gpDrcOnly[0].get("code", "")), GPReviewChain.GP_GATE_DRC,
		"the drc-only miss must carry the drc code")
	gpEq(GPReviewChain.gpGate(gpChain, gpNoSign, gpNoComments, "s1", "zhang", true,
		true, [] as Array).size(), 0, "disabled chain + clean drc must pass")


# The full chain: every missing item reported with its own code; self-review levels are
# reported as self_review, NOT level_pending. / 完整链：每个缺项各带拒绝码；自审级别报
# self_review 而非 level_pending。
func gpTestFullChainGate() -> void:
	var gpChain: Dictionary = GPReviewChain.gpDefaultChain()
	gpChain["enabled"] = true
	(gpChain.get("levels", []) as Array)[0]["reviewer"] = "zhang"
	var gpNoSign: Array = [] as Array
	var gpNoComments: Array = [] as Array
	var gpMissing: Array[Dictionary] = GPReviewChain.gpGate(gpChain, gpNoSign, gpNoComments,
		"s1", "zhang", false, true, [] as Array)
	var gpCodes: Array[String] = []
	for gpM in gpMissing:
		gpCodes.append(str(gpM.get("code", "")))
	gpCheck(gpCodes.has(GPReviewChain.GP_GATE_DRC), "failing drc must be reported")
	gpCheck(gpCodes.has(GPReviewChain.GP_GATE_COMMENTS) == false,
		"no comments means no comments_open item")
	gpEq(gpCodes.count(GPReviewChain.GP_GATE_SELF), 1,
		"the owner-assigned level must report self_review")
	gpEq(gpCodes.count(GPReviewChain.GP_GATE_LEVEL), 2,
		"the other two levels must report level_pending (not 3 — the blocked one is excluded)")
	# Sign everything (except the blocked level), pass DRC -> only comments could remain.
	# 签掉全部（回避级除外）+ DRC 通过 → 只剩意见项可能未清。
	var gpSigns: Array = [
		GPReviewChain.gpSignRecord("s1", "audit", "wang", "t1",
			GPReviewChain.GP_RESULT_CONFIRMED),
		GPReviewChain.gpSignRecord("s1", "approve", "qian", "t2",
			GPReviewChain.GP_RESULT_COMMENTS_CLOSED),
	] as Array
	var gpMissing2: Array[Dictionary] = GPReviewChain.gpGate(gpChain, gpSigns, gpNoComments,
		"s1", "zhang", true, true, [] as Array)
	gpEq(gpMissing2.size(), 1, "only the self-blocked level may remain")
	gpEq(str(gpMissing2[0].get("code", "")), GPReviewChain.GP_GATE_SELF,
		"the remaining item must be the self-review avoidance")


# The two signoff results are distinct in data. / 两种签出结果在数据上刻意区分。
func gpTestSignoffResults() -> void:
	gpEq(GPReviewChain.GP_RESULT_CONFIRMED, "confirmed", "confirmed stays machine-stable")
	gpEq(GPReviewChain.GP_RESULT_COMMENTS_CLOSED, "comments_closed",
		"comments_closed stays machine-stable")
	gpCheck(GPReviewChain.GP_RESULT_CONFIRMED != GPReviewChain.GP_RESULT_COMMENTS_CLOSED,
		"never reviewed and reviewed-clean must never be confusable")
	var gpRaw: Array = [
		{"sheet_id": "s1", "level": "check", "reviewer": "w", "at": "t",
			"result": "bogus"},
		{"sheet_id": "s1", "level": "audit", "reviewer": "w", "at": "t",
			"result": "confirmed"},
		{},
	] as Array
	var gpOut: Array = GPReviewChain.gpNormalizeSignoffs(gpRaw)
	gpEq(gpOut.size(), 1, "a bogus result must be dropped at normalize")


# Write-side byte stability: absent/empty review writes NO key; content rides; a session
# dict wins over the disk fallback. / 写侧字节稳定：缺席/空校审不写键；有内容随行；
# 会话字典压过盘上兜底。
func gpTestPayloadByteStability() -> void:
	var gpOut: Dictionary = {"sheets": [] as Array}
	GPReviewIo.gpAttachReview(gpOut, {}, {})
	gpCheck(not gpOut.has("review"),
		"an empty session + empty disk must leave the key ABSENT (byte stability)")
	var gpPrior: Dictionary = {"review": {"chain": {"enabled": true, "levels": [] as Array},
		"comments": [] as Array, "markups": [] as Array, "signoffs": [] as Array} as Dictionary}
	GPReviewIo.gpAttachReview(gpOut, gpPrior, {})
	gpCheck(gpOut.has("review"),
		"a disk section with an ENABLED chain must ride through")
	# A live-but-emptied review (the user deleted every comment this session) is the
	# AUTHORITATIVE state: the key erases even a present disk section. The disk fallback
	# applies ONLY to callers that pass {} (legacy paths that cannot know better).
	# 会话内被清空的校审（用户本会话删光了意见）是**权威**状态：即使盘上段存在也擦键。
	# 盘上兜底**只**适用于传 {} 的调用方（无从知晓的旧保存路径）。
	var gpLive: Dictionary = GPReviewIo.gpEmptyReview()
	GPReviewIo.gpAttachReview(gpOut, gpPrior, gpLive)
	gpCheck(not gpOut.has("review"),
		"a live-emptied review is authoritative — the key must erase (byte stability)")
	var gpLiveWithComment: Dictionary = gpLive.duplicate(true)
	gpLiveWithComment["comments"] = [GPReviewComment.gpNew("c1", "s", "li", "x", "t")] as Array
	GPReviewIo.gpAttachReview(gpOut, {}, gpLiveWithComment)
	gpEq(((gpOut.get("review", {}) as Dictionary).get("comments", []) as Array).size(), 1,
		"a live review WITH content must WIN over any disk fallback")


# Read-side normalization of a hand-edited review section. / 读侧对手改校审段的归一化。
func gpTestReadReview() -> void:
	var gpRoot: Dictionary = {"review": {
		"chain": {"enabled": true, "levels": [
			{"id": "check", "name": "校对", "reviewer": "w"},
			{"id": "check", "name": "dup", "reviewer": ""},
			{"id": "", "name": "no-id"},
		] as Array},
		"comments": [{"id": "c1", "text": "t", "state": "junk"}, {"id": "c2"}],
		"markups": [{"sheet_id": "s1", "author": "w", "at": "t",
			"pts": [[1.0, 2.0], [3.0, 4.0], [5.0, 6.0]]},
			{"sheet_id": "s1", "pts": [[1.0, 2.0]]}],
		"signoffs": [{"sheet_id": "s1", "level": "check", "reviewer": "w", "at": "t",
			"result": "confirmed"}],
	} as Dictionary}
	var gpR: Dictionary = GPReviewIo.gpReadReview(gpRoot)
	gpCheck(GPReviewChain.gpIsEnabled(gpR.get("chain", {}) as Dictionary),
		"the enabled flag must survive the round trip")
	gpEq((gpR.get("chain", {}) as Dictionary).get("levels", [] as Array).size(), 1,
		"duplicate and empty level ids must be dropped")
	gpEq((gpR.get("comments", []) as Array).size(), 1,
		"the junk-state comment normalizes, the textless one drops")
	gpEq((gpR.get("markups", []) as Array).size(), 1,
		"a valid stroke survives, a one-point stroke drops")
	gpEq(GPReviewIo.gpReadReview({}).get("chain", {}) != null, true,
		"reading an archive WITHOUT the key must still return the default-shaped review")


# The xlsx record export writes a real file with both ledgers.
# xlsx 记录单导出写出含两张台账的真实文件。
func gpTestRecordExport() -> void:
	DirAccess.make_dir_recursive_absolute(GP_TMP_DIR)
	var gpReview: Dictionary = GPReviewIo.gpEmptyReview()
	gpReview["comments"] = [GPReviewComment.gpNew("c1", "s1", "li", "缺切断阀",
		"2026-11-24T09:00:00", "check")] as Array
	gpReview["signoffs"] = [GPReviewChain.gpSignRecord("s1", "check", "wang", "t1",
		GPReviewChain.GP_RESULT_CONFIRMED)] as Array
	var gpRes: GPIOResult = GPReviewIo.gpExportRecord(gpReview,
		{"s1": "萃取区"} as Dictionary, {"output_dir": GP_TMP_DIR, "name_prefix": "T"} as Dictionary)
	gpCheck(gpRes.gpIsOk(), "the record export must succeed: " + gpRes.gpCode)
	var gpPath: String = str((gpRes.gpPayload as Dictionary).get("path", ""))
	gpCheck(gpPath.begins_with(GP_TMP_DIR) and gpPath.ends_with(".xlsx"),
		"the export path must live in the requested dir with the xlsx suffix")
	gpCheck(FileAccess.file_exists(gpPath), "the xlsx file must exist on disk")
	var gpRead: Dictionary = GPXlsxPackage.gpReadArchive(gpPath)
	gpCheck(bool(gpRead.get("ok", false)), "the written file must parse as a valid xlsx")
	var gpFail: GPIOResult = GPReviewIo.gpExportRecord(gpReview, {} as Dictionary,
		{} as Dictionary)
	gpEq(gpFail.gpCode, "review.no_output_dir",
		"a missing output dir must refuse with the honest code")


# W16b (ADR-50 amendment) chain EDITING: add / remove / move / rename are pure list
# surgery over an ALREADY order-generic model — 2..4+ levels all walk; reorder changes
# the walk order; pending sheets guard removal. / W16b（ADR-50 补充）链**编辑**：增删移序
# 改名是对**本就顺序无关**模型的纯列表手术 —— 2..4+ 级都能走通；移序改变流转顺序；
# 在途图纸为删除提供防护。
func gpTestChainEditing() -> void:
	var gpC: Dictionary = GPReviewChain.gpDefaultChain()
	# ADD appends one level with a fresh unique id; the source chain stays untouched
	# (purity). / 增：追加一级带新唯一 id；源链不动（纯函数）。
	gpEq((gpC.get("levels", []) as Array).size(), 3, "the default chain keeps three levels")
	var gp4: Dictionary = GPReviewChain.gpAddLevel(gpC, "会审")
	gpEq((gp4.get("levels", []) as Array).size(), 4, "add appends exactly one level")
	gpEq((gpC.get("levels", []) as Array).size(), 3, "add must NOT mutate the source chain")
	var gpNewId: String = str(((gp4.get("levels", []) as Array)[3] as Dictionary).get("id", ""))
	gpCheck(gpNewId.begins_with("lvl") and gpNewId.length() > 3,
		"the fresh level id must be a lvl<n> machine key")
	gpEq(GPReviewChain.gpFreshLevelId(gpC), "lvl1",
		"the first free id starts at lvl1")
	# A 2-level chain walks end to end. / 两级链也能走通全程。
	var gp2: Dictionary = {"enabled": true, "levels": [
		{"id": "a", "name": "A", "reviewer": "li"},
		{"id": "b", "name": "B", "reviewer": "wang"},
	] as Array}
	var gpSub: Dictionary = GPReviewWorkflow.gpSubmit(gp2, [] as Array, "s1",
		"zhang", "zhang", true)
	gpCheck(bool(gpSub.get("ok", false)), "a 2-level chain must accept the submit")
	gpEq(str(gpSub.get("state", "")), "in:a", "the submit must land on the FIRST level")
	var gpFlows: Array = gpSub.get("flows", []) as Array
	var gpAdv1: Dictionary = GPReviewWorkflow.gpSignAndAdvance(gp2, gpFlows, "s1",
		"li", "zhang", true)
	gpEq(str(gpAdv1.get("state", "")), "in:b", "level A must advance to level B")
	var gpAdv2: Dictionary = GPReviewWorkflow.gpSignAndAdvance(gp2,
		gpAdv1.get("flows", []) as Array, "s1", "wang", "zhang", true)
	gpEq(str(gpAdv2.get("state", "")), "approved",
		"the LAST level must advance straight to approved")
	# A 4-level chain: the next state follows the ARRAY order, not a fixed trio.
	# 四级链：下一状态跟随**数组顺序**，而非固定三件套。
	gpEq(GPReviewWorkflow.gpNextState(gp4, "approve"), "in:" + gpNewId,
		"the 4th chain level must follow the array order")
	# MOVE reorders the walk; ids are stable so in-flight states stay valid.
	# 移序改变流转路径；id 稳定，在途状态不受影响。
	var gpMoved: Dictionary = GPReviewChain.gpMoveLevel(gp4, "check", 1)
	gpEq(str(((gpMoved.get("levels", []) as Array)[1] as Dictionary).get("id", "")), "check",
		"move +1 must swap the level one slot down")
	gpEq(GPReviewWorkflow.gpNextState(gpMoved, "audit"), "in:check",
		"the walk order must follow the NEW array order")
	var gpClamp: Dictionary = GPReviewChain.gpMoveLevel(gpMoved, "check", 99)
	gpEq(str(((gpClamp.get("levels", []) as Array)[3] as Dictionary).get("id", "")), "check",
		"an over-range move must clamp at the tail")
	# RENAME changes only the display name; the id never moves.
	# 改名只动显示名；id 永不变。
	var gpRenamed: Dictionary = GPReviewChain.gpRenameLevel(gp4, "check", "初校")
	gpEq(str(((gpRenamed.get("levels", []) as Array)[0] as Dictionary).get("id", "")), "check",
		"rename must keep the machine id")
	gpEq(str(((gpRenamed.get("levels", []) as Array)[0] as Dictionary).get("name", "")), "初校",
		"rename must change the display name")
	# REMOVE drops the level; PENDING sheets guard the caller's refusal.
	# 删除移除该级；在途图纸为调用方拒绝提供依据。
	var gpFlows2: Array = [{"sheet_id": "s1", "state": "in:audit"}] as Array
	var gpPending: Array[String] = GPReviewWorkflow.gpSheetsPendingAt(gpFlows2, "audit")
	gpEq(gpPending.size(), 1, "the pending lookup must find the in-flight sheet")
	gpEq(gpPending[0], "s1", "the pending sheet id must match")
	gpEq(GPReviewWorkflow.gpSheetsPendingAt(gpFlows2, "check").size(), 0,
		"a level nobody waits at must report zero pending sheets")
	var gpRemoved: Dictionary = GPReviewChain.gpRemoveLevel(gp4, gpNewId)
	gpEq((gpRemoved.get("levels", []) as Array).size(), 3,
		"remove must drop exactly one level")
	gpEq(gpReviewChainLevelIndex(gpRemoved, gpNewId), -1,
		"the removed id must vanish from the chain")
	# The gate accepts an arbitrary-shaped chain (2 levels, enabled).
	# 出图闸接受任意形态的链（两级、启用）。
	var gpGateMiss: Array[Dictionary] = GPReviewChain.gpGate(gp2, [] as Array,
		[] as Array, "s1", "zhang", true, true, [] as Array)
	gpEq(gpGateMiss.size(), 2, "a 2-level chain must ask for exactly its own two levels")


# Index helper for the removal assertion (keeps the test self-contained).
# 删除断言用的下标助手（保持测试自包含）。
func gpReviewChainLevelIndex(gpChain: Dictionary, gpLevelId: String) -> int:
	var gpI: int = 0
	for gpRaw in gpChain.get("levels", []) as Array:
		if str((gpRaw as Dictionary).get("id", "")) == gpLevelId:
			return gpI
		gpI += 1
	return -1
