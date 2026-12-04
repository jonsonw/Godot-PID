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


# ============================ cross-archive blades (W16o) ============================
# ============================ 跨档案两把刀（W16o） ============================

# Honest refusal codes: no archive to check at all, vs. archives exist but every roster
# is behind a container lock. / 如实的拒绝码：根本没有可校验的存档 vs. 有存档但全部锁在
# 容器密码后面。
const GP_ERR_NO_ARCHIVES: String = "session.no_archives"
const GP_ERR_ALL_LOCKED: String = "session.all_locked"


# MANAGER-LEVEL sign-in: verify ONE username+password against EVERY archive the manager
# screen can see (scan ∪ recents). First roster that verifies wins and carries the
# display name; locked archives are skipped (no roster inside a container lock);
# the most SPECIFIC failure code wins over a blanket "not found" (disabled > no-
# credential > bad-password). Same trust law as the per-project dialog — verify only,
# the password is never stored anywhere.
# **管理器层**登录：用一组「用户名+密码」对管理器屏能看到的**每个**存档（扫描 ∪ 最近）
# 校验。第一个通过的名单胜出并带回显示名；锁定档跳过（容器锁内没有名单）；失败码取
# **最具体**者优先于笼统的「不在名单」（停用 > 无凭据 > 密码错）。信任法则与单工程
# 对话框相同 —— 纯验证，密码绝不落任何盘。
static func gpAuthenticate(gpPaths: Array[String], gpUser: String,
		gpPassword: String) -> Dictionary:
	var gpSpecific: String = ""
	var gpSawArchive: bool = false
	var gpReadRoster: bool = false
	for gpRaw in gpPaths:
		var gpPath: String = gpRaw
		if gpPath == "" or not FileAccess.file_exists(gpPath):
			continue
		gpSawArchive = true
		if GPCryptoContainer.gpIsEncrypted(gpPath) \
				and not GPCryptoContainer.gpIsUnlocked(gpPath):
			continue
		var gpRes: GPIOResult = GPCryptoContainer.gpReadFullDict(gpPath)
		if not gpRes.gpIsOk() or not (gpRes.gpPayload is Dictionary):
			continue
		var gpRawMembers: Variant = (gpRes.gpPayload as Dictionary).get("members", null)
		if not (gpRawMembers is Array):
			continue
		gpReadRoster = true
		var gpVerdict: Dictionary = GPCMemberRoster.gpVerifyLogin(
			gpRawMembers as Array, gpUser, gpPassword)
		if bool(gpVerdict.get("ok", false)):
			var gpM: Dictionary = GPCMemberRoster.gpFind(gpRawMembers as Array, gpUser)
			return {"ok": true, "code": "", "display": str(gpM.get("display_name", ""))}
		var gpCode: String = str(gpVerdict.get("code", ""))
		if gpCode != GPCMemberRoster.GP_ERR_NOT_FOUND and gpSpecific == "":
			gpSpecific = gpCode
	if gpSpecific != "":
		return {"ok": false, "code": gpSpecific, "display": ""}
	if gpReadRoster:
		return {"ok": false, "code": GPCMemberRoster.GP_ERR_NOT_FOUND, "display": ""}
	return {"ok": false, "display": "",
		"code": GP_ERR_ALL_LOCKED if gpSawArchive else GP_ERR_NO_ARCHIVES}


# MANAGER-LEVEL password change: wherever the user is an ENABLED member of a readable
# archive AND the old password verifies, re-credential and re-apply (crypto-aware blade;
# author stamps last_saved_by). Locked / unreadable / old-password-mismatch archives are
# counted honestly and left untouched — one shared password is the MODEL, not an
# enforcement. / **管理器层**改密：凡该用户是可读存档的**启用**成员且旧密码通过者，
# 换凭据并落盘（加密感知刀；author 盖进 last_saved_by）。锁定 / 不可读 / 旧密码不符的
# 档案如实计数、原样不动 —— 「一处密码处处通用」是模型而非强制。
static func gpChangeEverywhere(gpPaths: Array[String], gpUser: String, gpOldPw: String,
		gpNewPw: String, gpAuthor: String) -> Dictionary:
	var gpOut: Dictionary = {"updated": 0, "locked": 0, "failed": 0, "skipped": 0}
	for gpRaw in gpPaths:
		var gpPath: String = gpRaw
		if gpPath == "" or not FileAccess.file_exists(gpPath):
			continue
		if GPCryptoContainer.gpIsEncrypted(gpPath) \
				and not GPCryptoContainer.gpIsUnlocked(gpPath):
			gpOut["locked"] = int(gpOut["locked"]) + 1
			continue
		var gpRes: GPIOResult = GPCryptoContainer.gpReadFullDict(gpPath)
		if not gpRes.gpIsOk() or not (gpRes.gpPayload is Dictionary):
			gpOut["failed"] = int(gpOut["failed"]) + 1
			continue
		var gpRawMembers: Variant = (gpRes.gpPayload as Dictionary).get("members", null)
		if not (gpRawMembers is Array):
			gpOut["skipped"] = int(gpOut["skipped"]) + 1
			continue
		var gpMembers: Array = gpRawMembers as Array
		if not bool(GPCMemberRoster.gpVerifyLogin(gpMembers, gpUser, gpOldPw)
				.get("ok", false)):
			gpOut["skipped"] = int(gpOut["skipped"]) + 1
			continue
		var gpM: Dictionary = GPCMemberRoster.gpFind(gpMembers, gpUser)
		if not bool(GPCMemberRoster.gpSetCredential(gpMembers, gpUser, gpNewPw,
				str(gpM.get("display_name", "")),
				gpM.get("roles", []) as Array,
				str(gpM.get("email", ""))).get("ok", false)):
			gpOut["failed"] = int(gpOut["failed"]) + 1
			continue
		if GPCMemberRoster.gpApplyToArchive(gpPath, gpMembers, gpAuthor).gpIsOk():
			gpOut["updated"] = int(gpOut["updated"]) + 1
		else:
			gpOut["failed"] = int(gpOut["failed"]) + 1
	return gpOut
