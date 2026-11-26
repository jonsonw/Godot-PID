class_name GPPermissionProvider
extends RefCounted
# Copyright © 2026 Jonson Wang
# The FROZEN permission interface + capability vocabulary + default three-role matrix
# (ADR-40 D5 signature freeze; ADR-49 D1 matrix v2; W15 B1).
# **冻结**的权限接口 + 能力词表 + 默认三角色矩阵（ADR-40 D5 签名冻结；ADR-49 D1 矩阵 v2；
# W15 B1）。
#
# WHAT LIVES HERE / 本文件的职责：
# The signature `gpCanDo(gpUser, gpCapability, gpTarget) -> bool` was frozen in the v4
# container long before any implementation existed (project_container_v4.gd header note).
# This file is the CORE side of that contract: the capability vocabulary (machine-code
# tails per ADR-12) and the DEFAULT matrix. The JUDGEMENT (session context, project-level
# overrides, role union) lives in app/permissions.gd — core stays policy-free so a
# commercial addon can inject a different provider later.
# `gpCanDo(gpUser, gpCapability, gpTarget) -> bool` 的签名早在任何实现存在之前就冻结在
# v4 容器头部注释里。本文件是该契约的 **core 侧**：能力词表（ADR-12 机器码尾段）与**默认**
# 矩阵。**判定**（会话上下文、项目级改写、角色并集）在 app/permissions.gd —— core 不含
# 策略，商业版 addon 日后可注入不同 provider。
#
# LAYER RULE / 分层约束：pure static, zero autoload / FileAccess; headless-testable.
# 纯静态，零 autoload / FileAccess；headless 可测。

# Roles (vocabulary frozen with the v4 container: GPProjectContainerV4.GP_ROLES).
# 角色（词表与 v4 容器冻结一致）。
const GP_ROLE_MANAGER: String = "manager"
const GP_ROLE_DESIGNER: String = "designer"
const GP_ROLE_REVIEWER: String = "reviewer"

# ==================== capability vocabulary / 能力词表 ====================
# Each string IS the machine-code tail (refusal = "perm.denied_<capability>", ADR-12).
# 每个字符串即机器码尾段（拒绝码 = "perm.denied_<capability>"，ADR-12）。

# Project metadata: info dialog / rename / delete / archive-level facts.
# 项目元数据：信息对话框 / 改名 / 删除 / 存档级事实。
const GP_CAP_PROJECT_INFO: String = "project.info"
# Project rules: numbering categories, tag tables, classification maps, symbol schema.
# 项目规则：编号类别 / 代号表 / 分类映射 / 符号库 schema。
const GP_CAP_PROJECT_STANDARD: String = "project.standard"
# Symbol library / standard pack import and symbol creation.
# 图元库 / 标准包导入与符号创建。
const GP_CAP_LIBRARY_IMPORT: String = "library.import"
# Member roster management (add / credential / roles / enable / remove).
# 成员名单管理（增 / 凭据 / 角色 / 启停 / 移除）。
const GP_CAP_MEMBERS_MANAGE: String = "members.manage"
# Encryption on / change / off (ADR-41 D6; manager-only).
# 加密开启 / 改密 / 关闭（ADR-41 D6；仅管理者）。
const GP_CAP_FILE_ENCRYPT: String = "file.encrypt"
# Project-level permission matrix rewrite (who may rewrite the matrix).
# 项目级权限矩阵改写（谁可改写矩阵）。
const GP_CAP_PERMISSION_MATRIX: String = "permission.matrix"
# Create a new sheet (ownership attaches to the creator, ADR-49 D2).
# 新建图纸（归属随创建者，ADR-49 D2）。
const GP_CAP_SHEET_CREATE: String = "sheet.create"
# Edit a sheet / its properties. ROLE-level answer only; the TARGET (sheet ownership)
# gate is the app-layer ownership guard (ADR-49 D2).
# 编辑图纸 / 属性。此处只答**角色级**；**目标**（图纸归属）闸在 app 层归属守卫
#（ADR-49 D2）。
const GP_CAP_SHEET_EDIT: String = "sheet.edit"
# Transfer a sheet's ownership (manager-only, personnel changes).
# 转移图纸归属（仅管理者，人员变动场景）。
const GP_CAP_SHEET_TRANSFER: String = "sheet.transfer"
# Delete a sheet (2026-11-26 user ruling: manager-ONLY — deletion is irreversible and
# cascades across sheets; designers create, managers delete).
# 删除图纸（2026-11-26 用户拍板：**仅管理者** —— 删除不可逆且跨图纸级联；设计者建图，
# 管理者删图）。
const GP_CAP_SHEET_DELETE: String = "sheet.delete"
# PROJECT-WIDE renumbering of sheets / tags (a RULES-layer operation; manager-only per
# T-5 — it rewrites every designer's sheets).
# 全工程位号 / 图号重编（规则层操作；按 T-5 仅管理者 —— 它改写所有设计者的图纸）。
const GP_CAP_PROJECT_RENUMBER: String = "project.renumber"
# Tag generation INSIDE one's own sheets (ownership enforced via the sheet.edit gate).
# 在**己有**图纸内生成位号（归属经 sheet.edit 闸执行）。
const GP_CAP_TAG_GENERATE: String = "tag.generate"
# Run DRC (a read-class operation — everyone may).
# 运行 DRC（读类操作 —— 人人可跑）。
const GP_CAP_DRC_RUN: String = "drc.run"
# Read the audit log (reviewer/designer see their own entries per the panel's filter).
# 读审计日志（校审者 / 设计者按面板过滤看本人条目）。
const GP_CAP_AUDIT_READ: String = "audit.read"
# Submit one's own sheets for review.
# 提交自己的图纸送审。
const GP_CAP_SUBMIT_REVIEW: String = "submit.review"
# Raise a review annotation (reviewer-only).
# 提出校审批注（仅校审者）。
const GP_CAP_REVIEW_ANNOTATE: String = "review.annotate"
# Close / reopen a review comment (reviewer-only — the designer can NEVER self-close,
# ADR-49 D3 trust anchor).
# 关闭 / 重开校审意见（仅校审者 —— 设计者**永远**不能自证闭环，ADR-49 D3 信任锚点）。
const GP_CAP_REVIEW_CLOSE: String = "review.close"
# Sign off a review level (confirm-no-issues or comments-closed), per assigned level.
# 签出校审级（确认无意见或意见全闭），按指派级。
const GP_CAP_REVIEW_SIGNOFF: String = "review.signoff"
# Export the review record workbook.
# 导出校审记录表。
const GP_CAP_REVIEW_EXPORT: String = "review.export"
# Project-level ISSUE exports: atlas publication / DEXPI (gated by issue.gate, ADR-49
# D4/D5). Single-sheet designer drafts are NOT gated and do not ask this capability.
# 项目级出图导出：图册出版 / DEXPI（受 issue.gate，ADR-49 D4/D5）。设计者单图 draft
# **不受闸**、不问此能力。
const GP_CAP_ISSUE_EXPORT: String = "issue.export"
# Create a cross-sheet link (the link store is a container-level shared array; sheets
# are untouched, ADR-49 D2 / T-2).
# 创建跨图连线（link store 是容器级共享数组；图纸零写入，ADR-49 D2 / T-2）。
const GP_CAP_CROSS_LINK: String = "cross.link"

# All capabilities in one place (the matrix tests enumerate over this).
# 全部能力集中于此（矩阵测试对本表全枚举）。
const GP_CAP_ALL: Array[String] = [
	GP_CAP_PROJECT_INFO, GP_CAP_PROJECT_STANDARD, GP_CAP_LIBRARY_IMPORT,
	GP_CAP_MEMBERS_MANAGE, GP_CAP_FILE_ENCRYPT, GP_CAP_PERMISSION_MATRIX,
	GP_CAP_SHEET_CREATE, GP_CAP_SHEET_EDIT, GP_CAP_SHEET_TRANSFER,
	GP_CAP_SHEET_DELETE, GP_CAP_PROJECT_RENUMBER, GP_CAP_TAG_GENERATE, GP_CAP_DRC_RUN,
	GP_CAP_AUDIT_READ, GP_CAP_SUBMIT_REVIEW, GP_CAP_REVIEW_ANNOTATE,
	GP_CAP_REVIEW_CLOSE, GP_CAP_REVIEW_SIGNOFF, GP_CAP_REVIEW_EXPORT,
	GP_CAP_ISSUE_EXPORT, GP_CAP_CROSS_LINK,
]


# The DEFAULT matrix (ADR-49 D1): capability -> the roles granted it. Roles STACK by
# union (D3 of ADR-40): a member carrying ["manager", "designer"] gets both sets.
# 默认矩阵（ADR-49 D1）：能力 -> 被授予的角色。角色按**并集**叠加（ADR-40 D3）：
# 携带 ["manager", "designer"] 的成员取两集合之并。
# Returns a fresh Dictionary each call — callers may mutate their copy freely.
# 每次返回**新**字典 —— 调用方可自由改写自己的副本。
static func gpDefaultMatrix() -> Dictionary:
	return {
		GP_CAP_PROJECT_INFO: [GP_ROLE_MANAGER],
		GP_CAP_PROJECT_STANDARD: [GP_ROLE_MANAGER],
		GP_CAP_LIBRARY_IMPORT: [GP_ROLE_MANAGER],
		GP_CAP_MEMBERS_MANAGE: [GP_ROLE_MANAGER],
		GP_CAP_FILE_ENCRYPT: [GP_ROLE_MANAGER],
		GP_CAP_PERMISSION_MATRIX: [GP_ROLE_MANAGER],
		GP_CAP_SHEET_CREATE: [GP_ROLE_DESIGNER],
		GP_CAP_SHEET_EDIT: [GP_ROLE_DESIGNER],
		GP_CAP_SHEET_TRANSFER: [GP_ROLE_MANAGER],
		GP_CAP_SHEET_DELETE: [GP_ROLE_MANAGER],
		GP_CAP_PROJECT_RENUMBER: [GP_ROLE_MANAGER],
		GP_CAP_TAG_GENERATE: [GP_ROLE_DESIGNER],
		GP_CAP_DRC_RUN: [GP_ROLE_MANAGER, GP_ROLE_DESIGNER, GP_ROLE_REVIEWER],
		GP_CAP_AUDIT_READ: [GP_ROLE_MANAGER, GP_ROLE_DESIGNER, GP_ROLE_REVIEWER],
		GP_CAP_SUBMIT_REVIEW: [GP_ROLE_DESIGNER],
		GP_CAP_REVIEW_ANNOTATE: [GP_ROLE_REVIEWER],
		GP_CAP_REVIEW_CLOSE: [GP_ROLE_REVIEWER],
		GP_CAP_REVIEW_SIGNOFF: [GP_ROLE_REVIEWER],
		GP_CAP_REVIEW_EXPORT: [GP_ROLE_MANAGER, GP_ROLE_REVIEWER],
		GP_CAP_ISSUE_EXPORT: [GP_ROLE_MANAGER, GP_ROLE_DESIGNER],
		GP_CAP_CROSS_LINK: [GP_ROLE_DESIGNER],
	}


# Lookup one capability's default granted roles ([] when unknown — unknown capability
# denies; a gate that answers "yes" to a typo is not a gate).
# 查一个能力的默认授权角色（未知能力返回 [] —— 未知即拒；对拼错的能力答「可」的闸
# 不配叫闸）。
static func gpDefaultRolesFor(gpCapability: String) -> Array:
	var gpMatrix: Dictionary = gpDefaultMatrix()
	var gpRaw: Variant = gpMatrix.get(gpCapability, null)
	if gpRaw is Array:
		return gpRaw as Array
	return []
