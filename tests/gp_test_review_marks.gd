extends "res://tests/gp_test.gd"
# Headless regression tests for the canvas RED-PEN MARK patch (W15 patch, ADR-49 D3):
# the four kinds' normalization law (legacy archives without "kind" -> freehand), the
# per-kind geometry refusals as honest empty dicts, sheet filtering / dropping, the io
# roundtrip (read side + byte-stable attach), the session coordinator plumbing, and the
# annotate capability mapping.
# 画布**红笔标注**补丁的 headless 回归测试（W15 补丁，ADR-49 D3）：四种笔型的归一化执法
#（不带 "kind" 的旧档 → freehand）、按笔型的几何拒绝（诚实空字典）、按图纸过滤 / 清除、
# io 往返（读侧 + 字节稳定挂载）、会话协调器管线，以及批注能力映射。


# Legacy shape compatibility: a pre-patch markup (no kind) normalizes to freehand, unchanged.
# 旧形态兼容：补丁前的笔迹（无 kind）归一化为 freehand，逐字段不变。
func gpTestLegacyFreehand() -> void:
	var gpRaw: Dictionary = {
		"sheet_id": "sheet-1", "author": "li", "at": "2026-11-26T09:00:00",
		"pts": [[1.0, 2.0], [3.0, 4.0], [5.5, 6.5]],
	}
	var gpM: Dictionary = GPReviewMark.gpNormalize(gpRaw)
	gpEq(str(gpM.get("kind", "")), "freehand", "a kind-less legacy stroke must be freehand")
	gpEq((gpM.get("pts", []) as Array).size(), 3, "freehand must keep every point")
	gpEq(str(gpM.get("sheet_id", "")), "sheet-1", "legacy fields must ride through")


# The Vector2 -> [x, y] bridge (the exact crash the arrow tool hit: a UI draft passed
# Vector2 straight into gpNormalize and died on `as Array`).
# Vector2 → [x, y] 桥梁（箭头工具实际崩溃路径：UI 草稿把 Vector2 直塞 gpNormalize，
# 死在 `as Array`）。
func gpTestSerializePts() -> void:
	var gpSer: Array = GPReviewMark.gpSerializePts(
		[Vector2(1.5, 2.5), Vector2(3.0, 4.0)] as Array)
	gpEq(gpSer.size(), 2, "two Vector2 drafts must serialize to two points")
	gpEq((gpSer[0] as Array).size(), 2, "each point must be an [x, y] pair")
	gpEq(float((gpSer[0] as Array)[0]), 1.5, "x must survive the bridge")
	gpEq(float((gpSer[1] as Array)[1]), 4.0, "y must survive the bridge")
	# A serialized mark must pass the full normalization (the end-to-end law).
	# 序列化后的标注必须通过完整归一化（端到端执法）。
	var gpNorm: Dictionary = GPReviewMark.gpNormalize(
		{"kind": "arrow", "pts": gpSer})
	gpEq(str(gpNorm.get("kind", "")), "arrow",
		"a serialized arrow must normalize cleanly (the crash regression pin)")
	# [x, y] pairs pass through; junk is dropped. / [x, y] 对原样透传；垃圾点被丢弃。
	gpEq(GPReviewMark.gpSerializePts([[1.0, 2.0], "junk", [3.0]]).size(), 1,
		"only well-formed pairs survive the bridge")


# The per-kind geometry law. / 按笔型的几何执法。
func gpTestKindGeometry() -> void:
	# freehand needs >= 2 points / 自由笔须 >= 2 点
	gpEq((GPReviewMark.gpNormalize({"pts": [[1.0, 1.0]]}) as Dictionary).size(), 0,
		"a one-point freehand must refuse")
	# line / arrow need exactly 2 points / 直线 / 箭头须恰 2 点
	var gpLine: Dictionary = GPReviewMark.gpNormalize(
		{"kind": "line", "pts": [[0.0, 0.0], [10.0, 0.0]]})
	gpEq(str(gpLine.get("kind", "")), "line", "a 2-point line must pass")
	gpEq((GPReviewMark.gpNormalize(
		{"kind": "line", "pts": [[0.0, 0.0], [1.0, 0.0], [2.0, 0.0]]}) as Dictionary).size(), 0,
		"a 3-point line must refuse")
	var gpArrow: Dictionary = GPReviewMark.gpNormalize(
		{"kind": "arrow", "pts": [[0.0, 0.0], [10.0, 5.0]]})
	gpEq(str(gpArrow.get("kind", "")), "arrow", "a 2-point arrow must pass")
	# text needs 1 point + non-empty text / 文字须 1 点 + 非空文字
	var gpText: Dictionary = GPReviewMark.gpNormalize(
		{"kind": "text", "pts": [[5.0, 5.0]], "text": "  缺切断阀  "})
	gpEq(str(gpText.get("kind", "")), "text", "a text mark with text must pass")
	gpEq(str(gpText.get("text", "")), "缺切断阀", "the text payload must keep its content")
	gpEq((GPReviewMark.gpNormalize(
		{"kind": "text", "pts": [[5.0, 5.0]], "text": "   "}) as Dictionary).size(), 0,
		"a blank text mark must refuse")
	gpEq((GPReviewMark.gpNormalize(
		{"kind": "text", "pts": [[5.0, 5.0], [6.0, 6.0]], "text": "x"}) as Dictionary).size(), 0,
		"a 2-point text mark must refuse")
	# an unknown kind falls back to freehand (defensive) / 未知笔型防御性回落 freehand
	gpEq(str(GPReviewMark.gpNormalize({"kind": "cloud", "pts": [
		[0.0, 0.0], [1.0, 1.0]]}).get("kind", "")), "freehand",
		"an unknown kind must fall back to freehand")


# Sheet filtering and dropping preserve order and foreign sheets. / 按图纸过滤与清除保持
# 顺序与外部图纸。
func gpTestSheetFilterAndDrop() -> void:
	var gpMarks: Array = [
		GPReviewMark.gpNormalize({"sheet_id": "s1", "pts": [[0.0, 0.0], [1.0, 1.0]]}),
		GPReviewMark.gpNormalize({"sheet_id": "s2", "pts": [[2.0, 0.0], [3.0, 1.0]]}),
		GPReviewMark.gpNormalize({"sheet_id": "s1", "pts": [[4.0, 0.0], [5.0, 1.0]]}),
	]
	gpEq(GPReviewMark.gpForSheet(gpMarks, "s1").size(), 2, "s1 must own exactly 2 marks")
	gpEq(GPReviewMark.gpForSheet(gpMarks, "s2").size(), 1, "s2 must own exactly 1 mark")
	var gpDropped: Array = GPReviewMark.gpDropSheet(gpMarks, "s1")
	gpEq(gpDropped.size(), 1, "dropping s1 must leave exactly s2's mark")
	gpEq(str((gpDropped[0] as Dictionary).get("sheet_id", "")), "s2",
		"the survivor must be s2's mark")


# The io roundtrip: read side normalizes through GPReviewMark, content detection and the
# byte-stable attach carry markups. / io 往返：读侧经 GPReviewMark 归一化，内容判定与
# 字节稳定挂载携带标注。
func gpTestIoRoundtrip() -> void:
	var gpRoot: Dictionary = {
		"review": {"markups": [
			{"sheet_id": "s1", "author": "li", "at": "t0", "kind": "arrow",
				"pts": [[0.0, 0.0], [9.0, 9.0]]},
			{"garbage": true},
		]} as Dictionary,
	}
	var gpRev: Dictionary = GPReviewIo.gpReadReview(gpRoot)
	var gpMarks: Array = gpRev.get("markups", []) as Array
	gpEq(gpMarks.size(), 1, "read must keep only the valid mark")
	gpEq(str((gpMarks[0] as Dictionary).get("kind", "")), "arrow",
		"the arrow kind must survive the read side")
	gpCheck(GPReviewIo.gpHasContent(gpRev), "markups alone must count as content")
	# An empty review erases the key (byte stability). / 空校审擦除键（字节稳定）。
	var gpOut: Dictionary = {}
	GPReviewIo.gpAttachReview(gpOut, {}, GPReviewIo.gpEmptyReview())
	gpCheck(not gpOut.has("review"), "an empty review must ERASE the key")
	var gpOut2: Dictionary = {}
	GPReviewIo.gpAttachReview(gpOut2, {}, gpRev)
	gpEq((gpOut2.get("review", {}) as Dictionary).get("markups", [] as Array).size(), 1,
		"a content-bearing review must ride into the container")


# The session coordinator plumbing: append / view / replace / reset.
# 会话协调器管线：追加 / 读取 / 整体替换 / 重置。
func gpTestCoordinatorPlumbing() -> void:
	GPReviewCoordinator.gpReset()
	GPReviewCoordinator.gpSyncFromPayload({}, [])
	GPReviewCoordinator.gpAddMarkup(
		GPReviewMark.gpNormalize({"sheet_id": "s1", "pts": [[0.0, 0.0], [1.0, 1.0]]}))
	GPReviewCoordinator.gpAddMarkup(
		GPReviewMark.gpNormalize({"sheet_id": "s2", "pts": [[2.0, 0.0], [3.0, 1.0]]}))
	gpEq(GPReviewCoordinator.gpCommentsMarkups().size(), 2,
		"two appends must yield two markups")
	# The save path must see them too. / 保存路径同样必须看到它们。
	gpEq((GPReviewCoordinator.gpReviewForSave().get("markups", []) as Array).size(), 2,
		"gpReviewForSave must carry the markups")
	GPReviewCoordinator.gpSetMarkups(GPReviewMark.gpDropSheet(
		GPReviewCoordinator.gpCommentsMarkups(), "s1"))
	gpEq(GPReviewCoordinator.gpCommentsMarkups().size(), 1,
		"a drop must shrink the session list")
	GPReviewCoordinator.gpReset()
	gpEq(GPReviewCoordinator.gpCommentsMarkups().size(), 0, "reset must empty the list")


# The annotate capability maps reviewer-only by default. / 批注能力默认仅授校审者。
func gpTestAnnotateCapability() -> void:
	GPPermissions.gpClearSession()
	GPPermissions.gpSetProjectMatrix({})
	GPPermissions.gpSetSession("reviewer-a", ["reviewer"] as Array[String])
	gpCheck(GPPermissions.gpCanAnnotate(), "a reviewer must be able to annotate")
	GPPermissions.gpSetSession("designer-a", ["designer"] as Array[String])
	gpCheck(not GPPermissions.gpCanAnnotate(),
		"a designer must NOT annotate (red pen is the reviewer's)")
	GPPermissions.gpSetSession("manager-a", ["manager"] as Array[String])
	gpCheck(not GPPermissions.gpCanAnnotate(),
		"a manager must NOT annotate either (ADR-49: manager does not draw)")
	GPPermissions.gpClearSession()
	GPReviewCoordinator.gpReset()


# The toolbox DECISION matrix (capability, not role): pure reviewer / manager get the
# toolbox; designer, admin+designer seed and the no-gate local bypass keep the palette.
# 工具箱**决策矩阵**（按能力，不按角色）：纯校审者 / 管理者拿工具箱；设计者、admin 叠加
# designer 种子与无门 local 旁路保持图元库。
func gpTestToolboxDecisionMatrix() -> void:
	GPPermissions.gpSetProjectMatrix({})
	GPPermissions.gpSetSession("r", ["reviewer"] as Array[String])
	gpCheck(GPReviewToolbox.gpWantsToolbox(), "a pure reviewer must get the toolbox")
	GPPermissions.gpSetSession("m", ["manager"] as Array[String])
	gpCheck(GPReviewToolbox.gpWantsToolbox(),
		"a manager (no-draw ruling) must get the toolbox too")
	GPPermissions.gpSetSession("d", ["designer"] as Array[String])
	gpCheck(not GPReviewToolbox.gpWantsToolbox(),
		"a designer must keep the symbol palette")
	GPPermissions.gpSetSession("a", ["manager", "designer"] as Array[String])
	gpCheck(not GPReviewToolbox.gpWantsToolbox(),
		"an admin+designer seed must keep the palette (capability union)")
	GPPermissions.gpSetSession("local", [] as Array[String])
	gpCheck(not GPReviewToolbox.gpWantsToolbox(),
		"the no-gate local bypass must keep the palette")
	GPPermissions.gpClearSession()
	GPReviewCoordinator.gpReset()
