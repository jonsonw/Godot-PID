class_name GPManagerAtelierEntry
extends Button
# Copyright © 2026 Jonson Wang
# The Project Center "Symbol Atelier" tile (ADR-55 1A): navigates to the atelier screen via
# the boot router — the ONLY navigator (ADR-55 D3 channel ①). A self-contained Button subclass
# on purpose: project_manager.gd sits at its 500-line budget ceiling, so the whole entry lives
# in this file and the manager adds exactly one line to mount it (GPManagerKnowledgeEntry
# precedent, ADR-54 revision).
# 项目中心的「图元工坊」入口（ADR-55 1A）：经 boot 路由器导航到工坊屏 —— **唯一**导航者
#（ADR-55 D3 通道①）。刻意做成自包含 Button 子类：project_manager.gd 在 500 行预算顶格，
# 整个入口收进本文件，管理器只加一行挂载（GPManagerKnowledgeEntry 先例，ADR-54 修订）。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。


var _gpWired: bool = false


func _ready() -> void:
	gpBuild()


# Wire the entry. IDEMPOTENT — tests call this explicitly (headless _initialize never fires
# _ready); at real runtime _ready is the only caller.
# 接线入口。**幂等** —— 测试显式调用（headless _initialize 不触发 _ready）；真实运行时
# 只有 _ready 调用它。
func gpBuild() -> void:
	if _gpWired:
		return
	_gpWired = true
	_gpRetranslate()
	I18n.gpLocaleChanged.connect(_gpOnLocaleChanged)
	pressed.connect(_gpOnPressed)


func _exit_tree() -> void:
	I18n.gpLocaleChanged.disconnect(_gpOnLocaleChanged)


func _gpOnLocaleChanged(_gpLocale: String) -> void:
	_gpRetranslate()


func _gpRetranslate() -> void:
	text = I18n.gpTr("pc.atelier")
	tooltip_text = I18n.gpTr("pc.atelier_tip")


func _gpOnPressed() -> void:
	# Navigate via the boot router only. Honest guard: without a boot root in the tree
	# (tests, direct scene runs) the press is a NO-OP, never a crash.
	# 只经 boot 路由器导航。诚实护栏：树中无 boot 根（测试、直跑场景）时点击为**无操作**，
	# 绝不崩溃。
	var gpRouter: Node = get_tree().get_first_node_in_group(GPBootRoot.GP_BOOT_GROUP)
	if gpRouter == null:
		return
	(gpRouter as GPBootRoot).gpEnterAtelier()
