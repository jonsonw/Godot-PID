class_name GPOwnershipGuard
extends RefCounted
# Copyright © 2026 Jonson Wang
# The sheet-OWNERSHIP target gate (W15 B2, ADR-49 D2): designer isolation. It composes
# ON TOP of the role matrix (GPPermissions.gpCanDo) — the matrix answers "may a designer
# edit sheets at all", THIS answers "may THIS user edit THIS sheet".
# 图纸**归属**目标闸（W15 B2，ADR-49 D2）：设计者隔离。它复合在角色矩阵之上
#（GPPermissions.gpCanDo）—— 矩阵回答「设计者能不能改图」，本守卫回答「**这位**用户
# 能不能改**这张**图」。
#
# RULES / 规则（用户 2026-11-24 拍板）：
# 1. A designer edits ONLY sheets they own (creator = owner, stamped at gpNew).
# 2. A sheet with an EMPTY owner is a legacy / public sheet (T-6): editable by every
#    designer — the pre-v2 archive keeps its open semantics (no migration surprise).
# 3. Ownership TRANSFER is the manager's exclusive capability (personnel changes);
#    designers never hand sheets to each other.
# 4. The manager and reviewer can NEVER edit a sheet (matrix v2: the manager sets the
#    rules, the reviewer annotates) — transfer is metadata, not editing.
# 1. 设计者只能编辑**己有**图纸（创建者 = 归属，gpNew 时落）。
# 2. owner 为空的图纸是遗留 / 公共图纸（T-6）：所有设计者可编辑 —— v2 之前的存档保持
#    开放语义（不做迁移惊吓）。
# 3. 归属**转移**是管理者专属能力（人员变动场景）；设计者之间不可私相授受。
# 4. 管理者与校审者**永远**不能编辑图纸（矩阵 v2：管理者定规则、校审者写批注）——
#    转移是元数据操作，不是编辑。
#
# Layer: lives in `app` (application policy over core data), like GPPermissions.
# 落 `app` 层（对 core 数据的应用策略），与 GPPermissions 同层。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。


# May the SESSION user edit THIS sheet? Pure over the sheet + the static session.
# 会话用户可否编辑**这张**图纸？对图纸与静态会话的纯函数。
static func gpCanEditSheet(gpSheet: GPSheet) -> bool:
	# Role gate first (also covers forceDeny and the no-session/local bypass).
	# 先过角色闸（同时覆盖 forceDeny 与无会话 / local 旁路）。
	if not GPPermissions.gpCanDo("", GPPermissionProvider.GP_CAP_SHEET_EDIT, ""):
		return false
	# No-session / local: the legacy open semantics — OWNERSHIP IS NOT CONSULTED (the
	# no-gate experience predates ownership and must not regress into a lock).
	# 无会话 / local：遗留开放语义 —— **不问归属**（无门体验先于归属存在，绝不能退化成锁）。
	if GPPermissions.gpSessionUser == "" \
			or GPPermissions.gpSessionUser == GPPermissions.GP_LOCAL_USER:
		return true
	if gpSheet == null:
		return false
	var gpOwner: String = gpSheet.gpOwner
	# W17 D3 heal (2026-12-10): sheets created BEFORE sign-in were stamped the LITERAL
	# session identity "local" as their owner (center_area used gpSessionUser verbatim).
	# "local" is not a member — every future signed-in member was silently locked out of
	# editing (the reported "imported symbol cannot be placed in existing sheets"). The
	# guard now reads "local" as UNOWNED — the legacy open semantics, zero migration.
	# W17 D3 治愈（2026-12-10）：登录**之前**创建的图纸被把字面会话身份 "local" 戳成了
	# 归属（center_area 原样使用 gpSessionUser）。"local" 不是任何成员 —— 此后一切登录
	# 成员都被**静默**锁在编辑之外（即「导入图元放不进已有图纸」的报告）。守卫现按
	# **无主**解读 "local" —— 即遗留开放语义，零迁移。
	if gpOwner == "" or gpOwner == GPPermissions.GP_LOCAL_USER:
		return true
	return gpOwner == GPPermissions.gpSessionUser


# May the SESSION user TRANSFER this sheet's ownership? Manager-only (T-5 family:
# metadata, not drawing). / 会话用户可否转移**这张**图纸的归属？仅管理者（T-5 家族：
# 元数据操作，不是画图）。
static func gpCanTransfer() -> bool:
	return GPPermissions.gpCanDo("", GPPermissionProvider.GP_CAP_SHEET_TRANSFER, "")


# The machine-readable refusal for a failed edit (ADR-12): the ownership miss gets a
# DISTINCT tail so the UI can say "这是别人的图纸" instead of a generic role denial.
# 编辑失败时的机器可读拒绝码（ADR-12）：归属未中给**独立**尾段，使 UI 能说「这是别人的
# 图纸」而非笼统的角色拒绝。
static func gpRefusalCode(gpSheet: GPSheet) -> String:
	# A ROLE miss (manager / reviewer / forceDeny / a no-gate-less session) is generic —
	# the foreign tail is reserved for a DESIGNER who hit SOMEONE ELSE'S sheet.
	# **角色**缺失（管理者 / 校审者 / forceDeny）走笼统码 —— 「他人图纸」尾段只留给
	# 撞上**别人**图纸的**设计者**。
	if not GPPermissions.gpCanDo("", GPPermissionProvider.GP_CAP_SHEET_EDIT, ""):
		return "perm.denied_sheet_edit"
	# A no-session / local identity is not gated at all — it never legitimately refuses.
	# 无会话 / local 身份根本不受闸 —— 不存在正当拒绝。
	if GPPermissions.gpSessionUser == "" \
			or GPPermissions.gpSessionUser == GPPermissions.GP_LOCAL_USER:
		return "perm.denied_sheet_edit"
	if gpSheet != null and gpSheet.gpOwner != "" \
			and gpSheet.gpOwner != GPPermissions.GP_LOCAL_USER \
			and gpSheet.gpOwner != GPPermissions.gpSessionUser:
		return "perm.denied_sheet_edit_foreign"
	return "perm.denied_sheet_edit"


# The owner value a NEWLY created sheet should carry: the session member, or "" when the
# session is unauthenticated ("local" / ""). Never stamp "local" — it is not a member and
# would permanently lock the sheet away from every future sign-in (see the heal note above).
# 新建图纸应带的归属值：会话成员；未鉴权会话（"local" / ""）则给 ""。绝不戳 "local"
# —— 它不是成员，会把图纸永远锁在今后所有登录之外（见上方治愈注记）。
static func gpOwnerStamp() -> String:
	var gpU: String = GPPermissions.gpSessionUser
	return "" if gpU == "" or gpU == GPPermissions.GP_LOCAL_USER else gpU
