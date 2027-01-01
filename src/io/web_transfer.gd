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


# Callback from JS: payload is "name|base64". Decode, sanitize, stage, announce.
# JS 回调：载荷为 "name|base64"。解码、清洗、暂存、广播。
func _gpOnFileData(gpArgs: Array) -> void:
	var gpRaw: String = str(gpArgs[0] if gpArgs.size() > 0 else "")
	var gpPipe: int = gpRaw.find("|")
	if gpPipe <= 0:
		gpPickFailed.emit("bad_payload")
		return
	var gpName: String = gpSanitizeName(gpRaw.substr(0, gpPipe))
	var gpBytes := Marshalls.base64_to_raw(gpRaw.substr(gpPipe + 1))
	if gpBytes.is_empty():
		gpPickFailed.emit("empty_payload")
		return
	var gpPath: String = GP_STAGE_DIR + gpName
	var gpRes: GPIOResult = GPAtomicFile.gpWriteBytesAtomic(gpPath, gpBytes)
	if not gpRes.gpIsOk():
		gpPickFailed.emit(gpRes.gpCode)
		return
	gpStaged.emit(gpPath)


# Callback from JS: cancel / read error / exception.
# JS 回调：取消 / 读取错误 / 异常。
func _gpOnPickFail(gpArgs: Array) -> void:
	gpPickFailed.emit(str(gpArgs[0]) if gpArgs.size() > 0 else "unknown")
