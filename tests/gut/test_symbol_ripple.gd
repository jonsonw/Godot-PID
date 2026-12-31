# GUT: symbol spawn ripple + edge endpoint burst (W20 phase 5 increment 4, DSP-style feedback).
# GUT：图元落位涟漪 + 边端点爆环（W20 阶段5 增量4，戴森球计划式反馈）。
# Both are transient view-layer decorations sharing GPEdgePainter.gpDrawBurst. What is
# deterministic headlessly: the ripple phase lifecycle (arms at 1.0, survives a frame, is
# reset by a killed motion) and the painter guards. Actual ring geometry is visual-only and
# covered by the on-device inspection.
# 两者皆为共享 GPEdgePainter.gpDrawBurst 的瞬态视图层装饰。headless 下可确定验证的是：
# 涟漪相位的生命周期（上膛即 1.0、跨帧存活、杀补间即复位）与绘制器护栏。圆环实际几何
# 属纯视觉，由真机目检覆盖。
extends GutTest


# The ripple arms at 1.0 and survives a frame (0.45s decay — not instant).
# 涟漪上膛即 1.0 且跨帧存活（0.45s 衰减，而非瞬时归零）。
func test_ripple_arms_and_lingers() -> void:
	var gpG: GPPIDGraph = GPPIDGraph.new()
	gpG.gpAddNode(gpG.gpNewNode("u-1", "pump", "P-101"))
	var gpV: GPSymbolView = autofree(GPSymbolView.new())
	gpV.gpInit(gpG.gpNodes[0], null, gpG)
	add_child(gpV)
	gpV.gpPlaySpawn()
	assert_almost_eq(gpV._gpRippleT, 1.0, 0.01, "涟漪上膛系数应为 1")
	await get_tree().process_frame
	# 0.8 not 0.9: the headless frame delta is large enough that a 0.45s decay may drop past 0.9
	# in one step (the 0.7s flash pin can hold 0.9). The intent is "early decay, not finished".
	# 0.8 而非 0.9：headless 单帧步进可使 0.45s 衰减一步跌破 0.9（0.7s 的闪光钉守得住 0.9）。
	# 本钉意图是「衰减早期而非已结束」。
	assert_true(gpV._gpRippleT > 0.8, "一帧后涟漪应仍在衰减早期")


# Killing the motion (e.g. the user flips the preference mid-effect) must not leave the ring
# frozen mid-air — the ripple is an animated channel like scale/modulate.
# 杀掉动效（如用户在动效中途翻转偏好）不得让圆环冻结在半空——涟漪与 scale/modulate 同为动画通道。
func test_kill_motion_resets_ripple() -> void:
	var gpG: GPPIDGraph = GPPIDGraph.new()
	gpG.gpAddNode(gpG.gpNewNode("u-1", "pump", "P-101"))
	var gpV: GPSymbolView = autofree(GPSymbolView.new())
	gpV.gpInit(gpG.gpNodes[0], null, gpG)
	add_child(gpV)
	gpV.gpPlaySpawn()
	assert_almost_eq(gpV._gpRippleT, 1.0, 0.01, "杀补间前涟漪应已上膛")
	gpV.gpSetMotionEnabled(false)
	assert_almost_eq(gpV._gpRippleT, 0.0, 0.01, "杀补间后涟漪必须复位为 0")


# The burst painter is inert on null canvas / zero phase — the guard, not the geometry.
# 爆环绘制器对空画布 / 零相位保持惰性——断言护栏而非几何。
func test_burst_painter_guards() -> void:
	var gpCv: Node2D = autofree(Node2D.new())
	GPEdgePainter.gpDrawBurst(null, Vector2.ZERO, 1.0, 1.0)
	GPEdgePainter.gpDrawBurst(gpCv, Vector2.ZERO, 0.0, 1.0)
	assert_true(true, "护栏调用不应崩溃")
