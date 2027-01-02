class_name GPWebMirror
extends RefCounted
# Copyright © 2026 Jonson Wang
# Web user:// persistence mirror (2027-01-02): Godot's web runtime mounts user:// as plain
# IDBFS WITHOUT autoPersist — writes live in in-memory MEMFS and reach IndexedDB only at a
# GRACEFUL quit (GodotFS.deinit; probe-pinned in the 4.7 export template). A refresh or a
# closed tab therefore loses every write. This io file mirrors the small set of user://
# files into localStorage (per-origin, survives refresh) and restores them at boot BEFORE
# anything reads. Size policy: per-file cap; oversized archives are skipped honestly —
# the FS Access handle / download remain the real-disk delivery channels.
# Web user:// 持久化镜像（2027-01-02）：Godot Web 运行时以**空参数**挂载 user:// 的
# IDBFS（无 autoPersist）—— 写入只留内存 MEMFS，仅**优雅退出**时才同步进 IndexedDB
#（GodotFS.deinit；已在 4.7 导出模板探针实锤）。刷新 / 关闭标签页即全部丢失。本 io 文件
# 把 user:// 的小集合镜像进 localStorage（按站点持久、刷新存活），并在启动时于任何读取
# **之前**恢复。体量策略：单文件上限，超限如实跳过 —— FS Access 句柄 / 下载仍是真实
# 磁盘的交付通道。
# Coding rule: every variable declares its type explicitly. / 编码规范：所有变量显式声明类型。

# localStorage key prefix; mirrors are keyed by the bare file name. / localStorage 键前缀；镜像以裸文件名为键。
const GP_PREFIX: String = "gpid_fs_"
# Per-file mirror cap (localStorage quota is ~5 MB per origin). / 单文件镜像上限（localStorage 每站点配额约 5 MB）。
const GP_MAX_BYTES: int = 3145728

# ES5 helpers (eval'd in the GLOBAL context — no closures reachable, hence string params).
# base64's alphabet is quote-safe so the payload rides the template directly; keys are
# GDScript-sanitized (quotes stripped) before substitution.
# ES5 助手（在**全局**上下文求值 —— 闭包不可达，故用字符串参数）。base64 字母表对引号
# 安全，载荷可直接进模板；键在替换前经 GDScript 侧清洗（剥引号）。
const GP_LS_NAMES: String = "(function(){try{var o=[];for(var i=0;i<localStorage.length;i++){var k=localStorage.key(i);if(k.indexOf('gpid_fs_')===0)o.push(k.substring(8));}return JSON.stringify(o);}catch(e){return '[]';}})()"
const GP_LS_GET: String = "(function(){try{return localStorage.getItem('__KEY__')||'';}catch(e){return '';}})()"
const GP_LS_SET: String = "(function(){try{localStorage.setItem('__KEY__','__B64__');return 'ok';}catch(e){return 'err';}})()"
const GP_LS_DEL: String = "(function(){try{localStorage.removeItem('__KEY__');}catch(e){}return 'ok';})()"


# True when the mirror is usable (web platform + localStorage reachable). / 镜像可用时为真（Web 平台 + localStorage 可达）。
static func gpAvailable() -> bool:
	if not GPWebTransfer.gpIsWeb():
		return false
	return bool(JavaScriptBridge.eval("typeof localStorage === 'object'", true))


# Restore every mirrored file into user://. A MISSING counterpart is always restored
# (a fresh session's MEMFS is empty, so this IS the continuity). For an EXISTING
# *.pid.json archive the two last_saved_at headers decide (2027-01-02 remote report):
# IndexedDB only receives writes at a graceful quit, so its copy can be DAYS older than
# the mirror (tab-close saves) — the stale IDB copy must not shadow the newer mirror,
# or the user's work vanishes on every refresh ("cannot save" report). Returns the
# restored count.
# 恢复所有镜像文件进 user://。user:// 侧**缺失**的照常恢复（新会话 MEMFS 为空，恢复即
# 延续性）。对**已存在**的 *.pid.json 存档由双方 last_saved_at 头部裁决（2027-01-02 远端
# 报告）：IndexedDB 只在优雅退出时收写，其副本可能比镜像（关标签页前的保存）**旧数日**
# —— 陈旧 IDB 副本不得压住较新镜像，否则用户工作每次刷新即消失（「无法保存」报告）。
# 返回恢复数。
static func gpRestoreAll() -> int:
	if not gpAvailable():
		return 0
	var gpRestored: int = 0
	for gpName: String in _gpNames():
		var gpPath: String = "user://" + gpName
		var gpB64: String = str(JavaScriptBridge.eval(
			GP_LS_GET.replace("__KEY__", _gpKey(gpName)), true))
		var gpBytes := Marshalls.base64_to_raw(gpB64)
		if gpBytes.is_empty():
			continue
		if FileAccess.file_exists(gpPath):
			# Precedence check only applies to project archives (they carry last_saved_at);
			# other mirrored files (settings / recents) keep the historical skip.
			# 优先级裁决只适用于工程存档（携带 last_saved_at）；其余镜像文件
			#（设置 / 最近列表）沿用历史跳过行为。
			if not gpName.ends_with(GPProjectLibrary.GP_ARCHIVE_SUFFIX):
				continue
			var gpDiskAt: String = _gpSavedAtOf(_gpReadText(gpPath))
			var gpMirrorAt: String = _gpSavedAtOf(gpBytes.get_string_from_utf8())
			if gpDiskAt != "" and gpDiskAt >= gpMirrorAt:
				continue # disk is current or newer / 盘上是最新或更新
			print("[G-PID] web mirror overwrite: disk saved_at=", gpDiskAt,
				" mirror saved_at=", gpMirrorAt, " file=", gpName)
		if GPAtomicFile.gpWriteBytesAtomic(gpPath, gpBytes).gpIsOk():
			gpRestored += 1
			print("[G-PID] web mirror restored ", gpName)
	return gpRestored


# The archive's last_saved_at header ("" when absent / unparsable). ISO strings compare
# lexicographically. / 存档的 last_saved_at 头部（缺失 / 不可解析为空串）。ISO 串可字典序比较。
static func _gpSavedAtOf(gpText: String) -> String:
	if gpText.is_empty():
		return ""
	var gpParsed: Variant = JSON.parse_string(gpText)
	if not (gpParsed is Dictionary):
		return ""
	return str((gpParsed as Dictionary).get("last_saved_at", ""))


# Whole-file text read; "" on any failure. / 整文件文本读取；任何失败返回空串。
static func _gpReadText(gpPath: String) -> String:
	var gpF := FileAccess.open(gpPath, FileAccess.READ)
	if gpF == null:
		return ""
	return gpF.get_as_text()


# Mirror one user:// file out. Returns "" off-web / unreadable, "large" over the cap,
# else the JS result ("ok" / "err" — quota). / 把一个 user:// 文件镜像出去。非 Web 或
# 不可读返回 ""，超限返回 "large"，其余为 JS 结果（"ok" / "err" —— 配额）。
static func gpMirrorFile(gpPath: String) -> String:
	if not gpAvailable():
		return ""
	var gpF := FileAccess.open(gpPath, FileAccess.READ)
	if gpF == null:
		return ""
	var gpBytes := gpF.get_buffer(gpF.get_length())
	if gpBytes.size() > GP_MAX_BYTES:
		return "large"
	var gpB64: String = Marshalls.raw_to_base64(gpBytes)
	return str(JavaScriptBridge.eval(GP_LS_SET
		.replace("__KEY__", _gpKey(gpPath.get_file()))
		.replace("__B64__", gpB64), true))


# Drop one mirror so a deleted project does not resurrect on the next boot. / 删除一份镜像，使被删工程不会在下次启动时复活。
static func gpDropFile(gpPath: String) -> void:
	if gpAvailable():
		JavaScriptBridge.eval(GP_LS_DEL.replace("__KEY__", _gpKey(gpPath.get_file())), true)


# The small always-alive set (settings + recents); called from Settings.gpSave. / 常青小集合（设置 + 最近列表）；由 Settings.gpSave 调用。
static func gpMirrorSettingsFiles() -> void:
	gpMirrorFile("user://settings.cfg")
	gpMirrorFile("user://recent_projects.json")


# localStorage key: quote/backslash stripped so the JS single-quote literal stays safe.
# localStorage 键：剥引号与反斜杠，保证 JS 单引号字面量安全。
static func _gpKey(gpName: String) -> String:
	return GP_PREFIX + gpName.replace("'", "").replace("\\", "")


# All mirrored names (bare file names, mirror order = storage order). / 全部镜像名（裸文件名，顺序＝存储顺序）。
static func _gpNames() -> PackedStringArray:
	var gpRaw: String = str(JavaScriptBridge.eval(GP_LS_NAMES, true))
	var gpParsed: Variant = JSON.parse_string(gpRaw)
	var gpOut := PackedStringArray()
	if gpParsed is Array:
		for gpItem: Variant in gpParsed as Array:
			gpOut.append(str(gpItem))
	return gpOut
