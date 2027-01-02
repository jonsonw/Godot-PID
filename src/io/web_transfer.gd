class_name GPWebTransfer
extends RefCounted
# Copyright © 2026 Jonson Wang
# Web 平台文件通道：浏览器沙箱不允许 Web 应用直接读写真实磁盘，本文件是唯一的桥。
# - 读取：隐藏 <input type="file"> → FileReader 读成 base64 → 回引擎解码 → 原子写入
#   user://（IndexedDB），随后复用既有的 path-based 打开/导入管线（零解析代码重复）。
# - 写出：download_buffer 触发浏览器下载（保存另存、单文件导出共用）。
# Web file channel: browser sandboxes forbid direct disk IO for web apps; this io file is the
# only bridge. Reads: hidden <input type="file"> → base64 via FileReader → decoded in-engine →
# atomic write into user:// (IndexedDB), then the existing path-based open/import pipeline runs
# unchanged. Writes: download_buffer triggers a browser download (save-as and one-file exports).
# 注意 / Notes：
# - 仅 Web 生效；桌面所有入口都被 gpIsWeb() 闸住，行为零变化。
#   Web-only; every desktop entry is gated by gpIsWeb() so desktop behaviour is untouched.
# - ui 层不得直接触碰 JavaScriptObject（S2 窄宿主钉）——桥接细节全部封在本文件。
#   The ui layer must never touch JavaScriptObject (S2 narrow-host pin) — bridging stays here.

# Staged successfully: a user:// path now holds the picked bytes, ready for the pipeline.
# 暂存成功：user:// 路径已持有所选字节，可直接进既有管线。
signal gpStaged(gpPath: String)
# Picker failed or the user cancelled; gpReason is a short machine tag, not i18n.
# 选择器失败或用户取消；gpReason 为短机器标签，不作 i18n。
signal gpPickFailed(gpReason: String)

# Where picked files are staged before the path-based pipeline takes over.
# 所选文件进入既有管线前的暂存目录。
const GP_STAGE_DIR: String = "user://"

# Fallback name when the picked name sanitizes to nothing.
# 所选文件名清洗后为空时的兜底名。
const GP_FALLBACK_NAME: String = "unnamed.pid.json"

# JS injected per pick: a fresh hidden input, name+base64 delivered in ONE payload string
# ("name|b64") so no second window-property round trip is needed. ES5 syntax on purpose.
# 每次选择注入的 JS：新建隐藏 input，文件名与 base64 合在**一个**载荷串（"name|b64"）里
# 送达，省去第二次 window 属性往返。刻意使用 ES5 语法。
const GP_PICK_JS: String = """
(function() {
	try {
		if (window.__gpPickInput && window.__gpPickInput.parentNode) {
			window.__gpPickInput.parentNode.removeChild(window.__gpPickInput);
		}
		var input = document.createElement('input');
		input.type = 'file';
		input.accept = '__ACCEPT__';
		input.style.display = 'none';
		input.addEventListener('change', function() {
			var f = input.files && input.files[0];
			if (!f) { window.__gpFileFailed('no_file'); return; }
			var reader = new FileReader();
			reader.onload = function() {
				var s = String(reader.result);
				window.__gpFileLoaded(f.name + '|' + s.substring(s.indexOf(',') + 1));
			};
			reader.onerror = function() { window.__gpFileFailed('read_error'); };
			reader.readAsDataURL(f);
		});
		input.addEventListener('cancel', function() { window.__gpFileFailed('cancelled'); });
		document.body.appendChild(input);
		window.__gpPickInput = input;
		input.click();
	} catch (e) {
		window.__gpFileFailed('exception');
	}
})()
"""

# MIME table for downloads; anything unlisted falls back to octet-stream (browsers handle it).
# 下载用的 MIME 表；未列出的回落 octet-stream（浏览器自行处理）。
const GP_MIMES: Dictionary = {
	".json": "application/json",
	".pdf": "application/pdf",
	".svg": "image/svg+xml",
	".xml": "application/xml",
	".dxf": "application/dxf",
}


# Callback objects returned by create_callback have NO GDScript-visible type name (the docs'
# "Callback" is prose, not a parseable class) — hence Variant, never left null while a pick
# is in flight. 回调对象无 GDScript 可见类型名（文档里的 "Callback" 是叙述名，不可解析）
# —— 故用 Variant；选择进行中永不置 null。
var _gpDataCb: Variant = null
var _gpFailCb: Variant = null


# True only on the web platform; every entry point is gated by this.
# 仅 Web 平台为真；所有入口都被它闸住。
static func gpIsWeb() -> bool:
	return OS.has_feature("web")


# Trigger a browser download of raw bytes. Returns false (no-op) off-web or on bad input.
# 以原始字节触发浏览器下载。非 Web 或输入非法时返回 false（不动）。
static func gpDownloadBytes(gpName: String, gpBytes: PackedByteArray) -> bool:
	if not gpIsWeb() or gpName.is_empty() or gpBytes.is_empty():
		return false
	JavaScriptBridge.download_buffer(gpBytes, gpName, gpMimeFor(gpName))
	return true


# Download a file that already exists under user:// (typical: right after a save/export).
# 下载一个已存在于 user:// 的文件（典型场景：保存/导出刚完成之后）。
static func gpDownloadStaged(gpPath: String) -> bool:
	if not gpIsWeb() or not FileAccess.file_exists(gpPath):
		return false
	var gpF := FileAccess.open(gpPath, FileAccess.READ)
	if gpF == null:
		return false
	return gpDownloadBytes(gpPath.get_file(), gpF.get_buffer(gpF.get_length()))


# MIME lookup by extension (leading dot required in the key).
# 按扩展名查 MIME（键须带前导点）。
static func gpMimeFor(gpName: String) -> String:
	# get_extension() returns WITHOUT the leading dot; the table keys carry it.
	# get_extension() 返回值不带前导点；表键带点。
	return GP_MIMES.get("." + gpName.get_extension(), "application/octet-stream")


# Collapse a web file-dialog result to its user:// spelling: on web the dialog returns the
# IDBFS mount path (/home/web_user/...), which IS user:// — normalize so every writer keeps
# one spelling. Non-web input (and already-normalized user:// paths) pass through untouched.
# 把 Web 文件对话框的结果收敛为 user:// 拼写：Web 上对话框返回的是 IDBFS 挂载路径
#（/home/web_user/...），它就是 user:// —— 归一化后所有写方只认一种拼写。非 Web 输入
#（以及已是 user:// 拼写的路径）原样通过。
static func gpToStagedPath(gpPath: String) -> String:
	if not gpIsWeb() or not gpPath.begins_with("/home/web_user/"):
		return gpPath
	return GP_STAGE_DIR + gpPath.get_file()


# Sanitize a browser-provided file name: strip path tricks and reserved characters,
# keep CJK and dots (extension must survive — downstream routing keys on it).
# 清洗浏览器提供的文件名：剥掉路径花招与保留字符，保留中文与点号（扩展名必须存活
# —— 下游分发以它为键）。
static func gpSanitizeName(gpName: String) -> String:
	var gpBase: String = gpName.replace("\\", "/").get_file()
	for gpCh: String in ["/", ":", "*", "?", "\"", "<", ">", "|", "\n", "\r", "\t"]:
		gpBase = gpBase.replace(gpCh, "_")
	if gpBase.strip_edges() == "":
		return GP_FALLBACK_NAME
	return gpBase


# Normalize a web archive name to the *.pid.json canonical spelling: "x" -> "x.pid.json",
# "x.json" -> "x.pid.json"; already-canonical names pass through. WHY: the save funnel
# enforces the suffix via gpEnsurePidExt (which APPENDS), so a creation at "user://x.json"
# and a save at "user://x.json.pid.json" DIVERGED — the drawing landed in the sibling file
# while the resume key kept pointing at the empty creation stub (2027-01-02 loss report).
# Web-only callers; desktop real-disk names are never routed through here.
# 把 Web 存档名归一到 *.pid.json 规范拼写："x" -> "x.pid.json"，"x.json" -> "x.pid.json"；
# 已规范名称原样通过。为何存在：保存漏斗经 gpEnsurePidExt（**追加**式）强制后缀，于是
# 创建落在 "user://x.json"、保存却写到 "user://x.json.pid.json" —— **分叉**：图纸进了
# 兄弟文件，续开键仍指向创建时刻的空壳（2027-01-02 丢失报告）。仅 Web 调用；桌面真实
# 磁盘文件名不经此路。
static func gpNormalizeArchiveName(gpName: String) -> String:
	if gpName.ends_with(GPProjectLibrary.GP_ARCHIVE_SUFFIX):
		return gpName
	if gpName.ends_with(".json"):
		return gpName.trim_suffix(".json") + GPProjectLibrary.GP_ARCHIVE_SUFFIX
	return gpName + GPProjectLibrary.GP_ARCHIVE_SUFFIX


# Open the browser file picker; on success stage the bytes under user:// and emit gpStaged.
# 打开浏览器文件选择器；成功则把字节暂存到 user:// 并发出 gpStaged。
func gpPickAndStage(gpExts: PackedStringArray) -> void:
	if not gpIsWeb():
		gpPickFailed.emit("not_web")
		return
	var gpAccepts: PackedStringArray = gpExts
	if gpAccepts.is_empty():
		gpAccepts = PackedStringArray([".pid.json"])
	# Instance-bound callables: create_callback requires a live reference; keep both members.
	# 实例绑定 Callable：create_callback 需要存活引用；两个成员都长期持有。
	_gpDataCb = JavaScriptBridge.create_callback(_gpOnFileData)
	_gpFailCb = JavaScriptBridge.create_callback(_gpOnPickFail)
	var gpWin: JavaScriptObject = JavaScriptBridge.get_interface("window")
	gpWin.__gpFileLoaded = _gpDataCb
	gpWin.__gpFileFailed = _gpFailCb
	var gpJs: String = GP_PICK_JS.replace("__ACCEPT__", ",".join(gpAccepts))
	JavaScriptBridge.eval(gpJs, true)


# Callback from JS: payload is "name|base64". Stage one file, announce. / JS 回调：载荷为
# "name|base64"。暂存单文件后广播。
func _gpOnFileData(gpArgs: Array) -> void:
	var gpRaw: String = str(gpArgs[0] if gpArgs.size() > 0 else "")
	var gpPipe: int = gpRaw.find("|")
	if gpPipe <= 0:
		gpPickFailed.emit("bad_payload")
		return
	var gpPath: String = _gpStageOne(gpRaw.substr(0, gpPipe), gpRaw.substr(gpPipe + 1))
	if gpPath == "":
		gpPickFailed.emit("stage_failed")
		return
	gpStaged.emit(gpPath)


# Shared staging tail (single + multi picks): sanitize, decode, atomic write under user://.
# Returns "" on any failure (the caller turns that into its own honest failure signal).
# 暂存公共尾段（单选与多选共用）：清洗、解码、原子写入 user://。任一失败返回 ""（由调用方
# 转化为各自的诚实失败信号）。
func _gpStageOne(gpName: String, gpB64: String) -> String:
	var gpClean: String = gpSanitizeName(gpName)
	var gpBytes := Marshalls.base64_to_raw(gpB64)
	if gpBytes.is_empty():
		return ""
	var gpPath: String = GP_STAGE_DIR + gpClean
	var gpRes: GPIOResult = GPAtomicFile.gpWriteBytesAtomic(gpPath, gpBytes)
	if not gpRes.gpIsOk():
		return ""
	GPWebMirror.gpMirrorFile(gpPath) # staged picks must survive a refresh too. / 暂存文件同样须在刷新后存活。
	return gpPath


# Callback from JS: cancel / read error / exception.
# JS 回调：取消 / 读取错误 / 异常。
func _gpOnPickFail(gpArgs: Array) -> void:
	gpPickFailed.emit(str(gpArgs[0]) if gpArgs.size() > 0 else "unknown")


# ---------------------------------------------------------------------------
# Multi-pick + File System Access API / 多选与文件系统访问 API
# The browser file picker is the ONLY read window onto the real disk; the FS Access API
# (Chromium) is the ONLY write window — a native save panel writing the REAL local file.
# 浏览器文件选择器是通向真实磁盘的唯一读窗口；FS Access API（Chromium）是唯一写窗口
# —— 原生保存面板，写的是**真实本地文件**。
# ---------------------------------------------------------------------------

# Multi-file staged: every picked file now lives under user:// (order preserved).
# 多文件暂存完成：每个所选文件都已落 user://（顺序保持）。
signal gpStagedMany(gpPaths: PackedStringArray)
# FS Access: the native save panel accepted a handle (gpName = the actual final name).
# FS Access：原生保存面板返回了句柄（gpName = 用户最终确认的文件名）。
signal gpFsOpened(gpName: String)
# FS Access: bytes reached the real local file. / FS Access：字节已写到真实本地文件。
signal gpFsWritten
# FS Access failed: cancelled / unsupported / denied / no_handle / read_error / write_error.
# FS Access 失败：cancelled / unsupported / denied / no_handle / read_error / write_error。
signal gpFsSaveFailed(gpReason: String)

# Multi-pick JS: like GP_PICK_JS but `multiple`, files read in parallel and delivered in ONE
# payload joined by U+0001 (a control char that cannot appear in real names). ES5 on purpose.
# 多选 JS：与 GP_PICK_JS 同式但 `multiple`，并行读取后用 U+0001（真实文件名不可能出现的
# 控制字符）拼接为**一个**载荷送达。刻意使用 ES5 语法。
const GP_MULTI_PICK_JS: String = """
(function() {
	try {
		if (window.__gpPickInput && window.__gpPickInput.parentNode) {
			window.__gpPickInput.parentNode.removeChild(window.__gpPickInput);
		}
		var input = document.createElement('input');
		input.type = 'file';
		input.accept = '__ACCEPT__';
		input.multiple = true;
		input.style.display = 'none';
		input.addEventListener('change', function() {
			var files = Array.prototype.slice.call(input.files || []);
			if (!files.length) { window.__gpFileFailed('no_file'); return; }
			var parts = [];
			var left = files.length;
			files.forEach(function(f) {
				var reader = new FileReader();
				reader.onload = function() {
					var s = String(reader.result);
					parts.push(f.name + '|' + s.substring(s.indexOf(',') + 1));
					left--;
					if (left === 0) window.__gpFileMulti(parts.join(String.fromCharCode(1)));
				};
				reader.onerror = function() {
					left--;
					if (left === 0) window.__gpFileFailed('read_error');
				};
				reader.readAsDataURL(f);
			});
		});
		input.addEventListener('cancel', function() { window.__gpFileFailed('cancelled'); });
		document.body.appendChild(input);
		window.__gpPickInput = input;
		input.click();
	} catch (e) {
		window.__gpFileFailed('exception');
	}
})()
"""

# FS Access pick JS: the native save panel; the handle stays in a window global so ANY
# GPWebTransfer instance (project manager create, editor save) can stream bytes to it later.
# FS Access 选择 JS：原生保存面板；句柄存 window 全局，使**任意** GPWebTransfer 实例
#（管理器创建、编辑器保存）随后都能向它流式写入字节。
const GP_FS_PICK_JS: String = """
(function() {
	try {
		if (!window.showSaveFilePicker) { window.__gpFsFail('unsupported'); return; }
		window.showSaveFilePicker({
			suggestedName: '__NAME__',
			types: [{ description: 'G-PID', accept: { '__MIME__': ['__EXT__'] } }]
		}).then(function(h) {
			window.__gpSaveHandle = h;
			window.__gpSaveExt = '__EXT__';
			window.__gpFsDone('opened');
		}).catch(function(e) {
			window.__gpFsFail(e && e.name === 'AbortError' ? 'cancelled' : 'denied');
		});
	} catch (e) {
		window.__gpFsFail('exception');
	}
})()
"""

# FS Access write JS: base64 rides in a window global (eval keeps the JS small), decoded
# via atob and streamed through createWritable -> write -> close.
# FS Access 写入 JS：base64 走 window 全局（保持 eval 的 JS 很小），经 atob 解码后由
# createWritable -> write -> close 流式落盘。
const GP_FS_WRITE_JS: String = """
(function() {
	try {
		var h = window.__gpSaveHandle;
		if (!h) { window.__gpFsFail('no_handle'); return; }
		var b64 = window.__gpSaveB64 || '';
		window.__gpSaveB64 = '';
		var bin = atob(b64);
		var buf = new Uint8Array(bin.length);
		for (var i = 0; i < bin.length; i++) buf[i] = bin.charCodeAt(i);
		h.createWritable().then(function(w) {
			return w.write(buf).then(function() { return w.close(); });
		}).then(function() {
			window.__gpFsDone('written');
		}).catch(function() {
			window.__gpFsFail('write_error');
		});
	} catch (e) {
		window.__gpFsFail('exception');
	}
})()
"""

var _gpMultiCb: Variant = null
var _gpFsDoneCb: Variant = null
var _gpFsFailCb: Variant = null


# True when the Chromium-only FS Access API is present (Safari/Firefox: false).
# 仅当 Chromium 系的 FS Access API 存在时为真（Safari/Firefox 为 false）。
static func gpFsSaveAvailable() -> bool:
	if not gpIsWeb():
		return false
	return bool(JavaScriptBridge.eval("typeof window.showSaveFilePicker === 'function'", true))


# True while a save handle from an earlier gpFsPickAndCreate is still alive (session-scoped).
# 此前 gpFsPickAndCreate 取得的保存句柄仍存活时为真（会话级）。
static func gpFsHandleActive() -> bool:
	return gpIsWeb() and bool(JavaScriptBridge.eval("!!window.__gpSaveHandle", true))


# The extension the live handle was created for ("" when none) — routing guard so a
# .pid.json handle never receives PDF/DXF export bytes.
# 现存句柄对应的扩展名（无则空串）—— 路由护栏：.pid.json 句柄绝不接收 PDF/DXF 导出字节。
static func gpFsHandleExt() -> String:
	return str(JavaScriptBridge.eval("window.__gpSaveExt || ''", true))


# Delivery triage for a staged user:// file: "local" (stream through the live matching
# handle), "download" (browser download), "" (nothing deliverable off-web / missing file).
# 暂存文件的交付分诊："local"（经存活的匹配句柄流式写本地）、"download"（浏览器下载）、
# ""（非 Web 或文件缺失，无可交付）。
static func gpDeliveryMode(gpPath: String) -> String:
	if not gpIsWeb() or not FileAccess.file_exists(gpPath):
		return ""
	if gpFsHandleActive() and ("." + gpPath.get_extension()) == gpFsHandleExt():
		return "local"
	return "download"


# Open the browser MULTI-file picker; stage every pick under user:// and emit gpStagedMany.
# 打开浏览器**多选**选择器；每个所选文件暂存到 user:// 后发出 gpStagedMany。
func gpPickMultiAndStage(gpExts: PackedStringArray) -> void:
	if not gpIsWeb():
		gpPickFailed.emit("not_web")
		return
	var gpAccepts: PackedStringArray = gpExts
	if gpAccepts.is_empty():
		gpAccepts = PackedStringArray([".json", ".svg", ".dxf"])
	_gpMultiCb = JavaScriptBridge.create_callback(_gpOnFilesMulti)
	_gpFailCb = JavaScriptBridge.create_callback(_gpOnPickFail)
	var gpWin: JavaScriptObject = JavaScriptBridge.get_interface("window")
	gpWin.__gpFileMulti = _gpMultiCb
	gpWin.__gpFileFailed = _gpFailCb
	JavaScriptBridge.eval(GP_MULTI_PICK_JS.replace("__ACCEPT__", ",".join(gpAccepts)), true)


# Open the native save panel (FS Access) and keep the handle for this session's writes.
# 打开原生保存面板（FS Access）并留存句柄供本会话后续写入。
func gpFsPickAndCreate(gpSuggestedName: String, gpExt: String) -> void:
	if not gpIsWeb() or not gpFsSaveAvailable():
		gpFsSaveFailed.emit("unsupported")
		return
	_gpFsDoneCb = JavaScriptBridge.create_callback(_gpFsOnDone)
	_gpFsFailCb = JavaScriptBridge.create_callback(_gpFsOnFail)
	var gpWin: JavaScriptObject = JavaScriptBridge.get_interface("window")
	gpWin.__gpFsDone = _gpFsDoneCb
	gpWin.__gpFsFail = _gpFsFailCb
	var gpJs: String = GP_FS_PICK_JS.replace("__NAME__", gpSuggestedName) \
		.replace("__MIME__", gpMimeFor("f" + gpExt)).replace("__EXT__", gpExt)
	JavaScriptBridge.eval(gpJs, true)


# Stream a staged user:// file's bytes into the live handle (async; result via signals).
# 把暂存文件的字节流经存活句柄写本地（异步；结果经信号返回）。
func gpFsWriteStaged(gpPath: String) -> void:
	if not gpIsWeb():
		gpFsSaveFailed.emit("not_web")
		return
	var gpF := FileAccess.open(gpPath, FileAccess.READ)
	if gpF == null:
		gpFsSaveFailed.emit("read_error")
		return
	if _gpFsDoneCb == null:
		_gpFsDoneCb = JavaScriptBridge.create_callback(_gpFsOnDone)
		_gpFsFailCb = JavaScriptBridge.create_callback(_gpFsOnFail)
	var gpWin: JavaScriptObject = JavaScriptBridge.get_interface("window")
	gpWin.__gpFsDone = _gpFsDoneCb
	gpWin.__gpFsFail = _gpFsFailCb
	gpWin.__gpSaveB64 = Marshalls.raw_to_base64(gpF.get_buffer(gpF.get_length()))
	JavaScriptBridge.eval(GP_FS_WRITE_JS, true)


# Instance convenience: triage gpPath, then deliver by mode ("local" completes via signals).
# 实例便捷式：先分诊 gpPath，再按模式交付（"local" 的完成经信号返回）。
func gpDeliverStaged(gpPath: String) -> String:
	var gpMode: String = gpDeliveryMode(gpPath)
	if gpMode == "local":
		gpFsWriteStaged(gpPath)
	elif gpMode == "download":
		gpDownloadStaged(gpPath)
	return gpMode


# Callback from JS: "name|b64" parts joined by U+0001 -> stage each -> gpStagedMany.
# JS 回调：以 U+0001 拼接的 "name|b64" 片段 -> 逐个暂存 -> gpStagedMany。
func _gpOnFilesMulti(gpArgs: Array) -> void:
	var gpRaw: String = str(gpArgs[0] if gpArgs.size() > 0 else "")
	if gpRaw.is_empty():
		gpPickFailed.emit("bad_payload")
		return
	var gpPaths := PackedStringArray()
	for gpPart: String in gpRaw.split("\u0001", false):
		var gpPipe: int = gpPart.find("|")
		if gpPipe <= 0:
			continue
		var gpPath: String = _gpStageOne(gpPart.substr(0, gpPipe), gpPart.substr(gpPipe + 1))
		if gpPath != "":
			gpPaths.append(gpPath)
	if gpPaths.is_empty():
		gpPickFailed.emit("stage_failed")
		return
	gpStagedMany.emit(gpPaths)


# Callback from JS: "opened" (handle ready) / "written" (bytes on disk).
# JS 回调："opened"（句柄就绪）/"written"（字节已落盘）。
func _gpFsOnDone(gpArgs: Array) -> void:
	var gpWhat: String = str(gpArgs[0] if gpArgs.size() > 0 else "")
	if gpWhat == "opened":
		var gpName: String = str(JavaScriptBridge.eval(
			"(window.__gpSaveHandle && window.__gpSaveHandle.name) || ''", true))
		gpFsOpened.emit(gpName)
	elif gpWhat == "written":
		gpFsWritten.emit()


# Callback from JS: save-panel cancel / denial / write failure.
# JS 回调：保存面板取消 / 拒绝 / 写入失败。
func _gpFsOnFail(gpArgs: Array) -> void:
	gpFsSaveFailed.emit(str(gpArgs[0]) if gpArgs.size() > 0 else "unknown")
