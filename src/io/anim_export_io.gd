class_name GPAnimExportIO
extends RefCounted
# Copyright © 2026 Jonson Wang
# The io-layer export service for the working-principle animation (ADR-55 batch 4B, spec
# §6B.1-③ + discipline ⑧): the SOLE boundary for file writes (PNG frame sequences) AND process
# execution (ffmpeg → MP4, Pillow via tools/make_anim_gif.py → GIF, Finder reveal). The ui
# orchestrator hands in finished Array[Image] frames and never touches FileAccess/DirAccess or
# OS itself.
# 运转原理动画的 **io 层导出服务**（ADR-55 批次 4B，规格 §6B.1-③ + 纪律⑧）：文件写盘
#（PNG 帧序列）与进程执行（ffmpeg → MP4、Pillow 经 tools/make_anim_gif.py → GIF、
# Finder 直达）的**唯一**边界。ui 编排器只交入成品 Array[Image] 帧，绝不触碰
# FileAccess/DirAccess 或 OS。
#
# Results ride GPIOResult (the io convention). Every failure is HONEST: a missing binary or a
# non-zero exit is a failure, never a fake success (discipline ⑧).
# 结果走 GPIOResult（io 惯例）。一切失败都**诚实**：二进制缺失或非零退出都是失败，绝不假成功（纪律⑧）。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# The GIF encoder script (stdlib + Pillow only, zero network). / GIF 编码脚本（仅标准库 + Pillow，零网络）。
const GP_GIF_SCRIPT: String = "res://tools/make_anim_gif.py"
# External binaries. / 外部二进制。
const GP_FFMPEG_BIN: String = "ffmpeg"
const GP_PY_BIN: String = "python3"
# io-layer failure codes. / io 层失败码。
const GP_ERR_DIR: String = "anim.dir"
const GP_ERR_SAVE: String = "anim.save"
const GP_ERR_BIN: String = "anim.bin_missing"
const GP_ERR_RUN: String = "anim.run"


# Sanitize a card id into a filesystem-safe directory name: keep [A-Za-z0-9_-], replace the
# rest with "_", blank result = "card" (never an empty path segment).
# 把卡 id 清洗为文件系统安全的目录名：保留 [A-Za-z0-9_-]，其余换 "_"，空结果 = "card"（绝不留空路径段）。
static func gpSanitizeId(gpId: String) -> String:
	var gpOut: String = ""
	for gpCh in gpId:
		var gpC: String = str(gpCh)
		if (gpC >= "a" and gpC <= "z") or (gpC >= "A" and gpC <= "Z") \
				or (gpC >= "0" and gpC <= "9") or gpC == "_" or gpC == "-":
			gpOut += gpC
		else:
			gpOut += "_"
	return gpOut if gpOut != "" else "card"


# The zero-padded frame file name (the ffmpeg input glob relies on this exact form).
# 补零帧文件名（ffmpeg 输入 glob 依赖这个精确形态）。
static func gpFrameFileName(gpI: int) -> String:
	return "frame_%04d.png" % gpI


# The ffmpeg argument list (pure): PNG sequence → H.264 MP4, yuv420p for player
# compatibility, faststart for social-platform streaming. The input is the SEQUENCE glob
# "frame_%04d.png" — a single-frame input (frame_0000.png) yields a 1-frame/0-second MP4
# (the real-machine bug the user caught, fixed 2026-12-25). Frames are saved from index 0
# contiguously by gpSaveFrames, so the glob is always complete. Godot-scheme paths (user://)
# are GLOBALIZED for the external process — ffmpeg cannot read res:// or user://.
# ffmpeg 参数表（**纯**）：PNG 序列 → H.264 MP4，yuv420p 保播放器兼容，faststart 利于社交平台
# 流式播放。输入是**序列 glob** "frame_%04d.png" —— 单帧输入（frame_0000.png）只会产出
# 1 帧 / 0 秒 MP4（用户实机抓获的真 bug，2026-12-25 修复）。gpSaveFrames 自 0 起连续命名，
# glob 永远完整。Godot scheme 路径（user://）为外部进程**全局化** —— ffmpeg 读不了 res:// 或 user://。
static func gpFfmpegArgs(gpFramesDir: String, gpOutPath: String) -> PackedStringArray:
	return PackedStringArray(["-y", "-loglevel", "error", "-framerate", "30",
			"-i", ProjectSettings.globalize_path(gpFramesDir).path_join("frame_%04d.png"),
			"-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "20",
			"-movflags", "+faststart", ProjectSettings.globalize_path(gpOutPath)])


# The Pillow GIF argument list (pure): binary + script + frames dir + out path. ALL Godot
# paths are globalized — python cannot read res:// or user:// either.
# Pillow GIF 参数表（**纯**）：二进制 + 脚本 + 帧目录 + 输出路径。**全部** Godot 路径全局化
# —— python 同样读不了 res:// 或 user://。
static func gpGifArgs(gpFramesDir: String, gpOutPath: String) -> PackedStringArray:
	return PackedStringArray([ProjectSettings.globalize_path(GP_GIF_SCRIPT),
			ProjectSettings.globalize_path(gpFramesDir),
			ProjectSettings.globalize_path(gpOutPath)])


# Reset (create or empty) the frames dir: stale frames never leak between export runs.
# 重置（创建或清空）帧目录：旧帧绝不跨导出泄漏。
static func gpResetFramesDir(gpDir: String) -> GPIOResult:
	var gpAbs: String = ProjectSettings.globalize_path(gpDir)
	var gpWalk: DirAccess = DirAccess.open(gpAbs)
	if gpWalk == null:
		if DirAccess.make_dir_recursive_absolute(gpAbs) != OK:
			return GPIOResult.gpFailure(GP_ERR_DIR, "anim.dir_failed", gpDir)
		gpWalk = DirAccess.open(gpAbs)
		if gpWalk == null:
			return GPIOResult.gpFailure(GP_ERR_DIR, "anim.dir_failed", gpDir)
	for gpF in gpWalk.get_files():
		if str(gpF).begins_with("frame_") and str(gpF).ends_with(".png"):
			gpWalk.remove(str(gpF))
	return GPIOResult.gpSuccess()


# Persist the finished frame images (ui hands in Array[Image]; this is the ONLY writer).
# 持久化成品帧图（ui 交入 Array[Image]；本函数是**唯一**写盘者）。
static func gpSaveFrames(gpDir: String, gpFrames: Array[Image]) -> GPIOResult:
	for gpI in range(gpFrames.size()):
		var gpPath: String = gpDir.path_join(gpFrameFileName(gpI))
		var gpErr: Error = (gpFrames[gpI] as Image).save_png(
				ProjectSettings.globalize_path(gpPath))
		if gpErr != OK:
			return GPIOResult.gpFailure(GP_ERR_SAVE, "anim.save_failed",
					"%s (%d)" % [gpPath, gpErr])
	return GPIOResult.gpSuccess()


# Encode MP4 via ffmpeg. Honest: exit code AND the output file are both checked.
# 经 ffmpeg 编码 MP4。诚实：退出码**与**输出文件**都**检查。
static func gpRunFfmpeg(gpFramesDir: String, gpOutPath: String) -> GPIOResult:
	var gpArgs: PackedStringArray = gpFfmpegArgs(gpFramesDir, gpOutPath)
	return _gpRunBin(GP_FFMPEG_BIN, gpArgs, gpOutPath, "anim.ffmpeg_failed")


# Encode GIF via the Pillow script. / 经 Pillow 脚本编码 GIF。
static func gpRunGif(gpFramesDir: String, gpOutPath: String) -> GPIOResult:
	if not FileAccess.file_exists(GP_GIF_SCRIPT):
		return GPIOResult.gpFailure(GP_ERR_BIN, "anim.bin_missing", GP_GIF_SCRIPT)
	var gpArgs: PackedStringArray = gpGifArgs(gpFramesDir, gpOutPath)
	return _gpRunBin(GP_PY_BIN, gpArgs, gpOutPath, "anim.gif_failed")


# Reveal a path in the platform file manager (macOS Finder). / 在平台文件管理器（macOS Finder）直达路径。
static func gpRevealInFileManager(gpPath: String) -> GPIOResult:
	var gpAbs: String = ProjectSettings.globalize_path(gpPath)
	if OS.get_name() != "macOS":
		return GPIOResult.gpFailure(GP_ERR_RUN, "anim.reveal_failed", gpAbs)
	OS.execute("open", PackedStringArray(["-R", gpAbs]))
	return GPIOResult.gpSuccess()


# Shared honest binary runner: run, require exit 0 AND a non-empty output file.
# 共享的诚实二进制执行器：执行，要求退出码 0 **且**输出文件非空。
static func _gpRunBin(gpBin: String, gpArgs: PackedStringArray, gpOutPath: String,
		gpFailKey: String) -> GPIOResult:
	var gpOut: Array = []
	var gpCode: int = OS.execute(gpBin, gpArgs, gpOut, true)
	if gpCode != 0:
		return GPIOResult.gpFailure(GP_ERR_BIN if gpCode == -1 else GP_ERR_RUN,
				"anim.bin_missing" if gpCode == -1 else gpFailKey,
				"%s → %d" % [gpBin, gpCode])
	if not FileAccess.file_exists(gpOutPath):
		return GPIOResult.gpFailure(GP_ERR_RUN, gpFailKey, gpOutPath)
	return GPIOResult.gpSuccessWith(gpOutPath)
