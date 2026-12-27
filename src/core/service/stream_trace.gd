# Copyright 2026 G-PID Contributors. MIT License. See LICENSE.
# W19 gamification track C: stream tracing. Given ONE pipe, answer "which stream does it belong
# to" — and the stream is defined BY ITS MEDIUM CODE (user ruling 2026-12-23: tracing follows the
# medium definition, not mere node-to-node adjacency): every same-kind edge carrying the SAME
# gpAttrs["medium"] belongs to the network, wherever it sits on the sheet, together with ALL
# equipment its ends touch. Untagged same-kind edges that BRIDGE two network nodes are absorbed
# as continuations (real drawings leave some segments untagged). An untagged start edge falls
# back to kind-level membership (the whole same-kind network). PURE and STATIC: no Node, no
# autoload, no mutation of the graph — the ui layer owns all rendering; this file owns only the
# membership semantics (headless-testable).
# W19 游戏化轨道 C：流程追踪。给定一根管线，回答「它属于哪一股流程」—— 而流程由**介质代号**
# 定义（用户裁定 2026-12-23：追踪按介质定义走，而非逐段邻接）：凡同类且携带**相同**
# gpAttrs["medium"] 的边都入网，无论它画在图上何处，其两端触及的**全部**设备一并入网。
# 两端都落在网内的**未填代号**同类边被吸收为延续段（真实图纸里总有几段漏填）。起始边未填
# 代号时回退到类别级成员制（整张图的同类网络）。**纯静态**：无 Node、无 autoload、不改图 ——
# 呈现全部归 ui 层；本文件只拥有成员判定语义（可 headless 测试）。
# Layering: core/service — references GPPIDGraph / GPOffPageLink (core/model) only.
# 分层：core/service —— 仅引用 core/model 的 GPPIDGraph / GPOffPageLink。
class_name GPStreamTrace
extends RefCounted

# The trace result. Keys are ALWAYS present (an absent key would make every consumer null-guard):
# 结果字典。键**恒在**（缺失键会迫使每个消费方写空值防护）：
#   "ok"       : bool   — false only when the start edge id cannot be resolved
#                         仅当起始边 id 无法解析时为 false
#   "edges"    : Array[String] — member edge instance ids, start edge FIRST
#                         成员边的实例 id，起始边恒在首位
#   "nodes"    : Array[String] — every equipment node any member edge touches (dedup)
#                         成员边触及的**全部**设备节点 id（去重）
#   "exits"    : Array[Dictionary] — {"node_id","peer_node_id","peer_sheet_id"} per connector
#                         reached. Crossing sheets is the NEXT sheet's business: the trace
#                         STOPS at a connector and records it (per-sheet semantics, same as
#                         the minimap's "one world per sheet" ruling).
#                         每个被到达的连接符一条。跨图纸是对端图纸的事：追踪**停在**连接符
#                         并记录出口（与「每张图纸一个世界」的裁定同构）。
#   "dangling" : Array[Dictionary] — {"edge_id","is_from","point"} per free pipe end reached
#                         每个被到达的自由悬空端一条
const GP_EMPTY: Dictionary = {
	"ok": false, "edges": [], "nodes": [], "exits": [], "dangling": [],
}


# Build the connector-peers lookup the trace consumes, from the container's live link table.
# Peer direction is symmetric: both ends of every link learn about each other, so the trace can
# walk INTO a connector from either side and still find its way off-sheet.
# 从容器活 link 表构造追踪所需的连接符对端查询。对端方向**对称**：每条 link 的两端互相知晓，
# 故追踪从任一侧走进连接符都能找到跨图出口。
# Nodes never mentioned by any link are simply absent — "absent" is how the trace recognizes
# an ordinary equipment node (report as equipment) versus a connector (record as an exit).
# 未被任何 link 提及的节点直接缺席 —— 「缺席」正是追踪区分普通设备节点（按设备上报）与
# 连接符（按出口记录）的方式。
static func gpPeersFromLinks(gpLinks: Array[GPOffPageLink]) -> Dictionary:
	var gpOut: Dictionary = {}
	for gpL in gpLinks:
		if gpL == null:
			continue
		var gpANode: String = str(gpL.gpA.get(GPOffPageLink.GP_KEY_NODE, ""))
		var gpBNode: String = str(gpL.gpB.get(GPOffPageLink.GP_KEY_NODE, ""))
		if gpANode == "" or gpBNode == "":
			continue
		gpOut[gpANode] = {
			"peer_node_id": gpBNode,
			"peer_sheet_id": str(gpL.gpB.get(GPOffPageLink.GP_KEY_SHEET, "")),
		}
		gpOut[gpBNode] = {
			"peer_node_id": gpANode,
			"peer_sheet_id": str(gpL.gpA.get(GPOffPageLink.GP_KEY_SHEET, "")),
		}
	return gpOut


# The membership pass. KIND ISOLATION still anchors the semantics (a PROCESS medium never leaks
# into UTILITY lines or SIGNAL wires — one rule, no special cases); WITHIN the kind, the medium
# code is the network identity, so a medium's whole flow lights up at once.
# 成员判定环节。**类别隔离**仍是语义锚点（PROCESS 介质绝不会漏进 UTILITY 管线或 SIGNAL 信号线
# —— 一条规则，零特例）；类别之内，介质代号就是网络身份，故一个介质的整股流程一次点亮。
static func gpTrace(gpGraph: GPPIDGraph, gpStartEdgeId: String, gpPeers: Dictionary) -> Dictionary:
	var gpStart: GPPIDEdge = gpGraph.gpGetEdge(gpStartEdgeId) if gpGraph != null else null
	if gpStart == null:
		return {
			"ok": false, "edges": [] as Array[String], "nodes": [] as Array[String],
			"exits": [] as Array[Dictionary], "dangling": [] as Array[Dictionary],
		}
	var gpMedium: String = str(gpStart.gpAttrs.get("medium", "")).strip_edges()
	# Pass 1 — membership: same kind, and (when the start edge declares a medium) the same
	# medium code. An untagged start edge means kind-level membership: the whole same-kind
	# network of THIS sheet (honest fallback — an untagged pipe has no medium identity to own).
	# 第 1 遍 —— 成员判定：同类，且（当起始边声明了介质时）同介质代号。起始边未填介质 =
	# 类别级成员制：本张图的**整个**同类网络（诚实回退 —— 未填代号的管线没有介质身份可归属）。
	var gpMembers: Dictionary = {}
	for gpE in gpGraph.gpEdges:
		if gpE == null or gpE.gpKind != gpStart.gpKind:
			continue
		if gpMedium != "" and str(gpE.gpAttrs.get("medium", "")).strip_edges() != gpMedium:
			continue
		gpMembers[gpE.gpInstanceId] = gpE
	# Pass 2 — absorption: an untagged same-kind edge whose BOTH ends sit on network nodes is a
	# continuation segment (real drawings leave some legs untagged; dropping them would punch
	# holes in the highlight). Iterate to a fixed point: absorbing one leg can put new nodes on
	# the net (only when the start edge was untagged itself — with a medium the absorbed legs
	# add no endpoints beyond pass 1, so the loop settles in one round there).
	# 第 2 遍 —— 吸收：两端都落在网内节点上的未填代号同类边是**延续段**（真实图纸总有几段
	# 漏填；漏掉会在高亮上打洞）。迭代至不动点：吸收一段可能让新节点入网（仅当起始边自身
	# 未填介质时 —— 有介质时被吸收段不会带来第 1 遍之外的端点，故一轮即收敛）。
	if gpMedium != "":
		var gpChanged: bool = true
		while gpChanged:
			gpChanged = false
			var gpNet: Dictionary = _gpMemberNodes(gpMembers)
			for gpE in gpGraph.gpEdges:
				if gpE == null or gpE.gpKind != gpStart.gpKind \
						or gpMembers.has(gpE.gpInstanceId):
					continue
				if str(gpE.gpAttrs.get("medium", "")).strip_edges() != "":
					continue
				var gpA: String = str(gpE.gpFromRef.get("node_id", ""))
				var gpB: String = str(gpE.gpToRef.get("node_id", ""))
				if gpA != "" and gpB != "" and gpNet.has(gpA) and gpNet.has(gpB):
					gpMembers[gpE.gpInstanceId] = gpE
					gpChanged = true
	# Pass 3 — outputs. Edges: start edge first, then members in graph order. Nodes: every
	# endpoint of every member edge, dedup, graph order — the medium's whole flow, not just
	# the connected component of the start edge. Exits / dangling come from the same set.
	# 第 3 遍 —— 输出。边：起始边在前，其余按图序。节点：每条成员边的每个端点，去重、按图序
	# —— 是介质的**整股**流程，而不只是起始边的连通分量。出口 / 悬空端出自同一集合。
	var gpEdgesOut: Array[String] = [gpStart.gpInstanceId]
	var gpNodesOut: Array[String] = []
	var gpExits: Array[Dictionary] = []
	var gpDangling: Array[Dictionary] = []
	var gpSeenNodes: Dictionary = {}
	var gpSeenExits: Dictionary = {}
	for gpE in gpGraph.gpEdges:
		if gpE == null or not gpMembers.has(gpE.gpInstanceId):
			continue
		var gpM: GPPIDEdge = gpMembers[gpE.gpInstanceId] as GPPIDEdge
		if gpM == null:
			continue
		if gpM.gpInstanceId != gpStart.gpInstanceId:
			gpEdgesOut.append(gpM.gpInstanceId)
		for gpIsFrom in [true, false]:
			if gpM.gpIsDangling(gpIsFrom):
				gpDangling.append({
					"edge_id": gpM.gpInstanceId, "is_from": gpIsFrom,
					"point": gpM.gpDanglingPoint(gpIsFrom),
				})
				continue
			var gpRef: Dictionary = gpM.gpFromRef if gpIsFrom else gpM.gpToRef
			var gpNid: String = str(gpRef.get("node_id", ""))
			if gpNid == "":
				continue
			if not gpSeenNodes.has(gpNid):
				gpSeenNodes[gpNid] = true
				gpNodesOut.append(gpNid)
			if gpPeers.has(gpNid) and not gpSeenExits.has(gpNid):
				gpSeenExits[gpNid] = true
				var gpPeer: Dictionary = gpPeers[gpNid] as Dictionary
				gpExits.append({
					"node_id": gpNid,
					"peer_node_id": str(gpPeer.get("peer_node_id", "")),
					"peer_sheet_id": str(gpPeer.get("peer_sheet_id", "")),
				})
	return {
		"ok": true, "edges": gpEdgesOut, "nodes": gpNodesOut,
		"exits": gpExits, "dangling": gpDangling,
	}


# The node-id set of a member table — one helper, two callers (absorption loop + readability).
# 成员表的节点 id 集合 —— 一个助手、两个使用场景（吸收环 + 可读性）。
static func _gpMemberNodes(gpMembers: Dictionary) -> Dictionary:
	var gpOut: Dictionary = {}
	for gpE in gpMembers.values():
		var gpE2: GPPIDEdge = gpE as GPPIDEdge
		if gpE2 == null:
			continue
		for gpRef in [gpE2.gpFromRef, gpE2.gpToRef]:
			var gpN: String = str(gpRef.get("node_id", ""))
			if gpN != "":
				gpOut[gpN] = true
	return gpOut
