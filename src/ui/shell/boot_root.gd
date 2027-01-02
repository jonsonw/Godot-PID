class_name GPBootRoot
extends Node

# Boot router — the Godot-style entry (W13 user feedback 2026-11-09 16:47):
# launch -> the PROJECT MANAGER is the main screen; choosing/creating a project swaps
# in the editor; the editor's 项目 menu / corner pill swaps back. Exactly ONE of the screens
# exists at any moment (D7: one project per window; no idle editor shell idling
# under the manager any more).
# ADR-55 1A: the router grows to N screens — the SYMBOL ATELIER joins as the first standalone
# application (entered from the manager, back via gpExitRequested). The mutual-exclusion
# discipline is unchanged: exactly one screen lives at a time.
# 启动路由 —— Godot 式入口（W13 实机反馈 2026-11-09 16:47）：启动 → **项目管理器**作为
# 主屏；选择/新建工程后换入编辑器；编辑器的「项目」菜单 / 右下角胶囊再换回。任一时刻
# 各屏**只存在其一**（D7：单工程单窗口；管理器之下不再常驻空闲编辑器外壳）。
# ADR-55 1A：路由器扩到 N 屏 —— **图元工坊**作为第一个独立应用加入（自管理器进入，经
# gpExitRequested 返回）。互斥纪律不变：任一时刻恰有一屏存活。
#
# WHY A NEW SCENE / 为何新场景：
# main.tscn stays the editor's single source of truth; boot.tscn (this script) becomes
# the project main scene and swaps its children. The frozen files (main_window 757,
# ADR-47) grow by zero lines — routing lives entirely here.
# main.tscn 继续作为编辑器的唯一事实源；boot.tscn（本脚本）成为工程主场景并换装自己的
# 子节点。冻结文件（main_window 757，ADR-47）零行增长 —— 路由完全住在本文件。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

const GP_EDITOR_SCENE_PATH: String = "res://scenes/main.tscn"
const GP_BOOT_GROUP: String = "gp_boot_root"

# The live screens (null when the other one is showing). Typed to the shell contract so
# the open relay stays the ONLY way into the editor's file machinery.
# 存活中的两屏（另一屏显示时为 null）。编辑器侧标注为外壳契约类型，使打开中继始终是
# 进入编辑器文件机器的**唯一**途径。
var gpEditor: GPShellHost = null
var gpManager: GPProjectManager = null
var gpAtelier: GPAtelierShell = null
var gpConfirm: ConfirmationDialog = null


# Boot decision, pure & testable. Any *.pid.json argument means "the user asked for
# THIS archive" -> editor; everything else -> manager. (.bak leftovers never end with
# the archive suffix, so they are excluded by construction.)
# 启动决策，纯函数可测。任何 *.pid.json 参数＝「用户点名了这个档」-> 编辑器；其余 ->
# 管理器。（.bak 残留不以存档后缀结尾，结构上即被排除。）
static func gpBootMode(gpArgs: PackedStringArray) -> String:
	for gpArg in gpArgs:
		if gpArg.ends_with(GPProjectLibrary.GP_ARCHIVE_SUFFIX):
			return "editor"
	return "manager"


# The archive path a boot argument named, "" when none. Pure & testable.
# 启动参数点名的存档路径，无则 ""。纯函数可测。
static func gpBootPath(gpArgs: PackedStringArray) -> String:
	for gpArg in gpArgs:
		if gpArg.ends_with(GPProjectLibrary.GP_ARCHIVE_SUFFIX):
			return gpArg
	return ""


func _ready() -> void:
	add_to_group(GP_BOOT_GROUP)
	gpConfirm = ConfirmationDialog.new()
	gpConfirm.ok_button_text = I18n.gpTr("pc.exit_ok")
	gpConfirm.cancel_button_text = I18n.gpTr("pc.exit_cancel")
	gpConfirm.get_ok_button().pressed.connect(gpEnterManager)
	add_child(gpConfirm)
	var gpArgs: PackedStringArray = OS.get_cmdline_args()
	if gpBootMode(gpArgs) == "editor":
		gpEnterEditor(gpBootPath(gpArgs))
		return
	# Web refresh auto-resume (user request 2027-01-02): browsers have no boot args, so the
	# last opened archive is recorded in Settings; when it still exists, resume straight
	# into the editor instead of the manager. A deliberate exit to the manager clears it.
	# Web 刷新自动续开（用户需求 2027-01-02）：浏览器没有启动参数，以 Settings 记录最后
	# 打开的存档；文件仍在则直接续开进编辑器而非管理器。主动退回管理器时清除记录。
	if OS.has_feature("web"):
		var gpLast: String = Settings.gpLastArchive
		# Divergence rescue (2027-01-02): sessions created before name normalization saved
		# into gpLast + ".pid.json" (gpEnsurePidExt appends) while the resume key kept
		# pointing at the creation-time stub. When both exist, the NEWER one is the user's
		# drawing — resume it. / 分叉拯救（2027-01-02）：规范化之前创建的会话把内容存进
		# gpLast + ".pid.json"（gpEnsurePidExt 追加式），而续开键仍指向创建时刻的空壳。
		# 两者并存时，**较新**者才是用户的图纸 —— 续开较新者。
		if gpLast != "" and not gpLast.ends_with(GPProjectLibrary.GP_ARCHIVE_SUFFIX):
			var gpSibling: String = gpLast + GPProjectLibrary.GP_ARCHIVE_SUFFIX
			if GPFileGateway.gpFileExists(gpSibling) and GPFileGateway.gpModifiedMsec(gpSibling) > GPFileGateway.gpModifiedMsec(gpLast):
				print("[G-PID] web boot resume divergence -> ", gpSibling)
				gpLast = gpSibling
		print("[G-PID] web boot resume candidate=", gpLast,
			" exists=", GPFileGateway.gpFileExists(gpLast) if gpLast != "" else false)
		if gpLast != "" and GPFileGateway.gpFileExists(gpLast):
			gpEnterEditor(gpLast)
			return
	gpEnterManager()


# Editor-side exit points (corner pill / 项目 menu) land here. The confirmation guard
# is honest about explicit-save-first (ADR-7): quitting now discards in-memory changes.
# When no editor is live (tests, direct main.tscn runs) the swap just happens.
# 编辑器侧出口（右下角胶囊 /「项目」菜单）落到这里。确认框对「显式保存优先」（ADR-7）
# 保持诚实：此刻退出即丢弃内存改动。无存活编辑器时（测试、直跑 main.tscn）直接换屏。
func gpShowManager() -> void:
	if gpEditor == null:
		gpEnterManager()
		return
	gpConfirm.dialog_text = I18n.gpTr("pc.exit_body")
	gpConfirm.title = I18n.gpTr("pc.exit_title")
	gpConfirm.ok_button_text = I18n.gpTr("pc.exit_ok")
	gpConfirm.cancel_button_text = I18n.gpTr("pc.exit_cancel")
	gpConfirm.popup_centered()


# Swap to the manager screen. Idempotent: a live manager is left alone.
# W16p (2026-12-04 user ruling): entering the manager DROPS the container session —
# leaving the editor forfeits the key, so re-opening an encrypted archive asks for the
# password again (the encrypt/change dialogs keep the editor session bound while it
# stays open; the unlock prompt now fires on every re-entry).
# 换屏到管理器。幂等：已在管理器则不动。W16p（2026-12-04 用户拍板）：进入管理器即
# **落锁** —— 离开编辑器即交出钥匙，再开加密档必须重新解密（编辑器开着时加密/改密
# 弹窗仍保持会话绑定；解锁弹窗现在**每次**重进都出现）。
func gpEnterManager() -> void:
	GPCryptoContainer.gpLock()
	Settings.gpClearLastArchive() # deliberate exit = no auto-resume. / 主动退出＝不再自动续开。
	if gpEditor != null:
		gpEditor.queue_free()
		gpEditor = null
	if gpAtelier != null:
		gpAtelier.queue_free()
		gpAtelier = null
	if gpManager != null:
		return
	gpManager = GPProjectManager.new()
	gpManager.gp_open_project_requested.connect(gpOpenFromManager)
	add_child(gpManager)


# Manager "open" click: touch the recent list once here (boot-arg opens flow through
# the same seam), then swap.
# 管理器「打开」：在此统一记一次最近列表（带参启动的打开也走同一缝口），随后换屏。
func gpOpenFromManager(gpArchivePath: String) -> void:
	# Web spelling convergence (2027-01-02 remote report): card/recents entries may carry
	# the pre-normalization "x.json" while the user's real drawing lives in the canonical
	# sibling "x.pid.json" (old-build saves appended the suffix). Load the NEWER of the
	# two so the session's loaded file and every later save share ONE spelling — otherwise
	# the revision gate compares two different files and refuses every save forever.
	# Web 拼写收敛（2027-01-02 远端报告）：卡片/最近列表可能携带规范化前的 "x.json"，而
	# 用户的真实图纸在规范兄弟档 "x.pid.json"（旧构建保存时追加后缀）。载入**较新**者，
	# 使会话载入文件与后续所有保存共用**同一**拼写 —— 否则修订闸在两个不同文件之间
	# 比对，会永久拒绝每次保存。
	var gpPath: String = gpArchivePath
	if OS.has_feature("web"):
		gpPath = GPWebTransfer.gpNormalizeArchiveName(gpArchivePath)
		if gpPath != gpArchivePath and GPFileGateway.gpFileExists(gpArchivePath) \
				and GPFileGateway.gpFileExists(gpPath):
			if GPFileGateway.gpModifiedMsec(gpArchivePath) > GPFileGateway.gpModifiedMsec(gpPath):
				print("[G-PID] card open divergence -> stub newer, keep ", gpArchivePath)
				gpPath = gpArchivePath
			else:
				print("[G-PID] card open divergence -> canonical ", gpPath)
	GPProjectLibrary.gpRecentTouch(gpPath)
	# W16 fix: a LOCKED encrypted archive must take the container password BEFORE the
	# editor swap — the load chain is container-aware but never prompts (the editor
	# opened EMPTY), and the in-editor unlock entry was a dead end (it needs a LOADED
	# archive). / W16 修复：**锁定**的加密档必须在换屏**之前**索取容器密码 —— 读档链
	# 已容器感知但从不引导（编辑器只会开成空壳），而编辑器内的解锁入口又依赖
	#「已载入存档」，两头死路。
	if GPCryptoContainer.gpIsEncrypted(gpPath) \
			and not GPCryptoContainer.gpIsUnlocked(gpPath):
		GPUnlockDialog.gpOpen(self, gpPath, gpEnterEditor.bind(gpPath))
		return
	gpEnterEditor(gpPath)


# Swap to the editor, optionally loading an archive right after the _ready cascade has
# assembled the coordinators (add_child runs it synchronously — the relay call is safe).
# 换屏到编辑器，并可在 _ready 级联装配完协调者之后立即载入存档（add_child 同步跑完
# 级联 —— 中继调用是安全的）。
func gpEnterEditor(gpArchivePath: String) -> void:
	if gpManager != null:
		gpManager.queue_free()
		gpManager = null
	if gpAtelier != null:
		gpAtelier.queue_free()
		gpAtelier = null
	if gpEditor != null:
		gpEditor.queue_free()
		gpEditor = null
	var gpScene: PackedScene = load(GP_EDITOR_SCENE_PATH) as PackedScene
	if gpScene == null:
		push_error("GPBootRoot: editor scene missing / 编辑器场景缺失")
		gpEnterManager()
		return
	# NB: the local is deliberately NOT named "gpHost" — boot_root sits OUTSIDE the editor
	# shell (it builds and tears the shell down), and the contract detector treats any
	# ui/shell file holding a "gpHost" as a coordinator that must declare the contract
	# member. Naming it gpEditorHost keeps that rule meaningful.
	# 注意：局部变量刻意**不叫** "gpHost" —— boot_root 位于编辑器外壳**之外**（负责构建与
	# 拆除外壳），而契约检测器把 ui/shell 中任何持有 "gpHost" 的文件都按协调者要求声明
	# 契约成员。命名为 gpEditorHost 保住这条规则的意义。
	var gpEditorHost: GPShellHost = gpScene.instantiate() as GPShellHost
	gpEditor = gpEditorHost
	add_child(gpEditorHost)
	if not gpArchivePath.is_empty():
		GPProjectLibrary.gpRecentTouch(gpArchivePath)
		Settings.gpTouchLastArchive(gpArchivePath) # refresh auto-resume key. / 刷新续开键。
		gpEditorHost.gpOpenProjectPath(gpArchivePath)


# Swap to the SYMBOL ATELIER (ADR-55 1A). Same mutual-exclusion shape as the other enter
# points: everything else dies, exactly one atelier lives. The atelier carries NO project
# session — it never touches the container or the archive machinery, so no lock dance here.
# ADR-55 1D: an OPTIONAL edit payload (DTO snapshot, plain dict only) rides along — the
# drawing app's gp_open_atelier_for_symbol hand-off lands in the editor tab, pre-loaded.
# 换屏到**图元工坊**（ADR-55 1A）。与其他入口同一互斥形态：其余屏全灭，工坊恰存一屏。
# 工坊**不携带工程会话** —— 不碰容器与存档机器，故此处无落锁仪式。
# ADR-55 1D：可携带一个**编辑载荷**（DTO 快照，纯字典）—— 绘图应用 gp_open_atelier_for_symbol
# 的移交由此落入编辑标签页并预载。
# ADR-55 2D：可选**初始标签名**（gpShowTab 的语义；如 "codex" —— 知识图库入口以此直达图库
# 标签）。已存活的工坊同样应用（幂等导航）。
func gpEnterAtelier(gpEditPayload: Dictionary = {}, gpInitialTab: String = "") -> void:
	if gpManager != null:
		gpManager.queue_free()
		gpManager = null
	if gpEditor != null:
		gpEditor.queue_free()
		gpEditor = null
	if gpAtelier != null:
		# Already live: still deliver the payload (idempotent navigation, honest hand-off).
		# 已存活：仍然交付载荷（幂等导航，诚实移交）。
		if not gpEditPayload.is_empty():
			gpAtelier.gpOpenEditorWith(gpEditPayload)
		if gpInitialTab != "":
			gpAtelier.gpShowTab(gpInitialTab)
		return
	gpAtelier = GPAtelierShell.new()
	gpAtelier.gpExitRequested.connect(gpEnterManager)
	add_child(gpAtelier)
	# add_child ran _ready synchronously, so the shell is BUILT here and the payload hand-off
	# is safe (the same seam discipline as gpOpenProjectPath after the editor swap).
	# add_child 同步跑完 _ready，外壳此刻已构建完成，载荷移交安全（与换屏后 gpOpenProjectPath
	# 同一条缝口纪律）。
	if not gpEditPayload.is_empty():
		gpAtelier.gpOpenEditorWith(gpEditPayload)
	if gpInitialTab != "":
		gpAtelier.gpShowTab(gpInitialTab)
