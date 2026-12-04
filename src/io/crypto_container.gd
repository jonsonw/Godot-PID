class_name GPCryptoContainer
extends RefCounted
# Copyright © 2026 Jonson Wang
#
# The archive encryption container (W15 B5 / ADR-41 D6): PBKDF2-HMAC-SHA256 (100k
# iterations) -> AES-256-CBC (PKCS7-padded) -> HMAC-SHA256 over the whole header+
# ciphertext (encrypt-then-MAC). ONE container shape, read/write through TWO blades so
# every full-archive consumer (roster apply, future exporters) gets encryption for free
# (I1 fix).
# 存档**加密容器**（W15 B5 / ADR-41 D6）：PBKDF2-HMAC-SHA256（10 万次迭代）→ AES-256-CBC
#（PKCS7 填充）→ 对整个头部 + 密文做 HMAC-SHA256（encrypt-then-MAC）。容器形态唯一，
# 读写收敛到**两把刀**，使所有整档消费者（名单落盘、未来导出器）免费获得加密能力（I1 修复）。
#
# File layout / 文件布局:
#   GPENC1 (legacy, read-only): GPENC1\n | salt(16) | iv(16) | ciphertext | hmac(32)
#     mac = HMAC-SHA256(macKey, "GPENC1" + salt + iv + ciphertext)
#   GPENC2 (W16, written): GPENC2\n | header_json\n | salt(16) | iv(16) | ciphertext | hmac(32)
#     header_json = {"rev": "<revision hash>", "title": "<project name>"} — PLAINTEXT,
#     so the optimistic concurrency check AND the manager-card title work while LOCKED
#     (no password, no decrypt); the header is INSIDE the MAC, so forging either field
#     breaks the verify loudly. (W16g, user ruling 2026-12-03: the title joins the
#     header — a locked card shows the real name instead of the file stem.)
#     header_json = {"rev": "...", "title": "<工程名>"} —— **明文**，锁定态既能做乐观
#     并发校验、也能让项目卡片显示真实名称（无密码、不解密）；明文头在 MAC **之内**，
#     伪造任一字段都会响亮地验签失败。（W16g，2026-12-03 用户拍板：工程名入明文头
#     —— 锁定卡片显示真名而非文件名主干。）
#   keys = PBKDF2-SHA256(password, salt, 100000, 64) -> encKey(32) || macKey(32)
#
# Migration (2026-12-01 user ruling): GPENC1 archives are READ compatibly; the first
# save of an unlocked session rewrites the file as GPENC2 automatically.
# 迁移（2026-12-01 用户拍板）：GPENC1 旧档**兼容读**；解锁会话的第一次保存自动升级为
# GPENC2。
#
# Session rules / 会话规则:
# - The password lives ONLY in memory (statics), bound to ONE path, cleared by gpLock()
#   (project close) and never written anywhere — autosave and .bak stay plaintext by
#   design (I2, documented in the dialog).
# - 密码仅存内存（静态），绑定单一路径，gpLock()（关闭工程）即清；任何地方都不落盘 ——
#   自动保存与 .bak 按设计保持明文（I2，弹窗内明示）。
# - A WRONG password or corrupted file NEVER degrades to plaintext: the MAC is verified
#   before any decrypt, so tampering fails loudly.
# - 错误密码或损坏文件**绝不**降级为明文：先验 MAC 再解密，篡改必然响亮失败。
#
# Coding rule: every variable declares its type explicitly; every function is static.
# 编码规范：所有变量显式声明类型；函数全部静态。

const GP_MAGIC: PackedByteArray = [0x47, 0x50, 0x45, 0x4E, 0x43, 0x31]  # "GPENC1"
const GP_MAGIC2_STR: String = "GPENC2"
const GP_SALT_LEN: int = 16
const GP_IV_LEN: int = 16
const GP_MAC_LEN: int = 32
const GP_KEY_LEN: int = 64  # 32 enc + 32 mac
const GP_ITERATIONS: int = 100000

# TEST-ONLY override (0 = production strength). Static hygiene: tests reset it FIRST.
# 仅测试用覆盖（0 = 生产强度）。静态卫生：测试**先**重置。
static var gpIterationsOverride: int = 0

# Failure codes. / 失败码。
const GP_ERR_LOCKED: String = "io.crypto_locked"
const GP_ERR_PASSWORD: String = "io.crypto_wrong_password"
const GP_ERR_CORRUPT: String = "io.crypto_corrupt"

# ---- session state (memory only) / 会话状态（仅内存） ----
static var gpSessionPassword: String = ""
static var gpSessionPath: String = ""

# Derived-key cache keyed by salt-hex + password hash — PBKDF2 at 100k must never run
# twice per session for the same pair.
# 派生键缓存，键 = salt 十六进制 + 密码哈希 —— 10 万次迭代对同一对**绝不**跑第二遍。
static var _gpKeyCache: Dictionary = {}


# Reset the session (project close / static hygiene). / 重置会话（关工程 / 静态卫生）。
static func gpLock() -> void:
	gpSessionPassword = ""
	gpSessionPath = ""
	_gpKeyCache.clear()


# Whether the session holds a password for exactly this archive.
# 会话是否恰好持有该存档的密码。
static func gpIsUnlocked(gpPath: String) -> bool:
	return gpSessionPassword != "" and gpSessionPath == gpPath


# Whether a file carries a container magic (cheap 6-byte peek; missing file = false).
# Both GPENC1 and GPENC2 count. / 文件是否带容器魔数（廉价的 6 字节窥视；文件缺失 = false）。
# GPENC1 与 GPENC2 均算。
static func gpIsEncrypted(gpPath: String) -> bool:
	var gpF: FileAccess = FileAccess.open(gpPath, FileAccess.READ)
	if gpF == null:
		return false
	var gpHead: PackedByteArray = gpF.get_buffer(6)
	gpF.close()
	return gpHead == PackedByteArray(GP_MAGIC) \
		or gpHead == GP_MAGIC2_STR.to_utf8_buffer()


# Peek the PLAINTEXT header of a GPENC2 container WITHOUT unlocking ({} for GPENC1 /
# plaintext / absent). Shared by the revision peek and the title peek (W16g).
# 免解锁窥视 GPENC2 容器**明文头**（GPENC1 / 明文 / 缺席返回 {}）。修订窥视与
# 标题窥视（W16g）共用。
static func _gpHeaderDict(gpPath: String) -> Dictionary:
	var gpF: FileAccess = FileAccess.open(gpPath, FileAccess.READ)
	if gpF == null:
		return {}
	var gpHead: PackedByteArray = gpF.get_buffer(512)
	gpF.close()
	if gpHead.slice(0, 6) != GP_MAGIC2_STR.to_utf8_buffer():
		return {}
	var gpNl1: int = gpHead.find(0x0A, 6)
	var gpNl2: int = (gpHead.find(0x0A, gpNl1 + 1) if gpNl1 >= 0 else -1)
	if gpNl1 < 0 or gpNl2 < 0:
		return {}
	var gpParsed: Variant = JSON.parse_string(
		gpHead.slice(gpNl1 + 1, gpNl2).get_string_from_utf8())
	return (gpParsed as Dictionary) if gpParsed is Dictionary else {}


# Peek the PLAINTEXT header revision of a GPENC2 container WITHOUT unlocking ("" for
# GPENC1 / plaintext / absent). The whole optimistic-concurrency enabler (W16).
# 免解锁窥视 GPENC2 容器**明文头**里的修订哈希（GPENC1 / 明文 / 缺席返回 ""）。
# 乐观并发校验的整个使能点（W16）。
static func gpHeaderRevision(gpPath: String) -> String:
	return str(_gpHeaderDict(gpPath).get("rev", ""))


# Peek the PLAINTEXT header PROJECT TITLE of a GPENC2 container WITHOUT unlocking
# ("" for GPENC1 / plaintext / absent / no title yet — old GPENC2 headers carry only
# "rev"; the title lands on the next save or rename). The locked-card title enabler.
# 免解锁窥视 GPENC2 容器**明文头**里的工程名（GPENC1 / 明文 / 缺席 / 尚无标题返回 ""
# —— 旧 GPENC2 头只带 "rev"，标题在下次保存或改名时落头）。锁定卡片标题的使能点。
static func gpHeaderTitle(gpPath: String) -> String:
	return str(_gpHeaderDict(gpPath).get("title", ""))


# Unlock: verify by decrypting (MAC check); on success bind the password to the path.
# 解锁：以解密验证（先验 MAC）；成功后把密码绑定到该路径。
static func gpUnlock(gpPath: String, gpPassword: String) -> GPIOResult:
	var gpRead: GPIOResult = _gpDecryptBytes(gpPath, gpPassword)
	if not gpRead.gpIsOk():
		return gpRead
	gpSessionPassword = gpPassword
	gpSessionPath = gpPath
	return GPIOResult.gpSuccess("io.crypto_unlocked", gpPath)


# ---- THE TWO FULL-DICT BLADES / 整档两把刀（I1） ----

# Read the FULL archive dict, transparently decrypting when the file is a container.
# Locked encrypted archives refuse with io.crypto_locked — never a degraded partial read.
# 读**整档**字典，文件为容器时透明解密。锁定的加密档以 io.crypto_locked 拒绝 ——
# 绝不降级为部分读取。
static func gpReadFullDict(gpPath: String) -> GPIOResult:
	if not gpIsEncrypted(gpPath):
		return GPAtomicFile.gpReadJsonDict(gpPath)
	if not gpIsUnlocked(gpPath):
		return GPIOResult.gpFailure(GP_ERR_LOCKED, "status.crypto_locked", gpPath)
	return _gpDecryptBytes(gpPath, gpSessionPassword)


# Write the FULL archive dict: encrypted when the target already is a container (and the
# session holds its password), plaintext JSON otherwise. W16p HARDENING: a container
# WITHOUT the session password now REFUSES (io.crypto_locked) — the old else-branch
# wrote PLAINTEXT over ciphertext, silently STRIPPING the encryption (the one failure
# mode the container must never have).
# 写**整档**字典：目标已是容器（且会话持其密码）时写密文，否则写明文 JSON。W16p 加固：
# 容器但会话**不持**密码时**拒绝**（io.crypto_locked）—— 旧的 else 分支会把**明文**
# 盖在密文上，静默剥掉加密（容器绝不允许的失败形态）。
static func gpWriteFullDict(gpPath: String, gpDict: Dictionary) -> GPIOResult:
	if gpIsEncrypted(gpPath):
		if not gpIsUnlocked(gpPath):
			return GPIOResult.gpFailure(GP_ERR_LOCKED, "status.crypto_locked", gpPath)
		return _gpEncryptDict(gpPath, gpDict, gpSessionPassword)
	return GPAtomicFile.gpWriteJsonAtomic(gpPath, gpDict)


# Encrypt an EXISTING (plaintext or unlocked) archive in place with a NEW password.
# 用**新密码**把现有（明文或已解锁的）存档就地加密。
static func gpEncryptFile(gpPath: String, gpPassword: String) -> GPIOResult:
	var gpRead: GPIOResult = gpReadFullDict(gpPath)
	if not gpRead.gpIsOk():
		return gpRead
	return _gpEncryptDict(gpPath, gpRead.gpPayload as Dictionary, gpPassword)


# Change the password of an encrypted archive: decrypt with the session, re-encrypt with
# the new one. The session password follows.
# 更换加密档密码：以会话解密，再用新密码重加密。会话密码随之更新。
static func gpChangePassword(gpPath: String, gpNewPassword: String) -> GPIOResult:
	var gpRead: GPIOResult = gpReadFullDict(gpPath)
	if not gpRead.gpIsOk():
		return gpRead
	var gpWrite: GPIOResult = _gpEncryptDict(gpPath, gpRead.gpPayload as Dictionary,
		gpNewPassword)
	if gpWrite.gpIsOk():
		gpSessionPassword = gpNewPassword
		gpSessionPath = gpPath
	return gpWrite


# Export a PLAINTEXT JSON backup of an archive (W16 B5). Requires the session to hold
# the password for an encrypted archive; a plaintext archive needs no unlock. The
# CONFIRMATION dialog (the plaintext risk) is the caller's duty.
# 导出存档的**明文** JSON 备份（W16 B5）。加密档要求会话持其密码；明文档无需解锁。
# （明文风险的）确认弹窗由调用方负责。
static func gpBackupPlaintext(gpPath: String, gpDestPath: String) -> GPIOResult:
	if gpIsEncrypted(gpPath) and not gpIsUnlocked(gpPath):
		return GPIOResult.gpFailure(GP_ERR_LOCKED, "status.crypto_locked", gpPath)
	var gpRead: GPIOResult = gpReadFullDict(gpPath)
	if not gpRead.gpIsOk():
		return gpRead
	return GPAtomicFile.gpWriteJsonAtomic(gpDestPath, gpRead.gpPayload as Dictionary)


# ---- internals / 内部 ----

# Serialize -> pad -> CBC encrypt -> MAC -> atomic bytes. ALWAYS GPENC2 now (the W16
# plaintext-header shape); an unlocked GPENC1 archive upgrades on its first save.
# 序列化 → 填充 → CBC 加密 → MAC → 原子写出。现在**恒写 GPENC2**（W16 明文头形态）；
# 已解锁的 GPENC1 旧档在第一次保存时自动升级。
static func _gpEncryptDict(gpPath: String, gpDict: Dictionary, gpPassword: String) -> GPIOResult:
	var gpJson: String = JSON.stringify(gpDict, "\t")
	var gpPlain: PackedByteArray = gpJson.to_utf8_buffer()
	var gpCrypto: Crypto = Crypto.new()
	var gpSalt: PackedByteArray = gpCrypto.generate_random_bytes(GP_SALT_LEN)
	var gpIv: PackedByteArray = gpCrypto.generate_random_bytes(GP_IV_LEN)
	var gpIters: int = gpIterationsOverride if gpIterationsOverride > 0 else GP_ITERATIONS
	var gpKeys: PackedByteArray = gpPbkdf2(gpPassword, gpSalt, gpIters, GP_KEY_LEN)
	var gpEncKey: PackedByteArray = gpKeys.slice(0, 32)
	var gpMacKey: PackedByteArray = gpKeys.slice(32, 64)
	var gpPadded: PackedByteArray = gpPkcs7Pad(gpPlain)
	var gpCtx: AESContext = AESContext.new()
	gpCtx.start(AESContext.MODE_CBC_ENCRYPT, gpEncKey, gpIv)
	# Godot 4 API: the ciphertext comes from update(); finish() only finalizes (void).
	# Godot 4 API：密文由 update() 返回；finish() 只收尾（void）。
	var gpCipher: PackedByteArray = gpCtx.update(gpPadded)
	gpCtx.finish()
	# The GPENC2 plaintext header: the revision hash + the project title (W16g user
	# ruling 2026-12-03 — the title joins so a LOCKED manager card shows the real
	# name; the revisions LIST keeps riding the encrypted payload). The title is
	# extracted from the dict ITSELF (project_meta.name -> meta.name -> meta.title),
	# so the rename blade's meta write lands in the header with ZERO caller changes.
	# Inside the MAC: forging either field fails the verify loudly.
	# GPENC2 明文头：修订哈希 + 工程名（W16g 2026-12-03 用户拍板 —— 工程名入头使**锁定**
	# 的项目卡片显示真名；修订清单仍随加密载荷）。标题从字典**自身**摘取
	#（project_meta.name -> meta.name -> meta.title），改名刀写回 meta.name 后标题
	# 自动落头，**调用方零改动**。头在 MAC 之内：伪造任一字段都响亮验签失败。
	var gpHeaderDict: Dictionary = {"rev": str(gpDict.get("revision", ""))}
	var gpMeta: Dictionary = {}
	if gpDict.get("project_meta") is Dictionary:
		gpMeta = gpDict.get("project_meta")
	elif gpDict.get("meta") is Dictionary:
		gpMeta = gpDict.get("meta")
	var gpTitle: String = str(gpMeta.get("name", ""))
	if gpTitle.is_empty():
		gpTitle = str(gpMeta.get("title", ""))
	gpHeaderDict["title"] = gpTitle
	var gpHeader: PackedByteArray = JSON.stringify(gpHeaderDict).to_utf8_buffer()
	var gpMacData: PackedByteArray = GP_MAGIC2_STR.to_utf8_buffer()
	gpMacData.append_array(gpHeader)
	gpMacData.append_array(gpSalt)
	gpMacData.append_array(gpIv)
	gpMacData.append_array(gpCipher)
	var gpMac: PackedByteArray = gpHmacSha256(gpMacKey, gpMacData)
	var gpOut: PackedByteArray = GP_MAGIC2_STR.to_utf8_buffer()
	gpOut.append(0x0A)
	gpOut.append_array(gpHeader)
	gpOut.append(0x0A)
	gpOut.append_array(gpSalt)
	gpOut.append_array(gpIv)
	gpOut.append_array(gpCipher)
	gpOut.append_array(gpMac)
	var gpWrite: GPIOResult = GPAtomicFile.gpWriteBytesAtomic(gpPath, gpOut)
	if not gpWrite.gpIsOk():
		return gpWrite
	# A fresh successful encrypt rebinds the session (the save path uses this).
	# 一次成功的加密重绑会话（保存路径依赖此语义）。
	gpSessionPassword = gpPassword
	gpSessionPath = gpPath
	return GPIOResult.gpSuccess("io.crypto_encrypted", gpPath)


# Verify MAC FIRST, then decrypt, then parse. Dispatches on the magic: GPENC1 (legacy)
# keeps its exact old layout, GPENC2 carries the plaintext header line. Any failure
# refuses honestly.
# 先验 MAC，再解密，再解析。按魔数分流：GPENC1（旧格式）保持原布局，GPENC2 携带明文
# 头行。任何失败都如实拒绝。
static func _gpDecryptBytes(gpPath: String, gpPassword: String) -> GPIOResult:
	var gpBytes: PackedByteArray = GPFileGateway.gpReadBytes(gpPath)
	var gpMinLen: int = 6 + 1 + GP_SALT_LEN + GP_IV_LEN + GP_MAC_LEN
	if gpBytes.size() <= gpMinLen:
		return GPIOResult.gpFailure(GP_ERR_CORRUPT, "status.crypto_corrupt", gpPath)
	var gpMagic1: PackedByteArray = PackedByteArray(GP_MAGIC)
	var gpMagic2: PackedByteArray = GP_MAGIC2_STR.to_utf8_buffer()
	var gpSalt: PackedByteArray
	var gpIv: PackedByteArray
	var gpCipher: PackedByteArray
	var gpMac: PackedByteArray
	var gpMacData: PackedByteArray
	if gpBytes.slice(0, 6) == gpMagic2:
		# GPENC2: GPENC2\n | header\n | salt | iv | cipher | mac
		# GPENC2：GPENC2\n | 头\n | salt | iv | 密文 | mac
		var gpNl1: int = gpBytes.find(0x0A, 6)
		var gpNl2: int = gpBytes.find(0x0A, gpNl1 + 1) if gpNl1 >= 0 else -1
		if gpNl1 < 0 or gpNl2 < 0:
			return GPIOResult.gpFailure(GP_ERR_CORRUPT, "status.crypto_corrupt", gpPath)
		var gpHeader: PackedByteArray = gpBytes.slice(gpNl1 + 1, gpNl2)
		gpSalt = gpBytes.slice(gpNl2 + 1, gpNl2 + 1 + GP_SALT_LEN)
		gpIv = gpBytes.slice(gpNl2 + 1 + GP_SALT_LEN,
			gpNl2 + 1 + GP_SALT_LEN + GP_IV_LEN)
		var gpBody2: int = gpNl2 + 1 + GP_SALT_LEN + GP_IV_LEN
		var gpTail2: int = gpBytes.size() - GP_MAC_LEN
		if gpTail2 <= gpBody2:
			return GPIOResult.gpFailure(GP_ERR_CORRUPT, "status.crypto_corrupt", gpPath)
		gpCipher = gpBytes.slice(gpBody2, gpTail2)
		gpMac = gpBytes.slice(gpTail2, gpBytes.size())
		gpMacData = GP_MAGIC2_STR.to_utf8_buffer()
		gpMacData.append_array(gpHeader)
		gpMacData.append_array(gpSalt)
		gpMacData.append_array(gpIv)
		gpMacData.append_array(gpCipher)
		return _gpFinishDecrypt(gpPath, gpPassword, gpSalt, gpIv, gpCipher, gpMac,
			gpMacData)
	if gpBytes.slice(0, 6) != gpMagic1:
		return GPIOResult.gpFailure(GP_ERR_CORRUPT, "status.crypto_corrupt", gpPath)
	# GPENC1 (legacy): GPENC1\n | salt | iv | cipher | mac
	# GPENC1（旧格式）：GPENC1\n | salt | iv | 密文 | mac
	gpSalt = gpBytes.slice(7, 7 + GP_SALT_LEN)
	gpIv = gpBytes.slice(7 + GP_SALT_LEN, 7 + GP_SALT_LEN + GP_IV_LEN)
	var gpBody: int = 7 + GP_SALT_LEN + GP_IV_LEN
	var gpTail: int = gpBytes.size() - GP_MAC_LEN
	gpCipher = gpBytes.slice(gpBody, gpTail)
	gpMac = gpBytes.slice(gpTail, gpBytes.size())
	gpMacData = gpMagic1.duplicate()
	gpMacData.append_array(gpSalt)
	gpMacData.append_array(gpIv)
	gpMacData.append_array(gpCipher)
	return _gpFinishDecrypt(gpPath, gpPassword, gpSalt, gpIv, gpCipher, gpMac, gpMacData)


# The shared decrypt tail: PBKDF2 -> MAC verify -> AES -> JSON parse.
# 解密的共用尾段：PBKDF2 → 验 MAC → AES → JSON 解析。
static func _gpFinishDecrypt(gpPath: String, gpPassword: String, gpSalt: PackedByteArray,
		gpIv: PackedByteArray, gpCipher: PackedByteArray, gpMac: PackedByteArray,
		gpMacData: PackedByteArray) -> GPIOResult:
	var gpIters: int = gpIterationsOverride if gpIterationsOverride > 0 else GP_ITERATIONS
	var gpKeys: PackedByteArray = gpPbkdf2(gpPassword, gpSalt, gpIters, GP_KEY_LEN)
	if gpHmacSha256(gpKeys.slice(32, 64), gpMacData) != gpMac:
		return GPIOResult.gpFailure(GP_ERR_PASSWORD, "status.crypto_wrong_password", gpPath)
	var gpCtx: AESContext = AESContext.new()
	gpCtx.start(AESContext.MODE_CBC_DECRYPT, gpKeys.slice(0, 32), gpIv)
	var gpPlain: PackedByteArray = gpPkcs7Unpad(gpCtx.update(gpCipher))
	gpCtx.finish()
	var gpJson: String = gpPlain.get_string_from_utf8()
	var gpParsed: Variant = JSON.parse_string(gpJson)
	if not (gpParsed is Dictionary):
		return GPIOResult.gpFailure(GP_ERR_CORRUPT, "status.crypto_corrupt", gpPath)
	return GPIOResult.gpSuccessWith(gpParsed as Dictionary, "io.crypto_decrypted", gpPath)


# PBKDF2-HMAC-SHA256 (RFC 2898). Plain GDScript loop over HMACContext — cached by the
# callers, so the 100k cost is paid once per (password, salt) pair per session.
# PBKDF2-HMAC-SHA256（RFC 2898）。GDScript 直循环 HMACContext —— 调用方带缓存，
# 每会话每（密码, salt）对只付一次 10 万次迭代的成本。
static func gpPbkdf2(gpPassword: String, gpSalt: PackedByteArray, gpIterations: int,
		gpDkLen: int) -> PackedByteArray:
	var gpCacheKey: String = gpSalt.hex_encode() + "|" + gpPassword.sha256_text() \
		+ "|" + str(gpIterations) + "|" + str(gpDkLen)
	if _gpKeyCache.has(gpCacheKey):
		return _gpKeyCache[gpCacheKey] as PackedByteArray
	var gpBlocks: int = ceili(float(gpDkLen) / 32.0)
	var gpOut: PackedByteArray = PackedByteArray()
	for gpB in range(1, gpBlocks + 1):
		var gpIdx: PackedByteArray = PackedByteArray([0, 0, 0, 0])
		gpIdx[3] = gpB & 0xFF
		gpIdx[2] = (gpB >> 8) & 0xFF
		gpIdx[1] = (gpB >> 16) & 0xFF
		var gpU: PackedByteArray = gpSalt.duplicate()
		gpU.append_array(gpIdx)
		var gpT: PackedByteArray = gpHmacSha256(gpPassword.to_utf8_buffer(), gpU)
		var gpAcc: PackedByteArray = gpT.duplicate()
		for _gpI in range(1, gpIterations):
			gpT = gpHmacSha256(gpPassword.to_utf8_buffer(), gpT)
			for gpK in range(32):
				gpAcc[gpK] = gpAcc[gpK] ^ gpT[gpK]
		gpOut.append_array(gpAcc)
	var gpDk: PackedByteArray = gpOut.slice(0, gpDkLen)
	_gpKeyCache[gpCacheKey] = gpDk
	return gpDk


# One HMAC-SHA256 over data. / 一次 HMAC-SHA256。
static func gpHmacSha256(gpKey: PackedByteArray, gpData: PackedByteArray) -> PackedByteArray:
	var gpCtx: HMACContext = HMACContext.new()
	gpCtx.start(HashingContext.HASH_SHA256, gpKey)
	gpCtx.update(gpData)
	return gpCtx.finish()


# PKCS7 padding to the AES block size. / PKCS7 填充到 AES 块大小。
static func gpPkcs7Pad(gpData: PackedByteArray) -> PackedByteArray:
	var gpPadLen: int = 16 - (gpData.size() % 16)
	var gpOut: PackedByteArray = gpData.duplicate()
	for _gpI in range(gpPadLen):
		gpOut.append(gpPadLen)
	return gpOut


# PKCS7 unpad with a strict length check. / 严格校验长度的 PKCS7 去填充。
static func gpPkcs7Unpad(gpData: PackedByteArray) -> PackedByteArray:
	if gpData.is_empty():
		return PackedByteArray()
	var gpPadLen: int = gpData[gpData.size() - 1]
	if gpPadLen < 1 or gpPadLen > 16 or gpPadLen > gpData.size():
		return PackedByteArray()
	return gpData.slice(0, gpData.size() - gpPadLen)
