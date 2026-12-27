extends GutTest
# Copyright © 2026 Jonson Wang
# GUT-NATIVE pins for the working-principle PLAYER (ADR-55 batch 4A, spec §6B.1-②) — the
# in-tree running behavior can only be pinned here (the two-gate split: gate 2 pins the
# tree-less STATIC final state, GUT pins the LIVE loop). Discipline ⑦ rides these tests:
# runs while playing+visible, stops on stop/hide, resets on card switch.
# **运转原理播放器**的 GUT 原生钉（ADR-55 批次 4A，规格 §6B.1-②）—— 入树运转行为只能在这
# 里钉住（两门分工：门 2 钉不入树的**静态**终态，GUT 钉**活的**循环）。纪律⑦随这些测试
# 执法：播放中且可见才跑，停止/隐藏即停，切卡即重置。


# The loop runs while playing, freezes when stopped. / 播放时循环运转，停止即冻结。
func test_player_runs_while_playing_and_freezes_on_stop() -> void:
	var gpV: GPCodexAnimView = GPCodexAnimView.new()
	add_child_autofree(gpV)
	gpV.gpConfigure({"id": "ga1", "match": [{"category": "pump"}]})
	assert_true(gpV.visible, "a pump card shows the player / 泵卡显示播放器")
	gpV.gpSetPlaying(true)
	assert_true(gpV.gpIsPlaying(), "the loop starts / 循环启动")
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	assert_true(gpV._gpTime > 0.0, "the clock advances / 时钟推进")
	var gpT: float = gpV._gpTime
	gpV.gpSetPlaying(false)
	assert_false(gpV.gpIsPlaying(), "the loop stops / 循环停止")
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	assert_eq(gpV._gpTime, gpT, "the clock is frozen when stopped / 停止后时钟冻结")


# Discipline ⑦: losing visibility (hide/tab switch/window close) stops the loop BY ITSELF.
# 纪律⑦：失去可见性（隐藏/切签/关窗）**自行**停循环。
func test_losing_visibility_stops_the_loop() -> void:
	var gpV: GPCodexAnimView = GPCodexAnimView.new()
	add_child_autofree(gpV)
	gpV.gpConfigure({"id": "ga2", "match": [{"category": "pump"}]})
	gpV.gpSetPlaying(true)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_true(gpV.gpIsPlaying(), "running before hide / 隐藏前运转中")
	gpV.hide()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_false(gpV.gpIsPlaying(),
			"losing visibility stops the loop / 失去可见性即停循环")
	gpV.show()
	assert_false(gpV.gpIsPlaying(),
			"re-appearing does NOT auto-resume (restart is an explicit act) / 重现**绝不**自动续播（重启是显式动作）")


# Switching cards stops the previous session and resets the clock (切卡即停).
# 切卡停掉上一会话并时钟归零（切卡即停）。
func test_switching_cards_resets_the_session() -> void:
	var gpV: GPCodexAnimView = GPCodexAnimView.new()
	add_child_autofree(gpV)
	gpV.gpConfigure({"id": "ga3", "match": [{"category": "pump"}]})
	gpV.gpSetPlaying(true)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_true(gpV._gpTime > 0.0, "the first session ran / 首会话已运转")
	# Another PUMP card: still visible, but the previous session is dead and the clock is 0.
	# 另一张**泵**卡：播放器仍可见，但上一会话已死、时钟归零。
	gpV.gpConfigure({"id": "ga4", "match": [{"category": "pump"}]})
	assert_false(gpV.gpIsPlaying(), "switching cards stops the loop / 切卡即停循环")
	assert_eq(gpV._gpTime, 0.0, "the clock resets / 时钟归零")
	assert_true(gpV.visible, "still visible for the new card / 对新卡仍可见")
