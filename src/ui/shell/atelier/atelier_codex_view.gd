class_name GPAtelierCodexView
extends Control
# Copyright © 2026 Jonson Wang
# The CODEX view of the atelier (ADR-55 1A): the SAME content as the standalone codex dialog
# (GPKnowledgeCodex), embedded full-bleed inside the atelier shell tab. Reuse is TOTAL — zero
# codex logic is duplicated here; this file only collects the packs and mounts the content.
# 工坊的图鉴视图（ADR-55 1A）：与独立图鉴弹窗（GPKnowledgeCodex）**同一份内容**，全幅嵌入
# 工坊外壳标签页。复用是**彻底的** —— 本文件零图鉴逻辑复制；只负责聚合卡包与挂载内容。
#
# Opening this view MARKS THE COLLECTION SEEN (same semantics as the dialog: ADR-54 batch C)
# — no host passed, so no menu badge refresh (the atelier has no menu bar).
# 打开本视图即**视为已读**（与弹窗同语义：ADR-54 批次 C）—— 不传宿主，故无菜单徽标刷新
#（工坊没有菜单栏）。
#
# S2 pin: this file is a screen — no shell-contract member, no canvas/document imports.
# S2 钉：本文件是屏幕 —— 无外壳契约成员，零画布 / 文档引入。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。


func _ready() -> void:
	gpBuild()


# Build the view. IDEMPOTENT — tests call this explicitly (headless _initialize never fires
# _ready); at real runtime _ready is the only caller.
# 构建本视图。**幂等** —— 测试显式调用（headless _initialize 不触发 _ready）；真实运行时
# 只有 _ready 调用它。
func gpBuild() -> void:
	if get_child_count() > 0:
		return
	gpBuildContent()


# Deterministic rebuild (batch 1C wiring: the card forge's gpSaved triggers this so a freshly
# written pack shows up WITHOUT reopening the screen). Immediate free — NOT queue_free — because
# under the headless test runner no frame ever runs and the stale content would survive the
# rebuild guard.
# 确定性重建（批次 1C 接线：卡牌制作的 gpSaved 触发本方法，新写入的卡包**无需重开工坊屏**
# 即可显示）。立即 free —— **不是** queue_free —— headless 测试运行器下没有任何帧会跑，
# 残留内容会卡死重建闸。
func gpRebuild() -> void:
	for gpC in get_children():
		remove_child(gpC)
		(gpC as Node).free()
	gpBuildContent()


func gpBuildContent() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Batch 3C: capture the unseen ids BEFORE gpMarkSeen drains them — the cards they name
	# newly crossed the unlock boundary and celebrate on open (same semantics as the dialog).
	# 批次 3C：在 gpMarkSeen 排空**之前**捕获未读 ids —— 其点名的卡新近跨过解锁边界，
	# 打开即庆祝（与弹窗同语义）。
	var gpNew: PackedStringArray = Settings.gpCodexUnseen.duplicate()
	GPKnowledgeCodex.gpMarkSeen(null)
	var gpReport: Dictionary = GPKnowledgeStore.gpCollectAll()
	var gpContent: Control = GPKnowledgeCodex.gpBuildContent(
			gpReport.get("packs", []) as Array[GPKnowledgePack],
			gpReport.get("skipped", PackedStringArray()) as PackedStringArray, "", null,
			gpNew)
	# Full-bleed: the content root ships with a design floor (800x540); the anchors take over
	# the size while that minimum stays as the floor.
	# 全幅：内容根自带设计下限（800x540）；锚点接管实际尺寸，最小值仍保底。
	gpContent.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(gpContent)
