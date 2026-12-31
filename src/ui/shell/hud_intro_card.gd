class_name GPHudIntroCard
extends CenterContainer
# Copyright © 2026 Jonson Wang
# The HUD first-run intro card (2026-12-29, W20 轨道2): a brand-new project opens on an
# EMPTY canvas — unlike an RPG there is no character or map to hook the eye, so the 3A
# shell needs a one-time "what do I do" card. The Minecraft answer is progressive
# discovery (punch a tree first); ours is the same idea in three steps: open the bag →
# place a symbol → connect and review. Dismissal is persisted in Settings.gpHudUi
# ("intro_seen"), so it never nags again; any real entry action (library / bag / palette)
# dismisses it too — acting IS the tutorial.
# HUD 首跑引导卡（2026-12-29，W20 轨道2）：新项目打开是一张**空画布** —— 不像 RPG 有
# 角色和地图先抓住视线，3A 外壳需要一张一次性的「该做什么」卡。我的世界的答案是渐进式
# 发现（先撸一棵树）；我们用三步走同一思路：打开背包 → 放置图元 → 连线校审。关闭状态
# 持久化于 Settings.gpHudUi（"intro_seen"），绝不重复打扰；任何真实入口动作
#（图元库 / 背包 / 命令面板）同样将其关闭 —— 行动本身就是教程。
#
# ADR-47: new feature → new file. CenterContainer gives free centering at any window size
# (the manual-preset trap from the corner chips does not apply — CenterContainer re-centers
# on its own sort).
# ADR-47：新功能落新文件。CenterContainer 在任意窗口尺寸下自动居中（角簇遇到的手工预设
# 陷阱在此不适用 —— CenterContainer 自己的重排就会重新居中）。
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# The user pressed 开始 (or otherwise dismissed via the card itself).
# 用户按下「开始」（或经卡片自身其它方式关闭）。
signal gpStartPressed

# The user chose the INTERACTIVE tutorial (stage 1 MVP, design §3 entry).
# 用户选择了交互式教程（阶段1 MVP，方案 §3 入口）。
signal gpTutorialPressed

# The card panel (kept so the coordinator can dim/hide it).
# 卡片面板（供协调者隐藏）。
var _gpPanel: PanelContainer = null


func _ready() -> void:
	# FULL-RECT modal-lite: clicks outside the card are swallowed so the first-run state
	# is never silently ignored.
	# 全幅「轻模态」：卡片外的点击被吞掉，首跑状态不会被无声忽略。
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_gpBuild()


# Build the card once. / 一次性构建卡片。
func _gpBuild() -> void:
	_gpPanel = PanelContainer.new()
	var gpSb: StyleBoxFlat = StyleBoxFlat.new()
	var gpBg: Color = GPChromeStyle.GP_DOCK_BG
	gpSb.bg_color = Color(gpBg.r, gpBg.g, gpBg.b, 0.97)
	gpSb.border_color = GPChromeStyle.GP_BORDER
	gpSb.set_border_width_all(1)
	gpSb.set_corner_radius_all(10)
	gpSb.set_content_margin_all(22.0)
	gpSb.content_margin_left = 28.0
	gpSb.content_margin_right = 28.0
	_gpPanel.add_theme_stylebox_override("panel", gpSb)
	add_child(_gpPanel)
	var gpBox: VBoxContainer = VBoxContainer.new()
	gpBox.add_theme_constant_override("separation", 10)
	_gpPanel.add_child(gpBox)
	var gpTitle: Label = Label.new()
	gpTitle.text = I18n.gpTr("hud.intro_title")
	gpTitle.add_theme_font_size_override("font_size", 18)
	gpTitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gpBox.add_child(gpTitle)
	var gpBody: Label = Label.new()
	gpBody.text = I18n.gpTr("hud.intro_body")
	gpBody.add_theme_font_size_override("font_size", 13)
	gpBody.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gpBody.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	gpBody.custom_minimum_size = Vector2(360.0, 0.0)
	gpBox.add_child(gpBody)
	# Entry duality (design §3): the tutorial is the PRIMARY path; plain drawing is the
	# opt-out. / 入口二选一（方案 §3）：教程为**主**路径；直接绘制为选择退出。
	var gpTut: Button = Button.new()
	gpTut.text = I18n.gpTr("hud.intro_tutorial")
	gpTut.custom_minimum_size = Vector2(120.0, 32.0)
	gpTut.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	gpTut.pressed.connect(func() -> void: gpTutorialPressed.emit())
	gpBox.add_child(gpTut)
	var gpBtn: Button = Button.new()
	gpBtn.text = I18n.gpTr("hud.intro_start")
	gpBtn.custom_minimum_size = Vector2(120.0, 32.0)
	gpBtn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	gpBtn.pressed.connect(func() -> void: gpStartPressed.emit())
	gpBox.add_child(gpBtn)
	# Language toggle (2026-12-31): caption is INTENTIONALLY shown in the TARGET language
	# ("English" while running zh) — standard UX, so no i18n key. Switching goes through
	# I18n.gpSetLocale → gpLocaleChanged re-translates the whole shell, and the choice is
	# persisted so the first-launch browser-language probe never overrides it.
	# 语言切换（2026-12-31）：按钮文案**刻意**用目标语言显示（中文环境显示 "English"）——
	# 标准做法，故不设 i18n 键。切换经 I18n.gpSetLocale → gpLocaleChanged 令整个外壳重翻，
	# 选择即持久化，首启浏览器语言探针此后不再覆盖。
	var gpLang: Button = Button.new()
	gpLang.flat = true
	gpLang.custom_minimum_size = Vector2(120.0, 24.0)
	gpLang.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	gpLang.pressed.connect(_gpToggleLocale)
	gpBox.add_child(gpLang)
	I18n.gpLocaleChanged.connect(_gpRefreshTexts)


# Toggle zh/en, persist the choice, and let gpLocaleChanged re-translate everything.
# 切换中英并持久化，由 gpLocaleChanged 驱动全界面重翻。
func _gpToggleLocale() -> void:
	var gpNext: String = "en" if I18n.gpLocale == "zh" else "zh"
	Settings.gpLocale = gpNext
	Settings.gpSave()
	I18n.gpSetLocale(gpNext)


# Refresh the five texts on locale change. / 语言切换时刷新五段文本。
func _gpRefreshTexts(_gpLocale: String) -> void:
	var gpBox: VBoxContainer = _gpPanel.get_child(0) as VBoxContainer
	(gpBox.get_child(0) as Label).text = I18n.gpTr("hud.intro_title")
	(gpBox.get_child(1) as Label).text = I18n.gpTr("hud.intro_body")
	(gpBox.get_child(2) as Button).text = I18n.gpTr("hud.intro_tutorial")
	(gpBox.get_child(3) as Button).text = I18n.gpTr("hud.intro_start")
	(gpBox.get_child(4) as Button).text = "English" if I18n.gpLocale == "zh" else "中文"
