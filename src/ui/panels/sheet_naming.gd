class_name GPSheetNaming
extends RefCounted
# Copyright © 2026 Jonson Wang
# Sheet naming / tab-caption helpers for the center area (W15 B2, ADR-47 net-zero).
# 图纸命名 / 标签标题助手（W15 B2，ADR-47 净零）。
#
# WHY THIS FILE / 为何有本文件：center_area.gd is budget-frozen (ADR-47), so B2's owner
# feature paid for its lines by MOVING the fresh-sheet title construction here. The
# helper is pure (a sheet-array in, a localized title out) — ui layer, because it asks
# the I18n autoload (app/core may not).
# center_area.gd 预算冻结（ADR-47），故 B2 的归属功能以**搬走**新图纸标题构造来支付行数。
# 助手是纯函数（图纸数组进、本地化标题出）—— 落 ui 层，因为它要问 I18n autoload
#（app / core 层不可碰 autoload）。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。


# The caption a brand-new sheet gets: "<localized sheet word> <next free name index>".
# 新图纸的标题：「<本地化图纸词> <下一个空闲名称序号>」。
static func gpNewSheetTitle(gpAll: Array) -> String:
	return I18n.gpTr("center.sheet") + " " + str(GPSheetIdentity.gpNextNameIndex(gpAll))
