class_name GPCodexCardMotion
extends RefCounted
# Copyright © 2026 Jonson Wang
# The MOTION AUTHORITY of the codex card board (ADR-55 batch 3A, spec §6A.1 Rev.1.3): every
# Tween the cards run is created HERE — pure static, control reference in, no state kept.
# Discipline ① of the motion spec: construction stays synchronous (a tree-less widget IS its
# final state); when the widget is NOT in a tree (headless gates, pure builders) every entry
# point is an honest no-op — gates always see the final state, never a mid-animation pose.
# PROBE-PROVEN (batch 3A): GPGTest's SceneTree._initialize phase has NO ready tree at all, so
# guards use is_inside_tree() (a side-effect-free query; get_tree() prints a native ERROR on a
# tree-less node). The IN-TREE behavior is pinned by the GUT suite, where views are really in
# the tree (lesson ⑤).
# 图鉴卡牌看板的**动效权威**（ADR-55 批次 3A，规格 §6A.1 Rev.1.3）：卡牌的全部 Tween 都在
# 这里创建 —— 纯静态、控件引用进、不持状态。动效规格纪律①：构建保持同步（不入树的控件
# **就是**终态）；控件**不在树中**时（headless 门禁、纯构建器）所有入口都是诚实 no-op ——
# 门禁永远看到终态，绝不看到动画中间姿态。**探针实证（批次 3A）**：GPGTest 的
# SceneTree._initialize 阶段**树永不就绪**，守卫用 is_inside_tree()（无副作用查询；
# get_tree() 对不入树节点会打原生 ERROR）。入树行为由 GUT 套件钉住——GUT 下视图真实在树
#（教训⑤）。
#
# Discipline ③: tweens only touch scale + modulate — NEVER data pins, never position (a
# GridContainer owns layout; animating position would fight the container, so the spec's
# "lift y−4" lands as the scale-led rise — the engineering-safe form, recorded in the ADR).
# 纪律③：Tween 只动 scale 与 modulate —— 绝不动数据钉面、绝不动 position（布局归
# GridContainer；对 position 动画等于与容器打架 —— 故规格的「抬升 y−4」以 scale 主导的
# 浮起实现 —— 工程安全形态，已记入 ADR）。
#
# Discipline ②: ONE live tween per widget (meta-tracked), killed before a new one starts;
# a steady-state call at target with no live tween costs nothing.
# 纪律②：每控件同时至多一个活动 tween（meta 跟踪），新动画前必先杀旧；已在目标且无活动
# tween 的稳态调用零成本。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# Spec constants (§6A.1) — pinned by tests; changing them is a spec change.
# 规格常量（§6A.1）—— 由测试钉住；改它们就是改规格。
const GP_HOVER_SCALE: float = 1.04
const GP_SELECT_SCALE: float = 1.08
const GP_ENTRANCE_FROM: float = 0.85
const GP_ENTRANCE_DUR: float = 0.22
const GP_PKG_DELAY_MS: int = 80
const GP_CARD_DELAY_MS: int = 25
# Delay cap + entrance duration = the 0.6 s whole-board budget (§6A.1 hard ceiling).
# 延迟封顶 + 入场时长 = 整板 0.6s 预算（§6A.1 硬上限）。
const GP_DELAY_CAP_MS: int = 380
const GP_HOVER_DUR: float = 0.12
const GP_FADE_DUR: float = 0.15
const GP_FADE_FROM: float = 0.3
# Meta key tracking the ONE live tween. / 跟踪**唯一**活动 tween 的 meta 键。
const GP_META_TWEEN: String = "gp_motion_tween"
# Reveal window (spec §6A.2-③: dissolve rides a 0.5 s one-shot tween; the material is
# REMOVED at the end — no idle cost, discipline ②).
# 揭示窗口（规格 §6A.2-③：dissolve 走 0.5s 单发 tween；结束时**移除**材质 —— 零空闲
# 成本，纪律②）。
const GP_REVEAL_DUR: float = 0.5
# Celebration (batch 3C, spec §6A.2-④): the flip halves RIDE the reveal window — 2 × 0.25 s
# = GP_REVEAL_DUR; dissolve hits GP_REVEAL_MID at the flip apex and 1.0 at the landing.
# 庆祝（批次 3C，规格 §6A.2-④）：翻转两半**骑在**揭示窗口上 —— 2 × 0.25s = GP_REVEAL_DUR；
# 溶解在翻转顶点到达 GP_REVEAL_MID，落卡时到达 1.0。
const GP_FLIP_HALF: float = 0.25
const GP_REVEAL_MID: float = 0.6
const GP_STARDUST_AMOUNT: int = 24
const GP_STARDUST_LIFETIME: float = 0.9
const GP_STARDUST_SPEED: float = 140.0
# The SOUND SEAM: no audio ships today — the file is checked AT PLAY TIME, so dropping a
# codex_unlock.ogg into assets/audio activates the seam with ZERO code change (honest
# silence until then). / 音效缝口：今天不发音频 —— 播放时检查文件存在性，把
# codex_unlock.ogg 放进 assets/audio 即可**零代码**激活缝口（在那之前保持诚实静音）。
const GP_AUDIO_PATH: String = "res://assets/audio/codex_unlock.ogg"


# Delay of one card's entrance: pack stagger + in-pack stagger, capped inside the budget.
# PURE — headless-pinnable. / 单卡入场延迟：包间错峰 + 包内错峰，封顶在预算内。
# **纯函数** —— headless 可钉。
static func gpEntranceDelayMs(gpPkg: int, gpIdx: int) -> int:
	return mini(gpPkg * GP_PKG_DELAY_MS + gpIdx * GP_CARD_DELAY_MS, GP_DELAY_CAP_MS)


# Entrance stagger: each group = one category pack's card widgets (load order). A tree-less
# widget is skipped at its slot (the rhythm stays, the pin never moves).
# 入场错峰：每元素 = 一个类别包的卡控件数组（装载顺序）。不入树的控件跳过其节拍
#（节奏保持，钉面绝不动）。
static func gpPlayEntrance(gpGroups: Array) -> void:
	var gpPkg: int = 0
	for gpGroup in gpGroups:
		var gpIdx: int = 0
		for gpW in gpGroup as Array:
			# A widget may have been FREED between the builder call and this deferred
			# tree-enter (suite teardowns); skip it but KEEP its beat so the rhythm
			# and the pin positions of later cards never move.
			# 控件可能在构建调用与本延迟入树之间已被释放（套件清理）；跳过但**保留节拍**，
			# 后续卡片的节奏与钉面绝不动。
			if not is_instance_valid(gpW):
				gpIdx += 1
				continue
			var gpCard: Control = gpW as Control
			if gpCard != null and gpCard.is_inside_tree():
				_gpKill(gpCard)
				gpCard.pivot_offset = gpCard.size * 0.5
				gpCard.scale = Vector2.ONE * GP_ENTRANCE_FROM
				gpCard.modulate.a = 0.0
				var gpTw: Tween = gpCard.create_tween()
				gpTw.tween_interval(gpEntranceDelayMs(gpPkg, gpIdx) / 1000.0)
				gpTw.tween_property(gpCard, "scale", Vector2.ONE, GP_ENTRANCE_DUR) \
						.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
				gpTw.parallel().tween_property(gpCard, "modulate:a", 1.0, GP_ENTRANCE_DUR)
				gpCard.set_meta(GP_META_TWEEN, gpTw)
				gpTw.finished.connect(_gpClearMeta.bind(gpCard))
			gpIdx += 1
		gpPkg += 1


# Wire the entrance stagger to fire when the content root ENTERS a tree. Builders are
# tree-less by contract (both faces construct before add_child), so the stagger must wait
# for the tree — discipline ① honored: until then every card IS its final state.
# 把入场错峰接到内容根**入树**时触发。构建器按契约无树（弹窗面与嵌入面都在 add_child 前
# 构建完成），错峰必须等树 —— 纪律①兑现：入树前每张卡**就是**终态。
static func gpHookEntrance(gpRoot: Control, gpGroups: Array) -> void:
	if gpRoot == null or gpGroups.is_empty():
		return
	gpRoot.tree_entered.connect(_gpFireEntrance.bind(gpGroups))


# tree_entered fires TOP-DOWN mid-propagation — children are NOT yet inside the tree at that
# instant (probe-proven, batch 3A). One deferred hop guarantees the whole subtree is in.
# tree_entered 在自顶向下传播途中发射 —— 该瞬间子节点**尚未**入树（批次 3A 探针实证）。
# 延迟一跳保证整棵子树已在树中。
static func _gpFireEntrance(gpGroups: Array) -> void:
	GPCodexCardMotion.gpPlayEntrance.call_deferred(gpGroups)


# Hover/selected transform: ONE target scale per state (selected > hovered > rest).
# 悬停/选中变换：每状态一个目标 scale（选中 > 悬停 > 静止）。
static func gpApplyCardState(gpW: Control, gpHovered: bool, gpSelected: bool) -> void:
	if gpW == null or not gpW.is_inside_tree():
		return
	# A LIVE celebration owns the scale — hover/select must never fight the flip (batch 3C).
	# 进行中的庆祝**拥有** scale —— 悬停/选中绝不与翻转打架（批次 3C）。
	if gpW.has_meta(GPCodexCardMaterials.GP_META_MAT_KIND) \
			and str(gpW.get_meta(GPCodexCardMaterials.GP_META_MAT_KIND)) \
					== GPCodexCardMaterials.GP_KIND_REVEAL:
		return
	var gpTarget: float = GP_SELECT_SCALE if gpSelected else (
			GP_HOVER_SCALE if gpHovered else 1.0)
	# Steady state: already at target with no live tween -> zero-cost no-op (discipline ②).
	# 稳态：已在目标且无活动 tween -> 零成本 no-op（纪律②）。
	if is_equal_approx(gpW.scale.x, gpTarget) and not gpW.has_meta(GP_META_TWEEN):
		return
	_gpKill(gpW)
	gpW.pivot_offset = gpW.size * 0.5
	var gpTw: Tween = gpW.create_tween()
	gpTw.tween_property(gpW, "scale", Vector2.ONE * gpTarget, GP_HOVER_DUR) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	gpW.set_meta(GP_META_TWEEN, gpTw)
	gpTw.finished.connect(_gpClearMeta.bind(gpW))


# Unlock-CONFIRM dissolve (batch 3B, spec §6A.2-③): attach the reveal material and drive
# gp_progress 0→1 over 0.5 s, then REMOVE the material. TERMINOLOGY RED LINE: this is the
# unlock confirmation (翻转), never a pack-opening animation — 3C wires it to the unlock
# crossing; this batch ships the effect itself. Tree-less = honest no-op (discipline ①).
# 解锁确认 dissolve（批次 3B，规格 §6A.2-③）：挂揭示材质并把 gp_progress 在 0.5s 内
# 0→1 驱动，随后**移除**材质。**术语红线**：这是解锁确认（翻转），绝非开包动画 ——
# 3C 把它接到解锁跨变；本批次交付效果本体。不入树 = 诚实 no-op（纪律①）。
static func gpPlayReveal(gpW: Control, gpDark: bool) -> void:
	if gpW == null or not gpW.is_inside_tree():
		return
	_gpKill(gpW)
	var gpMat: ShaderMaterial = GPCodexCardMaterials.gpRevealMaterial(gpDark)
	gpW.material = gpMat
	gpW.set_meta(GPCodexCardMaterials.GP_META_MAT_KIND, GPCodexCardMaterials.GP_KIND_REVEAL)
	var gpTw: Tween = gpW.create_tween()
	gpTw.tween_method(_gpRevealStep.bind(gpMat), 0.0, 1.0, GP_REVEAL_DUR)
	gpW.set_meta(GP_META_TWEEN, gpTw)
	gpTw.finished.connect(_gpRevealDone.bind(gpW, gpMat))


# One progress step of the reveal drive (tween_method callback: value first, bind after).
# 揭示驱动的单步进度（tween_method 回调：值打头，绑定在后）。
static func _gpRevealStep(gpV: float, gpMat: ShaderMaterial) -> void:
	if gpMat != null:
		gpMat.set_shader_parameter("gp_progress", gpV)


# Reveal finished: release the tween slot and strip the material ONLY if it is still ours —
# a hover landing after the window must not clobber a newer effect.
# 揭示完成：释放 tween 槽位；**仅当**材质仍是本枚时才剥离 —— 窗口结束后落下的悬停
# 绝不砸掉更新的效果。
static func _gpRevealDone(gpW: Control, gpMat: ShaderMaterial) -> void:
	if not is_instance_valid(gpW):
		return
	gpW.remove_meta(GP_META_TWEEN)
	if gpW.material == gpMat:
		gpW.material = null
		gpW.remove_meta(GPCodexCardMaterials.GP_META_MAT_KIND)


# Detail pane fade on every selection. / 每次选中的详情栏淡入。
static func gpFadeInDetail(gpCtl: Control) -> void:
	if gpCtl == null or not gpCtl.is_inside_tree():
		return
	_gpKill(gpCtl)
	gpCtl.modulate.a = GP_FADE_FROM
	var gpTw: Tween = gpCtl.create_tween()
	gpTw.tween_property(gpCtl, "modulate:a", 1.0, GP_FADE_DUR)
	gpCtl.set_meta(GP_META_TWEEN, gpTw)
	gpTw.finished.connect(_gpClearMeta.bind(gpCtl))


# Wire the unlock celebration (batch 3C, spec §6A.2-④) to fire when the content root
# ENTERS a tree. Each pair = [widget, delay_ms]; the BUILDER excludes celebrating widgets
# from the entrance groups — the celebration IS their entrance (one motion owner each).
# 把解锁庆祝（批次 3C，规格 §6A.2-④）接到内容根**入树**时触发。每对 = [控件, 延迟ms]；
# 构建器把庆祝卡**排除出**入场组 —— 庆祝**就是**它们的入场（每控件单一动效归属）。
static func gpHookCelebration(gpRoot: Control, gpPairs: Array) -> void:
	if gpRoot == null or gpPairs.is_empty():
		return
	gpRoot.tree_entered.connect(_gpFireCelebration.bind(gpPairs))


# tree_entered fires mid-propagation — defer one hop so the whole subtree is in (lesson, 3A).
# tree_entered 在传播途中发射 —— 延迟一跳保证整棵子树已入树（3A 教训）。
static func _gpFireCelebration(gpPairs: Array) -> void:
	GPCodexCardMotion.gpPlayCelebrationSet.call_deferred(gpPairs)


# Fire every celebration pair. / 逐一触发全部庆祝对。
static func gpPlayCelebrationSet(gpPairs: Array) -> void:
	for gpPair in gpPairs:
		var gpArr: Array = gpPair as Array
		if gpArr != null and gpArr.size() >= 2:
			gpPlayCelebration(gpArr[0] as Control, float(gpArr[1]) / 1000.0,
					GPCodexCardMaterials.gpThemeIsDark())


# The unlock-CONFIRM celebration for ONE card: stagger delay -> fake-3D flip (scale.x
# 1 -> 0 -> 1, pivot center) riding the dissolve (0 -> MID at the apex -> 1 at the landing)
# -> stardust burst + material strip on landing. ONE tween (discipline ②), ONE material
# (the reveal), the sound seam at ignition. TERMINOLOGY RED LINE: unlock confirmation
# (翻转), NEVER a pack-opening. Tree-less = honest no-op (discipline ①).
# 单卡解锁确认庆祝：错峰延迟 -> 假 3D 翻转（scale.x 1 -> 0 -> 1，中轴翻转）骑 dissolve
#（0 -> 顶点 MID -> 落卡 1）-> 落卡星尘迸发 + 材质剥离。单 tween（纪律②），单材质
#（揭示），点火即走音效缝口。**术语红线**：解锁确认（翻转），绝非开包。
# 不入树 = 诚实 no-op（纪律①）。
static func gpPlayCelebration(gpW: Control, gpDelaySec: float, gpDark: bool) -> void:
	if gpW == null or not gpW.is_inside_tree():
		return
	_gpKill(gpW)
	gpW.pivot_offset = gpW.size * 0.5
	gpW.scale = Vector2.ONE
	gpW.modulate.a = 1.0
	var gpMat: ShaderMaterial = GPCodexCardMaterials.gpRevealMaterial(gpDark)
	gpW.material = gpMat
	gpW.set_meta(GPCodexCardMaterials.GP_META_MAT_KIND, GPCodexCardMaterials.GP_KIND_REVEAL)
	_gpPlayUnlockSound(gpW)
	var gpTw: Tween = gpW.create_tween()
	gpTw.tween_interval(gpDelaySec)
	gpTw.tween_property(gpW, "scale:x", 0.0, GP_FLIP_HALF)
	gpTw.parallel().tween_method(_gpRevealStep.bind(gpMat), 0.0, GP_REVEAL_MID, GP_FLIP_HALF)
	gpTw.tween_property(gpW, "scale:x", 1.0, GP_FLIP_HALF)
	gpTw.parallel().tween_method(_gpRevealStep.bind(gpMat), GP_REVEAL_MID, 1.0, GP_FLIP_HALF)
	gpTw.tween_callback(_gpBurstStardust.bind(gpW))
	gpTw.tween_callback(_gpCelebrationDone.bind(gpW, gpMat))
	gpW.set_meta(GP_META_TWEEN, gpTw)


# Landing cleanup: strip the material ONLY if still ours + release the tween slot (the
# same never-clobber discipline as _gpRevealDone).
# 落卡清理：仅当材质仍是本枚时才剥离 + 释放 tween 槽位（与 _gpRevealDone 同一防抢纪律）。
static func _gpCelebrationDone(gpW: Control, gpMat: ShaderMaterial) -> void:
	if not is_instance_valid(gpW):
		return
	gpW.remove_meta(GP_META_TWEEN)
	if gpW.material == gpMat:
		gpW.material = null
		gpW.remove_meta(GPCodexCardMaterials.GP_META_MAT_KIND)


# The stardust burst factory (PUBLIC so headless pins freeze the configuration): a one-shot
# explosion at the card center, amber (theme palette), slight gravity — self-freeing on
# finished. / 星尘迸发工厂（**公开**让 headless 钉冻结配置）：卡中心一发式爆发，琥珀色
#（主题调色板），轻微重力 —— finished 后自清。
static func gpMakeStardust(gpCardSize: Vector2, gpDark: bool) -> GPUParticles2D:
	var gpP: GPUParticles2D = GPUParticles2D.new()
	gpP.amount = GP_STARDUST_AMOUNT
	gpP.lifetime = GP_STARDUST_LIFETIME
	gpP.one_shot = true
	gpP.explosiveness = 1.0
	gpP.position = gpCardSize * 0.5
	gpP.emitting = false
	var gpProc: ParticleProcessMaterial = ParticleProcessMaterial.new()
	gpProc.direction = Vector3(0.0, -1.0, 0.0)
	gpProc.spread = 70.0
	gpProc.initial_velocity_min = GP_STARDUST_SPEED * 0.6
	gpProc.initial_velocity_max = GP_STARDUST_SPEED
	gpProc.gravity = Vector3(0.0, 60.0, 0.0)
	gpProc.scale_min = 0.6
	gpProc.scale_max = 1.4
	gpProc.color = GPCodexCardMaterials.GP_SHEEN_COLOR_DARK if gpDark \
			else GPCodexCardMaterials.GP_SHEEN_COLOR_LIGHT
	gpP.process_material = gpProc
	return gpP


static func _gpBurstStardust(gpW: Control) -> void:
	if not is_instance_valid(gpW) or not gpW.is_inside_tree():
		return
	var gpP: GPUParticles2D = gpMakeStardust(gpW.size, GPCodexCardMaterials.gpThemeIsDark())
	gpW.add_child(gpP)
	gpP.finished.connect(gpP.queue_free)
	gpP.emitting = true


# The SOUND SEAM: fire-and-forget playback of codex_unlock.ogg WHEN (and only when) the file
# exists — a transient AudioStreamPlayer self-freeing on finished. No asset ships today: an
# honest silence, activatable with zero code change.
# 音效缝口：仅当 codex_unlock.ogg **存在**时经一次性 AudioStreamPlayer 播放并自清。
# 今天不发音频：诚实静音，零代码即可激活。
static func _gpPlayUnlockSound(gpW: Control) -> void:
	if not ResourceLoader.exists(GP_AUDIO_PATH):
		return
	var gpStream: AudioStream = load(GP_AUDIO_PATH) as AudioStream
	if gpStream == null:
		return
	var gpPlayer: AudioStreamPlayer = AudioStreamPlayer.new()
	gpPlayer.stream = gpStream
	gpW.add_child(gpPlayer)
	gpPlayer.finished.connect(gpPlayer.queue_free)
	gpPlayer.play()


static func _gpKill(gpCtl: Control) -> void:
	if gpCtl.has_meta(GP_META_TWEEN):
		var gpOld: Tween = gpCtl.get_meta(GP_META_TWEEN) as Tween
		if gpOld != null and gpOld.is_valid():
			gpOld.kill()
		gpCtl.remove_meta(GP_META_TWEEN)


# finished callback: the tween ran to the end — release the meta slot. The bound control may
# already be freed (queue_free mid-anim kills the tween first, so this fires only when valid).
# finished 回调：tween 跑完 —— 释放 meta 槽位。绑定的控件可能已释放（queue_free 会先杀
# tween，故本回调只在控件有效时到达）。
static func _gpClearMeta(gpCtl: Control) -> void:
	if is_instance_valid(gpCtl):
		gpCtl.remove_meta(GP_META_TWEEN)
