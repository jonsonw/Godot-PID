# GUT: drawing-readiness aggregator + shared progress bar (W20 phase 5 increment 1).
# GUT：图纸就绪度聚合器 + 共用分段进度条（W20 阶段5 增量1）。
# The aggregator is a PURE function over the graph — no autoloads, no scene tree needed
# beyond what GUT provides; assertions target the frozen report shape and the three
# criterion semantics (dangling ends / tags / title).
# 聚合器是图上的**纯函数**——无 autoload、除 GUT 自带环境外无需场景树；断言针对
# 冻结的报告形态与三条准则语义（悬空端 / 位号 / 标题栏）。
extends GutTest

# Frozen criterion ids (must match GPDrawingReadiness constants).
# 冻结的准则 id（须与 GPDrawingReadiness 常量一致）。
const GP_ID_DANGLING: String = "dangling"
const GP_ID_TAGS: String = "tags"
const GP_ID_TITLE: String = "title"


func _gpRatioFor(gpReport: Dictionary, gpId: String) -> float:
	for gpC: Dictionary in gpReport.get("criteria", []) as Array:
		if str(gpC.get("id", "")) == gpId:
			return float(gpC.get("ratio", 0.0))
	return -1.0


func test_empty_graph_two_thirds_ready() -> void:
	var gpReport: Dictionary = GPDrawingReadiness.gpEvaluate(GPPIDGraph.new())
	var gpCriteria: Array = gpReport.get("criteria", []) as Array
	assert_eq(gpCriteria.size(), 3, "报告须恰好携带三条准则")
	# No edges / no nodes pass their criteria; the empty title holds the ratio at 2/3.
	# 无边 / 无节点各自通过；空标题把整体拉到 2/3。
	assert_almost_eq(float(gpReport.get("ratio", 0.0)), 0.6667, 0.001, "空图就绪度应为 2/3")
	assert_almost_eq(_gpRatioFor(gpReport, GP_ID_DANGLING), 1.0, 0.001, "空图无悬空")
	assert_almost_eq(_gpRatioFor(gpReport, GP_ID_TAGS), 1.0, 0.001, "空图无未命名")
	assert_almost_eq(_gpRatioFor(gpReport, GP_ID_TITLE), 0.0, 0.001, "空标题不通过")


func test_resolved_sheet_is_fully_ready() -> void:
	var gpG: GPPIDGraph = GPPIDGraph.new()
	gpG.gpMeta["title"] = "磨矿车间"
	gpG.gpAddNode(gpG.gpNewNode("u-1", "pump", "P-101"))
	gpG.gpAddNode(gpG.gpNewNode("u-2", "tank", "T-201"))
	gpG.gpAddEdge(gpG.gpNewEdge("e-1", "u-1", "u-2"))
	# A LEGAL free end (empty node_id + point = continues off-sheet) stays "no dangling".
	# **合法**自由端（node_id 空 + point = 延续到他页）仍算「无悬空」。
	var gpE2: GPPIDEdge = gpG.gpNewEdge("e-2", "u-2", "")
	gpE2.gpToRef = { "node_id": "", "port_id": "", "point": [100.0, 200.0] }
	gpG.gpAddEdge(gpE2)
	var gpReport: Dictionary = GPDrawingReadiness.gpEvaluate(gpG)
	assert_almost_eq(float(gpReport.get("ratio", 0.0)), 1.0, 0.001, "全齐图纸就绪度应为 1.0")
	assert_almost_eq(_gpRatioFor(gpReport, GP_ID_DANGLING), 1.0, 0.001, "合法自由端不算悬空")


func test_broken_end_counts_as_dangling() -> void:
	var gpG: GPPIDGraph = GPPIDGraph.new()
	gpG.gpMeta["title"] = "X"
	gpG.gpAddNode(gpG.gpNewNode("u-1", "pump", "P-101"))
	# One end resolves, the other points at a MISSING node → 1 of 2 ends OK.
	# 一端可解析，另一端指向**不存在**的节点 → 2 端中 1 端 OK。
	gpG.gpAddEdge(gpG.gpNewEdge("e-1", "u-1", "ghost"))
	var gpReport: Dictionary = GPDrawingReadiness.gpEvaluate(gpG)
	assert_almost_eq(_gpRatioFor(gpReport, GP_ID_DANGLING), 0.5, 0.001, "半坏管线应为 0.5")
	assert_almost_eq(float(gpReport.get("ratio", 0.0)), 5.0 / 6.0, 0.001, "整体应 (1+1+0.5)/3")


func test_unnamed_node_lowers_tag_ratio() -> void:
	var gpG: GPPIDGraph = GPPIDGraph.new()
	gpG.gpMeta["title"] = "X"
	gpG.gpAddNode(gpG.gpNewNode("u-1", "pump", "P-101"))
	gpG.gpAddNode(gpG.gpNewNode("u-2", "valve", ""))
	var gpReport: Dictionary = GPDrawingReadiness.gpEvaluate(gpG)
	assert_almost_eq(_gpRatioFor(gpReport, GP_ID_TAGS), 0.5, 0.001, "一半位号缺失应为 0.5")


func test_progress_bar_clamps_ratio() -> void:
	var gpBar: GPHudProgressBar = autofree(GPHudProgressBar.new())
	gpBar.gpSetRatio(5.0)
	assert_almost_eq(gpBar.gpRatio, 1.0, 0.001, "超界比例应钳到 1")
	gpBar.gpSetRatio(-1.0)
	assert_almost_eq(gpBar.gpRatio, 0.0, 0.001, "负比例应钳到 0")


func test_pulse_is_safe_without_tree_frame() -> void:
	var gpBar: GPHudProgressBar = autofree(GPHudProgressBar.new())
	gpBar.gpPulse()
	await get_tree().process_frame
	assert_almost_eq(gpBar._gpFlash, 1.0, 0.01, "脉冲启动后瞬时系数应为 1")


# Full widget path: _init → gpUpdate → segments follow criteria count, the percent label
# formats, the tooltip resolves EVERY i18n key (a missing key would read "readiness.…"
# literally), and the pulse does not crash.
# 控件全链路：_init → gpUpdate → 段数随准则数、百分比格式化、提示解析**每一个** i18n 键
#（缺键会直接显示 "readiness.…" 字面量）、脉冲不崩。
func test_readiness_widget_full_update_path() -> void:
	var gpW: GPHudReadiness = GPHudReadiness.new()
	add_child_autofree(gpW)
	var gpReport: Dictionary = GPDrawingReadiness.gpEvaluate(GPPIDGraph.new())
	gpW.gpUpdate(gpReport)
	assert_eq(gpW.gpBar.gpSegments, 3, "段数应随准则数")
	assert_almost_eq(gpW.gpBar.gpRatio, 2.0 / 3.0, 0.001, "条比例应为 2/3")
	assert_eq(gpW.gpPct.text, "67%", "百分比标签应为 67%")
	var gpTip: String = gpW.tooltip_text
	assert_true(gpTip.contains(I18n.gpTr("readiness.title")), "提示须含标题键文案")
	assert_true(gpTip.contains(I18n.gpTr("readiness.criteria.dangling")), "提示须含悬空准则文案")
	assert_true(gpTip.contains(I18n.gpTr("readiness.criteria.tags")), "提示须含位号准则文案")
	assert_true(gpTip.contains(I18n.gpTr("readiness.criteria.title")), "提示须含标题栏准则文案")
	assert_false(gpTip.contains("readiness."), "提示不得残留未解析的键名")
	gpW.gpPulse()
	await get_tree().process_frame


# ---------------------------------------------------------------------------
# Increment 2 / 增量2：edge glow / detail panel / readiness milestone
# ---------------------------------------------------------------------------

# The flash arms at 1.0 and survives a frame (the tween decays it over 0.7s — not
# instantly). With a null style snapshot the motion gate treats it as enabled.
# 脉冲启动即 1.0 且跨帧存活（补间 0.7s 衰减，而非瞬时归零）。样式快照为 null 时
# 动效闸按「允许」处理。
func test_edge_view_flash_arms_and_lingers() -> void:
	var gpG: GPPIDGraph = GPPIDGraph.new()
	gpG.gpAddNode(gpG.gpNewNode("u-1", "pump", "P-101"))
	gpG.gpAddNode(gpG.gpNewNode("u-2", "tank", "T-201"))
	var gpV: GPEdgeView = autofree(GPEdgeView.new())
	gpV.gpInit(gpG.gpNewEdge("e-1", "u-1", "u-2"), gpG)
	add_child(gpV)
	gpV.gpFlash()
	assert_almost_eq(gpV._gpFlashT, 1.0, 0.01, "微光启动系数应为 1")
	await get_tree().process_frame
	assert_true(gpV._gpFlashT > 0.9, "一帧后微光应仍在衰减早期")


# The sweep slice is pure geometry: the arc-length window [25,150] of an L-shaped line
# (two 100-unit legs) must cut 4 points with interpolated ends.
# 扫光切片是纯几何：L 形线（两条 100 长直角边）的弧长区间 [25,150] 应切出 4 点且端点插值。
func test_sweep_slice_cuts_arc_window() -> void:
	var gpPts: PackedVector2Array = PackedVector2Array([
		Vector2(0, 0), Vector2(100, 0), Vector2(100, 100)])
	var gpAcc: PackedFloat32Array = PackedFloat32Array([0.0, 100.0, 200.0])
	var gpSub: PackedVector2Array = GPEdgePainter._gpSlice(gpPts, gpAcc, 25.0, 150.0)
	assert_eq(gpSub.size(), 3, "弧长 25..150 应切出 3 点（跨段拐点不重复）")
	assert_almost_eq(gpSub[0].x, 25.0, 0.01, "头端应插值在第一段弧长 25 处")
	assert_almost_eq(gpSub[1].x, 100.0, 0.01, "中点应为拐点 x")
	assert_almost_eq(gpSub[1].y, 0.0, 0.01, "中点应为拐点 y")
	assert_almost_eq(gpSub[2].y, 50.0, 0.01, "尾端应插值在第二段弧长 50 处")


# The detail panel toggles with a row per criterion + the title line, and refreshes on
# gpUpdate while visible. It is a plain top-level Control — never a Window.
# 明细浮层点击开合：每准则一行 + 标题行，可见期间随 gpUpdate 刷新。它是普通 top_level
# Control —— 绝不是 Window。
func test_detail_panel_toggle_and_rows() -> void:
	var gpW: GPHudReadiness = GPHudReadiness.new()
	add_child_autofree(gpW)
	gpW.gpUpdate(GPDrawingReadiness.gpEvaluate(GPPIDGraph.new()))
	gpW.gpToggleDetail()
	assert_true(gpW._gpDetail.visible, "首次点击应展开")
	assert_true(gpW._gpDetail.top_level, "浮层须 top_level（不扰状态条布局）")
	var gpRows: VBoxContainer = gpW._gpDetail.get_node("Rows") as VBoxContainer
	assert_eq(gpRows.get_child_count(), 4, "行数应为 标题+3 准则")
	gpW.gpToggleDetail()
	assert_false(gpW._gpDetail.visible, "再次点击应收起")


# The readiness milestone maps to a real builtin card (the gate-2 loop is data-driven;
# this pins the NEW key explicitly so a rename cannot slip silently).
# 就绪度里程碑映射到真实内置卡（门 2 的循环是数据驱动的；此处**显式**钉新键，改名将当场红）。
func test_readiness_milestone_maps_to_builtin_card() -> void:
	var gpCardId: String = GPKnowledgeMilestones.gpCardIdFor(GPKnowledgeMilestones.GP_M_READY)
	assert_eq(gpCardId, "k-core-milestone-first-ready", "竣工里程碑须映射到内置卡")
	var gpPack: GPKnowledgePack = GPKnowledgePack.gpFromDict(GPKnowledgePackCore.gpPackDict())
	assert_true(gpPack.gpCardById(gpCardId) != {}, "内置包须真实携带竣工卡")
