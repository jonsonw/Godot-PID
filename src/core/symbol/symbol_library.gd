class_name GPSymbolLibrary
extends RefCounted

# Symbol library: discovers and loads all symbol packs.
# 符号库：发现并加载所有图元包。
# Auto-discovers packs from src/core/symbol_packs/ directory.
# 自动发现 src/core/symbol_packs/ 目录下的所有图元包。
# Coding rule: every variable must declare its type explicitly.
# 编码规范：所有变量均显式声明类型。

# Session-scoped defs registered at runtime (e.g. exported from the symbol editor).
# 运行期注册的会话级图元定义（例如由图元编辑器导出）。
# Kept in memory only.
# 仅驻留内存。
static var _gpExtraDefs: Array[GPSymbolDef] = []

# Cached default definitions to avoid reloading on every call.
# 缓存默认定义，避免每次调用都重新加载。
static var _gpCachedDefs: Array[GPSymbolDef] = []
static var _gpCacheValid: bool = false

# Number of built-in defs currently in _gpCachedDefs; everything at or after this
# index is a runtime-registered extra that gpRegisterDefs() / gpClearRegistered() patch
# in place (no pack reload).
# 当前 _gpCachedDefs 中内置图元的数量；此下标及之后均为运行期注册的额外项，
# 由 gpRegisterDefs() / gpClearRegistered() 原地修补（无需重载图元包）。
static var _gpBuiltinCount: int = 0

# P0-5: per-document symbol scale. The A1 rebase doubled the DATA (GP_NOMINAL + pack
# manifests). A pre-A1 archive has no per-node size, so it must render its symbols at the
# A3-era scale (0.5 of the new data) or every old drawing opens with everything twice as
# large. The scale is applied to the SHARED def objects, so every consumer (canvas, hit
# test, mount resolver, print model, exporters) sees the right footprint without touching
# the 40+ gpDefaultSize call sites. One document is active at a time; the active sheet
# supplies the scale.
# P0-5：每文档图元尺度。A1 重定基把**数据**翻倍（GP_NOMINAL + 包 manifest）。A1 之前的
# 存档没有逐节点尺寸，故必须按 A3 时代尺度（新数据的 0.5）渲染，否则旧图一打开就全部
# 放大一倍。尺度施加在**共享**的 def 对象上，使画布/命中/挂载/打印/导出全都看到正确
# 包络，而无需改 40 余处 gpDefaultSize 调用点。同一时刻只有一个活动文档，尺度由活动图纸给出。
static var gpDocSizeScale: float = 1.0

# Unscaled base envelope per def id, captured when the cache is built / a def is registered.
# The scale is ALWAYS applied as base * gpDocSizeScale, never compounded.
# 每个 def id 的**未缩放**基准包络，在缓存构建 / def 注册时捕获。尺度恒按 base * scale
# 施加，绝不复利。
static var _gpBaseSizes: Dictionary = {}

# Persistence seam (ADR-2 / ADR-10, 2026-11-06). Core owns the registry but may not open a file,
# so the two disk operations it needs are named here as Callables and filled in by the composition
# root with GPSymbolPackStore. This is the same move as GPLocalizer, applied to symbol storage.
# 持久化缝（ADR-2 / ADR-10，2026-11-06）。core 持有登记表但不可开文件，故它需要的两个磁盘操作在此
# 声明为 Callable，由组合根用 GPSymbolPackStore 填入。这与 GPLocalizer 是同一手法，用在图元存储上。
#
# DEFAULT IS "NO PERSISTENCE", ON PURPOSE / 默认刻意是"无持久化"：
# With nothing installed a read yields nothing and a delete succeeds — exactly what a bare
# headless run should see, and exactly what the old code did when the directory did not exist.
# 未装入时读取为空、删除成功 —— 这正是裸 headless 运行应有的样子，也正是旧代码在目录不存在时的行为。
static var _gpPackReader: Callable = Callable()
static var _gpPackDeleter: Callable = Callable()


# Install the persistence seam. Called ONCE by the composition root (ui/shell/main_window.gd
# `_ready`, before the first gpLoadUserPacks) with GPSymbolPackStore bound to it.
# 装入持久化缝。由组合根（ui/shell/main_window.gd 的 `_ready`，在首次 gpLoadUserPacks 之前）调用
# **一次**，绑定 GPSymbolPackStore。
static func gpSetPackStore(gpReader: Callable, gpDeleter: Callable) -> void:
	_gpPackReader = gpReader
	_gpPackDeleter = gpDeleter


# Drop the persistence seam, restoring "no persistence". Used by tests that must prove the
# fallback without leaving the app unable to save symbols.
# 卸下持久化缝，恢复"无持久化"。供需要证明回退路径的测试使用。
static func gpClearPackStore() -> void:
	_gpPackReader = Callable()
	_gpPackDeleter = Callable()


# Whether a real persistence layer is installed (i.e. the app is running, not a bare script).
# 是否已装入真实持久化层（即处于应用运行态，而非裸脚本）。
static func gpHasPackStore() -> bool:
	return _gpPackReader.is_valid()


# Return the default built-in symbol definitions.
# 返回默认内置图元定义。
# IMPORTANT: the returned array has a STABLE IDENTITY — it is refreshed in place
# (clear + re-append) instead of being replaced by a brand-new array. Every caller
# that captured an earlier reference (main window, left palette, graph binder)
# therefore transparently observes later registrations.
# 重要：返回数组的身份是「稳定的」——它以原地方式刷新（清空 + 重新追加）而非整体替换。
# 因此任何持有早期引用的调用方（主窗口、左图元库、图绑定器）都能透明地看到后续注册。
# Returning a fresh array here would silently freeze those holders on stale
# GPSymbolDef objects, and no amount of downstream re-binding could recover them.
# 若此处改为返回新数组，那些持有者会静默地停留在过期的 GPSymbolDef 对象上，
# 下游无论如何重绑都无法挽回。
static func gpDefaultDefs() -> Array[GPSymbolDef]:
	if not _gpCacheValid:
		_gpRebuildCache()
	return _gpCachedDefs


# Apply the active document's symbol scale to every cached def (P0-5). 1.0 = A1-rebased
# data; 0.5 = a pre-A1 archive whose symbols were authored against the A3-era envelopes.
# Idempotent: each write is base * scale, never current * factor.
# 把活动文档的图元尺度施加到每个缓存 def（P0-5）。1.0 = A1 重定基数据；0.5 = A1 之前、
# 图元按 A3 时代包络绘制的存档。幂等：每次写 base * scale，绝不写 current * factor。
static func gpSetDocSizeScale(gpScale: float) -> void:
	gpDocSizeScale = clampf(gpScale, 0.1, 10.0)
	if not _gpCacheValid:
		_gpRebuildCache()
	for gpD in _gpCachedDefs:
		if gpD == null:
			continue
		var gpBase: Variant = _gpBaseSizes.get(gpD.gpId, null)
		if gpBase is Vector2:
			gpD.gpDefaultSize = (gpBase as Vector2) * gpDocSizeScale


# Rebuild the cached defs array in place, preserving its identity.
# 原地重建缓存定义数组，保持其身份不变。
# Built-ins first, then user-authored defs, so custom symbols are easy to spot.
# 先内置图元，再用户自建图元，便于识别自定义图元。
# _gpBuiltinCount records where the extra segment begins so later in-place updates
# (gpRegisterDefs() / gpClearRegistered()) can patch the SAME array instead of reloading
# every pack — that reload froze headless validation and is an O(n^2) regression in the
# editor when several symbols are exported in a row.
# _gpBuiltinCount 记录额外段起点，使后续原地更新（gpRegisterDefs() / gpClearRegistered()）
# 能就地修补同一数组而非重载所有包——该重载会冻结 headless 校验，也是编辑器里连续
# 导出多个图元时的 O(n^2) 性能回归。
static func _gpRebuildCache() -> void:
	var gpBuiltin: Array[GPSymbolDef] = _gpLoadAllPacks()
	_gpCachedDefs.clear()
	_gpCachedDefs.append_array(gpBuiltin)
	_gpBuiltinCount = _gpCachedDefs.size()
	_gpCachedDefs.append_array(_gpExtraDefs)
	# Capture the authored (unscaled) envelope BEFORE applying the document scale, so
	# switching documents never compounds.
	# 在施加文档尺度**之前**捕获作者（未缩放）包络，使切换文档不会复利。
	_gpBaseSizes.clear()
	for gpD in _gpCachedDefs:
		if gpD != null:
			_gpBaseSizes[gpD.gpId] = gpD.gpDefaultSize
	_gpApplyCacheScale()
	_gpCacheValid = true


# Apply gpDocSizeScale to the cache without rebuilding it.
# 不重建缓存，仅施加 gpDocSizeScale。
static func _gpApplyCacheScale() -> void:
	for gpD in _gpCachedDefs:
		if gpD == null:
			continue
		var gpBase: Variant = _gpBaseSizes.get(gpD.gpId, null)
		if gpBase is Vector2:
			gpD.gpDefaultSize = (gpBase as Vector2) * gpDocSizeScale


# Load all symbol packs from src/core/symbol_packs/.
# 从 src/core/symbol_packs/ 加载所有图元包。
static func _gpLoadAllPacks() -> Array[GPSymbolDef]:
	var gpOut: Array[GPSymbolDef] = []
	# Load the DEXPI C01 pack (24 symbols) — the v0.1 standard set. The ISO 10628 pack
	# was REMOVED in the same release (see plan Phase 3): keeping two "standard" sets would
	# double every valve in the palette and blur which set the editor actually stands behind.
	# 加载 DEXPI C01 图元包（24 个图元）—— v0.1 标准集。ISO 10628 包在同一次发布中**移除**
	#（见计划 Phase 3）：同时保留两套「标准」会让调色板里每个阀门出现两次，也模糊了
	# 编辑器究竟以哪套为准。
	var gpDexpiPack: Array[GPSymbolDef] = GPSymbolPackDexpi.gpDefs()
	# Decision D3: built-in library symbols are read-only. The dialog derives a fresh
	# C-rule copy (C<CATEGORY><nnn>) instead of overwriting them, so flag them at load time.
	# 决策 D3：内置库图元只读。对话框派生一枚新的 C 规则副本（C<类别码><三位序号>）
	# 而非覆盖原图元，故在加载时标记。
	for gpD in gpDexpiPack:
		gpD.gpBuiltin = true
	gpOut.append_array(gpDexpiPack)
	# Annotation templates (stage 2): one template + one policy row each, geometry produced
	# by the generator registry. Built-in per decision D3 (read-only in the library).
	# 注释类模板（阶段 2）：各自为「一行模板 + 一行策略」，几何由生成器注册表产出。
	# 按决策 D3 标记内置（库内只读）。
	var gpAnno: Array[GPSymbolDef] = GPSymbolAnnotationTemplates.gpDefs()
	for gpD in gpAnno:
		gpD.gpBuiltin = true
	gpOut.append_array(gpAnno)
	# Off-page connectors (ADR-43 D3 / W12-S2): hand-written like the annotation templates, for
	# the same reason — their reference text is derived at render time, which only a generator
	# can feed to BOTH the canvas and the print model.
	# 跨图纸连接符（ADR-43 D3 / W12-S2）：与注释模板一样手写，理由相同 —— 其交叉编号在渲染期
	# 推导，只有生成器能同时喂给画布与打印模型。
	var gpOffPage: Array[GPSymbolDef] = GPSymbolPackOffpage.gpDefs()
	for gpD in gpOffPage:
		gpD.gpBuiltin = true
	gpOut.append_array(gpOffPage)
	return gpOut


# Register runtime symbol definitions (symbol editor export path).
# 注册运行期图元定义（图元编辑器导出路径）。
# Re-registering an existing id replaces it, so re-exporting the same symbol updates in place.
# 重复注册同一 id 会覆盖原有项，因此重新导出同名图元即为原地更新。
static func gpRegisterDefs(gpDefs: Array[GPSymbolDef]) -> void:
	# Ensure the cache exists before patching it in place.
	# 原地修补前确保缓存已存在。
	if not _gpCacheValid:
		_gpRebuildCache()
	for gpD in gpDefs:
		if gpD == null:
			continue
		# A runtime-registered def arrives in DOCUMENT space: the symbol editor / archive
		# already sees (and writes) the active document's scale. Capture the unscaled base by
		# dividing it back out, then leave the def at its authored apparent size — applying
		# the scale again here is what would double-shrink a legacy project's user packs.
		# 运行期注册的 def 是**文档空间**：图元编辑器 / 存档已经看到（并写出）活动文档的
		# 尺度。用除法还原基准包络，然后让 def 保持它被作者给定的观感尺寸 —— 在此再乘一次
		# 尺度，正是旧档用户包被二次缩小的原因。
		var gpScale: float = maxf(gpDocSizeScale, 0.0001)
		_gpBaseSizes[gpD.gpId] = (gpD.gpDefaultSize as Vector2) / gpScale
		var gpIdx: int = _gpIndexOfId(gpD.gpId)
		if gpIdx >= 0:
 # Replace in BOTH the extra slot and the cached array (same identity), so
 # every holder of the array reference transparently observes the new object.
 # 同时替换额外槽与缓存数组（同一身份），使持有该数组引用的调用方都能
 # 透明看到新对象。
			_gpExtraDefs[gpIdx] = gpD
			_gpCachedDefs[_gpBuiltinCount + gpIdx] = gpD
		else:
 # Append to BOTH so every holder of the array identity sees it immediately.
 # 同时追加到两处，使持有该数组身份的调用方立即看到。
			_gpExtraDefs.append(gpD)
			_gpCachedDefs.append(gpD)
	# The cached array is already fresh — no full pack reload needed.
	# 缓存数组已是最新，无需全量重载图元包。
	_gpCacheValid = true


# Drop all runtime-registered definitions (used by tests and "reset library" actions).
# 清空所有运行期注册的定义（供测试与「重置图元库」使用）。
static func gpClearRegistered() -> void:
	# Drop the base-size entries for the runtime segment before truncating it, so a later
	# cache rebuild cannot resurrect a stale envelope for an id that is gone.
	# 在截断运行期段之前清掉其基准尺寸，使后续缓存重建不会为已消失的 id 复活旧包络。
	for gpI in range(_gpBuiltinCount, _gpCachedDefs.size()):
		var gpD: GPSymbolDef = _gpCachedDefs[gpI]
		if gpD != null:
			_gpBaseSizes.erase(gpD.gpId)
	_gpExtraDefs.clear()
	# Keep only the built-in segment of the cached array (same identity), so holders
	# observe the reset without a full pack reload.
	# 仅保留缓存数组中的内置段（同一身份），使持有者无需全量重载即可看到重置。
	_gpCachedDefs.resize(_gpBuiltinCount)
	_gpCacheValid = true


# Delete a user-authored symbol from the library entirely: drop it from the runtime
# registrations AND delete its persisted pack file so it does not re-appear on restart.
# 彻底删除一个用户自建图元：从运行期注册移除，并删除其持久化包文件，使其重启后不再出现。
# Returns true only when a user symbol was actually removed; returns false if the id is
# unknown or belongs to a built-in (read-only) symbol, which must never be deleted.
# 仅当确有用户图元被移除时返回 true；若 id 未知或属于内置（只读）图元则返回 false（内置永不可删）。
static func gpDeleteDef(gpId: String) -> bool:
	if not _gpCacheValid:
		_gpRebuildCache()
	# Only user-authored defs are deletable. Built-ins (ISO 10628) are read-only per
	# decision D3, and they have no persisted user pack file to remove anyway.
	# 仅用户自建图元可删。内置（ISO 10628）按决策 D3 只读，且本无持久化用户包文件。
	var gpExtraIdx: int = _gpIndexOfId(gpId)
	if gpExtraIdx < 0:
		return false
	var gpDef: GPSymbolDef = _gpExtraDefs[gpExtraIdx]
	if gpDef.gpBuiltin:
		return false
	# Remove in place from BOTH arrays, preserving their shared identity so every holder
	# (main window, left palette, graph binder) transparently observes the removal — this
	# is exactly the gpRegisterDefs() surgery performed in reverse. Because gpDefaultDefs()
	# hands out the SAME array identity, the toolbar's gpDefs() list shrinks too.
	# 同时原地移除两数组中的元素，保持共享身份不变，使所有持有者（主窗口、左图元库、
	# 图绑定器）都能透明看到本次删除 —— 正是 gpRegisterDefs() 的逆操作。由于 gpDefaultDefs()
	# 始终交出同一数组身份，工具栏的 gpDefs() 列表也随之缩减。
	_gpExtraDefs.remove_at(gpExtraIdx)
	_gpCachedDefs.remove_at(_gpBuiltinCount + gpExtraIdx)
	_gpCacheValid = true
	# Ask the persistence seam to delete the stored pack for this id. With no seam installed there
	# is no stored pack, so the removal of the in-memory def above is the whole job.
	# 请持久化缝删除该 id 的存档。未装入缝时本无存档，故上面那次内存移除即是全部工作。
	if _gpPackDeleter.is_valid() and not bool(_gpPackDeleter.call(gpId)):
		push_warning("GPSymbolLibrary: failed to delete user pack for %s" % gpId)
		return false
	return true


# Return every persisted user pack, read through the persistence seam.
# 经持久化缝读出全部持久化用户包。
# No registration: this is the shared reader used by both gpLoadUserPacks (which then registers
# the symbols into the live library) and gpUserPacks (which hands them to the save/export path so
# they can be embedded into the *.pid.json file).
# 不做注册：这是被 gpLoadUserPacks()（随后把图元注册进活动图元库）与 gpUserPacks()（交给存盘/导出
# 路径、以便嵌入 *.pid.json）共用的读取器。
# The FILE FORMAT lives in the io layer (GPSymbolPackStore): core asks for packs, not for JSON.
# 文件格式属于 io 层（GPSymbolPackStore）：core 要的是包，不是 JSON。
static func _gpReadUserPackFiles() -> Array[GPSymbolPack]:
	if not _gpPackReader.is_valid():
		return []
	var gpRead: Variant = _gpPackReader.call()
	if not (gpRead is Array):
		return []
	var gpPacks: Array[GPSymbolPack] = []
	for gpItem in gpRead as Array:
		if gpItem is GPSymbolPack:
			gpPacks.append(gpItem as GPSymbolPack)
	return gpPacks


# Return the user-authored symbol packs currently persisted on disk.
# 返回当前持久化于磁盘的用户自建图元包。
# The save/export path calls this to embed custom symbols into the *.pid.json so the
# file is self-contained and re-openable on any machine without the separate
# user://symbol_packs/ files (data sovereignty).
# 存盘/导出路径调用它把自定义图元嵌入 *.pid.json，使文件自包含、可在任意机器
# 重新打开而无需单独的 user://symbol_packs/ 文件（数据主权）。
static func gpUserPacks() -> Array[GPSymbolPack]:
	return _gpReadUserPackFiles()


# Load every persisted user pack back into the live library.
# 把所有持久化用户图元包读回活动图元库。
# Called once at startup (see main_window._ready()) so symbols authored in a previous
# session re-appear in the left palette and on the canvas after a restart.
# 启动时调用一次（见 main_window._ready()），使上一会话中自建的图元在重启后
# 重新出现在左侧图元库与画布中。
# Returns the number of symbol definitions restored.
# 返回恢复出的图元定义数量。
static func gpLoadUserPacks() -> int:
	var gpPacks: Array[GPSymbolPack] = _gpReadUserPackFiles()
	var gpRestoredDefs: Array[GPSymbolDef] = []
	for gpPack in gpPacks:
		for gpSym in gpPack.gpSymbols:
			# Canonicalize on load: packs written before the import-dialog fix carry raw
			# author-space forms (whatever default_size the source had); this heals them
			# to the category envelope without a data migration.
			# 载入即归一：修复前写出的包携带裸作者空间形态（源文件任意的 default_size），
			# 此处治愈为类别包络，无需数据迁移。
			gpRestoredDefs.append(gpCanonicalize(gpSym as GPSymbolDef))
	# Register in one batch so the cache is invalidated only once.
	# 一次性批量注册，使缓存仅失效一次。
	if gpRestoredDefs.size() > 0:
		gpRegisterDefs(gpRestoredDefs)
	return gpRestoredDefs.size()


# Canonicalize a RAW pack-sourced def (unit-box shapes, 0..1 ports, whatever default_size
# the source file carried) into the canonical form every registration path must produce:
# the category nominal envelope decides the size, attach points follow the category table.
# 把包源**裸** def（单位框形状、0..1 端口、源文件携带的任意 default_size）规范化为每个
# 注册路径都必须产出的规范形：尺寸由类别标称包络决定，锚点随类别表。
# The recipe is the proven denormalize->normalize round trip (the same one the built-in
# edit-derive uses); on an already-canonical def it is exact (unit frame in, unit frame
# out), so calling it twice is harmless. EXPLICIT-size defs pass through untouched —
# their size is author intent, never re-fit.
# 配方是已验证的 denormalize->normalize 往返（与内置图元编辑派生同一式）；对已规范 def
# 精确幂等（单位框进、单位框出），重复调用无害。EXPLICIT 尺寸 def 原样直通 ——
# 其尺寸是作者意图，绝不重拟合。
static func gpCanonicalize(gpRaw: GPSymbolDef) -> GPSymbolDef:
	if gpRaw.gpSizeMode == GPSymbolDef.GP_SIZE_MODE_EXPLICIT:
		return gpRaw
	var gpCanon: GPSymbolDef = GPSymbolNormalizer.gpNormalizeSymbol(
		GPSymbolNormalizer.gpDenormalizeSymbol(gpRaw), gpRaw.gpCategory, {})
	# Fields the normalizer does not manage keep the raw def's identity/policy values.
	# 归一器不管理的字段以裸 def 的标识/策略取值为准。
	gpCanon.gpId = gpRaw.gpId
	gpCanon.gpBuiltin = gpRaw.gpBuiltin
	gpCanon.gpIconPath = gpRaw.gpIconPath
	gpCanon.gpTagPrefix = gpRaw.gpTagPrefix
	gpCanon.gpLabelFormat = gpRaw.gpLabelFormat
	gpCanon.gpLabelAnchor = gpRaw.gpLabelAnchor
	gpCanon.gpMountKind = gpRaw.gpMountKind
	gpCanon.gpMountFit = gpRaw.gpMountFit.duplicate()
	gpCanon.gpBaseMountRot = gpRaw.gpBaseMountRot
	return gpCanon


# Batch form of gpCanonicalize(): the one call every batch registration path makes, so no
# path can skip the canonical-form invariant. See gpCanonicalize for the per-def contract
# (EXPLICIT-size defs pass through untouched).
# gpCanonicalize() 的批量形式：每个批量注册路径都走这一行调用，任何路径都无法绕过
# 规范形不变量。逐条契约见 gpCanonicalize（EXPLICIT 尺寸 def 原样直通）。
static func gpCanonicalizeAll(gpDefs: Array[GPSymbolDef]) -> Array[GPSymbolDef]:
	var gpOut: Array[GPSymbolDef] = []
	for gpD in gpDefs:
		gpOut.append(gpCanonicalize(gpD))
	return gpOut


# Look up one definition by id across built-ins, packs and runtime registrations.
# 跨内置图元、图元包与运行期注册按 id 查找单个定义。
# Migration-tolerant in BOTH directions (ADR-53): the wanted id is migrated first (a
# pre-rule "centrifugal_pump" or pre-v2 "DPUMP001" resolves to its v2 spelling), AND a def
# still registered under a legacy spelling matches a v2 lookup via its own migration — so
# user packs authored before ADR-53 keep resolving without touching their files.
# 双向迁移兼容（ADR-53）：查找 id 先迁移（规则前的 "centrifugal_pump"、v2 前的 "DPUMP001"
# 解析到其 v2 拼写），同时仍以旧拼写注册的定义经其自身迁移匹配 v2 查找 —— ADR-53 之前
# 制作的用户包不改文件即继续可解析。
static func gpFindById(gpId: String) -> GPSymbolDef:
	var gpWant: String = GPSymbolNaming.gpMigrate(gpId)
	for gpD in gpDefaultDefs():
		if gpD.gpId == gpWant:
			return gpD
	# Miss path only: a def registered under a legacy/pre-rule spelling ("CVALVE001")
	# matches a v2 lookup ("UC-VALVE-001") through its own migration; the raw id and the
	# migrated want cover the remaining asymmetric cases. The fast path above never pays
	# this scan.
	# 仅未命中路径：以旧拼写/规则前拼写注册的定义（"CVALVE001"）经其自身迁移匹配 v2 查找
	#（"UC-VALVE-001"）；原始 id 与迁移后的 want 覆盖其余不对称情形。上方快路径不付此扫描。
	for gpD in gpDefaultDefs():
		if gpD.gpId == gpId:
			return gpD
		if GPSymbolNaming.gpMigrate(gpD.gpId) == gpWant:
			return gpD
	return null


# Every id currently in the library, MIGRATED to the canonical v2 form. Feeds
# GPSymbolNaming.gpAllocate() so a freshly allocated id cannot collide with one that is
# already taken — including pre-v2 ids still registered under their legacy spelling (a
# user pack authored before ADR-53): without the migrate-normalize here, allocating
# "UC-VALVE-001" would not count the legacy "UC-VALVE-001" def and the two would coexist as
# semantic duplicates.
# 图元库中当前的全部 id，**先迁移归一**为 v2 规范形态。供 GPSymbolNaming.gpAllocate() 使用，
# 使新分配的 id 不会与已有者冲突 —— 包括仍以旧拼写注册的 v2 前 id（ADR-53 之前的用户包）：
# 若此处不做迁移归一，分配 "UC-VALVE-001" 时不会计入旧 "UC-VALVE-001" 定义，两者将作为语义
# 重复并存。
static func gpTakenIds() -> Array[String]:
	var gpOut: Array[String] = []
	for gpD in gpDefaultDefs():
		var gpCanon: String = GPSymbolNaming.gpMigrate(gpD.gpId)
		if not gpOut.has(gpCanon):
			gpOut.append(gpCanon)
	return gpOut


# Find a definition by display name + category. Id uniqueness no longer follows the name
# (ids are now L/C + category + sequence), so "does this symbol already exist?" must be
# answered by the name the user typed, not by an id derived from it.
# 按显示名 + 类别查找定义。id 的唯一性不再跟随名称（id 现为 L/C + 类别 + 序号），
# 因此「该图元是否已存在」必须由用户键入的名称判定，而非由名称导出的 id。
static func gpFindByNameAndCategory(gpName: String, gpCategory: String) -> GPSymbolDef:
	for gpD in gpDefaultDefs():
		if gpD.gpDisplayName == gpName and gpD.gpCategory == gpCategory:
			return gpD
	return null


# Allocate the next free id for a NEW symbol of the given category, following the project
# rule v2 (UC-<CATEGORY>-<nnn> for end-user symbols, ADR-53).
# 按项目规则 v2 为指定类别的新建图元分配下一个可用 id（终端用户为 UC-<类别码>-<序号>，ADR-53）。
# Returns "" when the source code is unknown (not in GP_SOURCES).
# 来源码未知（不在 GP_SOURCES 中）时返回 ""。
static func gpAllocateCustomId(gpCategory: String) -> String:
	return GPSymbolNaming.gpAllocate(GPSymbolNaming.GP_SOURCE_USER, gpCategory, gpTakenIds())


# Internal: index of a runtime-registered def by id, or -1.
# 内部：按 id 查找运行期注册定义的下标，找不到返回 -1。
static func _gpIndexOfId(gpId: String) -> int:
	for gpI in range(_gpExtraDefs.size()):
		if _gpExtraDefs[gpI].gpId == gpId:
			return gpI
	return -1


# Group the default defs by category. The left palette injects one collapsible
# section per category from this map.
# 按类目分组默认图元。左栏据此为每个类目注入一个可折叠分组。
static func list_by_category() -> Dictionary:
	var gpOut: Dictionary = {}
	for gpD in gpDefaultDefs():
		if not gpOut.has(gpD.gpCategory):
			gpOut[gpD.gpCategory] = []
		gpOut[gpD.gpCategory].append(gpD)
	return gpOut


# Fuzzy match by display name / id / category (case-insensitive substring).
# 按显示名 / id / 类目做不区分大小写的子串匹配。
static func search(gpQ: String) -> Array[GPSymbolDef]:
	var gpOut: Array[GPSymbolDef] = []
	var gpNeedle: String = gpQ.strip_edges().to_lower()
	if gpNeedle == "":
		return gpDefaultDefs()
	for gpD in gpDefaultDefs():
		var gpHay: String = "%s %s %s" % [gpD.gpDisplayName, gpD.gpId, gpD.gpCategory]
		if gpHay.to_lower().contains(gpNeedle):
			gpOut.append(gpD)
	return gpOut
