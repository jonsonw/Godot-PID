class_name GPIdGen
extends RefCounted

## Id creation and id hygiene, in one place.
## id 生成与 id 规整，收敛到一处。
##
## Why it exists / 为何存在：
## three copies of the same logic used to live apart — `canvas_2d.gpNextId` (a bare counter
## owned by the canvas), the old `make_symbol_dialog._gpIdFromName` (deleted in ADR-55 1D; its duty lives in GPSymbolNaming) and
## `_gpUniqueId` (dedupe against the library). W21 (multi-document) and W22 (off-page cross
## references) require ids that are unique across documents, so the counter cannot stay a
## private field of one Control.
## 同一逻辑此前分散三处：`canvas_2d.gpNextId`（画布私有的裸计数器）、
## 旧 `make_symbol_dialog._gpIdFromName`（ADR-55 1D 已删；职责归 GPSymbolNaming）与 `_gpUniqueId`（与库去重）。
## W21（多文档）与 W22（跨图纸互引）要求 id 跨文档唯一，故计数器不能停留在某个 Control 的私有字段里。
##
## Two flavours, deliberately separated / 刻意区分的两种用法：
## - static gpSanitize() / gpEnsureUnique() : pure id hygiene, no state (stateless / 无状态)
## - instance gpNext("n") : a monotonic counter for runtime instance ids

# Fallback when the sanitized result is EMPTY (i.e. a blank name). A name that collapses to
# underscores ("___") is a valid non-empty id and does NOT fall back — matching the historic
# canvas behaviour where a bare "_" was an acceptable id.
# 仅当规整后「结果为空」（即名称为空白）时的兜底。折叠为下划线（"___"）的名称是合法的非空
# id，不触发回退 —— 与画布历史行为一致（裸 "_" 曾是可接受 id）。
const GP_FALLBACK: String = "symbol"

# Alphabet for document ids: lowercase + digits, chosen so a uid stays safe inside filenames,
# JSON keys and URLs without any escaping.
# 文档 id 的字符集：小写字母 + 数字，使 uid 在文件名、JSON 键与 URL 中均无需转义。
const GP_DOC_ID_ALPHABET: String = "abcdefghijklmnopqrstuvwxyz0123456789"

# Length of a document id (8 chars ≈ 2.8e12 combinations — ample for one workstation's work).
# 文档 id 长度（8 位 ≈ 2.8e12 种组合，对单机工作量绰绰有余）。
const GP_DOC_ID_LEN: int = 8


# ---- instance counter ----
# ---- 实例计数器 ----
var gpCounter: int = 1

# Document id this generator stamps into every uid, e.g. "a3f9k2m1". Two drawings opened at
# the same time (W21) therefore cannot produce colliding uids.
# 本生成器为每个 uid 加盖的文档 id，如 "a3f9k2m1"。故同时打开的两张图纸（W21）
# 不可能产生撞号的 uid。
var gpDocId: String = ""


func _init() -> void:
	gpDocId = GPIdGen.gpNewDocId()


# A fresh random document id. Static so tests and the W21 document manager can mint one
# without instantiating a counter.
# 新的随机文档 id。设为静态，使测试与 W21 文档管理器无需实例化计数器即可取得。
static func gpNewDocId() -> String:
	var gpOut: String = ""
	for gpI in range(GP_DOC_ID_LEN):
		var gpIdx: int = randi() % GP_DOC_ID_ALPHABET.length()
		gpOut += GP_DOC_ID_ALPHABET.substr(gpIdx, 1)
	return gpOut


# Cross-document uid, e.g. gpNextGlobal("n") -> "a3f9k2m1-n17".
# This is the id edges and off-page references store (W21/W22), which is what lets a tag be
# renamed without tearing a pipe off its nozzle.
# 跨文档 uid，如 gpNextGlobal("n") -> "a3f9k2m1-n17"。
# 边与跨页引用存的就是它（W21/W22），正因如此，改位号不会把管线从管口上扯下来。
func gpNextGlobal(gpPrefix: String) -> String:
	return "%s-%s%d" % [gpDocId, gpPrefix, gpNextInt()]


# Return the next raw integer and advance the counter. Node and edge ids SHARE one counter
# (historic behaviour: after placing node "n1", the first edge is "e2"), so ids stay unique
# across both kinds without a per-prefix table.
# 返回下一个原始整数并推进计数器。节点与边 id 共用同一计数器（历史行为：放置节点 "n1" 后，
# 第一条边为 "e2"），因此无需分前缀表即可保证两类 id 互不相同。
func gpNextInt() -> int:
	var gpV: int = gpCounter
	gpCounter += 1
	return gpV


# Next id with the given prefix, e.g. gpNext("n") -> "n1".
# 带指定前缀的下一个 id，如 gpNext("n") -> "n1"。
func gpNext(gpPrefix: String) -> String:
	return "%s%d" % [gpPrefix, gpNextInt()]


# Restart the counter (used by File > New / Clear).
# 重置计数器（「文件 > 新建 / 清空」使用）。
func gpReset(gpStart: int = 1) -> void:
	gpCounter = gpStart


# Advance the counter past a trailing-integer suffix found in gpId ("n17" -> 18, "e3" -> 4).
# Ids without trailing digits are ignored. This is how a generator handed a LOADED graph
# catches up with the ids already on disk, so the first placement after a reopen cannot
# mint an occupied id (2026-12-10 "cannot place on an existing drawing" defect).
# 依 gpId 的尾缀整数推进计数器（"n17" -> 18，"e3" -> 4）。无尾缀数字的 id 忽略。
# 这正是接手**已载入**图的生成器追平磁盘既有 id 的方式，使重开图纸后的首次放置
# 绝不铸出已占用 id（2026-12-10「旧图纸无法放置」缺陷）。
func gpAbsorbId(gpInstanceId: String) -> void:
	var gpEnd: int = gpInstanceId.length()
	while gpEnd > 0 and gpInstanceId.substr(gpEnd - 1, 1).is_valid_int():
		gpEnd -= 1
	if gpEnd >= gpInstanceId.length():
		return
	var gpN: int = int(gpInstanceId.substr(gpEnd))
	if gpN >= gpCounter:
		gpCounter = gpN + 1


# ---- static hygiene ----
# ---- 静态规整 ----
# Filesystem-safe id from a human name: CJK is kept, everything else that is not
# [0-9A-Za-z_] collapses to "_". Returns GP_FALLBACK when nothing survives.
# 由人类可读名称生成文件系统安全 id：中文保留，其余非 [0-9A-Za-z_] 者折叠为 "_"。
# 全被折叠时返回 GP_FALLBACK。
#
# Keeping CJK matters here: P&ID users in this project name symbols in Chinese, and turning
# "离心泵" into "____" would make the pack filename meaningless.
# 保留中文很关键：本项目的 P&ID 用户以中文命名图元，把「离心泵」变成 "____" 会使包文件名失去意义。
static func gpSanitize(gpName: String) -> String:
	var gpOut: String = ""
	for gpI in range(gpName.length()):
		var gpC: String = gpName.substr(gpI, 1)
		var gpU: int = gpC.unicode_at(0)
		var gpCJK: bool = (gpU >= 0x3400 and gpU <= 0x4DBF) or (gpU >= 0x4E00 and gpU <= 0x9FFF)
		if gpCJK or (gpU >= 48 and gpU <= 57) or (gpU >= 65 and gpU <= 90) or (gpU >= 97 and gpU <= 122) or gpC == "_":
			gpOut += gpC
		else:
			gpOut += "_"
	if gpOut == "":
		gpOut = GP_FALLBACK
	return gpOut


# Deduplicate gpId against an existing-id predicate: appends "_2", "_3", ... until free.
# gpIsTaken() must be a Callable taking a String and returning a bool, which lets the caller
# query a live library without materializing every id up front.
# 依「已被占用」谓词为 gpId 去重：追加 "_2"、"_3"…… 直到空闲。
# gpIsTaken() 须是「接收 String、返回 bool」的 Callable，使调用方无需预先物化全部 id 即可查询活动库。
static func gpEnsureUnique(gpId: String, gpIsTaken: Callable) -> String:
	var gpCandidate: String = gpId
	var gpN: int = 2
	while bool(gpIsTaken.call(gpCandidate)):
		gpCandidate = "%s_%d" % [gpId, gpN]
		gpN += 1
	return gpCandidate


# Convenience overload: dedupe against a plain list of taken ids.
# 便捷重载：依「已占用 id 列表」去重。
static func gpEnsureUniqueIn(gpId: String, gpTaken: Array[String]) -> String:
	var gpCandidate: String = gpId
	var gpN: int = 2
	while gpTaken.has(gpCandidate):
		gpCandidate = "%s_%d" % [gpId, gpN]
		gpN += 1
	return gpCandidate
