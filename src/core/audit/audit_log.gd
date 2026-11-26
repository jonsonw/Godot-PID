class_name GPAuditLog
extends RefCounted
# Copyright © 2026 Jonson Wang
#
# The audit ENTRY MODEL and in-memory ring (W15 B6 / ADR-40 W15 前置 T3 / F03 前身): what
# happened, who did it, to what, when. ZERO IO — the writer lives in io (GPAuditWriter);
# this file is pure core so the model is testable headless and the ring survives as the
# session's readable trail.
# 审计**条目模型**与内存环（W15 B6）：发生了什么、谁做的、对什么、何时。**零 IO** ——
# 写盘归 io（GPAuditWriter）；本文件是纯 core，模型可 headless 测试，环作为会话可读轨迹。
#
# Entry shape / 条目形状: {"user", "action", "target", "detail", "at"} — five plain string
# keys, machine-stable, i18n happens ONLY at display time.
# 五个纯字符串键，机器稳定；i18n 只在**展示时**发生。
#
# Coding rule: every variable declares its type explicitly; every function is static.
# 编码规范：所有变量显式声明类型；函数全部静态。

const GP_RING_CAP: int = 500

# The session ring (oldest dropped first). Statics = the GPPermissions precedent; tests
# reset FIRST (static hygiene).
# 会话环（最旧先弃）。静态 = GPPermissions 同一先例；测试**先**重置（静态卫生）。
static var gpRecent: Array = []


# One entry. Empty action/detail collapse to "" but the caller should pass real values.
# 一条条目。空 action/detail 收敛为 ""，但调用方应传实值。
static func gpNew(gpUser: String, gpAction: String, gpTarget: String, gpDetail: String,
		gpAt: String) -> Dictionary:
	return {
		"user": gpUser,
		"action": gpAction,
		"target": gpTarget,
		"detail": gpDetail,
		"at": gpAt,
	}


# Normalize a raw entry (e.g. read back from JSONL): fill defaults, keep only the five
# canonical keys. / 归一化原始条目（如从 JSONL 读回）：补默认，只留五个规范键。
static func gpNormalize(gpRaw: Variant) -> Dictionary:
	if not (gpRaw is Dictionary):
		return {}
	var gpD: Dictionary = gpRaw as Dictionary
	return {
		"user": str(gpD.get("user", "")),
		"action": str(gpD.get("action", "")),
		"target": str(gpD.get("target", "")),
		"detail": str(gpD.get("detail", "")),
		"at": str(gpD.get("at", "")),
	}


# Append to the ring, dropping the oldest beyond the cap. / 追加进环，超上限弃最旧。
static func gpRecordToRing(gpEntry: Dictionary) -> void:
	gpRecent.append(gpEntry)
	while gpRecent.size() > GP_RING_CAP:
		gpRecent.remove_at(0)


# A copy of the ring (read-only view). / 环的副本（只读视图）。
static func gpRecentEntries() -> Array:
	return gpRecent.duplicate(true)


# Static hygiene. / 静态卫生。
static func gpResetRing() -> void:
	gpRecent.clear()
