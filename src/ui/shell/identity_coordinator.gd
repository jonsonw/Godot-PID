class_name GPIdentityCoordinator
extends RefCounted
# Copyright © 2026 Jonson Wang
# Identity session coordinator (W14 T4a/T4b, ADR-40 D2/D4): login flow on multi-member
# projects, session user bookkeeping, and (T4b) the roster the manager edits.
# 身份会话协调者（W14 T4a/T4b，ADR-40 D2/D4）：多人工程的登录流程、会话用户记账，
# 以及（T4b）管理者编辑的成员名单。
#
# MODE SEMANTICS / 模式语义（v1.3.3，用户拍板 2026-11-19 —— 覆盖 v1.3 的单人零打扰）：
# - EVERY open of a credential-carrying roster requires sign-in, single or multi member.
#   The only bypass is a VALID machine-local 24h remember token (GPLoginRemember; the
#   password is never stored). Cancel / close EXITS back to the project manager.
# - Legacy rosters WITHOUT any credential (empty, or no enabled member carries a hash)
#   keep zero disturbance — there is nothing to authenticate against; the session stays
#   "local" honestly.
# - 任何带凭据的名单（单人或多人）**每次打开都必须登录**。唯一旁路是有效的本机
#   24 小时记住令牌（GPLoginRemember；密码不存储）。取消 / 关闭即退回项目管理器。
# - 无凭据的遗留名单（空名单，或无任何启用成员带哈希）保持零打扰 —— 没有可验证之物，
#   会话如实保持 "local"。
#
# Contract holder per the shell rule; self-injected by shell_host._init() because the
# root's assembly is budget-frozen (same reason as revision_guard).
# 按外壳规则持有契约；由 shell_host._init() 自注入 —— 理由与 revision_guard 相同
#（根类装配预算冻结）。
var gpHost: GPShellHost = null

# Enabled members of the open archive (roster for the login dialog and the T4b panel).
# 打开工程的启用成员（登录对话框与 T4b 面板的名单）。
var gpEnabledUsers: Array[String] = []

# The full roster of the open archive (enabled AND disabled — the panel shows both).
# 打开工程的完整名单（启用与停用 —— 面板两者都显示）。
var gpMembers: Array = []

# The login dialog, rebuilt per request (member var, not a lambda capture — R7).
# 登录对话框，按次重建（成员变量而非 lambda 捕获 —— R7）。
var _gpDialog: GPLoginDialog = null

# v1.3.1: the first-run forced-change dialog (rebuilt per request, same R7 rule).
# v1.3.1：首登强制改密对话框（按次重建，同一 R7 规则）。
var _gpFirstRunDialog: GPFirstRunDialog = null


# v1.3.2: the profile dialog (basic info + self-service password change), rebuilt per
# request. / v1.3.2：资料对话框（基本信息 + 自助改密），按次重建。
var _gpProfileDialog: GPProfileDialog = null

# v1.3.4: TRUE while the open login dialog was raised by 切换用户 — cancel then keeps the
# current session instead of exiting to the manager.
# v1.3.4：当前打开的登录对话框由「切换用户」发起时为真 —— 取消则保留当前会话，
# 不退回项目管理器。
var _gpSwitching: bool = false


# Set the SESSION user and mirror it onto (a) the persistent status-bar chip and (b) the
# quick-toolbar user button (v1.3.2), both reached through the CONTRACT (no scene tree
# access here). First contact binds their clicks to the profile dialog (roles stay
# manager-only). / 设置**会话用户**并镜像到 (a) 状态栏持久铭牌与 (b) 快捷工具栏用户按钮
#（v1.3.2），两者都经**契约**取得（此处不碰场景树）。首次接触把两者的点击接到资料对话框
#（角色管理仍归管理者）。
func gpSetSessionUser(gpUser: String) -> void:
	# W15 B1 (ADR-49 D1): install the permission session context BEFORE mirroring —
	# the member's roles feed every gate; "local" / unknown clears it (no-gate legacy
	# stays all-allow). / W15 B1（ADR-49 D1）：镜像**之前**先装权限会话上下文 ——
	# 成员角色喂给所有闸门；"local" / 未知即清除（无门遗留保持全放行）。
	_gpSyncPermissionSession(gpUser)
	gpHost.gpCurrentUser = gpUser
	# W16g fix (user ruling 2026-12-03): the CHIPS show the DISPLAY NAME when the
	# member carries one, the username otherwise; gpCurrentUser stays the USERNAME —
	# audit, review flow and ownership all key on it.
	# W16g 修复（2026-12-03 用户拍板）：铭牌显示**显示名**（成员带显示名时），
	# 否则回退用户名；gpCurrentUser 保持**用户名** —— 审计、校审流程与归属都按它键控。
	var gpDisplay: String = _gpDisplayName(gpUser)
	# W15 B6: login is the FIRST entry of every session trail.
	# W15 B6：登录是每个会话轨迹的第一条。
	GPAuditWriter.gpRecord(gpUser, "login", "", "")
	var gpBar: GPStatusBar = gpHost.gpStatusBarChip()
	if gpBar != null:
		if not gpBar.gpChangePasswordRequested.is_connected(gpPromptProfile):
			gpBar.gpChangePasswordRequested.connect(gpPromptProfile)
		gpBar.gpSetUser(gpDisplay)
	var gpQuick: GPPIDQuickToolbar = gpHost.gpQuickBar
	if gpQuick != null:
		if not gpQuick.gpUserMenuAction.is_connected(_gpOnUserMenu):
			gpQuick.gpUserMenuAction.connect(_gpOnUserMenu)
		gpQuick.gpSetUser(gpDisplay)


# The member's DISPLAY NAME for the chips ("" or missing -> the USERNAME fallback;
# "local" has no roster entry and shows as-is). Pure over the live roster.
# 铭牌用的**显示名**（空或缺失 → 回退**用户名**；"local" 无名单条目，原样显示）。
# 对活名单的纯函数。
func _gpDisplayName(gpUser: String) -> String:
	if gpUser == "" or gpUser == "local":
		return gpUser
	var gpName: String = str(GPCMemberRoster.gpFind(gpMembers, gpUser)
		.get("display_name", ""))
	return gpName if gpName != "" else gpUser


# Resolve the member's roles from the live roster and install the permission session
# (GPPermissions, app layer). A roster EDIT (manager panel) re-calls gpSetSessionUser
# or this blade to refresh roles mid-session.
# 从活名单解析成员角色并安装权限会话（GPPermissions，app 层）。名单**变更**（管理者
# 面板）后重调 gpSetSessionUser 或本刀即可中途刷新角色。
func _gpSyncPermissionSession(gpUser: String) -> void:
	var gpRoles: Array[String] = []
	if gpUser != "" and gpUser != "local":
		var gpRaw: Variant = GPCMemberRoster.gpFind(gpMembers, gpUser).get("roles", null)
		if gpRaw is Array:
			for gpR in gpRaw as Array:
				gpRoles.append(str(gpR))
	GPPermissions.gpSetSession(gpUser, gpRoles)
	# W15 follow-up: the UI follows the session — a session WITHOUT the sheet-edit
	# capability gets the review toolbox instead of the symbol palette. One call, the
	# switch itself is idempotent (GPReviewToolbox.gpApply).
	# W15 后续：界面跟随会话 —— 无图纸编辑能力的会话拿到校审工具箱而非图元库。
	# 一次调用，开关自身幂等（GPReviewToolbox.gpApply）。
	GPReviewToolbox.gpApply(gpHost)


# v1.3.4: the session-user dropdown (top quick toolbar): 修改密码 / 退出登录 / 切换用户.
# A no-gate roster answers honestly instead of silently ignoring (the "click does
# nothing" bug pattern from 2026-11-18 is never repeated).
# v1.3.4：会话用户下拉（顶部快捷工具栏）：修改密码 / 退出登录 / 切换用户。
# 无凭据名单**如实作答**而非静默忽略 —— 绝不重蹈 2026-11-18「点了没反应」的覆辙。
func _gpOnUserMenu(gpId: String) -> void:
	match gpId:
		"profile":
			gpPromptProfile()
		"logout":
			gpLogout()
		"switch":
			gpPromptSwitch()


# v1.3.4 LOGOUT: drop this machine's remember token for the open archive, then exit to
# the project manager — the session is over, the next open REQUIRES sign-in.
# v1.3.4 退出登录：删除本机对该工程的记住令牌，然后退回项目管理器 —— 会话结束，
# 下次打开**必须**登录。
func gpLogout() -> void:
	if _gpCurrentPath != "":
		GPLoginRemember.gpDrop(_gpCurrentPath)
	# W16n: the cross-project session ends EVERYWHERE — the manager chip flips to
	# 未登录 and the next project open requires sign-in.
	# W16n：跨工程会话**处处**终结 —— 管理器铭牌翻回「未登录」，下次打开工程须重新登录。
	GPLoginSession.gpDrop()
	gpSetSessionUser("local")
	gpHost.gpSetState("identity.logged_out", [])
	gpHost.gpExitToManager()


# v1.3.4 SWITCH USER: re-open the login dialog for a DIFFERENT member (blank prefill).
# Cancel keeps the CURRENT session (already authenticated this session) — unlike the
# open-time gate, an aborted switch is not an error.
# v1.3.4 切换用户：重新打开登录对话框换一位成员（**空白预填**）。取消保留**当前**会话
#（本次会话已通过鉴权）—— 与打开时的登录门不同，中途放弃切换不是错误。
func gpPromptSwitch() -> void:
	if _gpCurrentPath == "" or not gpGateRequired(gpMembers):
		gpHost.gpSetState("identity.no_gate", [])
		return
	_gpSwitching = true
	gpPromptLogin(true)

# W14 T5mini: the archive whose lock THIS session currently holds ("" = none). Released
# on project switch and app exit; a crash leaves the lock to the stale reclaim.
# W14 T5mini：本会话当前持锁的存档（"" = 无）。切换工程与退出时释放；崩溃留给僵尸回收。
var _gpLockedPath: String = ""

# The archive the login dialog authenticates against (the dialog re-reads it LIVE on
# every submit). / 登录对话框鉴权用的存档路径（对话框每次提交**实时重读**）。
var _gpCurrentPath: String = ""


# W15 B5: the encrypt dialog needs the CURRENT archive path; the shell contract does
# not carry it, so the coordinator exposes its own.
# W15 B5：加密弹窗需要**当前**存档路径；外壳契约未携带，协调者自曝。
func gpCurrentArchivePath() -> String:
	return _gpCurrentPath


# Called by file_coordinator AFTER a successful archive load. Resets the session to
# "local" (identity is per-project-load), reads the roster from the plaintext header,
# and prompts login when the project is in multi mode.
# 由 file_coordinator 在存档**载入成功后**调用。会话重置为 "local"（身份随工程载入），
# 从明文头部读名单，多人模式下提示登录。
func gpOnProjectLoaded(gpFilePath: String) -> void:
	gpHost.gpCurrentUser = "local"
	gpMembers = []
	gpEnabledUsers = []
	_gpCurrentPath = gpFilePath
	gpOnProjectLock(gpFilePath)
	# W16k: the title-block roles follow the chain at EVERY load, not only at a chain
	# save — a project configured in an earlier session (or on another machine) still
	# lands the 设计/校对/审核/审定 names. Idempotent (prev chain = current chain: only
	# EMPTY cells take the auto value; hand-typed signatures never move).
	# W16k：图签角色在**每次载入**时跟随链，而不只在链保存时 —— 早前会话（或另一台机器
	# 上）配置好的工程照样落「设计/校对/审核/审定」之名。幂等（前链＝当前链：只有**空格**
	# 接自动值；手写签名永不动）。
	var gpFilled: int = GPAutoRoles.gpFillAll(gpHost.gpCenter.gpToSheets(),
		GPReviewCoordinator.gpChain(), GPReviewCoordinator.gpChain())
	if gpFilled > 0 and gpHost.gpDocManager != null:
		gpHost.gpDocManager.gpMarkDirty()
	var gpHeader: GPIOResult = GPProjectIO.gpReadHeader(gpFilePath)
	if not gpHeader.gpIsOk():
		return
	var gpPayload: Dictionary = gpHeader.gpPayload as Dictionary
	var gpRaw: Variant = gpPayload.get("members", null)
	if gpRaw is Array:
		gpMembers = gpRaw as Array
	gpEnabledUsers = gpEnabledOf(gpMembers)
	# v1.3.1: the SHIPPED admin/admin credential triggers the FORCED first-run change in
	# BOTH modes — the default credential may never reach the editor. After the change the
	# user still signs in with the NEW credentials (v1.3.3).
	# v1.3.1：**出厂** admin/admin 凭据在两种模式下都触发**强制**首登改密 ——
	# 默认凭据永远进不了编辑器。改密后仍需用**新**凭据登录（v1.3.3）。
	if GPCMemberRoster.gpIsDefaultAdmin(gpMembers):
		gpPromptFirstRun()
		return
	# v1.3.3: credential-less legacy rosters (empty, or no enabled member carries a hash)
	# keep zero disturbance — nothing to authenticate against.
	# v1.3.3：无凭据的遗留名单（空名单，或无启用成员带哈希）保持零打扰 —— 无可验证之物。
	if not gpGateRequired(gpMembers):
		gpSetSessionUser(gpEnabledUsers[0] if not gpEnabledUsers.is_empty() else "local")
		return
	# v1.3.3: a VALID machine-local 24h remember token (user still enabled) skips re-entry.
	# v1.3.3：有效的本机 24 小时记住令牌（用户仍启用）跳过重输。
	var gpRemembered: String = GPLoginRemember.gpGet(gpFilePath, Time.get_unix_time_from_system())
	if gpRemembered != "" and gpEnabledUsers.has(gpRemembered):
		gpSetSessionUser(gpRemembered)
		return
	# W16n: the machine-local CROSS-PROJECT session (2026-12-04 ruling): a user signed in
	# within the window enters ANY project whose roster carries them as an enabled member —
	# no re-entry. The stored display name refreshes from THIS roster (it may have
	# changed) and the window extends (an active session stays active).
	# W16n：本机**跨工程**会话（2026-12-04 拍板）：窗口期内已登录的用户，进入任何名单
	# 含其为启用成员的工程**免重复登录**。存储的显示名从本名单重读（可能已改），窗口
	# 顺延（活动会话保持活动）。
	var gpSessUser: String = str(GPLoginSession.gpGet(
		Time.get_unix_time_from_system()).get("user", ""))
	if gpSessUser != "" and gpEnabledUsers.has(gpSessUser):
		GPLoginSession.gpPut(gpSessUser, _gpDisplayName(gpSessUser),
			Time.get_unix_time_from_system())
		gpSetSessionUser(gpSessUser)
		return
	gpPromptLogin()


# Pure, testable: does this roster require the credential gate? TRUE iff at least one
# ENABLED member carries a password hash. Empty / hash-less rosters cannot authenticate
# and stay zero-disturbance (honest fallback, v1.3.3).
# 纯函数、可测：该名单是否需要凭据门？当且仅当至少一个**启用**成员带密码哈希时为真。
# 空名单 / 无哈希名单无法鉴权，保持零打扰（如实兜底，v1.3.3）。
static func gpGateRequired(gpMembers: Array) -> bool:
	for gpEntry in gpMembers:
		if not (gpEntry is Dictionary):
			continue
		var gpM: Dictionary = gpEntry as Dictionary
		if not bool(gpM.get("enabled", true)):
			continue
		if str(gpM.get("hash", "")) != "":
			return true
	return false


# W14 T5mini (ADR-40 D6③): best-effort lock on open — check first (advise a sheet split
# when a live foreign session holds it, reclaim zombies), then acquire. A lock problem is
# advisory ONLY; it never blocks opening (revision is the backstop).
# W14 T5mini（ADR-40 D6③）：打开时的尽力而为锁 —— 先查（活外来会话则建议分图；僵尸回收）
# 再取锁。锁问题**仅为建议**，绝不阻塞打开（修订才是兜底）。
func gpOnProjectLock(gpFilePath: String) -> void:
	gpReleaseOnExit()
	var gpFinding: String = GPLockFile.gpCheckOnOpen(gpFilePath)
	match gpFinding:
		GPLockFile.GP_FINDING_FOREIGN:
			gpHost.gpSetState("identity.lock_foreign", [GPLockFile.gpHolderSummary(gpFilePath)])
		GPLockFile.GP_FINDING_STALE:
			gpHost.gpSetState("identity.lock_stale", [])
	if gpFinding == GPLockFile.GP_FINDING_FOREIGN:
		return
	if GPLockFile.gpAcquire(gpFilePath, gpHost.gpCurrentUser):
		_gpLockedPath = gpFilePath


# Release the held lock (project switch / app exit). Never fatal.
# 释放所持锁（切换工程 / 应用退出）。绝不致命。
func gpReleaseOnExit() -> void:
	if _gpLockedPath != "":
		GPLockFile.gpRelease(_gpLockedPath)
		_gpLockedPath = ""


# Pure, testable: the ENABLED member names of a roster (shape guards per v4 校验口径).
# 纯函数、可测：名单中的**启用**成员名（形状守卫与 v4 校验口径一致）。
static func gpEnabledOf(gpMembers: Array) -> Array[String]:
	var gpOut: Array[String] = []
	for gpEntry in gpMembers:
		if not (gpEntry is Dictionary):
			continue
		if bool((gpEntry as Dictionary).get("enabled", true)):
			var gpName: String = str((gpEntry as Dictionary).get("user", ""))
			if gpName != "" and not gpOut.has(gpName):
				gpOut.append(gpName)
	return gpOut


# Show (or refocus) the login dialog. gpBlankPrefill = raise it with an EMPTY username
# (切换用户 must not assume who comes next); the default prefills the first enabled
# member (the typical one-workstation-one-user case).
# 显示（或置前）登录对话框。gpBlankPrefill = 以**空白**用户名弹出（切换用户不能预判
# 下一位是谁）；默认预填第一个启用成员（典型的一机一用户场景）。
func gpPromptLogin(gpBlankPrefill: bool = false) -> void:
	if _gpDialog != null and is_instance_valid(_gpDialog):
		# ADR-48: refocus an existing window with move_to_foreground (move_to_front does
		# NOT exist on Window). / ADR-48：复用窗口置前用 move_to_foreground
		#（move_to_front 在 Window 上不存在）。
		_gpDialog.move_to_foreground()
		return
	_gpDialog = GPLoginDialog.new()
	var gpPrefill: String = "" if gpBlankPrefill or gpEnabledUsers.is_empty() else gpEnabledUsers[0]
	_gpDialog.gpSetup(_gpCurrentPath, gpPrefill)
	gpHost.add_child(_gpDialog)
	_gpDialog.gpLoginDone.connect(_gpOnLoginDone)
	_gpDialog.popup_centered(Vector2i(430, 360))


# Login outcome: success -> the session user changes (and, when the remember box was
# ticked, a machine-local 24h token is recorded — the PASSWORD IS NEVER STORED).
# Cancel / close -> EXIT back to the project manager (v1.3: no "local" bypass).
# 登录结果：成功 -> 会话用户切换（勾选记住时记一条**本机** 24 小时令牌 —— **密码绝不
# 存储**）。取消 / 关闭 -> 退回项目管理器（v1.3：没有「本地」旁路）。
func _gpOnLoginDone(gpUser: String, gpOk: bool, gpRemember: bool) -> void:
	_gpDialog = null
	var gpWasSwitching: bool = _gpSwitching
	_gpSwitching = false
	if gpOk and gpUser != "":
		if gpRemember and _gpCurrentPath != "":
			GPLoginRemember.gpPut(_gpCurrentPath, gpUser, Time.get_unix_time_from_system())
		gpSetSessionUser(gpUser)
		# v1.3: the display name is a manager-assigned fact in the member entry (the
		# local credential store is retired).
		# v1.3：显示名是成员条目里管理者分配的事实（本机凭据库已退役）。
		var gpDisplay: String = str(GPCMemberRoster.gpFind(gpMembers, gpUser).get("display_name", ""))
		if gpDisplay != "":
			gpHost.gpSetState("identity.logged_in", [gpUser + " (" + gpDisplay + ")"])
		else:
			gpHost.gpSetState("identity.logged_in", [gpUser])
		# W16n: ONE successful credential login opens the 24h machine-local cross-project
		# session (the display name rides along; no password ever stored).
		# W16n：一次凭据登录成功即开启 24 小时本机跨工程会话（显示名随行；密码绝不存储）。
		GPLoginSession.gpPut(gpUser, gpDisplay, Time.get_unix_time_from_system())
	elif gpWasSwitching:
		# v1.3.4: an aborted SWITCH keeps the current (already authenticated) session —
		# no exit, no error message.
		# v1.3.4：中途放弃**切换**保留当前（已鉴权的）会话 —— 不退出、不报错。
		return
	else:
		gpHost.gpSetState("identity.login_cancelled", [])
		gpHost.gpExitToManager()


# v1.3.1 first-run: the shipped admin/admin must be replaced (new name + new password +
# recovery email) before anything else. Cancel exits back to the manager — same gate as
# the multi-user login.
# v1.3.1 首登：出厂 admin/admin 必须先替换（新账户名 + 新密码 + 找回邮箱）才能继续。
# 取消即退回项目管理器 —— 与多用户登录同一门。
func gpPromptFirstRun() -> void:
	if _gpFirstRunDialog != null and is_instance_valid(_gpFirstRunDialog):
		_gpFirstRunDialog.move_to_foreground()
		return
	_gpFirstRunDialog = GPFirstRunDialog.new()
	_gpFirstRunDialog.gpSetup(_gpCurrentPath)
	gpHost.add_child(_gpFirstRunDialog)
	_gpFirstRunDialog.gpFirstRunDone.connect(_gpOnFirstRunDone)
	_gpFirstRunDialog.popup_centered(Vector2i(460, 380))


func _gpOnFirstRunDone(gpUser: String, gpOk: bool) -> void:
	_gpFirstRunDialog = null
	if gpOk and gpUser != "":
		# v1.3.3 (user request 2026-11-19): after replacing the shipped credential the user
		# still SIGNS IN with the new username + password — re-read the (changed) roster
		# from disk, then prompt the login gate.
		# v1.3.3（用户要求 2026-11-19）：替换出厂凭据后仍需用新用户名 + 密码**登录** ——
		# 先从盘上重读（已变更的）名单，再弹登录门。
		var gpHeader: GPIOResult = GPProjectIO.gpReadHeader(_gpCurrentPath)
		if gpHeader.gpIsOk():
			var gpRaw: Variant = (gpHeader.gpPayload as Dictionary).get("members", null)
			if gpRaw is Array:
				gpMembers = gpRaw as Array
			gpEnabledUsers = gpEnabledOf(gpMembers)
		gpPromptLogin()
	else:
		gpHost.gpSetState("identity.login_cancelled", [])
		gpHost.gpExitToManager()


# v1.3.2 profile: basic info (read-only) + self-service password change, opened from the
# session-user dropdown or the status-bar chip. The user can change ONLY their own
# password — roles / display name / email ride through untouched. A no-gate roster
# answers HONESTLY instead of silently ignoring (2026-11-18 bug pattern).
# v1.3.2 资料：基本信息（只读）+ 自助改密，从会话用户下拉或状态栏铭牌进入。
# 用户**只能**改自己的密码 —— 角色 / 显示名 / 邮箱原样保留。无凭据名单**如实作答**
# 而非静默忽略（2026-11-18 的坑不再重蹈）。
func gpPromptProfile() -> void:
	if _gpCurrentPath == "" or not gpGateRequired(gpMembers) \
			or gpHost.gpCurrentUser == "" or gpHost.gpCurrentUser == "local":
		gpHost.gpSetState("identity.no_gate", [])
		return
	if _gpProfileDialog != null and is_instance_valid(_gpProfileDialog):
		_gpProfileDialog.move_to_foreground()
		return
	_gpProfileDialog = GPProfileDialog.new()
	_gpProfileDialog.gpSetup(_gpCurrentPath, gpHost.gpCurrentUser)
	_gpProfileDialog.gpProfileDone.connect(_gpOnProfileDone)
	gpHost.add_child(_gpProfileDialog)
	_gpProfileDialog.popup_centered(Vector2i(460, 480))


func _gpOnProfileDone(gpOk: bool) -> void:
	_gpProfileDialog = null
	if gpOk:
		gpHost.gpSetState("identity.pw_changed", [])


# The enabled roster for the login dialog / panel callers.
# 供登录对话框 / 面板调用方使用的启用名单。
func gpRosterEnabled() -> Array[String]:
	return gpEnabledUsers.duplicate()
