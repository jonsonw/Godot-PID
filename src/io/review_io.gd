class_name GPReviewIo
extends RefCounted
# Copyright © 2026 Jonson Wang
#
# Persistence and Excel export for the review payload (W15 B3 / ADR-49 D3/D4). The review
# section rides the container payload (so encryption covers it, ADR-41 D6) under ONE key:
#   "review": {"chain": {...}, "comments": [...], "markups": [...], "signoffs": [...],
#              "notifications": [...], "flows": [...], "flow_log": [...]}
# 校审载荷的持久化与 Excel 导出（W15 B3 / ADR-49 D3/D4）。校审数据随容器 payload 走
#（故加密一并覆盖，ADR-41 D6），只占**一个**键：
#   "review": {"chain": {...}, "comments": [...], "markups": [...], "signoffs": [...],
#              "notifications": [...], "flows": [...], "flow_log": [...]}
#
# Byte stability / 字节稳定 (ADR-7): the key is written ONLY when there is content (any
# comment / markup / signoff, or a chain that is switched ON). An empty review ERASES the
# key, so a pre-review archive round-trips byte-identically.
# 键仅在**确有内容**时写出（任一意见 / 笔迹 / 签出，或链处于启用态）。空校审**擦除**该键，
# 使前校审时代的存档往返逐字节一致。
#
# Live-data rule / 实时数据规则: unlike the members roster (disk-state carried, session
# snapshot only a fallback), review data is SESSION-LIVE — the shell passes the current
# review dict on every save; the disk copy is only the fallback for callers that do not
# pass one, so a legacy save path can never silently drop review data.
# 与成员名单不同（盘上状态携带、会话快照仅兜底），校审数据是**会话实时**的 —— 外壳每次
# 保存传入当前校审字典；盘上副本只作未传参调用方的兜底，旧保存路径绝不可能静默丢校审数据。
#
# Coding rule: every variable declares its type explicitly; every function is static.
# 编码规范：所有变量显式声明类型；函数全部静态。

const GP_KEY: String = "review"


# The canonical empty review. / 规范的空校审。
static func gpEmptyReview() -> Dictionary:
	return {
		"chain": GPReviewChain.gpDefaultChain(),
		"comments": [] as Array,
		"markups": [] as Array,
		"signoffs": [] as Array,
		"notifications": [] as Array,
		# W16 (ADR-50): the per-sheet workflow states + the append-only flow log.
		# W16（ADR-50）：逐图纸流程状态 + 只增流程日志。
		"flows": [] as Array,
		"flow_log": [] as Array,
	}


# Normalize one markup stroke. Delegates to GPReviewMark (core) — the four kinds
# (freehand / line / arrow / text) and their geometry laws live there; legacy archives
# without a "kind" field normalize to freehand, byte-stable with the pre-patch shape.
# 归一化一条红笔笔迹。委托 GPReviewMark（core）—— 四种笔型（自由笔 / 直线 / 箭头 / 文字）
# 及其几何执法住在那里；不带 "kind" 的旧档归一化为 freehand，与补丁前形态逐字节兼容。
static func gpNormalizeMarkup(gpRaw: Variant) -> Dictionary:
	return GPReviewMark.gpNormalize(gpRaw)


# Normalize one notification. "to" is the recipient user name (required); read_at empty
# means UNREAD. / 归一化一条通知。"to" 为收件用户名（必填）；read_at 为空即**未读**。
static func gpNormalizeNotification(gpRaw: Variant) -> Dictionary:
	if not (gpRaw is Dictionary):
		return {}
	var gpD: Dictionary = gpRaw as Dictionary
	var gpTo: String = str(gpD.get("to", "")).strip_edges()
	if gpTo == "":
		return {}
	return {
		"to": gpTo,
		"sheet_id": str(gpD.get("sheet_id", "")),
		"at": str(gpD.get("at", "")),
		"text": str(gpD.get("text", "")),
		"read_at": str(gpD.get("read_at", "")),
	}


# Normalize the whole review dict from an archive root.
# 从存档根归一化整个校审字典。
static func gpReadReview(gpRoot: Dictionary) -> Dictionary:
	var gpOut: Dictionary = gpEmptyReview()
	var gpRaw: Variant = gpRoot.get(GP_KEY, null)
	if not (gpRaw is Dictionary):
		return gpOut
	var gpD: Dictionary = gpRaw as Dictionary
	gpOut["chain"] = GPReviewChain.gpNormalize(gpD.get("chain", null))
	gpOut["comments"] = GPReviewComment.gpNormalizeList(gpD.get("comments", []) as Array)
	gpOut["signoffs"] = GPReviewChain.gpNormalizeSignoffs(gpD.get("signoffs", []) as Array)
	var gpMarkups: Array = []
	for gpRawM in gpD.get("markups", []) as Array:
		var gpM: Dictionary = gpNormalizeMarkup(gpRawM)
		if not gpM.is_empty():
			gpMarkups.append(gpM)
	gpOut["markups"] = gpMarkups
	var gpNotifs: Array = []
	for gpRawN in gpD.get("notifications", []) as Array:
		var gpN: Dictionary = gpNormalizeNotification(gpRawN)
		if not gpN.is_empty():
			gpNotifs.append(gpN)
	gpOut["notifications"] = gpNotifs
	gpOut["flows"] = GPReviewWorkflow.gpNormalizeFlows(gpD.get("flows", []) as Array)
	gpOut["flow_log"] = GPReviewWorkflow.gpNormalizeLog(gpD.get("flow_log", []) as Array)
	return gpOut


# Whether the review carries ANY content worth writing. / 校审是否带有任何值得写出的内容。
static func gpHasContent(gpReview: Dictionary) -> bool:
	if not (gpReview.get("comments", []) as Array).is_empty():
		return true
	if not (gpReview.get("markups", []) as Array).is_empty():
		return true
	if not (gpReview.get("signoffs", []) as Array).is_empty():
		return true
	if not (gpReview.get("notifications", []) as Array).is_empty():
		return true
	# W16 (ADR-50): any workflow record counts as content too.
	# W16（ADR-50）：任何流程记录同样算内容。
	if not (gpReview.get("flows", []) as Array).is_empty():
		return true
	if not (gpReview.get("flow_log", []) as Array).is_empty():
		return true
	return GPReviewChain.gpIsEnabled(gpReview.get("chain", {}) as Dictionary)


# Attach the review section to a container being written. Resolution order: the session's
# live review dict wins; otherwise the prior ON-DISK section rides through; otherwise the
# key stays absent (byte stability).
# 把校审段挂到待写容器上。取值序：会话实时校审字典优先；否则盘上旧段照常携带；
# 否则键保持缺席（字节稳定）。
static func gpAttachReview(gpOut: Dictionary, gpPriorDict: Dictionary,
		gpSessionReview: Dictionary) -> void:
	if not gpSessionReview.is_empty():
		if gpHasContent(gpSessionReview):
			gpOut[GP_KEY] = gpSessionReview.duplicate(true)
		else:
			gpOut.erase(GP_KEY)
		return
	var gpRaw: Variant = gpPriorDict.get(GP_KEY, null)
	if gpRaw is Dictionary and gpHasContent(gpRaw as Dictionary):
		gpOut[GP_KEY] = (gpRaw as Dictionary).duplicate(true)
	else:
		gpOut.erase(GP_KEY)


# ---- Excel record export / Excel 记录单导出 ----
# Two sheets: the comment ledger (one row per comment, replies counted) and the signoff
# ledger (one row per signoff). Built with GPXlsxBuilder (plain rows), written atomically.
# 两张表：意见台账（每条意见一行，回复计数）与签出台账（每条签出一行）。
# 经 GPXlsxBuilder（纯行数组）构建，原子写出。

# Export the review record. gpSheetNames maps sheet_id -> display title (built by the
# caller from the live tabs). gpOptions: {"output_dir", "name_prefix"}.
# 导出校审记录。gpSheetNames 把 sheet_id 映射为显示标题（调用方由活动标签构建）。
# gpOptions：{"output_dir", "name_prefix"}。
static func gpExportRecord(gpReview: Dictionary, gpSheetNames: Dictionary,
		gpOptions: Dictionary) -> GPIOResult:
	var gpOutputDir: String = str(gpOptions.get("output_dir", ""))
	if gpOutputDir == "":
		return GPIOResult.gpFailure("review.no_output_dir", "xlsx.err_output_dir")
	if not DirAccess.dir_exists_absolute(gpOutputDir):
		var gpMkErr: int = DirAccess.make_dir_recursive_absolute(gpOutputDir)
		if gpMkErr != OK:
			return GPIOResult.gpFailure("review.output_dir_failed",
				"xlsx.err_output_dir", gpOutputDir)
	var gpCommentRows: Array = []
	gpCommentRows.append(["sheet", "level", "author", "date", "state", "comment",
		"replies", "closed_at"] as Array)
	for gpRawC in gpReview.get("comments", []) as Array:
		var gpC: Dictionary = gpRawC as Dictionary
		gpCommentRows.append([
			str(gpSheetNames.get(str(gpC.get("sheet_id", "")), str(gpC.get("sheet_id", "")))),
			str(gpC.get("level", "")),
			str(gpC.get("author", "")),
			str(gpC.get("at", "")),
			str(gpC.get("state", "")),
			str(gpC.get("text", "")),
			(gpC.get("replies", []) as Array).size(),
			str(gpC.get("closed_at", "")),
		] as Array)
	var gpSignRows: Array = []
	gpSignRows.append(["sheet", "level", "reviewer", "date", "result"] as Array)
	for gpRawS in gpReview.get("signoffs", []) as Array:
		var gpS: Dictionary = gpRawS as Dictionary
		gpSignRows.append([
			str(gpSheetNames.get(str(gpS.get("sheet_id", "")), str(gpS.get("sheet_id", "")))),
			str(gpS.get("level", "")),
			str(gpS.get("reviewer", "")),
			str(gpS.get("at", "")),
			str(gpS.get("result", "")),
		] as Array)
	var gpEntries: Dictionary = GPXlsxBuilder.gpBuildWorkbook([
		{"name": "Comments", "rows": gpCommentRows, "header_rows": 1},
		{"name": "Signoffs", "rows": gpSignRows, "header_rows": 1},
	] as Array)
	var gpTmp: String = "user://cache".path_join("gp_review_record_%d.xlsx"
		% Time.get_ticks_usec())
	var gpDir: String = "user://cache"
	if not DirAccess.dir_exists_absolute(gpDir):
		DirAccess.make_dir_recursive_absolute(gpDir)
	var gpZipErr: int = GPXlsxPackage.gpWriteArchive(gpTmp, gpEntries)
	if gpZipErr != OK:
		return GPIOResult.gpFailure("review.xlsx_zip_failed", "xlsx.err_no_files",
			"zip:%d" % gpZipErr)
	var gpBytes: PackedByteArray = FileAccess.get_file_as_bytes(gpTmp)
	DirAccess.remove_absolute(gpTmp)
	if gpBytes.is_empty():
		return GPIOResult.gpFailure("review.xlsx_empty", "xlsx.err_no_files")
	var gpPrefix: String = str(gpOptions.get("name_prefix", "")).strip_edges()
	if gpPrefix == "":
		gpPrefix = "G-PID"
	var gpDate: String = Time.get_date_string_from_system().replace("-", "")
	var gpOutPath: String = gpOutputDir.path_join("%s_ReviewRecord_%s.xlsx" % [gpPrefix, gpDate])
	var gpWrite: GPIOResult = GPAtomicFile.gpWriteBytesAtomic(gpOutPath, gpBytes)
	if not gpWrite.gpIsOk():
		return gpWrite
	return GPIOResult.gpSuccessWith({"path": gpOutPath}, "status.review_record_exported",
		gpOutPath)
