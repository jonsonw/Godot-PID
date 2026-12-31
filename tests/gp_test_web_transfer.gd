extends "res://tests/gp_test.gd"
# Copyright © 2026 Jonson Wang
#
# Web 文件通道（GPWebTransfer）的桌面可测面：特性闸、下载守卫、文件名清洗、MIME 表、
# 非 Web 拒绝路径。JS 桥的回环（选择→暂存→信号）只能在真实浏览器里跑，属真机验收。
# Desktop-testable surface of the web file channel (GPWebTransfer): feature gate, download
# guards, name sanitizing, MIME table, off-web rejection paths. The JS round trip
# (pick → stage → signal) can only run in a real browser — it is device acceptance.
#
# 陷阱备忘 / pitfall note:
# - 桌面上 JavaScriptBridge 大多数成员不可用 —— 每个入口必须有 gpIsWeb() 前置闸，
#   本套件逐一验证「非 Web 调用 = 无害拒绝」，防未来重构成桌面崩溃。
#   Most JavaScriptBridge members are unavailable off-web — every entry must sit behind a
#   gpIsWeb() gate; this suite pins "off-web call = harmless rejection" against future refactors.


func gpTestIsWebFalseOnDesktop() -> void:
	gpEq(GPWebTransfer.gpIsWeb(), false, "桌面非 Web / desktop is not web")


func gpTestDownloadGuardsOffWeb() -> void:
	var gpBytes: PackedByteArray = PackedByteArray([1, 2, 3])
	gpEq(GPWebTransfer.gpDownloadBytes("a.pid.json", gpBytes), false, "非 Web 下载拒绝 / off-web download rejected")
	gpEq(GPWebTransfer.gpDownloadBytes("", gpBytes), false, "空名拒绝 / empty name rejected")
	gpEq(GPWebTransfer.gpDownloadBytes("a.pid.json", PackedByteArray()), false, "空载荷拒绝 / empty payload rejected")
	gpEq(GPWebTransfer.gpDownloadStaged("res://project.godot"), false, "非 Web 暂存下载拒绝 / off-web staged download rejected")


func gpTestSanitizeName() -> void:
	gpEq(GPWebTransfer.gpSanitizeName("W6.pid.json"), "W6.pid.json", "正常名保留 / plain name kept")
	gpEq(GPWebTransfer.gpSanitizeName("my 项目.pid.json"), "my 项目.pid.json", "中文名保留 / CJK kept")
	gpEq(GPWebTransfer.gpSanitizeName("C:\\evil\\..\\x.pid.json"), "x.pid.json", "路径花招剥除 / path tricks stripped")
	gpEq(GPWebTransfer.gpSanitizeName("../top_secret.pid.json"), "top_secret.pid.json", "上跳路径剥除 / upward path stripped")
	gpEq(GPWebTransfer.gpSanitizeName("a:b*c?.pid.json"), "a_b_c_.pid.json", "保留字符替换 / reserved chars replaced")
	gpEq(GPWebTransfer.gpSanitizeName("///"), "unnamed.pid.json", "空名兜底 / empty fallback")


func gpTestMimeTable() -> void:
	gpEq(GPWebTransfer.gpMimeFor("w6.pid.json"), "application/json", "json MIME")
	gpEq(GPWebTransfer.gpMimeFor("图框.pdf"), "application/pdf", "pdf MIME")
	gpEq(GPWebTransfer.gpMimeFor("symbol.svg"), "image/svg+xml", "svg MIME")
	gpEq(GPWebTransfer.gpMimeFor("case.dxf"), "application/dxf", "dxf MIME")
	gpEq(GPWebTransfer.gpMimeFor("unknown.bin"), "application/octet-stream", "未知扩展回落 / unknown fallback")


func gpTestPickRejectsOffWeb() -> void:
	var gpBridge: GPWebTransfer = GPWebTransfer.new()
	var gpFailed: Array[String] = []
	gpBridge.gpPickFailed.connect(func(gpReason: String) -> void: gpFailed.append(gpReason))
	gpBridge.gpPickAndStage(PackedStringArray([".pid.json"]))
	gpEq(gpFailed.size(), 1, "非 Web 选择必须走失败信号 / off-web pick must fail via signal")
	gpEq(gpFailed[0], "not_web", "失败码为 not_web / failure code is not_web")
