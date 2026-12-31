# GUT: W20 phase 5 inc 5 — C segment-by-segment construction fill + D cursor flow-glow.
# GUT：W20 阶段5 增量5 —— C 多段连线逐段点亮 + D 连线光标流光。
# Deterministic headlessly: the painter guards, the lit-behind slice geometry (pure), the ghost
# factor, and the cursor-glow draw path on a stub canvas (including the motion-gate redraw
# contract). Ring/halo aesthetics are visual-only, covered by on-device inspection.
# headless 下可确定验证的是：绘制器护栏、已点亮段切片几何（纯函数）、调暗系数、以及桩画布上的
# 光标流光绘制路径（含动效闸的重绘契约）。光晕观感属纯视觉，由真机目检覆盖。
extends GutTest


# Ghost factor: the base ink MUST actually dim while the sweep runs, or the lit slice the sweep
# re-inks behind its head would be invisible and the "segments light up one by one" read dies.
# 调暗系数：扫光期间基底墨线必须**真的**变暗，否则扫光在头端身后重绘的全强度段不可见，
# 「逐段点亮」的观感即失效。
func test_sweep_ghost_factor_dims() -> void:
	assert_true(GPEdgePainter.GP_SWEEP_GHOST > 0.0 and GPEdgePainter.GP_SWEEP_GHOST < 0.6,
		"基底调暗系数应为明显的暗化（0 < a < 0.6）")


# The lit-behind slice starts at arc length 0, so the passed segments stay lit (pure geometry).
# 已点亮段切片自弧长 0 起，故头端越过的段保持常亮（纯几何）。
func test_lit_slice_covers_from_start() -> void:
	var gpPts: PackedVector2Array = PackedVector2Array([
		Vector2(0, 0), Vector2(100, 0), Vector2(100, 100), Vector2(300, 100)])
	var gpAcc: PackedFloat32Array = PackedFloat32Array([0.0, 100.0, 200.0, 400.0])
	# Head mid-way along the third segment (250 of 400): the lit slice is the two whole
	# segments plus the interpolated sliver up to the head.
	# 头端在第三段中部（400 中的 250）：已点亮段为两个完整段 + 至头端的插值短段。
	var gpLit: PackedVector2Array = GPEdgePainter._gpSlice(gpPts, gpAcc, 0.0, 250.0)
	assert_eq(gpLit.size(), 4, "点亮段应含四个折点（起点 + 两拐点 + 头端插值）")
	assert_almost_eq(gpLit[0].x, 0.0, 0.01, "点亮段必须自起点开始")
	assert_almost_eq(gpLit[2].x, 100.0, 0.01, "第二拐点应完整包含")
	assert_almost_eq(gpLit[3].x, 150.0, 0.01, "头端插值点应在第三段 1/4 处")
	# A head before the first vertex still yields an interpolated start->head sliver.
	# 头端未过首顶点时仍应产出「起点 -> 头端」的插值短段。
	var gpEarly: PackedVector2Array = GPEdgePainter._gpSlice(gpPts, gpAcc, 0.0, 50.0)
	assert_eq(gpEarly.size(), 2, "早期头端应产出两点的插值段")
	assert_almost_eq(gpEarly[1].x, 50.0, 0.01, "插值终点应落在头端弧长处")


# Painter guards under the new signature: nothing draws, nothing crashes.
# 新签名下的绘制器护栏：什么都不画，也什么都不崩。
func test_sweep_guards() -> void:
	var gpCv: Node2D = autofree(Node2D.new())
	var gpPts: PackedVector2Array = PackedVector2Array([Vector2.ZERO, Vector2(50, 0)])
	GPEdgePainter.gpDrawSweep(null, gpPts, 0.5, 1.0, 1.5, Color.WHITE)
	GPEdgePainter.gpDrawSweep(gpCv, gpPts, 0.0, 1.0, 1.5, Color.WHITE)
	GPEdgePainter.gpDrawSweep(gpCv, PackedVector2Array(), 0.5, 1.0, 1.5, Color.WHITE)
	GPEdgePainter.gpDrawSweep(gpCv, PackedVector2Array([Vector2.ZERO]), 0.5, 1.0, 1.5, Color.WHITE)
	assert_true(true, "护栏调用不应崩溃")


class _gpFakeCanvas:
	extends Node2D
	# A SCRIPT method (not a native override): the tool calls it through the typed CanvasItem
	# variable and GDScript dispatches dynamically — exactly how GPCanvas2D serves it in app.
	# 脚本方法（非原生覆写）：工具经类型化 CanvasItem 变量调用，GDScript 动态派发至此
	# —— 与应用中 GPCanvas2D 的供法完全一致。
	func gpScreenFromWorld(gpW: Vector2) -> Vector2:
		return gpW


# The glow rides a REAL draw pass exactly ONCE per redraw: no self-driven animation loop (a
# deferred re-arm amplified to message-queue OOM in headless, GUT 2026-12-30). The shimmer
# advances only on the redraws the gesture itself causes — never on its own.
# 光晕每次重绘只搭乘**一次**真实绘制回调：绝无自驱动动画回路（延迟重排在 headless 下曾放大至
# 消息队列 OOM，GUT 2026-12-30）。流光只随手势自身触发的重绘推进——绝不自行推进。
func test_glow_never_self_rearms() -> void:
	var gpOld: bool = Settings.gpMotionEnabled
	Settings.gpMotionEnabled = true
	var gpTool: GPPipeTool = autofree(GPPipeTool.new())
	var gpCv: Node2D = autofree(_gpFakeCanvas.new())
	add_child(gpCv)
	var gpFired: Array[int] = [0]
	gpCv.draw.connect(func() -> void:
		gpFired[0] += 1
		gpTool.gpDrawOverlay(gpCv))
	# Arm the pending gesture with an unbound start (the common "first press" state).
	# 以未绑定起点上膛待定手势（常见「第一次按下」状态）。
	gpTool._gpActive = true
	gpTool._gpStart = {"pos": Vector2(0, 0), "dir": Vector2.ZERO, "bound": false}
	gpTool._gpCursor = Vector2(120, 80)
	gpTool._gpCursorSnap = {}
	for gpI in range(5):
		await get_tree().process_frame
	Settings.gpMotionEnabled = gpOld
	assert_eq(gpFired[0], 1, "工具不得自续绘制回路（每帧最多一次重绘，由手势驱动）")


# Motion gate OFF: the halo is a static mid-phase glow — same single-pass contract, no shimmer.
# 动效关：光晕为中值静态光 —— 同样单次绘制契约，无流光。测试内翻转偏好并复原。
func test_glow_static_when_motion_off() -> void:
	var gpOld: bool = Settings.gpMotionEnabled
	Settings.gpMotionEnabled = false
	var gpTool: GPPipeTool = autofree(GPPipeTool.new())
	var gpCv: Node2D = autofree(_gpFakeCanvas.new())
	add_child(gpCv)
	var gpFired: Array[int] = [0]
	gpCv.draw.connect(func() -> void:
		gpFired[0] += 1
		gpTool.gpDrawOverlay(gpCv))
	gpTool._gpActive = true
	gpTool._gpStart = {"pos": Vector2(0, 0), "dir": Vector2.ZERO, "bound": false}
	gpTool._gpCursor = Vector2(120, 80)
	gpTool._gpCursorSnap = {}
	for gpI in range(5):
		await get_tree().process_frame
	Settings.gpMotionEnabled = gpOld
	assert_eq(gpFired[0], 1, "动效关时同样不得自续绘制回路（零动画）")


# The breath phase is a pure rhythm in [0, 1] and actually advances over time (a shimmer that
# never moves would be a dead halo). / 呼吸相位是 [0, 1] 内的纯节奏且随时间真实推进
#（永不变化的流光就是一团死光）。
func test_breath_phase_advances_in_range() -> void:
	for gpM: int in [0, 137, 250, 500, 1234, 4096]:
		var gpP: float = GPPipeTool.gpBreathPhase(gpM)
		assert_true(gpP >= 0.0 and gpP <= 1.0, "呼吸相位必须落在 [0, 1]")
	var gpA: float = GPPipeTool.gpBreathPhase(0)
	var gpB: float = GPPipeTool.gpBreathPhase(156)
	assert_true(absf(gpB - gpA) > 0.01, "相位须随毫秒时间戳推进而非恒定")
