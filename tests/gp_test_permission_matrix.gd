extends "res://tests/gp_test.gd"
# Headless regression tests for the permission matrix v2 (W15 B1, ADR-49 D1):
# default matrix completeness, table-driven role grants, session context, role union,
# project-level override, local/no-session bypass, unknown-capability denial, the
# forceDeny seam, and the T-1 stacked admin seed.
# 权限矩阵 v2 的 headless 回归测试（W15 B1，ADR-49 D1）：默认矩阵完备性、表驱动角色
# 授权、会话上下文、角色并集、项目级改写、local / 无会话旁路、未知能力拒、forceDeny
# 测试缝，以及 T-1 叠加种子。
#
# STATIC HYGIENE / 静态卫生：GPPermissions carries STATIC session state — every test
# resets session / matrix / seam FIRST so suites never pollute each other.
# GPPermissions 携带**静态**会话状态 —— 每个用例**先**重置会话 / 矩阵 / 测试缝，
# 套件之间绝不互相污染。


# Reset every static the gate consults. / 重置闸门 consult 的全部静态。
func _gpResetStatics() -> void:
	GPPermissions.gpForceDeny = false
	GPPermissions.gpSetProjectMatrix({})
	GPPermissions.gpClearSession()


# The default matrix grants every known capability to a non-empty role set, and an
# unknown capability has NO default (unknown denies).
# 默认矩阵给每个已知能力非空角色集；未知能力**无**默认（未知即拒）。
func gpTestDefaultMatrixCompleteness() -> void:
	_gpResetStatics()
	for gpCap in GPPermissionProvider.GP_CAP_ALL:
		var gpRoles: Array = GPPermissionProvider.gpDefaultRolesFor(gpCap)
		gpCheck(not gpRoles.is_empty(),
			"capability %s must have a non-empty default grant" % gpCap)
	gpEq(GPPermissionProvider.gpDefaultRolesFor("perm.typo").size(), 0,
		"an unknown capability must have no default grant")
	gpEq(GPPermissionProvider.GP_CAP_ALL.size(), 21,
		"the capability vocabulary must stay frozen at 20 (ADR-49 D1)")


# Table-driven spot checks of the three roles against the matrix shape the user chose.
# 对用户拍板的矩阵形态做三角色的表驱动抽查。
func gpTestMatrixShape() -> void:
	_gpResetStatics()
	var gpCases: Array = [
		# [capability, manager, designer, reviewer] / [能力, 管理者, 设计者, 校审者]
		[GPPermissionProvider.GP_CAP_PROJECT_INFO, true, false, false],
		[GPPermissionProvider.GP_CAP_PROJECT_STANDARD, true, false, false],
		[GPPermissionProvider.GP_CAP_LIBRARY_IMPORT, true, false, false],
		[GPPermissionProvider.GP_CAP_MEMBERS_MANAGE, true, false, false],
		[GPPermissionProvider.GP_CAP_FILE_ENCRYPT, true, false, false],
		[GPPermissionProvider.GP_CAP_PERMISSION_MATRIX, true, false, false],
		[GPPermissionProvider.GP_CAP_SHEET_CREATE, false, true, false],
		[GPPermissionProvider.GP_CAP_SHEET_DELETE, true, false, false],
		[GPPermissionProvider.GP_CAP_SHEET_EDIT, false, true, false],
		[GPPermissionProvider.GP_CAP_SHEET_TRANSFER, true, false, false],
		[GPPermissionProvider.GP_CAP_PROJECT_RENUMBER, true, false, false],
		[GPPermissionProvider.GP_CAP_TAG_GENERATE, false, true, false],
		[GPPermissionProvider.GP_CAP_DRC_RUN, true, true, true],
		[GPPermissionProvider.GP_CAP_AUDIT_READ, true, true, true],
		[GPPermissionProvider.GP_CAP_SUBMIT_REVIEW, false, true, false],
		[GPPermissionProvider.GP_CAP_REVIEW_ANNOTATE, false, false, true],
		[GPPermissionProvider.GP_CAP_REVIEW_CLOSE, false, false, true],
		[GPPermissionProvider.GP_CAP_REVIEW_SIGNOFF, false, false, true],
		[GPPermissionProvider.GP_CAP_REVIEW_EXPORT, true, false, true],
		[GPPermissionProvider.GP_CAP_ISSUE_EXPORT, true, true, false],
		[GPPermissionProvider.GP_CAP_CROSS_LINK, false, true, false],
	]
	var gpRoleKeys: Array[String] = [GPPermissionProvider.GP_ROLE_MANAGER,
		GPPermissionProvider.GP_ROLE_DESIGNER, GPPermissionProvider.GP_ROLE_REVIEWER]
	for gpCase in gpCases:
		var gpCap: String = str((gpCase as Array)[0])
		for gpI in range(3):
			GPPermissions.gpSetSession("u-" + gpRoleKeys[gpI],
				[gpRoleKeys[gpI]] as Array[String])
			gpEq(GPPermissions.gpCanDo("", gpCap, ""), bool((gpCase as Array)[gpI + 1]),
				"%s as %s" % [gpCap, gpRoleKeys[gpI]])
	_gpResetStatics()


# Session context: explicit user must match the session; a third-party ask is denied.
# 会话上下文：显式用户必须匹配会话；替第三人提问被如实拒。
func gpTestSessionContext() -> void:
	_gpResetStatics()
	GPPermissions.gpSetSession("zhang", ["designer"] as Array[String])
	gpCheck(GPPermissions.gpCanDo("", GPPermissionProvider.GP_CAP_SHEET_EDIT, ""),
		"an empty user must ask the session")
	gpCheck(GPPermissions.gpCanDo("zhang", GPPermissionProvider.GP_CAP_SHEET_EDIT, ""),
		"the session user asking by name must pass")
	gpCheck(not GPPermissions.gpCanDo("li", GPPermissionProvider.GP_CAP_SHEET_EDIT, ""),
		"asking about a third party must be denied")
	gpEq(GPPermissions.gpSessionRoles().size(), 1, "the session must carry one role")
	_gpResetStatics()


# Roles stack by union: the T-1 stacked admin is BOTH manager and designer.
# 角色按并集叠加：T-1 的叠加 admin 同时是 manager 与 designer。
func gpTestRoleUnion() -> void:
	_gpResetStatics()
	GPPermissions.gpSetSession("admin", ["manager", "designer"] as Array[String])
	gpCheck(GPPermissions.gpCanDo("", GPPermissionProvider.GP_CAP_PROJECT_STANDARD, ""),
		"the stacked admin must pass the manager capability")
	gpCheck(GPPermissions.gpCanDo("", GPPermissionProvider.GP_CAP_SHEET_EDIT, ""),
		"the stacked admin must pass the designer capability")
	_gpResetStatics()


# No session / "local" identity: everything allowed (open-source zero disturbance).
# 无会话 / "local" 身份：一切允许（开源零打扰）。
func gpTestLocalBypass() -> void:
	_gpResetStatics()
	gpCheck(GPPermissions.gpCanDo("", GPPermissionProvider.GP_CAP_SHEET_EDIT, ""),
		"no session must allow everything")
	gpCheck(GPPermissions.gpCanDo("", GPPermissionProvider.GP_CAP_PROJECT_STANDARD, ""),
		"no session must allow schema too")
	GPPermissions.gpSetSession("local", [] as Array[String])
	gpCheck(GPPermissions.gpCanDo("", GPPermissionProvider.GP_CAP_FILE_ENCRYPT, ""),
		"the local identity must allow everything")
	_gpResetStatics()


# Project-level rewrite: override wins over the default; an empty grant list denies
# everyone; malformed entries are dropped.
# 项目级改写：改写优先于默认；空授权列表全员拒；畸形条目丢弃。
func gpTestProjectMatrixOverride() -> void:
	_gpResetStatics()
	GPPermissions.gpSetProjectMatrix({
		GPPermissionProvider.GP_CAP_REVIEW_ANNOTATE: ["manager"],
		GPPermissionProvider.GP_CAP_DRC_RUN: [],
		"perm.typo": ["manager"],
		"not.a.capability": "junk",
	})
	GPPermissions.gpSetSession("wang", ["manager"] as Array[String])
	gpCheck(GPPermissions.gpCanDo("", GPPermissionProvider.GP_CAP_REVIEW_ANNOTATE, ""),
		"the override must grant annotate to the manager")
	GPPermissions.gpSetSession("li", ["designer"] as Array[String])
	gpCheck(not GPPermissions.gpCanDo("", GPPermissionProvider.GP_CAP_REVIEW_ANNOTATE, ""),
		"the override must take annotate away from the designer")
	gpCheck(GPPermissions.gpCanDo("", GPPermissionProvider.GP_CAP_SHEET_EDIT, ""),
		"a capability absent from the override must fall back to the default")
	GPPermissions.gpSetSession("wang", ["manager"] as Array[String])
	gpCheck(not GPPermissions.gpCanDo("", GPPermissionProvider.GP_CAP_DRC_RUN, ""),
		"an empty override grant must deny everyone")
	_gpResetStatics()


# An unknown capability denies EVEN for the manager (a typo must not grant).
# 未知能力对管理者也拒（拼错不得授权）。
func gpTestUnknownCapabilityDenies() -> void:
	_gpResetStatics()
	GPPermissions.gpSetSession("admin", ["manager", "designer"] as Array[String])
	gpCheck(not GPPermissions.gpCanDo("", "perm.typo", ""),
		"an unknown capability must deny even the stacked admin")
	_gpResetStatics()


# The legacy gates map onto their capabilities (designer edits props, manager owns
# schema); the local session keeps them all open.
# 六道既有闸映射到各自能力（设计者改条目，管理者掌 schema）；local 会话全开。
func gpTestLegacyGateMapping() -> void:
	_gpResetStatics()
	GPPermissions.gpSetSession("zhang", ["designer"] as Array[String])
	gpCheck(GPPermissions.gpCanEditProps(), "the designer must edit instance props")
	gpCheck(not GPPermissions.gpCanEditSchema(), "the designer must not edit schema")
	gpCheck(not GPPermissions.gpCanManageMembers(), "the designer must not manage members")
	gpCheck(not GPPermissions.gpCanEncrypt(), "the designer must not encrypt")
	GPPermissions.gpSetSession("wang", ["manager"] as Array[String])
	gpCheck(GPPermissions.gpCanEditSchema(), "the manager must edit schema")
	gpCheck(not GPPermissions.gpCanEditProps(),
		"the manager must not edit props (matrix v2: no sheet editing)")
	gpCheck(GPPermissions.gpCanEncrypt(), "the manager must encrypt")
	gpCheck(GPPermissions.gpCanRewriteMatrix(), "the manager must rewrite the matrix")
	_gpResetStatics()


# REVERSE VERIFICATION of the test seam: inject the deny -> EVERY gate denies (even
# the local bypass) -> restore -> green again. A gate that cannot fail is not a gate.
# 测试缝的**反向验证**：注入拒绝 -> 所有闸都拒（连 local 旁路也拒）-> 还原 -> 回绿。
# 不可能失败的闸不配叫闸。
func gpTestForceDenySeam() -> void:
	_gpResetStatics()
	GPPermissions.gpForceDeny = true
	gpCheck(not GPPermissions.gpCanDo("", GPPermissionProvider.GP_CAP_DRC_RUN, ""),
		"force deny must deny a granted capability")
	GPPermissions.gpSetSession("local", [] as Array[String])
	gpCheck(not GPPermissions.gpCanDo("", GPPermissionProvider.GP_CAP_SHEET_EDIT, ""),
		"force deny must deny even the local bypass")
	gpCheck(not GPPermissions.gpCanEditProps(), "force deny must deny the legacy gates")
	GPPermissions.gpForceDeny = false
	_gpResetStatics()
	gpCheck(GPPermissions.gpCanDo("", GPPermissionProvider.GP_CAP_SHEET_EDIT, ""),
		"after restore the no-session bypass must be green again")


# T-1: the shipped seed carries the STACKED roles so a fresh archive is usable.
# T-1：出厂种子携带**叠加**角色，使新存档开箱可用。
func gpTestSeedStackedRoles() -> void:
	_gpResetStatics()
	var gpMembers: Array = []
	GPCMemberRoster.gpSeedAdmin(gpMembers)
	var gpRoles: Variant = (gpMembers[0] as Dictionary).get("roles", null)
	gpCheck(gpRoles is Array and (gpRoles as Array).has("manager"),
		"the seed must carry the manager role")
	gpCheck(gpRoles is Array and (gpRoles as Array).has("designer"),
		"the seed must carry the designer role (T-1)")
	GPPermissions.gpSetSession("admin", ["manager", "designer"] as Array[String])
	gpCheck(GPPermissions.gpCanDo("", GPPermissionProvider.GP_CAP_SHEET_EDIT, ""),
		"the seeded admin must be able to draw a fresh archive")
	_gpResetStatics()
