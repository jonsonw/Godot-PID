class_name GPImportBatch
extends RefCounted
# Copyright © 2026 Jonson Wang
# The batch-confirm DATA pipeline of the import wizard (W18 task 3, extracted from the dialog
# to keep the 500-line ui budget gate honest): group entries by category, allocate ids through
# ONE gpAllocateBatch call per group over the shared taken set (atomic — every new id is
# absorbed immediately, so two batch rows can never collide), build raw defs, canonicalize.
# Pure: entries in, canonical defs out. No FileAccess, no autoload, no Node, no I18n — the
# dialog owns every user-facing message.
# 导入向导批量确认的**数据管线**（W18 任务 3，自对话框抽出以守住 500 行 ui 预算门）：按类别
# 分组，每组对共享 taken 集合做**一次** gpAllocateBatch 原子分配（每个新 id 即时并入，批内
# 两行绝不可能撞号），构建裸 def 并归一。纯函数：条目进、归一 def 出。不碰 FileAccess、
# 零 autoload、零 Node、零 I18n —— 所有面向用户的文案归对话框。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。


# Split a multi-symbol pack draft (e.g. a library DXF read back as N block symbols) into
# per-symbol batch rows in the wizard's exact row shape. An invalid sub-draft marks its row
# honestly instead of dragging down the pack.
# 把多 symbol 包草稿（如图元库 DXF 读回的 N 块包）拆为逐 symbol 批行，行结构与向导完全
# 一致。子草稿非法时诚实标红本行，绝不拖垮整包。
static func gpRowsFromPack(gpDraft: GPSymbolPackDraft) -> Array[Dictionary]:
	var gpOut: Array[Dictionary] = []
	var gpSyms: Array = gpDraft.gpPackDict.get("symbols", []) as Array
	for gpS in gpSyms:
		var gpSym: Dictionary = (gpS as Dictionary).duplicate(true)
		var gpSub: GPSymbolPackDraft = GPSymbolPackDraft.gpFromDict({
			"name": str(gpDraft.gpPackDict.get("name", "")),
			"symbols": [gpSym],
		})
		var gpRow: Dictionary = {
			"path": "", "draft": null, "error": "",
			"name": str(gpSym.get("display_name", "")),
			"category": str(gpSym.get("category", "general")), "status": null,
		}
		if gpSub.gpIsValid():
			gpRow["draft"] = gpSub
		else:
			gpRow["error"] = " | ".join(gpSub.gpErrors)
		gpOut.append(gpRow)
	return gpOut


# Build canonical defs for a confirmed batch.
# Payload: {"canons": Array[GPSymbolDef], "first_id": String, "pack_name": String}.
# Each entry = {"draft": GPSymbolPackDraft, "name": String, "category": String} — exactly the
# wizard's batch-row dicts (draft pre-validated non-null, names pre-deduped by the caller).
# 为确认的批次构建归一 def。载荷：{"canons": Array[GPSymbolDef], "first_id": String,
# "pack_name": String}。每条目 = {"draft": GPSymbolPackDraft, "name": String,
# "category": String} —— 即向导批量行的字典（draft 已验非空、重名已由调用方去重）。
static func gpBuildBatch(gpEntries: Array[Dictionary], gpTaken: Array[String]) -> Dictionary:
	var gpOrder: Array[String] = []
	var gpGroups: Dictionary = {}
	for gpE in gpEntries:
		var gpCat: String = str(gpE.get("category", "general"))
		if not gpGroups.has(gpCat):
			gpGroups[gpCat] = []
			gpOrder.append(gpCat)
		(gpGroups[gpCat] as Array).append(gpE)
	var gpCanons: Array[GPSymbolDef] = []
	var gpFirstId: String = ""
	for gpCat in gpOrder:
		var gpGroup: Array = gpGroups[gpCat] as Array
		var gpIds: Array[String] = GPSymbolNaming.gpAllocateBatch(
			GPSymbolNaming.GP_SOURCE_USER, gpCat, gpGroup.size(), gpTaken)
		for gpI in range(gpGroup.size()):
			var gpE: Dictionary = gpGroup[gpI] as Dictionary
			var gpId: String = gpIds[gpI]
			if gpFirstId == "":
				gpFirstId = gpId
			var gpCanonsTail: GPSymbolDef = _gpBuildDef(gpE, gpId, gpCat)
			gpCanons.append(gpCanonsTail)
	return {
		"canons": gpCanons,
		"first_id": gpFirstId,
		"pack_name": str(gpEntries[0].get("name")) if not gpEntries.is_empty() else "",
	}


# Build ONE raw def from a batch row (same shape the single-import dialog writes: id allocated,
# edited name/category win, schema only as a real dict) and canonicalize BEFORE anything
# touches disk or the library.
# 从批行构建**一个**裸 def（与单文件导入对话框同款形态：id 用分配值，改名/类别以行内编辑为
# 准，schema 仅以真字典写出），并在触碰磁盘或图元库**之前**先归一。
static func _gpBuildDef(gpE: Dictionary, gpId: String, gpCat: String) -> GPSymbolDef:
	var gpDraft: GPSymbolPackDraft = gpE.get("draft") as GPSymbolPackDraft
	var gpSymOut: Dictionary = {
		"id": gpId,
		"display_name": str(gpE.get("name")),
		"category": gpCat,
		"default_size": [gpDraft.gpDefaultSize(), gpDraft.gpDefaultSize()],
		"shape": gpDraft.gpShape(),
		"ports": gpDraft.gpPorts(),
		"attrs_schema": {},
	}
	var gpSchema: Dictionary = gpDraft.gpSchema()
	if not gpSchema.is_empty():
		gpSymOut["schema"] = gpSchema
	var gpRaw: GPSymbolDef = GPSymbolDef.new()
	gpRaw.gpFromDict(gpSymOut)
	return GPSymbolLibrary.gpCanonicalize(gpRaw)
