class_name GPEditService
extends RefCounted
# Application editing service: user intent -> undoable command .
# 应用编辑服务：把用户意图翻译成可撤销的命令。
#
# Why this layer exists / 本层存在理由:
# place, connect, draw-commit), mixing "what the user asked for" with "how the canvas
# keeps itself in sync". This service is where that split lands: the canvas now asks
# "delete this selection" and gets a plain bool back, while the model mutation, the id
# allocation and the undo record are made here — with no reference to any widget.
# 每项用户可见的编辑原先都是 GPCanvas2D 里的内联代码（删除 / 复制 / 放置 / 连线 / 提交绘图），
# 把「用户要什么」与「画布如何自同步」混在一起。本服务就是那条分界线：画布现在只问
# 「删除这个选择集」并拿回一个 bool，而模型改动、id 分配与撤销记录都在此处完成 ——
# 全程不引用任何控件。
#
# Boundary / 边界:
# Model-only. Nothing here touches GPCanvas2D, GPEventBus or any node: mutations travel
# and view-only consequences (selection, mode, repaint) stay with the caller that owns
# them. That is what lets the whole service be unit-tested without a scene tree.
# 仅模型层。此处不触碰 GPCanvas2D、GPEventBus 或任何节点：改动经 GPPIDGraph.gpGraphChanged
# 到达视图（画布已在 M2 桥接），而纯视图后果（选择集、模式、重绘）留给持有它们的调用方。
# 这正是整个服务无需场景树即可单测的原因。
#
# M6 (PIDDocumentManager) will own one instance per document; until then the canvas holds it.
# M6（PIDDocumentManager）将为每个文档持有一份；在此之前由画布持有。

# What every command receives. Rebuilt whenever the displayed graph changes.
# 每条命令拿到的依赖。所显示图变化时重建。
var gpCtx: GPCommandContext = GPCommandContext.new()

# Emitted after a line number edit COMMITTED (user feedback 2026-11-04): the shell listens
# on every sheet's service to propagate the change to the cross-sheet continuation edge.
# The service itself stays sheet-local — it knows nothing about links or peer sheets.
# 管线号编辑**落账**后发射（用户反馈 2026-11-04）：外壳监听每张图纸的服务，把改动传播到
# 跨图纸延续边。服务本身保持单图纸 —— 对 link 与对端一无所知。
signal gpEdgeTagCommitted(gpEdgeId: String, gpOldTag: String, gpNewTag: String)

# Emitted after LINE ATTRIBUTES committed (user feedback 2026-11-04, round 2): the shell
# listens on every sheet's service to propagate them to the followed continuation edge.
# "tag" is never listed — a number edit goes out through gpEdgeTagCommitted instead. The
# batch blind-write gpSetEdgeAttrs (the propagation's own downstream write) does NOT emit,
# so a propagated write can never fan out again.
# 管线**属性**落账后发射（用户反馈 2026-11-04 第二轮）：外壳监听每张图纸的服务，把它们传播
# 到跟随中的延续边。"tag" 永不出现在列表里 —— 编号编辑经 gpEdgeTagCommitted 出场。批量盲写
# gpSetEdgeAttrs（传播自身的下游写入）**不**发射，故传播写入绝不会再扇出。
signal gpEdgeAttrsCommitted(gpEdgeId: String, gpKeys: Array[String])

# Emitted after an edge was DRAWN (user feedback 2026-11-04, round 3): the shell listens on
# every sheet's service so a new pipe touching a B-end twin connector pulls its source's
# attribute block + number immediately — follow mode is ON by default, and without this pull
# the panel (which displays the locked SOURCE values) would mask the drift until the next
# source edit. Still sheet-local: the signal carries only the edge id, never link knowledge.
# 一条边**画成**后发射（用户反馈 2026-11-04 第三轮）：外壳监听每张图纸的服务，使触及 B 端
# 孪生连接符的新管线**立即**拉取源端属性块与编号 —— 跟随模式默认开启，若无此拉取，面板
#（锁定显示**源端**值）会掩盖漂移直到下一次源端编辑。仍是单图纸语义：信号只带边 id，
# 绝不携带 link 知识。
signal gpEdgeCreated(gpEdgeId: String)

# Undo/redo history for this document.
# 本文档的撤销 / 重做历史。
var gpStack: GPCommandStack = GPCommandStack.new()

# A2 (W12 closure plan §4.2): the container-level link-store handle, injected by the shell
# once per canvas. When non-null, every successful cross-sheet command ends with ONE
# gpTouch() so the store's single `gpChanged` signal drives snapshot/ dirty/ repaints —
# callers no longer have to remember to refresh (D03 root cause). Null in headless tests
# that drive the stack directly.
# A2（W12 收口方案 §4.2）：容器级 link store 句柄，由外壳逐画布注入。非空时，每条成功的
# 跨图纸命令以**一次** gpTouch() 收尾，store 的单个 gpChanged 信号统一驱动快照/脏标记/
# 重绘 —— 调用方不再需要「记得」刷新（D03 病根）。headless 直驱栈的测试中为 null。
var gpLinkStore: GPOffPageStore = null

# Machine-readable reason the most recent edge intent refused ("" when it succeeded). The canvas
# translates it through i18n for the status bar; the service itself never touches a widget.
# 最近一次连线意图拒绝执行的机器可读原因（成功时为 ""）。画布经 i18n 翻译后显示到状态栏；
# 服务本身绝不触碰控件。
var gpLastRefusal: String = ""

# Human detail that goes with gpLastRefusal (e.g. "第 3 段（管线号）：应为 4 位数字").
# 与 gpLastRefusal 配套的人类明细（如「第 3 段（管线号）：应为 4 位数字」）。
var gpLastRefusalDetail: String = ""

# How many cross-sheet connectors the most recent gpCopySelection() had their link_id STRIPPED
# from (D11): a pasted copy must be an UNCONNECTED connector — it never inherits the original's
# cross-drawing link. The UI surfaces this as a status note.
# 最近一次 gpCopySelection() 里被**剥离** link_id 的跨图纸连接符数量（D11）：粘贴出的副本必须是
# **未连接**连接符 —— 绝不继承原件的跨图纸连接。UI 把它作为状态提示呈现。
var gpLastCopyStrippedLinks: int = 0

# Old->new mapping produced by the most recent gpRenumberTags(), so the shell can offer the
# audit CSV. Empty when no renumbering has run.
# 最近一次 gpRenumberTags() 产生的「旧→新」映射，供外壳提供对照表 CSV。
# 未执行过重编号时为空。
var gpLastTagMapping: Array[Dictionary] = []

# Edge ids whose endpoint was downgraded to the node centre by the most recent
# into the "ports went missing" warning.
# 外壳据此把非空列表转成「端口缺失」警告。
var gpLastSwapWarning: Array[String] = []


# Point the service at a (new) graph. The old history is dropped: undo must never reach
# back into a graph that is no longer displayed.
# 把服务指向（新的）图。旧历史被丢弃：撤销绝不能回到已不再显示的图。
# [param gpGraph] the topology to edit / 待编辑的拓扑图
# [param gpIds] shared id generator (ids stay unique across interactive + command edits)
# [param gpIds] 共享 id 生成器（使交互改动与命令改动的 id 保持唯一）
func gpBindGraph(gpGraph: GPPIDGraph, gpIds: GPIdGen, gpTags: GPTagRegistry = null, gpSheetIn: GPSheet = null) -> void:
	gpCtx = GPCommandContext.new(gpGraph, gpIds, gpTags, gpSheetIn)
	gpStack.gpClear()
	if gpTags != null:
		gpTags.gpGraph = gpGraph
		# ADR-36: the registry judges uniqueness against the whole project, which needs the
		# standard (scopes per class). The sheet list itself is installed by the shell.
		# ADR-36：注册器按整个工程判断唯一性，而这需要标准（每个类别的作用域）。
		# 图纸列表本身由外壳安装。
		gpTags.gpStandard = gpGraph.gpStandard
 # The index is a cache: re-derive it so a document that was edited before this
 # service existed starts from the truth.
 # 索引是缓存：重新推导它，使在本服务存在之前就被编辑过的文档从真相出发。
		gpTags.gpRebuild()


# Renumber every equipment instance from the project's numbering rules . Returns false
# when the sheet has nothing to number. gpLastTagMapping carries the old->new rows afterwards.
# 按工程的编号规则重排所有设备实例。图纸无可编号对象时返回 false。
# 之后 gpLastTagMapping 携带「旧→新」各行。
func gpRenumberTags() -> bool:
	gpLastTagMapping = []
	var gpCmd: GPRenumberTagsCommand = GPRenumberTagsCommand.new()
	if not gpStack.gpDo(gpCmd, gpCtx):
		return false
	gpLastTagMapping = gpCmd.gpMapping()
	return true


# Replace the project's numbering rules in one undoable-ish step. Rules are configuration,
# not geometry: they are applied immediately and are NOT pushed onto the undo stack, because
# undoing "change the convention" after new instances were numbered with it would leave the
# sheet inconsistent. Renumbering (gpRenumberTags()) is the undoable operation.
# 一步替换工程的编号规则。规则是配置而非几何：立即生效，且**不**压入撤销栈——
# 因为在新实例已按新规则编号后再撤销「改约定」会让图纸自相矛盾。
# 重编号（gpRenumberTags()）才是可撤销的操作。
func gpSetTagRules(gpRules: GPProjectTagRules) -> bool:
	if gpCtx.gpGraph == null or gpRules == null:
		return false
	# ADR-36: the standard owns the rules now. Assigning through the graph keeps the equipment
	# class and `gpTagRules` in step (and upgrades a legacy archive to v2 — honest, because the
	# convention really did change).
	# ADR-36：规则现在归「项目标准」所有。经图赋值可让设备类别与 `gpTagRules` 保持同步
	#（并把 legacy 存档升格为 v2 —— 这是诚实的：约定确实变了）。
	gpCtx.gpGraph.gpSetTagRules(gpRules)
	if gpCtx.gpTags != null:
		gpCtx.gpTags.gpRules = gpRules
	return true


# The project's numbering rules, creating the factory default on first use.
# 工程的编号规则，首次使用时建立出厂默认。
func gpTagRules() -> GPProjectTagRules:
	if gpCtx.gpGraph == null:
		return GPProjectTagRules.gpDefaultRules()
	return gpCtx.gpGraph.gpTagRulesOrCreate()


# ============================ intents ============================
# ============================ 用户意图 ============================

# Delete a mixed selection (nodes with their edges, plus annotation shapes) as one step.
# Returns false when nothing was deleted, so the caller can skip the repaint.
# 把混合选择集（节点及其连边，外加注释图形）作为一步删除。
# 未删掉任何东西时返回 false，调用方可据此跳过重绘。
#
# gpDefLookup is what lets the node half recognise a REQUIRED part (an A-class built-in nozzle) and
# refuse to delete it (规划 §16.2); passing an invalid lookup disables only that guard.
# gpDefLookup 使节点部分能识别**必需**部件（A 类自带管口）并拒绝对其删除（规划 §16.2）；
# 传入无效查找器只会关闭该护栏。
func gpDeleteSelection(gpNodeIds: Array[String], gpShapeIdxs: Array[int],
		gpEdgeIds: Array[String] = [], gpDefLookup: Callable = Callable()) -> bool:
	if gpNodeIds.is_empty() and gpShapeIdxs.is_empty() and gpEdgeIds.is_empty():
		return false
	var gpCmd: GPDeleteSelectionCommand = GPDeleteSelectionCommand.new(gpNodeIds, gpShapeIdxs,
		gpEdgeIds, gpDefLookup)
	return gpStack.gpDo(gpCmd, gpCtx)


# Copy nodes to a small offset. Returns the ids of the copies (empty when nothing was
# copied) so the caller can move the selection to them.
# 把节点复制到小幅偏移处。返回副本 id（未复制时为空），调用方可据此把选择集移到副本上。
func gpDuplicateSelection(gpNodeIds: Array[String]) -> Array[String]:
	if gpNodeIds.is_empty():
		return []
	var gpCmd: GPDuplicateNodesCommand = GPDuplicateNodesCommand.new(gpNodeIds)
	if not gpStack.gpDo(gpCmd, gpCtx):
		return []
	return gpCmd.gpNewIds.duplicate()


# Place one symbol instance. Returns the new node's id, or "" when it could not be placed.
# 放置一个图元实例。返回新节点 id，无法放置时返回 ""。
# Move one instance's tag relative to its symbol . One undo step per drag.
# 移动一个实例上标签相对其图元的位置。每次拖拽一个撤销步。
func gpSetLabelOffset(gpNodeId: String, gpOffset: Vector2) -> bool:
	if gpNodeId == "":
		return false
	var gpCmd: GPSetLabelOffsetCommand = GPSetLabelOffsetCommand.new(gpNodeId, gpOffset)
	return gpStack.gpDo(gpCmd, gpCtx)


# Set a sheet's frame margins as ONE undo step (Rev.3 stage 0c).
# 把某张图纸的图框边距作为**一个**撤销步写入（Rev.3 阶段 0c）。
#
# This is the ONLY user-reachable way to change a sheet-level field, which is what makes D10's
# "dragging the frame must be undoable" true: the drag commits through here, and so will the dialog's
# numeric margin fields when they land. Passing the SHEET (rather than plumbing it through
# GPCommandContext) is deliberate — see GPMutateSheetCommand's header.
# 这是用户可触及的**唯一**图纸级字段写入口，正是它使 D10 的「拖动图框必须可撤销」成立：拖拽经此提交，
# 将来的对话框数值输入亦然。**传图纸**（而非把它灌进 GPCommandContext）是刻意的 —— 见
# GPMutateSheetCommand 的文件头。
# [param gpSheet] the sheet to change; null refuses / 待改的图纸；为 null 时拒绝
# [param gpMargins] desired [left, top, right, bottom] in mm; clamped on the way in
#                   期望的 [左, 上, 右, 下]（mm）；写入前会被钳制
func gpSetFrameMargins(gpSheet: GPSheet, gpMargins: Array) -> bool:
	if gpSheet == null:
		return false
	var gpCmd: GPMutateSheetCommand = GPMutateSheetCommand.new(gpSheet,
		{GPMutateSheetCommand.GP_FIELD_MARGINS: gpMargins})
	return gpStack.gpDo(gpCmd, gpCtx)


# Dock the title block to a corner at an offset, as ONE undo step (Rev.3 stage 1).
# 把图签停靠到某个角、并带上偏移，作为**一个**撤销步（Rev.3 阶段 1）。
#
# ⚠️ ONE COMMAND FOR TWO FIELDS, AND THAT IS THE POINT / ⚠️ 两个字段一条命令，这正是要点：a drag decides
# the corner and the distance from it in the SAME motion, so committing them separately would put a
# half-way state in the undo stack — a state the user never saw and cannot recognise. Two keys in one
# request, hence one step (see GPMutateSheetCommand.GP_FIELDS).
# 一次拖拽在**同一个动作**里决定贴哪个角与离它多远，故分两次提交会把一个中间状态放进撤销栈 —— 那是用户从未
# 见过、也认不出来的状态。一个请求里两个键，故为一个撤销步（见 GPMutateSheetCommand.GP_FIELDS）。
# The repaint is NOT done here — the command emits GPSheet.gpSheetChanged and the sheet layer turns that
# into a frame refresh plus a dirty mark, so an undo / redo repaints through exactly the same path.
# 重绘**不**在此进行 —— 命令发射 GPSheet.gpSheetChanged，由图纸层转成图框刷新与脏标记，故撤销 / 重做走的是
# 同一条路径重绘。
# [param gpSheet] the sheet to change; null refuses / 待改的图纸；为 null 时拒绝
# [param gpAnchor] the corner to hug, a GPSheet.GP_TB_ANCHOR_* code / 所贴之角，GPSheet.GP_TB_ANCHOR_* 编码
# [param gpOffset] distance from that corner into the frame, in mm / 自该角**向框内**的距离（mm）
func gpSetTitleBlockPlacement(gpSheet: GPSheet, gpAnchor: int, gpOffset: Vector2) -> bool:
	if gpSheet == null:
		return false
	var gpCmd: GPMutateSheetCommand = GPMutateSheetCommand.new(gpSheet, {
		GPMutateSheetCommand.GP_FIELD_TB_ANCHOR: gpAnchor,
		GPMutateSheetCommand.GP_FIELD_TB_OFFSET: gpOffset,
	}, "移动图签")
	return gpStack.gpDo(gpCmd, gpCtx)


# Move the WHOLE SHEET (paper + frame + every graphic) as ONE undo step (Rev.3 stage 0d).
# 平移**整张图纸**（纸面 + 图框 + 全部图形）作为**一个**撤销步（Rev.3 阶段 0d）。
#
# ⚠️ THIS IS NOT A SHEET-FIELD WRITE, WHICH IS WHY IT IS NOT A GPMutateSheetCommand KEY / ⚠️ 这不是一次
# 图纸字段写入，故它不是 GPMutateSheetCommand 的一个键：the move transforms four families of absolute
# world coordinates — nodes, edges, annotation shapes (all three on the GRAPH) and the paper origin (on
# the sheet). That pairing cannot be expressed by a field whitelist, nor by a graph-shaped command; see
# GPTranslateSheetCommand's header. The GRAPH is NOT passed here — the command takes it from gpCtx,
# which is the context this service already owns.
# 这次平移变换四族绝对世界坐标 —— 图元、边、注释图形（三族在**图**上）与纸面原点（在图纸上）。该配对
# 无法用字段白名单表达、也无法用图形态的命令表达；见 GPTranslateSheetCommand 的文件头。**图不**在此传入
# —— 命令自 gpCtx 取它，而 gpCtx 正是本服务已持有的上下文。
# [param gpSheet] the sheet to move; null refuses / 待平移的图纸；为 null 时拒绝
# [param gpDelta] net translation in world millimetres; zero refuses (no phantom undo step)
#                 净位移（世界毫米）；为零时拒绝（不产生幽灵撤销步）
func gpTranslateSheet(gpSheet: GPSheet, gpDelta: Vector2) -> bool:
	if gpSheet == null:
		return false
	var gpCmd: GPTranslateSheetCommand = GPTranslateSheetCommand.new(gpSheet, gpDelta)
	return gpStack.gpDo(gpCmd, gpCtx)


# Apply one or more SHEET-level fields as ONE undo step (P0-4). The dialog's title-block,
# paper-size, frame-switch, drawing-language and underlay writes all land here, so they share
# the margin/docking command's dirty + undo + repaint path instead of writing the model
# directly (which the close guard could not see).
# 把一处或多处**图纸级**字段作为**一个**撤销步（P0-4）。对话框的图签、图幅、图框开关、
# 图面语言与底图写入都到这里，与边距/停靠共用同一条「标脏 + 撤销 + 重绘」路径，而不是直接
# 写模型（关闭护栏看不到的那种写）。
# [param gpSheet] the sheet to edit; null refuses / 待编辑的图纸；为 null 时拒绝
# [param gpValues] field key -> new value, keys from GPMutateSheetCommand.GP_FIELDS
#                  字段键 -> 新值，键取自 GPMutateSheetCommand.GP_FIELDS
# [param gpLabel] undo-menu label / 撤销菜单标签
func gpSetSheetFields(gpSheet: GPSheet, gpValues: Dictionary, gpLabel: String = "调整图纸") -> bool:
	if gpSheet == null or gpValues.is_empty():
		return false
	var gpCmd: GPMutateSheetCommand = GPMutateSheetCommand.new(gpSheet, gpValues, gpLabel)
	return gpStack.gpDo(gpCmd, gpCtx)


# Set the whole title block as ONE undo step. The dialog edits field-by-field for live preview,
# then commits the resulting dictionary here on focus loss / close, so the gesture is one step.
# 把整份图签作为一个撤销步。对话框逐字段编辑以实时预览，在失焦 / 关闭时把结果字典提交到这里，
# 使整个手势只是一个撤销步。
func gpSetTitleBlock(gpSheet: GPSheet, gpTitleBlock: Dictionary) -> bool:
	return gpSetSheetFields(gpSheet, {GPMutateSheetCommand.GP_FIELD_TITLE_BLOCK: gpTitleBlock},
		"编辑图签")


# Change the paper size (and, when the margins were still the old size's default, re-derive
# them for the new paper) as ONE undo step.
# 改图幅（若边距仍是旧纸幅的默认值，则按新纸幅重推）作为**一个**撤销步。
func gpSetSheetSize(gpSheet: GPSheet, gpWidth: float, gpHeight: float) -> bool:
	return gpSetSheetFields(gpSheet, {
		GPMutateSheetCommand.GP_FIELD_WIDTH: gpWidth,
		GPMutateSheetCommand.GP_FIELD_HEIGHT: gpHeight,
	}, "更改图幅")


# Set one sheet-level field (frame on/off, label mode, underlay path/alpha) as ONE undo step.
# 设置一个图纸级字段（图框开关 / 图面语言 / 底图路径或透明度）作为**一个**撤销步。
func gpSetSheetField(gpSheet: GPSheet, gpKey: String, gpValue: Variant,
		gpLabel: String = "调整图纸") -> bool:
	return gpSetSheetFields(gpSheet, {gpKey: gpValue}, gpLabel)


# Move one edge's line number off its automatic placement . One undo step per drag.
# 把一条边的管线号移离其自动落位处。每次拖拽一个撤销步。
# A zero offset is legal and means "back to the automatic placement" — the command's model
# accessor erases the stored key, so a reset leaves nothing behind.
# 零偏移合法，意为「回到自动落位处」—— 命令所用的模型存取器会删除该存储键，故复位不留痕迹。
func gpSetEdgeTagOffset(gpEdgeId: String, gpOffset: Vector2) -> bool:
	if gpEdgeId == "":
		return false
	var gpCmd: GPSetEdgeTagOffsetCommand = GPSetEdgeTagOffsetCommand.new(gpEdgeId, gpOffset)
	return gpStack.gpDo(gpCmd, gpCtx)


# connection survive; only gpSymbolId changes. Edge endpoints whose port name the NEW symbol
# does not declare are downgraded to the node centre and reported in gpLastSwapWarning.
# 只有 gpSymbolId 变更。新图元未声明其端口名的边端点会降级到图元中心，
# 并记录在 gpLastSwapWarning 中。
func gpReplaceSymbol(gpNodeId: String, gpNewDef: GPSymbolDef) -> bool:
	gpLastSwapWarning = []
	if gpNodeId == "" or gpNewDef == null:
		return false
	var gpCmd: GPReplaceSymbolCommand = GPReplaceSymbolCommand.new(gpNodeId, gpNewDef)
	if not gpStack.gpDo(gpCmd, gpCtx):
		return false
	gpLastSwapWarning = gpCmd.gpDowngraded()
	return true


# ---- M11: undoable attribute / tag / name / anchor edits ----
# ---- M11：可撤销的属性 / 位号 / 名称 / 锚点编辑 ----
# Every user-visible edit reaches the model through a command from here on, so Ctrl+Z reverses
# it and the dirty flag (driven by gpGraphChanged) is set exactly once per edit.
# 从此每个用户可见的编辑都经命令进入模型，故 Ctrl+Z 可撤销，
# 且脏标记（由 gpGraphChanged 驱动）每次编辑恰好置一次。

# Change one instance's tag. A tag already used by another instance is refused up front, so the
# shell can say WHY — the command itself also returns false for "nothing changed", which is not
# an error and must not be reported as one.
# 修改某个实例的位号。已被其他实例占用的位号在此**提前**拒绝，使外壳能说明原因
# —— 命令本身对「无实际变化」也返回 false，那不是错误，不能当成错误上报。
func gpSetTag(gpNodeId: String, gpTag: String) -> bool:
	gpLastRefusal = ""
	gpLastRefusalDetail = ""
	if gpNodeId == "":
		return false
	if gpCtx.gpTags != null:
		gpCtx.gpTags.gpGraph = gpCtx.gpGraph
	var gpCmd: GPSetTagCommand = GPSetTagCommand.new(gpNodeId, gpTag)
	if gpStack.gpDo(gpCmd, gpCtx):
		return true
	# The command owns rule + uniqueness (ADR-36 D7); a "nothing changed" no-op leaves both
	# refusal fields empty and the shell stays silent, as before.
	# 规则与唯一性由命令负责（ADR-36 D7）；「无实际变化」时两个拒绝字段为空，外壳保持安静。
	gpLastRefusal = gpCmd.gpRefusal
	gpLastRefusalDetail = gpCmd.gpRefusalDetail
	return false


# Change one instance's name in one language, e.g. gpLocale = "zh_CN".
# 修改某个实例在某一语种下的名称，如 gpLocale = "zh_CN"。
func gpSetName(gpNodeId: String, gpLocale: String, gpText: String) -> bool:
	gpLastRefusal = ""
	if gpNodeId == "" or gpLocale == "":
		return false
	var gpCmd: GPSetNameCommand = GPSetNameCommand.new(gpNodeId, gpLocale, gpText)
	return gpStack.gpDo(gpCmd, gpCtx)


# One permission gate for every instance-property mutation. The service owns the refusal
# message so all paths report the same key; the command layer keeps its own defense in depth.
# 所有实例属性写路径共用的权限闸门。拒绝原因由服务层统一给出，命令层保留纵深防御。
func _gpRequireProps() -> bool:
	if GPPermissions.gpCanEditProps():
		return true
	gpLastRefusal = "perm.err_props"
	return false


# Set one property value. An EMPTY string resets the field to the library default.
# 设置一个属性值。空字符串将该字段复位到库默认值。
func gpSetProperty(gpNodeId: String, gpKey: String, gpValue: Variant) -> bool:
	gpLastRefusal = ""
	if not _gpRequireProps():
		return false
	if gpNodeId == "" or gpKey == "":
		return false
	var gpCmd: GPSetPropertyCommand = GPSetPropertyCommand.new(gpNodeId, gpKey, gpValue)
	if not gpStack.gpDo(gpCmd, gpCtx):
		return false
	# ADR-36 D5: a valve's class depends on its actuator. Setting it to 气动/电动/液动 moves the
	# valve into the instrument class, and an unnumbered valve then receives an instrument
	# number. This is a SECOND undo step on purpose: "changed the actuator" and "got a number"
	# are two facts, and undoing the number must not undo the actuator.
	# ADR-36 D5：阀门的类别取决于执行机构。设为气动/电动/液动即归入仪表类，尚未编号的阀门因此
	# 得到仪表位号。刻意是**第二个**撤销步：「改了执行机构」与「拿到号」是两件事，撤销号不该连带
	# 撤销执行机构的修改。
	_gpNumberAfterClassChange(gpNodeId, gpKey)
	return true


# Mint a tag when a property change moved an UNNUMBERED node into an enabled class.
# 当属性变更把一个**尚未编号**的节点移入已启用类别时，为它铸号。
func _gpNumberAfterClassChange(gpNodeId: String, gpKey: String) -> void:
	if gpKey != "actuator_type" or gpCtx.gpGraph == null or gpCtx.gpTags == null:
		return
	var gpN: GPPIDNode = gpCtx.gpGraph.gpGetNode(gpNodeId)
	if gpN == null or gpN.gpTag.strip_edges() != "":
		return
	var gpStd: GPProjectStandard = gpCtx.gpGraph.gpStandard
	if gpStd == null:
		return
	var gpDef: GPSymbolDef = GPSymbolLibrary.gpFindById(gpN.gpSymbolId)
	var gpClass: String = gpStd.gpClassOf(gpDef, gpN.gpProps)
	if gpClass == "" or not gpStd.gpEnabled(gpClass):
		return
	gpCtx.gpTags.gpGraph = gpCtx.gpGraph
	gpCtx.gpTags.gpStandard = gpStd
	var gpTag: String = gpCtx.gpTags.gpNextTagForClass(gpClass, gpDef, gpN.gpProps)
	if gpTag == "":
		return
	gpStack.gpDo(GPSetTagCommand.new(gpNodeId, gpTag), gpCtx)


# Stage 3 (S3): a grid-table STRUCTURE operation (insert/delete row/col) as ONE undo step.
# The pure before→after transform lives in GPSymbolGeneratorRegistry.gpMutatedProps; this
# method only guards (unknown op / structure guards / no-op) and pushes the snapshot-swap
# command. Refusals surface as an i18n key in gpLastRefusal, same convention as the tag path.
# 阶段 3（S3）：grid 表格**结构**操作（插入/删除行/列），一个撤销步。before→after 的纯变换
# 在 GPSymbolGeneratorRegistry.gpMutatedProps；本方法只做守卫（未知操作 / 结构守卫 / 无变化）
# 并压入快照交换命令。拒绝以 i18n 键写入 gpLastRefusal，与位号路径同一惯例。
func gpMutateTable(gpNodeId: String, gpOp: String, gpRow: int, gpCol: int) -> bool:
	gpLastRefusal = ""
	if not _gpRequireProps():
		return false
	if gpNodeId == "" or gpOp == "":
		return false
	if gpCtx.gpGraph == null:
		return false
	var gpN: GPPIDNode = gpCtx.gpGraph.gpGetNode(gpNodeId)
	if gpN == null:
		return false
	var gpRes: Dictionary = GPSymbolGeneratorRegistry.gpMutatedProps(gpN.gpProps, gpOp, gpRow, gpCol)
	if not bool(gpRes.get("ok", false)):
		gpLastRefusal = "table.err_structure"
		return false
	var gpAfter: Dictionary = gpRes["props"] as Dictionary
	if gpAfter == gpN.gpProps:
		return false
	var gpCmd: GPTableMutateCommand = GPTableMutateCommand.new(gpNodeId, gpN.gpProps, gpAfter)
	return gpStack.gpDo(gpCmd, gpCtx)


# Stage 3 (S4): commit a grid-table props SNAPSHOT pair (the column-width drag's three-beat
# commit: the grip op already rewound the node to "before"; this method lets ONE command
# re-apply "after", so a drag that moved 30 times is ONE undo step). A no-op pair is refused
# (no phantom undo step), same convention as gpMutateTable.
# 阶段 3（S4）：提交一对 grid 表格 props **快照**（列宽拖拽的三拍提交：抓取层已把节点回退到
# before；本方法让**一条**命令重新应用 after，故一次搬动了 30 次的拖拽只是**一个**撤销步）。
# 无变化的快照对被拒绝（不留幽灵撤销步），与 gpMutateTable 同一惯例。
func gpCommitTableSnapshot(gpNodeId: String, gpBefore: Dictionary, gpAfter: Dictionary) -> bool:
	gpLastRefusal = ""
	if not _gpRequireProps():
		return false
	if gpNodeId == "" or gpCtx.gpGraph == null:
		return false
	var gpN: GPPIDNode = gpCtx.gpGraph.gpGetNode(gpNodeId)
	if gpN == null:
		return false
	if gpAfter == gpBefore:
		return false
	var gpCmd: GPTableMutateCommand = GPTableMutateCommand.new(gpNodeId, gpBefore, gpAfter)
	return gpStack.gpDo(gpCmd, gpCtx)


# Add ONE custom (instance-level) property entry as ONE undo step (Rev.3 stage 1.5, R2 / D7).
# The key must be free (an existing key is refused rather than silently overwritten); the value
# MAY be empty — a custom key has no library default to fall back to. Gated by the permission
# stub: when GPPermissions denies, the refusal says so.
# 一步撤销地新增**一条**自定义（实例级）属性条目（Rev.3 阶段 1.5，R2 / D7）。
# 键必须空闲（已存在的键被拒绝而非静默覆盖）；取值**可以**为空 —— 自定义键没有可回落的
# 库默认值。经权限口子闸控：GPPermissions 拒绝时，拒绝原因如实上报。
func gpAddProperty(gpNodeId: String, gpKey: String, gpValue: Variant) -> bool:
	gpLastRefusal = ""
	if gpNodeId == "" or gpKey == "":
		return false
	if not _gpRequireProps():
		return false
	if GPPropertySchema.gpIsReservedKey(gpKey):
		gpLastRefusal = "adhoc.err_reserved"
		return false
	if gpCtx.gpGraph != null:
		var gpN: GPPIDNode = gpCtx.gpGraph.gpGetNode(gpNodeId)
		if gpN != null and gpN.gpProps.has(gpKey):
			gpLastRefusal = "adhoc.err_exists"
			return false
	var gpCmd: GPSetPropertyCommand = GPSetPropertyCommand.new(gpNodeId, gpKey, gpValue, true)
	return gpStack.gpDo(gpCmd, gpCtx)


# Rename one instance's custom property key as ONE undo step (Rev.3 stage 1.5, R2 / D7).
# Gated by the permission stub; the command's own refusals (missing old key / taken new key)
# travel back in gpLastRefusal.
# 一步撤销地重命名某个实例的自定义属性键（Rev.3 阶段 1.5，R2 / D7）。
# 经权限口子闸控；命令自身的拒绝原因（旧键缺失 / 新键已被占用）经 gpLastRefusal 回传。
func gpRenameProperty(gpNodeId: String, gpOldKey: String, gpNewKey: String) -> bool:
	gpLastRefusal = ""
	if gpNodeId == "" or gpOldKey == "" or gpNewKey == "":
		return false
	if not _gpRequireProps():
		return false
	if GPPropertySchema.gpIsReservedKey(gpNewKey):
		gpLastRefusal = "adhoc.err_reserved"
		return false
	var gpCmd: GPRenamePropertyCommand = GPRenamePropertyCommand.new(gpNodeId, gpOldKey, gpNewKey)
	if not gpStack.gpDo(gpCmd, gpCtx):
		gpLastRefusal = gpCmd.gpRefusal
		return false
	return true


# Set the coarse label anchor (GPLabelAnchor.GPAnchor.* or GPPropertyResolver.GP_ANCHOR_UNSET).
# 设置粗粒度标签锚点（GPLabelAnchor.GPAnchor.* 或 GPPropertyResolver.GP_ANCHOR_UNSET）。
func gpSetLabelAnchor(gpNodeId: String, gpAnchor: int) -> bool:
	gpLastRefusal = ""
	if gpNodeId == "":
		return false
	var gpCmd: GPSetLabelAnchorCommand = GPSetLabelAnchorCommand.new(gpNodeId, gpAnchor)
	return gpStack.gpDo(gpCmd, gpCtx)


# Apply one edit to a whole selection as a single undo step. "tag" is refused (it is unique).
# 把一次编辑作用到整个选择集，只产生一个撤销步。"tag" 被拒绝（位号必须唯一）。
func gpBatchSetProperty(gpNodeIds: Array[String], gpKey: String, gpValue: Variant) -> bool:
	gpLastRefusal = ""
	if not _gpRequireProps():
		return false
	if gpNodeIds.is_empty() or gpKey == "":
		return false
	var gpCmd: GPBatchSetPropertyCommand = GPBatchSetPropertyCommand.new(gpNodeIds, gpKey, gpValue)
	return gpStack.gpDo(gpCmd, gpCtx)


# Place one symbol instance. Returns the new node's id, or "" when it could not be placed.
# 放置一个图元实例。返回新节点 id，无法放置时返回 ""。
#
# The returned id is the HOST's. Placing a vessel also instantiates its built-in parts (nozzles,
# manhole — 规划 §16) as ONE undo step, but they are secondary symbols and are deliberately not
# what the caller selects next.
# 返回的是**宿主** id。放置一台设备会同时实例化其自带部件（管口、人孔 —— 规划 §16），
# 全在**一个**撤销步内；但它们是次级图元，刻意不是调用方随后要选中的对象。
#
# gpDefLookup lets the command recognise the host's default children; an invalid lookup falls back
# to the global symbol library, so a caller that has a binder should still pass it in.
# gpDefLookup 使命令能识别宿主的默认子件；无效时回退到全局图元库，
# 故持有绑定器的调用方仍应把它传进来。
func gpPlaceNode(gpSymbolId: String, gpWorld: Vector2, gpTag: String = "",
		gpDefLookup: Callable = Callable()) -> String:
	if gpSymbolId == "":
		return ""
	var gpCmd: GPAddNodeCommand = GPAddNodeCommand.new(gpSymbolId, gpWorld, gpTag, gpDefLookup)
	if not gpStack.gpDo(gpCmd, gpCtx):
		return ""
	return gpCmd.gpCreatedId


# ---- P2: primary / secondary symbols (主图元 / 次级图元) ----
# ---- P2：主图元 / 次级图元 ----

# Attach one child onto a host anchor. Returns the new node's id, or "" when it was refused.
# 把一个子件挂到宿主锚点上。返回新节点 id；被拒时返回 ""。
#
# The refusal is machine-readable in gpLastRefusal (mirrors gpConnectEdgeRouted()): the two attach
# interactions both need to explain WHY nothing happened, and "the host is gone" is the only case
# the UI cannot pre-check cheaply.
# 拒绝原因以机器可读形式存入 gpLastRefusal（与 gpConnectEdgeRouted() 一致）：
# 两种附件交互都需要说明「为何什么都没发生」，而「宿主已消失」是 UI 无法廉价预检的唯一情形。
func gpAttachNode(gpSymbolId: String, gpParentUid: String, gpAnchor: String,
		gpTag: String = "", gpOffset: Vector2 = Vector2.ZERO,
		gpAngleDeg: float = 0.0) -> String:
	gpLastRefusal = ""
	if gpSymbolId == "" or gpParentUid == "":
		# PREFIX-FREE, like the edge refusals: the "attach." namespace is added downstream by
		# GPCanvasEditFacade.gpReportRefusal() (see attach_node_command.gd for the full reasoning).
		# **不带前缀**，与边的拒绝原因一致："attach." 命名空间由下游的
		# GPCanvasEditFacade.gpReportRefusal() 添加（完整理由见 attach_node_command.gd）。
		gpLastRefusal = "no_host"
		return ""
	var gpCmd: GPAttachNodeCommand = GPAttachNodeCommand.new(gpSymbolId, gpParentUid, gpAnchor,
		gpTag, gpOffset, gpAngleDeg)
	if not gpStack.gpDo(gpCmd, gpCtx):
		gpLastRefusal = gpCmd.gpRefusal
		return ""
	return gpCmd.gpCreatedId


# Detach the given nodes from their hosts, baking each derived world transform into its own fields
# so nothing jumps. Returns false when none of them was mounted.
# 把给定节点从其宿主上卸下，并把推导出的世界变换烘焙进各自字段，使任何东西都不跳位。
# 若没有一个处于挂载态则返回 false。
func gpDetachNodes(gpNodeIds: Array[String], gpDefLookup: Callable = Callable()) -> bool:
	if gpNodeIds.is_empty():
		return false
	var gpCmd: GPDetachNodesCommand = GPDetachNodesCommand.new(gpNodeIds, gpDefLookup)
	return gpStack.gpDo(gpCmd, gpCtx)


# Re-mount nodes onto new (host, anchor, offset, angle) tuples as ONE undo step. Returns false when
# nothing actually changed, so a drag that ends on the anchor it started from records no undo step.
# 一步把节点改挂到新的 (宿主, 锚点, 偏移, 角) 元组上。若实际无变化则返回 false，
# 使「拖了一圈又落回原锚点」不产生撤销步。
#
# ⚠️ COMMIT ORDER (same trap as gpMoveNodes) / 提交时序（与 gpMoveNodes 同一个坑）：
# During a drag the caller has ALREADY written the tuples live (that is how the part followed the
# cursor). It must therefore RESTORE the pre-drag tuple before calling this, so the command sees a
# real change and re-applies exactly the user's drag. Calling it with the live values still in place
# makes the "nothing changed" guard fire, the stack records nothing, and the drag silently becomes
# un-undoable — which is precisely the class of bug the guard exists to catch, not to cause.
# 拖拽期间调用方**已经**把元组实时写入（部件跟随光标即由此而来）。因此它必须在此调用前**先恢复**
# 拖拽前的元组，使命令看到真实变化并重新应用用户的那次拖拽。若带着实时结果调用，命令的
# 「无变化」护栏会触发、栈什么也不记、这次拖拽就静默变成不可撤销 —— 而那恰是该护栏要**抓住**、
# 而非造成的缺陷类别。
func gpSetMount(gpNodeIds: Array[String], gpTargets: Array[Dictionary]) -> bool:
	if gpNodeIds.is_empty() or gpTargets.is_empty():
		return false
	var gpCmd: GPSetMountCommand = GPSetMountCommand.new(gpNodeIds, gpTargets)
	return gpStack.gpDo(gpCmd, gpCtx)


# Connect two nodes with an edge. Returns false for a self-connection or a missing graph.
# 在两个节点之间连线。自连接或缺图时返回 false。
func gpConnect(gpFromId: String, gpToId: String) -> bool:
	var gpCmd: GPConnectCommand = GPConnectCommand.new(gpFromId, gpToId)
	return gpStack.gpDo(gpCmd, gpCtx)


# ---- P3: port-aware edge intents ----
# ---- P3：端口感知的连线意图 ----

# Draw a pipe or a signal line between two resolved ends. Returns the new edge's id, or "" when
# the command refused (both ends dangling, a self-loop, or an exact duplicate) — in which case
# gpLastRefusal carries the machine-readable reason for the status bar.
# 在两个已解析的端点之间画一条管道或信号线。返回新边 id；命令拒绝时返回 ""
# （两端皆悬空、自环或完全重复）—— 此时 gpLastRefusal 带有供状态栏使用的机器可读原因。
func gpConnectEdge(gpFromRef: Dictionary, gpToRef: Dictionary, gpKind: String,
		gpSignalType: String = "", gpOrtho: bool = true) -> String:
	var gpCmd: GPConnectEdgeCommand = GPConnectEdgeCommand.new(gpFromRef, gpToRef, gpKind,
		gpSignalType, gpOrtho)
	if not gpStack.gpDo(gpCmd, gpCtx):
		gpLastRefusal = gpCmd.gpRefusal
		return ""
	gpLastRefusal = ""
	gpEdgeCreated.emit(gpCmd.gpCreatedId)
	return gpCmd.gpCreatedId


# Draw a pipe / signal line whose MIDDLE waypoints were computed up front (auto-routing).
# 画一条「中间折点已预先算好」的管道 / 信号线（自动布线）。
# Why a separate intent instead of "connect then set-routing" / 为何单开意图而非「先连再改折点」：
# two commands would mean two undo steps for what the user experiences as ONE action ("auto
# connect"). Carrying the waypoints on the create command keeps it a single step.
# 两条命令会把用户感知为「一个动作」的操作变成两个撤销步。把折点挂在创建命令上，保持一步。
# The result is an ordinary edge with gpRouting filled in — it stays editable by every existing
# tool, so automatic and manual routing genuinely coexist.
# 结果就是一条填了 gpRouting 的普通边 —— 它仍可被所有既有工具编辑，故自动与手动布线真正并存。
func gpConnectEdgeRouted(gpFromRef: Dictionary, gpToRef: Dictionary, gpKind: String,
		gpRouting: Array[Vector2], gpSignalType: String = "") -> String:
	var gpCmd: GPConnectEdgeCommand = GPConnectEdgeCommand.new(gpFromRef, gpToRef, gpKind,
		gpSignalType, true)
	gpCmd.gpRouting = gpRouting.duplicate()
	if not gpStack.gpDo(gpCmd, gpCtx):
		gpLastRefusal = gpCmd.gpRefusal
		return ""
	gpLastRefusal = ""
	gpEdgeCreated.emit(gpCmd.gpCreatedId)
	return gpCmd.gpCreatedId


# Delete edges by id as one step, restoring them at their original indices on undo.
# 按 id 删除边（一步），撤销时按原下标恢复。
func gpDeleteEdges(gpEdgeIds: Array[String]) -> bool:
	if gpEdgeIds.is_empty():
		return false
	var gpCmd: GPDeleteEdgesCommand = GPDeleteEdgesCommand.new(gpEdgeIds)
	return gpStack.gpDo(gpCmd, gpCtx)


# ---- ADR-43 / S3: cross-sheet intents ----
# ---- ADR-43 / S3：跨图纸意图 ----

# Create a cross-sheet connection as ONE undoable step. Returns the new link's id, or ""
# when the command refused (gpLastRefusal carries the reason, same contract as gpConnectEdge).
# The peer graph and the LIVE link array are model dependencies, passed through to the
# command; the service stays widget-free.
# 一步创建跨图纸连接。返回新 link id；命令拒绝时返回 ""（gpLastRefusal 携带原因，
# 契约与 gpConnectEdge 相同）。对端图与**活的** link 表是模型依赖，直通命令；
# 服务本身不触碰控件。
func gpCrossSheetCreate(gpFromRef: Dictionary, gpKind: String, gpSignalType: String,
		gpOrtho: bool, gpLocalPos: Vector2, gpPeerPos: Vector2, gpLocalSheetId: String,
		gpPeerSheetId: String, gpPeerNumber: String, gpPeerGraph: GPPIDGraph,
		gpLinks: Array[GPOffPageLink], gpExistingLocalNodeId: String = "",
		gpExistingPeerRef: Dictionary = {}, gpServedRef: Dictionary = {}) -> String:
	var gpCmd: GPCrossSheetCreateCommand = GPCrossSheetCreateCommand.new(gpFromRef,
		gpKind, gpSignalType, gpLocalPos, gpPeerPos, gpLocalSheetId, gpPeerSheetId,
		gpPeerNumber, gpPeerGraph, gpLinks, gpOrtho, gpExistingLocalNodeId,
		gpExistingPeerRef, gpServedRef)
	if not gpStack.gpDo(gpCmd, gpCtx):
		gpLastRefusal = gpCmd.gpRefusal
		return ""
	# A2: the link table just grew — notify through the store's single funnel.
	# A2：link 表刚增长 —— 经 store 的唯一汇流口通知。
	if gpLinkStore != null:
		gpLinkStore.gpTouch("add")
	gpLastRefusal = ""
	return gpCmd.gpCreatedLinkId


# Sync a link's contract attributes to the peer end as ONE undoable step.
# 一步把 link 的契约属性同步到对端。
# gpPeerGraph (D03): the command notifies BOTH touched graphs (local + peer) itself, so
# the document is marked dirty no matter which canvas the caller sits on.
# gpPeerGraph（D03）：命令自己给两张触及的图（本端 + 对端）各发一次 notify，
# 无论调用方在哪个画布上，文档都会被标脏。
func gpCrossSheetSync(gpLink: GPOffPageLink, gpValues: Dictionary,
		gpEdges: Array[GPPIDEdge], gpPeerGraph: GPPIDGraph = null) -> bool:
	var gpCmd: GPCrossSheetSyncCommand = GPCrossSheetSyncCommand.new(gpLink, gpValues,
		gpEdges)
	if gpCtx.gpGraph != null:
		gpCmd.gpGraphs.append(gpCtx.gpGraph)
	if gpPeerGraph != null and gpPeerGraph != gpCtx.gpGraph:
		gpCmd.gpGraphs.append(gpPeerGraph)
	var gpOk: bool = gpStack.gpDo(gpCmd, gpCtx)
	# A2: the sync rewrote the link's contract attributes in place — notify as "attr".
	# A2：同步原地改写了 link 的契约属性 —— 以 attr 通知。
	if gpOk and gpLinkStore != null:
		gpLinkStore.gpTouch("attr")
	return gpOk


# Delete ONE cross-sheet connection ENTIRELY (link + both connectors + their edges) as ONE
# undoable step — deletion case ① of ADR-43 §2.5. The caller has already confirmed.
# 一步整删**一条**跨图纸连接（link + 两端连接符 + 其上的边）—— ADR-43 §2.5 删除情形①。
# 调用方已完成确认。
func gpCrossSheetDelete(gpLink: GPOffPageLink, gpLocalNodeIds: Array[String],
		gpPeerNodeIds: Array[String], gpPeerGraph: GPPIDGraph,
		gpLinks: Array[GPOffPageLink], gpDefLookup: Callable) -> bool:
	if gpLink == null:
		return false
	var gpCmd: GPCrossSheetDeleteCommand = GPCrossSheetDeleteCommand.new(gpLink,
		gpLocalNodeIds, gpPeerNodeIds, gpPeerGraph, gpLinks, gpDefLookup)
	var gpOk: bool = gpStack.gpDo(gpCmd, gpCtx)
	# A2: the whole link left the table — notify as "remove".
	# A2：整条 link 已离开表 —— 以 remove 通知。
	if gpOk and gpLinkStore != null:
		gpLinkStore.gpTouch("remove")
	return gpOk


# U3: unlink a cross-sheet connection — the link leaves the table, both connectors return
# to the honest unlinked state, ONE undo step (see GPUnlinkOffPageCommand).
# U3：断开跨图纸连接 —— link 离开表、两连接符回到诚实的未连接态，一个撤销步
#（见 GPUnlinkOffPageCommand）。
func gpUnlinkOffPage(gpLink: GPOffPageLink, gpLinks: Array[GPOffPageLink],
		gpLocalGraph: GPPIDGraph, gpPeerGraph: GPPIDGraph,
		gpKeepPeerClaim: bool = false) -> bool:
	if gpLink == null:
		return false
	var gpCmd: GPUnlinkOffPageCommand = GPUnlinkOffPageCommand.new(gpLink, gpLinks,
		gpLocalGraph, gpPeerGraph, gpKeepPeerClaim)
	var gpOk: bool = gpStack.gpDo(gpCmd, gpCtx)
	# A2: the link left the table (flags stay as honest placeholders) — notify as "remove".
	# A2：link 已离开表（旗标保留为诚实的占位）—— 以 remove 通知。
	if gpOk and gpLinkStore != null:
		gpLinkStore.gpTouch("remove")
	return gpOk


# D09: hand-edit a link's cross-sheet number — one undo step, attrs["tag_manual"] set so
# sheet renumbering skips a deliberate choice. The store touch announces it to every host.
# D09：手改 link 的跨图编号 —— 一个撤销步，置 attrs["tag_manual"] 使图纸重编号跳过
# 刻意选择。store touch 把变更通告给所有宿主。
func gpSetLinkTag(gpLink: GPOffPageLink, gpNewTag: String) -> bool:
	if gpLink == null:
		return false
	var gpCmd: GPSetLinkTagCommand = GPSetLinkTagCommand.new(gpLink, gpNewTag)
	var gpOk: bool = gpStack.gpDo(gpCmd, gpCtx)
	if gpOk and gpLinkStore != null:
		gpLinkStore.gpTouch("link_tag")
	return gpOk


# Rename an edge's line number. / 修改一条边的管线号。
func gpSetEdgeTag(gpEdgeId: String, gpTag: String, gpPropagated: bool = false) -> bool:
	gpLastRefusal = ""
	gpLastRefusalDetail = ""
	if gpCtx.gpTags != null:
		gpCtx.gpTags.gpGraph = gpCtx.gpGraph
	# Read the prior number BEFORE the command runs, so the commit signal can carry it
	# (the shell uses the new value; the old one is for callers that want to compare).
	# 在命令执行**前**读取原号，使落账信号能携带它（外壳用新值；原号供调用方比对）。
	var gpOldTag: String = ""
	var gpPrior: GPPIDEdge = gpCtx.gpGraph.gpGetEdge(gpEdgeId) if gpCtx.gpGraph != null \
		else null
	if gpPrior != null:
		gpOldTag = gpPrior.gpTag
	var gpCmd: GPSetEdgeTagCommand = GPSetEdgeTagCommand.new(gpEdgeId, gpTag, gpPropagated)
	if gpStack.gpDo(gpCmd, gpCtx):
		gpEdgeTagCommitted.emit(gpEdgeId, gpOldTag, gpPrior.gpTag)
		return true
	gpLastRefusal = gpCmd.gpRefusal
	gpLastRefusalDetail = gpCmd.gpRefusalDetail
	return false


# Apply the attributes typed into the "line attributes" panel and re-render the SAME line
# number from them (ADR-36 D8/D9). One undo step: attributes and tag move together.
# 把「管线属性」面板里填的属性写回，并据此重渲染**同一个**管线号（ADR-36 D8/D9）。
# 一个撤销步：属性与位号一起动。
func gpApplyLineAttrs(gpEdgeId: String, gpAttrs: Dictionary) -> bool:
	gpLastRefusal = ""
	gpLastRefusalDetail = ""
	if gpCtx.gpTags != null:
		gpCtx.gpTags.gpGraph = gpCtx.gpGraph
	# HEAL A SPLIT STANDARD: numbering is driven by the registry's standard, but the re-render
	# path reads the GRAPH's. When only the registry has one (a session whose project never went
	# through "apply standard"), the graph was null and every attribute edit left the number
	# stale — the user saw "I typed a new diameter and nothing happened".
	# **修复标准分裂**：铸造走注册器的标准，重渲染却读**图**上的。只有注册器有时（工程从未
	# 点过「应用标准」的会话），图上的为 null，于是每次属性编辑都留下陈旧线号 ——
	# 用户看到的就是「我改了管径，什么都没发生」。
	if gpCtx.gpGraph != null and gpCtx.gpGraph.gpStandard == null and gpCtx.gpTags != null \
			and gpCtx.gpTags.gpStandard != null:
		gpCtx.gpGraph.gpAdoptStandard(gpCtx.gpTags.gpStandard)
	var gpCmd: GPSetLineAttrsCommand = GPSetLineAttrsCommand.new(gpEdgeId, gpAttrs)
	if gpStack.gpDo(gpCmd, gpCtx):
		# Report the non-number keys; the re-rendered number already went out (or will go
		# out) through gpEdgeTagCommitted on the tag path.
		# 报告非编号键；重渲染后的号已经（或将要）经编号路径的 gpEdgeTagCommitted 出场。
		var gpKeys: Array[String] = []
		for gpKeyRaw in gpAttrs.keys():
			var gpK: String = str(gpKeyRaw)
			if gpK != "tag":
				gpKeys.append(gpK)
		if not gpKeys.is_empty():
			gpEdgeAttrsCommitted.emit(gpEdgeId, gpKeys)
		return true
	gpLastRefusal = gpCmd.gpRefusal
	gpLastRefusalDetail = gpCmd.gpRefusalDetail
	return false


# Apply ONE line attribute and re-render the line number from it — the inspector path. Unlike
# gpSetEdgeAttr (a blind key write), this goes through the line-attrs command so the number can
# never go stale behind an edited attribute, and it is still one undo step.
# 应用**一个**管线属性并据此重渲染线号 —— 属性面板走这条路。与 gpSetEdgeAttr（盲写一个键）不同，
# 它经管线属性命令，故线号不会在属性被改后变得陈旧，且仍是一个撤销步。
func gpApplyLineAttr(gpEdgeId: String, gpKey: String, gpValue: Variant) -> bool:
	var gpOne: Dictionary = {}
	gpOne[gpKey] = gpValue
	return gpApplyLineAttrs(gpEdgeId, gpOne)


# Set one well-known attribute (dn / medium / spec / insulation / show_arrow / show_tag / ...).
# 设置一个约定属性（dn / medium / spec / insulation / show_arrow / show_tag / …）。
func gpSetEdgeAttr(gpEdgeId: String, gpKey: String, gpValue: Variant) -> bool:
	var gpCmd: GPSetEdgeAttrCommand = GPSetEdgeAttrCommand.new(gpEdgeId, gpKey, gpValue)
	if gpStack.gpDo(gpCmd, gpCtx):
		if gpKey != "tag":
			var gpKeys: Array[String] = [gpKey]
			gpEdgeAttrsCommitted.emit(gpEdgeId, gpKeys)
		return true
	return false


# Blind-write SEVERAL edge attributes as ONE undo step (GPSetEdgeAttrsCommand). This is the
# cross-sheet inherit propagation's own write path, so it deliberately does NOT emit
# gpEdgeAttrsCommitted — a propagated write must never fan out again.
# 一个撤销步内盲写**多条**边属性（GPSetEdgeAttrsCommand）。这是跨图纸继承传播自身的写入路径，
# 故刻意**不**发射 gpEdgeAttrsCommitted —— 传播写入绝不能再扇出。
func gpSetEdgeAttrs(gpEdgeId: String, gpValues: Dictionary) -> bool:
	var gpCmd: GPSetEdgeAttrsCommand = GPSetEdgeAttrsCommand.new(gpEdgeId, gpValues)
	return gpStack.gpDo(gpCmd, gpCtx)


# Replace an edge's intermediate waypoints. / 替换一条边的中间拐点。
func gpSetEdgeRouting(gpEdgeId: String, gpRouting: Array[Vector2]) -> bool:
	var gpCmd: GPSetEdgeRoutingCommand = GPSetEdgeRoutingCommand.new(gpEdgeId, gpRouting)
	return gpStack.gpDo(gpCmd, gpCtx)


# Record a drop-on-edge restore entry as one undo step, so undoing the drop also clears the
# symbol's restore history (Feature 2: deleting a dropped symbol restores the original line).
# 把落点恢复记录作为一步撤销写入，使撤销落点也会清除该图元的恢复历史
# （功能 2：删除压到连线上的图元会还原原始连线）。
func gpRecordDrop(gpSymNid: String, gpRecord: Dictionary) -> void:
	var gpCmd: GPSetDropRestoreCommand = GPSetDropRestoreCommand.new(gpSymNid, gpRecord)
	gpStack.gpDo(gpCmd, gpCtx)


# Move one end of an edge to another port / node, or make it dangle.
# 把一条边的一端改接到另一个端口 / 节点，或改为悬空。
func gpReconnectEdge(gpEdgeId: String, gpIsFrom: bool, gpNewRef: Dictionary) -> bool:
	var gpCmd: GPReconnectEdgeCommand = GPReconnectEdgeCommand.new(gpEdgeId, gpIsFrom, gpNewRef)
	return gpStack.gpDo(gpCmd, gpCtx)


# Change an edge's kind (and signal type for SIGNAL edges). One undo step; the style table is a
# pure function of (kind, signal_type) so the canvas repaints immediately with no data migration.
# 改变边的类型（信号线另带信号类型）。一个撤销步；样式表为 (kind, signal_type) 纯函数，
# 故画布立即重绘，无需数据迁移。
func gpSetEdgeKind(gpEdgeId: String, gpKind: String, gpSignalType: String = "") -> bool:
	var gpCmd: GPSetEdgeKindCommand = GPSetEdgeKindCommand.new(gpEdgeId, gpKind, gpSignalType)
	return gpStack.gpDo(gpCmd, gpCtx)


# Re-resolve an edge's ends to real ports (legacy centre lines -> port lines). The def lookup is
# supplied by the caller (the canvas owns the symbol table). One undo step.
# 把边的两端重新吸附到真实端口（老档中心连线 -> 端口连线）。图元表由调用方提供（画布持有）。
# 一个撤销步。
func gpSnapEdgeEnds(gpEdgeId: String, gpDefLookup: Callable) -> bool:
	var gpCmd: GPResnapEdgeCommand = GPResnapEdgeCommand.new(gpEdgeId, gpDefLookup)
	return gpStack.gpDo(gpCmd, gpCtx)


# Renumber every process / utility pipe with fresh PL tags (hand-set and signal-line tags kept).
# 用全新 PL 位号重排每条工艺 / 公用工程管线（保留手工号与信号线）。一个撤销步。
func gpRenumberEdges() -> bool:
	var gpCmd: GPRenumberCommand = GPRenumberCommand.new()
	return gpStack.gpDo(gpCmd, gpCtx)


# Translate nodes by a delta as one undo step. Used when a drag finishes: the caller rewinds
# the nodes to their pre-drag positions first, so the command re-applies the same move the
# user just performed (rather than applying it a second time on top of the live result).
# Returns false for an empty selection or a zero delta, so a plain click records nothing.
# 把节点按位移量平移，作为一步撤销。用于拖拽结束：调用方先把节点回退到拖拽前位置，
# 使命令重新应用的正是用户刚做的那次移动（而非在实时结果之上再叠一次）。
# 空选择集或零位移返回 false，故普通单击不会留下撤销步。
func gpMoveNodes(gpNodeIds: Array[String], gpDelta: Vector2) -> bool:
	if gpNodeIds.is_empty() or gpDelta.is_zero_approx():
		return false
	var gpCmd: GPMoveNodesCommand = GPMoveNodesCommand.new(gpNodeIds, gpDelta)
	return gpStack.gpDo(gpCmd, gpCtx)


# Set absolute positions of one or more nodes in one undo step (collision-avoidance push during
# placement and dragging). Returns false for an empty target map or when no target differs from
# the node's live position, so a placement/drag that needed no push records no extra undo step.
# 一步设置多个节点的绝对位置（放置与拖拽时的碰撞避让推送）。目标为空、或没有任何目标与节点
# 实时位置不同（即无需推送）时返回 false，避免多记一个撤销步。
func gpSetNodePositions(gpTargets: Dictionary) -> bool:
	if gpCtx.gpGraph == null or gpTargets.is_empty():
		return false
	var gpChanges: bool = false
	for gpId in gpTargets.keys():
		var gpN: GPPIDNode = gpCtx.gpGraph.gpGetNode(gpId)
		if gpN != null and (gpN.gpPosition as Vector2) != (gpTargets[gpId] as Vector2):
			gpChanges = true
			break
	if not gpChanges:
		return false
	var gpCmd: GPSetNodePositionsCommand = GPSetNodePositionsCommand.new(gpTargets)
	return gpStack.gpDo(gpCmd, gpCtx)


# Commit a finished annotation shape. Returns its index in gpShapes(), or -1 on failure.
# 提交一枚绘制完成的注释图形。返回它在 gpShapes() 中的下标，失败返回 -1。
func gpAddShape(gpShape: GPShape) -> int:
	if gpShape == null or gpCtx.gpGraph == null:
		return -1
	var gpCmd: GPAddShapeCommand = GPAddShapeCommand.new(gpShape)
	if not gpStack.gpDo(gpCmd, gpCtx):
		return -1
	return gpCtx.gpGraph.gpShapes.find(gpShape)


# Copy a mixed selection into the app-wide clipboard as VALUE objects (A6). Returns how many
# objects were captured (0 when nothing was selected), so the shell can report "copied N".
# 把混合选择集作为**值对象**复制到应用级剪贴板（A6）。返回捕获的对象数（空选择为 0），
# 使外壳能报告「已复制 N 项」。
#
# Only edges with BOTH ends inside the copied node set are captured: an edge to something the user
# did not copy would be pasted as a line whose other end does not exist. Mounted subtrees come
# along, because a vessel without its nozzles is not the thing the user pointed at.
# 只捕获**两端都在**被复制节点集内的连线：连到用户未复制对象的边，粘过去就是一条另一端不存在的线。
# 挂载子树一并带上，因为一台没有管口的设备并不是用户指的那件东西。
func gpCopySelection(gpNodeIds: Array[String], gpShapeIdxs: Array[int]) -> int:
	if gpCtx.gpGraph == null:
		return 0
	var gpIds: Array[String] = []
	for gpId in gpNodeIds:
		for gpUid in GPMountResolver.gpSubtree(gpCtx.gpGraph, gpId):
			if not (gpUid in gpIds):
				gpIds.append(gpUid)
	var gpNodes: Array = []
	gpLastCopyStrippedLinks = 0
	for gpId in gpIds:
		var gpN: GPPIDNode = gpCtx.gpGraph.gpGetNode(gpId)
		if gpN != null:
			var gpD: Dictionary = gpN.gpToDict()
			# D11: a copied connector must NOT carry its cross-sheet link — the paste is a
			# fresh, UNCONNECTED connector. Keeping link_id would make a "ghost flag" that
			# shows the real peer number, cannot jump/sync, and survives deleting the
			# original. Strip it here (the single capture point for both copy paths).
			# D11：被复制的连接符**不得**携带它的跨图纸连接 —— 粘贴出的应是一枚**未连接**的
			# 新连接符。保留 link_id 会造出「幽灵旗标」：显示真实对端编号、无法跳转/同步、
			# 且删除原件后仍不消失。在此剥离（两条复制路径唯一的捕获点）。
			var gpProps: Dictionary = gpD.get("props", {}) as Dictionary
			if gpProps.has(GPOffPageLink.GP_KEY_LINK_ID):
				gpProps.erase(GPOffPageLink.GP_KEY_LINK_ID)
				gpD["props"] = gpProps
				gpLastCopyStrippedLinks += 1
			gpNodes.append(gpD)
	var gpSeen: Dictionary = {}
	for gpId in gpIds:
		gpSeen[gpId] = true
	var gpEdges: Array = []
	for gpE in gpCtx.gpGraph.gpEdges:
		if gpE == null:
			continue
		var gpFrom: String = str(gpE.gpFromRef.get("node_id", ""))
		var gpTo: String = str(gpE.gpToRef.get("node_id", ""))
		if gpFrom != "" and gpTo != "" and gpSeen.has(gpFrom) and gpSeen.has(gpTo):
			gpEdges.append(gpE.gpToDict())
	var gpShapes: Array = []
	for gpIdx in gpShapeIdxs:
		if gpIdx >= 0 and gpIdx < gpCtx.gpGraph.gpShapes.size():
			gpShapes.append(gpCtx.gpGraph.gpShapes[gpIdx].gpToDict())
	GPClipboard.gpSet(gpNodes, gpEdges, gpShapes)
	return gpNodes.size() + gpEdges.size() + gpShapes.size()


# Paste the clipboard into THIS sheet as one undoable step (A6). Returns the new node ids so the
# caller can select the paste; empty when nothing could be created.
# 把剪贴板粘贴到**当前**图纸，作为一步可撤销的编辑（A6）。返回新节点 id 供调用方选中；
# 什么都建不出来时为空。
func gpPasteClipboard() -> Array[String]:
	if gpCtx.gpGraph == null or not GPClipboard.gpHas():
		return []
	var gpCmd: GPPasteClipboardCommand = GPPasteClipboardCommand.new(GPClipboard.gpNodes(),
		GPClipboard.gpEdges(), GPClipboard.gpShapes())
	if not gpStack.gpDo(gpCmd, gpCtx):
		return []
	return gpCmd.gpNewIds.duplicate()


# Finish a line at an open end WITH its note in one step (B08 follow-up). Returns the new edge id
# or "" when the command refused.
# 把一条线终止于开口端并带注记，一步完成（B08 续）。返回新边 id；命令被拒时为空。
func gpFinishOpenEnd(gpFromRef: Dictionary, gpToRef: Dictionary, gpKind: String,
		gpSignalType: String, gpText: String, gpNoteOnFrom: bool,
		gpOrtho: bool = true, gpExistingNoteUid: String = "") -> String:
	if gpCtx.gpGraph == null:
		return ""
	var gpCmd: GPFinishOpenEndCommand = GPFinishOpenEndCommand.new(gpFromRef, gpToRef, gpKind,
		gpSignalType, gpText, gpNoteOnFrom, gpOrtho, gpExistingNoteUid)
	if not gpStack.gpDo(gpCmd, gpCtx):
		return ""
	return gpCmd.gpCreatedId


# Convert an annotated open end into a real connection (B08 follow-up): the note is dropped onto a
# port, so every line that ended at it now ends at that port and the note disappears — one step.
# 把已注明的开口端转成真实连接（B08 续）：注记被拖到端口上，于是原本终止于它的每条线都接到该端口，
# 注记消失 —— 一步完成。
func gpConvertNoteToPort(gpNoteUid: String, gpPortRef: Dictionary) -> bool:
	if gpCtx.gpGraph == null or gpNoteUid == "" or gpPortRef.is_empty():
		return false
	var gpCmd: GPConvertNoteToPortCommand = GPConvertNoteToPortCommand.new(gpCtx.gpGraph,
		gpNoteUid, gpPortRef)
	return gpStack.gpDo(gpCmd, gpCtx)


# Set / clear the OPEN-END NOTE of one edge end, creating the text annotation on first use (B08).
# 设置 / 清除某边某端的**开口端注记**，首次使用时创建文字注释（B08）。
func gpSetEndNote(gpEdgeId: String, gpIsFrom: bool, gpText: String) -> bool:
	if gpCtx.gpGraph == null or gpEdgeId == "":
		return false
	var gpCmd: GPSetEndNoteCommand = GPSetEndNoteCommand.new(gpCtx.gpGraph, gpEdgeId, gpIsFrom, gpText)
	return gpStack.gpDo(gpCmd, gpCtx)


# Rotate every given node by a delta (degrees), as ONE undoable step. Returns false on an empty
# selection or a zero delta, so a stray R press records nothing.
# 把每个给定节点旋转一个角度增量（度），作为**一步**可撤销编辑。空选择或零增量返回 false，
# 使误按的 R 不产生撤销步。
#
# The delta is folded into the CURRENT angle and the RESULT is what the command stores (see the
# command's header): undo/redo replays targets, never arithmetic.
# 增量先与**当前**角相加，命令存的是**结果**（见命令文件头）：撤销/重做重放目标值，绝不重算算术。
func gpRotateNodes(gpNodeIds: Array[String], gpDeltaDeg: float) -> bool:
	if gpCtx.gpGraph == null or gpNodeIds.is_empty() or is_zero_approx(gpDeltaDeg):
		return false
	var gpRots: Array[float] = []
	var gpFlips: Array[bool] = []
	for gpId in gpNodeIds:
		var gpN: GPPIDNode = gpCtx.gpGraph.gpGetNode(gpId)
		if gpN == null:
			continue
		gpRots.append(GPSetNodeOrientCommand.gpNormalizeDeg(gpN.gpRotationDeg + gpDeltaDeg))
		gpFlips.append(gpN.gpFlipped)
	if gpRots.is_empty():
		return false
	var gpCmd: GPSetNodeOrientCommand = GPSetNodeOrientCommand.new(gpNodeIds, gpRots, gpFlips)
	return gpStack.gpDo(gpCmd, gpCtx)


# Mirror every given node (toggle the horizontal flip), as ONE undoable step.
# 把每个给定节点水平镜像（翻转开关），作为**一步**可撤销编辑。
# Toggle semantics, not "set to true": pressing M twice returns the symbol to where it was, and
# the second press is still a real edit (so it is undoable like any other).
# 采用**开关**语义而非「置为 true」：连按两次 M 回到原样，且第二次仍是真实编辑（因此同样可撤销）。
func gpMirrorNodes(gpNodeIds: Array[String]) -> bool:
	if gpCtx.gpGraph == null or gpNodeIds.is_empty():
		return false
	var gpRots: Array[float] = []
	var gpFlips: Array[bool] = []
	for gpId in gpNodeIds:
		var gpN: GPPIDNode = gpCtx.gpGraph.gpGetNode(gpId)
		if gpN == null:
			continue
		gpRots.append(gpN.gpRotationDeg)
		gpFlips.append(not gpN.gpFlipped)
	if gpRots.is_empty():
		return false
	var gpCmd: GPSetNodeOrientCommand = GPSetNodeOrientCommand.new(gpNodeIds, gpRots, gpFlips)
	return gpStack.gpDo(gpCmd, gpCtx)


# Edit the editable fields of one annotation shape (name / layer / props / colour) as ONE
# undoable step. Returns false when the index is stale or nothing changed, so a no-op edit
# records no undo step.
# 把一个注释图形的可编辑字段（名称 / 图层 / 属性 / 墨色）作为**一步**可撤销编辑。下标失效或
# 无变化时返回 false，使空编辑不产生撤销步。
func gpSetShapeProps(gpIdx: int, gpValues: Dictionary) -> bool:
	if gpCtx.gpGraph == null or gpValues.is_empty():
		return false
	var gpCmd: GPSetShapePropsCommand = GPSetShapePropsCommand.new(gpIdx, gpValues)
	return gpStack.gpDo(gpCmd, gpCtx)


# Commit one annotation-shape geometry edit as ONE undo step (D04). The UI already wrote the
# live preview; this method owns the before/after snapshots and optional text-note edge ends.
# 把一次注释图形几何编辑提交为**一个**撤销步（D04）。界面已写实时预览；本方法持有
# before/after 快照与可选的文字注记边端。
func gpSetShapeGeometry(gpIdx: int, gpBefore: Dictionary, gpAfter: Dictionary,
		gpEdgesBefore: Array[Dictionary] = [], gpEdgesAfter: Array[Dictionary] = []) -> bool:
	if gpCtx.gpGraph == null or gpBefore.is_empty() or gpAfter.is_empty():
		return false
	var gpCmd: GPSetShapeGeometryCommand = GPSetShapeGeometryCommand.new(
		gpIdx, gpBefore, gpAfter, gpEdgesBefore, gpEdgesAfter)
	return gpStack.gpDo(gpCmd, gpCtx)


# ============================ history ============================
# ============================ 历史 ============================

# Execute a caller-supplied command through this document's undo stack. Used by the
# classified-list import to group all changes of one sheet into ONE undo step.
# 通过本文档的撤销栈执行调用方命令。分类清单导入用它把一张图纸的全部变更压成一条撤销步。
func gpExecuteCommand(gpCmd: GPCommand) -> bool:
	if gpCmd == null:
		return false
	return gpStack.gpDo(gpCmd, gpCtx)


# Undo the last command. Returns false when there is nothing to undo.
# 撤销最近一条命令。无可撤销时返回 false。
func gpUndo() -> bool:
	return gpStack.gpUndo(gpCtx)


# Redo the last undone command. Returns false when there is nothing to redo.
# 重做最近被撤销的命令。无可重做时返回 false。
func gpRedo() -> bool:
	return gpStack.gpRedo(gpCtx)


# Whether an undo step is available (for enabling menu items).
# 是否存在可撤销的步骤（用于启用菜单项）。
func gpCanUndo() -> bool:
	return gpStack.gpCanUndo()


# Whether a redo step is available.
# 是否存在可重做的步骤。
func gpCanRedo() -> bool:
	return gpStack.gpCanRedo()


# Label of the next undo step, e.g. "删除" for menus and the status bar.
# 下一个撤销步的标签（如「删除」），供菜单与状态栏显示。
func gpUndoLabel() -> String:
	return gpStack.gpUndoLabel()


# Label of the next redo step.
# 下一个重做步的标签。
func gpRedoLabel() -> String:
	return gpStack.gpRedoLabel()
