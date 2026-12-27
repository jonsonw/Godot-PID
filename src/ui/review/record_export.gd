class_name GPReviewRecordExport
extends RefCounted
# Copyright © 2026 Jonson Wang
#
# The Excel review-record export (W19 extraction from GPMenuCoordinator — the file-budget
# gate asked for the split; behaviour zero-change).
# 校审记录单 Excel 导出（W19 从 GPMenuCoordinator 提取 —— 文件预算门要求的拆分；行为零变化）。
#
# WHY THIS EXISTS / 为何存在：
# The export is a TWO-SURFACE flow: the DIRECTORY PICKER is ui-side (a Control), the WRITING
# belongs to io (GPReviewIo). The coordinator only needs the dispatch case; the pick/build/
# hand-off plumbing lives here, keeping the sheet-name building next to its only consumer.
# 这是一条**双面**流程：目录选择器在 ui 侧（一个 Control），**写盘**归 io（GPReviewIo）。
# 协调者只保留分发 case；选目录 / 建表 / 交接的管线住在这里，使图纸名构建与其唯一消费方相邻。
#
# Coding rule: every variable declares its type explicitly; all functions static.
# 编码规范：所有变量显式声明类型；函数全部静态。


# Open a directory picker, then hand the WRITING to io (GPReviewIo) — the same
# "ui picks / io writes" split as the atlas export.
# 先选目录，再把**写盘**交给 io（GPReviewIo）—— 与图册导出同一「ui 选 / io 写」分工。
static func gpPickRecordDir(gpHost: GPShellHost) -> void:
	var gpDlg: FileDialog = FileDialog.new()
	gpDlg.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	gpDlg.access = FileDialog.ACCESS_FILESYSTEM
	gpDlg.dir_selected.connect(gpOnRecordDir.bind(gpHost))
	gpDlg.dir_selected.connect(gpDlg.queue_free)
	gpDlg.canceled.connect(gpDlg.queue_free)
	gpHost.add_child(gpDlg)
	gpDlg.popup_centered(Vector2i(720, 480))


# Write the record for the chosen directory; report honestly to the status bar.
# 向选定目录写出记录单；结果如实回报状态栏。
static func gpOnRecordDir(gpDirPath: String, gpHost: GPShellHost) -> void:
	var gpRes: GPIOResult = GPReviewIo.gpExportRecord(GPReviewCoordinator.gpReviewForSave(),
		gpSheetNames(gpHost), {"output_dir": gpDirPath} as Dictionary)
	if not gpRes.gpIsOk():
		gpHost.gpSetState(gpRes.gpMessageKey, [gpRes.gpCode])
		return
	gpHost.gpSetState("status.review_record_exported", [gpDirPath])


# sheet_id -> tab title for the record rows. / 记录行用的 sheet_id -> 标签标题映射。
static func gpSheetNames(gpHost: GPShellHost) -> Dictionary:
	var gpOut: Dictionary = {}
	if gpHost == null or gpHost.gpCenter == null:
		return gpOut
	for gpSheet in gpHost.gpCenter.gpToSheets():
		var gpS: GPSheet = gpSheet as GPSheet
		if gpS != null:
			gpOut[gpS.gpId] = gpS.gpName
	return gpOut
