class_name GPCommandStack
extends RefCounted
# Undo/redo history .
# 撤销 / 重做历史（模块化方案 M4）。
#
# Scope / 范围:
# Deliberately a plain RefCounted, NOT a Node and NOT Godot's built-in UndoRedo.
# Godot's UndoRedo is node-oriented and wants live object references to call methods
# on; our commands are value objects that invert themselves, which is what makes the
# whole history testable without booting a scene tree.
# 刻意做成普通 RefCounted，而非 Node，也不用 Godot 内置 UndoRedo。
# 内置 UndoRedo 面向节点、要求持有活对象引用来回调方法；而我们的命令是自我求逆的
# 值对象，这使整条历史无需启动场景树即可测试。
#
# Rule / 规则:
# Any new gpDo() clears the redo stack — that is the standard "a fresh edit invalidates
# the redo branch" behaviour users expect from every editor.
# 任何一次 gpDo() 都会清空重做栈——这是用户在所有编辑器里都熟悉的
# 「新编辑使重做分支失效」行为。

# Hard cap on retained undo steps. Keeps a long session from growing without bound;
# the oldest step is dropped first.
# 保留的撤销步上限。避免长时间会话无界增长；最旧的步最先被丢弃。
const GP_DEFAULT_LIMIT: int = 200

# Steps kept before the oldest is dropped. Tunable per sheet if needed.
# 丢弃最旧步之前保留的步数。需要时可按图纸调整。
var gpLimit: int = GP_DEFAULT_LIMIT

# Applied commands, oldest first; the tail is the next candidate for undo.
# 已应用的命令，最旧在前；队尾是下一个撤销候选。
var _gpUndoStack: Array[GPCommand] = []

# Undone commands waiting to be redone; the tail is the next candidate for redo.
# 已撤销、等待重做的命令；队尾是下一个重做候选。
var _gpRedoStack: Array[GPCommand] = []

# W15 B2 (ADR-49 D2): machine-readable reason the LAST gate refusal produced ("" when the
# last gpDo was not gate-refused). The ownership gate itself lives in GPOwnershipGuard; the
# stack only records the code so services/UI can surface WHY a mutation silently failed.
# W15 B2（ADR-49 D2）：最近一次闸拒绝的机器可读原因（最近一次 gpDo 未被闸拒绝时为 ""）。
# 归属闸本体在 GPOwnershipGuard；栈只记录拒绝码，供服务 / UI 说明「改动为何静默失败」。
var gpLastGateRefusal: String = ""

# ADR-54 batch C: post-apply notification for observers that cannot own a stack (there is one
# stack per canvas, so a single global listener registry on the CLASS is the only wiring that
# covers every canvas without a composition-root change). UI-side listeners persist unlocks.
# ADR-54 批次 C：应用后通知。观察者无法持有栈（每画布一栈），类级**静态**监听器注册表是
# 唯一不改组合根就能覆盖全部画布的接线；ui 侧监听器负责持久化解锁。
signal gpCommandApplied(gpCmd: GPCommand, gpCtx: GPCommandContext)
static var gpAppliedListeners: Array[Callable] = []


# Register / unregister a global post-apply listener. Returns false when already present / absent.
# 注册 / 注销全局应用后监听器。已存在 / 不存在时返回 false。
static func gpAddAppliedListener(gpFn: Callable) -> bool:
	if gpAppliedListeners.has(gpFn):
		return false
	gpAppliedListeners.append(gpFn)
	return true


static func gpRemoveAppliedListener(gpFn: Callable) -> bool:
	var gpIdx: int = gpAppliedListeners.find(gpFn)
	if gpIdx < 0:
		return false
	gpAppliedListeners.remove_at(gpIdx)
	return true


# Clear every listener — test isolation only; production never calls this.
# 清空全部监听器 —— 仅测试隔离用；生产代码永不调用。
static func gpClearAppliedListeners() -> void:
	gpAppliedListeners.clear()


# Execute and record a command. Returns false (and records nothing) when the command
# reports it did nothing, so no empty undo step ever reaches the user.
# 执行并记录一条命令。命令报告「什么也没做」时返回 false 且不记录，
# 因此空撤销步永远不会到达用户。
func gpDo(gpCmd: GPCommand, gpCtx: GPCommandContext) -> bool:
	if gpCmd == null or gpCtx == null:
		return false
	# W15 B2 (ADR-49 D2): the single funnel for every graph mutation. A context bound to a
	# sheet passes the ownership gate first; a context without a sheet (symbol editor,
	# headless tests, peer-graph halves) is never gated — the legacy open semantics.
	# W15 B2（ADR-49 D2）：所有图变更的唯一汇接点。绑定了图纸的上下文先过归属闸；
	# 未绑图纸的上下文（符号编辑器、headless 测试、对端图半边）永不设闸——即遗留开放语义。
	gpLastGateRefusal = ""
	if gpCtx.gpSheet != null and not GPOwnershipGuard.gpCanEditSheet(gpCtx.gpSheet):
		gpLastGateRefusal = GPOwnershipGuard.gpRefusalCode(gpCtx.gpSheet)
		return false
	if not gpCmd.gpExecute(gpCtx):
		return false
	# W15 B6 (ADR-49): audit the SUCCESSFUL mutation at the ONE funnel — user, what, where.
	# W15 B6（ADR-49）：在唯一汇接点审计**成功**的变更 —— 谁、做了什么、在哪张图。
	GPAuditWriter.gpRecord(GPPermissions.gpSessionUser, "cmd." + gpCmd.gpLabel,
		gpCtx.gpSheet.gpId if gpCtx.gpSheet != null else "", "")
	_gpUndoStack.append(gpCmd)
	while _gpUndoStack.size() > gpLimit and not _gpUndoStack.is_empty():
		_gpUndoStack.remove_at(0)
	_gpRedoStack.clear()
	# ADR-54 batch C: notify class-level listeners AFTER the undo bookkeeping so an observer
	# that reads graph state sees the fully-applied result.
	# ADR-54 批次 C：在撤销簿记**之后**通知类级监听器，使读图状态的观察者看到完整应用结果。
	for gpFn in gpAppliedListeners:
		gpFn.call(gpCmd, gpCtx)
	gpCommandApplied.emit(gpCmd, gpCtx)
	return true


# Undo the most recent command. Returns false when there is nothing to undo.
# 撤销最近一条命令。无可撤销时返回 false。
func gpUndo(gpCtx: GPCommandContext) -> bool:
	if _gpUndoStack.is_empty():
		return false
	var gpCmd: GPCommand = _gpUndoStack.pop_back()
	gpCmd.gpUndo(gpCtx)
	_gpRedoStack.append(gpCmd)
	return true


# Redo the most recently undone command. Returns false when there is nothing to redo.
# 重做最近被撤销的命令。无可重做时返回 false。
func gpRedo(gpCtx: GPCommandContext) -> bool:
	if _gpRedoStack.is_empty():
		return false
	var gpCmd: GPCommand = _gpRedoStack.pop_back()
	gpCmd.gpRedo(gpCtx)
	_gpUndoStack.append(gpCmd)
	return true


# Whether an undo step is available.
# 是否存在可撤销的步骤。
func gpCanUndo() -> bool:
	return not _gpUndoStack.is_empty()


# Whether a redo step is available.
# 是否存在可重做的步骤。
func gpCanRedo() -> bool:
	return not _gpRedoStack.is_empty()


# Number of retained undo steps.
# 保留的撤销步数量。
func gpUndoDepth() -> int:
	return _gpUndoStack.size()


# Number of retained redo steps.
# 保留的重做步数量。
func gpRedoDepth() -> int:
	return _gpRedoStack.size()


# Label of the next undo step, for menus / status ("Undo 删除节点"). Empty when none.
# 下一个撤销步的标签，供菜单 / 状态栏显示（如「撤销 删除节点」）。无则为空。
func gpUndoLabel() -> String:
	if _gpUndoStack.is_empty():
		return ""
	return _gpUndoStack[_gpUndoStack.size() - 1].gpLabel


# Label of the next redo step. Empty when none.
# 下一个重做步的标签。无则为空。
func gpRedoLabel() -> String:
	if _gpRedoStack.is_empty():
		return ""
	return _gpRedoStack[_gpRedoStack.size() - 1].gpLabel


# Drop all history. Call when the sheet is replaced or a document is closed, so undo
# can never reach back into a graph that is no longer displayed.
# 清空全部历史。更换图纸或关闭文档时调用，避免撤销回到已不再显示的图。
func gpClear() -> void:
	_gpUndoStack.clear()
	_gpRedoStack.clear()
