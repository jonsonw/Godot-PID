class_name GPReviewMark
extends RefCounted
# Copyright © 2026 Jonson Wang
#
# The review RED-PEN MARK model (W15 patch / ADR-49 D3): vector annotations drawn on the
# canvas overlay. Like the comment model, pure core: dict in, dict out, zero references to
# app / io / ui / autoload. Marks NEVER enter the closed loop (D3: a red circle is a circle,
# not an opinion) — no states, no transitions, no editing rules; the permission side (who may
# draw / clear) is enforced by callers via GP_CAP_REVIEW_ANNOTATE.
# 校审**红笔标注**模型（W15 补丁 / ADR-49 D3）：画布 overlay 上的矢量标注。与意见模型同理，
# 纯 core：字典进出，零引用 app / io / ui / autoload。标注**永不进闭环**（D3：红笔是「圈」
# 不是「意见」）—— 无状态、无转移、无编辑规则；权限一侧（谁可画 / 清除）由调用方经
# GP_CAP_REVIEW_ANNOTATE 执法。
#
# Kinds / 四种笔型:
#   freehand = a polyline stroke (the pre-patch legacy shape; archives without a "kind"
#              field normalize to this)
#   line     = exactly 2 points
#   arrow    = exactly 2 points, head drawn at pts[1]
#   text     = 1 point + a non-empty "text" payload
# 外观（颜色 / 线宽）由 UI 统一决定，**不存档** —— 存档只携带几何与作者。
#
# Geometry is stored in WORLD coordinates so marks survive zoom / pan; the UI layer converts
# per frame. 坐标一律存 **世界系**，缩放平移不脱靶；换算由 UI 层逐帧完成。
#
# Coding rule: every variable declares its type explicitly; every function is static.
# 编码规范：所有变量显式声明类型；函数全部静态。

# The four kinds. / 四种笔型。
const GP_KIND_FREEHAND: String = "freehand"
const GP_KIND_LINE: String = "line"
const GP_KIND_ARROW: String = "arrow"
const GP_KIND_TEXT: String = "text"


# Serialize UI draft points into the archive shape: Vector2 -> [x, y]; points already in
# the [x, y] form pass through; anything else is dropped. The UI layer (mark_layer) drafts
# in Vector2; the archive law stays [x, y] — this is the ONE bridge, testable in core.
# 把 UI 草稿点序列化为存档形态：Vector2 → [x, y]；已是 [x, y] 形态的点原样透传；其余丢弃。
# UI 层（mark_layer）草稿用 Vector2；存档执法保持 [x, y] —— 这是**唯一桥梁**，可在 core 测。
static func gpSerializePts(gpPts: Array) -> Array:
	var gpOut: Array = []
	for gpRawP in gpPts:
		if gpRawP is Vector2:
			var gpV: Vector2 = gpRawP as Vector2
			gpOut.append([gpV.x, gpV.y] as Array)
		elif gpRawP is Array:
			var gpP: Array = gpRawP as Array
			if gpP.size() >= 2:
				gpOut.append(gpP)
	return gpOut


# Normalize one raw mark from an archive. Rules per kind; malformed entries return {}.
# 归一化来自存档的一条原始标注。按笔型执法；残缺条目返回 {}。
static func gpNormalize(gpRaw: Variant) -> Dictionary:
	if not (gpRaw is Dictionary):
		return {}
	var gpD: Dictionary = gpRaw as Dictionary
	var gpPts: Array = []
	for gpRawP in gpD.get("pts", []) as Array:
		var gpP: Array = gpRawP as Array
		if gpP == null or gpP.size() < 2:
			continue
		gpPts.append([float(gpP[0]), float(gpP[1])] as Array)
	var gpKind: String = str(gpD.get("kind", GP_KIND_FREEHAND))
	if gpKind != GP_KIND_FREEHAND and gpKind != GP_KIND_LINE \
			and gpKind != GP_KIND_ARROW and gpKind != GP_KIND_TEXT:
		gpKind = GP_KIND_FREEHAND
	# Per-kind geometry law / 按笔型的几何执法:
	var gpOk: bool = false
	match gpKind:
		GP_KIND_FREEHAND:
			gpOk = gpPts.size() >= 2
		GP_KIND_LINE, GP_KIND_ARROW:
			gpOk = gpPts.size() == 2
		GP_KIND_TEXT:
			gpOk = gpPts.size() == 1 and str(gpD.get("text", "")).strip_edges() != ""
	if not gpOk:
		return {}
	return {
		# Identity for selection / undo (empty on legacy archives until gpEnsureIds
		# backfills). / 选中与撤销的身份键（旧档为空，由 gpEnsureIds 回填）。
		"id": str(gpD.get("id", "")),
		"sheet_id": str(gpD.get("sheet_id", "")),
		"author": str(gpD.get("author", "")),
		"at": str(gpD.get("at", "")),
		"kind": gpKind,
		"pts": gpPts,
		"text": str(gpD.get("text", "")).strip_edges(),
	}


# Backfill stable ids over a mark list: keeps existing ids, fills the blanks and resolves
# collisions with deterministic "mk-N" names. Pure; called on load (legacy archives) and
# after every append. / 为标注表回填稳定 id：保留已有 id，空缺与撞号用确定的 "mk-N" 补齐。
# 纯函数；载入（旧档）与每次追加后调用。
static func gpEnsureIds(gpMarks: Array) -> Array:
	var gpOut: Array = []
	var gpUsed: Dictionary = {}
	var gpNext: int = 0
	for gpRaw in gpMarks:
		var gpM: Dictionary = (gpRaw as Dictionary).duplicate(true)
		var gpId: String = str(gpM.get("id", ""))
		if gpId == "" or gpUsed.has(gpId):
			gpId = ""
			while gpId == "":
				var gpCand: String = "mk-%d" % gpNext
				gpNext += 1
				if not gpUsed.has(gpCand):
					gpId = gpCand
			gpM["id"] = gpId
		gpUsed[gpId] = true
		gpOut.append(gpM)
	return gpOut


# Normalize a whole mark list, preserving order. / 归一化整张标注表，保持顺序。
static func gpNormalizeList(gpRawList: Array) -> Array:
	var gpOut: Array = []
	for gpRaw in gpRawList:
		var gpM: Dictionary = gpNormalize(gpRaw)
		if not gpM.is_empty():
			gpOut.append(gpM)
	return gpOut


# Marks belonging to one sheet, order preserved. / 属于某张图纸的标注，保持顺序。
static func gpForSheet(gpMarks: Array, gpSheetId: String) -> Array:
	var gpOut: Array = []
	for gpRaw in gpMarks:
		var gpM: Dictionary = gpRaw as Dictionary
		if gpM.is_empty():
			continue
		if str(gpM.get("sheet_id", "")) == gpSheetId:
			gpOut.append(gpM)
	return gpOut


# Remove every mark of one sheet; returns the surviving list. / 删除某张图纸的全部标注，
# 返回幸存列表。
static func gpDropSheet(gpMarks: Array, gpSheetId: String) -> Array:
	var gpOut: Array = []
	for gpRaw in gpMarks:
		var gpM: Dictionary = gpRaw as Dictionary
		if gpM.is_empty() or str(gpM.get("sheet_id", "")) != gpSheetId:
			gpOut.append(gpM)
	return gpOut


# The bounding-box CENTER of one mark's points — the comment-anchor source (a comment
# raised after circling something points AT the circle). Returns [] for invalid marks.
# 一条标注各点的**包围盒中心** —— 意见锚点的来源（圈画后提出的意见指向那个圈）。非法标注
# 返回 []。
static func gpStrokeCenter(gpMark: Dictionary) -> Array:
	var gpNorm: Dictionary = gpNormalize(gpMark)
	if gpNorm.is_empty():
		return []
	var gpMinX: float = INF
	var gpMinY: float = INF
	var gpMaxX: float = -INF
	var gpMaxY: float = -INF
	for gpRawP in gpNorm.get("pts", []) as Array:
		var gpP: Array = gpRawP as Array
		var gpX: float = float(gpP[0])
		var gpY: float = float(gpP[1])
		gpMinX = minf(gpMinX, gpX)
		gpMinY = minf(gpMinY, gpY)
		gpMaxX = maxf(gpMaxX, gpX)
		gpMaxY = maxf(gpMaxY, gpY)
	return [[(gpMinX + gpMaxX) * 0.5, (gpMinY + gpMaxY) * 0.5]] as Array


# The anchor (stroke center) of the LAST mark on a sheet — the raise-time capture input.
# 某图纸**最后一笔**标注的中点 —— 提出意见时的锚点捕获输入。
static func gpLastStrokeCenter(gpMarks: Array, gpSheetId: String) -> Array:
	var gpSheet: Array = gpForSheet(gpMarks, gpSheetId)
	if gpSheet.is_empty():
		return []
	return gpStrokeCenter(gpSheet[gpSheet.size() - 1] as Dictionary)
