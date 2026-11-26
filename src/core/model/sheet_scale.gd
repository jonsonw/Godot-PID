class_name GPSheetScale
extends RefCounted
# Copyright © 2026 Jonson Wang
# Symbol-scale inference for sheet dictionaries + paper-preset matching — extracted from
# GPSheet (W15 B2) so the sheet model could carry the ADR-49 D2 `owner` field WITHOUT
# growing the budget-frozen file (ADR-47 net-zero: extraction pays for the addition).
# 图纸字典的图元尺度推断 + 纸幅预设匹配 —— 自 GPSheet 迁出（W15 B2），使图纸模型得以
# 携带 ADR-49 D2 的 `owner` 字段而**不**使预算冻结文件增长（ADR-47 净零：提取为新增付账）。
#
# WHY HERE / 为何在此：all three helpers are PURE functions over dicts / floats — no
# instance state, no FileAccess; core stays headless-testable. The public surface is
# unchanged in meaning: GPSheet.gpScaleForSheetDict delegates here, and project_io reads
# the shared library scale via this class directly.
# 三个助手全是对字典 / 数值的**纯**函数 —— 无实例状态、无 FileAccess；core 保持 headless
# 可测。公开面语义不变：GPSheet.gpScaleForSheetDict 委托至此，project_io 直接经本类读
# 共享图库尺度。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。


# Whether a paper size matches a preset within the printing tolerance.
# 纸幅是否在印刷容差内匹配某预设。
static func gpPaperIs(gpW: float, gpH: float, gpPW: float, gpPH: float) -> bool:
	return absf(gpW - gpPW) < 0.5 and absf(gpH - gpPH) < 0.5


# Infer the symbol scale from a RAW sheet dictionary (before gpFromDict builds the object).
# 由**原始**图纸字典推断图元尺度（在 gpFromDict 建对象之前）。
#
# Exposed so the project reader can set the shared library's scale BEFORE rebuilding sheets:
# otherwise a user pack would be registered while the PREVIOUS document's scale is still
# active, and legacy packs would be base-scaled twice.
# 公开给工程读取方，使它在重建图纸**之前**设置共享图库尺度：否则用户包会在**上一份**
# 文档的尺度仍生效时注册，旧档用户包会被二次缩放。
static func gpScaleForSheetDict(gpD: Dictionary) -> float:
	var gpSS: Variant = gpD.get("symbol_scale", null)
	if gpSS is float or gpSS is int:
		return clampf(float(gpSS), 0.1, 10.0)
	return gpScaleFromMeta(gpD.get("meta", {}),
		float(gpD.get("width_mm", 420.0)), float(gpD.get("height_mm", 297.0)))


# Infer the symbol scale for an archive that carries no per-sheet key (P0-5).
# 为没有逐图纸键的存档推断图元尺度（P0-5）。
#
# Precedence / 优先级：
#   1. meta.symbol_scale — the explicit project-era marker written by every new save;
#   2. A1 paper — the rebased default, so treated as full-scale even without a marker;
#   3. anything else — a pre-A1 archive, i.e. 0.5.
#   1. meta.symbol_scale —— 每次新保存都写出的工程世代显式标记；
#   2. A1 纸幅 —— 重定基后的默认图幅，无标记也按全尺度；
#   3. 其余 —— A1 之前存档，即 0.5。
# ⚠️ The only ambiguous window is an A3/A2/A0 archive saved by the 2-day A1-rebase build
# BEFORE this marker existed; it is treated as legacy. A1 archives (the rebased default)
# are not affected.
# ⚠️ 唯一模糊窗口：在本标记出现**之前**、由 A1 重定基那两天的构建保存的 A3/A2/A0 存档；
# 它会被当作旧档。A1 存档（重定基默认）不受影响。
static func gpScaleFromMeta(gpMetaV: Variant, gpW: float, gpH: float) -> float:
	if gpMetaV is Dictionary:
		var gpMeta: Dictionary = gpMetaV as Dictionary
		var gpV: Variant = gpMeta.get("symbol_scale", null)
		if gpV is float or gpV is int:
			return clampf(float(gpV), 0.1, 10.0)
	if gpPaperIs(gpW, gpH, 841.0, 594.0):
		return 1.0
	return 0.5
