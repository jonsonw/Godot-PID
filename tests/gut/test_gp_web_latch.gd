# GUT: Web font latch (2027-01-01 tofu round 2 pin). The web font fix must latch the
# shared CJK theme onto EVERY Window and every top-level Control (parent not a Control)
# entering the tree — post-boot screens and dialogs were exactly what the old one-shot
# fix missed. Tree semantics are needed here, hence GUT (door 2 has no tree).
# GUT：Web 字体进树闸（2027-01-01 豆腐第二轮钉）。Web 字体修复必须把共享中文主题挂到
# 凡进树的 Window 与「父节点非 Control」的顶层 Control——开机后才构建的界面与弹窗正是
# 旧一次性修复漏掉的部分。本钉需要树语义，故落 GUT（门 2 无树）。
extends GutTest

const GP_ZH_CHAR: int = 0x4F60  # '你' — the glyph whose absence caused web tofu / 缺失即豆腐的字形


# A Window entering the tree gets the shared theme, and a Label inside it resolves the
# bundled CJK font through it.
# 进树的 Window 挂共享主题，其内 Label 经它解析到内置中文字体。
func test_window_latch_resolves_cjk_font() -> void:
	var gpS: Node = get_node("/root/Settings")
	var gpWin: AcceptDialog = autofree(AcceptDialog.new())
	gpWin.visible = false
	var gpLabel: Label = autofree(Label.new())
	gpLabel.text = "你好"
	gpWin.add_child(gpLabel)
	add_child(gpWin)
	# The window had no theme of its own before latching / 挂闸前窗口无自有主题。
	assert_true(gpWin.theme == null, "弹窗初始不应有主题")
	gpS._gpWebLatchNode(gpWin)
	var gpShared: Theme = gpS._gpWebSharedTheme()
	assert_true(gpWin.theme == gpShared, "进树 Window 应挂上共享主题")
	var gpFont: Font = gpLabel.get_theme_font("font")
	assert_true(gpFont != null, "Label 应解析到字体项")
	assert_true(gpFont.has_char(GP_ZH_CHAR), "解析到的字体必须含中文字形")


# A top-level Control (parent NOT a Control) gets the theme; a nested Control under a
# themed Control inherits by propagation and must NOT be re-latched; an existing theme
# is never overridden.
# 顶层 Control（父非 Control）挂主题；带主题 Control 之下的嵌套控件走传播、不得重复挂；
# 自有主题永不被覆盖。
func test_control_latch_predicate() -> void:
	var gpS: Node = get_node("/root/Settings")
	var gpShell: Control = autofree(Control.new())
	add_child(gpShell)
	gpS._gpWebLatchNode(gpShell)
	assert_true(gpShell.theme == gpS._gpWebSharedTheme(), "父非 Control 的顶层 Control 应挂共享主题")
	var gpNested: Control = autofree(Control.new())
	gpShell.add_child(gpNested)
	gpS._gpWebLatchNode(gpNested)
	assert_true(gpNested.theme == null, "嵌套 Control 应走传播继承，不得重复挂")
	var gpCustom: Control = autofree(Control.new())
	var gpOwn: Theme = Theme.new()
	gpCustom.theme = gpOwn
	add_child(gpCustom)
	gpS._gpWebLatchNode(gpCustom)
	assert_true(gpCustom.theme == gpOwn, "自有主题不得被闸覆盖")


# Late-added nodes are caught by the node_added wiring, mirroring _gpWebFontFix's
# connect — a dialog built long after boot still gets latched.
# 迟到节点由 node_added 接线捕获（与 _gpWebFontFix 的连接方式一致）——开机很久之后
# 才构建的弹窗仍被挂闸。
func test_node_added_wiring_catches_late_dialog() -> void:
	var gpS: Node = get_node("/root/Settings")
	get_tree().node_added.connect(gpS._gpWebLatchNode)
	var gpLate: AcceptDialog = autofree(AcceptDialog.new())
	gpLate.visible = false
	add_child(gpLate)
	assert_true(gpLate.theme == gpS._gpWebSharedTheme(), "node_added 应捕获迟到弹窗")
	get_tree().node_added.disconnect(gpS._gpWebLatchNode)


# The shared theme is a cached singleton (a fresh load() fallback must not be rebuilt
# per call) and its Label font item carries the bundled CJK glyphs.
# 共享主题是缓存单例（load() 回退新实例时不得逐次重建），其 Label 字体项必须含内置中文字形。
func test_shared_theme_singleton_and_cjk_items() -> void:
	var gpS: Node = get_node("/root/Settings")
	var gpA: Theme = gpS._gpWebSharedTheme()
	var gpB: Theme = gpS._gpWebSharedTheme()
	assert_true(gpA == gpB, "共享主题必须为同一实例（缓存单例）")
	var gpFont: Font = gpA.get_font("font", "Label")
	assert_true(gpFont != null, "共享主题应有 Label 字体项")
	assert_true(gpFont.has_char(GP_ZH_CHAR), "字体项必须含中文字形")
