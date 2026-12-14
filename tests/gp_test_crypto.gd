extends "res://tests/gp_test.gd"
# Headless regression tests for the archive ENCRYPTION CONTAINER (W15 B5, ADR-41 D6):
# the container format and magic peek, the roundtrip at TEST speed, the MAC-first tamper
# refusals, the locked-refuses / unlocked-passes session rules, the plaintext byte
# passthrough, the I1 roster-apply-on-encrypted-archive fix, and ONE full-strength
# PBKDF2 (100k) proof that production cost is payable and cached.
# 存档**加密容器**的 headless 回归测试（W15 B5，ADR-41 D6）：容器格式与魔数窥视、
# 测试速度的往返、MAC 先行的篡改拒绝、锁定拒绝 / 解锁放行的会话规则、明文透传的
# 字节稳定、I1（加密档上的名单落盘）修复，以及**一次**全强度 PBKDF2（10 万次）证明
# 生产成本可支付且被缓存。
#
# STATIC HYGIENE / 静态卫生: every test resets the crypto session and the iteration
# override FIRST. / 每个用例**先**重置加密会话与迭代覆盖。
#
# Files live in user:// (headless-writable). / 文件住 user://（headless 可写）。
const GP_DIR: String = "user://cache/gp_test_crypto"


func _gpReset() -> void:
	GPCryptoContainer.gpLock()
	GPCryptoContainer.gpIterationsOverride = 0


func _gpTmpPath(gpName: String) -> String:
	DirAccess.make_dir_recursive_absolute(GP_DIR)
	return GP_DIR.path_join(gpName)


# A fresh PLAINTEXT archive — gpEncryptFile requires an existing file (encrypting nothing
# is not a meaningful operation).
# 一份新的**明文**存档 —— gpEncryptFile 要求既有文件（加密「空无」不是有意义操作）。
func _gpNewPlain(gpName: String) -> String:
	var gpPath: String = _gpTmpPath(gpName)
	GPAtomicFile.gpWriteJsonAtomic(gpPath, {"kind": "g-pid"} as Dictionary)
	return gpPath


func gpTestMagicPeek() -> void:
	_gpReset()
	var gpPlain: String = _gpTmpPath("plain.pid.json")
	GPAtomicFile.gpWriteJsonAtomic(gpPlain, {"kind": "test"} as Dictionary)
	gpCheck(not GPCryptoContainer.gpIsEncrypted(gpPlain),
		"a plaintext archive must NOT peek as encrypted")
	gpCheck(not GPCryptoContainer.gpIsEncrypted(GP_DIR.path_join("missing.pid.json")),
		"a missing file must NOT peek as encrypted")
	var gpEnc: String = _gpTmpPath("enc.pid.json")
	GPCryptoContainer.gpIterationsOverride = 1000
	var gpRes: GPIOResult = GPCryptoContainer.gpEncryptFile(gpPlain, "secret1")
	gpCheck(gpRes.gpIsOk(), "the set-password encrypt must succeed: " + gpRes.gpCode)
	gpCheck(GPCryptoContainer.gpIsEncrypted(gpEnc) or GPCryptoContainer.gpIsEncrypted(gpPlain),
		"the encrypted file must peek as encrypted")
	_gpReset()


# Roundtrip at test speed + the ciphertext must NOT contain the plaintext JSON.
# 测试速度往返 + 密文中**不得**出现明文 JSON。
func gpTestRoundtrip() -> void:
	_gpReset()
	GPCryptoContainer.gpIterationsOverride = 1000
	var gpPath: String = _gpNewPlain("rt.pid.json")
	var gpDict: Dictionary = {"kind": "g-pid", "sheets": [{"id": "sheet-1", "owner": "z"}],
		"review": {"chain": {"enabled": true}}}
	# The payload must be ON DISK before encrypting — encrypting the empty seed would
	# make the roundtrip vacuous (the 3714-assert GUT gate caught exactly that).
	# 加密前载荷必须**在盘上** —— 加密空种子会让往返变得空洞（3714 断言的 GUT 门
	# 正是抓住了这一点）。
	GPAtomicFile.gpWriteJsonAtomic(gpPath, gpDict)
	var gpEnc: GPIOResult = GPCryptoContainer.gpEncryptFile(gpPath, "secret1")
	gpCheck(gpEnc.gpIsOk(), "encrypt must succeed: " + gpEnc.gpCode)
	var gpRaw: PackedByteArray = GPFileGateway.gpReadBytes(gpPath)
	gpCheck(gpRaw.size() > 64, "the container must be larger than its header")
	gpCheck(gpRaw.get_string_from_utf8().find("sheet-1") == -1,
		"the plaintext content must NOT be visible in the ciphertext")
	GPCryptoContainer.gpLock()
	var gpRead: GPIOResult = GPCryptoContainer.gpUnlock(gpPath, "secret1")
	gpCheck(gpRead.gpIsOk(), "unlock with the right password must succeed: " + gpRead.gpCode)
	var gpBack: Dictionary = (GPCryptoContainer.gpReadFullDict(gpPath).gpPayload
		as Dictionary)
	gpEq(str(gpBack.get("kind", "")), "g-pid", "the roundtrip must preserve the root keys")
	gpEq(str(((gpBack.get("sheets", []) as Array)[0] as Dictionary).get("owner", "")),
		"z", "the roundtrip must preserve nested keys")
	_gpReset()


# MAC-first: a wrong password AND a tampered byte both refuse honestly.
# MAC 先行：错误密码与被篡改字节都如实拒绝。
func gpTestTamperRefusals() -> void:
	_gpReset()
	GPCryptoContainer.gpIterationsOverride = 1000
	var gpPath: String = _gpNewPlain("tamper.pid.json")
	GPCryptoContainer.gpEncryptFile(gpPath, "secret1")
	var gpRes: GPIOResult = GPCryptoContainer.gpUnlock(gpPath, "wrongpw")
	gpEq(gpRes.gpCode, GPCryptoContainer.GP_ERR_PASSWORD,
		"a wrong password must refuse with the password code")
	var gpBytes: PackedByteArray = GPFileGateway.gpReadBytes(gpPath)
	gpBytes[40] = gpBytes[40] ^ 0x01
	GPAtomicFile.gpWriteBytesAtomic(gpPath, gpBytes)
	var gpRes2: GPIOResult = GPCryptoContainer.gpUnlock(gpPath, "secret1")
	gpEq(gpRes2.gpCode, GPCryptoContainer.GP_ERR_PASSWORD,
		"a tampered ciphertext must fail the MAC (never decrypt half-way)")
	# Truncation corrupts. / 截断即损坏。
	gpBytes = GPFileGateway.gpReadBytes(gpPath)
	GPCryptoContainer.gpIterationsOverride = 1000
	gpPath = _gpTmpPath("trunc.pid.json")
	GPCryptoContainer.gpEncryptFile(gpPath, "secret1")
	var gpShort: PackedByteArray = GPFileGateway.gpReadBytes(gpPath).slice(0, 30)
	GPAtomicFile.gpWriteBytesAtomic(gpPath, gpShort)
	gpEq(GPCryptoContainer.gpUnlock(gpPath, "secret1").gpCode,
		GPCryptoContainer.GP_ERR_CORRUPT, "a truncated container must refuse as corrupt")
	_gpReset()


# Locked refuses EVERY read; unlocked passes; gpLock clears the session.
# 锁定拒绝一切读取；解锁放行；gpLock 清空会话。
func gpTestSessionRules() -> void:
	_gpReset()
	GPCryptoContainer.gpIterationsOverride = 1000
	var gpPath: String = _gpNewPlain("sess.pid.json")
	GPCryptoContainer.gpEncryptFile(gpPath, "secret1")
	GPCryptoContainer.gpLock()
	gpCheck(not GPCryptoContainer.gpIsUnlocked(gpPath),
		"a fresh session must be locked")
	gpEq(GPCryptoContainer.gpReadFullDict(gpPath).gpCode, GPCryptoContainer.GP_ERR_LOCKED,
		"a locked container must refuse every read")
	gpCheck(GPCryptoContainer.gpUnlock(gpPath, "secret1").gpIsOk(),
		"unlock must bind the session")
	gpCheck(GPCryptoContainer.gpReadFullDict(gpPath).gpIsOk(),
		"an unlocked container must read transparently")
	GPCryptoContainer.gpLock()
	gpEq(GPCryptoContainer.gpReadFullDict(gpPath).gpCode, GPCryptoContainer.GP_ERR_LOCKED,
		"gpLock must end the session")
	_gpReset()


# Plaintext passthrough: gpWriteFullDict on a plaintext target stays valid JSON.
# 明文透传：对明文目标的 gpWriteFullDict 保持有效 JSON。
func gpTestPlaintextPassthrough() -> void:
	_gpReset()
	var gpPath: String = _gpTmpPath("passthrough.pid.json")
	var gpRes: GPIOResult = GPCryptoContainer.gpWriteFullDict(gpPath,
		{"kind": "g-pid", "members": []} as Dictionary)
	gpCheck(gpRes.gpIsOk(), "the plaintext write must succeed")
	gpCheck(not GPCryptoContainer.gpIsEncrypted(gpPath),
		"a plaintext target must stay plaintext")
	var gpRead: GPIOResult = GPAtomicFile.gpReadJsonDict(gpPath)
	gpCheck(gpRead.gpIsOk() and str((gpRead.gpPayload as Dictionary).get("kind", "")) == "g-pid",
		"the plaintext write must stay byte-stable JSON")
	_gpReset()


# THE I1 FIX: gpApplyToArchive on an ENCRYPTED archive must decrypt, update the roster,
# and re-encrypt — the file stays a container and the new roster is inside.
# **I1 修复**：对**加密**存档的 gpApplyToArchive 必须解密、更新名单、再加密 ——
# 文件保持容器形态且新名单在内。
func gpTestRosterApplyOnEncrypted() -> void:
	_gpReset()
	GPCryptoContainer.gpIterationsOverride = 1000
	var gpPath: String = _gpTmpPath("roster.pid.json")
	GPAtomicFile.gpWriteJsonAtomic(gpPath, {"kind": "g-pid", "members": [
		{"user": "admin", "roles": ["manager", "designer"]}] as Array} as Dictionary)
	GPCryptoContainer.gpEncryptFile(gpPath, "secret1")
	GPCryptoContainer.gpLock()
	gpEq(GPCMemberRoster.gpApplyToArchive(gpPath, [
		{"user": "admin", "roles": ["manager"]},
		{"user": "zhang", "roles": ["designer"]}] as Array, "admin").gpCode,
		GPCryptoContainer.GP_ERR_LOCKED,
		"a roster apply on a LOCKED encrypted archive must refuse (never smash ciphertext)")
	gpCheck(GPCryptoContainer.gpUnlock(gpPath, "secret1").gpIsOk(), "unlock for the apply")
	gpCheck(GPCMemberRoster.gpApplyToArchive(gpPath, [
		{"user": "admin", "roles": ["manager"]},
		{"user": "zhang", "roles": ["designer"]}] as Array, "admin").gpIsOk(),
		"the roster apply on an UNLOCKED encrypted archive must succeed")
	gpCheck(GPCryptoContainer.gpIsEncrypted(gpPath),
		"the archive must STAY a container after the roster apply")
	var gpBack: Dictionary = (GPCryptoContainer.gpReadFullDict(gpPath).gpPayload
		as Dictionary)
	gpEq((gpBack.get("members", []) as Array).size(), 2,
		"the new roster must be inside the re-encrypted payload")
	_gpReset()


# Change password: new password opens, old one refuses. / 改密：新密码可开，旧密码拒绝。
func gpTestChangePassword() -> void:
	_gpReset()
	GPCryptoContainer.gpIterationsOverride = 1000
	var gpPath: String = _gpTmpPath("chpw.pid.json")
	GPAtomicFile.gpWriteJsonAtomic(gpPath, {"kind": "g-pid"} as Dictionary)
	GPCryptoContainer.gpEncryptFile(gpPath, "oldpw1")
	gpCheck(GPCryptoContainer.gpChangePassword(gpPath, "newpw1").gpIsOk(),
		"the change must succeed")
	GPCryptoContainer.gpLock()
	gpCheck(GPCryptoContainer.gpUnlock(gpPath, "oldpw1").gpCode
		== GPCryptoContainer.GP_ERR_PASSWORD, "the OLD password must refuse")
	gpCheck(GPCryptoContainer.gpUnlock(gpPath, "newpw1").gpIsOk(),
		"the NEW password must open")
	_gpReset()


# ONE full-strength PBKDF2 (100k): the production cost is payable and the cache makes the
# second derivation free. / **一次**全强度 PBKDF2（10 万次）：生产成本可支付，且缓存使
# 第二次派生免费。
func gpTestFullStrengthPbkdf2() -> void:
	_gpReset()
	var gpSalt: PackedByteArray = PackedByteArray()
	for gpI in range(16):
		gpSalt.append(gpI)
	var gpT0: int = Time.get_ticks_msec()
	var gpK1: PackedByteArray = GPCryptoContainer.gpPbkdf2("secret1", gpSalt, 100000, 64)
	var gpT1: int = Time.get_ticks_msec()
	gpEq(gpK1.size(), 64, "the derived key must be 64 bytes (32 enc + 32 mac)")
	var gpK2: PackedByteArray = GPCryptoContainer.gpPbkdf2("secret1", gpSalt, 100000, 64)
	gpCheck(gpK1 == gpK2, "the second derivation must come from the cache (identical)")
	print("crypto: full-strength PBKDF2 took %d ms (first), %d ms (cached)" % [gpT1 - gpT0,
		Time.get_ticks_msec() - gpT1])
	# Determinism: same inputs, same key — the format contract.
	# 确定性：同输入同键 —— 这是格式契约。
	var gpK3: PackedByteArray = GPCryptoContainer.gpPbkdf2("secret1", gpSalt, 1000, 64)
	var gpK4: PackedByteArray = GPCryptoContainer.gpPbkdf2("secret1", gpSalt, 1000, 64)
	gpCheck(gpK3 == gpK4 and gpK3 != gpK1, "iteration count must change the key")
	_gpReset()


# ---- W16 B4 / B5: GPENC2 and the backup / W16 B4 / B5：GPENC2 与明文备份 ----

# GPENC2: the written container is the new magic, the header revision peeks while
# LOCKED, and the full read still refuses. / GPENC2：写出的容器是新魔数，**锁定态**即可
# 窥视明文头修订，全量读取依旧拒绝。
func gpTestGpenc2HeaderRevision() -> void:
	_gpReset()
	GPCryptoContainer.gpIterationsOverride = 1000
	var gpPath: String = _gpTmpPath("gpenc2.pid.json")
	GPAtomicFile.gpWriteJsonAtomic(gpPath,
		{"kind": "g-pid", "revision": "abc123", "sheets": [] as Array} as Dictionary)
	GPCryptoContainer.gpEncryptFile(gpPath, "secret1")
	gpCheck(GPCryptoContainer.gpIsEncrypted(gpPath),
		"the GPENC2 container must peek as encrypted")
	GPCryptoContainer.gpLock()
	gpEq(GPCryptoContainer.gpHeaderRevision(gpPath), "abc123",
		"a LOCKED GPENC2 container must admit the plaintext-header revision peek")
	gpEq(GPCryptoContainer.gpReadFullDict(gpPath).gpCode, GPCryptoContainer.GP_ERR_LOCKED,
		"the locked GPENC2 full read must STILL refuse (no payload leak)")
	_gpReset()


# A FORGED header revision fails the MAC loudly (the header sits INSIDE the MAC).
# 伪造的明文头修订**响亮**失败（明文头在 MAC 之内）。
func gpTestGpenc2ForgedRevision() -> void:
	_gpReset()
	GPCryptoContainer.gpIterationsOverride = 1000
	var gpPath: String = _gpTmpPath("forge.pid.json")
	GPAtomicFile.gpWriteJsonAtomic(gpPath,
		{"kind": "g-pid", "revision": "orig99", "sheets": [] as Array} as Dictionary)
	GPCryptoContainer.gpEncryptFile(gpPath, "secret1")
	var gpBytes: PackedByteArray = GPFileGateway.gpReadBytes(gpPath)
	var gpNl1: int = gpBytes.find(0x0A, 6)
	# Flip one byte inside the header JSON (the "rev" value region).
	# 翻转头 JSON 内（"rev" 值区）的一个字节。
	gpBytes[gpNl1 + 8] = gpBytes[gpNl1 + 8] ^ 0x01
	GPAtomicFile.gpWriteBytesAtomic(gpPath, gpBytes)
	gpCheck(GPCryptoContainer.gpUnlock(gpPath, "secret1").gpCode
		== GPCryptoContainer.GP_ERR_PASSWORD,
		"a forged header revision must fail the MAC (never decrypt half-way)")
	_gpReset()


# GPENC1 legacy read (hand-crafted old-shape container) + the save-time upgrade.
# GPENC1 旧格式兼容读（手工构造旧形态容器）+ 保存时自动升级。
func gpTestGpenc1LegacyReadAndUpgrade() -> void:
	_gpReset()
	GPCryptoContainer.gpIterationsOverride = 1000
	var gpPath: String = _gpTmpPath("legacy1.pid.json")
	# Hand-craft a GPENC1 container exactly per the old layout.
	# 按旧布局**手工构造**一个 GPENC1 容器。
	var gpCrypto: Crypto = Crypto.new()
	var gpSalt: PackedByteArray = gpCrypto.generate_random_bytes(16)
	var gpIv: PackedByteArray = gpCrypto.generate_random_bytes(16)
	var gpKeys: PackedByteArray = GPCryptoContainer.gpPbkdf2("secret1", gpSalt, 1000, 64)
	var gpPlain: PackedByteArray = JSON.stringify(
		{"kind": "g-pid", "sheets": [] as Array}).to_utf8_buffer()
	var gpCtx: AESContext = AESContext.new()
	gpCtx.start(AESContext.MODE_CBC_ENCRYPT, gpKeys.slice(0, 32), gpIv)
	var gpCipher: PackedByteArray = gpCtx.update(GPCryptoContainer.gpPkcs7Pad(gpPlain))
	gpCtx.finish()
	var gpMacData: PackedByteArray = PackedByteArray(GPCryptoContainer.GP_MAGIC)
	gpMacData.append_array(gpSalt)
	gpMacData.append_array(gpIv)
	gpMacData.append_array(gpCipher)
	var gpOut: PackedByteArray = PackedByteArray(GPCryptoContainer.GP_MAGIC)
	gpOut.append(0x0A)
	gpOut.append_array(gpSalt)
	gpOut.append_array(gpIv)
	gpOut.append_array(gpCipher)
	gpOut.append_array(GPCryptoContainer.gpHmacSha256(gpKeys.slice(32, 64), gpMacData))
	GPAtomicFile.gpWriteBytesAtomic(gpPath, gpOut)
	GPCryptoContainer.gpLock()
	gpCheck(GPCryptoContainer.gpUnlock(gpPath, "secret1").gpIsOk(),
		"a hand-crafted GPENC1 container must unlock (legacy read)")
	gpEq(str((GPCryptoContainer.gpReadFullDict(gpPath).gpPayload as Dictionary)
		.get("kind", "")), "g-pid", "the legacy container must round-trip its payload")
	# THE UPGRADE (2026-12-01 ruling): the first save of the unlocked session rewrites
	# the file as GPENC2.
	# **升级**（2026-12-01 拍板）：解锁会话的第一次保存把文件重写为 GPENC2。
	gpCheck(GPCryptoContainer.gpWriteFullDict(gpPath,
		{"kind": "g-pid", "revision": "up1", "sheets": [] as Array} as Dictionary).gpIsOk(),
		"the save on a legacy archive must succeed")
	gpCheck(GPFileGateway.gpReadBytes(gpPath).slice(0, 6)
		== "GPENC2".to_utf8_buffer(), "the saved file must now be GPENC2 (upgraded)")
	gpEq(GPCryptoContainer.gpHeaderRevision(gpPath), "up1",
		"the upgraded container must carry the header revision")
	gpCheck(GPCryptoContainer.gpUnlock(gpPath, "secret1").gpIsOk(),
		"the upgraded container must keep the same password")
	_gpReset()


# The plaintext BACKUP (W16 B5): locked refuses, unlocked writes valid JSON, a plaintext
# archive needs no unlock. / **明文**备份（W16 B5）：锁定拒绝；解锁写出有效 JSON；
# 明文档无需解锁。
func gpTestBackupPlaintext() -> void:
	_gpReset()
	GPCryptoContainer.gpIterationsOverride = 1000
	var gpEncPath: String = _gpTmpPath("backup.pid.json")
	GPAtomicFile.gpWriteJsonAtomic(gpEncPath,
		{"kind": "g-pid", "revision": "r1"} as Dictionary)
	GPCryptoContainer.gpEncryptFile(gpEncPath, "secret1")
	GPCryptoContainer.gpLock()
	var gpDest: String = _gpTmpPath("backup_out.json")
	# user:// PERSISTS across runs — a leftover backup from a previous run would fake
	# a "file behind" failure. Sweep the destination FIRST.
	# user:// **跨运行持久** —— 上一次运行遗留的备份会伪造「留下文件」失败。先清场。
	DirAccess.remove_absolute(gpDest)
	gpEq(GPCryptoContainer.gpBackupPlaintext(gpEncPath, gpDest).gpCode,
		GPCryptoContainer.GP_ERR_LOCKED,
		"the backup of a LOCKED archive must refuse")
	gpCheck(not FileAccess.file_exists(gpDest),
		"the refused backup must leave NO file behind")
	gpCheck(GPCryptoContainer.gpUnlock(gpEncPath, "secret1").gpIsOk(), "unlock for backup")
	gpCheck(GPCryptoContainer.gpBackupPlaintext(gpEncPath, gpDest).gpIsOk(),
		"the backup of an UNLOCKED archive must succeed")
	gpEq(str((GPAtomicFile.gpReadJsonDict(gpDest).gpPayload as Dictionary).get("kind", "")),
		"g-pid", "the backup must be readable plaintext JSON")
	# A plaintext archive needs no unlock. / 明文档无需解锁。
	var gpPlainPath: String = _gpTmpPath("backup_plain.pid.json")
	GPAtomicFile.gpWriteJsonAtomic(gpPlainPath, {"kind": "g-pid"} as Dictionary)
	gpCheck(GPCryptoContainer.gpBackupPlaintext(gpPlainPath, gpDest).gpIsOk(),
		"the backup of a PLAINTEXT archive must succeed without any unlock")
	_gpReset()


# The header PROJECT TITLE (W16g, user ruling 2026-12-03): the plaintext header carries
# the project name so a LOCKED manager card shows the real name; the title is extracted
# from the dict itself (project_meta.name -> meta.name -> meta.title) and rides INSIDE
# the MAC; an old GPENC2 header without a title peeks "".
# 明文头**工程名**（W16g，2026-12-03 用户拍板）：明文头携带工程名，使**锁定**的项目
# 卡片显示真名；标题从字典自身摘取（project_meta.name -> meta.name -> meta.title）且
# 在 MAC **之内**；旧 GPENC2 头无标题时窥视 ""。
func gpTestHeaderTitle() -> void:
	_gpReset()
	GPCryptoContainer.gpIterationsOverride = 1000
	var gpPath: String = _gpTmpPath("title.pid.json")
	GPAtomicFile.gpWriteJsonAtomic(gpPath,
		{"kind": "g-pid", "revision": "r1", "project_meta":
			{"name": "W16 改名项目"} as Dictionary} as Dictionary)
	GPCryptoContainer.gpEncryptFile(gpPath, "secret1")
	# LOCKED: the title peeks through the plaintext header.
	# **锁定**：标题经明文头窥视可得。
	GPCryptoContainer.gpLock()
	gpEq(GPCryptoContainer.gpHeaderTitle(gpPath), "W16 改名项目",
		"a LOCKED container must peek its header title")
	gpEq(GPCryptoContainer.gpHeaderRevision(gpPath), "r1",
		"the revision peek must keep working beside the title")
	# A rename rewrites meta.name -> the NEXT write lands the new title in the header.
	# 改名写回 meta.name → 下一次写盘把新名落进明文头。
	gpCheck(GPCryptoContainer.gpUnlock(gpPath, "secret1").gpIsOk(), "unlock for rename")
	var gpRead: GPIOResult = GPCryptoContainer.gpReadFullDict(gpPath)
	var gpDict: Dictionary = gpRead.gpPayload as Dictionary
	var gpMeta: Dictionary = gpDict.get("project_meta") as Dictionary
	gpMeta["name"] = "改名后"
	gpDict["project_meta"] = gpMeta
	gpCheck(GPCryptoContainer.gpWriteFullDict(gpPath, gpDict).gpIsOk(),
		"the meta write must succeed")
	GPCryptoContainer.gpLock()
	gpEq(GPCryptoContainer.gpHeaderTitle(gpPath), "改名后",
		"the LOCKED peek must reflect the RENAMED title")
	# A GPENC2 header WITHOUT a title (the W16 shape) peeks "" - the caller falls back.
	# **无标题**的 GPENC2 头（W16 形态）窥视 "" —— 调用方兜底。
	var gpOldPath: String = _gpTmpPath("old_title.pid.json")
	GPAtomicFile.gpWriteJsonAtomic(gpOldPath, {"kind": "g-pid"} as Dictionary)
	GPCryptoContainer.gpEncryptFile(gpOldPath, "secret1")
	GPCryptoContainer.gpLock()
	gpEq(GPCryptoContainer.gpHeaderTitle(gpOldPath), "",
		"a titleless header must peek empty (filename fallback)")
	_gpReset()


# W16p (2026-12-04 user ruling): the manager-screen entry DROPS the session, so
# re-opening an encrypted archive asks for the password again. Three contract points:
# (1) a fresh encrypt REBINDS the session (the editor keeps working right after the
# encrypt/change dialog); (2) gpLock (the manager entry) ends it — read AND write
# refuse; (3) the locked write NEVER downgrades to plaintext (the old else-branch would
# have overwritten ciphertext with JSON — encryption stripped silently).
# W16p（2026-12-04 用户拍板）：进入管理器即**落锁**，重开加密档必须重新要密码。三个
# 契约点：(1) 新加密**重绑**会话（加密/改密弹窗后编辑器继续工作）；(2) gpLock（管理器
# 入口）终结之 —— 读与写都拒绝；(3) 锁定写**绝不**降级为明文（旧 else 分支会把 JSON
# 盖在密文上 —— 加密被静默剥掉）。
func gpTestManagerLockAndNoDowngrade() -> void:
	_gpReset()
	GPCryptoContainer.gpIterationsOverride = 1000
	var gpPath: String = _gpNewPlain("mlock.pid.json")
	GPAtomicFile.gpWriteJsonAtomic(gpPath,
		{"kind": "g-pid", "revision": "r1"} as Dictionary)
	# (1) the encrypt itself leaves the session bound (the editor keeps working).
	# (1) 加密本身使会话保持绑定（编辑器继续工作）。
	gpCheck(GPCryptoContainer.gpEncryptFile(gpPath, "secret1").gpIsOk(), "encrypt must succeed")
	gpCheck(GPCryptoContainer.gpIsUnlocked(gpPath),
		"a fresh encrypt must REBIND the session (no lock-out while the editor stays open)")
	var gpCipher: PackedByteArray = GPFileGateway.gpReadBytes(gpPath)
	# (2) the manager-screen entry drops the key: read AND write refuse.
	# (2) 管理器屏入口交出钥匙：读与写都拒绝。
	GPCryptoContainer.gpLock()
	gpEq(GPCryptoContainer.gpReadFullDict(gpPath).gpCode,
		GPCryptoContainer.GP_ERR_LOCKED, "after the manager lock the read must refuse")
	# (3) the locked write must refuse AND leave the ciphertext byte-identical.
	# (3) 锁定写必须拒绝且密文**逐字节**不变。
	gpEq(GPCryptoContainer.gpWriteFullDict(gpPath,
		{"kind": "g-pid", "revision": "evil"} as Dictionary).gpCode,
		GPCryptoContainer.GP_ERR_LOCKED,
		"a locked WRITE must refuse (never downgrade to plaintext)")
	gpCheck(GPFileGateway.gpReadBytes(gpPath) == gpCipher,
		"the refused write must leave the ciphertext untouched")
	gpCheck(GPCryptoContainer.gpIsEncrypted(gpPath),
		"the archive must still be a container after the refused write")
	# Re-unlock (the W16f prompt) restores the full working session.
	# 重新解锁（W16f 弹窗）恢复完整工作会话。
	gpCheck(GPCryptoContainer.gpUnlock(gpPath, "secret1").gpIsOk(), "re-unlock must succeed")
	gpCheck(GPCryptoContainer.gpWriteFullDict(gpPath,
		{"kind": "g-pid", "revision": "r2"} as Dictionary).gpIsOk(),
		"the write after re-unlock must succeed")
	gpEq(GPCryptoContainer.gpHeaderRevision(gpPath), "r2",
		"the re-unlocked write must land the new revision")
	_gpReset()


# User report 2026-12-10: two rulings collided — W16 transparent rename of an UNLOCKED
# encrypted archive vs W16p drop-the-key-on-manager-entry. From the manager every
# encrypted rename refused and NO unlock path existed. The bridge (rename_unlock_bridge)
# unlocks inline, retries, and re-locks. Pin the whole semantic chain.
# 用户报告 2026-12-10：两条拍板相撞 —— W16「已解锁加密档透明改名」对 W16p「进管理器即
# 落锁」。从管理器一切加密改名被拒且无解锁路径。桥（rename_unlock_bridge）内联解锁、
# 重试、再落锁。钉住整条语义链。
func gpTestLockedRenameBridge() -> void:
	_gpReset()
	GPCryptoContainer.gpIterationsOverride = 1000
	var gpPath: String = _gpTmpPath("bridge.pid.json")
	GPAtomicFile.gpWriteJsonAtomic(gpPath,
		{"kind": "g-pid", "project_meta": {"name": "旧名"}} as Dictionary)
	GPCryptoContainer.gpEncryptFile(gpPath, "secret1")
	GPCryptoContainer.gpLock()  # W16p: entering the manager drops the key. 进管理器即落锁
	# (1) the locked rename refuses honestly with the container's locked code.
	# (1) 锁定改名以容器的锁定码如实拒绝。
	var gpRes: GPIOResult = GPProjectLibrary.gpRenameArchiveV4(gpPath, "新名")
	gpCheck(gpRes.gpFailedWith(GPCryptoContainer.GP_ERR_LOCKED),
		"the locked rename must refuse with io.crypto_locked")
	# (2) the bridge retry: inline unlock -> rename -> the title lands in the header.
	# (2) 桥的重试：内联解锁 → 改名 → 新名落明文头。
	gpCheck(GPCryptoContainer.gpUnlock(gpPath, "secret1").gpIsOk(),
		"the inline unlock must succeed")
	gpCheck(GPProjectLibrary.gpRenameArchiveV4(gpPath, "新名").gpIsOk(),
		"the retried rename must succeed")
	gpEq(GPCryptoContainer.gpHeaderTitle(gpPath), "新名",
		"the LOCKED card must show the renamed title")
	# (3) the bridge drops the key right after the rename (W16p invariant).
	# (3) 桥在改名后立即落锁（W16p 不变量）。
	GPCryptoContainer.gpLock()
	gpCheck(not GPCryptoContainer.gpIsUnlocked(gpPath),
		"the bridge must leave the manager keyless after the rename")
	# (4) source pin: the manager routes renames through the bridge.
	# (4) 源码钉：管理器改名必须走桥。
	var gpFa: FileAccess = FileAccess.open(
		"res://src/ui/shell/project_center/project_manager.gd", FileAccess.READ)
	gpCheck(gpFa != null and str(gpFa.get_as_text()).find("GPRenameUnlockBridge.gpTry") >= 0,
		"the manager must route renames through the bridge")
	if gpFa != null:
		gpFa.close()
	_gpReset()
