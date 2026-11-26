class_name GPAuditWriter
extends RefCounted
# Copyright © 2026 Jonson Wang
#
# The audit WRITER (W15 B6): the ONE io blade for the audit trail. Every entry goes to BOTH
# the core ring (fast, in-memory, session-readable) and a JSONL file under user://audit/ —
# one line per entry, append-only, month-named, size-rotated.
# 审计**写盘刀**（W15 B6）：审计轨迹的唯一 io 刀。每条条目同时进 core 环（快、内存、
# 会话可读）与 user://audit/ 下的 JSONL 文件 —— 一行一条、只增不改、按月命名、按大小轮转。
#
# FAIL-SOFT / 软失败: an audit write failure NEVER breaks the user operation that produced
# the entry — the writer returns false and the caller proceeds. An audit trail must not
# become a second point of failure.
# 审计写失败**绝不**打断产生条目的用户操作 —— 写刀返回 false，调用方照常前进。
# 审计轨迹不能变成第二个故障点。
#
# JSONL (one JSON object per line) over a single JSON array: append is O(1) without
# parsing the whole file, partial lines from a crash stay parseable (skip the torn line).
# JSONL（每行一个 JSON 对象）而非单 JSON 数组：追加 O(1) 无需解析全文件，崩溃留下的
# 半行可解析跳过。
#
# Coding rule: every variable declares its type explicitly; every function is static.
# 编码规范：所有变量显式声明类型；函数全部静态。

const GP_DIR: String = "user://audit"
const GP_MAX_BYTES: int = 1048576  # 1 MiB per shard before rotation / 每分片 1 MiB 后轮转

# TEST-ONLY kill switch (static hygiene: tests set it back). / 仅测试开关（静态卫生：测试用完复位）。
static var gpEnabled: bool = true

# TEST-ONLY size override (0 = production 1 MiB). / 仅测试大小覆盖（0 = 生产 1 MiB）。
static var gpMaxBytesOverride: int = 0


# The FULL record path: ring + JSONL. The single entry point every producer calls.
# 完整记录路径：环 + JSONL。所有生产方的唯一入口。
static func gpRecord(gpUser: String, gpAction: String, gpTarget: String,
		gpDetail: String) -> bool:
	var gpEntry: Dictionary = GPAuditLog.gpNew(gpUser, gpAction, gpTarget, gpDetail,
		Time.get_datetime_string_from_system())
	GPAuditLog.gpRecordToRing(gpEntry)
	if not gpEnabled:
		return true
	return gpAppendLine(gpEntry)


# Append one JSONL line; rotate when the month shard exceeds the cap.
# 追加一行 JSONL；当月分片超上限即轮转。
# [param gpPathOverride] TEST-ONLY: write to a scratch shard instead of the month shard
# (production callers must not pass it). / 仅测试用：写临时分片而非当月分片
#（生产调用方不得传）。
static func gpAppendLine(gpEntry: Dictionary, gpPathOverride: String = "") -> bool:
	var gpPath: String = gpPathOverride if gpPathOverride != "" else gpShardPath()
	if gpPathOverride != "":
		DirAccess.make_dir_recursive_absolute(gpPath.get_base_dir())
	else:
		DirAccess.make_dir_recursive_absolute(GP_DIR)
	if FileAccess.file_exists(gpPath):
		var gpSize: int = FileAccess.get_file_as_bytes(gpPath).size()
		if gpSize > (gpMaxBytesOverride if gpMaxBytesOverride > 0 else GP_MAX_BYTES):
			# Rotate: rename the full shard aside (timestamped) and start a fresh one.
			# 轮转：把写满的分片改名挪走（带时间戳），另起炉灶。
			var gpRotated: String = "%s.%s.jsonl" % [gpPath.get_basename(),
				Time.get_datetime_string_from_system().replace(":", "").replace("-", "")
					.replace(" ", "")]
			DirAccess.rename_absolute(gpPath, gpRotated)
	var gpF: FileAccess = FileAccess.open(gpPath, FileAccess.READ_WRITE)
	if gpF == null:
		gpF = FileAccess.open(gpPath, FileAccess.WRITE)
	if gpF == null:
		return false
	gpF.seek_end()
	gpF.store_line(JSON.stringify(gpEntry))
	gpF.close()
	return true


# The current month shard. / 当月分片路径。
static func gpShardPath() -> String:
	var gpNow: Dictionary = Time.get_datetime_dict_from_system()
	return GP_DIR.path_join("audit-%04d%02d.jsonl"
		% [int(gpNow.get("year", 2026)), int(gpNow.get("month", 1))])


# Read the current shard back (skipping torn lines) — the audit viewer's input.
# 读回当月分片（跳过残行）—— 审计查看器的输入。
static func gpReadShard(gpPath: String) -> Array:
	var gpOut: Array = []
	if not FileAccess.file_exists(gpPath):
		return gpOut
	var gpF: FileAccess = FileAccess.open(gpPath, FileAccess.READ)
	if gpF == null:
		return gpOut
	while not gpF.eof_reached():
		var gpLine: String = gpF.get_line().strip_edges()
		if gpLine == "":
			continue
		var gpParsed: Variant = JSON.parse_string(gpLine)
		var gpEntry: Dictionary = GPAuditLog.gpNormalize(gpParsed)
		if not gpEntry.is_empty():
			gpOut.append(gpEntry)
	gpF.close()
	return gpOut
