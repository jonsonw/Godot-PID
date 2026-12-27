# Copyright 2026 G-PID Contributors. MIT License. See LICENSE.
# Stream-trace pins (W19 gamification track C). The membership semantics are a pure core
# function, so the WHOLE semantics get pinned headless: peer-table building, kind isolation,
# MEDIUM-CODE membership (user ruling 2026-12-23 — the stream is the medium's whole network,
# not just the connected component), untagged-bridge absorption, dangling ends, connector
# exits, and purity (the graph is NOT mutated).
# 流程追踪钉（W19 游戏化轨道 C）。成员判定语义是 core 纯函数，故**全部**语义可 headless 钉死：
# 对端表构建、类别隔离、**介质代号成员制**（用户裁定 2026-12-23 —— 流程是介质的**整个**网络，
# 不只是起始边的连通分量）、未填边桥接吸收、悬空端、连接符出口、以及纯度（不改图）。
extends GPGTest

const GP_STREAM := preload("res://src/core/service/stream_trace.gd")


# A tiny factory: one node. Positions are irrelevant to traversal but keep the graph realistic.
# 小工厂：一个节点。位置与遍历无关，但让图更接近真实。
func _gpNode(gpId: String) -> GPPIDNode:
	var gpN: GPPIDNode = GPPIDNode.new()
	gpN.gpInstanceId = gpId
	gpN.gpPosition = Vector2(10.0, 20.0)
	return gpN


func _gpEdge(gpId: String, gpFrom: String, gpTo: String, gpKind: String = "PROCESS",
		gpMedium: String = "") -> GPPIDEdge:
	var gpE: GPPIDEdge = GPPIDEdge.new()
	gpE.gpInstanceId = gpId
	gpE.gpKind = gpKind
	gpE.gpFromRef = {"node_id": gpFrom, "port_id": "p1"}
	gpE.gpToRef = {"node_id": gpTo, "port_id": "p2"}
	if gpMedium != "":
		gpE.gpAttrs["medium"] = gpMedium
	return gpE


func _gpGraph(gpNodes: Array, gpEdges: Array) -> GPPIDGraph:
	var gpG: GPPIDGraph = GPPIDGraph.new()
	for gpN in gpNodes:
		gpG.gpNodes.append(gpN)
	for gpE in gpEdges:
		gpG.gpEdges.append(gpE)
	return gpG


func gpTestPeersTable() -> void:
	var gpL1: GPOffPageLink = GPOffPageLink.new()
	gpL1.gpA = {"sheet_id": "s1", "node_id": "c1", "port_id": "p"}
	gpL1.gpB = {"sheet_id": "s2", "node_id": "c2", "port_id": "p"}
	var gpArr: Array[GPOffPageLink] = [gpL1]
	var gpPeers: Dictionary = GP_STREAM.gpPeersFromLinks(gpArr)
	gpEq(gpPeers.size(), 2, "对称：两端都进表 / symmetric: both ends enter the table")
	gpEq(str((gpPeers["c1"] as Dictionary).get("peer_node_id", "")), "c2",
		"c1 的对端是 c2 / c1 peers c2")
	gpEq(str((gpPeers["c2"] as Dictionary).get("peer_sheet_id", "")), "s1",
		"c2 的对端图是 s1 / c2 peers sheet s1")
	var gpArr2: Array[GPOffPageLink] = [gpL1, null]
	var gpPeers2: Dictionary = GP_STREAM.gpPeersFromLinks(gpArr2)
	gpEq(gpPeers2.size(), 2, "null link 被忽略 / null link ignored")


func gpTestLinearTrace() -> void:
	# tank - e1 - pump - e2 - reactor: start from the MIDDLE edge, expect the WHOLE stream.
	# 储罐 - e1 - 泵 - e2 - 反应器：从**中间**那条边起追，期望整股流程。
	var gpG := _gpGraph(
		[_gpNode("tank"), _gpNode("pump"), _gpNode("reactor")],
		[_gpEdge("e1", "tank", "pump"), _gpEdge("e2", "pump", "reactor")])
	var gpR: Dictionary = GP_STREAM.gpTrace(gpG, "e2", {})
	gpEq(bool(gpR.get("ok", false)), true, "中间边可追 / middle edge traces ok")
	gpEq((gpR.get("edges", []) as Array).size(), 2, "两条边全中 / both edges traced")
	gpEq(str((gpR.get("edges", []) as Array)[0]), "e2", "起始边恒在首位 / start edge first")
	gpEq((gpR.get("nodes", []) as Array).size(), 3, "三台设备途经 / three nodes passed")
	var gpMissing: Dictionary = GP_STREAM.gpTrace(gpG, "ghost", {})
	gpEq(bool(gpMissing.get("ok", true)), false, "未知边诚实失败 / unknown edge fails honestly")
	gpCheck((gpMissing.get("edges", []) as Array).is_empty(),
		"失败结果的边集为空 / failed result has no edges")


func gpTestKindIsolation() -> void:
	# reactor also connects a UTILITY header: a PROCESS trace must NOT leak into it.
	# 反应器还接了一根公用工程总管：PROCESS 追踪**不得**漏进去。
	var gpG := _gpGraph(
		[_gpNode("tank"), _gpNode("pump"), _gpNode("reactor"), _gpNode("header")],
		[_gpEdge("e1", "tank", "pump"), _gpEdge("e2", "pump", "reactor"),
			_gpEdge("u1", "reactor", "header", "UTILITY")])
	var gpR: Dictionary = GP_STREAM.gpTrace(gpG, "e1", {})
	gpCheck(not (gpR.get("edges", []) as Array).has("u1"),
		"类别隔离：UTILITY 不入 PROCESS 流 / kind isolation: UTILITY not in a PROCESS trace")
	gpCheck(not (gpR.get("nodes", []) as Array).has("header"),
		"总管节点不入结果 / header node excluded")
	# But tracing the UTILITY line itself works — one rule, no special cases.
	# 而追踪公用工程线本身可行 —— 一条规则，零特例。
	var gpRU: Dictionary = GP_STREAM.gpTrace(gpG, "u1", {})
	gpEq((gpRU.get("edges", []) as Array).size(), 1,
		"UTILITY 自成一网 / UTILITY traces its own network")


func gpTestDanglingAndExits() -> void:
	# pump - e1 - [dangling end]; reactor - e2 - c1(connector to s2/c2).
	# 泵 - e1 - [悬空端]；反应器 - e2 - c1（连接符，通向 s2/c2）。
	var gpE1: GPPIDEdge = _gpEdge("e1", "pump", "pump")
	gpE1.gpFromRef = {"node_id": "pump", "port_id": "p1"}
	gpE1.gpToRef = {"point": [100.0, 200.0]}
	var gpL: GPOffPageLink = GPOffPageLink.new()
	gpL.gpA = {"sheet_id": "s1", "node_id": "c1", "port_id": "p"}
	gpL.gpB = {"sheet_id": "s2", "node_id": "c2", "port_id": "p"}
	var gpPeers: Dictionary = GP_STREAM.gpPeersFromLinks([gpL])
	var gpG := _gpGraph(
		[_gpNode("pump"), _gpNode("reactor"), _gpNode("c1")],
		[gpE1, _gpEdge("e2", "reactor", "c1")])
	var gpR: Dictionary = GP_STREAM.gpTrace(gpG, "e1", gpPeers)
	var gpDang: Array = gpR.get("dangling", []) as Array
	gpEq(gpDang.size(), 1, "悬空端入记录 / dangling end recorded")
	if gpDang.size() == 1:
		gpEq(str((gpDang[0] as Dictionary).get("edge_id", "")), "e1",
			"悬空端归属正确的边 / dangling end maps to the right edge")
	var gpR2: Dictionary = GP_STREAM.gpTrace(gpG, "e2", gpPeers)
	var gpExits: Array = gpR2.get("exits", []) as Array
	gpEq(gpExits.size(), 1, "连接符记录出口 / connector recorded as exit")
	if gpExits.size() == 1:
		gpEq(str((gpExits[0] as Dictionary).get("peer_sheet_id", "")), "s2",
			"出口带对端图号 / exit carries the peer sheet")
	gpCheck(not (gpR2.get("nodes", []) as Array).is_empty(),
		"出口前的设备在结果里 / equipment before the exit is included")


func gpTestCycleAndPurity() -> void:
	# Cycle safety: A-B-A loop must terminate and visit each edge exactly once.
	# 环路安全：A-B-A 环必须终止且每边恰走一次。
	var gpLoop := _gpGraph(
		[_gpNode("a"), _gpNode("b")],
		[_gpEdge("r1", "a", "b"), _gpEdge("r2", "b", "a")])
	var gpRL: Dictionary = GP_STREAM.gpTrace(gpLoop, "r1", {})
	gpEq((gpRL.get("edges", []) as Array).size(), 2,
		"环中每边恰走一次 / each edge in a cycle traced exactly once")
	# Purity: the trace reads but never writes. Pin the array sizes.
	# 纯度：追踪只读不写。钉住数组规模。
	var gpG := _gpGraph(
		[_gpNode("tank"), _gpNode("pump")], [_gpEdge("e1", "tank", "pump")])
	var gpNBefore: int = gpG.gpNodes.size()
	var gpEBefore: int = gpG.gpEdges.size()
	GP_STREAM.gpTrace(gpG, "e1", {})
	gpEq(gpG.gpNodes.size(), gpNBefore, "节点数组未被改动 / node array untouched")
	gpEq(gpG.gpEdges.size(), gpEBefore, "边数组未被改动 / edge array untouched")


func gpTestMediumNetwork() -> void:
	# THE MEDIUM IS THE NETWORK (user ruling 2026-12-23): medium 0002 spans TWO disconnected
	# branches A-e1-B and C-e2-D; a 0003 line e3 must stay out even though it touches "d".
	# **介质即网络**（用户裁定 2026-12-23）：介质 0002 横跨两条互不相连的支路 A-e1-B 与
	# C-e2-D；0003 管线 e3 即便触及 "d" 也**不得**入网。
	var gpG := _gpGraph(
		[_gpNode("a"), _gpNode("b"), _gpNode("c"), _gpNode("d"), _gpNode("x")],
		[_gpEdge("e1", "a", "b", "PROCESS", "0002"),
			_gpEdge("e2", "c", "d", "PROCESS", "0002"),
			_gpEdge("e3", "d", "x", "PROCESS", "0003")])
	var gpR: Dictionary = GP_STREAM.gpTrace(gpG, "e1", {})
	gpEq(bool(gpR.get("ok", false)), true, "介质网络可追 / medium network traces ok")
	var gpEdges: Array = gpR.get("edges", []) as Array
	gpCheck(gpEdges.has("e1") and gpEdges.has("e2"),
		"同介质的两条支路全入网 / both same-medium branches join the network")
	gpCheck(not gpEdges.has("e3"),
		"异介质不入网 / a different medium stays out")
	var gpNodes: Array = gpR.get("nodes", []) as Array
	for gpN in ["a", "b", "c", "d"]:
		gpCheck(gpNodes.has(gpN), "介质流触及的设备入结果 / equipment touched by the medium in: " + gpN)
	gpCheck(not gpNodes.has("x"), "异介质设备不入结果 / the foreign medium's equipment stays out")
	gpEq(str((gpR.get("edges", []) as Array)[0]), "e1", "起始边恒在首位 / start edge first")


func gpTestMediumAbsorption() -> void:
	# An untagged leg BRIDGING two network nodes is a continuation; an untagged leg touching
	# nothing stays out.
	# 两端都落在网内节点的**未填**边是延续段；不触及网络的未填边留在网外。
	var gpG := _gpGraph(
		[_gpNode("a"), _gpNode("b"), _gpNode("c"), _gpNode("d"),
			_gpNode("f"), _gpNode("g")],
		[_gpEdge("e1", "a", "b", "PROCESS", "0002"),
			_gpEdge("e2", "b", "c", "PROCESS", ""),
			_gpEdge("e3", "c", "d", "PROCESS", "0002"),
			_gpEdge("e4", "f", "g", "PROCESS", "")])
	var gpR: Dictionary = GP_STREAM.gpTrace(gpG, "e1", {})
	var gpEdges: Array = gpR.get("edges", []) as Array
	gpCheck(gpEdges.has("e1") and gpEdges.has("e2") and gpEdges.has("e3"),
		"桥接的未填段被吸收为延续 / the bridging untagged leg is absorbed")
	gpCheck(not gpEdges.has("e4"),
		"不触及网络的未填段不入网 / an untagged leg touching nothing stays out")
	# An untagged START edge falls back to kind-level membership: the whole same-kind network.
	# 起始边未填介质时回退到类别级成员制：整个同类网络。
	var gpRU: Dictionary = GP_STREAM.gpTrace(gpG, "e4", {})
	gpEq((gpRU.get("edges", []) as Array).size(), 4,
		"未填起始边按类别成网 / an untagged start edge owns the kind-level network")
