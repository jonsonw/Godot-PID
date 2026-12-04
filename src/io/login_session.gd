class_name GPLoginSession
extends RefCounted
# Copyright © 2026 Jonson Wang
# W16n machine-local CROSS-PROJECT sign-in session (user request 2026-12-04): after ONE
# successful credential login, this machine remembers WHO is signed in — username +
# display name + timestamp, NEVER a password — for 24 hours. Opening ANY project whose
# roster carries that user as an enabled member then skips re-entry. Same trust level as
# GPLoginRemember (a browser cookie, not a security boundary — whoever controls the
# machine within the window enters as the session user); 「退出登录」 clears it and the
# next open requires sign-in again.
# W16n 本机**跨工程**登录会话（用户要求 2026-12-04）：一次凭据登录成功后，本机记住
# 「谁」在登录态 —— 用户名 + 显示名 + 时间戳，**绝不存密码** —— 窗口 24 小时。此后打开
# 任何名单含该启用成员的工程即免重复登录。信任等级与 GPLoginRemember 相同（浏览器
# cookie 而非安全边界 —— 窗口期内控制本机者将以会话用户进入）；「退出登录」即清除，
# 下次打开须重新登录。
#
# Storage is io-layer atomic write (ADR-2: the only FileAccess blades live in src/io).
# 存储走 io 层原子写（ADR-2：FileAccess 只出现在 src/io）。

# Machine-local store. / 本机存储路径。
const GP_STORE_PATH: String = "user://login_session.json"

# The session window: 24 hours, frozen. / 会话窗口：24 小时，冻结。
const GP_WINDOW_SECONDS: float = 86400.0


# The live session {"user", "display", "at"} or {} (absent / expired / malformed).
# An expired entry is wiped on read. gpNow is injected so tests stay deterministic.
# 当前会话 {"user","display","at"} 或 {}（无记录 / 已过期 / 形状不对）。过期条目在
# 读取时顺手清除。gpNow 由调用方注入，测试保持确定性。
static func gpGet(gpNow: float, gpStorePath: String = GP_STORE_PATH) -> Dictionary:
	if not FileAccess.file_exists(gpStorePath):
		return {}
	var gpRaw: GPIOResult = GPAtomicFile.gpReadJsonDict(gpStorePath)
	if not gpRaw.gpIsOk() or not (gpRaw.gpPayload is Dictionary):
		return {}
	var gpEntry: Variant = (gpRaw.gpPayload as Dictionary).get("session", null)
	if not (gpEntry is Dictionary) or (gpEntry as Dictionary).is_empty():
		return {}
	var gpAt: float = float((gpEntry as Dictionary).get("at", -1.0))
	if gpNow - gpAt >= GP_WINDOW_SECONDS or gpAt > gpNow:
		GPAtomicFile.gpWriteJsonAtomic(gpStorePath, {"session": {}})
		return {}
	return (gpEntry as Dictionary).duplicate(true)


# Record / refresh the session. The display name re-reads from each project's roster on
# open (rosters may change); "local" / empty users never open a session.
# 记录 / 刷新会话。显示名在每次打开工程时从该名单重读（名单可能已改）；
# "local" / 空用户绝不开启会话。
static func gpPut(gpUser: String, gpDisplay: String, gpNow: float,
		gpStorePath: String = GP_STORE_PATH) -> bool:
	if gpUser == "" or gpUser == "local":
		return false
	return GPAtomicFile.gpWriteJsonAtomic(gpStorePath, {"session": {
		"user": gpUser, "display": gpDisplay, "at": gpNow}}).gpIsOk()


# Sign out: clear the session (editor logout AND the manager chip both land here).
# Never fatal. / 退出登录：清除会话（编辑器退出登录与管理器铭牌都汇于此）。绝不致命。
static func gpDrop(gpStorePath: String = GP_STORE_PATH) -> void:
	if FileAccess.file_exists(gpStorePath):
		GPAtomicFile.gpWriteJsonAtomic(gpStorePath, {"session": {}})
