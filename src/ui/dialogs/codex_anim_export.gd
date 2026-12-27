class_name GPCodexAnimExport
extends VBoxContainer
# Copyright © 2026 Jonson Wang
# The ONE-CLICK working-principle export surface (ADR-55 batch 4B, spec §6B.1-③ as amended by
# the user 2026-12-25: no directory chooser — one press produces BOTH files into the trusted
# default path). Owns: the player (4A) + the export button + the honest status + the Finder
# reveal. The pipeline: SubViewport offscreen replay of the composed social card (bilingual
# title + identity line + archetype animation + brand bar/watermark) → PNG frames → GPAnimExportIO
# (the io boundary: writes frames, runs ffmpeg → MP4 9:16, runs Pillow → GIF 1:1).
# **一键**运转原理导出面（ADR-55 批次 4B，规格 §6B.1-③ 经用户 2026-12-25 修订：不走目录
# 选择 —— 一次点击把**两个**文件产出到受信默认路径）。持有：播放器（4A）+ 导出按钮 +
# 诚实状态 + Finder 直达。管线：合成传播卡（双语标题 + 身份行 + 原型动画 + 品牌条/水印）
# 的 SubViewport 离屏重放 → PNG 帧 → GPAnimExportIO（io 边界：写帧、跑 ffmpeg → MP4 9:16、
# 跑 Pillow → GIF 1:1）。
#
# Honesty (discipline ⑧): headless (no renderer) degrades to an honest message — never a fake
# success; ffmpeg/Pillow failures surface verbatim. The default path lives INSIDE the trusted
# user:// area so one click never hits a sandbox wall.
# 诚实（纪律⑧）：headless（无渲染器）降级为如实提示 —— 绝不假成功；ffmpeg/Pillow 失败原样
# 透出。默认路径在受信 user:// 区内，一键永不撞沙箱墙。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# Pinned export spec (gate-frozen). / 钉死的导出规格（门禁冻结）。
const GP_FRAMES: int = 60
const GP_FPS: int = 30
const GP_MP4_SIZE: Vector2i = Vector2i(1080, 1920)
const GP_GIF_SIZE: Vector2i = Vector2i(720, 720)
# Trusted default export root (one-click: no chooser). / 受信默认导出根（一键：无选择器）。
const GP_BASE_DIR: String = "user://export/anim"

# Brand line + watermark (the social-card identity; g-pid.com is the funnel landing).
# 品牌行 + 水印（传播卡身份；g-pid.com 是引流漏斗落点）。
const GP_BRAND: String = "G-PID · g-pid.com"
const GP_WATERMARK: String = "G-PID"

var _gpPlayer: GPCodexAnimView = GPCodexAnimView.new()
var _gpExportBtn: Button = Button.new()
var _gpStatus: Label = Label.new()
var _gpRevealBtn: Button = Button.new()
var _gpRevealPath: String = ""
var _gpCard: Dictionary = {}
var _gpBusy: bool = false


func _init() -> void:
	add_theme_constant_override("separation", 4)
	add_child(_gpPlayer)
	var gpRow: HBoxContainer = HBoxContainer.new()
	gpRow.add_theme_constant_override("separation", 8)
	add_child(gpRow)
	_gpExportBtn.text = I18n.gpTr("codex.anim_export")
	_gpExportBtn.focus_mode = Control.FOCUS_NONE
	_gpExportBtn.disabled = true
	gpRow.add_child(_gpExportBtn)
	_gpRevealBtn.text = I18n.gpTr("codex.anim_export_reveal")
	_gpRevealBtn.focus_mode = Control.FOCUS_NONE
	_gpRevealBtn.visible = false
	gpRow.add_child(_gpRevealBtn)
	_gpStatus.modulate = Color(0.62, 0.62, 0.68)
	_gpStatus.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_gpStatus.custom_minimum_size = Vector2(0.0, 0.0)
	add_child(_gpStatus)
	_gpExportBtn.pressed.connect(gpRunExport)
	_gpRevealBtn.pressed.connect(_gpOnReveal)


# True when this environment cannot render (the honest-degrade probe; gate-frozen semantics:
# headless gates return true, the user's real window returns false).
# 本环境无法渲染时为真（诚实降级探针；门禁冻结语义：headless 门禁返回 true，用户真实窗口返回 false）。
static func gpIsHeadless() -> bool:
	return DisplayServer.get_name() == "headless"


# Configure for a card (the single entry the codex selection handler calls): the player rides
# the 4A discipline (locked NEVER plays), and the export row exists ONLY for unlocked cards
# with a registered archetype (no fake button for something that cannot render).
# 为一张卡配置（图鉴选中处理调用的**唯一**入口）：播放器随 4A 纪律（锁卡**绝不**播放），
# 导出行**仅**对持有已注册原型的未锁卡存在（渲染不了的东西绝不放假按钮）。
func gpConfigure(gpCard: Dictionary, gpLocked: bool) -> void:
	_gpCard = gpCard
	_gpStatus.text = ""
	_gpRevealBtn.visible = false
	_gpRevealPath = ""
	var gpArch: String = GPCodexAnimArchetypes.gpArchetypeForCard(gpCard)
	_gpPlayer.gpConfigure(gpCard)
	_gpPlayer.gpSetPlaying(not gpLocked and gpArch != "")
	_gpExportBtn.visible = not gpLocked and gpArch != ""
	_gpExportBtn.disabled = _gpBusy


# The one-click export (async): headless degrades honestly; a real window composes both card
# layouts, captures GP_FRAMES frames each, and hands everything to the io service.
# 一键导出（async）：headless 如实降级；真实窗口合成两种版式、各捕获 GP_FRAMES 帧、
# 全部交 io 服务。
func gpRunExport() -> void:
	if _gpBusy:
		return
	if gpIsHeadless():
		_gpStatus.text = I18n.gpTr("codex.anim_export_headless")
		return
	var gpArch: String = GPCodexAnimArchetypes.gpArchetypeForCard(_gpCard)
	if gpArch == "":
		_gpStatus.text = I18n.gpTr("codex.anim_export_fail")
		return
	_gpBusy = true
	_gpExportBtn.disabled = true
	_gpStatus.text = I18n.gpTr("codex.anim_export_running")
	# Let the status paint BEFORE the blocking encode begins. / 在阻塞编码开始**前**让状态先画出来。
	await get_tree().process_frame
	var gpId: String = GPAnimExportIO.gpSanitizeId(str(_gpCard.get("id", "card")))
	var gpDir: String = "%s/%s" % [GP_BASE_DIR, gpId]
	var gpLang: String = I18n.gpLocale
	# Per-template frame dirs: same file names must NEVER overwrite each other across the
	# two templates (the MP4 must encode the VERTICAL frames, the GIF the square ones).
	# 每版式独立帧目录：同名的帧**绝不**跨版式互相覆盖（MP4 编**竖版**帧，GIF 编方版帧）。
	var gpFrames916: Array[Image] = await _gpCapture(_gpCard, gpLang, true)
	if gpFrames916.is_empty():
		return
	var gpFrames11: Array[Image] = await _gpCapture(_gpCard, gpLang, false)
	if gpFrames11.is_empty():
		return
	var gpDir916: String = gpDir.path_join("frames_916")
	var gpDir11: String = gpDir.path_join("frames_11")
	var gpMp4Path: String = gpDir.path_join("%s_9x16.mp4" % gpId)
	var gpGifPath: String = gpDir.path_join("%s_1x1.gif" % gpId)
	for gpStep: Array in [
			[gpDir916, gpFrames916, true], [gpDir11, gpFrames11, false]]:
		var gpFDir: String = gpStep[0] as String
		var gpRes: GPIOResult = GPAnimExportIO.gpResetFramesDir(gpFDir)
		if not gpRes.gpOk:
			_gpFail(gpRes.gpDetail)
			return
		var gpSave: GPIOResult = GPAnimExportIO.gpSaveFrames(gpFDir, gpStep[1] as Array[Image])
		if not gpSave.gpOk:
			_gpFail(gpSave.gpDetail)
			return
	var gpMp4: GPIOResult = GPAnimExportIO.gpRunFfmpeg(gpDir916, gpMp4Path)
	if not gpMp4.gpOk:
		_gpFail(gpMp4.gpDetail)
		return
	var gpGif: GPIOResult = GPAnimExportIO.gpRunGif(gpDir11, gpGifPath)
	if not gpGif.gpOk:
		_gpFail(gpGif.gpDetail)
		return
	_gpBusy = false
	_gpExportBtn.disabled = false
	_gpRevealPath = gpDir
	_gpRevealBtn.visible = true
	_gpStatus.text = I18n.gpTr("codex.anim_export_done") % gpDir


func _gpFail(gpDetail: String) -> void:
	_gpBusy = false
	_gpExportBtn.disabled = false
	_gpStatus.text = "%s %s" % [I18n.gpTr("codex.anim_export_fail"), gpDetail]


# One Finder hop to the exported files. / 一跳 Finder 直达导出文件。
func _gpOnReveal() -> void:
	if _gpRevealPath != "":
		GPAnimExportIO.gpRevealInFileManager(_gpRevealPath)


# Compose the social card in a SubViewport and capture GP_FRAMES frames at the template size.
# gpWide = 9:16 vertical template; otherwise the 1:1 square (GIF). The SAME player draws —
# pinned phases drive it (same-source iron law).
# 在 SubViewport 中合成传播卡并按版式尺寸捕获 GP_FRAMES 帧。gpWide = 9:16 竖版；否则
# 1:1 方版（GIF）。**同一个**播放器绘制 —— 钉相驱动（同源铁律）。
func _gpCapture(gpCard: Dictionary, gpLang: String, gpWide: bool) -> Array[Image]:
	var gpSize: Vector2i = GP_MP4_SIZE if gpWide else GP_GIF_SIZE
	var gpVp: SubViewport = SubViewport.new()
	gpVp.size = Vector2i(gpSize)
	gpVp.transparent_bg = false
	gpVp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(gpVp)
	var gpRoot: Control = Control.new()
	gpRoot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gpVp.add_child(gpRoot)
	var gpBg: ColorRect = ColorRect.new()
	gpBg.color = Color(0.09, 0.10, 0.13)
	gpBg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gpRoot.add_child(gpBg)
	var gpV: VBoxContainer = VBoxContainer.new()
	gpV.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gpV.add_theme_constant_override("separation", 12)
	gpRoot.add_child(gpV)
	var gpPad: Control = Control.new()
	gpPad.custom_minimum_size = Vector2(0.0, gpSize.y * (0.08 if gpWide else 0.06))
	gpV.add_child(gpPad)
	var gpTitle: Label = Label.new()
	gpTitle.text = GPKnowledgePack.gpText(gpCard.get("title", {}) as Dictionary, gpLang)
	gpTitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gpTitle.add_theme_font_size_override("font_size", int(gpSize.y * (0.052 if gpWide else 0.082)))
	gpV.add_child(gpTitle)
	var gpIdent: Label = Label.new()
	gpIdent.text = "%s %s · %s" % [GPKnowledgeCodex.gpTierGem(str(gpCard.get("tier", ""))),
			GPKnowledgeCodex.gpTierLabel(str(gpCard.get("tier", ""))),
			GPKnowledgeCodex.gpStars(gpCard)]
	gpIdent.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gpIdent.modulate = Color(0.62, 0.62, 0.68)
	gpIdent.add_theme_font_size_override("font_size", int(gpSize.y * 0.028))
	gpV.add_child(gpIdent)
	var gpCenter: CenterContainer = CenterContainer.new()
	gpCenter.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gpV.add_child(gpCenter)
	# The SAME player (4A) draws under pinned phases — one animation implementation, two
	# consumers (in-app play + export). / **同一个**播放器（4A）在钉相下绘制 —— 一处动画实现、两个消费端（应用内播放 + 导出）。
	var gpDrawer: GPCodexAnimView = GPCodexAnimView.new()
	gpDrawer.custom_minimum_size = Vector2(gpSize.x * 0.72, gpSize.x * 0.72)
	gpDrawer.gpConfigure(gpCard)
	gpCenter.add_child(gpDrawer)
	var gpBrand: Label = Label.new()
	gpBrand.text = GP_BRAND
	gpBrand.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gpBrand.add_theme_font_size_override("font_size", int(gpSize.y * 0.03))
	gpV.add_child(gpBrand)
	var gpPad2: Control = Control.new()
	gpPad2.custom_minimum_size = Vector2(0.0, gpSize.y * 0.04)
	gpV.add_child(gpPad2)
	var gpMark: Label = Label.new()
	gpMark.text = GP_WATERMARK
	gpMark.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	gpMark.modulate = Color(1.0, 1.0, 1.0, 0.18)
	gpMark.add_theme_font_size_override("font_size", int(gpSize.y * 0.022))
	gpV.add_child(gpMark)
	var gpSpeed: float = GPCodexAnimArchetypes.gpSpeedForCard(gpCard)
	var gpFrames: Array[Image] = []
	for gpI: int in range(GP_FRAMES):
		gpDrawer.gpPinPhase(GPCodexAnimArchetypes.gpPhaseAt(float(gpI) / float(GP_FPS), gpSpeed))
		await RenderingServer.frame_post_draw
		gpFrames.append(gpVp.get_texture().get_image())
	gpVp.queue_free()
	return gpFrames
