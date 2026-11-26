extends "res://tests/gp_test.gd"
# Headless regression tests for the AUDIT trail (W15 B6): the five-key entry model, the
# ring cap (oldest dropped), the JSONL shard append + parse-back (torn lines skipped),
# the size rotation, the fail-soft kill switch, and the command-stack funnel integration.
# 审计轨迹的 headless 回归测试（W15 B6）：五键条目模型、环上限（弃最旧）、JSONL 分片
# 追加与读回（跳残行）、按大小轮转、软失败开关，以及命令栈汇接点集成。
#
# STATIC HYGIENE / 静态卫生: the ring, the kill switch and the size override reset FIRST;
# the audit files live in a dedicated user:// subdir.
# 环、开关与大小覆盖**先**重置；审计文件住专用 user:// 子目录。

const GP_DIR: String = "user://cache/gp_test_audit"


func _gpReset() -> void:
	GPAuditLog.gpResetRing()
	GPAuditWriter.gpEnabled = true
	GPAuditWriter.gpMaxBytesOverride = 0


# The entry model: exactly five keys, normalization drops everything else.
# 条目模型：恰五键，归一化丢弃其余。
func gpTestEntryModel() -> void:
	_gpReset()
	var gpE: Dictionary = GPAuditLog.gpNew("zhang", "review.raise", "sheet-1", "缺切断阀",
		"2026-11-24T09:00:00")
	gpEq((gpE as Dictionary).keys().size(), 5, "an entry carries exactly five keys")
	var gpN: Dictionary = GPAuditLog.gpNormalize({"user": "z", "action": "a", "junk": 1,
		"at": "t"})
	gpEq((gpN as Dictionary).keys().size(), 5, "normalization must keep exactly the five keys")
	gpCheck(not (gpN as Dictionary).has("junk"), "unknown keys must be dropped")
	gpEq(GPAuditLog.gpNormalize("not-a-dict").size(), 0,
		"a non-dict must normalize to empty")
	gpEq(GPAuditLog.gpNormalize(null).size(), 0, "null must normalize to empty")
	_gpReset()


# The ring keeps the newest GP_RING_CAP entries and drops the oldest.
# 环保留最新的 GP_RING_CAP 条并弃最旧。
func gpTestRingCap() -> void:
	_gpReset()
	for gpI in range(GPAuditLog.GP_RING_CAP + 25):
		GPAuditLog.gpRecordToRing(GPAuditLog.gpNew("u", "act-%d" % gpI, "", "", "t"))
	gpEq(GPAuditLog.gpRecentEntries().size(), GPAuditLog.GP_RING_CAP,
		"the ring must cap at GP_RING_CAP")
	var gpFirst: Dictionary = GPAuditLog.gpRecentEntries()[0] as Dictionary
	gpEq(str(gpFirst.get("action", "")), "act-25",
		"the oldest kept entry must be act-25 (the first 25 dropped)")
	var gpLast: Dictionary = (GPAuditLog.gpRecentEntries()[GPAuditLog.GP_RING_CAP - 1]
		as Dictionary)
	gpEq(str(gpLast.get("action", "")), "act-%d" % (GPAuditLog.GP_RING_CAP + 24),
		"the newest entry must be the last one")
	_gpReset()


# JSONL: append, read back, torn lines skipped. / JSONL：追加、读回、残行跳过。
func gpTestJsonlShard() -> void:
	_gpReset()
	DirAccess.make_dir_recursive_absolute(GP_DIR)
	var gpPath: String = GP_DIR.path_join("shard-test.jsonl")
	DirAccess.remove_absolute(gpPath)
	GPAuditWriter.gpAppendLine(GPAuditLog.gpNew("zhang", "login", "", "", "t1"), gpPath)
	GPAuditWriter.gpAppendLine(GPAuditLog.gpNew("li", "review.raise", "s1", "x", "t2"), gpPath)
	# A torn line (a crash mid-write) — must be SKIPPED, not fatal.
	# 一条残行（写中途崩溃）—— 必须**跳过**而非致命。
	var gpF: FileAccess = FileAccess.open(gpPath, FileAccess.READ_WRITE)
	gpF.seek_end()
	gpF.store_string("{\"user\": \"torn\"\n")
	gpF.close()
	GPAuditWriter.gpAppendLine(GPAuditLog.gpNew("wang", "review.signoff", "s1", "check", "t3"), gpPath)
	var gpBack: Array = GPAuditWriter.gpReadShard(gpPath)
	gpEq(gpBack.size(), 3, "exactly the three valid entries must survive (torn line skipped)")
	gpEq(str((gpBack[0] as Dictionary).get("user", "")), "zhang", "order must be preserved")
	gpEq(str((gpBack[2] as Dictionary).get("action", "")), "review.signoff",
		"the entry after the torn line must be intact")
	DirAccess.remove_absolute(gpPath)
	_gpReset()


# Size rotation: exceeding the cap renames the shard aside and starts fresh.
# 按大小轮转：超上限把分片改名挪走并另起炉灶。
func gpTestRotation() -> void:
	_gpReset()
	DirAccess.make_dir_recursive_absolute(GP_DIR)
	var gpPath: String = GP_DIR.path_join("rotate-test.jsonl")
	DirAccess.remove_absolute(gpPath)
	# Clean stale rotated shards from previous runs (the prefix must match the ACTUAL
	# rotated name: basename + "." + timestamp + ".jsonl" — basename strips ".jsonl").
	# 清理前几轮遗留的轮转分片（前缀必须匹配**真实**轮转名：basename + "." + 时间戳 +
	# ".jsonl" —— basename 会剥掉 ".jsonl"）。
	for gpName in DirAccess.get_files_at(GP_DIR):
		if str(gpName).begins_with("rotate-test."):
			DirAccess.remove_absolute(GP_DIR.path_join(str(gpName)))
	GPAuditWriter.gpMaxBytesOverride = 64
	GPAuditWriter.gpAppendLine(GPAuditLog.gpNew("zhang", "login", "", "", "t1"), gpPath)
	GPAuditWriter.gpAppendLine(GPAuditLog.gpNew("li", "cmd.place", "s1", "", "t2"), gpPath)
	gpCheck(not FileAccess.file_exists(gpPath) == false,
		"the fresh shard must exist after rotation")
	# The rotated-aside shard must still parse (rotation never loses data).
	# 被轮转走的分片必须仍可解析（轮转绝不丢数据）。
	var gpRotated: Array = DirAccess.get_files_at(GP_DIR)
	var gpFoundOld: bool = false
	for gpName in gpRotated:
		if str(gpName).begins_with("rotate-test."):
			gpFoundOld = true
			var gpOld: Array = GPAuditWriter.gpReadShard(GP_DIR.path_join(str(gpName)))
			gpCheck(gpOld.size() >= 1, "the rotated shard must keep its entries")
	DirAccess.remove_absolute(gpPath)
	gpCheck(gpFoundOld, "a rotated-aside shard must exist")
	_gpReset()


# Fail-soft: the kill switch stops IO but the RING still records.
# 软失败：开关停掉 IO 但**环**照常记录。
func gpTestFailSoft() -> void:
	_gpReset()
	GPAuditLog.gpResetRing()
	GPAuditWriter.gpEnabled = false
	gpCheck(GPAuditWriter.gpRecord("zhang", "cmd.place", "s1", ""),
		"a disabled write must still report success (fail-soft)")
	gpEq(GPAuditLog.gpRecentEntries().size(), 1,
		"the ring must record even when IO is disabled")
	GPAuditWriter.gpEnabled = true
	gpCheck(GPAuditWriter.gpRecord("zhang", "cmd.place", "s1", ""),
		"an enabled record must succeed")
	gpEq(GPAuditLog.gpRecentEntries().size(), 2, "the ring must grow")
	_gpReset()


# The funnel integration: one successful gpDo = exactly one audit entry (user + cmd
# label + sheet id); a GATE-REFUSED do = NO entry. / 汇接点集成：一次成功的 gpDo = 恰
# 一条审计（用户 + 命令标签 + 图纸 id）；被闸拒绝的 gpDo = **零**条。
func gpTestCommandStackFunnel() -> void:
	_gpReset()
	GPAuditLog.gpResetRing()
	GPPermissions.gpSetSession("zhang", ["designer"] as Array[String])
	var gpMine: GPSheet = GPSheet.gpNew("s-audit", "审计图", 0, "zhang")
	var gpCtx: GPCommandContext = GPCommandContext.new(GPPIDGraph.new(), GPIdGen.new(), null,
		gpMine)
	var gpStack: GPCommandStack = GPCommandStack.new()
	var gpProbe: _gpProbeCommand = _gpProbeCommand.new()
	gpCheck(gpStack.gpDo(gpProbe, gpCtx), "the owner's do must pass")
	gpEq(GPAuditLog.gpRecentEntries().size(), 1,
		"a successful do must leave exactly ONE audit entry")
	var gpEntry: Dictionary = GPAuditLog.gpRecentEntries()[0] as Dictionary
	gpEq(str(gpEntry.get("user", "")), "zhang", "the entry must carry the session user")
	gpEq(str(gpEntry.get("action", "")), "cmd.probe", "the entry must carry the cmd label")
	gpEq(str(gpEntry.get("target", "")), "s-audit", "the entry must carry the sheet id")
	# Foreign sheet: the gate refuses BEFORE execute — zero entries (a refusal is not a
	# mutation). / 他人图纸：闸在执行**之前**拒绝 —— 零条（拒绝不是变更）。
	GPPermissions.gpSetSession("li", ["designer"] as Array[String])
	gpCheck(not gpStack.gpDo(gpProbe, gpCtx), "the foreign do must be refused")
	gpEq(GPAuditLog.gpRecentEntries().size(), 1,
		"a gate-refused do must leave NO audit entry")
	GPPermissions.gpClearSession()
	_gpReset()
	GPPermissions.gpClearSession()


# A no-op command that always "succeeds" (same probe as the ownership suite).
# 恒「成功」的空命令（与归属套件同一探针）。
class _gpProbeCommand extends GPCommand:
	func _init() -> void:
		gpLabel = "probe"
	func gpExecute(_gpCtx: GPCommandContext) -> bool:
		return true
