class_name GPKnowledgeStore
extends RefCounted
# Copyright © 2026 Jonson Wang
# File IO for knowledge card packs (ADR-54 D4, P0 batch B; builtin channel added batch C).
# Three distribution channels read here:
# ⓪ the BUILT-IN core pack (GPKnowledgePackCore, always present);
# ① standalone packs as JSON files under user://knowledge_packs/<pack_name>.json;
# ② packs BUNDLED inside symbol packs — a symbol pack file may carry a top-level
#    "knowledge":[card…] array (old app versions simply ignore the unknown key; the codex reads
#    it here, at the file boundary, so the core symbol loader never has to parse cards).
# 知识卡包的文件 IO（ADR-54 D4，P0 批次 B；内置通道属批次 C）。此处读三个分发通道：
# ⓪ **内置**核心卡包（GPKnowledgePackCore，恒常在位）；
# ① 独立卡包 —— user://knowledge_packs/<包名>.json 下的 JSON 文件；
# ② 符号包**捆绑** —— 符号包文件可携带顶层 "knowledge":[card…] 数组（旧版本应用直接忽略该
#    未知键；图鉴在此处、即文件边界上读它，core 符号装载器因此永远不必解析卡片）。
#
# WHY THIS IS NOT IN GPKnowledgePack / 为何不在 GPKnowledgePack 里：
# The pack class is core: pure validation + matching, zero file access. Opening user:// from
# there would be an io-boundary leak — exactly what the W12 review fixed for symbol packs
# (GPSymbolPackStore). Core cannot name this class; the composition root / ui wires it in.
# 卡包类属 core：纯校验 + 匹配，零文件访问。在 core 里开 user:// 是 io 边界渗漏——与 W12 审查
# 对符号包的修复（GPSymbolPackStore）如出一辙。core 不可命名本类；由组合根 / ui 接线。
#
# HONEST FAILURE / 诚实失败纪律：
# A malformed file is SKIPPED, not fatal — one bad pack must not hide the other packs from the
# codex — but the skip is REPORTED: gpCollectAll returns a "skipped" list naming each file and
# its first validation error, and the codex shows it. Silent skipping would look exactly like
# "nothing installed".
# 坏文件**跳过**而非致命——一个坏包不该让其余包从图鉴里消失——但跳过必须**上报**：
# gpCollectAll 返回 "skipped" 清单，逐个点名文件与其第一条校验错误，图鉴照实显示。
# 静默跳过与「什么都没装」在观感上无法区分。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# Directory of standalone card packs. / 独立卡包目录。
const GP_DIR: String = "user://knowledge_packs"
# Directory of user symbol packs (bundled "knowledge" arrays are read from here).
# 用户符号包目录（捆绑的 "knowledge" 数组从此读取）。
const GP_SYM_PACK_DIR: String = "user://symbol_packs"
# Reported name of the built-in core pack channel. / 内置核心卡包通道的上报名。
const GP_PACK_CORE_NAME: String = "core"


# The aggregated codex data: {"packs": Array[GPKnowledgePack], "skipped": PackedStringArray}.
# "skipped" entries are "<relative file>: <first validation error>" — honest, row-attributed.
# 图鉴聚合数据：{"packs": Array[GPKnowledgePack], "skipped": PackedStringArray}。
# "skipped" 条目形如 "<相对文件>: <第一条校验错误>" —— 诚实、按文件归因。
static func gpCollectAll() -> Dictionary:
	var gpPacks: Array[GPKnowledgePack] = []
	var gpSkipped: PackedStringArray = PackedStringArray()
	# Channel ⓪ the built-in core pack — always present, so a fresh install still shows a
	# usable codex. Its content is validator-shaped by construction; a failure here is a bug,
	# so it is reported like any other skip (honest, never silent).
	# 通道⓪ 内置核心卡包 —— 恒常在位，全新安装也有可用图鉴。其内容构造即满足校验器；
	# 若失败即缺陷，与其他跳过一样如实上报（诚实，绝不静默）。
	var gpBuiltin: GPKnowledgePack = GPKnowledgePack.gpFromDict(GPKnowledgePackCore.gpPackDict())
	if gpBuiltin.gpIsValid():
		gpPacks.append(gpBuiltin)
	else:
		gpSkipped.append("builtin/%s: %s" % [GP_PACK_CORE_NAME,
				gpBuiltin.gpErrors[0] if gpBuiltin.gpErrors.size() > 0 else "invalid / 不合法"])
	# Channel ① standalone packs. / 通道① 独立卡包。
	for gpName in GPFileGateway.gpListFiles(GP_DIR, ".json"):
		var gpText: String = GPFileGateway.gpReadText("%s/%s" % [GP_DIR, gpName])
		if gpText == "":
			gpSkipped.append("knowledge_packs/%s: unreadable / 无法读取" % gpName)
			continue
		var gpJson: Variant = JSON.parse_string(gpText)
		if not (gpJson is Dictionary):
			gpSkipped.append("knowledge_packs/%s: not a JSON object / 非 JSON 对象" % gpName)
			continue
		var gpPack: GPKnowledgePack = GPKnowledgePack.gpFromDict(gpJson as Dictionary)
		if gpPack.gpIsValid():
			gpPacks.append(gpPack)
		else:
			gpSkipped.append("knowledge_packs/%s: %s" % [gpName,
					gpPack.gpErrors[0] if gpPack.gpErrors.size() > 0 else "invalid / 不合法"])
	# Channel ② packs bundled inside symbol packs. / 通道② 符号包内捆绑的卡包。
	for gpName in GPFileGateway.gpListFiles(GP_SYM_PACK_DIR, ".json"):
		var gpText: String = GPFileGateway.gpReadText("%s/%s" % [GP_SYM_PACK_DIR, gpName])
		if gpText == "":
			continue
		var gpJson: Variant = JSON.parse_string(gpText)
		if not (gpJson is Dictionary):
			continue
		var gpRaw: Dictionary = gpJson as Dictionary
		var gpArr: Variant = gpRaw.get("knowledge", null)
		# A symbol pack without a "knowledge" array is the normal old shape: silently fine.
		# 不带 "knowledge" 数组的符号包是常规旧形态：静默放行。
		if not (gpArr is Array) or (gpArr as Array).is_empty():
			continue
		var gpPack: GPKnowledgePack = gpSynthesizeBundled(gpRaw, gpName)
		if gpPack.gpIsValid():
			gpPacks.append(gpPack)
		else:
			gpSkipped.append("symbol_packs/%s: %s" % [gpName,
					gpPack.gpErrors[0] if gpPack.gpErrors.size() > 0 else "invalid / 不合法"])
	return {"packs": gpPacks, "skipped": gpSkipped}


# Wrap a symbol pack's raw dict into a standalone-shaped knowledge pack. PURE (no file access):
# the bundled array sits under "knowledge"; pack_name falls back to the source file name.
# 把符号包原始字典包成独立形态的知识卡包。**纯函数**（零文件访问）：捆绑数组在 "knowledge" 键
# 下；包名回退为源文件名。
static func gpSynthesizeBundled(gpRaw: Dictionary, gpSource: String) -> GPKnowledgePack:
	var gpArr: Array = gpRaw.get("knowledge", []) as Array
	var gpSynth: Dictionary = {
		"schema_version": GPKnowledgePack.GP_SCHEMA_VERSION,
		"pack_name": str(gpRaw.get("pack_id", gpSource)),
		"cards": gpArr,
	}
	return GPKnowledgePack.gpFromDict(gpSynth)


# Every VALID standalone pack (order unspecified). Invalid files are skipped silently here —
# callers that owe the user an honest report use gpCollectAll instead.
# 全部**合法**独立卡包（顺序不保证）。非法文件在此静默跳过——欠用户一份诚实报告的调用方
# 请改用 gpCollectAll。
static func gpReadAll() -> Array[GPKnowledgePack]:
	var gpReport: Dictionary = gpCollectAll()
	return (gpReport.get("packs", []) as Array).filter(
		func(gpP: Variant) -> bool: return gpP is GPKnowledgePack) as Array[GPKnowledgePack]
