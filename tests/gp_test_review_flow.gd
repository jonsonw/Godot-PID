extends "res://tests/gp_test.gd"
# Headless regression tests for the review COMMENT closed loop (W15 B3, ADR-49 D3):
# the state-machine transition table, the append-only text rule, the reply/close/reopen
# edges, refusal as an honest empty dict, normalization of hand-edited archives, and the
# gate's open-count input.
# 校审**意见**闭环的 headless 回归测试（W15 B3，ADR-49 D3）：状态机转移表、文字只增不改
# 规则、回复 / 关闭 / 重开三条边、拒绝的诚实空字典表达、手改存档的归一化，以及出图闸的
# 未清计数输入。


# The full happy path: open -> replied -> closed, with the reply appended verbatim.
# 完整顺路：open → replied → closed，回复逐字追加。
func gpTestHappyPath() -> void:
	var gpC: Dictionary = GPReviewComment.gpNew("c1", "sheet-1", "li", "阀门前缺切断阀",
		"2026-11-24T09:00:00", "check")
	gpEq(str(gpC.get("state", "")), "open", "a fresh comment must start OPEN")
	var gpR: Dictionary = GPReviewComment.gpReply(gpC, "zhang", "已加切断阀 XV-101",
		"2026-11-24T10:00:00")
	gpEq(str(gpR.get("state", "")), "replied", "a reply must move the state to replied")
	gpEq(((gpR.get("replies", []) as Array)[0] as Dictionary).get("text", ""),
		"已加切断阀 XV-101", "the reply text must ride verbatim")
	var gpX: Dictionary = GPReviewComment.gpClose(gpR, "2026-11-24T11:00:00")
	gpEq(str(gpX.get("state", "")), "closed", "a close must move the state to closed")
	gpEq(str(gpX.get("closed_at", "")), "2026-11-24T11:00:00",
		"the close must stamp closed_at for the audit trail")


# closed is TERMINAL and reopen only applies from replied. / closed 是终态；重开仅适用于
# replied 态。
func gpTestTransitionTable() -> void:
	gpCheck(GPReviewComment.gpCan(GPReviewComment.GP_STATE_OPEN,
		GPReviewComment.GP_ACT_REPLY), "open must allow reply")
	gpCheck(GPReviewComment.gpCan(GPReviewComment.GP_STATE_REPLIED,
		GPReviewComment.GP_ACT_CLOSE), "replied must allow close")
	gpCheck(GPReviewComment.gpCan(GPReviewComment.GP_STATE_REPLIED,
		GPReviewComment.GP_ACT_REOPEN), "replied must allow reopen (驳回重开)")
	gpCheck(not GPReviewComment.gpCan(GPReviewComment.GP_STATE_CLOSED,
		GPReviewComment.GP_ACT_REOPEN),
		"closed must be TERMINAL — no reopen (audit honesty)")
	gpCheck(not GPReviewComment.gpCan(GPReviewComment.GP_STATE_OPEN,
		GPReviewComment.GP_ACT_CLOSE),
		"open must NOT allow close — a designer cannot skip the reply round")
	gpCheck(not GPReviewComment.gpCan(GPReviewComment.GP_STATE_CLOSED,
		GPReviewComment.GP_ACT_REPLY), "closed must not allow reply")


# Illegal transitions and empty replies refuse as an EMPTY dict — never a mutated copy.
# 非法转移与空回复以**空字典**拒绝 —— 绝不返回被改动的副本。
func gpTestRefusalsAreEmptyDicts() -> void:
	var gpC: Dictionary = GPReviewComment.gpNew("c1", "s", "li", "缺细节", "t0")
	gpEq((GPReviewComment.gpClose(gpC, "t1") as Dictionary).size(), 0,
		"closing an OPEN comment must refuse (empty dict)")
	var gpBlank: Dictionary = GPReviewComment.gpReply(gpC, "zhang", "   ", "t1")
	gpEq(gpBlank.size(), 0, "a blank reply must refuse (empty dict)")
	var gpClosed: Dictionary = GPReviewComment.gpClose(
		GPReviewComment.gpReply(gpC, "zhang", "改完了", "t1"), "t2")
	gpEq((GPReviewComment.gpReply(gpClosed, "zhang", "再改", "t3") as Dictionary).size(), 0,
		"a CLOSED comment must refuse further replies")
	# The input dict must stay untouched by any call (value semantics).
	# 任何调用都不得改动输入字典（值语义）。
	gpEq(str(gpC.get("state", "")), "open", "refused calls must not mutate the input")


# Reopen from replied returns to open and stamps reopened_at. / 从 replied 重开回 open，
# 并盖 reopened_at。
func gpTestReopenLoop() -> void:
	var gpC: Dictionary = GPReviewComment.gpNew("c1", "s", "li", "口径写错", "t0")
	var gpR: Dictionary = GPReviewComment.gpReply(gpC, "zhang", "已改 DN50", "t1")
	var gpO: Dictionary = GPReviewComment.gpReopen(gpR, "t2")
	gpEq(str(gpO.get("state", "")), "open", "reopen must return the comment to open")
	gpEq(str(gpO.get("reopened_at", "")), "t2", "reopen must stamp reopened_at")
	# Reopen-to-same-state is an honest no-op refusal. / 重开回同一状态是诚实的无操作拒绝。
	gpEq((GPReviewComment.gpReopen(gpC, "t3") as Dictionary).size(), 0,
		"reopening an OPEN comment must refuse (no-op)")


# Hand-edited / malformed archives normalize defensively. / 手改 / 残缺存档防御性归一化。
func gpTestNormalizeList() -> void:
	var gpRaw: Array = [
		{"id": "c1", "text": "ok", "state": "weird", "replies": [
			{"author": "z", "text": "r1", "at": "t1"}, {"author": "", "text": ""},
		] as Array},
		{"id": "", "text": "no id"},
		{"id": "c2", "text": ""},
		"not-a-dict",
	] as Array
	var gpOut: Array = GPReviewComment.gpNormalizeList(gpRaw)
	gpEq(gpOut.size(), 1, "only the valid comment may survive normalization")
	var gpC: Dictionary = gpOut[0] as Dictionary
	gpEq(str(gpC.get("state", "")), "open",
		"an unknown state must coerce back to open (defensive)")
	gpEq((gpC.get("replies", []) as Array).size(), 1,
		"an empty reply entry must be dropped, a valid one kept")


# The gate's open-count input: closed comments never count. / 出图闸的未清计数输入：
# 已关闭的意见永不计数。
func gpTestOpenCount() -> void:
	var gpA: Dictionary = GPReviewComment.gpNew("a", "sheet-1", "li", "1", "t0")
	var gpB: Dictionary = GPReviewComment.gpNew("b", "sheet-1", "li", "2", "t0")
	var gpC: Dictionary = GPReviewComment.gpNew("c", "sheet-2", "li", "3", "t0")
	var gpClosed: Dictionary = GPReviewComment.gpClose(
		GPReviewComment.gpReply(gpA, "z", "ok", "t1"), "t2")
	var gpAll: Array = [gpClosed, gpB, gpC] as Array
	gpEq(GPReviewComment.gpOpenCount(gpAll, "sheet-1"), 1,
		"only the still-open comment on sheet-1 may count")
	gpEq(GPReviewComment.gpOpenCount(gpAll, "sheet-2"), 1, "sheet-2 counts its own")
	gpEq(GPReviewComment.gpOpenCount(gpAll, "sheet-9"), 0, "an unknown sheet counts zero")


# The v2 closed loop (2026-11-26 ruling; W16m 2026-12-04 update): designer accept /
# reject (reason REQUIRED — a PROPOSAL the reviewer confirms by closing) / done; the
# reviewer closes from done AND from rejected; done can be rejected back to open.
# v2 闭环（2026-11-26 拍板；W16m 2026-12-04 修订）：设计者接受 / 拒绝（**必须原因** ——
# 是**提议**，由校审者关闭确认）/ 通知完成；校审者从 done **与 rejected** 关闭；done 可被
# 驳回回 open。
func gpTestDecisionLoop() -> void:
	var gpC: Dictionary = GPReviewComment.gpNew("c1", "sheet-1", "li", "add nozzle", "t0")
	# accept: open -> accepted, the ledger rides / 接受：open → accepted，台账随行
	var gpAcc: Dictionary = GPReviewComment.gpAccept(gpC, "zhang", "t1")
	gpEq(str(gpAcc.get("state", "")), "accepted", "an accept must move open to accepted")
	var gpReplies: Array = gpAcc.get("replies", []) as Array
	gpEq(gpReplies.size(), 1, "the accept must append one ledger entry")
	gpEq(str((gpReplies[0] as Dictionary).get("kind", "")), "accept",
		"the ledger entry must be kind-tagged")
	gpEq(str((gpReplies[0] as Dictionary).get("author", "")), "zhang",
		"the ledger must carry WHO accepted")
	# accepted is mid-loop: close from accepted is illegal / accepted 中途态：不能直接关闭
	gpEq((GPReviewComment.gpClose(gpAcc, "t2") as Dictionary).size(), 0,
		"a close from accepted must refuse (the fix is not done yet)")
	# done: accepted -> done / 完成：accepted → done
	var gpDone: Dictionary = GPReviewComment.gpDone(gpAcc, "zhang", "t2")
	gpEq(str(gpDone.get("state", "")), "done", "a done must move accepted to done")
	# reviewer closes from done / 校审者从 done 关闭
	var gpClosed: Dictionary = GPReviewComment.gpClose(gpDone, "t3")
	gpEq(str(gpClosed.get("state", "")), "closed",
		"the reviewer's accept-the-fix close must move done to closed")
	# done rejected back to open / done 可被驳回回 open
	var gpReopened: Dictionary = GPReviewComment.gpReopen(gpDone, "t3")
	gpEq(str(gpReopened.get("state", "")), "open",
		"a reviewer rejection of the fix must reopen the comment")
	# reject: reason REQUIRED; W16m (2026-12-04): the rejection is a PROPOSAL — the
	# reviewer confirms it by closing. / 拒绝：原因必须；W16m（2026-12-04）：拒绝是
	# **提议** —— 校审者以关闭确认。
	gpEq((GPReviewComment.gpReject(gpC, "zhang", "   ", "t1") as Dictionary).size(), 0,
		"a blank rejection reason must refuse")
	var gpRej: Dictionary = GPReviewComment.gpReject(gpC, "zhang", "管口已有编号", "t1")
	gpEq(str(gpRej.get("state", "")), "rejected", "a reasoned reject must move to rejected")
	gpEq(str((((gpRej.get("replies", []) as Array)[0]) as Dictionary).get("text", "")),
		"管口已有编号", "the rejection reason must ride the ledger")
	gpEq((GPReviewComment.gpAccept(gpRej, "zhang", "t2") as Dictionary).size(), 0,
		"a rejected comment must refuse accept (only the CLOSE confirms)")
	# W16m: the reviewer's close = accepting the rejection / W16m：校审者的关闭 = 接受该拒绝
	var gpRejClosed: Dictionary = GPReviewComment.gpClose(gpRej, "t2")
	gpEq(str(gpRejClosed.get("state", "")), "closed",
		"the reviewer's close must confirm the rejection (rejected -> closed)")
	gpEq((GPReviewComment.gpReopen(gpRejClosed, "t3") as Dictionary).size(), 0,
		"a closed rejection must stay terminal")
	# legacy compatibility: replied still accepts / closes / 旧档兼容：replied 仍可接受 / 关闭
	var gpReply: Dictionary = GPReviewComment.gpReply(gpC, "zhang", "fixed", "t1")
	gpEq(str(gpReply.get("state", "")), "replied", "the legacy reply path must keep working")
	gpEq(str(GPReviewComment.gpAccept(gpReply, "zhang", "t2").get("state", "")), "accepted",
		"a legacy replied comment must accept into the v2 loop")
	# normalization: legacy replies default to kind "reply" / 归一化：旧回复缺省 kind
	var gpNorm: Dictionary = GPReviewComment.gpNormalize(gpReply)
	gpEq(str(((gpNorm.get("replies", []) as Array)[0] as Dictionary).get("kind", "")),
		"reply", "a legacy reply must normalize to kind reply")
