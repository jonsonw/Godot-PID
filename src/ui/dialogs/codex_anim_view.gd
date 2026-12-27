class_name GPCodexAnimView
extends Control
# Copyright © 2026 Jonson Wang
# The detail-pane WORKING-PRINCIPLE player (ADR-55 batch 4A, spec §6B.1-②): a Control that
# replays the card's archetype frame by frame via `_draw` + a time-driven `queue_redraw` loop.
# Discipline ⑦ (spec §6B.3): it RUNS only while visible and playing — switching cards, closing
# the window or hiding ANY of them stops the loop; in headless gates the player is an honest
# STATIC final state (gate 2 pins) while the running behavior rides GUT (the two-gate split).
# 详情栏**运转原理**播放器（ADR-55 批次 4A，规格 §6B.1-②）：经 `_draw` + 时间驱动的
# `queue_redraw` 循环逐帧重放卡的动画原型。纪律⑦（规格 §6B.3）：**仅**在可见且播放中时
# 运转 —— 切卡、关窗、隐藏任一发生即停；headless 门禁里播放器是诚实的**静态**终态（门 2
# 钉），运转行为归 GUT（两门分工延续）。
#
# Same-source iron law (spec §6B.1): the player and the future 4B export pipeline consume the
# SAME archetype authority — one animation implementation, two consumers, never two.
# 同源铁律（规格 §6B.1）：播放器与未来 4B 导出管线消费**同一个**原型权威 —— 一处动画实现、
# 两个消费端，绝不分叉。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# The player's fixed height inside the detail column. / 详情栏内播放器的固定高度。
const GP_ANIM_HEIGHT: float = 190.0

# The configured archetype key ("" = no animation — the honest static state).
# 已配置的原型键（"" = 无动画 —— 诚实的静态态）。
var _gpArchetype: String = ""
# The configured playback speed multiplier. / 已配置的播放速度倍率。
var _gpSpeed: float = 1.0
# Discipline ⑦ state: the redraw loop lives ONLY while this is true.
# 纪律⑦状态：重绘循环**仅**在此为真时活着。
var _gpPlaying: bool = false
# Wall-clock seconds accumulated while playing (the phase driver).
# 播放期间累计的墙钟秒数（相位驱动源）。
var _gpTime: float = 0.0
# Offline replay pin (batch 4B export): >= 0.0 overrides the clock — the export orchestrator
# draws ONE exact phase per captured frame (same-source iron law: the SAME authority draws).
# 离线重放钉相（批次 4B 导出）：>= 0.0 时覆盖时钟 —— 导出编排器为每捕获帧画**一个**精确相位
#（同源铁律：**同一**权威绘制）。
var _gpPinnedPhase: float = -1.0


func _init() -> void:
	custom_minimum_size = Vector2(0.0, GP_ANIM_HEIGHT)
	visible = false


# Configure for a card (PURE config, headless-safe): resolve archetype + speed through the
# authority, reset the clock. Switching cards STOPS the previous session first (discipline ⑦:
# 切卡即停); a card with no archetype hides the player entirely.
# 为一张卡配置（**纯**配置，headless 安全）：经权威解析原型 + 速度，时钟归零。切卡**先停**
# 上一会话（纪律⑦：切卡即停）；无原型的卡整个隐藏播放器。
func gpConfigure(gpCard: Dictionary) -> void:
	_gpPlaying = false
	_gpTime = 0.0
	_gpArchetype = GPCodexAnimArchetypes.gpArchetypeForCard(gpCard)
	_gpSpeed = GPCodexAnimArchetypes.gpSpeedForCard(gpCard)
	visible = _gpArchetype != ""


# Start/stop the redraw loop. Starting is honest: it needs a tree AND a configured archetype
# (a tree-less gate call stays a no-op — the static final state).
# 启停重绘循环。启动是**诚实的**：需要树**且**已配置原型（不入树的门禁调用保持 no-op ——
# 即静态终态）。
func gpSetPlaying(gpOn: bool) -> void:
	if gpOn and (not is_inside_tree() or _gpArchetype == ""):
		return
	_gpPlaying = gpOn


# True when the redraw loop is alive right now. / 重绘循环此刻活着时为真。
func gpIsPlaying() -> bool:
	return _gpPlaying


func _process(gpDelta: float) -> void:
	if not _gpPlaying:
		return
	# Discipline ⑦ at runtime: losing visibility (hide, window close mid-frame, tab switch)
	# stops the loop — never a hidden queue_redrow churn.
	# 运行期纪律⑦：失去可见性（隐藏、关窗、切签）即停循环 —— 绝不暗转空耗 queue_redraw。
	if not is_visible_in_tree():
		_gpPlaying = false
		return
	_gpTime += gpDelta
	queue_redraw()


func _draw() -> void:
	if _gpArchetype == "":
		return
	var gpPhase: float = _gpPinnedPhase if _gpPinnedPhase >= 0.0 \
			else GPCodexAnimArchetypes.gpPhaseAt(_gpTime, _gpSpeed)
	GPCodexAnimArchetypes.gpDraw(self, _gpArchetype, gpPhase, size)


# Pin ONE exact phase for offline replay (export capture); -1.0 returns to the live clock.
# 为离线重放（导出捕获）钉**一个**精确相位；-1.0 回到实时时钟。
func gpPinPhase(gpPhase: float) -> void:
	_gpPinnedPhase = gpPhase
	queue_redraw()
