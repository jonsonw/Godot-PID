class_name GPRenameUnlockBridge
extends RefCounted
# Copyright © 2026 Jonson Wang
#
# Manager-side rename for LOCKED encrypted archives (user report 2026-12-10: "encrypted
# projects cannot be renamed again"). Two user rulings collided: W16 made an UNLOCKED
# encrypted archive rename transparently, but W16p (2026-12-04) DROPS the container
# session on entering the manager — so from the manager every encrypted rename refused
# with io.crypto_locked and NO unlock path existed (the in-editor dialog needs a loaded
# archive; opening one re-locks on exit). A deadlock. This bridge asks for the password
# INLINE (GPUnlockDialog), retries the rename, then immediately RE-LOCKS so the manager
# keeps holding no key (W16p invariant preserved).
# 管理器侧「锁定加密档」改名桥（2026-12-10 用户报告：加密后无法再改工程名）。两条拍板相撞：
# W16 使**已解锁**加密档透明改名，W16p（2026-12-04）进管理器即**落锁** —— 于是管理器里
# 一切加密改名都被 io.crypto_locked 拒绝且无解锁路径（编辑器内弹窗依赖已载入存档；打开
# 工程退出时又落锁）。死锁。本桥内联索取密码（GPUnlockDialog）、重试改名、随即**再落锁**，
# 使管理器始终不持钥匙（W16p 不变量保持）。
#
# ADR-48 window laws live in GPUnlockDialog; R7: static method binds, no lambda captures.
# ADR-48 弹窗准则由 GPUnlockDialog 承担；R7：静态方法绑定，零 lambda 捕获。


# Try the rename; on io.crypto_locked hand the password prompt and retry.
# 先试改名；撞 io.crypto_locked 即弹密码框并重试。
static func gpTry(gpLabel: Label, gpParent: Node, gpPath: String, gpName: String,
		gpAfter: Callable) -> void:
	var gpRes: GPIOResult = GPProjectLibrary.gpRenameArchiveV4(gpPath, gpName)
	if gpRes.gpFailedWith(GPCryptoContainer.GP_ERR_LOCKED):
		GPUnlockDialog.gpOpen(gpParent, gpPath,
			_gpRetry.bind(gpLabel, gpPath, gpName, gpAfter))
		return
	_gpReport(gpLabel, gpRes)
	if gpRes.gpIsOk():
		gpAfter.call()


# Post-unlock retry: rename, then DROP the key at once (the manager never holds it).
# 解锁后的重试：改名后**立即**落锁（管理器绝不持钥匙）。
static func _gpRetry(gpLabel: Label, gpPath: String, gpName: String,
		gpAfter: Callable) -> void:
	var gpRes: GPIOResult = GPProjectLibrary.gpRenameArchiveV4(gpPath, gpName)
	GPCryptoContainer.gpLock()
	_gpReport(gpLabel, gpRes)
	if gpRes.gpIsOk():
		gpAfter.call()


# Present the result honestly (message key + path detail, as before).
# 如实呈现结果（消息键 + 路径细节，与原先一致）。
static func _gpReport(gpLabel: Label, gpRes: GPIOResult) -> void:
	gpLabel.text = gpRes.gpText(I18n.gpTr)
