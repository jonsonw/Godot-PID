extends Node

# Global settings singleton: persists font sizes / families / locale to user://settings.cfg Fonts: desktop resolves from the HOST by family name (SystemFont, zero startup cost; shipping ArialUnicode/Hiragino = 45.6 MB + MIT redistribution risk). WEB has no host fonts → the "builtin" preset (assets/fonts Noto Sans SC, OFL) is forced everywhere (see _gpBuildFont). Coding rule: every variable must declare its type explicitly.
# and applies them to the whole application. 全局设置单例：字号 / 字体 / 语言持久化并全应用。 字体：桌面端按族名向宿主解析（SystemFont，零启动开销；随包 ArialUnicode 等 = 45.6 MB + MIT 再分发风险）。Web 端拿不到宿主字体 → 强制走 "builtin" 内置 Noto Sans SC（OFL，见 _gpBuildFont）。 编码规范：所有变量均显式声明类型。

# Path to the persisted settings file. / 持久化设置文件的路径。
const GP_CONFIG_PATH: String = "user://settings.cfg"

# Font preset registry: key -> { "zh", "en", "res" (bundled file, host-independent) | "names"
# (OS family names tried in order). 字体预设登记表：键 -> { "zh", "en", "res" 内置文件 | "names" 系统族名 }。
const GP_FONT_PRESETS: Dictionary = {
	"system":    { "zh": "系统默认（含中文）", "en": "System (with CJK)",
				   "names": ["PingFang SC", "Microsoft YaHei", "Noto Sans CJK SC", "Source Han Sans SC", "Helvetica Neue", "Arial"] },
	"builtin":   { "zh": "内置 Noto Sans SC（Web）", "en": "Bundled Noto Sans SC (Web)",
				   "res": "res://assets/fonts/NotoSansSC-Regular.otf" },
	"pingfang":  { "zh": "苹方 PingFang SC", "en": "PingFang SC",
				   "names": ["PingFang SC", "Microsoft YaHei", "Noto Sans CJK SC"] },
	"helvetica": { "zh": "Helvetica Neue", "en": "Helvetica Neue",
				   "names": ["Helvetica Neue", "PingFang SC", "Microsoft YaHei"] },
	"arial":     { "zh": "Arial", "en": "Arial",
				   "names": ["Arial", "PingFang SC", "Microsoft YaHei"] },
	"menlo":     { "zh": "Menlo 等宽", "en": "Menlo Mono",
				   "names": ["Menlo", "PingFang SC", "Microsoft YaHei"] },
	"calibri":   { "zh": "Calibri / Arial（标准）", "en": "Calibri / Arial (standard)",
				   "names": ["Calibri", "Arial", "Liberation Sans", "Noto Sans", "PingFang SC", "Microsoft YaHei"] },
}

# Current UI font size. / 当前界面字号。
var gpFontSize: int = 16

# Current locale code. The declared default matches the gpLoad() fallback ("zh") and the I18n default, so there is no "en" window before the saved config is loaded on first boot.
# 当前语言代码。声明默认与 gpLoad() 回退（"zh"）及 I18n 默认一致，避免首启未加载前的窗口期出现 en。
var gpLocale: String = "zh"

# Current UI font preset key. / 当前界面字体预设键。
var gpFontKey: String = "system"

# Current symbol font preset key. / 当前图元字体预设键。
var gpSymbolFontKey: String = "calibri"

# Current symbol font size, in millimetres (world units). Drives canvas label + tag text height at 1:1; the palette / dock labels use gpFontSize (screen px) instead.
# 当前图元字号（毫米 / 世界单位）。驱动画布标签与位号文字高度（1:1 比例）；图元库 / 停靠栏 标签改用 gpFontSize（屏幕像素）。
var gpSymbolFontSize: float = 3.0

# Standard sheet text height (mm) and the threshold above which a stored value can only be a pre-v0.1 SCREEN-pixel size (see the migration in gpLoad()). 3.0 mm matches the DEXPI C01 reference sheet; 6.0 mm is above any plausible sheet text height and below the pixel floor (8).
# 标准图面字高（mm）与「存值只可能是 v0.1 之前的屏幕像素值」的判定阈值（见 gpLoad() 中的迁移）。 3.0mm 对齐 DEXPI C01 参考图；6.0mm 高于任何合理的图面字高，又低于像素时代的下限（8）。
const GP_SYMBOL_FONT_MM_DEFAULT: float = 3.0
const GP_SYMBOL_FONT_MM_MIGRATE_ABOVE: float = 6.0

# When true, a line number on a vertical run is rotated -90° so it reads bottom-to-top (the P&ID convention); when false it stays horizontal and right-aligned to the pipe. This is the GLOBAL default — a per-edge "tag_rotate" attribute, if present, overrides it.
# 为 true 时，竖管上的位号旋转 -90° 以便自下而上阅读（P&ID 惯例）；为 false 时保持水平、 右对齐到管线。这是「全局默认」——若某条边显式带 "tag_rotate" 属性，则该属性优先。
var gpPipeTagRotate: bool = true

# Font size used to draw pipe line numbers. 0 means inherit the symbol font size (gpSymbolFontSize); any positive value overrides it for line numbers only.
# 绘制管线位号的字号。0 表示继承图元字号（gpSymbolFontSize）；正数则仅对位号覆盖。
var gpPipeTagFontSize: int = 0

# When true, both docks snap to their fixed floor widths on every resize so the canvas always absorbs the new width; when false, the docks keep user-dragged widths. The UI font size is
# ALWAYS fixed (never scaled by window size) so text stays crisp. 为 true 时两栏缩放即吸附下限宽 （画布吸收新增宽）；为 false 保留用户拖拽宽。界面字号恒定不随窗口缩放。
var gpAutoScale: bool = true

# When true, edge line weights stay constant in SCREEN pixels across zoom (rendered width = world width / zoom), the "plotting lineweight" mode used by CAD plotters. When false (default), lines thicken as you zoom in, like CAD model space. Either way the screen-space floor (GPEdgeStyle.GP_MIN_PX) protects legibility.
# 为 true 时，连线线宽在缩放中保持「屏幕像素恒定」（渲染宽 = 世界宽 / 缩放），即 CAD 出图线宽模式。为 false（默认）时线随放大变粗，如同 CAD 模型空间。两种模式都受 屏幕空间下限（GPEdgeStyle.GP_MIN_PX）保护可读性。
var gpScreenConstantWidth: bool = false

# View-layer motion (symbol drop pop / update flash / DRC alert pulse). Purely cosmetic: it never touches the document, the command stack or any export, so turning it off can only change what the screen looks like — see GPRenderStyle.gpMotionEnabled.
# 视图层动效（图元落位回弹 / 更新高亮 / DRC 告警脉冲）。纯装饰：绝不触碰文档、命令栈或任何 导出，故关掉它只改变屏幕观感 —— 见 GPRenderStyle.gpMotionEnabled。
var gpMotionEnabled: bool = true

# Draw the background grid? (A9) Persistent, because a reference grid that comes back after every restart is not a preference — it is a decision the user already made.
# 是否绘制背景网格？（A9）持久化：每次重启都自己回来的网格不算偏好，那是用户已经做过的决定。
var gpShowGrid: bool = true

# Show the navigation minimap overlay on the canvas? (W19) Persisted like the grid, but DEFAULT
# OFF: a first release conserves screen estate; the user opts in. 在画布上显示导航小地图？（W19） 与网格一样持久化，但**默认关**：首发保守保留屏幕空间，由用户自行开启。
var gpShowMinimap: bool = false

# HUD mode (track 2): the 3A-style shell is THE DEFAULT; `false` keeps the classic CAD layout for the whole session (assembly-time escape hatch, not a runtime toggle).
# HUD 模式（轨道2）：3A 式外壳为默认；`false` 整会话保留经典布局（装配期逃生舱）。
var gpHudMode: bool = true

# HUD-surface UI state (chip drag offsets, intro-seen flag) — one escape-hatch dictionary owned by HUD chrome; ConfigFile stores nested dictionaries natively. Keys: "chip_bar"/"chip_bl"/"chip_status" → Vector2, "intro_seen" → bool.
# HUD 表面 UI 状态（chip 拖拽偏移、引导已读标记）—— HUD chrome 持有的逃生舱字典；ConfigFile 原生存储嵌套字典。键："chip_bar"/"chip_bl"/"chip_status" → Vector2，"intro_seen" → bool。
var gpHudUi: Dictionary = {}

# Last opened archive: the web-refresh auto-resume key (recorded on every archive open; cleared on a deliberate exit to the manager). / 最后打开的存档：Web 刷新自动续开的键（每次打开存档记录；主动退回管理器时清除）。
var gpLastArchive: String = ""


# Record + persist in one call (open funnel). / 记录并持久化（打开漏斗一次完成）。
func gpTouchLastArchive(gpPath: String) -> void:
	gpLastArchive = gpPath
	gpSave()


# Clear + persist (deliberate exit to the manager = stay in the manager on refresh). / 清除并持久化（主动退回管理器＝刷新后仍停在管理器）。
func gpClearLastArchive() -> void:
	gpLastArchive = ""
	gpSave()

# Backpack favorites / recents (A11). Stored as "a,b,c" because ConfigFile is happiest with plain strings, and the lists are tiny.
# 背包收藏 / 最近（A11）。以 "a,b,c" 存储：ConfigFile 最擅长纯字符串，而这两个列表都很小。
var gpBagFavorites: Array[String] = []

# Recently used symbol ids, most recent first. / 最近使用的图元 id，最新的在前。
var gpBagRecents: Array[String] = []

# Canvas background colour, stored as "rrggbb" (no "#") so ConfigFile stays a plain string. / 画布底色，以 "rrggbb"（不带 #）存储，使 ConfigFile 保持纯字符串。
var gpCanvasBg: String = "212830"

# Palette visibility map: symbol id -> true when the user unticked it from the left palette via a category's gear menu. Persisted so the choice survives restarts.
# 图元库可见性表：符号 id -> true 表示用户经类目齿轮菜单取消勾选。持久化以在重启后保留。
var gpPaletteHidden: Dictionary = {}

# ADR-54 batch C: knowledge codex unlock state — GLOBAL user state, never inside *.pid.json (a document must not carry the reader's own progress; iron rule "documents are facts"). Unlocked card ids (set semantics) and ids not yet SEEN in the codex (drives the red-dot badge). Stored as JSON strings: card ids are author-defined and may contain commas.
# ADR-54 批次 C：知识图鉴解锁状态 —— **全局用户状态**，绝不进 *.pid.json（文档是事实， 不携带读者自己的进度）。已解锁卡 id（集合语义）与尚未在图鉴中看过的 id（驱动红点徽标）。 以 JSON 串存储：卡 id 由作者定义，可能含逗号。
var gpUnlockedCards: Array[String] = []
var gpCodexUnseen: Array[String] = []

# Multi-view LAYOUT MODE (ADR-44 D5, W13-S6): 1 = single, 2 = side-by-side, 3 = one large + two small, 4 = 2x2. Only the MODE is a preference; the pane<->sheet bindings are session state and NEVER reach the disk — a layout is how you LOOK at a document, not the document (iron rule 74). Sanitized on load against GPPaneLayout's own validity check.
# 多视图**布局模式**（ADR-44 D5，W13-S6）：1 = 单窗、2 = 左右二分、3 = 一大两小、4 = 2×2。 只有**模式**算偏好；窗格与图纸的绑定是会话状态、绝不落盘 —— 布局是「怎么看文档」， 不是文档本身（铁律 74）。载入时按 GPPaneLayout 自身的合法性检查净化。
var gpLayoutMode: int = 1

# Cached symbol font so the canvas can read it cheaply each frame. / 缓存的图元字体，供画布逐帧廉价读取。
var gpSymbolFont: Font = null

# Emitted when the symbol font or its size changes, so the canvas redraws. / 图元字体或字号变化时发出，供画布重绘。
signal gpSymbolStyleChanged

# Emitted when the pipe line-number style (rotation / font size) changes, so the canvas redraws the line numbers. / 管线位号样式（旋转/字号）变化时发出，供画布重绘位号。
signal gpPipeTagStyleChanged

# Emitted when the UI font or its size changes, so the toolbar and other dynamic controls can re-apply explicit font size overrides.
# 界面字体或字号变化时发出，供工具栏及其他动态控件重新应用显式字号覆盖。
signal gpUIFontChanged

# Emitted when the motion preference flips, so every canvas rebuilds its render-style snapshot and re-pushes it (which also kills any tween still running on a symbol).
# 动效偏好翻转时发出，使每个画布重建渲染样式快照并重新推入（同时会停掉图元上仍在跑的补间）。
signal gpMotionChanged

# Emitted when a canvas APPEARANCE preference changes (grid visibility / background colour), so every canvas repaints with the new values. Separate from gpMotionChanged because motion is a render-style snapshot concern while these two are canvas-owned fields.
# 画布**外观**偏好（网格可见性 / 底色）变化时发出，使每个画布用新值重绘。与 gpMotionChanged 分开： 动效属渲染样式快照，而这两项是画布自有字段。
signal gpCanvasStyleChanged


# Register this autoload as the source of the UI font for the inner layers (GPFontSeam, ADR-10). Installed in `_init`, NOT `_ready`, for the same measured reason as GPLocalizer: a headless `--script` run reaches its own `_initialize()` before autoload `_ready` cascades, so a `_ready` install would leave the frame un-fonted for the whole test run. The resolver is deliberately LATE-BOUND: it reads gpFontKey on every call, so switching the preset needs no reinstall. It returns Settings' cached instance (one per key, owned for the process lifetime), which is what keeps a recorded frame draw command valid to the end of the frame. It is installed as a MEMBER-FUNCTION Callable, never a lambda: a lambda stored in another script's static variable aborts the engine at exit (Godot #102569 — the lambda's UpdatableFuncPtr is freed with its parent script before the static cleanup runs, then locked again → recursive_mutex EINVAL → SIGABRT → macOS "unexpectedly quit" dialog on every run). Member callables ride a different implementation without the func-ptr and are safe.
# 该解析器刻意**延迟求值**：每次调用才读 gpFontKey，故切换预设无需重装本缝。它返回 Settings 缓存的实例（每键一个、进程级持有），这正是「已记录的图框绘制命令活到帧末」的前提。 它以**成员函数 Callable** 装入，绝不用 lambda：lambda 存进另一脚本的静态变量会让引擎在 退出时 abort（Godot #102569 —— lambda 的 UpdatableFuncPtr 随父脚本先亡，静态清理阶段再次 析构并加锁 → recursive_mutex EINVAL → SIGABRT → 每次运行都弹 macOS「意外退出」）。 成员 Callable 走另一条不含函数指针的实现，安全。
func _init() -> void:
	GPFontSeam.gpSetUiFontResolver(gpResolveUiFont)


# Late-bound UI-font resolver for GPFontSeam; see _init for why this is a member function. / GPFontSeam 的延迟求值 UI 字体解析器；为何用成员函数见 _init 注释。
func gpResolveUiFont() -> Font:
	return gpLoadFont(gpFontKey)


# Load settings from disk and apply them. / 从磁盘加载设置并应用。
func _ready() -> void:
	# Web: restore the mirrored user:// files FIRST — settings.cfg is among them and must
	# exist before gpLoad reads it (Godot web syncs IDBFS only at a graceful quit, so a
	# refresh would otherwise wipe every write; probe-pinned, see GPWebMirror).
	# Web：**先**恢复镜像的 user:// 文件 —— settings.cfg 也在其中，必须在 gpLoad 读取前
	# 落盘（Godot Web 仅在优雅退出时同步 IDBFS，否则刷新会清掉所有写入；模板探针实锤，
	# 见 GPWebMirror）。
	var gpRestored: int = GPWebMirror.gpRestoreAll()
	if gpRestored > 0:
		print("[G-PID] web mirror restored ", gpRestored, " file(s)")
	gpLoad()
	# Web: repoint the engine fallback font (unstyled Controls share it; the Latin-only built-in caused web tofu) at the bundled CJK font, then attach the shared theme to the scene's top Controls (the plain-Node scene root blocks Window→Control propagation — see _gpWebFontFix).
	# Web：兜底字体指向内置中文字体（无样式控件共用它），并把共享主题挂到场景顶层 Control （普通 Node 场景根阻断 Window→Control 传播——见 _gpWebFontFix）。
	if OS.has_feature("web"):
		ThemeDB.fallback_font = gpLoadFont("builtin")
		_gpWebFontFix.call_deferred()
	# Persist a one-time migration immediately: the corrected value is what the user sees and
	# what survives the next launch (mm migration note in gpLoad()). 修正值即用户所见与所载。
	if has_meta("gpSymbolFontMigrated"):
		remove_meta("gpSymbolFontMigrated")
		gpSave()
	gpApply()


# Build a Font resource from a preset key. Always returns a usable Font (falls back to the "system" preset if the key is unknown). ⚠️ THE CACHE IS NOT AN OPTIMISATION, IT IS A CORRECTNESS CONTRACT (2026-10-16). This used to build a FRESH SystemFont on every call, and GPFrameView fetched its font INSIDE _draw, holding it only in a local. The recorded canvas commands survive until the END of the frame, but the local died the moment the draw function returned — so at render time the glyphs belonged to a FREED font: every title-block letter and zone numeral painted as a SOLID BAR (a glyph quad sampling a dead texture). Views that kept their own reference (gpTheme / gpSymbolFont below) always rendered fine, which is why only the frame was hit. One instance per key, owned by this autoload (which lives forever), keeps every recorded command valid.
# 按预设键构造 Font 资源，始终返回可用字体（键未知时回退到 system 预设）。 ⚠️ 这份缓存不是优化，是**正确性契约**（2026-10-16）。此前每次调用都新建 SystemFont，而 GPFrameView 在 _draw **内部**取字体、只存在局部变量里。画布命令要活到**帧末**才真正渲染， 而局部变量在绘制函数返回的瞬间就死了 —— 于是渲染时字形属于一个**已释放**的字体：图签的每个 字母、坐标带的每个数字都画成**实心条**（字形四边形采样了已死的纹理）。自带引用的视图 （下方的 gpTheme / gpSymbolFont）始终正常，这正是只有图框中招的原因。每个键一个实例、由 本 autoload（永生）持有，让每条已记录的命令保持有效。
var _gpFontCache: Dictionary = {}

func gpLoadFont(p_gpKey: String) -> Font:
	var gpKey: String = _gpSanitizeFontKey(p_gpKey)
	if _gpFontCache.has(gpKey):
		return _gpFontCache[gpKey] as Font
	var gpFont: Font = _gpBuildFont(gpKey)
	_gpFontCache[gpKey] = gpFont
	return gpFont

func _gpBuildFont(p_gpKey: String) -> Font:
	# Web: SystemFont never resolves (no host fonts) → force the bundled CJK font via cache. Web 拿不到宿主字体 → 经缓存强制内置中文字体。
	if OS.has_feature("web") and p_gpKey != "builtin":
		return gpLoadFont("builtin")
	var gpSpec: Dictionary = GP_FONT_PRESETS.get(p_gpKey, GP_FONT_PRESETS["system"])
	# 1) Bundled font file: host-independent, always available. / 1) 内置字体文件：不依赖宿主，始终可用。
	if gpSpec.has("res") and str(gpSpec["res"]) != "":
		var gpRes: Resource = load(gpSpec["res"])
		if gpRes is FontFile:
			return gpRes as FontFile
		# Not imported yet (first editor launch): build from raw bytes via the io gateway (ADR-2). headless runs fall back to the engine default (no large glyph cache without a display).
		# 尚未导入（编辑器首启）时经 io 网关读原始字节构造；headless 则回退引擎默认。
		if OS.has_feature("editor"):
			var gpBytes: PackedByteArray = GPFileGateway.gpReadBytes(str(gpSpec["res"]))
			if gpBytes.size() > 0:
				var gpF: FontFile = FontFile.new()
				gpF.font_data = gpBytes
				gpF.antialiased = true
				return gpF
		return ThemeDB.fallback_font
	# 2) System font referenced by family name (cross-platform fallback). / 2) 按字体族名引用系统字体（跨平台回退）。
	if gpSpec.has("names"):
		var gpS: SystemFont = SystemFont.new()
		gpS.font_names = gpSpec["names"]
		return gpS
	# 3) Engine default. / 3) 引擎默认字体。
	return ThemeDB.fallback_font


# Normalize a persisted font preset key: unknown keys fall back to "system" (stale-config guard). / 归一化持久化的字体预设键：未知键回落 "system"（防陈旧配置复活已移除的字体加载）。
func _gpSanitizeFontKey(p_gpKey: String) -> String:
	if GP_FONT_PRESETS.has(p_gpKey):
		return p_gpKey
	return "system"


# Load settings from disk, using defaults if the file is missing. / 从磁盘加载设置；文件不存在时使用默认值。
func gpLoad() -> void:
	var gpCfg: ConfigFile = ConfigFile.new()
	if gpCfg.load(GP_CONFIG_PATH) != OK:
		# First launch: web adopts the browser language once; saved choices always win. 首启：Web 采纳浏览器语言（保存值恒优先）。
		# INLINED on purpose: autoload may only reference {autoload, core, io} — an app-layer probe is a violation. 刻意内联：app 层探针即越界。
		if OS.has_feature("web"):
			var gpLang: String = str(JavaScriptBridge.eval("navigator.language || 'zh-CN'", true))
			gpLocale = "zh" if gpLang.begins_with("zh") else "en"
		return
	gpFontSize = gpCfg.get_value("ui", "font_size", 24)
	gpLocale = gpCfg.get_value("ui", "locale", "zh")
	gpFontKey = _gpSanitizeFontKey(gpCfg.get_value("ui", "font", "system"))
	gpSymbolFontKey = _gpSanitizeFontKey(gpCfg.get_value("symbol", "font", "system"))
	gpAutoScale = gpCfg.get_value("ui", "auto_scale", true)
	var gpStoredMM: float = float(gpCfg.get_value("symbol", "font_size", GP_SYMBOL_FONT_MM_DEFAULT))
	gpSymbolFontSize = _gpMigrateSymbolFontMM(gpStoredMM)
	if gpStoredMM != gpSymbolFontSize:
		set_meta("gpSymbolFontMigrated", true)
	gpPipeTagRotate = gpCfg.get_value("pipe", "tag_rotate", true)
	gpPipeTagFontSize = gpCfg.get_value("pipe", "tag_font_size", 0)
	gpScreenConstantWidth = gpCfg.get_value("ui", "screen_constant_width", false)
	gpMotionEnabled = bool(gpCfg.get_value("ui", "motion_enabled", true))
	gpShowGrid = bool(gpCfg.get_value("ui", "show_grid", true))
	gpShowMinimap = bool(gpCfg.get_value("ui", "show_minimap", false))
	gpHudMode = bool(gpCfg.get_value("ui", "hud_mode", true))
	gpHudUi = gpCfg.get_value("ui", "hud_ui", {}) as Dictionary
	gpLastArchive = str(gpCfg.get_value("ui", "last_archive", ""))
	gpCanvasBg = str(gpCfg.get_value("ui", "canvas_bg", "212830"))
	gpBagFavorites = _gpSplitList(str(gpCfg.get_value("ui", "bag_favorites", "")))
	gpBagRecents = _gpSplitList(str(gpCfg.get_value("ui", "bag_recents", "")))
	gpPaletteHidden = gpCfg.get_value("ui", "palette_hidden", {})
	# ADR-54 batch C: codex unlock state (JSON arrays; a missing/corrupt value = empty state). / ADR-54 批次 C：图鉴解锁状态（JSON 数组；缺失 / 损坏 = 空状态）。
	gpUnlockedCards = _gpFromJsonList(str(gpCfg.get_value("codex", "unlocked", "[]")))
	gpCodexUnseen = _gpFromJsonList(str(gpCfg.get_value("codex", "unseen", "[]")))
	# ⚠️ Layering: this AUTOLOAD may not reference the ui layer, so the valid range is a literal here; the test suite pins that the literal and GPPaneLayout's own validity table agree (cross-side pin, iron rule 86 style) — a hand-edited or stale value falls back to the single-pane default instead of breaking the first frame.
	# ⚠️ 分层：本 **autoload** 不得引用 ui 层，故合法范围在此写字面量；由测试钉住该字面量与 GPPaneLayout 自身的合法性表**一致**（跨侧钉，铁律 86 式）—— 手改过的或陈旧的值回落到 单窗默认，而不是弄坏第一帧。
	var gpStoredMode: int = int(gpCfg.get_value("ui", "layout_mode", 1))
	gpLayoutMode = gpStoredMode if gpStoredMode >= 1 and gpStoredMode <= 4 else 1


# One-time migration to the mm-based drawing text height (v0.1 / plan Phase 0). WHY: the stored value used to be a SCREEN pixel height (8..24). Since the world unit became 1 mm, the same key now means a MILLIMETRE text height ON THE SHEET, where the standard sheet text is 2.5-3.0 mm. A stored value >= 6 can therefore only be the pixel-era one — nobody draws 6 mm text on a 4x2 mm ball valve — so it is snapped to the standard height once. Kept as a pure function so the decision is testable without writing a config file — its failure mode (a pixel-era 12 surviving as a 12 mm sheet text height) is what made every tag look blurry.
# 一次性迁移到「以毫米为基准的图纸字高」（v0.1 / 计划 Phase 0）。原因：该键原为**屏幕像素** 高度（8..24）；世界单位改为 1mm 后，同一键表示**图纸上的毫米字高**，而标准图面字高为 2.5–3.0mm。因此存值 ≥ 6 只可能是像素时代的遗留（没人会在 4×2mm 的球阀上写 6mm 的字）， 故一次性归位到标准字高。 保持为纯函数，使该判定无需写配置文件即可测试 —— 其失效模式（像素时代的 12 以 12mm 图面字高 留存）正是每一个位号都发虚的成因。 存值 → 归位后的图面字高。
func _gpMigrateSymbolFontMM(gpStoredMM: float) -> float:
	if gpStoredMM >= GP_SYMBOL_FONT_MM_MIGRATE_ABOVE:
		return GP_SYMBOL_FONT_MM_DEFAULT
	return gpStoredMM


# Save current settings to disk. / 保存当前设置到磁盘。
func gpSave() -> void:
	var gpCfg: ConfigFile = ConfigFile.new()
	gpCfg.set_value("ui", "font_size", gpFontSize)
	gpCfg.set_value("ui", "locale", gpLocale)
	gpCfg.set_value("ui", "font", gpFontKey)
	gpCfg.set_value("ui", "auto_scale", gpAutoScale)
	gpCfg.set_value("ui", "screen_constant_width", gpScreenConstantWidth)
	gpCfg.set_value("ui", "motion_enabled", gpMotionEnabled)
	gpCfg.set_value("ui", "show_grid", gpShowGrid)
	gpCfg.set_value("ui", "show_minimap", gpShowMinimap)
	gpCfg.set_value("ui", "hud_mode", gpHudMode)
	gpCfg.set_value("ui", "hud_ui", gpHudUi)
	gpCfg.set_value("ui", "last_archive", gpLastArchive)
	gpCfg.set_value("ui", "canvas_bg", gpCanvasBg)
	gpCfg.set_value("ui", "bag_favorites", ",".join(gpBagFavorites))
	gpCfg.set_value("ui", "bag_recents", ",".join(gpBagRecents))
	gpCfg.set_value("ui", "palette_hidden", gpPaletteHidden)
	# ADR-54 batch C: codex unlock state. / ADR-54 批次 C：图鉴解锁状态。
	gpCfg.set_value("codex", "unlocked", JSON.stringify(gpUnlockedCards))
	gpCfg.set_value("codex", "unseen", JSON.stringify(gpCodexUnseen))
	gpCfg.set_value("ui", "layout_mode", gpLayoutMode)
	gpCfg.set_value("symbol", "font_size", gpSymbolFontSize)
	gpCfg.set_value("symbol", "font", gpSymbolFontKey)
	gpCfg.set_value("pipe", "tag_rotate", gpPipeTagRotate)
	gpCfg.set_value("pipe", "tag_font_size", gpPipeTagFontSize)
	gpCfg.save(GP_CONFIG_PATH)
	# Web: mirror the small set out or the write dies with the tab (IDBFS syncs only at quit).
	# Web：把小集合镜像出去，否则写入随标签页消失（IDBFS 仅退出时同步）。
	GPWebMirror.gpMirrorSettingsFiles()


# Effective UI font size. The UI font is intentionally fixed and does NOT scale with the window size — only the dock widths adapt (see gpAutoScale). This keeps text crisp and predictable across resolutions and monitors.
# 有效界面字号。界面字号刻意固定，不随窗口大小缩放——只有停靠栏宽度会自适应 （见 gpAutoScale）。这样文字在不同分辨率 / 显示器下都清晰且可预期。
func gpEffectiveFontSize() -> int:
	return gpFontSize


# Apply font size AND family by setting the root theme's default font + size. Explicit font items injected per theme type: Godot 4 text rendering resolves theme ITEMS only — Theme.default_font never participates in get_theme_font(), so without items every Control falls through to the engine default theme's Latin font (web tofu; desktop is silently saved by system-font fallback of the built-in font).
# 通过设置根主题默认字体与字号来应用界面字体。 按类型注入的显式字体项：Godot 4 文本渲染只认主题项——get_theme_font 不查 default_font， 无项时所有控件落到引擎默认主题的拉丁字体（Web 呈豆腐；桌面靠内嵌字体的系统回落掩盖）。
const GP_FONT_ITEM_TYPES: Dictionary = {
	"Label": ["font"],
	"Button": ["font"],
	"MenuBar": ["font"],
	"LineEdit": ["font"],
	"TextEdit": ["font"],
	"ItemList": ["font"],
	"Tree": ["font"],
	"CheckBox": ["font"],
	"CheckButton": ["font"],
	"OptionButton": ["font"],
	"PopupMenu": ["font"],
	"TabBar": ["font"],
	"TabContainer": ["font"],
	"ProgressBar": ["font"],
	"RichTextLabel": ["normal_font", "bold_font", "italics_font", "mono_font"],
	"Window": ["title_font"],
}


func gpApplyFontSize() -> void:
	var gpTheme: Theme = _gpLoadTheme()
	gpTheme.default_font = gpLoadFont(gpFontKey)
	gpTheme.default_font_size = gpEffectiveFontSize()
	for gpT: String in GP_FONT_ITEM_TYPES:
		for gpItem: String in GP_FONT_ITEM_TYPES[gpT]:
			gpTheme.set_font(gpItem, gpT, gpTheme.default_font)
	if get_tree() != null and get_tree().root != null:
		get_tree().root.theme = gpTheme
	gpUIFontChanged.emit()


# Load the shared dark theme (res://assets/themes/gp_dark.tres) as the root-theme base, falling back to a bare Theme if the file is missing. The .tres carries the unified palette (light text, dock-dark backgrounds, accent) so every Control reads from one source of truth; the manually drawn chrome (splitters, seams, status bar) stays in chrome_style.gd.
# 载入共享深色主题（res://assets/themes/gp_dark.tres）作为根主题基底；文件缺失时回退到裸 Theme。.tres 承载统一调色板（浅色文字、深色背景、强调色），使所有控件取自同一事实源； 自绘 chrome（分隔条、接缝、状态栏）仍留在 chrome_style.gd。
func _gpLoadTheme() -> Theme:
	var gpT: Theme = load("res://assets/themes/gp_dark.tres") as Theme
	if gpT == null:
		gpT = Theme.new()
	return gpT


# Web theme fix: the plain-Node scene root (Boot) blocks Window→Control theme propagation and a Window never inherits from its parent Control, so without help every screen/dialog resolves the engine default theme's Latin font. Web only — desktop keeps its current rendering path.
# Web 主题修复：普通 Node 场景根阻断 Window→Control 主题传播，且 Window 永不从父 Control 继承——不加干预时所有界面/弹窗都解析到引擎默认主题的拉丁字体。 仅 Web 执行——桌面维持现行渲染路径。
func _gpWebFontFix() -> void:
	# Latch everything already in the tree (startup-built scene), then keep latching latecomers: screens and dialogs built AFTER boot were exactly what the old one-shot fix missed (workspace HUD and login dialogs re-tofu'd on web).
	# 先补挂已进树的全部节点（启动期装配的场景），再持续挂后来者：开机**之后**才构建的界面与弹窗正是旧的一次性修复漏掉的部分（Web 上进项目后工作区 HUD 与登录弹窗再次豆腐）。
	_gpWebLatchDeep(get_tree().root)
	get_tree().node_added.connect(_gpWebLatchNode)


# The shared web theme (gp_dark palette + explicit CJK font items), built once: when the .tres is missing load() returns a FRESH Theme each call, so per-call mutation would be silently lost.
# Web 共享主题（gp_dark 调色板 + 显式中文字体项），只构建一次：.tres 缺失时 load() 每次回退新实例，逐次注入会静默丢失。
var _gpWebTheme: Theme = null

func _gpWebSharedTheme() -> Theme:
	if _gpWebTheme == null:
		var gpT: Theme = _gpLoadTheme()
		var gpNoto: Font = gpLoadFont("builtin")
		for gpType: String in GP_FONT_ITEM_TYPES:
			for gpItem: String in GP_FONT_ITEM_TYPES[gpType]:
				gpT.set_font(gpItem, gpType, gpNoto)
		_gpWebTheme = gpT
	return _gpWebTheme


# Web theme latch: a Window NEVER inherits its theme from the parent Control, and the plain-Node scene root (Boot) blocks root-theme propagation — so every post-boot screen/dialog resolved the engine default Latin font (tofu). Latch the shared theme onto every entering Window and every Control whose parent is not a Control; controls nested under a themed Control inherit by propagation, and re-latching the SAME shared Theme resource is a visual no-op.
# Web 主题闸：Window 永不从父 Control 继承主题，普通 Node 场景根（Boot）又阻断根主题传播——开机后构建的界面/弹窗一律落到引擎默认拉丁字体（豆腐）。凡进树的 Window 与「父节点非 Control」的 Control 一律挂共享主题；已处于带主题 Control 之下的走传播继承，且重复挂的是同一份共享主题资源，视觉零差异。
func _gpWebLatchNode(p_gpNode: Node) -> void:
	if p_gpNode is Window:
		var gpWin: Window = p_gpNode as Window
		if gpWin.theme == null:
			gpWin.theme = _gpWebSharedTheme()
	elif p_gpNode is Control and not (p_gpNode.get_parent() is Control):
		var gpCtl: Control = p_gpNode as Control
		if gpCtl.theme == null:
			gpCtl.theme = _gpWebSharedTheme()


func _gpWebLatchDeep(p_gpNode: Node) -> void:
	_gpWebLatchNode(p_gpNode)
	for gpChild: Node in p_gpNode.get_children():
		_gpWebLatchDeep(gpChild)


# Apply locale through the I18n singleton. / 通过 I18n 单例应用语言。
func gpApplyLocale() -> void:
	I18n.gpSetLocale(gpLocale)


# Build the symbol font and notify the canvas to redraw. / 构造图元字体并通知画布重绘。
func gpApplySymbolStyle() -> void:
	gpSymbolFont = gpLoadFont(gpSymbolFontKey)
	gpSymbolStyleChanged.emit()


# Notify the canvas that the pipe line-number style changed (rotation / font size). / 通知画布管线位号样式（旋转/字号）已变。
func gpApplyPipeTagStyle() -> void:
	gpPipeTagStyleChanged.emit()


# Apply the motion preference: canvases rebuild their style snapshot, which re-pushes gpMotionEnabled into every symbol view and stops any tween that is still running.
# 应用动效偏好：画布重建样式快照，把 gpMotionEnabled 重新推入每个图元视图，并停掉仍在跑的补间。
func gpApplyMotion() -> void:
	gpMotionChanged.emit()


# Apply a canvas-appearance change (grid / background): canvases repaint with the new values. Split a persisted "a,b,c" list, dropping blanks (an empty setting yields an empty array, not [""], which would otherwise become a "favorite" nobody can see).
# 应用画布外观变化（网格 / 底色）：画布用新值重绘。 拆分持久化的 "a,b,c" 列表并丢弃空项（空设置得到空数组而非 [""]，否则会变成一个谁也看不见的「收藏」）。
func _gpSplitList(gpS: String) -> Array[String]:
	var gpOut: Array[String] = []
	for gpPart in gpS.split(",", false):
		var gpP: String = gpPart.strip_edges()
		if gpP != "":
			gpOut.append(gpP)
	return gpOut


# Parse a persisted JSON string array (ADR-54 codex state). Anything that is not a JSON array of strings — a hand-edited file, an old-format value — degrades to an empty list.
# 解析持久化的 JSON 字符串数组（ADR-54 图鉴状态）。凡不是「字符串组成的 JSON 数组」的值 ——手改文件、旧格式值 —— 一律降级为空表。
func _gpFromJsonList(gpS: String) -> Array[String]:
	var gpOut: Array[String] = []
	var gpParsed: Variant = JSON.parse_string(gpS)
	if not (gpParsed is Array):
		return gpOut
	for gpV in gpParsed as Array:
		if gpV is String and str(gpV) != "":
			gpOut.append(str(gpV))
	return gpOut


func gpApplyCanvasStyle() -> void:
	gpCanvasStyleChanged.emit()


# Apply all settings at once. / 一次性应用所有设置。
func gpApply() -> void:
	gpApplyFontSize()
	gpApplyLocale()
	gpApplySymbolStyle()
