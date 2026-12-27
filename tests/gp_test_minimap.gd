extends "res://tests/gp_test.gd"
# Copyright © 2026 Jonson Wang
#
# Headless tests for the navigation minimap (W19 batch A): the pure coordinate mapping and the
# widget's input contract — all without a live canvas.
# 导航小地图（W19 批次 A）的 headless 测试：纯坐标映射与控件的输入契约 —— 全程无需活动画布。
#
# Four promises are guarded here / 此处守护四条承诺：
#   1. THE FIT PRESERVES THE SCALE. The content rect keeps the world's aspect ratio and is
#      centred — a distorted map would put jumps in the wrong place.
#      **适配保持比例**。内容矩形保持世界的纵横比且居中 —— 变形的地图会让跳转落错位置。
#   2. THE MAPPING ROUND-TRIPS. world -> mini -> world is the identity (within epsilon), so a
#      click lands exactly on the feature the user aimed at.
#      **映射可往返**。世界 -> 小地图 -> 世界的往返是恒等变换（容差内），点击正好落在用户瞄准的图元上。
#   3. THE VIEWPORT RECT IS THE CAMERA'S OWN MATH. position = -offset/zoom, size = viewSize/zoom,
#      straight from screenFromWorld; a zero zoom degrades to an empty rect, never a crash.
#      **视口矩形就是相机自己的数学**。position = -offset/zoom、size = viewSize/zoom，直接来自
#      screenFromWorld；零缩放退化为空矩形，绝不崩溃。
#   4. THE WORLD IS NEVER EMPTY AND THE KEYS ARE BILINGUAL. The bounds degrade sheet -> nodes ->
#      A3 fallback (gpFitContent divides by the extent), and the three i18n keys exist in both
#      languages (gpTr would otherwise silently show the raw key).
#      **世界永不真空、键必须双语**。范围按 图纸 -> 图元并集 -> A3 回退 降级（gpFitContent 要除以
#      范围），三个 i18n 键双语非空（否则 gpTr 会在界面上静默显示裸键名）。
#   5. (W19 batch C) AN EXIT ONLY EXISTS WHERE A LINK IS CLAIMED, AND A CLICK ON IT JUMPS TO THE
#      PEER through the canvas's own funnel. Markers build from the session index; the hit
#      radius beats the draw radius.
#      5.（W19 批次 C）**声称了 link 才有出口，点击出口经画布自己的漏斗跳对端**。标记由会话索引
#      推导；命中半径大于绘制半径。

# ---------------------------------------------------------------------------
# 1. Fit / 适配
# ---------------------------------------------------------------------------

func gpTestFitContentPreservesAspectAndCentres() -> void:
	var gpWorld: Rect2 = Rect2(Vector2(-100.0, -50.0), Vector2(841.0, 594.0))
	var gpC: Rect2 = GPMinimap.gpFitContent(gpWorld, Vector2(220.0, 160.0), 0.88)
	gpCheck(absf(gpC.size.x / gpC.size.y - 841.0 / 594.0) < 0.001,
		"纵横比被保持 / the aspect ratio is preserved")
	var gpExpectedPos: Vector2 = (Vector2(220.0, 160.0) - gpC.size) * 0.5
	gpCheck(gpC.position.distance_to(gpExpectedPos) < 0.01,
		"内容矩形居中 / the content rect is centred")
	gpCheck(gpC.size.x < 220.0 and gpC.size.y < 160.0,
		"内容矩形在面板内 / the content rect fits inside the panel")
	# Position offset of the world must NOT matter: fitting is extent-based.
	# 世界的位置偏移不得影响适配：适配只看范围。
	var gpMoved: Rect2 = Rect2(Vector2(1000.0, 2000.0), Vector2(841.0, 594.0))
	var gpC2: Rect2 = GPMinimap.gpFitContent(gpMoved, Vector2(220.0, 160.0), 0.88)
	gpCheck(gpC.size.distance_to(gpC2.size) < 0.01,
		"适配与世界的位置无关 / the fit is independent of the world position")


# ---------------------------------------------------------------------------
# 2. Roundtrip / 往返
# ---------------------------------------------------------------------------

func gpTestWorldMiniWorldRoundtrips() -> void:
	var gpWorld: Rect2 = Rect2(Vector2(-100.0, -50.0), Vector2(841.0, 594.0))
	var gpContent: Rect2 = GPMinimap.gpFitContent(gpWorld, Vector2(220.0, 160.0), 0.88)
	for gpP: Vector2 in [Vector2(-100.0, -50.0), Vector2(320.5, 247.0),
			Vector2(741.0, 544.0), gpWorld.get_center()]:
		var gpBack: Vector2 = GPMinimap.gpMiniToWorld(
			GPMinimap.gpWorldToMini(gpP, gpWorld, gpContent), gpWorld, gpContent)
		gpCheck(gpBack.distance_to(gpP) < 0.001,
			"往返恒等 / the roundtrip is the identity: " + str(gpP))


# ---------------------------------------------------------------------------
# 3. Viewport rect / 视口矩形
# ---------------------------------------------------------------------------

func gpTestViewportWorldMatchesCameraMath() -> void:
	# worldFromScreen(s) = (s - offset) / zoom, so screen (0,0) and (800,600) at offset (100,50),
	# zoom 2 must map to world (-50,-25) and (350,275).
	# worldFromScreen(s) = (s - offset) / zoom，故 offset (100,50)、zoom 2 下屏幕 (0,0) 与
	# (800,600) 必须映射到世界 (-50,-25) 与 (350,275)。
	var gpVp: Rect2 = GPMinimap.gpViewportWorld(Vector2(100.0, 50.0), 2.0, Vector2(800.0, 600.0))
	gpCheck(gpVp.position.distance_to(Vector2(-50.0, -25.0)) < 0.001,
		"视口左上角正确 / the viewport top-left is correct")
	gpCheck(gpVp.end.distance_to(Vector2(350.0, 275.0)) < 0.001,
		"视口右下角正确 / the viewport bottom-right is correct")
	# Degenerate zoom: empty rect, no crash. / 退化缩放：空矩形，不崩溃。
	gpCheck(GPMinimap.gpViewportWorld(Vector2.ZERO, 0.0, Vector2(800.0, 600.0)).size.x == 0.0,
		"零缩放退化为空矩形 / a zero zoom degrades to an empty rect")


# ---------------------------------------------------------------------------
# 4. Bounds degradation + widget contract / 范围降级与控件契约
# ---------------------------------------------------------------------------

func gpTestWorldBoundsDegradesSheetNodesFallback() -> void:
	var gpSheet: Rect2 = Rect2(Vector2.ZERO, Vector2(841.0, 594.0))
	# With a sheet, a node OUTSIDE the frame still grows the bounds.
	# 有图纸时，图框**外**的图元仍会扩张范围。
	var gpArr: Array[Rect2] = [Rect2(Vector2(900.0, 600.0), Vector2(20.0, 15.0))]
	var gpB: Rect2 = GPMinimap.gpWorldBounds(gpSheet, gpArr)
	gpCheck(gpB.end.x >= 920.0 and gpB.end.y >= 615.0,
		"图框外图元扩张范围 / a node outside the frame grows the bounds")
	# No sheet: the node union is the world. / 无图纸：图元并集就是世界。
	var gpNoSheet: Rect2 = GPMinimap.gpWorldBounds(Rect2(), gpArr)
	gpCheck(gpNoSheet.size.x > 0.0 and gpNoSheet.position.x <= 900.0,
		"无图纸时用图元并集 / without a sheet the node union is the world")
	# Nothing at all: the A3 fallback — NEVER empty. / 全空：A3 回退 —— 永不真空。
	var gpEmpty: Array[Rect2] = []
	gpCheck(GPMinimap.gpWorldBounds(Rect2(), gpEmpty).size == GPMinimap.GP_FALLBACK_WORLD.size,
		"全空回退到 A3 / nothing at all falls back to A3")


func gpTestWidgetInputContract() -> void:
	var gpM: GPMinimap = GPMinimap.new(null)
	# STOP is load-bearing: a pass-through minimap would start a canvas drag under the user's
	# cursor. / STOP 是承重的：穿透的小地图会在用户光标下触发画布拖拽。
	gpEq(gpM.mouse_filter, Control.MOUSE_FILTER_STOP, "鼠标被小地图截住 / the minimap stops the mouse")
	gpEq(gpM.focus_mode, Control.FOCUS_NONE, "小地图不抢焦点 / the minimap never grabs focus")
	gpM.free()


func gpTestKeysBilingual() -> void:
	for gpKey in ["menu.view_minimap", "status.minimap_on", "status.minimap_off"]:
		var gpPair: Dictionary = I18n.GP_STRINGS.get(gpKey, {})
		gpCheck(not gpPair.is_empty(), "键存在 / key present: " + gpKey)
		gpCheck(str(gpPair.get("zh", "")) != "", "中文非空 / zh non-empty: " + gpKey)
		gpCheck(str(gpPair.get("en", "")) != "", "英文非空 / en non-empty: " + gpKey)


# ---------------------------------------------------------------------------
# 5. Batch C: exit markers / 批次 C：出口标记
# ---------------------------------------------------------------------------

# A marker exists ONLY for a connector that claims a link; its state (peer number / broken)
# comes from the session index pushed via GPOffPageIndex.gpSetContext — the documented test
# path, same one the render layer uses.
# 标记只为「声称了 link」的连接符存在；状态（对端图号 / 已断）来自 gpSetContext 推入的
# 会话索引 —— 文档化的测试路径，与渲染层同一条。
func gpTestExitMarkersBuildFromSessionIndex() -> void:
	# Sheet s1 = "01" hosts the local connectors; sheet s2 = "02" is the peer.
	# 图纸 s1 = "01" 宿舍本地连接符；s2 = "02" 是对端。
	var gpNLinked: GPPIDNode = GPPIDNode.new()
	gpNLinked.gpInstanceId = "u-1"
	gpNLinked.gpProps[GPOffPageLink.GP_KEY_LINK_ID] = "L1"
	var gpNDangling: GPPIDNode = GPPIDNode.new()
	gpNDangling.gpInstanceId = "u-2"
	gpNDangling.gpProps[GPOffPageLink.GP_KEY_LINK_ID] = "L-GONE"
	var gpNPlain: GPPIDNode = GPPIDNode.new()
	gpNPlain.gpInstanceId = "u-3"
	var gpNodes: Array = [gpNLinked, gpNDangling, gpNPlain]
	var gpRects: Dictionary = {
		"u-1": Rect2(Vector2(100.0, 100.0), Vector2(20.0, 15.0)),
		"u-2": Rect2(Vector2(300.0, 100.0), Vector2(20.0, 15.0)),
		"u-3": Rect2(Vector2(500.0, 100.0), Vector2(20.0, 15.0)),
	}
	var gpLink: GPOffPageLink = GPOffPageLink.new()
	gpLink.gpInstanceId = "L1"
	gpLink.gpA = {"sheet_id": "s1", "node_id": "u-1", "port_id": "p1"}
	gpLink.gpB = {"sheet_id": "s2", "node_id": "u-9", "port_id": "p2"}
	GPOffPageIndex.gpSetContext([gpLink], {"s1": "01", "s2": "02"}, {}, Callable())
	var gpWorld: Rect2 = Rect2(Vector2.ZERO, Vector2(841.0, 594.0))
	var gpContent: Rect2 = GPMinimap.gpFitContent(gpWorld, Vector2(220.0, 160.0), 0.88)
	var gpMarks: Array[Dictionary] = GPMinimap.gpExitMarkers(gpNodes, gpRects, gpWorld,
		gpContent, Callable())
	GPOffPageIndex.gpClear()
	# Exactly two markers: linked + dangling; the PLAIN node (no link_id) is not an exit.
	# 恰两枚：已连 + 悬空；**无** link_id 的普通节点不是出口。
	gpEq(gpMarks.size(), 2, "恰两枚出口 / exactly two exits")
	# The linked one resolves to the PEER number and is not broken.
	# 已连者解析出**对端**图号且未断。
	var gpM1: Dictionary = {}
	for gpM in gpMarks:
		if str(gpM["id"]) == "u-1":
			gpM1 = gpM
	gpCheck(not gpM1.is_empty(), "已连节点有标记 / the linked node has a marker")
	gpEq(str(gpM1.get("number", "")), "02", "标记写对端图号 / the marker carries the PEER number")
	gpCheck(not bool(gpM1.get("broken", true)), "已连未断 / the linked exit is not broken")
	# Marker position = the node rect centre, mapped through the SAME pure mapping as jumps.
	# 标记位置 = 节点矩形中心，经与跳转**同一**份纯映射。
	var gpExpected: Vector2 = GPMinimap.gpWorldToMini(Vector2(110.0, 107.5), gpWorld, gpContent)
	gpCheck((gpM1.get("pos", Vector2.INF) as Vector2).distance_to(gpExpected) < 0.001,
		"标记位置 = 矩形中心经同一映射 / marker pos = rect centre via the same mapping")
	# The dangling claim IS an exit but reads broken ("?").
	# 悬空声称**仍是**出口，但读作已断（「?」）。
	var gpM2: Dictionary = {}
	for gpM in gpMarks:
		if str(gpM["id"]) == "u-2":
			gpM2 = gpM
	gpCheck(bool(gpM2.get("broken", false)), "悬空声称读作已断 / a dangling claim reads broken")
	gpEq(str(gpM2.get("number", "")), "?", "悬空图号为问号 / the dangling number is \"?\"")


# Marker clicks win over camera jumps, with a generous hit radius; a miss falls through to
# the plain camera jump.
# 标记点击优先于相机跳转，命中半径放宽；未命中回落到普通相机跳转。
func gpTestMarkerHitWinsOverCameraJump() -> void:
	var gpMarks: Array[Dictionary] = [{"id": "u-1", "pos": Vector2(100.0, 80.0)}]
	gpEq(GPMinimap.gpMarkerHit(Vector2(103.0, 82.0), gpMarks, GPMinimap.GP_HIT_R), "u-1",
		"半径内命中 / inside the radius the marker is hit")
	gpEq(GPMinimap.gpMarkerHit(Vector2(150.0, 150.0), gpMarks, GPMinimap.GP_HIT_R), "",
		"未命中回落相机跳转 / a miss falls through to the camera jump")
	# The hit radius is deliberately LARGER than the draw radius (aimability ruling).
	# 命中半径刻意**大于**绘制半径（可瞄准性裁定）。
	gpCheck(GPMinimap.GP_HIT_R > GPMinimap.GP_MARKER_R,
		"命中半径大于绘制半径 / the hit radius exceeds the draw radius")


# The viewport frame is CLAMPED to the map body (user ruling 2026-12-23): a zoomed-out view
# maps to a rect far larger than the widget and its spill lines pollute the whole canvas.
# 视口框**夹取**进图体（用户裁定 2026-12-23）：缩小视图映射出的矩形远大于控件本体，
# 溢出的线会污染整幅画布。
func gpTestViewportClamp() -> void:
	var gpBody: Rect2 = Rect2(Vector2.ZERO, GPMinimap.GP_SIZE)
	# Contained -> unchanged. / 完全在图体内 -> 原样返回。
	var gpIn: Rect2 = Rect2(Vector2(10.0, 10.0), Vector2(50.0, 30.0))
	gpEq(GPMinimap.gpClampRect(gpIn, gpBody), gpIn, "图体内不动 / contained rect unchanged")
	# Overflowing -> clipped to the body on every side. / 溢出 -> 各侧裁进图体。
	var gpOut: Rect2 = Rect2(Vector2(-400.0, -300.0), Vector2(900.0, 700.0))
	var gpCl: Rect2 = GPMinimap.gpClampRect(gpOut, gpBody)
	gpEq(gpCl, gpBody, "溢出矩形裁进图体 / overflowing rect clipped into the body")
	# Disjoint -> empty (caller skips the draw). / 不相交 -> 空（调用方跳过绘制）。
	var gpFar: Rect2 = Rect2(Vector2(500.0, 500.0), Vector2(40.0, 40.0))
	gpEq(GPMinimap.gpClampRect(gpFar, gpBody).size.x, 0.0,
		"不相交返回空矩形 / a disjoint rect comes back empty")
