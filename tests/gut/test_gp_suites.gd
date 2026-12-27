extends GutTest
# Bridge: run the pre-existing GPGTest suites (tests/gp_test_*.gd) from inside GUT.
# 桥接：在 GUT 内驱动本仓库既有的 GPGTest 套件（tests/gp_test_*.gd）。
#
# Why this exists / 为何存在：
#   G-PID 在引入 GUT 之前已有 21 套自研 GPGTest 套件（443 条断言）。它们 `extends GPGTest`
#   且方法命名为 gpTest*，与 GUT 的 `extends GutTest` + test_* 约定不兼容。
#   全量改写成本高、回归风险大，因此用一个 GUT 测试脚本反射驱动它们：
#   每个 gpTest* 方法折算为一条 GUT 断言（失败数为 0），具体哪条断言失败仍由
#   GPGTest 基类的 push_error / print 输出，可精确定位。
#
# Trade-off / 权衡：
#   报告粒度是「套件方法级」而非「单条断言级」——GUT 侧看到的是 60+ 条方法断言，
#   而非 443 条；换来的是零改动复用既有资产。新写的测试请直接用 GUT 原生写法。

const GP_SUITE_DIR: String = "res://tests"
const GP_SUITE_PREFIX: String = "gp_test_"
const GP_METHOD_PREFIX: String = "gpTest"
# Expected suite count; bump when a new gp_test_*.gd is added.
# 预期套件数量；新增 gp_test_*.gd 时同步 +1。
# 74 = 73 + gp_test_frame_geometry.gd (Rev.3 stage 0a).
# 74 = 73 + gp_test_frame_geometry.gd（Rev.3 阶段 0a）。
# 75 = 74 + gp_test_frame_grip.gd (Rev.3 stage 0c).
# 75 = 74 + gp_test_frame_grip.gd（Rev.3 阶段 0c）。
# 76 = 75 + gp_test_translate_sheet.gd (Rev.3 stage 0d).
# 76 = 75 + gp_test_translate_sheet.gd（Rev.3 阶段 0d）。
# 77 = 76 + gp_test_title_block_grip.gd (Rev.3 stage 1).
# 77 = 76 + gp_test_title_block_grip.gd（Rev.3 阶段 1）。
# 80 = 79 + gp_test_symbol_policy.gd (Rev.3 stage 2 policy fields + generator registry).
# 80 = 79 + gp_test_symbol_policy.gd（Rev.3 阶段 2 策略字段 + 生成器注册表）。
# 81 = 80 + gp_test_table_grid.gd (Rev.3 stage 3 equipment data table, GENERATOR:grid).
# 81 = 80 + gp_test_table_grid.gd（Rev.3 阶段 3 设备参数表，GENERATOR:grid）。
# 82 = 81 + gp_test_print_model.gd (Rev.3 stage 4 print model, DXF/PDF common ground).
# 82 = 81 + gp_test_print_model.gd（Rev.3 阶段 4 打印模型，DXF/PDF 共同地基）。
# 84 = 83 + gp_test_pdf_export.gd (Rev.3 stage 4 PDF writer, subset-embedded CJK font).
# 84 = 83 + gp_test_pdf_export.gd（Rev.3 阶段 4 PDF 写出器，子集内嵌中文字体）。
# 85 = 84 + gp_test_deliverable_model.gd (P1: four Excel deliverable row sets).
# 86 = 85 + gp_test_xlsx_engine.gd (P2: XML/ZIP/OOXML/sheet builder).
# 88 = 86 + gp_test_xlsx_template.gd + gp_test_xlsx_export.gd (P3: binding + fill/export).
# 89 = 88 + gp_test_xlsx_default_templates.gd (P4: shipped template assets).
# 90 = 89 + gp_test_xlsx_dialog_helpers.gd (P5: dialog helpers/prefs).
# 92 = 90 + gp_test_xlsx_import.gd + gp_test_apply_list_changes.gd (P6: read-back/undo).
# 85 = 84 + gp_test_deliverable_model.gd（P1：四类 Excel 交付行集）。
# 86 = 85 + gp_test_xlsx_engine.gd（P2：XML/ZIP/OOXML/工作表构建）。
# 88 = 86 + gp_test_xlsx_template.gd + gp_test_xlsx_export.gd（P3：绑定 + 填充/导出）。
# 89 = 88 + gp_test_xlsx_default_templates.gd（P4：随包模板资产）。
# 90 = 89 + gp_test_xlsx_dialog_helpers.gd（P5：对话框辅助/偏好）。
# 92 = 90 + gp_test_xlsx_import.gd + gp_test_apply_list_changes.gd（P6：回读/撤销）。
# 94 = 92 + gp_test_outline_panel.gd + gp_test_symbol_motion.gd (R1 层级大纲 / R3 视图层动效).
# 94 = 92 + gp_test_outline_panel.gd + gp_test_symbol_motion.gd（R1 层级大纲 / R3 视图层动效）。
# 95 = 94 + gp_test_shape_props.gd (A2 注释图形属性面板).
# 95 = 94 + gp_test_shape_props.gd（A2 注释图形属性面板）。
# 96 = 95 + gp_test_node_orient.gd (A4 旋转 / 镜像入口).
# 96 = 95 + gp_test_node_orient.gd（A4 旋转 / 镜像入口）。
# 97 = 96 + gp_test_ui_reachability.gd (A5 圆弧按钮 / 工具可达性).
# 97 = 96 + gp_test_ui_reachability.gd（A5 圆弧按钮 / 工具可达性）。
# 98 = 97 + gp_test_clipboard.gd (A6 跨图纸复制 / 粘贴).
# 98 = 97 + gp_test_clipboard.gd（A6 跨图纸复制 / 粘贴）。
# 99 = 98 + gp_test_align_ops.gd (A7 对齐 / 分布).
# 99 = 98 + gp_test_align_ops.gd（A7 对齐 / 分布）。
# 100 = 99 + gp_test_menu_consistency.gd (A10 死菜单清零 + 一致性断言).
# 100 = 99 + gp_test_menu_consistency.gd（A10 死菜单清零 + 一致性断言）。
# 101 = 100 + gp_test_symbol_editor_gaps.gd (A12 / A13 / A14 / A15).
# 101 = 100 + gp_test_symbol_editor_gaps.gd（A12 / A13 / A14 / A15）。
# 102 = 101 + gp_test_symbol_backpack.gd (A11 图元背包).
# 102 = 101 + gp_test_symbol_backpack.gd（A11 图元背包）。
# 103 = 102 + gp_test_signal_tool.gd (B5 信号线端到端测试).
# 103 = 102 + gp_test_signal_tool.gd（B5 信号线端到端测试）。
# 104 = 103 + gp_test_signal_dexpi.gd (B6 信号线 DEXPI 往返).
# 104 = 103 + gp_test_signal_dexpi.gd（B6 信号线 DEXPI 往返）。
# 105 = 104 + gp_test_open_end.gd (B08 开口端注记 / 文字图元).
# 105 = 104 + gp_test_open_end.gd（B08 开口端注记 / 文字图元）。
# 106 = 105 + gp_test_drc_rules.gd (B1 DRC 七项).
# 106 = 105 + gp_test_drc_rules.gd（B1 DRC 七项）。
# 107 = 106 + gp_test_drc_report.gd (B2 面板与报告导出).
# 107 = 106 + gp_test_drc_report.gd（B2 面板与报告导出）。
# 108 = 107 + gp_test_addon_loader.gd (B3 addon 加载器).
# 108 = 107 + gp_test_addon_loader.gd（B3 addon 加载器）。
# 109 = 108 + gp_test_addon_contract.gd (B4 契约 v2).
# 109 = 108 + gp_test_addon_contract.gd（B4 契约 v2）。
# 110 = 109 + gp_test_project_standard.gd（ADR-36 / A1 项目标准与跨图纸共享）。
# 111 = 110 + gp_test_tag_segment.gd（ADR-36 / A2 分段规则、渲染与逐段校验）。
# 112 = 111 + gp_test_tag_scope.gd（ADR-36 / A3 工程级唯一性与按类作用域）。
# 113 = 112 + gp_test_tag_actions.gd（ADR-36 / A4 生成·校验·重算三入口与类别规则）。
# 114 = 113 + gp_test_standard_package.gd（ADR-36 / B 标准包与导入差异）。
# 115 = 114 + gp_test_tag_audit.gd（ADR-36 / C 工程级审计、导出闸门与回导匹配）。
# 118 = 117 + gp_test_architecture.gd（B06 core→render 静态扫描）。
# 119 = 118 + gp_test_offpage_link.gd（ADR-43 / S1 跨图纸连接模型与容器读写）。
# 120 = 119 + gp_test_offpage_symbol.gd（ADR-43 / S2 连接符图元与对端图纸号推导渲染）。
# 122 = 121 + gp_test_offpage_drc.gd（ADR-43 / S4 往返校验五规则）。
# 123 = 122 + gp_test_multiview.gd（W13-S6 / ADR-44 窗格布局纯模型与跨层一致性钉）。
# 124 = 123 + gp_test_graph_binder.gd（2026-11-04 move_child 越界回归钉：敌意模型态同步）。
# 125 = 124 + gp_test_offpage_store.gd（W12-P2/A2 GPOffPageStore 变更汇流口与信号收口）。
# 126 = 125 + gp_test_view_host.gd（W12-P2/A1 GPViewHostModel 视图宿主纯决策模型）。
# 127 = 126 + gp_test_offpage_resolver.gd（W12-P2/A3 GPOffPageResolver 显式上下文派生解析）。
# 128 = 127 + gp_test_offpage_report.gd（W12-P3/U5 GPOffPageReport 跨图纸连接报表）。
# 129 = 128 + gp_test_canvas_pane.gd（W13 实机反馈：窗格挂载显式 reparent 语义）。
# 130 = 129 + gp_test_container_v4.gd（W13 / ADR-41 容器 v4 装配·校验·写路径接线）。
# 132 = 131 + gp_test_sheet_lifecycle.gd（W13 T4 图纸真删除：纯计划 + 级联 + 容器无残留往返）。
# 133 = 132 + gp_test_sheet_manager.gd（W13 T5 图纸管理：类别码解析 + 设备分类 + 行模型）。
# 134 = 133 + gp_test_project_delete.gd（W13 实机反馈：工程删除契约 —— 敌意输入拒收 +
# 强制删除 + 最近列表自清理 + 成功形状 + 项目级权限闸）。
# 135 = 134 + gp_test_atlas_export.gd（W13 T3 图册批量导出：整套 PDF + 目录页 + 逐图诚实
# 报告 + 实测耗时 + 文件名安全 + 目录分页）。
# 138 = 135 + gp_test_revision.gd + gp_test_identity.gd + gp_test_lock.gd（W14 身份与登录：
# revision 哈希链 / 凭据与名单 / 尽力而为文件锁，ADR-40 D4/D6）。
# 139 = 138 + gp_test_permission_matrix.gd（W15 B1 权限矩阵 v2：默认矩阵 / 会话上下文 /
# 角色并集 / 项目级改写 / local 旁路 / forceDeny 反向验证，ADR-49 D1）。
# 140 = 139 + gp_test_ownership.gd（W15 B2 图纸归属：owner 往返字节稳定 / 目标闸语义 /
# 管理者排除 / local 开放语义 / foreign 拒绝码 / forceDeny 反向验证，ADR-49 D2）。
# 141 = 140 + gp_test_review_flow.gd（W15 B3 批注闭环：转移表 / 文字只增不改 / 拒绝空字典 /
# 重开循环 / 归一化 / 未清计数，ADR-49 D3）。
# 142 = 141 + gp_test_review_chain.gd（W15 B3 校审链与出图闸：判定序 / 自审回避 / 逐项拒绝码 /
# 载荷字节稳定 / 读侧归一化 / xlsx 记录单，ADR-49 D4）。
# 143 = 142 + gp_test_crypto.gd（W15 B5 加密容器：魔数窥视 / 往返 / MAC 篡改拒绝 /
# 会话锁定规则 / 明文透传 / I1 名单落盘 / 改密 / 全强度 PBKDF2 实测，ADR-41 D6）。
# 144 = 143 + gp_test_audit.gd（W15 B6 审计：五键条目 / 环上限 / JSONL 残行跳过 /
# 大小轮转 / 软失败开关 / 命令栈汇接集成，ADR-49 W15 T3）。
# 145 = 144 + gp_test_review_marks.gd（W15 补丁 画布红笔标注：四笔型几何执法 / 旧档
# freehand 兼容 / 图纸过滤与清除 / io 往返 / 协调器管线 / 批注能力映射，ADR-49 D3）。
# 146 = 145 + gp_test_review_workflow.gd（W16 / ADR-50 校审流程状态机：三动作权限闸 /
# T-4 自审回避 / 退回重走 / 未指派级 / 归一化 / 出图闸 flow_pending 迁移语义 / io 往返）。
# 147 = 146 + gp_test_svg_import.gd（W17 / ADR-51 D2 SVG 解析器语义 / 归一化契约 /
# 包草稿校验 / py-gd 抽样比对钉 / core 纯度钉）。
# 148 = 147 + gp_test_dxf_parser.gd（W18 任务 4 / ADR-52 D3 DXF 解析器骨架：py-gd parity
# 全量比对钉 / 实体语义 / 诚实失败码 / core 纯度钉）。
# 149 = 148 + gp_test_command_palette.gd（W19 命令面板 Ctrl+K：GP_MENUS 拍平单一来源 /
# 前缀>包含>子序列评分 / 排序稳定性 / 中文标签可搜 / 双语键钉 / 全局快捷键注册钉）。
# 150 = 149 + gp_test_minimap.gd（W19 导航小地图批次 A：适配保比例居中 / 世界↔小地图往返 /
# 视口矩形=相机数学 / 范围降级 图纸→图元并集→A3 回退 / 控件输入契约钉 / 双语键钉）。
# 151 = 150 + gp_test_stream_trace.gd（W19 游戏化轨道 C 流程追踪：对端表构建 / 线性行走 /
# 类别隔离 / 悬空端 / 连接符出口 / 环路终止 / 纯度不改图）。
# 152 = 151 + gp_test_knowledge_pack.gd（W19 游戏化轨道 A / ADR-54 图鉴卡片 P0 批次 A：
# schema v1 校验行级归因 / 双语回退 / card_ref DTO 匹配四秩裁决 / 显式引用降级 / 缓存纯度钉）。
# 153 = 152 + gp_test_knowledge_codex.gd（ADR-54 图鉴卡片 P0 批次 B：io store 双通道
#（独立 + 符号包捆绑）真实文件存在性断言 + 残留扫描 / 捆绑合成纯函数 / 图鉴对话框 ADR-48
# 构建契约（创建即隐藏·X 键接线·FULL_RECT）+ 空文档空态 / 卡面渲染星数与回退徽记 / 诚实跳过脚注）。
# 154 = 153 + gp_test_knowledge_unlock.gd（ADR-54 图鉴卡片 P0 批次 C：内置卡包校验 /
# 载荷构建与实例覆盖 / 合成包四秩解析 / 类级监听器注册表 / 真实 gpDo 汇接点 /
# Settings JSON 往返 / 宝石编码与预选钉）。
# 155 = 154 + gp_test_atelier.gd（ADR-55 图元工坊批次 1A：外壳三视图锁步装配 / 嵌入图鉴
# 存在性镜像真实聚合 / 全幅嵌入钉 / 诚实占位 / 项目中心入口无 boot 根诚实无操作）。
# （本常量统计 tests/gp_test_*.gd 的 GPGTest 套件；tests/gut/ 下的 GUT 原生套件
# test_gp_*.gd —— 批次 3A 动效、批次 3B 材质 —— 不计入。）
const GP_EXPECTED_SUITES: int = 155

# Engine errors the legacy suites are *expected* to emit. GUT fails any test that leaves an
# error unhandled, so these are marked handled explicitly (see _gpHandleExpectedErrors).
# 既有套件「预期会」产生的引擎错误。GUT 对未处理的错误一律判定失败，故在此显式标记。
const GP_EXPECTED_ERRORS: Array = [
	# gp_test_project_io.gd 的 malformed JSON 用例：JSON.parse_string 解析失败时引擎会打印该
	# condition 错误；该用例正要覆盖解析失败路径，属预期噪音而非回归。
	'Condition "error != Error::OK" is true. Returning: Variant()',
	# 离树节点手动驱动 _draw()（如 gp_test_edge_follow_drag.gd 直接调用 GPEdgeView._draw()）
	# 时 Godot 4.7 会打印该 condition。headless 下节点从未真正收到 NOTIFICATION_DRAW，
	# 这是测试**主动**触发的绘制路径，非产品回归；run_core_tests.gd（权威门禁）零错误。
	'Condition "!drawing" is true.',
	# 同一绘制路径的引擎长句措辞（4.7 实际输出）：与上一条短句属同一 condition，两个文案
	# 并列收录以兼容引擎措辞差异（2026-12-16 措辞核查，stash 基线同样产生该错误）。
	# The same draw path in the engine's long-sentence wording (actual 4.7 output): same
	# condition as above; both wordings are kept so either variant is handled.
	"Drawing is only allowed inside this node's `_draw()`, functions connected to its `draw` signal, or when it receives NOTIFICATION_DRAW.",
	# built_in_strtod 的超大指数告警（测试夹具解析含超大指数的数值文本时引擎打印；
	# 2026-12-16 stash 基线核查：基线同样产生 18 条，属环境漂移而非 v2 回归）。
	# built_in_strtod huge-exponent warning (fixtures parse numeric text with huge
	# exponents; stash-baseline check on 2026-12-16 shows the same 18 on the pre-v2 tree —
	# environmental drift, not a v2 regression).
	"Exponent too high",
	# gp_test_knowledge_pack.gd 的非法正则用例（display_name_re 校验**主动**传入无法编译的
	# 模式以钉「拒绝非法正则」路径）：RegEx::compile 失败时引擎打印该 condition，属预期噪音
	# 而非回归；run_core_tests.gd（权威门禁）对它零影响、退出码 0。
	# gp_test_knowledge_pack.gd's invalid-regex cases (the display_name_re validation
	# deliberately feeds a non-compiling pattern to pin the rejection path): RegEx::compile
	# failure prints this condition — expected noise, not a regression.
	"missing closing parenthesis",
]


# Guard against a suite silently disappearing (e.g. renamed to a non-matching prefix).
# 防止套件被静默遗漏（例如改名后不再匹配前缀）。
func test_gp_suite_count() -> void:
	var gpSuites: Array[String] = _gpCollectSuites()
	assert_eq(
		gpSuites.size(),
		GP_EXPECTED_SUITES,
		"GPGTest 套件数应为 %d，实际 %d" % [GP_EXPECTED_SUITES, gpSuites.size()]
	)


# Drive every gpTest* method of every GPGTest suite and require zero failed assertions.
# 驱动每个 GPGTest 套件的每个 gpTest* 方法，要求失败断言数为 0。
func test_gp_suites_all_assertions() -> void:
	for gpPath in _gpCollectSuites():
		_gpRunSuite(gpPath)
	# Mark intentionally-triggered engine errors as handled so GUT does not fail on them.
	# 把有意触发的引擎错误标记为已处理，避免 GUT 因此判定失败。
	_gpHandleExpectedErrors()


# Collect res://tests/gp_test_*.gd, excluding the base class gp_test.gd.
# 收集 res://tests/gp_test_*.gd，排除基类 gp_test.gd。
func _gpCollectSuites() -> Array[String]:
	var gpOut: Array[String] = []
	var gpDir: DirAccess = DirAccess.open(GP_SUITE_DIR)
	if gpDir == null:
		return gpOut
	gpDir.list_dir_begin()
	var gpEntry: String = gpDir.get_next()
	while gpEntry != "":
		if (
			gpEntry.begins_with(GP_SUITE_PREFIX)
			and gpEntry.ends_with(".gd")
			and gpEntry != "gp_test.gd"
		):
			gpOut.append(GP_SUITE_DIR + "/" + gpEntry)
		gpEntry = gpDir.get_next()
	gpDir.list_dir_end()
	gpOut.sort()
	return gpOut


# Instantiate one suite into the tree, reflect over its gpTest* methods, and assert on counters.
# 将单个套件实例化入树，反射其 gpTest* 方法并断言计数器。
func _gpRunSuite(gpPath: String) -> void:
	var gpScript: GDScript = load(gpPath) as GDScript
	assert_not_null(gpScript, "套件脚本应可加载: " + gpPath)
	if gpScript == null:
		return
	var gpInst: Node = gpScript.new()
	# Must live in the tree so Node lifecycle (_ready etc.) is valid, same as run_core_tests.gd.
	# 必须入树使 Node 生命周期有效，与 run_core_tests.gd 保持一致。
	add_child_autofree(gpInst)

	var gpMethods: Array[String] = []
	for gpM in gpInst.get_method_list():
		var gpName: String = String(gpM["name"])
		if gpName.begins_with(GP_METHOD_PREFIX):
			gpMethods.append(gpName)
	gpMethods.sort()

	assert_gt(
		gpMethods.size(),
		0,
		"套件应至少包含一个 %s* 方法: %s" % [GP_METHOD_PREFIX, gpPath.get_file()]
	)

	for gpM in gpMethods:
		# Reset per-method so counters are clean, mirroring the built-in runner.
		# 每方法调用前清零，与内置运行器一致。
		gpInst.call("_gpResetCounters")
		gpInst.call(gpM)
		var gpFailed: int = gpInst.call("gpFailed")
		var gpPassed: int = gpInst.call("gpPassed")
		assert_eq(gpFailed, 0, "%s :: %s" % [gpPath.get_file(), gpM])
		assert_gt(gpPassed, 0, "%s :: %s 应至少执行一条断言" % [gpPath.get_file(), gpM])


# Mark known-expected engine errors as handled. Any *other* error still fails the test,
# so a genuine regression inside a legacy suite is not silently swallowed.
# 将已知预期错误标记为已处理。其余错误仍会导致失败，
# 因此既有套件中的真实回归不会被静默吞掉。
func _gpHandleExpectedErrors() -> void:
	for gpErr in get_errors():
		if gpErr.handled:
			continue
		for gpText in GP_EXPECTED_ERRORS:
			if gpErr.contains_text(String(gpText)):
				gpErr.handled = true
				break
