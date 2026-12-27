class_name GPManagerKnowledgeEntry
extends Button
# Copyright © 2026 Jonson Wang
# The manager-host "Knowledge Codex" entry (ADR-55 batch 2D: MAIN-INTERFACE routing). The
# codex IS a tab of the atelier main screen, so this press NAVIGATES via the boot router
# (gpEnterAtelier({}, "codex")) — the same shape as GPManagerAtelierEntry — instead of
# opening the legacy popup dialog. Collection progress is GLOBAL user state (Settings),
# independent of any open project, so the Project Center is where the loop is visible
# BEFORE any sheet opens. A self-contained Button subclass on purpose: project_manager.gd
# sits at its 500-line budget ceiling, so the whole entry lives in this file and the
# manager adds exactly one line to mount it (GPManagerSymbolImportEntry precedent, ADR-51 D7).
# 管理器宿主的「知识图库」入口（ADR-55 批次 2D：**主界面路由**）。图库本就是工坊主界面的
# 一个标签，故点击**换屏**——经 boot 路由器 gpEnterAtelier({}, "codex")，与
# GPManagerAtelierEntry 同一形态——而不再打开旧弹窗。收集进度是**全局用户状态**
#（Settings），不依赖任何打开的工程，故项目中心页是「开图纸之前」就能看见收集循环的
# 落点。刻意做成自包含 Button 子类：project_manager.gd 已在 500 行预算顶格，整个入口
# 收进本文件，管理器只加一行挂载（GPManagerSymbolImportEntry 先例，ADR-51 D7）。
#
# The POPUP dialog remains for the DRAWING app's contextual entries only (help_codex menu,
# property-panel footer, gp_open_codex_for_ref): those open over an active sheet and
# navigation would destroy the drawing session.
# **弹窗**仅保留给绘图应用的**上下文入口**（help_codex 菜单、属性面板底钮、
# gp_open_codex_for_ref）：它们叠在活动图纸上打开，换屏会毁掉绘图会话。
#
# Honest guard: without a boot root in the tree (tests, direct scene runs) the press is a
# NO-OP, never a crash. / 诚实守卫：树内无 boot 根（测试、直接场景运行）时点击是无操作，
# 绝不崩溃。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。


func _ready() -> void:
	_gpRetranslate()
	I18n.gpLocaleChanged.connect(_gpOnLocaleChanged)
	pressed.connect(_gpOnPressed)


func _exit_tree() -> void:
	I18n.gpLocaleChanged.disconnect(_gpOnLocaleChanged)


func _gpOnLocaleChanged(_gpLocale: String) -> void:
	_gpRetranslate()


func _gpRetranslate() -> void:
	text = I18n.gpTr("pc.knowledge_codex")
	tooltip_text = I18n.gpTr("pc.knowledge_codex_tip")


func _gpOnPressed() -> void:
	var gpRouter: Node = get_tree().get_first_node_in_group(GPBootRoot.GP_BOOT_GROUP)
	if gpRouter == null:
		return
	(gpRouter as GPBootRoot).gpEnterAtelier({}, "codex")
