extends GutTest
# Copyright © 2026 Jonson Wang
# GUT-NATIVE pins for the one-click export (ADR-55 batch 4B). The io pipeline is REAL here:
# synthetic frames encode through ffmpeg + Pillow on the user's actual machine (skipped
# honestly when a binary is missing). The headless degrade is pinned LIVE (GUT runs headless).
# **一键导出**的 GUT 原生钉（ADR-55 批次 4B）。io 管线在此**真实**执行：合成帧经用户真实
# 机器上的 ffmpeg + Pillow 编码（二进制缺失时诚实跳过）。headless 降级**活体**钉住
#（GUT 本就跑在 headless）。


# The io pipeline REALLY encodes: synthetic frames → MP4 + GIF, files exist and are non-empty.
# io 管线**真实**编码：合成帧 → MP4 + GIF，文件存在且非空。
func test_io_pipeline_encodes_mp4_and_gif() -> void:
	if OS.execute("which", PackedStringArray([GPAnimExportIO.GP_FFMPEG_BIN])) != 0:
		pending("ffmpeg not installed — the e2e pin is skipped honestly / 未装 ffmpeg —— e2e 钉诚实跳过")
		return
	if OS.execute("which", PackedStringArray([GPAnimExportIO.GP_PY_BIN])) != 0:
		pending("python3 not installed — the e2e pin is skipped honestly / 未装 python3 —— e2e 钉诚实跳过")
		return
	var gpDir: String = "user://export/.gut_anim_probe"
	var gpFDir: String = gpDir.path_join("frames")
	var gpReset: GPIOResult = GPAnimExportIO.gpResetFramesDir(gpFDir)
	assert_true(gpReset.gpOk, "the frames dir resets / 帧目录重置成功")
	# Synthetic frames: a rotating amber dot on dark ground (12 frames, full cycle).
	# 合成帧：暗底上的琥珀色旋转点（12 帧，整周期）。
	var gpFrames: Array[Image] = []
	for gpI: int in range(12):
		var gpImg: Image = Image.create(720, 720, false, Image.FORMAT_RGB8)
		gpImg.fill(Color(0.09, 0.10, 0.13))
		var gpAng: float = TAU * float(gpI) / 12.0
		for gpR: int in range(60, 240, 4):
			var gpP: Vector2 = Vector2(360.0, 360.0) \
					+ Vector2(cos(gpAng), sin(gpAng)) * float(gpR)
			gpImg.set_pixelv(Vector2i(gpP), Color(0.95, 0.72, 0.29))
		gpFrames.append(gpImg)
	var gpSave: GPIOResult = GPAnimExportIO.gpSaveFrames(gpFDir, gpFrames)
	assert_true(gpSave.gpOk, "the frames persist / 帧写盘成功")
	var gpMp4Path: String = gpDir.path_join("probe_9x16.mp4")
	var gpGifPath: String = gpDir.path_join("probe_1x1.gif")
	var gpMp4: GPIOResult = GPAnimExportIO.gpRunFfmpeg(gpFDir, gpMp4Path)
	assert_true(gpMp4.gpOk, "ffmpeg encodes the MP4 / ffmpeg 编码 MP4 成功")
	assert_true(FileAccess.file_exists(gpMp4Path), "the MP4 exists / MP4 存在")
	var gpGif: GPIOResult = GPAnimExportIO.gpRunGif(gpFDir, gpGifPath)
	assert_true(gpGif.gpOk, "Pillow encodes the GIF / Pillow 编码 GIF 成功")
	assert_true(FileAccess.file_exists(gpGifPath), "the GIF exists / GIF 存在")
	if FileAccess.file_exists(gpMp4Path):
		var gpF: FileAccess = FileAccess.open(gpMp4Path, FileAccess.READ)
		assert_true(gpF.get_length() > 0, "the MP4 is non-empty / MP4 非空")
		# The 0-second bug (user machine, 2026-12-25): a single-frame input yields a 1-frame
		# MP4 that still "exists and is non-empty". The e2e must verify CONTENT — ffprobe
		# counts the frames; 12 synthetic frames in → 12 frames out.
		# 0 秒 bug（用户实机，2026-12-25）：单帧输入产 1 帧 MP4，照样「存在且非空」。
		# e2e 必须核验**内容** —— ffprobe 数帧；进 12 合成帧 → 出 12 帧。
		if OS.execute("which", PackedStringArray(["ffprobe"])) == 0:
			var gpProbe: Array = []
			var gpPc: int = OS.execute("ffprobe", PackedStringArray(["-v", "error",
					"-select_streams", "v:0", "-count_frames",
					"-show_entries", "stream=nb_read_frames", "-of", "csv=p=0",
					ProjectSettings.globalize_path(gpMp4Path)]), gpProbe, true)
			if gpPc == 0 and not gpProbe.is_empty():
				var gpN: int = int(str(gpProbe[0]).strip_edges())
				assert_eq(gpN, 12, "the MP4 carries ALL 12 frames / MP4 完整携带 12 帧")
	_reset_probe(gpDir)


# A headless export (GUT IS headless) degrades to the honest message — NEVER a fake success,
# never a reveal button.
# headless 导出（GUT **就是** headless）降级为如实提示 —— 绝不假成功、绝无直达按钮。
func test_headless_export_degrades_honestly() -> void:
	var gpW: GPCodexAnimExport = GPCodexAnimExport.new()
	add_child_autofree(gpW)
	gpW.gpConfigure({"id": "ga-exp", "match": [{"category": "pump"}]}, false)
	gpW.gpRunExport()
	assert_eq(gpW._gpStatus.text, I18n.gpTr("codex.anim_export_headless"),
			"the honest headless message shows / 如实 headless 提示已显示")
	assert_false(gpW._gpRevealBtn.visible,
			"no reveal without a real export / 无真实导出绝无直达按钮")


# Wrapper states follow the lock (locked hides export + never plays; unlocked shows it).
# 包装面状态随锁态（锁卡隐藏导出且绝不播放；未锁显示导出）。
func test_wrapper_states_follow_the_lock() -> void:
	var gpW: GPCodexAnimExport = GPCodexAnimExport.new()
	add_child_autofree(gpW)
	gpW.gpConfigure({"id": "ga-lock", "match": [{"category": "pump"}]}, true)
	assert_false(gpW._gpExportBtn.visible, "locked hides the export / 锁卡隐藏导出")
	assert_false(gpW._gpPlayer.gpIsPlaying(), "locked never plays / 锁卡绝不播放")
	gpW.gpConfigure({"id": "ga-open", "match": [{"category": "pump"}]}, false)
	assert_true(gpW._gpExportBtn.visible, "unlocked shows the export / 未锁显示导出")
	assert_true(gpW.visible, "the wrapper is visible for a pump card / 泵卡包装面可见")


# Recursive probe cleanup (tests are exempt from the io-boundary rule).
# 递归清理探针目录（测试豁免 io 边界规则）。
func _reset_probe(gpDir: String) -> void:
	var gpAbs: String = ProjectSettings.globalize_path(gpDir)
	var gpWalk: DirAccess = DirAccess.open(gpAbs)
	if gpWalk == null:
		return
	for gpF in gpWalk.get_files():
		gpWalk.remove(str(gpF))
	for gpD in gpWalk.get_directories():
		_reset_probe(gpDir.path_join(str(gpD)))
	var gpParent: DirAccess = DirAccess.open(gpAbs.get_base_dir())
	if gpParent != null:
		gpParent.remove(gpAbs.get_file())
