class_name GPSymbolSaveService
extends RefCounted
# Copyright © 2026 Jonson Wang
# The ONE save authority for user-authored symbols (ADR-55 batch 1B): find-existing /
# builtin-protect / id allocation / schema permission / normalization / registration /
# persistence, in the exact order the Make-Symbol dialog has always run. Both callers —
# GPMakeSymbolDialog (drawing app) and GPAtelierEditorView (atelier) — ride this service, so the
# naming iron law (ids allocated by GPSymbolNaming, never derived from names) and the store
# contract (one file per symbol under user://symbol_packs) live in exactly ONE place.
# 用户自建图元的**唯一**保存权威（ADR-55 批次 1B）：查重 / 内置保护 / id 分配 / schema 权限 /
# 归一化 / 注册 / 持久化，顺序与「生成图元」对话框一贯执行的完全一致。两个调用方 ——
# GPMakeSymbolDialog（绘图应用）与 GPAtelierEditorView（工坊）—— 都骑在本服务上，命名铁律
#（id 由 GPSymbolNaming 分配、绝不从名称推导）与存储契约（user://symbol_packs 一符号一文件）
# 由此只活在一处。
#
# WHY / 缘由：
# The dialog carried this flow inline; the atelier editor needs the same flow. Copying it would
# let the two paths drift (a naming-rule fix landing in one and not the other is exactly the
# bug class reviews keep catching). The dialog was NOT in the ADR-47 frozen budget table, so
# the extraction is budget-legal and NET-NEGATIVE there.
# 这套流程原先内联在对话框里；工坊编辑器需要同一流程。复制会让两条路径漂移（命名规则修复
# 只落一边不落另一边，正是审查反复抓到的那类缺陷）。对话框不在 ADR-47 冻结预算表内，抽取
# 合规且令其**净减行**。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# Run the full save flow. NEVER throws; the result dict carries the outcome:
# {"ok": bool, "def": GPSymbolDef | null, "hint": String (localized, ready to display)}.
# 执行完整保存流程。绝不抛错；结果字典承载结果：
# {"ok": bool, "def": GPSymbolDef | null, "hint": String（已本地化、可直接显示）}。
static func gpSave(gpName: String, gpDisplay: String, gpCat: String,
		gpShapes: Array[GPShape], gpAuthorPorts: Array,
		gpSchema: GPPropertySchema) -> Dictionary:
	var gpErr: Dictionary = _gpFail("")
	var gpNameClean: String = gpName.strip_edges()
	if gpNameClean == "":
		gpErr["hint"] = I18n.gpTr("make_symbol.name_empty")
		return gpErr
	if gpShapes.is_empty():
		gpErr["hint"] = I18n.gpTr("make_symbol.empty_shapes")
		return gpErr
	# The display name is a label only — fall back to the internal name when left empty.
	# 显示名仅作标签 —— 留空时回退为内部名称。
	var gpDisp: String = gpDisplay.strip_edges()
	if gpDisp == "":
		gpDisp = gpNameClean
	# Overwrite is decided by NAME + CATEGORY (the existing def's id is kept); a BUILT-IN hit
	# is refused outright (built-ins are read-only, decision D3). New symbols allocate the next
	# free id from the naming rule (C<CATEGORY><nnn>) — never derived from the name.
	# 覆盖由「名称 + 类别」判定（沿用已有 def 的 id）；内置命中直接拒绝（内置只读，决策 D3）。
	# 新建按命名规则（C<类别码><三位序号>）分配下一空闲 id —— 绝不从名称推导。
	var gpTarget: GPSymbolDef = GPSymbolLibrary.gpFindByNameAndCategory(gpNameClean, gpCat)
	var gpOverwrote: bool = false
	var gpId: String = ""
	if gpTarget != null and gpTarget.gpBuiltin:
		gpErr["hint"] = I18n.gpTr("make_symbol.builtin_protected")
		return gpErr
	if gpTarget != null:
		gpOverwrote = true
		gpId = gpTarget.gpId
	else:
		gpId = GPSymbolLibrary.gpAllocateCustomId(gpCat)
		if gpId == "":
			# Unknown source, not exhaustion — the sequence widens elastically (ADR-53).
			# 未知来源，而非类别用尽 —— 序号已弹性升宽（ADR-53）。
			gpErr["hint"] = I18n.gpTr("make_symbol.category_full",
				"Category %s has no free id left (999 used)") % GPSymbolNaming.gpCategoryCode(gpCat)
			return gpErr
	# Schema-level edit: registering / overwriting a symbol changes every project that uses the
	# library — the separate schema gate (not the instance-property gate).
	# schema 级编辑：注册 / 覆盖图元会影响所有使用该库的工程 —— 走独立 schema 闸门
	#（不是实例属性闸门）。
	if not GPPermissions.gpCanEditSchema():
		gpErr["hint"] = I18n.gpTr("perm.err_schema")
		return gpErr
	# Serialize the edited geometry (lossless, keeps Bézier handles) plus the author-space port
	# dicts; the edited type-layer template rides through normalization (empty -> legacy).
	# 序列化编辑后的几何（无损，保留贝塞尔手柄）与作者空间端口字典；类型层模板随归一化
	#（空 -> 旧行为）。
	var gpRaw: Dictionary = {
		"id": gpId,
		"display_name": gpDisp,
		"category": gpCat,
		"shapes": GPShapeSpec.gpEditSpec(gpShapes),
		"ports": gpAuthorPorts,
		"attrs_schema": {},
		"schema": (gpSchema.gpToDict()["fields"] if gpSchema != null and not gpSchema.gpFields.is_empty() else []),
	}
	var gpNewDef: GPSymbolDef = GPSymbolNormalizer.gpNormalizeSymbol(gpRaw, gpCat, {})
	GPSymbolLibrary.gpRegisterDefs([gpNewDef])
	_gpPersist(gpNewDef)
	var gpKey: String = "make_symbol.saved_over" if gpOverwrote else "make_symbol.saved_new"
	return {"ok": true, "def": gpNewDef, "hint": I18n.gpTr(gpKey) % gpNewDef.gpId}


# A not-ok result skeleton (hint filled in by the caller branch).
# 一次 not-ok 结果骨架（hint 由调用分支填入）。
static func _gpFail(gpHint: String) -> Dictionary:
	return {"ok": false, "def": null, "hint": gpHint}


# Persist a def as a single-symbol user pack under user://symbol_packs/<id>.json.
# 把单个图元 def 持久化为 user://symbol_packs/<id>.json 用户包。
static func _gpPersist(gpNewDef: GPSymbolDef) -> void:
	# The directory and the file format both belong to the io layer (GPSymbolPackStore); the
	# service only assembles the pack. Writing goes through GPFileGateway so the null check and
	# the parent-directory creation are not re-invented (ADR-2).
	# 目录与文件格式都属 io 层（GPSymbolPackStore）；本服务只组装包。写盘经 GPFileGateway，
	# 使空判断与父目录创建不必在此再发明一遍（ADR-2）。
	var gpPack: GPSymbolPack = GPSymbolPack.new()
	gpPack.gpPackId = "user_%s" % gpNewDef.gpId
	gpPack.gpName = gpNewDef.gpDisplayName
	gpPack.gpVersion = "1.0"
	# Append (NOT a literal assignment): an untyped array literal must not be assigned
	# wholesale to the typed Array[GPSymbolDef] member (runtime type error).
	# 用 append（勿用字面量整体赋值）：无类型数组字面量不能整体赋给强类型 Array[GPSymbolDef] 成员。
	gpPack.gpSymbols.append(gpNewDef)
	var gpPath: String = "%s/%s.json" % [GPSymbolPackStore.GP_DIR, gpNewDef.gpId]
	if not GPFileGateway.gpWriteText(gpPath, JSON.stringify(gpPack.gpToDict(), "", true)):
		push_warning("GPSymbolSaveService: cannot write %s" % gpPath)
