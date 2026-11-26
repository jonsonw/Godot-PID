class_name GPReviewMarkStack
extends RefCounted
# Copyright © 2026 Jonson Wang
#
# The REVIEW MARK command stack (core, pure data): undo / redo for red-pen mark ops as
# plain op records applied to a mark list. Deliberately SEPARATE from the main
# GPCommandStack — the main stack carries the ownership gate + audit semantics of
# SHEET_EDIT commands, and the reviewer has no draw capability; marks are session review
# payload (ADR-49 D3) and must not trip either.
# 红笔标注**命令栈**（core，纯数据）：把红笔操作记录为普通 op 记录，作用于标注表实现
# 撤销 / 重做。刻意与主 GPCommandStack **分离** —— 主栈承载 SHEET_EDIT 命令的归属闸与
# 审计语义，而校审者没有画图能力；标注是会话校审载荷（ADR-49 D3），两者不应互相触碰。
#
# Op shapes / op 形态:
#   {op: "add", mark: m}                    — one appended mark
#   {op: "del", marks: [m...], index: i}    — removed marks + their first insert position
#   {op: "mod", before: m1, after: m2}      — same id, pts / text changed
# gpApply is PURE: list in, new list out, direction flag. Undo/redo bookkeeping (the two
# stacks) lives in the coordinator (ui), which owns session state.
# gpApply 是**纯函数**：列表进、新列表出、方向旗。撤销 / 重做的记账（两个栈）住在持有
# 会话状态的协调器（ui）里。
#
# Coding rule: every variable declares its type explicitly; every function is static.
# 编码规范：所有变量显式声明类型；函数全部静态。

const GP_OP_ADD: String = "add"
const GP_OP_DEL: String = "del"
const GP_OP_MOD: String = "mod"


# Build an add op. / 构造「新增」op。
static func gpOpAdd(gpMark: Dictionary) -> Dictionary:
	return {"op": GP_OP_ADD, "mark": gpMark}


# Build a del op (batch — a single delete and a clear-sheet are the same shape).
# 构造「删除」op（批量 —— 单笔删除与清除本图是同一形态）。
static func gpOpDel(gpMarks: Array, gpIndex: int) -> Dictionary:
	return {"op": GP_OP_DEL, "marks": gpMarks.duplicate(true), "index": gpIndex}


# Build a mod op (same id, moved / retyped). / 构造「修改」op（同 id，位移 / 改字）。
static func gpOpMod(gpBefore: Dictionary, gpAfter: Dictionary) -> Dictionary:
	return {"op": GP_OP_MOD, "before": gpBefore, "after": gpAfter}


# Apply one op in the given direction; returns a NEW list (input untouched).
# 按给定方向应用一个 op；返回**新列表**（输入不动）。
static func gpApply(gpMarks: Array, gpOp: Dictionary, gpForward: bool) -> Array:
	var gpOut: Array = gpMarks.duplicate(true)
	match str(gpOp.get("op", "")):
		GP_OP_ADD:
			var gpM: Dictionary = gpOp.get("mark", {}) as Dictionary
			if gpForward:
				gpOut.append(gpM)
			else:
				_gpRemoveId(gpOut, str(gpM.get("id", "")))
		GP_OP_DEL:
			if gpForward:
				for gpRaw in gpOp.get("marks", []) as Array:
					_gpRemoveId(gpOut, str((gpRaw as Dictionary).get("id", "")))
			else:
				var gpVictims: Array = (gpOp.get("marks", []) as Array).duplicate(true)
				var gpAt: int = clampi(int(gpOp.get("index", gpOut.size())), 0, gpOut.size())
				for gpI in range(gpVictims.size()):
					gpOut.insert(gpAt + gpI, gpVictims[gpI])
		GP_OP_MOD:
			var gpWhich: Dictionary = (gpOp.get("after", {}) as Dictionary) if gpForward \
				else (gpOp.get("before", {}) as Dictionary)
			if not gpWhich.is_empty():
				_gpReplaceId(gpOut, gpWhich)
	return gpOut


# Remove the LAST mark carrying gpId (undo of add). / 删除最后一条带 gpId 的标注（add 的逆）。
static func _gpRemoveId(gpMarks: Array, gpId: String) -> void:
	for gpI in range(gpMarks.size() - 1, -1, -1):
		if str((gpMarks[gpI] as Dictionary).get("id", "")) == gpId:
			gpMarks.remove_at(gpI)
			return


# Replace the mark carrying gpMark's id. / 替换带 gpMark 之 id 的那条标注。
static func _gpReplaceId(gpMarks: Array, gpMark: Dictionary) -> void:
	var gpId: String = str(gpMark.get("id", ""))
	for gpI in range(gpMarks.size()):
		if str((gpMarks[gpI] as Dictionary).get("id", "")) == gpId:
			gpMarks[gpI] = gpMark
			return
