class_name GPCommandContext
extends RefCounted
# Everything a command is allowed to touch .
# 命令允许接触的全部依赖（模块化方案 M4）。
#
# Why this exists / 存在理由:
# mixing "what the user asked for" with "how the canvas keeps itself in sync". The
# context object is the seam: a command receives the graph and the id generator, and
# nothing else. It cannot reach into widgets, so it cannot acquire UI coupling by
# accident, and the very same command runs headless in a unit test.
# 「画布如何自同步」混在一起。上下文对象就是那条缝：命令只拿到图与 id 生成器，
# 拿不到任何控件，因此无法意外引入 UI 耦合，同一条命令也能在 headless 单测里跑。
#
# Deliberately NOT injected / 刻意不注入:
# - GPCanvas2D: commands mutate the model only. View refresh is a consequence of
# - GPEventBus: the model signal already reaches the bus through the canvas bridge,
# so a command emitting on the bus directly would double-notify every subscriber.
# 事件总线：模型信号已通过画布桥到达总线，命令直接发总线会让订阅者收到两次。
# M6 (PIDDocumentManager) will own this context; until then the canvas builds it.
# M6（PIDDocumentManager）将持有此上下文；在此之前由画布构建。

# The topology being edited. Commands add/remove/mutate nodes, edges and shapes on it.
# 正在编辑的拓扑图。命令在其上增 / 删 / 改节点、边与注释图形。
var gpGraph: GPPIDGraph = null

# W15 B2 (ADR-49 D2): the sheet the edited graph belongs to, injected at bind time.
# Null = no ownership gate (symbol editor, headless tests, peer-graph halves).
# W15 B2（ADR-49 D2）：被编辑图所属的图纸，绑定时注入。空 = 不设归属闸
#（符号编辑器、headless 测试、跨图纸命令的对端半边）。
# Id source for objects a command creates. Shared with the canvas so generated ids stay
# unique across interactive and programmatic edits (and later across sheets, W21).
# 命令创建对象所用的 id 来源。与画布共享，使生成的 id 在交互改动与程序化改动之间
# 保持唯一（未来跨图纸亦唯一，W21）。
var gpIds: GPIdGen = null
var gpSheet: GPSheet = null


# Both collaborators may be supplied up front; a null graph simply makes every command
# refuse to run (gpIsReady()) instead of crashing on a nil dereference.
# 两个协作者可在构造时一次给全；图为 null 时命令只是拒绝执行（gpIsReady()），而非空引用崩溃。
# or refuse a tag — which is exactly how every pre-M9 command behaves in the tests.
# ——这正是 M9 之前每条命令在测试中的行为。
var gpTags: GPTagRegistry = null


# Both collaborators may be supplied up front; a null graph simply makes every command
# refuse to run (gpIsReady()) instead of crashing on a nil dereference.
# 两个协作者可在构造时一次给全；图为 null 时命令只是拒绝执行（gpIsReady()），而非空引用崩溃。
func _init(gpInGraph: GPPIDGraph = null, gpInIds: GPIdGen = null,
		gpInTags: GPTagRegistry = null, gpInSheet: GPSheet = null) -> void:
	gpGraph = gpInGraph
	gpIds = gpInIds
	gpSheet = gpInSheet
	gpTags = gpInTags
	# W17 fix (2026-12-10 user report): a context handed a LOADED graph must advance the
	# id counter past every id already in use (nodes and edges share one counter). Without
	# this the first placement after a reopen mints an occupied id and gpAddNode refuses
	# it — the reported "cannot place on an existing drawing" defect (the fresh-sheet case
	# never noticed, an empty graph has nothing to collide with).
	# W17 修复（2026-12-10 用户报告）：接手**已载入**图的上下文必须把 id 计数器推进过
	# 所有已占用 id（节点与边共用一个计数器）。否则重开图纸后的首次放置会铸出已占用 id
	# 被 gpAddNode 拒绝 —— 即本报告的「旧图纸无法放置」缺陷（新图纸无既有节点，从未暴露）。
	if gpInGraph != null and gpInIds != null:
		for gpN in gpInGraph.gpNodes:
			if gpN != null:
				gpInIds.gpAbsorbId(gpN.gpInstanceId)
		for gpE in gpInGraph.gpEdges:
			if gpE != null:
				gpInIds.gpAbsorbId(gpE.gpInstanceId)


# True when the context can actually run a command that mutates the graph.
# Commands that also create objects should additionally check gpIds.
# 上下文能否真正执行改动图的命令。会创建对象的命令还应额外检查 gpIds。
func gpIsReady() -> bool:
	return gpGraph != null and gpIds != null
