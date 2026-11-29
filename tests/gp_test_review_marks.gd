extends "res://tests/gp_test.gd"
# Headless regression tests for the canvas RED-PEN MARK patch (W15 patch, ADR-49 D3):
# the four kinds' normalization law (legacy archives without "kind" -> freehand), the
# per-kind geometry refusals as honest empty dicts, sheet filtering / dropping, the io
# roundtrip (read side + byte-stable attach), the session coordinator plumbing, and the
# annotate capability mapping.
# 画布**红笔标注**补丁的 headless 回归测试（W15 补丁，ADR-49 D3）：四种笔型的归一化执法
#（不带 "kind" 的旧档 → freehand）、按笔型的几何拒绝（诚实空字典）、按图纸过滤 / 清除、
# io 往返（读侧 + 字节稳定挂载）、会话协调器管线，以及批注能力映射。

# The live-listener fire counter (R7: a member method, not a lambda).
# 实时监听的触发计数（R7：成员方法而非 lambda）。
var _gpFireCount: int = 0


func _gpFire() -> void:
	_gpFireCount += 1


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
	# The TEXT commit path uses the same bridge (the second crash regression pin: a raw
	# Vector2 in pts killed gpNormalize at the text window).
	# 文字提交走**同一条桥梁**（第二枚崩溃回归钉：pts 里的裸 Vector2 在文字窗口击穿
	# gpNormalize）。
	var gpTextNorm: Dictionary = GPReviewMark.gpNormalize({"kind": "text",
		"pts": GPReviewMark.gpSerializePts([Vector2(7.0, 8.0)]), "text": "缺切断阀"})
	gpEq(str(gpTextNorm.get("kind", "")), "text",
		"a serialized one-point text must normalize cleanly")
	gpEq(str(gpTextNorm.get("text", "")), "缺切断阀", "text must survive the bridge")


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


# Stroke-center anchors: the comment raised after circling points AT the circle.
# 笔迹中点锚点：圈画后提出的意见指向那个圈。
func gpTestStrokeCenter() -> void:
	var gpMark: Dictionary = GPReviewMark.gpNormalize(
		{"sheet_id": "s1", "kind": "arrow", "pts": [[0.0, 0.0], [10.0, 4.0]]})
	var gpC: Array = GPReviewMark.gpStrokeCenter(gpMark)
	gpEq(gpC.size(), 1, "a valid stroke must yield one anchor point")
	gpEq(float(((gpC[0] as Array)[0])), 5.0, "the anchor x must be the bbox center")
	gpEq(float(((gpC[0] as Array)[1])), 2.0, "the anchor y must be the bbox center")
	var gpLast: Array = GPReviewMark.gpLastStrokeCenter([
		GPReviewMark.gpNormalize({"sheet_id": "s1", "pts": [[0.0, 0.0], [2.0, 2.0]]}),
		GPReviewMark.gpNormalize({"sheet_id": "s2", "pts": [[0.0, 0.0], [100.0, 100.0]]}),
		GPReviewMark.gpNormalize({"sheet_id": "s1", "pts": [[0.0, 0.0], [10.0, 4.0]]}),
	], "s1")
	gpEq(float(((gpLast[0] as Array)[0])), 5.0,
		"the last stroke of s1 must win (not another sheet's)")
	gpEq(GPReviewMark.gpLastStrokeCenter([], "s1").size(), 0,
		"a mark-less sheet must yield an empty anchor")


# Comments carry the anchor through normalization; legacy archives normalize to empty.
# 意见锚点随归一化存活；旧档归一化为空。
func gpTestCommentAnchor() -> void:
	var gpC: Dictionary = GPReviewComment.gpNormalize(
		{"id": "c1", "text": "ok", "anchor": [3.0, 4.0]})
	gpEq((gpC.get("anchor", []) as Array).size(), 2, "a valid anchor must survive")
	gpEq(float(((gpC.get("anchor", []) as Array)[1])), 4.0, "the anchor y must ride")
	var gpOld: Dictionary = GPReviewComment.gpNormalize({"id": "c2", "text": "old"})
	gpEq((gpOld.get("anchor", []) as Array).size(), 0,
		"a legacy comment must normalize to an empty anchor")
	gpEq((GPReviewComment.gpNormalize(
		{"id": "c3", "text": "junk", "anchor": ["x"]}).get("anchor", []) as Array).size(), 0,
		"a malformed anchor must drop to empty")


# Notifications: normalization law, unread counting and the inbox-read act.
# 通知：归一化执法、未读计数与收件箱阅读动作。
func gpTestNotifications() -> void:
	var gpN: Dictionary = GPReviewIo.gpNormalizeNotification(
		{"to": "zhang", "sheet_id": "s1", "at": "t0", "text": "closed"})
	gpEq(str(gpN.get("to", "")), "zhang", "a valid notification must survive")
	gpEq(str(gpN.get("read_at", "")), "", "a fresh notification must be UNREAD")
	gpEq((GPReviewIo.gpNormalizeNotification({"to": "  "}) as Dictionary).size(), 0,
		"a notification without a recipient must refuse")
	GPReviewCoordinator.gpReset()
	GPReviewCoordinator.gpSyncFromPayload({}, [])
	GPReviewCoordinator.gpAddNotification(gpN)
	gpCheck(GPReviewIo.gpHasContent(GPReviewCoordinator.gpReviewForSave()),
		"notifications alone must count as content")
	gpEq(GPReviewCoordinator.gpUnreadCount("zhang"), 1,
		"zhang must see exactly one unread notification")
	gpEq(GPReviewCoordinator.gpUnreadCount("li"), 0,
		"li must see none (it is addressed to zhang)")
	GPReviewCoordinator.gpMarkNotificationsRead("zhang")
	gpEq(GPReviewCoordinator.gpUnreadCount("zhang"), 0,
		"opening the inbox must mark zhang's notifications read")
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


# The dedicated mark stack: add / del / mod ops forward AND backward, order restoration.
# 专属标注栈：add / del / mod op 的正向与逆向，顺序恢复。
func gpTestMarkStackOps() -> void:
	var gpA: Dictionary = GPReviewMark.gpNormalize(
		{"sheet_id": "s1", "pts": [[0.0, 0.0], [1.0, 1.0]]})
	gpA["id"] = "mk-a"
	var gpB: Dictionary = GPReviewMark.gpNormalize(
		{"sheet_id": "s1", "kind": "arrow", "pts": [[2.0, 0.0], [3.0, 1.0]]})
	gpB["id"] = "mk-b"
	# add: forward appends, backward removes. / add：正向追加，逆向移除。
	gpEq(GPReviewMarkStack.gpApply([gpA], GPReviewMarkStack.gpOpAdd(gpB), true).size(), 2,
		"a forward add must append")
	gpEq(GPReviewMarkStack.gpApply([gpA, gpB], GPReviewMarkStack.gpOpAdd(gpB), false).size(), 1,
		"the add's undo must remove the added mark")
	# del single: forward removes, backward restores AT THE ORIGINAL INDEX.
	# del 单笔：正向移除，逆向按**原位**恢复。
	var gpDelOp: Dictionary = GPReviewMarkStack.gpOpDel([gpA], 0)
	var gpAfterDel: Array = GPReviewMarkStack.gpApply([gpA, gpB], gpDelOp, true)
	gpEq(gpAfterDel.size(), 1, "a forward del must remove the victim")
	gpEq(str((gpAfterDel[0] as Dictionary).get("id", "")), "mk-b",
		"the survivor must keep its id")
	var gpRestored: Array = GPReviewMarkStack.gpApply(gpAfterDel, gpDelOp, false)
	gpEq(gpRestored.size(), 2, "the del's undo must restore the victim")
	gpEq(str((gpRestored[0] as Dictionary).get("id", "")), "mk-a",
		"the restore must return to the ORIGINAL position")
	# del batch (the clear-sheet shape). / del 批量（清除本图形态）。
	var gpClrOp: Dictionary = GPReviewMarkStack.gpOpDel([gpA, gpB], 0)
	gpEq(GPReviewMarkStack.gpApply([gpA, gpB], gpClrOp, true).size(), 0,
		"a batch del must empty the list")
	gpEq(GPReviewMarkStack.gpApply([], gpClrOp, false).size(), 2,
		"a batch del's undo must restore everything")
	# mod: forward takes after, backward takes before. / mod：正向取 after，逆向取 before。
	var gpMoved: Dictionary = gpB.duplicate(true)
	gpMoved["pts"] = [[20.0, 0.0], [30.0, 1.0]]
	var gpModOp: Dictionary = GPReviewMarkStack.gpOpMod(gpB, gpMoved)
	var gpModF: Array = GPReviewMarkStack.gpApply([gpA, gpB], gpModOp, true)
	gpEq(float((((gpModF[1] as Dictionary).get("pts", []) as Array)[0] as Array)[0]), 20.0,
		"the forward mod must take the AFTER shape")
	var gpModB: Array = GPReviewMarkStack.gpApply(gpModF, gpModOp, false)
	gpEq(float((((gpModB[1] as Dictionary).get("pts", []) as Array)[0] as Array)[0]), 2.0,
		"the backward mod must restore the BEFORE shape")


# Ids: backfilled deterministically, existing ids untouched, no collisions, idempotent.
# id：确定性回填，已有 id 不动，不撞号，幂等。
func gpTestEnsureIds() -> void:
	var gpFilled: Array = GPReviewMark.gpEnsureIds([
		{"kind": "line", "pts": [[0.0, 0.0], [1.0, 1.0]]},
		{"kind": "line", "pts": [[2.0, 0.0], [3.0, 1.0]], "id": "custom-7"},
		{"kind": "line", "pts": [[4.0, 0.0], [5.0, 1.0]]},
	])
	gpEq(str((gpFilled[1] as Dictionary).get("id", "")), "custom-7",
		"an existing id must survive untouched")
	gpCheck(str((gpFilled[0] as Dictionary).get("id", "")) != "",
		"a blank id must be backfilled")
	gpCheck(str((gpFilled[0] as Dictionary).get("id", "")) \
			!= str((gpFilled[2] as Dictionary).get("id", "")),
		"two backfilled ids must not collide")
	var gpAgain: Array = GPReviewMark.gpEnsureIds(gpFilled)
	gpEq(str((gpAgain[0] as Dictionary).get("id", "")),
		str((gpFilled[0] as Dictionary).get("id", "")),
		"a re-pass must be idempotent (stable ids)")


# Coordinator undo / redo across add / update / delete / clear-sheet.
# 协调器跨 追加 / 修改 / 删除 / 清除本图 的撤销与重做。
func gpTestCoordinatorUndoRedo() -> void:
	GPReviewCoordinator.gpReset()
	GPReviewCoordinator.gpSyncFromPayload({}, [])
	var gpStored: Dictionary = GPReviewCoordinator.gpAddMarkup(
		GPReviewMark.gpNormalize(
			{"sheet_id": "s1", "kind": "arrow", "pts": [[0.0, 0.0], [10.0, 0.0]]}))
	gpEq(GPReviewCoordinator.gpCommentsMarkups().size(), 1, "the add must land")
	gpCheck(str(gpStored.get("id", "")) != "", "the stored mark must carry an assigned id")
	gpCheck(GPReviewCoordinator.gpUndo(), "an undo must be available after an add")
	gpEq(GPReviewCoordinator.gpCommentsMarkups().size(), 0, "the undo must remove the mark")
	gpCheck(GPReviewCoordinator.gpRedo(), "a redo must be available after an undo")
	gpEq(GPReviewCoordinator.gpCommentsMarkups().size(), 1, "the redo must bring the mark back")
	# update (move) / 修改（拖移）。
	var gpBefore: Dictionary = GPReviewCoordinator.gpCommentsMarkups()[0] as Dictionary
	var gpAfter: Dictionary = gpBefore.duplicate(true)
	gpAfter["pts"] = [[100.0, 0.0], [110.0, 0.0]]
	gpCheck(GPReviewCoordinator.gpUpdateMark(gpBefore, gpAfter), "an update must apply")
	gpEq(float((((GPReviewCoordinator.gpCommentsMarkups()[0] as Dictionary)
		.get("pts", []) as Array)[0] as Array)[0]), 100.0, "the moved point must ride")
	gpCheck(GPReviewCoordinator.gpUndo(), "the update must be undoable")
	gpEq(float((((GPReviewCoordinator.gpCommentsMarkups()[0] as Dictionary)
		.get("pts", []) as Array)[0] as Array)[0]), 0.0,
		"the undo must restore the ORIGINAL shape")
	# delete + undo / 删除与撤销删除。
	gpCheck(GPReviewCoordinator.gpDeleteMark(str(gpAfter.get("id", ""))),
		"a delete by id must apply")
	gpEq(GPReviewCoordinator.gpCommentsMarkups().size(), 0,
		"the delete must remove the mark")
	gpCheck(GPReviewCoordinator.gpUndo(), "the delete must be undoable")
	gpEq(GPReviewCoordinator.gpCommentsMarkups().size(), 1,
		"the delete's undo must restore the mark")
	# clear sheet as ONE batch op, foreign sheets survive, undo restores. NOTE: the
	# restored s1 arrow from the block above is still in the list, so s1 owns TWO marks.
	# 清除本图为一个批量 op，外部图纸幸存，撤销恢复。注：上一块撤销恢复的 s1 箭头仍在表中，
	# 故 s1 名下有**两条**。
	GPReviewCoordinator.gpAddMarkup(GPReviewMark.gpNormalize(
		{"sheet_id": "s1", "pts": [[0.0, 0.0], [1.0, 1.0]]}))
	GPReviewCoordinator.gpAddMarkup(GPReviewMark.gpNormalize(
		{"sheet_id": "s2", "pts": [[0.0, 0.0], [1.0, 1.0]]}))
	gpEq(GPReviewCoordinator.gpClearSheetMarks("s1"), 2,
		"the clear must report its victims (the restored arrow included)")
	gpEq(GPReviewCoordinator.gpCommentsMarkups().size(), 1,
		"only foreign sheets' marks must survive the clear")
	gpCheck(GPReviewCoordinator.gpUndo(), "the clear must be undoable")
	gpEq(GPReviewCoordinator.gpCommentsMarkups().size(), 3,
		"the clear's undo must restore the sheet's marks")
	GPReviewCoordinator.gpReset()


# The MUTATION gate (2026-11-26 fourth ruling): ONLY the reviewer mutates marks — designer
# and manager are refused at the COORDINATOR (the ONE enforcement point); the no-gate
# local bypass still allows everything.
# **变更硬闸**（2026-11-26 第四次拍板）：仅校审者可变更标注 —— 设计者与管理者在**协调器**
# 处被拒（唯一执法点）；无门 local 旁路照旧全通。
func gpTestMutationGate() -> void:
	GPReviewCoordinator.gpReset()
	GPPermissions.gpClearSession()
	GPPermissions.gpSetProjectMatrix({})
	var gpM: Dictionary = GPReviewCoordinator.gpAddMarkup(GPReviewMark.gpNormalize(
		{"sheet_id": "s1", "pts": [[0.0, 0.0], [1.0, 1.0]]}))
	gpCheck(not gpM.is_empty(), "the no-gate local bypass must still draw marks")
	var gpStoredId: String = str(gpM.get("id", ""))
	GPPermissions.gpSetSession("designer-a", ["designer"] as Array[String])
	gpEq(GPReviewCoordinator.gpAddMarkup(GPReviewMark.gpNormalize(
		{"sheet_id": "s1", "pts": [[2.0, 2.0], [3.0, 3.0]]})).size(), 0,
		"a designer must NOT draw marks")
	gpCheck(not GPReviewCoordinator.gpDeleteMark(gpStoredId),
		"a designer must NOT delete marks")
	gpCheck(not GPReviewCoordinator.gpUndo(), "a designer must NOT undo mark ops")
	gpEq(GPReviewCoordinator.gpClearSheetMarks("s1"), 0,
		"a designer must NOT clear a sheet's marks")
	GPPermissions.gpSetSession("reviewer-a", ["reviewer"] as Array[String])
	gpCheck(GPReviewCoordinator.gpDeleteMark(gpStoredId), "the reviewer deletes marks")
	gpEq(GPReviewCoordinator.gpCommentsMarkups().size(), 0,
		"the reviewer's delete must remove the mark")
	gpCheck(GPReviewCoordinator.gpUndo(), "the reviewer undoes the delete")
	GPPermissions.gpClearSession()
	GPReviewCoordinator.gpReset()


# The REVIEW LAYER (2026-11-26 fourth ruling): a loop-closed sheet's ink and comments hide
# by default; the toggle forces them visible; the export checkable rides or drops the ink.
# **校审图层**（2026-11-26 第四次拍板）：闭环图纸的墨水与意见默认隐藏；开关强制显示；
# 导出勾选项决定墨水是否随纸。
func gpTestLayerAndExportToggles() -> void:
	GPReviewCoordinator.gpReset()
	var gpOpen: Dictionary = GPReviewComment.gpNew("c1", "s1", "li", "add nozzle", "t0")
	GPReviewCoordinator.gpSyncFromPayload({"comments": [gpOpen]}, [])
	gpCheck(not GPReviewCoordinator.gpSheetLoopClosed("s1"),
		"an open comment keeps its sheet's ink visible")
	gpEq(GPReviewCoordinator.gpExportMarks().size(), 0,
		"the export marks must be EMPTY while the checkable is off")
	var gpClosed: Dictionary = GPReviewComment.gpNormalize(
		{"id": "c1", "sheet_id": "s1", "author": "li", "text": "done", "state": "closed"})
	GPReviewCoordinator.gpSyncFromPayload({"comments": [gpClosed]}, [])
	gpCheck(GPReviewCoordinator.gpSheetLoopClosed("s1"),
		"a sheet whose comments are ALL closed is loop-closed")
	gpCheck(not GPReviewCoordinator.gpSheetLoopClosed("s2"),
		"a sheet with no comments is never loop-closed")
	gpCheck(GPReviewCoordinator.gpToggleReviewLayer(),
		"the layer toggle must switch ON")
	GPReviewCoordinator.gpReset()
	gpCheck(not GPReviewCoordinator.gpReviewLayerOn,
		"the project reset must drop the layer toggle")
	# Export checkable: on -> the session markups ride. / 导出勾选：开 -> 会话标注随纸。
	GPReviewCoordinator.gpSyncFromPayload(GPReviewIo.gpEmptyReview(), [])
	GPReviewCoordinator.gpAddMarkup(GPReviewMark.gpNormalize(
		{"sheet_id": "s1", "pts": [[0.0, 0.0], [1.0, 1.0]]}))
	gpCheck(GPReviewCoordinator.gpToggleExportMarks(), "the export toggle must switch ON")
	gpEq(GPReviewCoordinator.gpExportMarks().size(), 1,
		"with the checkable ON the session markups must ride")
	GPReviewCoordinator.gpReset()
	gpEq(GPReviewCoordinator.gpExportMarks().size(), 0,
		"the project reset must drop the export checkable")


# ---- comment<->mark binding (2026-11-29 scheme C) / 意见与标注的挂靠（2026-11-29 方案 C）----

# mark_ids normalization: legacy absent -> empty, junk dropped, duplicates deduped.
# mark_ids 归一化：旧档缺席 -> 空，垃圾丢弃，重复去重。
func gpTestMarkIdsNormalization() -> void:
	var gpC: Dictionary = GPReviewComment.gpNormalize(
		{"id": "c1", "text": "ok", "mark_ids": ["mk-a", "", 42, "mk-a", "mk-b"]})
	gpEq((gpC.get("mark_ids", []) as Array).size(), 2,
		"only the distinct non-empty string ids must survive")
	gpEq(str((gpC.get("mark_ids", []) as Array)[0]), "mk-a",
		"the first id must keep its position")
	var gpOld: Dictionary = GPReviewComment.gpNormalize({"id": "c2", "text": "old"})
	gpEq((gpOld.get("mark_ids", []) as Array).size(), 0,
		"a legacy comment must normalize to an empty binding list")


# The per-sheet balloon numbering: backfill in order, existing kept, max+1 per sheet.
# 图内气泡编号：按表序回填，已有保留，各图 max+1。
func gpTestBalloonNumbers() -> void:
	var gpList: Array = GPReviewComment.gpEnsureNumbers([
		GPReviewComment.gpNormalize({"id": "c1", "sheet_id": "s1", "text": "a"}),
		GPReviewComment.gpNormalize({"id": "c2", "sheet_id": "s2", "text": "b", "no": 3}),
		GPReviewComment.gpNormalize({"id": "c3", "sheet_id": "s1", "text": "c"}),
	])
	gpEq(int((gpList[0] as Dictionary).get("no", 0)), 1,
		"the first s1 comment must take number 1")
	gpEq(int((gpList[1] as Dictionary).get("no", 0)), 3,
		"an existing number must survive untouched")
	gpEq(int((gpList[2] as Dictionary).get("no", 0)), 2,
		"the second s1 comment must take max+1 (per sheet)")
	# Idempotent re-pass. / 幂等重跑。
	var gpAgain: Array = GPReviewComment.gpEnsureNumbers(gpList)
	gpEq(int((gpAgain[0] as Dictionary).get("no", 0)), 1,
		"a re-pass must keep the assigned numbers (never recycled)")
	gpEq(GPReviewComment.gpNoLabel(1), "R-01", "the label must be the R-NN form")
	gpEq(GPReviewComment.gpNoLabel(0), "", "an unassigned number must render empty")


# The BINDING law at the coordinator: capability-gated, 1 comment : N marks, a mark
# already bound elsewhere never re-binds, dangling ids harmless.
# 协调器处的**挂靠法则**：能力闸、1 意见 : N 标注、已挂靠到他处的标注不再改挂、悬空 id
# 无害。
func gpTestMarkBinding() -> void:
	GPReviewCoordinator.gpReset()
	GPReviewCoordinator.gpSyncFromPayload({}, [])
	GPPermissions.gpSetProjectMatrix({})
	# The mark itself must land first (reviewer session — the add gate), THEN the bind
	# gate is probed under a designer / reviewer session.
	# 标注必须先落库（校审者会话 —— 追加闸），**随后**再在设计者 / 校审者会话下探挂靠闸。
	GPPermissions.gpSetSession("reviewer-a", ["reviewer"] as Array[String])
	var gpM: Dictionary = GPReviewCoordinator.gpAddMarkup(
		GPReviewMark.gpNormalize({"sheet_id": "s1", "pts": [[0.0, 0.0], [10.0, 0.0]]}))
	var gpMid: String = str(gpM.get("id", ""))
	GPReviewCoordinator.gpSetComments(GPReviewComment.gpEnsureNumbers(
		[GPReviewComment.gpNew("c1", "s1", "li", "fix", "t0")]))
	GPPermissions.gpSetSession("designer-a", ["designer"] as Array[String])
	gpCheck(not GPReviewCoordinator.gpBindMarksToComment("c1", [gpMid]),
		"a designer must NOT bind marks (the mutation gate)")
	GPPermissions.gpSetSession("reviewer-a", ["reviewer"] as Array[String])
	gpCheck(GPReviewCoordinator.gpBindMarksToComment("c1", [gpMid]),
		"the reviewer binds the mark")
	gpCheck(not GPReviewCoordinator.gpBindMarksToComment("c1", [gpMid]),
		"an already-bound id must NOT re-bind (binding twice would double the balloon)")
	gpCheck(not GPReviewCoordinator.gpBindMarksToComment("ghost", [gpMid]),
		"a missing comment must refuse")
	gpCheck(not GPReviewCoordinator.gpBindMarksToComment("c1", []),
		"an empty id list must refuse")
	# The binding map: state + number ride together. / 挂靠映射：状态与编号同行。
	var gpBind: Dictionary = GPReviewCoordinator.gpBindingMap()
	gpCheck(gpBind.has(gpMid), "the bound mark must appear in the binding map")
	gpEq(int((gpBind[gpMid] as Dictionary).get("no", 0)), 1,
		"the bound mark must carry its comment's balloon number")
	# closed hides, rejected reads back through the state lookup, unbound is "".
	# closed 隐藏、rejected 经状态查询读回、未挂靠为 ""。
	gpEq(GPReviewCoordinator.gpCommentStateForMark(gpMid), GPReviewComment.GP_STATE_OPEN,
		"a fresh bound mark must report its comment's open state")
	gpEq(GPReviewCoordinator.gpCommentStateForMark("no-such"), "",
		"an unbound mark must report an empty state")
	var gpClosedC: Dictionary = GPReviewComment.gpNormalize(
		{"id": "c2", "sheet_id": "s1", "author": "li", "text": "x", "state": "closed"})
	GPReviewCoordinator.gpSetComments([gpClosedC])
	gpEq(GPReviewCoordinator.gpCommentStateForMark(gpMid), "",
		"after the comment list is replaced the old binding must be gone (no ghost)")
	GPPermissions.gpClearSession()
	GPReviewCoordinator.gpReset()


# The batch delete by ids: one op, undo restores, foreign ids untouched.
# 按 id 的**批量**删除：一个 op，撤销恢复，外部 id 不动。
func gpTestBatchDelete() -> void:
	GPReviewCoordinator.gpReset()
	GPReviewCoordinator.gpSyncFromPayload({}, [])
	GPPermissions.gpSetProjectMatrix({})
	GPPermissions.gpSetSession("reviewer-a", ["reviewer"] as Array[String])
	var gpA: Dictionary = GPReviewCoordinator.gpAddMarkup(
		GPReviewMark.gpNormalize({"sheet_id": "s1", "pts": [[0.0, 0.0], [1.0, 1.0]]}))
	var gpB: Dictionary = GPReviewCoordinator.gpAddMarkup(
		GPReviewMark.gpNormalize({"sheet_id": "s1", "pts": [[2.0, 0.0], [3.0, 1.0]]}))
	var gpC: Dictionary = GPReviewCoordinator.gpAddMarkup(
		GPReviewMark.gpNormalize({"sheet_id": "s2", "pts": [[4.0, 0.0], [5.0, 1.0]]}))
	gpEq(GPReviewCoordinator.gpDeleteMarksByIds(
		[str(gpA.get("id", "")), str(gpB.get("id", "")), "ghost"]), 2,
		"the batch must delete exactly its two real victims (the ghost is ignored)")
	gpEq(GPReviewCoordinator.gpCommentsMarkups().size(), 1,
		"only the foreign sheet's mark must survive")
	gpCheck(GPReviewCoordinator.gpUndo(), "the batch delete must be undoable")
	gpEq(GPReviewCoordinator.gpCommentsMarkups().size(), 3,
		"the undo must restore BOTH victims")
	GPPermissions.gpClearSession()
	GPReviewCoordinator.gpReset()


# The export enrichment: a bound mark rides with its "_balloon" R-label; unbound marks
# ride bare. / 导出富化：已挂靠标注随 "_balloon" R 号牌；未挂靠标注裸行。
func gpTestExportBalloon() -> void:
	GPReviewCoordinator.gpReset()
	GPReviewCoordinator.gpSyncFromPayload({}, [])
	GPPermissions.gpSetProjectMatrix({})
	GPPermissions.gpSetSession("reviewer-a", ["reviewer"] as Array[String])
	var gpM: Dictionary = GPReviewCoordinator.gpAddMarkup(
		GPReviewMark.gpNormalize({"sheet_id": "s1", "pts": [[0.0, 0.0], [1.0, 1.0]]}))
	var gpM2: Dictionary = GPReviewCoordinator.gpAddMarkup(
		GPReviewMark.gpNormalize({"sheet_id": "s1", "pts": [[2.0, 0.0], [3.0, 1.0]]}))
	GPReviewCoordinator.gpSetComments(GPReviewComment.gpEnsureNumbers([
		GPReviewComment.gpNew("c1", "s1", "li", "fix", "t0", "", [], [str(gpM.get("id", ""))]),
	]))
	GPReviewCoordinator.gpToggleExportMarks()
	var gpOut: Array = GPReviewCoordinator.gpExportMarks()
	gpEq(gpOut.size(), 2, "both marks must ride the export")
	gpEq(str((gpOut[0] as Dictionary).get("_balloon", "")), "R-01",
		"the bound mark must carry its balloon label")
	gpEq(str((gpOut[1] as Dictionary).get("_balloon", "")), "",
		"the unbound mark must ride bare")
	# The stored marks must NOT be mutated by the enrichment. / 富化**不得**改动存量标注。
	gpCheck(not (GPReviewCoordinator.gpCommentsMarkups()[0] as Dictionary).has("_balloon"),
		"the enrichment must be a copy (the archive never sees _balloon)")
	GPPermissions.gpClearSession()
	GPReviewCoordinator.gpReset()


# Re-editing a CONVERTED text mark while its comment is still open (2026-11-29 user
# ruling): the comment text follows the ink, the id / number never change; past open the
# comment is frozen. / 已转意见的文字标注在意见仍处 open 时被再编辑（2026-11-29 用户拍板）：
# 意见文字跟随墨水，id / 编号永不变化；open 之后意见冻结。
func gpTestCommentTextSync() -> void:
	GPReviewCoordinator.gpReset()
	GPReviewCoordinator.gpSyncFromPayload({}, [])
	GPPermissions.gpSetProjectMatrix({})
	GPPermissions.gpSetSession("reviewer-a", ["reviewer"] as Array[String])
	var gpM: Dictionary = GPReviewCoordinator.gpAddMarkup(
		GPReviewMark.gpNormalize({"sheet_id": "s1", "kind": "text",
			"pts": [[1.0, 1.0]], "text": "泵选型不对"}))
	var gpMid: String = str(gpM.get("id", ""))
	GPReviewCoordinator.gpSetComments(GPReviewComment.gpEnsureNumbers([
		GPReviewComment.gpNew("c1", "s1", "li", "泵选型不对", "t0", "", [], [gpMid]),
	]))
	var gpCmts: Array = GPReviewCoordinator.gpCommentsAll()
	gpEq(GPReviewComment.gpCommentIdForMark(gpCmts, gpMid), "c1",
		"the bound mark must resolve back to its comment")
	gpEq(GPReviewComment.gpCommentIdForMark(gpCmts, "ghost"), "",
		"an unbound mark must resolve to no comment")
	var gpSynced: Array = GPReviewComment.gpSyncText(gpCmts, "c1", "泵选型不对，应该选齿轮泵")
	gpCheck(gpSynced != gpCmts, "an open comment must follow the ink")
	GPReviewCoordinator.gpSetComments(gpSynced)
	var gpC: Dictionary = GPReviewCoordinator.gpCommentById("c1")
	gpEq(str(gpC.get("text", "")), "泵选型不对，应该选齿轮泵",
		"the comment text must sync from the mark")
	gpEq(int(gpC.get("no", 0)), 1, "the balloon number must NEVER change on a text sync")
	gpEq(str(gpC.get("id", "")), "c1", "the comment id must survive the sync")
	gpEq(GPReviewComment.gpSyncText(gpSynced, "c1", ""), gpSynced,
		"an empty text must be refused")
	gpEq(GPReviewComment.gpSyncText(gpSynced, "ghost", "x"), gpSynced,
		"an unknown comment must be refused")
	# Past open the ledger freezes. / open 之后台账冻结。
	var gpFrozen: Dictionary = GPReviewComment.gpNormalize({
		"id": "c2", "sheet_id": "s1", "author": "li", "text": "旧文字", "at": "t0",
		"state": GPReviewComment.GP_STATE_ACCEPTED, "mark_ids": [gpMid],
	})
	GPReviewCoordinator.gpSetComments([gpFrozen])
	var gpCmts2: Array = GPReviewCoordinator.gpCommentsAll()
	gpEq(GPReviewComment.gpSyncText(gpCmts2, "c2", "再改"), gpCmts2,
		"an accepted comment must be FROZEN against the pen")
	gpEq(str(GPReviewCoordinator.gpCommentById("c2").get("text", "")), "旧文字",
		"the frozen comment's text must not move")
	GPPermissions.gpClearSession()
	GPReviewCoordinator.gpReset()


# The DELETE gates (2026-11-29 user ruling, AMENDED same day): comment-bound ink never
# leaves via the canvas delete (0 deleted, ink intact); the inbox's own-comment withdrawal
# removes the comment AND its marks — open / replied ONLY, FROZEN once accepted.
# **删除闸**（2026-11-29 用户拍板，同日修订）：属于意见的墨水绝不从画布删除（删 0 条、墨水
# 无损）；收件箱撤回本人意见移除意见**连同**标注 —— 仅 open / replied，accepted 即**冻结**。
func gpTestDeleteGates() -> void:
	GPReviewCoordinator.gpReset()
	GPReviewCoordinator.gpSyncFromPayload({}, [])
	GPPermissions.gpSetProjectMatrix({})
	GPPermissions.gpSetSession("reviewer-a", ["reviewer"] as Array[String])
	var gpBound: Dictionary = GPReviewCoordinator.gpAddMarkup(
		GPReviewMark.gpNormalize({"sheet_id": "s1", "pts": [[0.0, 0.0], [1.0, 1.0]]}))
	var gpFree: Dictionary = GPReviewCoordinator.gpAddMarkup(
		GPReviewMark.gpNormalize({"sheet_id": "s1", "pts": [[2.0, 0.0], [3.0, 1.0]]}))
	GPReviewCoordinator.gpSetComments(GPReviewComment.gpEnsureNumbers([
		GPReviewComment.gpNew("c1", "s1", "reviewer-a", "fix", "t0", "", [],
			[str(gpBound.get("id", ""))]),
	]))
	# The canvas delete gate: a bound mark refuses, an unbound one goes through.
	# 画布删除闸：已挂靠拒绝，未挂靠放行。
	gpEq(GPReviewCoordinator.gpDeleteMarksByIds([str(gpBound.get("id", ""))]), 0,
		"a bound mark must NOT be deletable from the canvas")
	gpCheck(not GPReviewCoordinator.gpCommentsMarkups().is_empty(),
		"the refused deletion must leave every mark intact")
	gpEq(GPReviewCoordinator.gpDeleteMarksByIds([str(gpFree.get("id", ""))]), 1,
		"an unbound mark must delete normally")
	# The inbox withdrawal: wrong author refuses; the owner takes the comment AND the ink
	# (the force path — the ONLY lawful way to delete bound ink).
	# 收件箱撤回：非本人拒绝；本人移除意见**连同**墨水（force 旁路 —— 删已挂靠墨水的唯一
	# 合法路径）。
	var gpOut: Dictionary = GPReviewComment.gpWithdraw(
		GPReviewCoordinator.gpCommentsAll(), "c1", "someone-else")
	gpCheck(gpOut.is_empty(), "another user's comment must not be withdrawable")
	gpOut = GPReviewComment.gpWithdraw(
		GPReviewCoordinator.gpCommentsAll(), "c1", "reviewer-a")
	gpCheck(not gpOut.is_empty(), "the author must withdraw their own comment")
	GPReviewCoordinator.gpSetComments(gpOut.get("comments", []) as Array)
	gpEq(GPReviewCoordinator.gpDeleteMarksByIds(gpOut.get("mark_ids", []) as Array, true), 1,
		"the bound marks must go WITH the comment (the force path)")
	gpEq(GPReviewCoordinator.gpCommentById("c1"), {},
		"the withdrawn comment must leave the ledger")
	gpEq(GPReviewCoordinator.gpCommentsMarkups().size(), 0,
		"the sheet must end with no ink")
	GPPermissions.gpClearSession()
	GPReviewCoordinator.gpReset()


# The 2026-11-29 AMENDED freeze + the panel's LIVE refresh subscription.
# 2026-11-29 **修订**冻结 + 面板的**实时**刷新订阅。
func gpTestFreezeAndListen() -> void:
	GPReviewCoordinator.gpReset()
	GPReviewCoordinator.gpSyncFromPayload({}, [])
	GPPermissions.gpSetProjectMatrix({})
	GPPermissions.gpSetSession("reviewer-a", ["reviewer"] as Array[String])
	GPReviewCoordinator.gpSetComments([GPReviewComment.gpNew("c1", "s1", "reviewer-a",
		"fix", "t0")])
	# open withdraws fine. / open 可撤回。
	gpCheck(not GPReviewComment.gpWithdraw(
		GPReviewCoordinator.gpCommentsAll(), "c1", "reviewer-a").is_empty(),
		"an open comment must stay withdrawable")
	# accepted FREEZES the withdrawal — a designer's decision may not be erased.
	# accepted **冻结**撤回 —— 设计者已做的决定不得被抹掉。
	var gpAcc: Dictionary = GPReviewComment.gpAccept(
		GPReviewCoordinator.gpCommentById("c1"), "designer-a", "t1")
	GPReviewCoordinator.gpSetComments([gpAcc])
	gpCheck(GPReviewComment.gpWithdraw(
		GPReviewCoordinator.gpCommentsAll(), "c1", "reviewer-a").is_empty(),
		"an ACCEPTED comment must be FROZEN against withdrawal")
	# The LIVE subscription: a set fires the listener; unlisten silences it. A member
	# method Callable — R7 (no lambda into a foreign static).
	# **实时**订阅：设置即触发监听；退订即静默。成员方法 Callable —— R7（禁 lambda 存外来静态）。
	_gpFireCount = 0
	GPReviewCoordinator.gpListen(_gpFire)
	GPReviewCoordinator.gpSetComments([gpAcc])
	gpEq(_gpFireCount, 1, "a comment set must fire the live listener")
	GPReviewCoordinator.gpUnlisten(_gpFire)
	GPReviewCoordinator.gpSetComments([gpAcc])
	gpEq(_gpFireCount, 1, "an unsubscribed listener must stay silent")
	GPPermissions.gpClearSession()
	GPReviewCoordinator.gpReset()
