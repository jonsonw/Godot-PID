class_name GPCheckArchivePassword
extends SceneTree
# Copyright © 2026 Jonson Wang
#
# CLI diagnostic: MAC-verify CANDIDATE passwords against ONE encrypted archive WITHOUT
# writing anything. MAC verification has no lockout and the file is never touched, so
# wrong guesses are free — this answers "which password did I use for THIS archive?"
# offline. Usage (from a Terminal):
#   Godot --headless --path <repo> --script tools/check_archive_password.gd -- <archive.pid.json> <pw1> [pw2 ...]
# CLI 诊断：对**一个**加密存档 MAC 验签**候选**密码，绝不写任何东西。MAC 验签无锁定、
# 文件原样不动，故猜错零代价 —— 离线回答「这个存档用的是哪把密码」。用法（本地终端）：
#   Godot --headless --path <仓库> --script tools/check_archive_password.gd -- <存档.pid.json> <密码1> [密码2 ...]


func _init() -> void:
	var gpArgs: PackedStringArray = OS.get_cmdline_user_args()
	if gpArgs.size() < 2:
		print("usage: -- <archive> <pw1> [pw2 ...] / 用法：-- <存档> <密码1> [密码2 ...]")
		quit(1)
		return
	var gpPath: String = gpArgs[0]
	if not GPCryptoContainer.gpIsEncrypted(gpPath):
		print("NOT a GPENC container: %s / 非加密容器：%s" % [gpPath, gpPath])
		quit(1)
		return
	for gpI in range(1, gpArgs.size()):
		var gpPw: String = gpArgs[gpI]
		var gpRes: GPIOResult = GPCryptoContainer.gpUnlock(gpPath, gpPw)
		if gpRes.gpIsOk():
			# Do NOT keep the verified password in the session statics of this process —
			# unlock bound it; drop it so this tool stays a pure read-only oracle.
			# 不把验中的密码留在本进程的会话静态里 —— unlock 已绑定；随手清除，
			# 使本工具保持纯只读判别器。
			GPCryptoContainer.gpLock()
			print("MATCH  #%d / 第 %d 个候选密码正确" % [gpI, gpI])
			quit(0)
			return
		print("no     #%d / 第 %d 个候选不匹配" % [gpI, gpI])
	print("none of the candidates verified / 所有候选均未验中")
	quit(2)
