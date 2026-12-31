# GUT: interactive tutorial stage 1 MVP (design §3/§4/§6a, 2026-12-30).
# GUT：交互式教程阶段1 MVP（方案 §3/§4/§6a，2026-12-30）。
# Headless-deterministic: the steps DATA contract, the demo plan's symbol ids against the
# builtin palette, the controller state machine (plant/camera seams, advance on hooks,
# skip, resume, persistence shape), and the overlay (texts, progress, toast, spotlight
# hole, skip wiring). Visual aesthetics are on-device inspection only.
# headless 可确定验证：步骤**数据**契约、示例计划的符号 id 对照内置图元库、控制器状态机
#（植入/运镜缝口、钩子推进、跳过、续学、持久化形状）、以及浮层（文本、进度、toast、聚光
# 孔、跳过接线）。视觉观感仅真机目检。
extends GutTest


# A minimal Settings stand-in: the controller reads gpHudUi/gpSave dynamically.
# 极简 Settings 替身：控制器动态读取 gpHudUi / gpSave。
class _gpFakeSettings:
	extends RefCounted
	var gpHudUi: Dictionary = {}

	func gpSave() -> void:
		pass


func _gpBus() -> GPEventBus:
	return GPEventBus.new()


# ---- data contract / 数据契约 ----

func test_steps_data_contract() -> void:
	var gpSeen: Dictionary = {}
	for gpStep: Dictionary in GPTutorialSteps.GP_STEPS:
		var gpId: String = str(gpStep.get("id", ""))
		assert_true(gpId != "", "每步必须有 id")
		assert_false(gpSeen.has(gpId), "步骤 id 必须唯一：" + gpId)
		gpSeen[gpId] = true
		assert_true(GPTutorialSteps.GP_HOOKS.has(str(gpStep.get("hook", ""))),
			"验收钩子必须在已登记集合内：" + gpId)
		# i18n keys must RESOLVE (never echo) — the「键+前缀」期望值 is derived from the
		# i18n table side, not the same expression (memory discipline).
		# i18n 键必须**能解析**（绝不回显键名）——期望值从 i18n 键表侧推导，而非同式推导。
		for gpKey: String in [str(gpStep.get("title", "")), str(gpStep.get("body", ""))]:
			assert_true(I18n.gpTr(gpKey) != gpKey and I18n.gpTr(gpKey) != "",
				"i18n 键必须已登记：" + gpKey)


# ---- demo plan / 示例计划 ----

func test_demo_plan_symbols_exist_in_builtin_palette() -> void:
	var gpTags: Dictionary = {}
	var gpPos: Dictionary = {}
	for gpItem: Dictionary in GPTutorialDemo.gpPlan():
		var gpSym: String = str(gpItem.get("symbol_id", ""))
		assert_true(GPDexpiMapping.GP_SYMBOLS.has(gpSym),
			"示例符号必须存在于内置图元库：" + gpSym)
		var gpTag: String = str(gpItem.get("tag", ""))
		assert_true(gpTag != "" and not gpTags.has(gpTag), "示例位号必须非空且唯一：" + gpTag)
		gpTags[gpTag] = true
		var gpP: Vector2 = gpItem.get("pos", Vector2.ZERO) as Vector2
		assert_false(gpPos.has(gpP), "示例坐标不得重叠")
		gpPos[gpP] = true


# ---- controller state machine / 控制器状态机 ----

func test_controller_plants_fits_and_advances_to_finish() -> void:
	var gpStore: _gpFakeSettings = _gpFakeSettings.new()
	var gpBus: GPEventBus = _gpBus()
	var gpCtrl: GPTutorialController = autofree(GPTutorialController.new())
	add_child(gpCtrl)
	gpCtrl.gpSettingsNode = gpStore
	var gpCounters: Array[int] = [0, 0, 0]  # plant / fit / focus
	gpCtrl.gpPlantFn = func() -> void: gpCounters[0] += 1
	gpCtrl.gpCamFit = func() -> void: gpCounters[1] += 1
	gpCtrl.gpCamFocus = func(_gpW: Vector2) -> void: gpCounters[2] += 1
	gpCtrl.gpBus = gpBus
	var gpEntered: Array[int] = []
	gpCtrl.gpStepEntered.connect(func(_gpS: Dictionary, gpI: int) -> void:
		gpEntered.append(gpI))
	var gpFinished: Array[bool] = [false]
	gpCtrl.gpFinished.connect(func() -> void: gpFinished[0] = true)
	gpCtrl.gpStart()
	assert_eq(gpCounters[0], 1, "T0 应植入一次示例图元")
	assert_eq(gpCounters[1], 1, "T0 应适配图幅一次")
	assert_eq(gpCounters[2], 1, "T0 应推近聚光目标一次")
	assert_eq(gpEntered, [0] as Array[int], "应进入第 0 步")
	# A graph change with no INCREASE never completes the node_added hook — and T0 wants
	# selection anyway. / 无**净增**的图变化绝不完成 node_added 钩子 —— 且 T0 要的本来就是选中。
	var gpG: GPPIDGraph = GPPIDGraph.new()
	gpBus.gpGraphChanged.emit(gpG)
	assert_eq(gpEntered, [0] as Array[int], "T0 不响应图变化")
	# Selection completes T0 → enters T1 (no plant / no fit on T1).
	# 选中完成 T0 → 进入 T1（T1 不再植入 / 运镜）。
	var gpIds: Array[String] = ["n-1"]
	gpBus.gpSelectionChanged.emit(gpIds)
	assert_eq(gpEntered, [0, 1] as Array[int], "选中后应进入第 1 步")
	assert_eq(gpCounters[0], 1, "T1 不得再次植入")
	# A node INCREASE completes T1 → finished. / 节点净增完成 T1 → 结课。
	gpG.gpAddNode(gpG.gpNewNode("n-1", "pump", "P-101"))
	gpBus.gpGraphChanged.emit(gpG)
	assert_true(gpFinished[0], "两步完成后应结课")
	var gpState: Dictionary = gpStore.gpHudUi.get(GPTutorialController.GP_KEY, {}) as Dictionary
	var gpDone: Array = gpState.get("done_steps", []) as Array
	assert_eq(gpDone.size(), 2, "持久化应记录两步完成")


func test_controller_skip_persists_and_never_nags() -> void:
	var gpStore: _gpFakeSettings = _gpFakeSettings.new()
	var gpBus: GPEventBus = _gpBus()
	var gpCtrl: GPTutorialController = autofree(GPTutorialController.new())
	add_child(gpCtrl)
	gpCtrl.gpSettingsNode = gpStore
	gpCtrl.gpBus = gpBus
	var gpSkipped: Array[bool] = [false]
	gpCtrl.gpSkipped.connect(func() -> void: gpSkipped[0] = true)
	gpCtrl.gpStart()
	gpCtrl.gpSkip()
	assert_true(gpSkipped[0], "跳过应发出信号")
	var gpState: Dictionary = gpStore.gpHudUi.get(GPTutorialController.GP_KEY, {}) as Dictionary
	assert_true(bool(gpState.get("skipped", false)), "跳过状态必须持久化")
	# A second start (menu re-entry) must stay silent for a skipped tutorial (D3).
	# 再次启动（菜单重入）对已跳过的教程必须保持沉默（D3）。
	var gpEntered: Array[int] = []
	gpCtrl.gpStepEntered.connect(func(_gpS: Dictionary, gpI: int) -> void:
		gpEntered.append(gpI))
	gpCtrl.gpStart()
	assert_eq(gpEntered.size(), 0, "已跳过的教程不得再进入任何步骤")


func test_controller_resumes_at_first_pending_step() -> void:
	var gpStore: _gpFakeSettings = _gpFakeSettings.new()
	var gpBus: GPEventBus = _gpBus()
	var gpCtrl: GPTutorialController = autofree(GPTutorialController.new())
	add_child(gpCtrl)
	gpCtrl.gpSettingsNode = gpStore
	gpCtrl.gpBus = gpBus
	gpStore.gpHudUi[GPTutorialController.GP_KEY] = {"done_steps": ["t0_roam"]}
	var gpCounters: Array[int] = [0]
	gpCtrl.gpPlantFn = func() -> void: gpCounters[0] += 1
	var gpEntered: Array[int] = []
	gpCtrl.gpStepEntered.connect(func(_gpS: Dictionary, gpI: int) -> void:
		gpEntered.append(gpI))
	gpCtrl.gpStart()
	assert_eq(gpEntered, [1] as Array[int], "应从首个未完成步骤续学")
	assert_eq(gpCounters[0], 0, "续学 T1 不得再次植入示例")


# ---- overlay / 浮层 ----

func test_overlay_texts_progress_and_skip_wiring() -> void:
	var gpStore: _gpFakeSettings = _gpFakeSettings.new()
	var gpBus: GPEventBus = _gpBus()
	var gpCtrl: GPTutorialController = autofree(GPTutorialController.new())
	add_child(gpCtrl)
	gpCtrl.gpSettingsNode = gpStore
	gpCtrl.gpBus = gpBus
	var gpOv: GPTutorialOverlay = autofree(GPTutorialOverlay.new())
	add_child(gpOv)
	gpOv.gpBindController(gpCtrl)
	gpCtrl.gpStart()
	assert_true(gpOv.visible, "启动后浮层应显示")
	assert_eq(gpOv._gpTitle.text, I18n.gpTr("tutorial.t0.title"), "任务条标题应随步骤切换")
	assert_eq(gpOv._gpCounter.text, "1/2", "计数应反映步数")
	assert_almost_eq(gpOv._gpBar.gpRatio, 0.0, 0.001, "开始时进度应为 0")
	# Skip button → controller.gpSkip (the L1 wiring, not a dead button).
	# 跳过按钮 → controller.gpSkip（L1 接线而非死按钮）。
	gpOv._gpSkipBtn.pressed.emit()
	assert_true(not gpCtrl.gpRunning, "按下跳过后控制器应停止")
	assert_false(gpOv.visible, "跳过后浮层应隐藏")


func test_overlay_completion_updates_progress_and_toast() -> void:
	var gpOv: GPTutorialOverlay = autofree(GPTutorialOverlay.new())
	add_child(gpOv)
	gpOv.gpShowStep(GPTutorialSteps.gpStepAt(0), 0, 0)
	gpOv.gpOnCompleted(GPTutorialSteps.gpStepAt(0), 1)
	assert_almost_eq(gpOv._gpBar.gpRatio, 0.5, 0.001, "完成一步后进度应为 0.5")
	assert_true(gpOv._gpToast.text.contains(I18n.gpTr("tutorial.done")),
		"toast 应含「已完成」标记")
	assert_almost_eq(gpOv._gpToast.modulate.a, 1.0, 0.01, "toast 应即时可见（<100ms）")
	gpOv.gpOnFinished()
	assert_eq(gpOv.gpHoleRect, Rect2(), "结课后聚光孔应清空")


func test_overlay_spotlight_hole_tracks_provider() -> void:
	var gpOv: GPTutorialOverlay = autofree(GPTutorialOverlay.new())
	add_child(gpOv)
	# Library highlight: the hole IS the dock rect the seam reports.
	# 图元库高亮：孔即缝口报告的栏矩形。
	gpOv.gpLibraryRect = func() -> Rect2:
		return Rect2(20, 30, 100, 200)
	gpOv.gpShowStep(GPTutorialSteps.gpStepAt(1), 1, 0)
	assert_eq(gpOv.gpHoleRect, Rect2(20, 30, 100, 200), "T1 的聚光孔应为图元库栏矩形")
	# A world-focus step resolves through the screen seam.
	# 世界聚焦步骤经屏幕缝口解析。
	gpOv.gpScreenOf = func(_gpW: Vector2) -> Vector2:
		return Vector2(300, 200)
	gpOv.gpShowStep(GPTutorialSteps.gpStepAt(0), 0, 0)
	var gpC: Vector2 = gpOv.gpHoleRect.get_center()
	assert_almost_eq(gpC.x, 300.0, 0.01, "T0 聚光孔中心应在目标屏幕坐标")
	assert_almost_eq(gpC.y, 200.0, 0.01, "T0 聚光孔中心应在目标屏幕坐标")
