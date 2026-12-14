extends "res://tests/gp_test.gd"
# Headless regression tests for sheet ownership (W15 B2, ADR-49 D2):
# the owner field's persistence round-trip (ADR-7 byte stability), the target-gate
# semantics (own / foreign / public / legacy), manager-excluded editing, transfer as a
# manager-only capability, the distinct foreign refusal code, and the forceDeny seam.
# 图纸归属的 headless 回归测试（W15 B2，ADR-49 D2）：owner 字段的持久化往返（ADR-7 字节
# 稳定）、目标闸语义（己有 / 他人 / 公共 / 遗留）、管理者被排除在编辑之外、转移为管理者
# 专属能力、独立的「他人图纸」拒绝码，以及 forceDeny 测试缝。
#
# STATIC HYGIENE / 静态卫生：every test resets the static session FIRST (same lesson as
# the matrix suite — statics leak across suites). / 每个用例**先**重置静态会话
#（与矩阵套件同一教训 —— 静态状态会跨套件泄漏）。


# Reset every static the gates consult. / 重置闸门 consult 的全部静态。
func _gpResetStatics() -> void:
	GPPermissions.gpForceDeny = false
	GPPermissions.gpSetProjectMatrix({})
	GPPermissions.gpClearSession()


# The owner field rides gpToDict / gpFromDict and is ABSENT from the dict when empty
# (ADR-7 byte stability for pre-v2 archives).
# owner 字段经 gpToDict / gpFromDict 往返，且为空时**不**出现在字典里（ADR-7 对 v2 之前
# 存档的字节稳定）。
func gpTestOwnerRoundTrip() -> void:
	_gpResetStatics()
	var gpS: GPSheet = GPSheet.gpNew("sheet-1", "萃取区", 0, "zhang")
	gpEq(gpS.gpOwner, "zhang", "gpNew must stamp the given owner")
	var gpD: Dictionary = gpS.gpToDict()
	gpEq(str(gpD.get("owner", "")), "zhang", "a set owner must persist")
	var gpBack: GPSheet = GPSheet.gpFromDict(gpD)
	gpEq(gpBack.gpOwner, "zhang", "the owner must ride gpFromDict")
	# An UNOWNED sheet writes no key at all. / 无主图纸完全不写键。
	var gpBare: GPSheet = GPSheet.gpNew("sheet-2", "磨矿", 1)
	gpEq(gpBare.gpOwner, "", "a sheet without an owner argument stays unowned")
	gpCheck(not (gpBare.gpToDict() as Dictionary).has("owner"),
		"an empty owner must be OMITTED from the dict (byte stability)")
	var gpBack2: GPSheet = GPSheet.gpFromDict(gpBare.gpToDict())
	gpEq(gpBack2.gpOwner, "", "a missing key must restore as an empty owner")
	# A legacy dict without the key loads clean. / 缺键的遗留字典干净载入。
	var gpLegacy: GPSheet = GPSheet.gpFromDict({"id": "sheet-3", "name": "老图"})
	gpEq(gpLegacy.gpOwner, "", "a legacy dict without owner must load as public")
	_gpResetStatics()


# The target gate: a designer edits their OWN sheets; a foreign-owned sheet denies.
# 目标闸：设计者编辑**己有**图纸；他人图纸拒。
func gpTestTargetGate() -> void:
	_gpResetStatics()
	GPPermissions.gpSetSession("zhang", ["designer"] as Array[String])
	var gpMine: GPSheet = GPSheet.gpNew("s1", "己图", 0, "zhang")
	var gpForeign: GPSheet = GPSheet.gpNew("s2", "他图", 1, "li")
	var gpPublic: GPSheet = GPSheet.gpNew("s3", "公共", 2)
	gpCheck(GPOwnershipGuard.gpCanEditSheet(gpMine),
		"the designer must edit their own sheet")
	gpCheck(not GPOwnershipGuard.gpCanEditSheet(gpForeign),
		"the designer must NOT edit a foreign-owned sheet")
	gpCheck(GPOwnershipGuard.gpCanEditSheet(gpPublic),
		"an unowned (public) sheet must stay editable by any designer (T-6)")
	gpCheck(not GPOwnershipGuard.gpCanEditSheet(null),
		"a null sheet must deny defensively")
	_gpResetStatics()


# Manager and reviewer can NEVER edit a sheet (matrix v2); the manager TRANSFERS instead.
# 管理者与校审者**永远**不能编辑图纸（矩阵 v2）；管理者转而使用转移。
func gpTestManagerAndReviewerExcluded() -> void:
	_gpResetStatics()
	var gpS: GPSheet = GPSheet.gpNew("s1", "图", 0, "zhang")
	GPPermissions.gpSetSession("wang", ["manager"] as Array[String])
	gpCheck(not GPOwnershipGuard.gpCanEditSheet(gpS),
		"the manager must not edit sheets (matrix v2)")
	gpCheck(GPOwnershipGuard.gpCanTransfer(),
		"the manager must be able to transfer ownership")
	GPPermissions.gpSetSession("chen", ["reviewer"] as Array[String])
	gpCheck(not GPOwnershipGuard.gpCanEditSheet(gpS),
		"the reviewer must not edit sheets")
	gpCheck(not GPOwnershipGuard.gpCanTransfer(),
		"the reviewer must not transfer ownership")
	_gpResetStatics()


# The no-session / local bypass keeps the legacy open semantics — every sheet editable.
# 无会话 / local 旁路保持遗留开放语义 —— 一切图纸可编辑。
func gpTestLocalBypassKeepsOpenSemantics() -> void:
	_gpResetStatics()
	var gpForeign: GPSheet = GPSheet.gpNew("s1", "他图", 0, "li")
	gpCheck(GPOwnershipGuard.gpCanEditSheet(gpForeign),
		"no session must keep the open (no-gate) semantics")
	GPPermissions.gpSetSession("local", [] as Array[String])
	gpCheck(GPOwnershipGuard.gpCanEditSheet(gpForeign),
		"the local identity must keep the open semantics too")
	_gpResetStatics()


# W17 D3 heal (2026-12-10): sheets created BEFORE sign-in were stamped owner="local"
# (the literal session identity), silently locking every future member out — the reported
# "imported symbol cannot be placed in existing sheets". The guard now reads "local" as
# UNOWNED and the stamp helper never mints it. Reverse-verified: heal ON -> green.
# W17 D3 治愈（2026-12-10）：登录**之前**创建的图纸被把字面会话身份 "local" 戳成了归属，
# 把此后所有成员静默锁在门外 —— 即「导入图元放不进已有图纸」的报告。守卫现按**无主**
# 解读 "local"，戳记助手永不铸造它。反向验证：治愈开启后回绿。
func gpTestLocalStampedSheetHeals() -> void:
	_gpResetStatics()
	GPPermissions.gpSetSession("admin", ["designer"] as Array[String])
	var gpStamped: GPSheet = GPSheet.gpNew("s1", "登录前建图", 0, "local")
	# The heal: the guard reads owner "local" as UNOWNED, so a signed-in member can edit —
	# this exact editability is what the user's "cannot place in existing sheets" lacked.
	# 治愈：守卫把 owner "local" 按**无主**解读，登录成员可编辑 —— 这正是用户
	# 「已有图纸放不进」所缺的能力。
	gpCheck(GPOwnershipGuard.gpCanEditSheet(gpStamped),
		"a local-stamped sheet must be editable (reads as unowned — the W17 heal)")
	# The foreign tail must stay reserved for REAL member mismatches, never "local".
	# 「他人图纸」尾段只留给**真实**成员不匹配，绝不留给 "local"。
	GPPermissions.gpSetSession("wang", ["manager"] as Array[String])
	gpEq(GPOwnershipGuard.gpRefusalCode(gpStamped), "perm.denied_sheet_edit",
		"a local-stamped sheet miss must carry the generic tail, not the foreign one")
	_gpResetStatics()


# The stamp helper: a real member stamps their name; "" or "local" sessions stamp ""
# (unowned — the legacy open semantics). Never the literal "local".
# 戳记助手：真实成员戳其名；"" / "local" 会话戳 ""（无主 —— 遗留开放语义）。绝不落字面 "local"。
func gpTestOwnerStampNeverLocal() -> void:
	_gpResetStatics()
	GPPermissions.gpSetSession("local", [] as Array[String])
	gpEq(GPOwnershipGuard.gpOwnerStamp(), "",
		"a local session must stamp EMPTY (unowned), never \"local\"")
	GPPermissions.gpClearSession()
	gpEq(GPOwnershipGuard.gpOwnerStamp(), "",
		"a no-session state must stamp EMPTY as well")
	GPPermissions.gpSetSession("zhang", ["designer"] as Array[String])
	gpEq(GPOwnershipGuard.gpOwnerStamp(), "zhang",
		"a signed-in member stamps their own name")
	_gpResetStatics()


# The refusal code distinguishes "someone else's sheet" from a generic role denial.
# 拒绝码区分「别人的图纸」与笼统的角色拒绝。
func gpTestRefusalCodes() -> void:
	_gpResetStatics()
	GPPermissions.gpSetSession("zhang", ["designer"] as Array[String])
	gpEq(GPOwnershipGuard.gpRefusalCode(GPSheet.gpNew("s1", "他图", 0, "li")),
		"perm.denied_sheet_edit_foreign",
		"a foreign sheet must carry the distinct foreign tail")
	gpEq(GPOwnershipGuard.gpRefusalCode(GPSheet.gpNew("s2", "公共", 1)),
		"perm.denied_sheet_edit",
		"a public sheet miss must carry the generic tail")
	GPPermissions.gpSetSession("wang", ["manager"] as Array[String])
	gpEq(GPOwnershipGuard.gpRefusalCode(GPSheet.gpNew("s3", "图", 2, "li")),
		"perm.denied_sheet_edit",
		"a manager miss must carry the generic tail (role, not ownership)")
	_gpResetStatics()


# REVERSE VERIFICATION: forceDeny must deny even the OWNER editing their own sheet,
# then restore to green. / **反向验证**：forceDeny 下连归属人编辑己图也拒，还原后回绿。
func gpTestForceDenySeam() -> void:
	_gpResetStatics()
	GPPermissions.gpSetSession("zhang", ["designer"] as Array[String])
	var gpMine: GPSheet = GPSheet.gpNew("s1", "己图", 0, "zhang")
	gpCheck(GPOwnershipGuard.gpCanEditSheet(gpMine),
		"before the injection the owner must be able to edit")
	GPPermissions.gpForceDeny = true
	gpCheck(not GPOwnershipGuard.gpCanEditSheet(gpMine),
		"force deny must deny even the owner on their own sheet")
	GPPermissions.gpForceDeny = false
	gpCheck(GPOwnershipGuard.gpCanEditSheet(gpMine),
		"after restore the owner must be green again")
	_gpResetStatics()


# Stacked admin (T-1 seed) may DRAW a fresh archive: creator == session, so owned.
# 叠加 admin（T-1 种子）可画新档：创建者即会话用户，归属成立。
func gpTestStackedAdminDrawsFreshArchive() -> void:
	_gpResetStatics()
	GPPermissions.gpSetSession("admin", ["manager", "designer"] as Array[String])
	var gpS: GPSheet = GPSheet.gpNew("s1", "首页", 0, GPPermissions.gpSessionUser)
	gpCheck(GPOwnershipGuard.gpCanEditSheet(gpS),
		"the stacked admin must be able to draw a fresh archive")
	_gpResetStatics()


# ---- W15 B2 tail: the stack-level ownership gate (the ONE funnel for every mutation) ----
# ---- W15 B2 收尾：栈级归属闸（所有图变更的唯一汇接点） ----

# A no-op command that always "succeeds" — it only exists to observe whether the stack's
# gate lets it through. / 一个恒「成功」的空命令 —— 它只为观察栈的闸门是否放行而存在。
class _gpProbeCommand extends GPCommand:
	func _init() -> void:
		gpLabel = "probe"
	func gpExecute(_gpCtx: GPCommandContext) -> bool:
		return true


# A foreign-sheet-bound context must be refused at gpDo, the probe must NEVER run, and the
# refusal code must land in gpLastGateRefusal. / 绑定他人图纸的上下文必须在 gpDo 被拒，
# 探针命令绝不执行，拒绝码落入 gpLastGateRefusal。
func gpTestStackGateBlocksForeignSheet() -> void:
	_gpResetStatics()
	GPPermissions.gpSetSession("zhang", ["designer"] as Array[String])
	var gpCtx: GPCommandContext = GPCommandContext.new(GPPIDGraph.new(), GPIdGen.new(), null,
		GPSheet.gpNew("s1", "李工的图", 0, "li"))
	var gpStack: GPCommandStack = GPCommandStack.new()
	var gpProbe: _gpProbeCommand = _gpProbeCommand.new()
	gpCheck(not gpStack.gpDo(gpProbe, gpCtx),
		"the stack must refuse a mutation on a foreign sheet")
	gpEq(gpStack.gpLastGateRefusal, "perm.denied_sheet_edit_foreign",
		"the foreign refusal code must surface via gpLastGateRefusal")
	gpEq(gpStack.gpUndoDepth(), 0, "a gate-refused command must never enter history")
	# Undo must stay empty too — the gate is BEFORE execute, nothing to invert.
	# 撤销栈也必须为空 —— 闸在执行**之前**，没有可求逆的东西。
	gpCheck(not gpStack.gpCanUndo(), "no undo step may exist after a gate refusal")
	_gpResetStatics()


# Own / public / unbound contexts all pass, and a successful do RESETS the refusal field.
# 己有 / 公共 / 未绑图纸的上下文全部放行，且成功的 gpDo 会**重置**拒绝字段。
func gpTestStackGateAllowsOwnPublicUnbound() -> void:
	_gpResetStatics()
	GPPermissions.gpSetSession("zhang", ["designer"] as Array[String])
	var gpStack: GPCommandStack = GPCommandStack.new()
	var gpProbe: _gpProbeCommand = _gpProbeCommand.new()
	var gpOwn: GPCommandContext = GPCommandContext.new(GPPIDGraph.new(), GPIdGen.new(), null,
		GPSheet.gpNew("s1", "己图", 0, "zhang"))
	gpCheck(gpStack.gpDo(gpProbe, gpOwn), "the owner must pass the stack gate")
	gpEq(gpStack.gpLastGateRefusal, "", "a passing do must reset the gate refusal field")
	var gpPublic: GPCommandContext = GPCommandContext.new(GPPIDGraph.new(), GPIdGen.new(), null,
		GPSheet.gpNew("s2", "公共", 1))
	gpCheck(gpStack.gpDo(gpProbe, gpPublic), "a public sheet must pass the stack gate")
	# No sheet bound at all = the legacy open semantics (tests, symbol editor, peer halves).
	# 完全未绑图纸＝遗留开放语义（测试、符号编辑器、对端图半边）。
	var gpFree: GPCommandContext = GPCommandContext.new(GPPIDGraph.new(), GPIdGen.new())
	gpCheck(gpStack.gpDo(gpProbe, gpFree),
		"an unbound context must keep the legacy open semantics")
	_gpResetStatics()


# A manager is role-refused at the gate even on a sheet nominally owned by themless — the
# role gate composes FIRST. / 管理者在闸上因**角色**被拒（即使图纸名义上归属自己）——
# 角色闸先复合。
func gpTestStackGateManagerStillRefused() -> void:
	_gpResetStatics()
	GPPermissions.gpSetSession("wang", ["manager"] as Array[String])
	var gpCtx: GPCommandContext = GPCommandContext.new(GPPIDGraph.new(), GPIdGen.new(), null,
		GPSheet.gpNew("s1", "管理者名义图纸", 0, "wang"))
	var gpStack: GPCommandStack = GPCommandStack.new()
	gpCheck(not gpStack.gpDo(_gpProbeCommand.new(), gpCtx),
		"a manager must be refused by the ROLE gate even when owning the sheet")
	gpEq(gpStack.gpLastGateRefusal, "perm.denied_sheet_edit",
		"a role-gate refusal carries the generic code, not the foreign tail")
	_gpResetStatics()
