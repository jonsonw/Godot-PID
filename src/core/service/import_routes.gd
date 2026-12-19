class_name GPSymbolImportRoutes
extends RefCounted
# Copyright © 2026 Jonson Wang
# The import wizard's route table (W18 T2, ADR-52 D3) — a PURE CORE, string-only classifier.
# It never touches FileAccess (io discipline) and never builds widgets (ui discipline): the
# wizard and the tests both consume it as data, and the router can be pinned by tests without
# instantiating any Window.
# 导入向导的路由表（W18 T2，ADR-52 D3）—— **core 纯**、纯字符串分类器。绝不碰 FileAccess
#（io 纪律）、绝不建控件（ui 纪律）：向导与测试都把它当数据消费，测试钉路由无需实例化任何窗口。
#
# Route kinds / 路由类别:
#   json / svg1 / svgn  -> import paths (single hand-off / T1 batch)
#   dxf                 -> import path since W18 task 4 (in-app parse; CLI guidance on failure)
#   dwg / pdf / bitmap / unknown / mixed -> guidance or honest refusal
# NEVER a dead end: every kind maps to an actionable message in the wizard.
# 永不死路：每个类别都对应向导里一条可行动的文案。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# Bitmap extensions: refused with guidance — Core does no image tracing (ADR-52 D2).
# 位图扩展名：拒绝并指引 —— Core 不做图片识别（ADR-52 D2）。
const GP_BITMAP_EXTS: Array[String] = ["png", "jpg", "jpeg", "bmp", "gif", "webp", "tga"]


# Extension classifier (pure string logic). / 扩展名分类（纯字符串逻辑）。
static func gpKind(gpPath: String) -> String:
	var gpExt: String = gpPath.get_extension().to_lower()
	if gpExt == "json":
		return "json"
	if gpExt == "svg":
		return "svg"
	if gpExt == "dxf":
		return "dxf"
	if gpExt == "dwg":
		return "dwg"
	if gpExt == "pdf":
		return "pdf"
	if GP_BITMAP_EXTS.has(gpExt):
		return "bitmap"
	return "unknown"


# Route N picked/dropped paths to exactly one action. ANY unsupported file blocks the batch
# honestly (first offender names the route) — never a silent partial import.
# 把选中的 N 个路径路由到唯一动作。任一不支持的文件**诚实阻断**整批（首个违规者命名路由）——
# 绝不静默部分导入。
static func gpRoute(gpPaths: PackedStringArray) -> Dictionary:
	var gpNSvg: int = 0
	var gpNJson: int = 0
	var gpFirstSvg: String = ""
	var gpFirstJson: String = ""
	for gpP in gpPaths:
		var gpKind: String = gpKind(gpP)
		match gpKind:
			"svg":
				gpNSvg += 1
				if gpFirstSvg == "":
					gpFirstSvg = gpP
			"json":
				gpNJson += 1
				if gpFirstJson == "":
					gpFirstJson = gpP
			_:
				return {"kind": gpKind, "path": gpP}
	if gpNJson == 1 and gpNSvg == 0:
		return {"kind": "json", "path": gpFirstJson}
	if gpNSvg >= 1 and gpNJson == 0:
		if gpNSvg == 1:
			return {"kind": "svg1", "path": gpFirstSvg}
		return {"kind": "svgn", "path": gpFirstSvg}
	return {"kind": "mixed", "path": ""}


# File stem without directories or the final suffix (display-name seed for batch rows).
# 去掉目录与末段后缀的文件名主干（批量行的显示名种子）。
static func gpStem(gpPath: String) -> String:
	var gpBase: String = gpPath.get_file()
	var gpDot: int = gpBase.rfind(".")
	if gpDot > 0:
		gpBase = gpBase.substr(0, gpDot)
	return gpBase
