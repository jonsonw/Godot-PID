class_name GPSymbolView
extends Node2D

# Visual representation of one P&ID symbol instance.
# 单个 P&ID 图元实例的可视化表示。
# A thin view node: it only projects the underlying GPPIDGraph node onto the screen.
# 薄视图节点：仅把底层 GPPIDGraph 节点投影到屏幕上。
# It does not own authoritative state; the graph is the single source of truth.
# 它不持有权威状态；图数据是唯一真相来源。
#
# Two layers on purpose / 刻意分两层：
# this node : world position + the label (upright, never mirrored, so text stays readable)
# _gpBody : flip + rotation + the glyph + the port dots
# 本节点 ：世界坐标 + 标签（始终正立、绝不镜像，故文字可读）
# _gpBody ：翻转 + 旋转 + 字形 + 端口圆点
# See GPSymbolBody for why the split is necessary.
# 拆分的原因见 GPSymbolBody。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# Vertical distance from the envelope bottom to the label baseline.
# 包络底边到标签基线的垂直距离。
const GP_LABEL_GAP: float = 7.0

# Port dot radius: a FRACTION of the symbol's shorter side, clamped, instead of a fixed value.
# WHY NOT A CONSTANT ANY MORE: the constant was 4.0 and was written in the pixel era — since the
# world unit became 1 mm (plan Phase 0) it meant a 4 mm radius, i.e. an 8 mm dot on a 4x2 mm ball
# valve. That is the reported "endpoint size does not match the symbol at all". A ratio with a
# clamp keeps a nozzle dot readable on a column and proportionate on a valve; a screen-space floor
# stops it from vanishing when the whole sheet is fitted into the viewport.
# 端口圆点半径：取图元**较短边**的某个比例并夹取，而不再是一个定值。
# 为何不再用常量：该常量为 4.0 且写于像素时代 —— 自世界单位改为 1mm（计划 Phase 0）起，它意味着
# 4mm 半径，即在 4×2mm 的球阀上画一个 8mm 的圆点。这正是用户报告的「端点大小跟图元完全不匹配」。
# 用「比例 + 夹取」可让管口点在塔器上可读、在阀门上成比例；屏幕空间下限则避免整图适配视口时它
# 彻底消失。
const GP_PORT_R_RATIO: float = 0.06
const GP_PORT_R_MIN: float = 0.4
const GP_PORT_R_MAX: float = 1.6

# Bound graph node id.
# 绑定的图节点 id。
var gpNodeId: String = ""

# Bound graph node object (strongly typed; the single source of truth).
# 绑定的图节点对象（强类型；唯一真相来源）。
var gpNode: GPPIDNode = null

# Bound symbol definition (may be null for unknown types).
# 绑定的图元定义（未知类型时可能为 null）。
var gpDef: GPSymbolDef = null

# Host graph + definition lookup, injected by the binder. Required so a MOUNTED child can derive
# its world transform: the parent chain lives in the graph, not in this view.
# 宿主图与定义查找器，由绑定器注入。挂载子件推导其世界变换所必需：父链在图里，而不在本视图内。
var gpGraph: GPPIDGraph = null
var gpDefLookupCb: Callable = Callable()

# Whether this symbol is currently selected.
# 当前是否被选中。
var gpSelected: bool = false

# Whether this symbol is the source of an in-progress connection.
# 当前是否为正在进行的连线的起点。
var gpConnectSource: bool = false

# Child layer that carries flip + rotation.
# 承载翻转与旋转的子层。
var _gpBody: GPSymbolBody = null

# Injected render-style snapshot. Replaces direct autoload reads.
# 注入的渲染样式快照。取代直接读 autoload。
var gpStyle: GPRenderStyle = null


# Bind this view to a graph node and its definition.
# 将本视图绑定到一个图节点及其定义。
# [param gpGraphIn] / [param gpLookupIn] are optional so existing two-argument callers (smoke
# harnesses, the symbol editor) keep working; without them a MOUNTED child simply falls back to
# its own frame, which is exactly the pre-mount behaviour.
# [param gpGraphIn] / [param gpLookupIn] 为可选，使既有两参数调用方（冒烟夹具、图元编辑器）
# 继续可用；不传时挂载子件回落为自身坐标系，即挂载功能之前的行为。
func gpInit(gpN: GPPIDNode, gpD: GPSymbolDef, gpGraphIn: GPPIDGraph = null,
		gpLookupIn: Callable = Callable()) -> void:
	gpNode = gpN
	gpNodeId = gpN.gpInstanceId
	gpDef = gpD
	if gpGraphIn != null:
		gpGraph = gpGraphIn
	if gpLookupIn.is_valid():
		gpDefLookupCb = gpLookupIn
	name = "Symbol_" + gpNodeId
	if _gpBody == null:
		_gpBody = GPSymbolBody.new()
		_gpBody.gpView = self
		_gpBody.name = "Body"
		add_child(_gpBody)
	_gpUpdateTransform()
	gpRepaint()


# Update selection highlight state and redraw — ONLY when it actually changed. The binder's sync
# runs on EVERY canvas repaint (GPCanvas2D._draw calls gpSyncViews first), so an unguarded
# assignment here made every mouse motion repaint every symbol: the hover-flicker root cause.
# 更新选中高亮状态并重绘 —— **仅在真正变化时**。绑定器的 sync 在画布**每一次**重绘时都会跑
#（GPCanvas2D._draw 先调 gpSyncViews），此处无守卫的赋值使每次鼠标移动都重绘全部图元：
# 即悬停闪烁的根源。
func gpSetSelected(gpSel: bool) -> void:
	if gpSelected == gpSel:
		return
	gpSelected = gpSel
	gpRepaint()


# Update "connection source" highlight state and redraw — same guard as gpSetSelected, for the
# same reason: the sync runs on every canvas repaint.
# 更新「连接源」高亮状态并重绘 —— 与 gpSetSelected 同一守卫、同一理由：sync 在每次画布重绘时都会跑。
func gpSetConnectSource(gpSrc: bool) -> void:
	if gpConnectSource == gpSrc:
		return
	gpConnectSource = gpSrc
	gpRepaint()


# Public wrapper to sync the world position from the graph node. Returns TRUE when the transform
# actually changed, so the binder can skip the repaint when nothing moved (flicker fix).
# 公开包装：从图节点同步世界坐标。变换**真正变化**时返回 true，使绑定器能在无位移时跳过重绘
#（闪烁修复）。
func gpUpdateTransform() -> bool:
	return _gpUpdateTransform()


# Repaint BOTH layers: this node paints the label, the body child paints glyph + ports — without
# it, "overwrite a definition" refreshes the label but leaves stale geometry. NOT an override of
# queue_redraw: Godot rejects native-class overrides and the engine would still repaint only this
# node, so the explicit second entry is honest. / 重绘两层：本节点画标签，body 画字形与端口——否则
# 覆盖定义只刷新标签而留旧几何。不覆写 queue_redraw：引擎拒绝且仍只重绘本节点，显式第二入口才诚实。
func gpRepaint() -> void:
	queue_redraw()
	if _gpBody != null:
		_gpBody.queue_redraw()


# Sync position, flip and rotation from the underlying graph node. Returns TRUE when anything
# actually changed — the caller decides whether that is worth a repaint. The comparison is EXACT
# (not is_equal_approx) on purpose: the mount derivation is deterministic, so the same graph data
# must produce the very same frame; an approximation here would keep reporting "changed" on
# floating noise and defeat the guard.
# 从底层图节点同步位置、翻转与旋转。任何东西**真正变化**时返回 true —— 是否值得重绘由调用方决定。
# 比较刻意用**精确**相等（不用 is_equal_approx）：挂载推导是确定性的，同一份图数据必须产出同一个
# 坐标系；若用近似比较，浮点噪声会一直报「变了」、守卫形同虚设。
func _gpUpdateTransform() -> bool:
	if gpNode == null:
		return false
	# The world frame comes from GPMountResolver, NOT from the node's own fields. For a MOUNTED
	# child the node stores no world coordinate (it is derived from the host), so reading
	# gpPosition here would leave the glyph behind while its pipes followed the host.
	# 世界坐标系取自 GPMountResolver，而非节点自身字段。挂载子件不存世界坐标（由宿主推导），
	# 故此处读 gpPosition 会让字形落在原处、而它的管线跟着宿主跑。
	var gpFrame: Dictionary = GPMountResolver.gpWorldTransform(gpGraph, gpDefLookupCb, gpNode)
	var gpOrigin: Vector2 = gpFrame["origin"]
	var gpFlip: bool = bool(gpFrame["flipped"])
	var gpRot: float = deg_to_rad(float(gpFrame["rot_deg"]))
	var gpFlipScale: Vector2 = Vector2(-1.0, 1.0) if gpFlip else Vector2.ONE
	var gpChanged: bool = position != gpOrigin
	if _gpBody != null:
		gpChanged = gpChanged or _gpBody.scale != gpFlipScale \
			or not is_equal_approx(_gpBody.rotation, gpRot)
	position = gpOrigin
	if _gpBody == null:
		return gpChanged
	# Mirror first (in the symbol's own frame), then rotate — the SAME order GPPortResolver
	# uses, otherwise a flipped-and-rotated valve's ports land on the wrong side of the glyph.
	# 先镜像（在图元自身坐标系内），再旋转 —— 与 GPPortResolver 所用顺序一致，
	# 否则「先翻转再旋转」的阀门端口会落在字形的错误一侧。
	_gpBody.scale = gpFlipScale
	_gpBody.rotation = gpRot
	return gpChanged


# Draw the label(s). The glyph and the ports are painted by the body child.
# 绘制标签。字形与端口由 body 子节点绘制。
#
# TWO PATHS, ONE OF WHICH IS FROZEN / 两条路径，其中一条被封冻：
#   * gpLabelSlots non-empty -> N independent texts (new);
#   * gpLabelSlots empty     -> the original single-label path, byte-for-byte (backward compat).
#   * gpLabelSlots 非空 -> N 段独立文字（新）；
#   * gpLabelSlots 为空 -> 原单标签路径，逐字节不变（向后兼容）。
func _draw() -> void:
	if gpNode == null:
		return
	# Spawn ripple (inc 4 B): drawn BEFORE every early return below, so generators and no-label
	# symbols celebrate too. Local origin = symbol centre. / 落位涟漪：画在下方一切早退之前，
	# 生成器与无标签图元同样庆祝。局部原点即图元中心。
	if _gpRippleT > 0.001:
		GPEdgePainter.gpDrawBurst(self, Vector2.ZERO, _gpRippleT, gpZoom)
	var gpLocale: String = gpStyle.gpLocale if gpStyle != null else "zh_CN"

	# Stage 2 (D3): a GENERATOR:* definition's rendering is owned ENTIRELY by its generator
	# (the body paints the spec + text lines). The label paths below would only add noise —
	# an untagged block resolves its label to the localized type name and paint it AGAIN
	# under the block.
	# 阶段 2（D3）：GENERATOR:* 定义的渲染**完全**归其生成器所有（body 负责规格 + 文字行）。
	# 下方标签路径只会添乱 —— 未编号块的标签会解析为本地化类型名，又一次画在块下方。
	if gpDef != null and GPSymbolGeneratorRegistry.gpIsGenerator(gpDef.gpGeometrySource):
		return

	# ---- multi-slot path / 多槽路径 ----
	if gpDef != null and not gpDef.gpLabelSlots.is_empty():
		var gpDrewAny: bool = false
		for gpSlot in gpDef.gpLabelSlots:
			if not GPLabelPlacement.gpSlotVisible(gpNode, gpDef, gpSlot):
				continue
			var gpSlotText: String = GPLabelPlacement.gpSlotText(gpNode, gpDef, gpSlot, gpLocale)
			if gpSlotText == "":
				continue
			_gpDrawOneText(gpSlotText,
				GPLabelPlacement.gpSlotAnchor(gpNode, gpDef, gpSlot, gpGraph, gpDefLookupCb),
				GPLabelPlacement.gpSlotOffsetLocal(gpNode, gpDef, gpSlot, gpGraph, gpDefLookupCb),
				GPTextRole.gpSlotMM(gpSlot.gpTier, _gpBaseFontMM(), gpDef.gpDefaultSize))
			gpDrewAny = true
		# The grip rides the FIRST slot's anchor, so a drag still has one predictable home.
		# 抓取点跟随**首个**槽的锚点，使拖拽仍有一个可预期的落点。
		if gpSelected and gpDrewAny:
			_gpDrawGrip(GPLabelPlacement.gpSlotOffsetLocal(gpNode, gpDef, gpDef.gpLabelSlots[0],
				gpGraph, gpDefLookupCb))
		return

	# ---- original single-label path (unchanged) / 原单标签路径（未改动） ----
	# M10b: the label is the TAG, resolved through the shared geometry module so the canvas,
	# the grip and the headless tests all agree on where it goes.
	# M10b：标签即**位号**，经共用的几何模块解析，使画布、抓取点与 headless 测试
	# 对「它画在哪」完全一致。
	var gpLabel: String = GPLabelPlacement.gpLabelText(gpNode, gpDef, gpLocale)
	if gpLabel == "":
		return
	var gpAnchor: int = GPLabelPlacement.gpEffectiveAnchor(gpNode, gpDef)
	var gpOff: Vector2 = GPLabelPlacement.gpLocalOffset(gpNode, gpDef)
	# The height depends on WHAT the symbol is, not on a single global number: the reference drawing
	# annotates equipment at 4.5 mm and everything in-line at 3.0 mm. See GPTextRole for the
	# measurement. The setting supplies the in-line tier (and the fallback for an unknown category).
	# 字高取决于**图元是什么**，而非一个全局数字：参照图对设备标注 4.5mm、对在管标注 3.0mm。实测见
	# GPTextRole。设置项提供在管档（并作为未知类别的兜底）。
	_gpDrawOneText(gpLabel, gpAnchor, gpOff,
		GPTextRole.gpTagMM(gpDef.gpCategory if gpDef != null else "", _gpBaseFontMM()))
	# The drag handle, only while selected — same visual language as the edge grips.
	# 仅在选中时绘制拖拽手柄 —— 与边抓取点同一套视觉语言。
	if gpSelected:
		_gpDrawGrip(gpOff)


# The user's symbol font size — the IN-LINE tier, and the fallback for an unknown category.
# 用户设置的图元字号 —— 在管档，并作为未知类别的兜底。
func _gpBaseFontMM() -> float:
	if gpStyle != null:
		return gpStyle.gpSymbolFontSize
	return GPTextRole.GP_INLINE_TAG_MM


# Paint ONE piece of label text at a symbol-local offset. Shared by the single-label path and by
# every label slot, so a slot can never drift from the tag's placement rules.
# 在给定图元本地偏移处绘制**一段**标签文字。单标签路径与每个文本槽共用，
# 故槽位绝不会偏离位号的定位规则。
func _gpDrawOneText(gpText: String, gpAnchor: int, gpOffLocal: Vector2, gpFontMM: float) -> void:
	# The anchor rides in the symbol's own frame, so it is transformed by hand here: this node
	# carries no rotation, by design (see the header).
	# 锚点位于图元自身坐标系，故在此手工变换：本节点按设计不承载旋转（见文件头）。
	# NOTE: this uses the CHILD'S OWN flip/rotation, not its derived mount frame — deliberately.
	# A label is always drawn upright (never mirrored) and positioned relative to the symbol, and
	# the grip hit-test uses exactly the same math, so the two stay consistent.
	# 注意：此处用子件**自身**的翻转/旋转，而非其推导挂载坐标系 —— 这是刻意的。标签恒为正立
	# （绝不镜像）且相对图元定位，而抓取点命中测试用的是同一套数学，故两者保持一致。
	var gpOff: Vector2 = _gpOriented(gpOffLocal)

	var gpFont: Font = ThemeDB.fallback_font
	if gpStyle != null and gpStyle.gpSymbolFont != null:
		gpFont = gpStyle.gpSymbolFont
	# Text is drawn in DESIGN PIXELS, not millimetres: a bitmap produced at the sheet height (3 px
	# for a 3 mm tag) is magnified by world_root's scale and reads as a grey smudge. See GPCanvasText
	# for the rationale. The counter-scale makes one draw unit one design pixel, so every coordinate
	# below is a world coordinate multiplied by the accumulated scale.
	# 文字按**设计像素**绘制，而非毫米：以图面字高（3mm 位号即 3px）生成的字模会被 world_root 的
	# 缩放放大成一团灰糊（详见 GPCanvasText）。该反向缩放使 1 绘制单位 == 1 设计像素，故下方每个
	# 坐标都是「世界坐标 × 累积缩放」。
	var gpScale: float = GPCanvasText.gpScaleOf(self)
	var gpFit: Vector2 = GPCanvasText.gpLabelFontFit(gpFontMM, self)
	var gpFontSz: int = int(gpFit.x)
	# Measure first, then place the text relative to the anchor per its alignment.
	# 先测量，再按对齐方式把文字摆到锚点的相应位置。
	# The offset term is world mm and the measured size is design px — see gpDrawOrigin for why the
	# two must not be scaled together (that was the reported zoom drift).
	# 偏移项为世界 mm，实测尺寸为设计像素 —— 二者不可同乘缩放，原因见 gpDrawOrigin
	#（那正是用户报告的缩放漂移）。
	# The box is the ROUNDED size times the residual, i.e. the box that will actually be painted — the
	# placement must be computed from that, not from the un-compensated measurement.
	# 包围盒取「取整字号 × 残差」，即**真正会被画出来**的那个盒子；定位必须据它计算，而非未补偿的测量值。
	var gpSzText: Vector2 = gpFont.get_string_size(gpText, HORIZONTAL_ALIGNMENT_LEFT, -1.0,
		gpFontSz) * gpFit.y
	var gpOrigin: Vector2 = GPLabelPlacement.gpDrawOrigin(gpAnchor, gpOff, gpSzText, gpScale)
	# The residual rides in the DRAW SCALE, so the anchor must be pre-divided by it: the glyph then
	# scales ABOUT gpOrigin and lands on exactly the design pixel gpDrawOrigin chose. Putting gpOrigin
	# in the transform's position instead would multiply it by the parent scale a second time — the
	# very error gpDrawOrigin exists to prevent (it put every tag ~6 mm off the moment it was tried).
	# 残差乘在**绘制缩放**上，故锚点须预先除以它：字形因此绕 gpOrigin 缩放，落点仍是 gpDrawOrigin 选定
	# 的那个设计像素。若把 gpOrigin 放进变换的 position，它会被父级缩放**再乘一次** —— 正是 gpDrawOrigin
	# 存在的意义所在（试过之后每个位号立刻偏了约 6mm）。
	draw_set_transform(Vector2.ZERO, 0.0, GPCanvasText.gpTextScale(gpFit, gpScale))
	# The alignment argument is inert at width = -1 (Godot ignores it; measured), so the position is
	# fully determined by gpDrawOrigin above. It is passed anyway to state the intent, and it stays
	# pinned by gp_test_label_anchor.
	# 宽度为 -1 时对齐参数不起作用（Godot 忽略它，已实测），故位置完全由上面的 gpDrawOrigin 决定。
	# 仍然传入它只是为了表明意图，并由 gp_test_label_anchor 钉住其取值。
	draw_string(gpFont, gpOrigin / gpFit.y, gpText, GPLabelPlacement.gpAlignFor(gpAnchor),
		-1.0, gpFontSz, Color(0.9, 0.9, 0.9))
	# Restore the identity so anything drawn later on this item is unaffected.
	# 复位为单位变换，使本项之后的任何绘制不受影响。
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# The drag handle for the label grip, drawn at a symbol-local offset.
# 位号抓取点的拖拽手柄，绘制在给定图元本地偏移处。
#
# GPLabelPlacement.GP_GRIP_SIZE is a SCREEN-pixel size (the edge grips draw it in screen space),
# but this node draws inside the scaled world_root — used raw it became a 9 mm square, i.e. a
# handle larger than a ball valve. Dividing by the accumulated scale restores the intended
# constant screen size and matches the edge grips exactly.
# GPLabelPlacement.GP_GRIP_SIZE 是**屏幕像素**尺寸（边抓取点在屏幕空间绘制它），但本节点在
# 被缩放的世界根内绘制 —— 直接使用会变成 9mm 方块，即比球阀还大的手柄。除以累积缩放即可恢复
# 既定的屏幕恒定尺寸，并与边抓取点完全一致。
func _gpDrawGrip(gpOffLocal: Vector2) -> void:
	var gpOff: Vector2 = _gpOriented(gpOffLocal)
	var gpScale: float = GPCanvasText.gpScaleOf(self)
	var gpGs: float = GPLabelPlacement.GP_GRIP_SIZE / gpScale
	var gpHalf: float = gpGs * 0.5
	draw_rect(Rect2(gpOff - Vector2(gpHalf, gpHalf), Vector2(gpGs, gpGs)),
		Color(1.0, 1.0, 1.0), true)
	draw_rect(Rect2(gpOff - Vector2(gpHalf, gpHalf), Vector2(gpGs, gpGs)),
		GPLabelPlacement.GP_COL, false, 1.5)


# Apply the symbol's own flip then rotation to a symbol-local offset (label / grip placement).
# 对图元本地偏移施加图元自身的翻转再旋转（标签 / 抓取点定位）。
func _gpOriented(gpOffLocal: Vector2) -> Vector2:
	var gpOff: Vector2 = gpOffLocal
	if gpNode.gpFlipped:
		gpOff.x = -gpOff.x
	return gpOff.rotated(deg_to_rad(gpNode.gpRotationDeg))


# Paint the glyph and the port dots. Called by GPSymbolBody._draw(), i.e. inside the flipped /
# rotated frame, which is exactly what port placement needs.
# 绘制字形与端口圆点。由 GPSymbolBody._draw() 调用，即在「已翻转 / 已旋转」的坐标系内，
# 这正是端口定位所需要的。
func gpDrawBody(gpCv: CanvasItem) -> void:
	if gpCv == null:
		return
	var gpSz: Vector2 = gpDef.gpDefaultSize if gpDef != null else Vector2(64.0, 48.0)
	var gpTopleft: Vector2 = -gpSz / 2.0
	var gpRect: Rect2 = Rect2(gpTopleft, gpSz)

	# Resolve base color and override it when selected or acting as connect source.
	# 解析基础颜色，并在选中或作为连线起点时覆盖为高亮色。
	var gpBaseCol: Color = GPSymbolPainter.gpCategoryColor(gpDef.gpCategory) if gpDef != null else Color(0.6, 0.6, 0.6)
	var gpFill: Color = gpBaseCol
	var gpStroke: Color = gpBaseCol.lightened(0.25)
	if gpSelected:
		gpFill = Color(1.0, 0.85, 0.2)
		gpStroke = Color(1.0, 1.0, 1.0)
	elif gpConnectSource:
		gpFill = Color(0.3, 1.0, 0.4)
		gpStroke = Color(1.0, 1.0, 1.0)

	# Border width is the equipment-outline weight: 0.35 mm (ISO multi-weight standard). It is a
	# world-unit (mm) constant, so world_root scale zooms it uniformly. It is floored in SCREEN
	# space, exactly like the edge layer (GPEdgeStyle.GP_MIN_PX), because at the sheet-fit zoom
	# (~2x) 0.35 mm is 0.7 screen points and renders as a washed-out hairline. The mm value stays
	# the authored / exported weight; only the on-screen render gets a floor.
	# 边框宽度取设备轮廓线宽：0.35 mm（ISO 多级线宽标准）。为世界单位（mm）常量，随 world_root
	# 缩放统一变化。它在**屏幕**空间设下限，与连线层（GPEdgeStyle.GP_MIN_PX）完全一致 —— 因为在
	# 整图适配缩放（约 2×）下 0.35mm 仅 0.7 屏幕点，看起来是发虚的细丝。mm 值仍是既定/导出线宽，
	# 只有屏幕渲染获得下限。
	# The accumulated scale is read from the transform instead of being plumbed in: this node lives
	# under a scaled world_root, so its global scale IS the camera zoom (one source, no plumbing).
	# 累积缩放直接从变换读取而非层层传递：本节点位于被缩放的世界根之下，其全局缩放**就是**相机
	# 缩放（单一来源，无需布线）。
	var gpScale: float = maxf(absf(gpCv.get_global_transform().get_scale().x), 0.01)
	var gpBorder: float = maxf(0.35, GPEdgeStyle.GP_MIN_PX / gpScale)

	# If the definition carries a vector shape spec, render it natively (crisp at any zoom).
	# 若定义带有矢量形状规格，则原生渲染（任意缩放均清晰）。
	# Stage 2 (D3): a GENERATOR:* definition asks the REGISTRY for its render inputs instead
	# of its static shapes — the renderer stays dumb: draw the returned spec, paint the
	# returned text lines, and draw NOTHING when the spec is empty (explicit no-draw). While
	# selected / connect-source the envelope still lights up so a pure-text block remains
	# visible and targetable.
	# 阶段 2（D3）：GENERATOR:* 定义向**注册表**索要渲染输入而非静态形状 —— 渲染器保持迟钝：
	# 画返回的规格、绘返回的文字行，规格为空就什么都不画（显式不画）。选中 / 连线源时包络
	# 仍然点亮，使纯文字块保持可见、可命中。
	if gpDef != null and GPSymbolGeneratorRegistry.gpIsGenerator(gpDef.gpGeometrySource):
		var gpGen: Dictionary = GPSymbolGeneratorRegistry.gpGenerate(gpDef, gpNode)
		var gpSpec: Dictionary = gpGen.get("spec", {}) as Dictionary
		# D20 three-state visual (user feedback 2026-11-04): the offpage flag's STROKE color
		# translates the generator's state key — unlinked = washed out (an honest placeholder,
		# no longer "looks like a drawing mistake"), dangling = warning amber (the "?" gets a
		# color voice), resolved = untouched. COLOR ONLY (B2 redline): geometry and the
		# blank-row text contract are untouched; selection / connect-source highlights win.
		# D20 三态视觉（用户反馈 2026-11-04）：离页旗标的**描边色**翻译生成器的状态键 ——
		# 未连接 = 冲淡（诚实的占位，不再像画错了），悬空 = 警示琥珀色（"?" 有了颜色声音），
		# 已解析 = 原样。**只改颜色**（B2 红线）：几何与空行文字契约分毫不动；选中 / 连线源
		# 高亮优先。
		if not gpSelected and not gpConnectSource:
			match str(gpGen.get("offpage_state", "")):
				GPSymbolGeneratorRegistry.GP_OFFPAGE_UNLINKED:
					gpFill = gpBaseCol.lightened(0.65)
					gpStroke = gpBaseCol.lightened(0.55)
				GPSymbolGeneratorRegistry.GP_OFFPAGE_DANGLING:
					gpFill = gpBaseCol.lightened(0.35)
					gpStroke = Color(0.95, 0.55, 0.10)
		if not gpSpec.is_empty():
			GPSymbolPainter.gpDrawShape(gpCv, gpSpec, gpRect, gpFill, gpStroke, gpBorder)
		elif gpSelected or gpConnectSource:
			# Pure-text generator: NO FILLED highlight — the filled envelope buried the text
			# under an opaque yellow block (user feedback 2026-10-17). The cue is an OUTLINE
			# in the state color only: yellow = selected, green = connect source; the text
			# itself stays fully readable in every state.
			# 纯文字生成器：**绝不填充**高亮 —— 填充包络会把文字埋进不透明的黄色方块
			#（用户实测反馈 2026-10-17）。提示只画**状态色描边**：黄=选中、绿=连线源；
			# 文字在任何状态下都保持完全可读。
			gpCv.draw_rect(gpRect, gpFill, false, gpBorder)
		_gpDrawTextLines(gpCv, gpRect, gpGen, gpScale)
		# Stage 3: the grid generator ALSO returns its cell list — the same structure the hit
		# test and the cell editor consume. Paint each non-empty cell's text inside its rect.
		# 阶段 3：grid 生成器同时返回格子列表 —— 与命中测试、格子编辑器消费的同一份结构。
		# 把每个非空格子的文字画进它的格子里。
		_gpDrawCellTexts(gpCv, gpGen.get("cells", []) as Array, gpScale)
		return
	if gpDef != null and not gpDef.gpShapes.is_empty():
		GPSymbolPainter.gpDrawShape(gpCv, gpDef.gpShapeSpec(), gpRect, gpFill, gpStroke, gpBorder)
	else:
		gpCv.draw_rect(gpRect, gpFill, true)
		gpCv.draw_rect(gpRect, gpStroke, false, gpBorder)

	# Draw connection ports if the symbol definition provides them.
	# 如果图元定义提供了端口，则绘制连接端口。
	# Positions come from GPPortResolver — the SAME source GPEdgeView uses for the pipe ends, so
	# a dot can never drift away from the pipe that lands on it.
	# 位置取自 GPPortResolver —— 与 GPEdgeView 计算管线端点所用的同一来源，
	# 故圆点永不会与落在它上面的管线脱开。
	# The offset used here is the PURE symbol-local one, because this call runs INSIDE the body's
	# frame (see GPSymbolBody): the body's own flip + rotation already maps local -> world. Rotating
	# the offset a second time here was a latent double-transform that put a rotated or flipped
	# symbol's dots somewhere else than its pipe ends.
	# 此处用的是**纯**图元本地偏移，因为本次调用运行在 body 的坐标系内（见 GPSymbolBody）：
	# body 自身的翻转 + 旋转已经把本地映射到世界。在此再旋转一次是潜在的「双重变换」，
	# 会让已旋转/已翻转图元的圆点落在与管线端点不同的位置。
	if gpDef != null:
		var gpPortR: float = gpPortRadiusFor(gpSz)
		# Screen-space floor so a fitted whole sheet does not erase the connection marks.
		# 屏幕空间下限，使「整图适配」时连接标记不会被抹掉。
		gpPortR = maxf(gpPortR, GPEdgeStyle.GP_MIN_PX * 0.9 / gpScale)
		# A host whose mounted nozzles carry ports has YIELDED its own connect points: drawing
		# them would put wall dots under the nozzle tips and invite pipes back onto the wall
		# (the reported "the host's connection ports are still there"). The nozzles are separate
		# nodes and draw their own dots, so nothing is lost by the skip.
		# 已挂上带端口管嘴的宿主**让位**了自己的连接点：继续画会把壁面圆点压在管嘴端头下面，
		# 诱使管线回到罐壁（即用户报告的「宿主的连接端口还在」）。管嘴是独立节点、自会画出
		# 自己的圆点，故跳过不损失任何东西。
		if GPMountResolver.gpPortsSuperseded(gpGraph, gpDefLookupCb, gpNode):
			return
		for gpP in gpDef.gpPorts:
			var gpLp: Vector2 = gpDef.gpPortLocal(gpP)
			gpCv.draw_circle(gpLp, gpPortR, GPEdgeStyle.gpPortColor(gpP.gpType))


# Port dot radius (world mm) for a symbol of this size: a fraction of the SHORTER side, clamped.
# Split out as a pure function so the reported "endpoint size does not match the symbol" defect is
# pinned by a test instead of only by a screenshot.
# 给定尺寸图元的端口圆点半径（世界 mm）：取**较短边**的某个比例并夹取。拆为纯函数，使
# 用户报告的「端点大小与图元不匹配」缺陷由测试钉住，而非仅靠截图。
# NOTE: this is the authored / exported radius. The renderer additionally applies a SCREEN-space
# floor (GPEdgeStyle.GP_MIN_PX), which is a display-only concession and deliberately not here.
# 注意：本值为既定 / 导出半径。渲染时另加**屏幕**空间下限（GPEdgeStyle.GP_MIN_PX），那是
# 纯显示让步，刻意不放在此处。
static func gpPortRadiusFor(gpSize: Vector2) -> float:
	return clampf(minf(gpSize.x, gpSize.y) * GP_PORT_R_RATIO, GP_PORT_R_MIN, GP_PORT_R_MAX)


# Paint the text lines a geometry GENERATOR returned, centred inside the envelope. Runs in the
# body's own (flipped / rotated) frame, so the block turns with its definition — the same
# transform semantics every static glyph has.
# 绘制几何**生成器**返回的文字行，在包络内居中。运行于 body 自身（已翻转 / 已旋转）坐标系，
# 故文本块随其定义一起转动 —— 与每个静态字形同一套变换语义。
#
# The line height follows the label path's design-pixel machinery (GPCanvasText.gpLabelFontFit +
# gpTextScale + gpDrawPos), so generator text can never go blurry at any zoom — the exact defect
# that machinery exists to prevent. Empty lines advance the pitch but paint nothing.
# 行高沿用标签路径的设计像素机制（GPCanvasText.gpLabelFontFit + gpTextScale + gpDrawPos），
# 故生成器文字在任何缩放下都不会发虚 —— 该机制正是为防这个缺陷而生。空行推进行距但不画。
#
# [param gpGen] The WHOLE generator result, not just its lines: a generator may declare
# "text_mm", an ABSOLUTE height for content whose size is bounded by the glyph rather than by
# the user's tag preference (the off-page reference number, ADR-43 D3). Absent = the annotation
# tier, i.e. exactly the previous behaviour. It may also declare "text_above" / "text_below"
# (lines painted OUTSIDE the envelope — the off-page legend layout) and "text_center_u" (the
# text column's centre in UNIT space, so text rides the glyph BODY, not the envelope centre).
# [param gpGen] **整个**生成器结果，而非仅其文字行：生成器可声明 "text_mm"，为那些尺寸由字形
# 本身（而非用户的位号偏好）定界的内容给出**绝对**字高（跨图纸交叉编号，ADR-43 D3）。缺省 =
# 注释档，即此前的行为**完全**不变。还可声明 "text_above" / "text_below"（画在包络**外**的行
# —— 跨图纸图例版式）与 "text_center_u"（文字列中心，单位空间 —— 文字跟着字形**主体**走，
# 而非包络中心）。
func _gpDrawTextLines(gpCv: CanvasItem, gpRect: Rect2, gpGen: Dictionary,
		gpScale: float) -> void:
	var gpLines: PackedStringArray = gpGen.get("text_lines", PackedStringArray()) as PackedStringArray
	var gpAbove: String = str(gpGen.get("text_above", ""))
	var gpBelow: String = str(gpGen.get("text_below", ""))
	if gpLines.is_empty() and gpAbove == "" and gpBelow == "":
		return
	var gpFont: Font = ThemeDB.fallback_font
	if gpStyle != null and gpStyle.gpSymbolFont != null:
		gpFont = gpStyle.gpSymbolFont
	# A1 REBASE (iron rule 89) + user feedback 2026-10-17: the note-block text rides the ×2
	# rebase like every other drawing-area tier — the user's symbol font size is the IN-LINE
	# tier (3.0 mm A3-era default), and annotation text renders at TWICE that (6.0 mm on the
	# rebased sheet). A ratio, not a hard value: the setting stays meaningful.
	# A1 重定基（铁律 89）+ 用户实测反馈 2026-10-17：备注块文字与其余图面档一起搭 ×2 重定基
	# —— 用户图元字号是**在管档**（A3 时代默认 3.0mm），注释文字按其**两倍**渲染
	#（重定基图面上即 6.0mm）。取**比例**而非写死：设置项保持有意义。
	# A generator that declares "text_mm" REPLACES this chain with an absolute height (see above).
	# 声明了 "text_mm" 的生成器用绝对字高**替换**这条换算链（见上）。
	var gpFontMM: float = float(gpGen.get("text_mm", _gpBaseFontMM() * GP_ANNOTATE_FONT_SCALE))
	var gpFit: Vector2 = GPCanvasText.gpLabelFontFit(gpFontMM, gpCv)
	var gpFontSz: int = int(gpFit.x)
	# Line pitch in world mm: 1.5x the sheet height, the drafting default for stacked notes.
	# 行距（世界 mm）：图面字高的 1.5 倍 —— 制图上堆叠备注的默认行距。
	var gpPitch: float = gpFontMM * 1.5
	var gpTotal: float = gpPitch * gpLines.size()
	# Horizontal anchor: a generator that names "text_center_u" moves the column off the
	# envelope centre, through the spec box's uniform fit — an adaptive body centred on ITSELF.
	# 水平锚点：声明了 "text_center_u" 的生成器把文字列移出包络中心，经 spec 盒的均匀适配
	# —— 自适应主体以**自身**为中心。
	var gpCx: float = gpRect.get_center().x
	var gpSpec: Dictionary = gpGen.get("spec", {}) as Dictionary
	if gpSpec.has("box") and gpGen.has("text_center_u"):
		var gpBox: Rect2 = GPSymbolGeometry.gpUnitBox(gpSpec)
		var gpK: float = GPSymbolGeometry.gpFitScale(gpBox, gpRect.size)
		gpCx += (float(gpGen["text_center_u"]) - gpBox.get_center().x) * gpK
	var gpTop: float = gpRect.get_center().y - gpTotal * 0.5
	var gpAscentMM: float = gpFont.get_ascent(gpFontSz) * gpFit.y / gpScale
	# NOTE: every draw call here targets gpCv (the body item gpDrawBody paints through), so the
	# draw transform must be set on gpCv as well — setting it on self would only reroute the
	# VIEW's own draw queue and leave the text unscaled.
	# 注意：此处的所有绘制都以 gpCv 为目标（gpDrawBody 经它落笔），故绘制变换也必须设在
	# gpCv 上 —— 设在 self 上只会改写**视图**自己的绘制队列，文字将不缩放。
	# A FLIPPED connector (the target-sheet twin) draws inside an x-mirrored frame. The frame
	# mirror and the text-transform mirror below CANCEL on positions (two mirrors compose to
	# identity), which is exactly why the anchor is re-mirrored per line: the frame mirror
	# alone would put the span on the mirrored body but mirror-image the glyphs; the
	# counter-mirror alone would keep the glyphs upright but push the span to the unmirrored
	# side. Anchor `-(cx) - W/2` + mirrored transform gives BOTH: span centred on the mirrored
	# body, glyphs upright — matching the print model, whose text entities are upright by
	# construction and whose positions go through the same flip.
	# **翻转**的连接符（目标纸上的孪生体）在 x 镜像的坐标系内绘制。坐标系镜像与下方文字变换
	# 的镜像在**位置**上相互抵消（两次镜像合成恒等）—— 这正是逐行把锚点再次镜像的原因：只有
	# 坐标系镜像会把跨度放到镜像主体上、但字形反写；只有反镜像变换会保持字形正立、却把跨度推
	# 到未镜像一侧。锚点 `-(cx) - W/2` + 镜像变换两者兼得：跨度居中于镜像后的主体、字形正立
	# —— 与打印模型一致（其文字实体按构造正立、位置同样经翻转映射）。
	var gpFlip: bool = gpNode != null and gpNode.gpFlipped
	var gpTs: Vector2 = GPCanvasText.gpTextScale(gpFit, gpScale)
	if gpFlip:
		gpTs.x = -gpTs.x
	gpCv.draw_set_transform(Vector2.ZERO, 0.0, gpTs)
	for gpI in range(gpLines.size()):
		var gpLine: String = gpLines[gpI]
		# A blank line still consumes its pitch (it is real content) but paints nothing.
		# 空行仍占其行距（它是真实内容）但不画任何东西。
		if gpLine.strip_edges() == "":
			continue
		_gpDrawCenteredLine(gpCv, gpFont, gpFontSz, gpFit, gpScale, gpAscentMM, gpLine,
			gpCx, gpTop + gpPitch * (float(gpI) + 0.5), gpFlip)
	# The OUTSIDE slots: the description rides a quarter-line above the envelope's top edge,
	# the medium the same below the bottom edge (the off-page legend layout). Their column is
	# centred on the SAME anchor as the inside lines, so flag + captions read as one glyph.
	# **外部**槽位：描述行悬在包络上缘之外四分之一行距处，介质行在下缘之外同一距离
	#（跨图纸图例版式）。两列与框内文字共用**同一**水平锚，使旗标与注记读作一个字形。
	if gpAbove != "":
		_gpDrawCenteredLine(gpCv, gpFont, gpFontSz, gpFit, gpScale, gpAscentMM, gpAbove,
			gpCx, gpRect.position.y - gpFontMM * 0.75, gpFlip)
	if gpBelow != "":
		_gpDrawCenteredLine(gpCv, gpFont, gpFontSz, gpFit, gpScale, gpAscentMM, gpBelow,
			gpCx, gpRect.end.y + gpFontMM * 0.75, gpFlip)
# Restore the identity so the port dots after this call are unaffected.
# 复位为单位变换，使本次调用之后的端口圆点绘制不受影响。
	gpCv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# One horizontally-centred text line at a given world-mm centre Y, through the SAME design-pixel
# machinery as every other label (blur-proof at any zoom). Split out so the inside lines and the
# above/below slots share one code path and cannot drift apart.
# 在给定世界 mm 中心 Y 处画一行水平居中的文字，走与其余标签**同一**设计像素机制（任何缩放
# 不发虚）。拆出来使框内行与上/下槽位共用一条代码路径，永不分家。
# [param gpFlip] The caller draws inside an x-mirrored frame AND has already mirrored the text
# transform; the two cancel on positions, so the anchor re-mirrors here (see the comment at the
# call site for the algebra).
# [param gpFlip] 调用方处于 x 镜像坐标系内**且**已镜像文字变换；二者在位置上相消，故锚点在此
# 再次镜像（代数见调用处的注释）。
func _gpDrawCenteredLine(gpCv: CanvasItem, gpFont: Font, gpFontSz: int, gpFit: Vector2,
		gpScale: float, gpAscentMM: float, gpLine: String, gpCx: float,
		gpCenterY: float, gpFlip: bool = false) -> void:
	var gpWpx: float = gpFont.get_string_size(gpLine, HORIZONTAL_ALIGNMENT_LEFT, -1.0,
		gpFontSz).x
	var gpWmm: float = gpWpx * gpFit.y / gpScale
	var gpBaseY: float = gpCenterY + gpAscentMM * 0.5
	var gpAnchorX: float = gpCx - gpWmm * 0.5
	if gpFlip:
		gpAnchorX = -gpCx - gpWmm * 0.5
	var gpAt: Vector2 = GPCanvasText.gpDrawPos(
		Vector2(gpAnchorX, gpBaseY), gpFit, gpScale)
	gpCv.draw_string(gpFont, gpAt, gpLine, HORIZONTAL_ALIGNMENT_LEFT, -1.0, gpFontSz,
		Color(0.9, 0.9, 0.9))


# Sheet-annotation cell text size cap (world mm): the reference table runs 6.5 mm rows
# (A1-rebased from the 3.25 mm A3 measurement), where a full-size tag would overflow; the
# value also clamps DOWN with the row height (0.62 factor keeps ~38% leading). Split out as
# a const so tests can pin it. A1 REBASE (iron rule 89): 2.2 -> 4.4 with the row heights
# (user feedback 2026-10-17: the table text was half size, double it).
# 表格类注释的格子字高上限（世界 mm）：参照表行高 6.5mm（A3 实测 3.25 经 A1 重定基翻倍），
# 整档位号字高会溢出；该值还随行高向下夹取（0.62 系数保留约 38% 行距）。单列常量便于测试
# 钉住。A1 重定基（铁律 89）：2.2 -> 4.4 与行高同倍（用户实测反馈 2026-10-17：表格文字只有
# 一半大，扩大一倍）。
const GP_CELL_FONT_MM: float = 4.4

# Annotation text-height RATIO over the user's in-line tier: the note-block (GENERATOR
# multiline) text renders at TWICE the symbol font size — the A1-rebased annotation tier
# (6.0 mm at the default 3.0 mm setting), matching the doubled tag tiers (iron rule 89).
# Kept as a ratio so the user's setting stays meaningful. Pinned by the probe + the
# visual-scale suite.
# 注释字高相对用户在管档的**比例**：备注块（GENERATOR multiline）文字按图元字号的**两倍**
# 渲染 —— 即 A1 重定基后的注释档（默认 3.0mm 设置下为 6.0mm），与翻倍后的位号档同口径
#（铁律 89）。独立成比例常量使设置项保持有意义。
const GP_ANNOTATE_FONT_SCALE: float = 2.0

# Cell text horizontal padding (world mm) and the ascent fraction for vertical centring.
# 格子文字的水平内边距（世界 mm）与垂直居中的 ascent 系数。
const GP_CELL_PAD_MM: float = 1.0


# Paint the GRID generator's cell texts. Runs in the body frame like the glyph; each cell
# is drawn LEFT-aligned with a 1 mm padding, vertically centred on the row, and CLIPPED to
# the cell width (draw_string's width arg gives the ellipsis for free). Empty cells draw
# nothing — the grid lines themselves are the empty cell's look.
# 绘制 grid 生成器的格子文字。与字形一样运行于 body 坐标系；每格**左对齐**、1mm 内边距、
# 行内垂直居中、**按格宽裁剪**（draw_string 的 width 参数自带省略号）。空格不画 ——
# 格线本身就是空格子的样子。
func _gpDrawCellTexts(gpCv: CanvasItem, gpCells: Array, gpScale: float) -> void:
	if gpCells.is_empty() or gpNode == null:
		return
	var gpFont: Font = ThemeDB.fallback_font
	if gpStyle != null and gpStyle.gpSymbolFont != null:
		gpFont = gpStyle.gpSymbolFont
	for gpCell in gpCells:
		var gpKey: String = str((gpCell as Dictionary)["key"])
		var gpText: String = str(gpNode.gpProps.get(gpKey, ""))
		if gpText == "":
			continue
		var gpRect: Rect2 = (gpCell as Dictionary)["rect"] as Rect2
		var gpFontMM: float = minf(GP_CELL_FONT_MM, gpRect.size.y * 0.62)
		var gpFit: Vector2 = GPCanvasText.gpLabelFontFit(gpFontMM, gpCv)
		var gpFontSz: int = int(gpFit.x)
		var gpAscentMM: float = gpFont.get_ascent(gpFontSz) * gpFit.y / gpScale
		var gpBaseY: float = gpRect.get_center().y + gpAscentMM * 0.5
		var gpAt: Vector2 = GPCanvasText.gpDrawPos(
			Vector2(gpRect.position.x + GP_CELL_PAD_MM, gpBaseY), gpFit, gpScale)
		# Clip width in design px: cell inner width converted through the same residual the
		# text scale uses (world mm -> design px is * gpScale / gpFit.y).
		# 设计像素下的裁剪宽：格子内宽经文字缩放同一残差换算（世界 mm -> 设计像素乘
		# gpScale / gpFit.y）。
		var gpClipPx: float = (gpRect.size.x - GP_CELL_PAD_MM * 2.0) * gpScale / gpFit.y
		gpCv.draw_set_transform(Vector2.ZERO, 0.0, GPCanvasText.gpTextScale(gpFit, gpScale))
		gpCv.draw_string(gpFont, gpAt, gpText, HORIZONTAL_ALIGNMENT_LEFT, gpClipPx, gpFontSz,
			Color(0.9, 0.9, 0.9))
		gpCv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# ---- view-layer motion / 视图层动效 ----
# Why motion lives in the VIEW, not the graph: a pop or pulse is "what the eye sees this second",
# not drawing data — into data it would (a) make every frame a document change, (b) push cosmetic
# state into undo steps and DEXPI exports, (c) break "same graph -> same bytes". So animation
# touches ONLY this node's `scale` and `modulate`. `_gpBody` is NOT animated on purpose: its
# scale carries the horizontal flip and the binder rewrites it every sync.
# 为何动效放视图而非图里：回弹/脉冲是「此刻眼睛看到什么」，不是图纸属性——进数据会 (a) 把每帧
# 变成文档变更、(b) 把装饰态塞进撤销步与 DEXPI 导出、(c) 破坏「同图→同字节」。故动画只改本节点
# 的 scale 与 modulate；_gpBody 刻意不动画——其 scale 承载翻转且绑定器每次同步都会重写。
const GP_SPAWN_SEC: float = 0.16
const GP_SPAWN_FROM: float = 0.92
# Spawn ripple (inc 4 B, DSP-style): the ring keeps expanding 0.45s after the glyph settles. / 落位涟漪（增量4 B）：字形落定后圆环继续扩散 0.45s。
const GP_RIPPLE_SEC: float = 0.45
const GP_FLASH_IN_SEC: float = 0.10
const GP_FLASH_OUT_SEC: float = 0.18
const GP_FLASH_TINT: Color = Color(0.72, 0.88, 1.0, 1.0)
const GP_ALERT_HALF_SEC: float = 0.5
const GP_ALERT_ALPHA: float = 0.55

# May this view animate; pushed from GPRenderStyle.gpMotionEnabled (data, not autoload). / 是否允许动效；由渲染样式推入（数据，非读自动加载）。
var gpMotionEnabled: bool = true
# The ONE tween this view owns: a new effect replaces the old instead of stacking. / 本视图唯一补间：新效果替换旧效果而非叠加。
var _gpMotionTween: Tween = null
# An alert pulse currently requested (survives a motion on/off toggle). / 当前是否被要求告警脉冲（跨动效开关保持）。
var _gpAlertOn: bool = false
# Canvas zoom (pushed by the binder every sync) — drives the screen-constant ripple. / 画布缩放（绑定器每次同步推入）——驱动屏幕恒定涟漪。
var gpZoom: float = 1.0
# Ripple phase: 1.0 right after gpPlaySpawn(), decaying to 0 (drives _draw's ring). / 涟漪相位：gpPlaySpawn() 后即 1.0 衰减至 0（驱动 _draw 圆环）。
var _gpRippleT: float = 0.0


# Enable / disable motion. Disabling MUST kill a running tween AND restore the animated channels:
# otherwise the toggle freezes a symbol mid-effect — a half-faded, shrunk glyph that reads as a bug.
# 启用/禁用动效。禁用必须停补间并复位通道：否则切换把图元冻结在半途——半透明缩小的字形如渲染 bug。
func gpSetMotionEnabled(gpOn: bool) -> void:
	if gpMotionEnabled == gpOn:
		return
	gpMotionEnabled = gpOn
	if not gpOn:
		_gpKillMotion()
	elif _gpAlertOn:
		_gpStartAlert()


# One-shot pop when a symbol first appears. Skipped outside the tree: create_tween() binds to the
# SceneTree, so calling it on a detached node is an engine error — and the headless suites build
# views without a canvas. / 首次出现时的一次性回弹。不在树内时跳过：create_tween() 绑定场景树，
# 对游离节点调用是引擎错误——而 headless 套件正是无画布地构造视图。
func gpPlaySpawn() -> void:
	if not gpMotionEnabled or gpNode == null or not is_inside_tree():
		return
	_gpKillMotion()
	scale = Vector2(GP_SPAWN_FROM, GP_SPAWN_FROM)
	modulate = Color(1.0, 1.0, 1.0, 0.0)
	# Frame-0 correctness: start state set DIRECTLY (same pattern as gpFlash) — a tween only
	# steps next frame. / 第 0 帧正确性：起始态直接置位（与 gpFlash 同模式）——补间下一帧才步进。
	_gpRippleT = 1.0
	var gpT: Tween = create_tween()
	_gpMotionTween = gpT
	gpT.set_parallel(true)
	gpT.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	gpT.tween_property(self, "scale", Vector2.ONE, GP_SPAWN_SEC)
	gpT.tween_property(self, "modulate", Color.WHITE, GP_SPAWN_SEC)
	# The ripple rides the SAME tween as a parallel member — one tween owner per view. / 涟漪搭同一条补间的并行成员——每视图一个补间持有者。
	gpT.tween_method(_gpSetRipple, 1.0, 0.0, GP_RIPPLE_SEC)
	gpT.chain().tween_callback(_gpOnMotionSettled)


func _gpSetRipple(gpV: float) -> void:
	_gpRippleT = gpV
	queue_redraw()


# One-shot flash: "the definition behind this instance just changed" — fires on a re-save so every
# placed instance says so without a dialog. / 一次性闪光：定义刚变过——重存时触发，实例无需对话框即表达此事。
func gpPlayFlash() -> void:
	if not gpMotionEnabled or gpNode == null or not is_inside_tree() or _gpAlertOn:
		return
	_gpKillMotion()
	var gpT: Tween = create_tween()
	_gpMotionTween = gpT
	gpT.tween_property(self, "modulate", GP_FLASH_TINT, GP_FLASH_IN_SEC)
	gpT.tween_property(self, "modulate", Color.WHITE, GP_FLASH_OUT_SEC)
	gpT.tween_callback(_gpOnMotionSettled)


# Request / clear a repeating 1 Hz alert pulse. Nothing calls this yet by design: the DRC engine
# (B1) will mark failing symbols and must not know about tweens. / 请求/清除 1Hz 重复告警脉冲。
# 刻意暂无调用者：将由 DRC 引擎（B1）标记不合格图元，而 DRC 不该知道补间的存在。
func gpSetAlert(gpOn: bool) -> void:
	if _gpAlertOn == gpOn:
		return
	_gpAlertOn = gpOn
	if gpOn and gpMotionEnabled and is_inside_tree():
		_gpStartAlert()
	else:
		_gpKillMotion()


# Start the alert loop: half-second fade out, half-second back — slow enough to read as
# "attention" rather than "flicker". / 启动告警循环：半秒淡出、半秒回位——慢到读作「注意」而非「闪烁」。
func _gpStartAlert() -> void:
	_gpKillMotion()
	var gpT: Tween = create_tween()
	_gpMotionTween = gpT
	gpT.set_loops()
	gpT.tween_property(self, "modulate", Color(1.0, 1.0, 1.0, GP_ALERT_ALPHA), GP_ALERT_HALF_SEC)
	gpT.tween_property(self, "modulate", Color.WHITE, GP_ALERT_HALF_SEC)


# Kill the tween and restore the animated channels, so a stopped effect can never leave the
# symbol in a state that looks like a defect. / 停补间并复位动画通道：停止的效果绝不让图元停在看似缺陷的状态。
func _gpKillMotion() -> void:
	if _gpMotionTween != null and _gpMotionTween.is_valid():
		_gpMotionTween.kill()
	_gpMotionTween = null
	scale = Vector2.ONE
	modulate = Color.WHITE
	# The ripple is an animated channel too — a killed tween must not freeze the ring. / 涟漪同为动画通道——补间被杀时圆环不得冻结。
	if _gpRippleT != 0.0:
		_gpRippleT = 0.0
		queue_redraw()


# Called when a one-shot effect finishes: drop the reference, but do NOT reset a loop's tint
# (there is none to reset — a loop never finishes). / 一次性效果结束时调用：释放引用，但不复位
# 循环的着色（循环根本不会结束，无需复位）。
func _gpOnMotionSettled() -> void:
	_gpMotionTween = null
	if not _gpAlertOn:
		scale = Vector2.ONE
		modulate = Color.WHITE
