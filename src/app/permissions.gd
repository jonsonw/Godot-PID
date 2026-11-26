class_name GPPermissions
extends RefCounted
# Copyright © 2026 Jonson Wang
# The SINGLE permission gate for every mutation path (Rev.3 stage 1.5 R2 seam; W15 B1
# matrix v2 per ADR-49 D1; provider contract per ADR-40 D5).
# 所有突变路径的**唯一**权限闸门（Rev.3 阶段 1.5 R2 口子；W15 B1 矩阵 v2 依 ADR-49 D1；
# provider 契约依 ADR-40 D5）。
#
# HOW IT WORKS / 运作方式：
# The judgement needs SESSION context (who is logged in, with which roles) and an
# optional PROJECT-level matrix rewrite (header key "permission_matrix"). Both are set
# per project load by GPIdentityCoordinator (login / remember-token / no-gate paths)
# and reset on logout. With NO credential-carrying roster the session stays "local" and
# EVERY gate answers yes — the open-source zero-disturbance experience is preserved
# (ADR-49 D1). With a session, each capability is granted by ROLE UNION against the
# matrix (default from GPPermissionProvider.gpDefaultMatrix, replaceable per project).
# 判定需要**会话上下文**（谁登录、带哪些角色）与可选的**项目级**矩阵改写（header 键
# "permission_matrix"）。两者由 GPIdentityCoordinator 在每次工程载入时设置
#（登录 / 记住令牌 / 无门路径），登出时重置。名单**无凭据**时会话保持 "local"，
# 所有闸门一律答「可」—— 开源默认零打扰体验得以保留（ADR-49 D1）。有会话时，每个
# 能力按**角色并集**对矩阵授权（默认矩阵取 GPPermissionProvider.gpDefaultMatrix，
# 可按项目改写）。
#
# TARGET SEMANTICS / target 语义：
# `gpCanDo` answers the ROLE question. Sheet-OWNERSHIP (designer isolation, ADR-49 D2)
# is a TARGET question answered by the app-layer ownership guard (B2) on top of this.
# `gpCanDo` 只答**角色**问题。图纸**归属**（设计者隔离，ADR-49 D2）是**目标**问题，
# 由 app 层归属守卫（B2）在本闸之上作答。
#
# Layer: lives in `app` (application policy); ui may call down; command pre-checks ask
# here too. Coding rule: every variable declares its type explicitly.
# 落在 `app` 层（应用策略）；ui 可下调调用；命令层前置校验也问这里。
# 编码规范：所有变量均显式声明类型。

# Test seam ONLY: when true, every gate denies. Production code never writes it; the
# reverse-verification tests flip it to prove the wiring is live.
# 仅供**测试**的接缝：置真时所有闸门一律拒绝。产品代码绝不写它；反向验证测试翻转它
# 以证明接线是活的。
static var gpForceDeny: bool = false

# Session context: set on every project load by GPIdentityCoordinator. "" = no session
# yet; "local" = a no-gate legacy roster (zero disturbance). Roles STACK by union.
# 会话上下文：每次工程载入由 GPIdentityCoordinator 设置。"" = 尚无会话；
# "local" = 无门遗留名单（零打扰）。角色按**并集**叠加。
static var gpSessionUser: String = ""
static var _gpSessionRoles: Array[String] = []

# Project-level matrix rewrite (header key "permission_matrix": {capability: [roles]}).
# A capability ABSENT from the override falls back to the default matrix; an EMPTY
# granted list DENIES the capability for everyone (an explicit project decision).
# 项目级矩阵改写（header 键 "permission_matrix"：{能力: [角色]}）。改写表里**缺失**的
# 能力回落默认矩阵；**空**授权列表 = 项目显式决定对该能力全员拒。
static var _gpProjectMatrix: Dictionary = {}

# The honest "local" identity (no-gate legacy rosters keep zero disturbance).
# 如实的 "local" 身份（无门遗留名单保持零打扰）。
const GP_LOCAL_USER: String = "local"


# Install the session context (called by GPIdentityCoordinator on login / remember
# token / no-gate open; "" or "local" clears it). Roles are copied defensively.
# 安装会话上下文（由 GPIdentityCoordinator 在登录 / 记住令牌 / 无门打开时调用；
# "" 或 "local" 即清除）。角色防御性拷贝。
static func gpSetSession(gpUser: String, gpRoles: Array[String]) -> void:
	gpSessionUser = gpUser
	_gpSessionRoles.clear()
	for gpR in gpRoles:
		var gpName: String = str(gpR)
		if gpName != "" and not _gpSessionRoles.has(gpName):
			_gpSessionRoles.append(gpName)


# Clear the session (logout / switch-to-local). / 清除会话（登出 / 回到 local）。
static func gpClearSession() -> void:
	gpSetSession("", [] as Array[String])


# Install the project matrix override (deep-copied; malformed entries are dropped).
# 安装项目矩阵改写（深拷贝；畸形条目丢弃）。
static func gpSetProjectMatrix(gpMatrix: Dictionary) -> void:
	_gpProjectMatrix.clear()
	for gpKey in gpMatrix.keys():
		var gpCap: String = str(gpKey)
		var gpRaw: Variant = gpMatrix[gpKey]
		if not (gpRaw is Array):
			continue
		var gpRoles: Array = []
		for gpR in gpRaw as Array:
			var gpName: String = str(gpR)
			if GPPermissionProvider.GP_CAP_ALL.has(gpCap) \
					and [GPPermissionProvider.GP_ROLE_MANAGER,
						GPPermissionProvider.GP_ROLE_DESIGNER,
						GPPermissionProvider.GP_ROLE_REVIEWER].has(gpName):
				gpRoles.append(gpName)
		if gpRoles.is_empty() and not (gpRaw as Array).is_empty():
			continue
		_gpProjectMatrix[gpCap] = gpRoles


# The session roles (a copy). / 会话角色（副本）。
static func gpSessionRoles() -> Array[String]:
	return _gpSessionRoles.duplicate()


# ==================== the frozen provider contract / 冻结的 provider 契约 ====================
# Signature per the v4 container freeze: gpCanDo(gpUser, gpCapability, gpTarget) -> bool.
# 签名按 v4 容器冻结：gpCanDo(gpUser, gpCapability, gpTarget) -> bool。
#
# gpUser: the asker. "" asks for the SESSION user; any other value must MATCH the
#         session (asking about a third party is denied honestly).
# gpTarget: reserved for target-scoped policies (the B2 ownership guard composes on
#           top); the matrix itself does not branch on it.
# gpUser：提问者。"" 即问**会话**用户；其它值必须**匹配**会话（替第三人提问被如实拒）。
# gpTarget：为目标域策略预留（B2 归属守卫在其上复合）；矩阵本身不按它分支。
static func gpCanDo(gpUser: String, gpCapability: String, gpTarget: String = "") -> bool:
	if gpForceDeny:
		return false
	# No session / local identity: the no-gate legacy experience, everything allowed.
	# 无会话 / local 身份：无门遗留体验，一切允许。
	if gpSessionUser == "" or gpSessionUser == GP_LOCAL_USER:
		return true
	# Asking for the session user ("" = session) or about someone else?
	# 问的是会话用户（"" = 会话）还是第三人？
	var gpEffective: String = gpUser if gpUser != "" else gpSessionUser
	if gpEffective != gpSessionUser:
		return false
	# Unknown capability denies (a typo must not grant). / 未知能力即拒（拼错不得授权）。
	if not GPPermissionProvider.GP_CAP_ALL.has(gpCapability):
		return false
	# Project override wins; default matrix otherwise; union across session roles.
	# 项目改写优先；否则默认矩阵；会话角色取并集。
	var gpAllowed: Array = []
	if _gpProjectMatrix.has(gpCapability):
		gpAllowed = _gpProjectMatrix[gpCapability] as Array
	else:
		gpAllowed = GPPermissionProvider.gpDefaultRolesFor(gpCapability)
	for gpRole in _gpSessionRoles:
		if gpAllowed.has(gpRole):
			return true
	return false


# ==================== the six legacy gates / 六道既有闸门 ====================
# Same call sites as before (the permissions.gd contract: call sites never learn what a
# permission is); each now composes onto gpCanDo with its capability mapping.
# 调用点与从前完全一致（permissions.gd 契约：调用点不需要知道「权限」为何物）；每道闸
# 现在按各自的能力映射复合到 gpCanDo。

# May the user edit INSTANCE property entries (add / delete / rename custom entries,
# set values)? Ownership scoping happens at the command layer (B2).
# 用户可否编辑**实例**属性条目（新增 / 删除 / 改名自定义条目、改取值）？归属界定在
# 命令层（B2）。
static func gpCanEditProps() -> bool:
	return gpCanDo("", GPPermissionProvider.GP_CAP_SHEET_EDIT, "")


# May the user edit SCHEMA-level definitions (library field definitions, symbol
# templates)? Blast radius: every project using the library — manager-only.
# 用户可否编辑 **schema 级**定义（库字段定义、图元模板）？影响半径：使用该库的全部
# 工程 —— 仅管理者。
static func gpCanEditSchema() -> bool:
	return gpCanDo("", GPPermissionProvider.GP_CAP_PROJECT_STANDARD, "")


# May the user CREATE or REGISTER a project (new archive / import)? Container-level
# housekeeping outside the per-project role matrix — allowed for every identity
# (still denied under gpForceDeny, the test seam).
# 用户可否创建或登记工程（新建存档 / 导入）？容器级事务，不属于单工程角色矩阵 ——
# 任何身份均可（gpForceDeny 测试缝下仍拒）。
static func gpCanCreateProject() -> bool:
	return not gpForceDeny


# May the user RENAME a project? / 用户可否重命名工程？（项目元数据 → 管理者）
static func gpCanRenameProject() -> bool:
	return gpCanDo("", GPPermissionProvider.GP_CAP_PROJECT_INFO, "")


# May the user DELETE a project (move to trash)? The widest blast radius in the app.
# 用户可否删除工程（移入废纸篓）？全应用影响半径最大。（项目元数据 → 管理者）
static func gpCanDeleteProject() -> bool:
	return gpCanDo("", GPPermissionProvider.GP_CAP_PROJECT_INFO, "")


# May the user manage the member roster? / 用户可否管理成员名单？（仅管理者）
static func gpCanManageMembers() -> bool:
	return gpCanDo("", GPPermissionProvider.GP_CAP_MEMBERS_MANAGE, "")


# May the user turn encryption on / change it / turn it off (ADR-41 D6, manager-only)?
# 用户可否开启 / 修改 / 关闭加密（ADR-41 D6，仅管理者）？
static func gpCanEncrypt() -> bool:
	return gpCanDo("", GPPermissionProvider.GP_CAP_FILE_ENCRYPT, "")


# May the user rewrite the project permission matrix? / 用户可否改写项目权限矩阵？
static func gpCanRewriteMatrix() -> bool:
	return gpCanDo("", GPPermissionProvider.GP_CAP_PERMISSION_MATRIX, "")


# May the user CREATE a sheet (designer-only, 2026-11-26 ruling)?
# 用户可否**新建**图纸（仅设计者，2026-11-26 拍板）？
static func gpCanCreateSheet() -> bool:
	return gpCanDo("", GPPermissionProvider.GP_CAP_SHEET_CREATE, "")


# May the user DELETE a sheet (manager-only, 2026-11-26 ruling — irreversible + cascade)?
# 用户可否**删除**图纸（仅管理者，2026-11-26 拍板 —— 不可逆且级联）？
static func gpCanDeleteSheet() -> bool:
	return gpCanDo("", GPPermissionProvider.GP_CAP_SHEET_DELETE, "")


# May the user DRAW red-pen marks on the canvas (W15 patch; reviewer-only by default)?
# 用户可否在画布上画红笔标注（W15 补丁；默认仅校审者）？
static func gpCanAnnotate() -> bool:
	return gpCanDo("", GPPermissionProvider.GP_CAP_REVIEW_ANNOTATE, "")
