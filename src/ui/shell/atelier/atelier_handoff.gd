class_name GPAtelierHandoff
extends RefCounted
# Copyright © 2026 Jonson Wang
# The 1D hand-off authority (ADR-55): the drawing app -> SYMBOL ATELIER transfer. Builds the
# DTO payload (ONE format for a def edit and a shape promote), locates the boot router through
# its GROUP and swaps the screens. shell_host.gd sits exactly on the 500-line soft max, so the
# bodies live HERE; the contract keeps only the named seam (gpOpenAtelierForSymbol /
# gpOpenAtelierForDraft).
# 1D 移交权威（ADR-55）：绘图应用 → **图元工坊**的转运。构建 DTO 载荷（图元编辑与图形提升
# 共用**一个**格式），经**分组**定位 boot 路由器并换屏。shell_host.gd 恰在 500 行软上限，
# 故方法体住在这里；契约只保留有名缝口（gpOpenAtelierForSymbol / gpOpenAtelierForDraft）。
#
# D3 DISCIPLINE / D3 纪律：only PLAIN DICTS cross the app boundary — every value below is
# JSON-safe; no GPShape / GPPort / GPSymbolDef object rides along.
# 跨越应用边界的只有**纯字典** —— 下列每个值都是 JSON 安全的；GPShape / GPPort / GPSymbolDef
# 活对象一律不随行。
#
# S2 pin: this helper is NOT a coordinator — it never names the narrow shell variable; the
# shell surface arrives as an explicit parameter.
# S2 钉：本助手**不是**协调者 —— 绝不点名窄宿主变量；外壳能力以显式参数到达。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# Def-edit payload: the EDITABLE spec (raw control points + Bézier handles, NOT the flattened
# render spec — the same lossless round-trip the old dialog path used) + normalized port dicts
# + identity + schema. Built-ins arrive with an EMPTY name: read-only per D3, the copy is
# named BY THE USER and save allocates a fresh user id — nothing registered behind their back;
# custom defs prefill their id (the save service's overwrite rule takes over).
# 图元编辑载荷：**可编辑** spec（原始控制点 + 贝塞尔手柄，不是打平的渲染 spec —— 与旧对话框
# 路径同一条无损往返）+ 归一化端口字典 + 身份 + 模板。内置图元以**空名**到达：按 D3 只读，
# 副本**由用户命名**、保存即分配全新用户 id —— 绝不在用户背后注册任何东西；自定义图元预填
# 其 id（保存服务的覆盖规则接管）。
static func gpPayloadForDef(gpDef: GPSymbolDef) -> Dictionary:
	var gpShape: Dictionary = GPShapeSpec.gpEditSpec(gpDef.gpShapes)
	gpShape.erase("box")
	var gpDisplay: String = gpDef.gpDisplayName
	if gpDisplay.begins_with("sym.") or gpDisplay.begins_with("iso."):
		gpDisplay = I18n.gpTr(gpDisplay)
	return {
		"shape": gpShape,
		"ports": GPPortSpec.gpToDicts(gpDef.gpPorts),
		"category": gpDef.gpCategory,
		"name": "" if gpDef.gpBuiltin else gpDef.gpId,
		"display_name": gpDisplay,
		"schema": (gpDef.gpSchema.gpToDict() if gpDef.gpSchema != null else null),
		"source_id": gpDef.gpId,
	}


# Shape-promote payload: the canvas draft dict verbatim (it already IS a spec dict —
# gpFromSpec consumes it directly).
# 图形提升载荷：画布草稿字典**原样**（它本身就是 spec 字典 —— gpFromSpec 直接消费）。
static func gpPayloadForDraft(gpDraft: Dictionary) -> Dictionary:
	return {
		"shape": gpDraft.duplicate(true),
		"ports": [],
		"category": "general",
		"name": "",
		"display_name": "",
		"schema": null,
		"source_id": "",
	}


# Def edit entry: resolve -> payload -> swap. A missing def is an honest status line.
# 图元编辑入口：解析 -> 载荷 -> 换屏。找不到图元即诚实状态行。
static func gpForSymbol(gpShell: GPShellHost, gpSymbolId: String, gpState: Callable) -> void:
	var gpDef: GPSymbolDef = gpShell.gpDefFor(gpSymbolId)
	if gpDef == null:
		gpState.call("atelier.no_such_def", [gpSymbolId])
		return
	_gpSwap(gpShell, gpPayloadForDef(gpDef), gpState)


# Shape promote entry: payload -> swap. / 图形提升入口：载荷 -> 换屏。
static func gpForDraft(gpShell: GPShellHost, gpDraft: Dictionary, gpState: Callable) -> void:
	_gpSwap(gpShell, gpPayloadForDraft(gpDraft), gpState)


# Swap through the boot router's GROUP (the same seam gpExitToManager uses). No router
# (direct main.tscn run, tests) -> an honest status line, no crash, no silent swallow.
# 经 boot 路由器的**分组**换屏（与 gpExitToManager 同一条缝口）。无路由器（直跑 main.tscn、
# 测试）-> 诚实状态行，不崩溃、不静默吞掉。
static func _gpSwap(gpFrom: Node, gpPayload: Dictionary, gpState: Callable) -> void:
	var gpBoot: GPBootRoot = gpFrom.get_tree().get_first_node_in_group(GPBootRoot.GP_BOOT_GROUP) as GPBootRoot
	if gpBoot == null:
		gpState.call("atelier.no_boot_root")
		return
	gpBoot.gpEnterAtelier(gpPayload)
