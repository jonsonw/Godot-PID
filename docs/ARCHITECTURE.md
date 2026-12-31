# Architecture · 架构（精简版）

> English: a quick read for GitHub visitors. Authoritative full version: `G-PID_项目架构说明_20260908.html` (workspace `架构/交付/`).
> 中文：供 GitHub 访客速读。权威完整版见工作区 `架构/交付/G-PID_项目架构说明_20260908.html`。
>
> **基线 2026-12-25（图鉴卡片 P0 批次 C / ADR-54 收口 + 用户审查修订 + ADR-55 图元工坊批次 1A —— 两段演进）**：
> **第一段（ADR-54 收口）**——零冻结文件改动的合规落法：预算核查证实 inspector/main_window/canvas_2d 等全部钉在冻结行，接线改走「新文件 + 场景注入 + 类级静态注册表」：`GPCommandStack` 增 `gpCommandApplied` 信号与**类级**静态监听器注册表；`GPKnowledgeUnlockService`（app，纯静态解析器 + 冻结窄命令 id）；**修订（2026-12-25 用户裁定：知识卡必须是独立标签 + 独立视图）**：`GPKnowledgeCardPanel`（ui，main.tscn 注入 InspectorTabs 第 4 个 tab）——渲染三态（空/锁/开）并兼任图鉴**启动注册点**；`GPKnowledgePackCore` 内置卡包（6 张核心工艺卡）；`GPSymbolDef` 落 `gpKnowledge` 显式绑定字段；图鉴 gpOpenForRef 预选 + tier 宝石（◆/◇）+ 「在当前图纸定位图元」窄漏斗；帮助菜单红点徽标。
> **第二段（ADR-55 批次 1A）**——单二进制 N 屏路由：`GPBootRoot` 从 manager↔editor 两屏扩为三屏互斥（+`gpEnterAtelier`，152→183 行，不在预算表）；**图元工坊** = `src/ui/shell/atelier/` 三新文件（`GPAtelierShell` 顶栏+三标签外壳 / `GPAtelierCodexView` 全幅嵌入图鉴 / `GPAtelierPlaceholderView` 诚实占位）+ `GPManagerAtelierEntry` 项目中心一行挂载；图鉴增**嵌入面** `gpBuildContent`（内容根无 Window 包装，弹窗面照旧）与公开 `gpMarkSeen`——零逻辑复制；i18n 增 pc.atelier / atelier.* 12 键。**教训入册：① headless _initialize 期入树不触发 _ready → 幂等 `gpBuild()` 由测试显式驱动（大纲面板先例）；② Godot 4.7 `TabContainer` 无 `tab_count` 属性（仅 `get_tab_count()`），属性形态＝脚本错误静默中断方法＋假绿。**
> **第三段（ADR-55 批次 1B+1C）**——工坊三视图落成四标签（图鉴 / 图元编辑 / 卡牌制作 / 图元库占位）：**1B** `GPAtelierEditorView` 全屏编辑宿主（GPSymbolEditor 直接承载，零逻辑复制）+ **保存权威抽取** `GPSymbolSaveService`（查重/内置保护/id 分配/schema 闸/归一化/注册/持久化单点，`make_symbol_dialog._gpOnOk` 改为委托、726→660 行净减）；草稿打开按项目中心 FileDialog 范式（惰性单实例、file_selected 单参直连）；**1C** `GPAtelierCardView` 卡牌制作（JSON 编辑器骑 schema v1 唯一校验器——绝不做第二权威表单；逐行诚实点名；写盘 user://knowledge_packs 以最近校验通过为闸、path_join 防三斜杠）；`GPAtelierCodexView.gpRebuild` 确定性重建（立即 free 非 queue_free——headless 无帧），写包即时刷新图鉴；外壳 gpSaved→图鉴即时互通接线。**教训入册：③ ui 层禁 `FileAccess.file_exists`——架构守卫当场抓获，改走 `GPFileGateway.gpFileExists`（io 唯一边界）；④ 源码钉跟随权威迁移：gpCanEditSchema 闸与 gpRaw schema 透传两钉从对话框改钉服务。**
> **第四段（ADR-55 批次 1D · 图元编辑入口全面迁出绘图应用）**——**互通**：窄命令 `gp_open_atelier_for_symbol` 落地——`GPAtelierHandoff`（ui/shell/atelier，纯静态移交权威：DTO 载荷构建**纯字典过界** + 分组定位 boot 路由器换屏）+ 契约薄中继 `gpOpenAtelierForSymbol`/`gpOpenAtelierForDraft`（shell_host 496 行≤500 软上限，注释压缩腾位）；boot `gpEnterAtelier(payload)` 携载荷、工坊 `gpOpenEditorWith` 选编辑标签预载；编辑视图 `gpLoadEditPayload` 单一格式服务两种入口（def 编辑：自定义预填 id 走覆盖规则、**内置以空名到达**——D3 只读，副本由用户命名保存即分配新 id，绝不在背后注册；图形提升：画布草稿 spec 原样透传）；**迁移**：绘图菜单删 新建图元/导入图元 两项（menu.insert 只留图框）、协调者删 9 个图元编辑方法（353→173 行）、**`make_symbol_dialog.gd` 删除**（660 行零调用者，职责已全部由工坊编辑宿主 + 保存权威承接；预算表两行随之移除）、`gpAttachButton` 死代码随之删除；导入入口落进**图元库真实视图** `GPAtelierLibraryView`（惰性向导 + 实时计数，占位视图删除）；i18n 删 7 死键增 8 键。**教训入册：⑤ GUT 桥接下视图真实在树——按压会真的打开独占弹窗（exclusive 冲突被记为 unexpected errors），开窗行为只由真实门禁验证；⑥ headless 下不入树的 TabContainer `current_tab` 赋值无操作（探针实证）——选签行为以源码钉 + 真实门禁双保险。**
> **第五段（W20 0A · DXF 收口批次，2026-12-28）**——SPLINE / TEXT / MTEXT / ATTDEF 进应用内 DXF 解析：新 `GPDxfEntities`（core/symbol，276 行纯静态）：加权 de Boor 求值（均匀参数网格 n=24，节点域 [knots[d], knots[n]]，缺节点推导均匀钳位向量；**DXF 权重码是 41 而非 42**——42 是节点容差，曾致 parity 全红，注入→红→还原→绿实证）+ TEXT/MTEXT 进形状规格 **texts 形态**（pos 翻转 + size + rot＝翻转空间角度＝-DXF 度数，与 ARC sweep 同一翻转相消规则；texts 与几何同缩放但**绝不进包围盒**，纯文字段诚实 no_geometry）+ ATTDEF tag/prompt/default 收集为载荷顶层 attrs（绝进不了持久化形状；io 映射为 schema fields，与 CLI `_schema_from_attrs` 逐条镜像）+ 块展开白名单扩至 ELLIPSE/SPLINE/TEXT/MTEXT（10/20 仿射、TEXT 高度缩放/角度加旋转）；py 权威同步：dxf2svg.py `_spline_to_path`/`_text_element` 显式分支 + svg_to_gpsym.py `<text>` 收集（shape 带 `texts`）；夹具 `dxf_parity_spline.dxf`（均匀三次 + rational 旗标原生落盘权重 [1,2,1,1] + 旋转 TEXT/MTEXT）一步式生成器含 golden 提取。渲染：`GPSymbolPainter` 绘制 texts（draw_set_transform 旋转）。门 2 13,378→**13,538**（+160）。
> **W20 阶段 4 · 真机验收修复（导入图元比例失真，2026-12-28）**——用户实机抓到 DXF 导入的隔膜阀按裸 default_size（~100×100）渲染、与 24×18 内置阀并排相差约 3 倍。根因＝**图纸内嵌用户包恢复与工程导入注册两条路径绕过归一**（pid_graph.gpFromDict / project_import 注册裸 def，违反 gpCanonicalize 文档写明的「每个注册路径都必须产出规范形」不变量；向导/单导对话框/磁盘包载入三路本已合规）。修复＝新 `GPSymbolLibrary.gpCanonicalizeAll` 批量助手单点化，两处缺口改为注册前批量归一（EXPLICIT 尺寸 def 直通；图内包副本一并治愈，重存即规范形，旧文件零迁移）。钉 `gpTestEmbeddedPacksCanonicalizeOnRestore`（symbol_pack 套件——**注册段清理会抹掉前序套件泄漏的 extras，使 symbol_naming 的 gpTakenIds 数据驱动断言数漂移，故必须放在其运行序之后**）注入→红→还原→绿。门 2 13,538→**13,542**（+4）。
> **W20 阶段 4 · 图元库管理升级（用户实机需求，2026-12-28）**——工坊「图元库」标签从纯计数升级为**全图元分类预览**（与绘图界面左侧图元库完全同款：同一 `GPSymbolGrid` + `GPSymbolPaletteItem` 单元格度量）+ 右键**删除/修改**管理。可管理闸＝一道**纯**函数 `GPSymbolPaletteItem.gpCanManage`（非内置 D3 + 会话 library.import 能力，无会话遗留体验直通），禁用呈现在**菜单层**（绝不点了再拒）；「修改」为宿主**选择加入**（gpEditEnabled，绘图图元库保持仅删除菜单，路由永无死路）。删除＝诚实排序（先验存在 → 权限闸 → 确认对话框 → `gpDeleteDef` 权限复核 + 内存注册表 + 包文件）+ 状态行如实上报；修改意图经 `gpEditRequested` **信号**离场（S2），外壳走与绘图应用移交**同一条**缝口（`gpPayloadForDef` → `gpOpenEditorWith`）落到编辑标签；重进图元库标签自动重建预览（编辑保存 / 导入即时可见）。钉三条（管理闸纯函数 / 预览数量与 opt-in / 外壳路由），教训⑱遵守（atelier 套件先于 symbol_naming 运行，测试 def 用精确 `gpDeleteDef` 清理、绝不 gpClearRegistered）。门 2 13,542→**13,560**（+18）。
> **W20 阶段 1 · 卡牌游戏性（解锁经济闭环 + 内容供给 + 完成度展示，2026-12-28）**——三件套落地：**① 内置卡包内容供给**：`GPKnowledgePackCore` 6→**14 张卡**——新增截止阀/蝶阀/浮头式管束换热器/板式换热器/往复泵五张**真实随包符号卡**（匹配规则对准 dexpi 真实显示名，收集闭环为真）；离心泵/止回阀卡加显式 `archetype`（止回阀 **check** 修正类别映射的 gate 假动画），往复泵显式声明**未注册**原型 = 诚实空白动画（纪律⑥）；三张**成就卡**（类别 `milestone`——随包符号无一携带，放置漏斗恒不可解锁，携带卡级 `unlock_hint` 可选字段穿透 schema v1）。`gpPackDict` 函数预算 293>200 → 拆三卡组助手（`_gpCardsA/_gpCardsB/_gpMilestoneCards`，字面量逐次重求值保全新拷贝语义）。**② 解锁经济闭环**：新 `GPKnowledgeMilestones`（ui/panels，94 行纯静态）——冻结 milestone→卡 id 映射 + 幂等解锁 + **幽灵闸**（卡必须在已装载包中真实存在才持久化）+ 可选总线发射；三钩子：保存成功（file_coordinator，**预算行 725 只减不增——注释压缩净 −1 行**）、校审到达 approved（workflow_coordinator）、导入落库（import_wizard_dialog，无宿主仅 Settings 持久化，诚实无伪弹窗）；锁面（`gpLockedBB` + 卡牌控件 footer）优先读卡自带 `unlock_hint`，缺省回退通用放置提示。**③ 完成度展示**：新 `GPCodexProgress`（ui/dialogs，91 行纯静态）——总进度行 + 收集激励提示（仅「尚有锁卡且确有收集」时出现）+ 包头已收计数；沿用「空解锁清单 = 全部已收集」新手诚实语义，计数与卡面永不打架；`_gpCategoryLabel` 迁移为公开 `gpCategoryLabel`（knowledge_codex 497→493 行守住 ≤500）。i18n 增 5 键（cat_milestone/cat_heat/progress/collect_hint + pack_label 三槽化）。钉六条（映射在场 / 放置永不解析成就卡 / 幂等 + Settings 快照还原 / 未知里程碑 no-op / 内置 archetype 解析 / 新卡对真实 def 解析 + 完成度三态 + 成就卡分组）——幽灵卡注入→红（3 红）→还原→绿实证。**教训：`Settings.gpCodexUnseen` 是 `Array[String]` 非 PackedStringArray——快照类型写错 = engine-2 invalid assignment 进 GUT 桥接 Unexpected Errors；卡数据 `typical_params` 的 `unit` 键「存在即须非空」，空串 unit 直接判包非法。** 门 2 13,560→**13,617**（+57）。
> **W20 轨道 2 · 界面优化 · HUD 模式（3A 式外壳成为默认形态，2026-12-29）**——四角图标簇 + 滑入面板的「游戏 HUD」外壳：**`GPHudChrome`**（ui/shell，445 行）：左上 ☰ 菜单 / ⌘K 命令面板、右上 缩放三键 / 视图▾ 下拉 / ⚙、左下 图元库 / 背包、底部中央状态条 chip；左栏与状态栏被**重挂载**（reparent，引用不变故全部既有连线继续生效）进左滑入图元库面板与状态条；**`GPHudPropertyPanel`**（201 行）：右缘滑入属性面板承载重挂载的 InspectorTabs（属性/信息/说明/大纲/知识卡全保留），选中自动滑入 + 可钉住 + 空选滑出；**`GPHudMenuOverlay`**（209 行）：☰ 弹出菜单层——GP_MENUS 单一来源拍平，动作经菜单协调者**同一条**分发漏斗 gpOnMenu，嵌套子菜单必须是**父 PopupMenu 的子节点**（add_submenu_item 按名在其子节点中解析——曾误挂本层致冒烟 `menu_export does not exist`）；**`GPHudCoordinator`**（178 行）：HUD 模式所有者，`_ready` 自装配（根类只交一次 add_child + 窄 Callable 背包切换，与 gpStateSink 同款缝口），隐藏经典 chrome 行与冗余的头部四布局按钮行（视图▾ 下拉携带同一批布局 id），绑定每张图纸选中总线驱动属性滑入；F2 工作台＝左栏展开 + 属性钉住（临时回 CAD 形态）；Ctrl+S/O/K 全局快捷键经 `_shortcut_input`（先于 gui input，字段持焦仍触发）。Settings 增 `gpHudMode`（默认 **true**；false＝装配期逃生舱保留经典布局，非运行期切换——每模式每键盘路径一个持有者）。i18n 增 hud.* 8 键 + 3 新图标（menu/pin/close.svg）。**布局教训：空 chip 上 `set_anchors_and_offsets_preset(PRESET_MODE_MINSIZE)` 的 offsets 在内容加入前固化，后填按钮可能 size 0 不可见——四角簇与状态条改 `_gpLayout` 手工按 `get_combined_minimum_size` 定位；左滑入面板滑出方向必须是负 X（曾写成 +252 仍在屏内）。** **质量债修复：`GPCodexCardMotion.gpPlayEntrance` 对**已释放**卡控件强转（阶段 1 遗留，GUT 结尾 freed-cast 断点循环卡死汇总输出）——`is_instance_valid` 前置闸 + 保留节拍。** 门 2 13,617→**13,619**（+2）。
> **W20 阶段 5 · 日常绘制游戏化 · 增量 1 图纸就绪度（2026-12-30）**——把「画完一张合规图」量化为状态条常驻比例：**`GPDrawingReadiness`**（app，122 行纯函数，报告形态冻结 `{ratio, criteria:[{id,ratio,ok,total}]}`，ratio=准则算术平均一准则一票）——三准则 v1：`dangling`（**端点级**计数：可解析节点 / **合法自由端**＝node_id 空＋point「延续到他页」均通过，坏端＝node_id 解析不到或空且无 point）、`tags`（gpTag 非空率）、`title`（gpMeta.title 二值）；**`GPHudProgressBar`**（ui/shell，98 行共用分段条——教程大条与就绪度小条**同一控件**参数化，Minecraft XP 条观感、边界段分数填充、gpPulse 白光 0.6s 衰减，只用 GPChromeStyle 零新配色）；**`GPHudReadiness`**（ui/shell，57 行：迷你条＋百分比＋逐准则 ✓/– 多行 tooltip，段数随准则数自动扩展）；协调者绑每图纸 `gpGraphChanged`（**300ms 防抖**单飞闸、首图纸入树立即评估、**<100%→100% 状态翻转才脉冲**——日常纪律：只在新事件反馈绝不周期刷屏；准则改坏时静默回落不闪红——工具不是监工）。hud_chrome +3 行暴露 gpStatusBox（492/500）。i18n 增 readiness.* 4 键。GUT 新套件 `test_hud_readiness.gd` 7 用例（聚合器空图 2/3 / 全齐 1.0＋合法自由端 / 坏端 0.5→整体 5/6 / 位号 0.5 / 进度条钳制 / 脉冲 / 控件全链路含 tooltip 四键解析无键名残留）。**教训入册：㉖ GDScript 参数遮蔽成员变量两犯（gpSetRatio(gpRatio)、gpConfigure(gpSegments)——参数与成员同名时赋值落参数自身，成员永不变）——setter 参数一律避开成员名；㉗ 门 6 冒烟只到 boot_root 项目中心，HUD 装配路径冒烟覆盖不到——HUD 新控件必须 GUT 直例化（I18n 在 GUT 环境可用）。** 门 2 13,619→**13,619**（0，core 零改动）；GUT 20→**27/27**（4,272 asserts）。
> **W20 阶段 5 · 增量 2（2026-12-30）**——五件套收尾日常游戏化：**① 连线微光扫过**＝`GPEdgeView.gpFlash()`（render，458→497 行：`_gpFlashT` 0.45s 衰减，`_draw` 复用 `GP_SEL_OUTLINE` 按衰减系数画宽幅亮芯——**零新配色**，瞬态不是第四种边状态；受 `GPRenderStyle.gpMotionEnabled` 闸）；触发＝HUD 协调者 `gpGraphChanged` **即时**差分边 id 集（不防抖——扫光须与落笔同步；只追踪上一张图，切图重新建档不闪光、零过期引用泄漏），仅向**已观察**图纸新增的边扫光。**② DRC 全绿脉冲**＝`GPDrcPresenter` 新 `gpAllGreen` 信号（零错误且零警告，info 不作门槛；**仅显式运行**发射——实时图纸扫描绝不冒领），协调者 `_gpConnectDrc.call_deferred` 绑定（宿主构建序容错）。**③ 保存淡入淡出**＝`GPStatusBar.gpPulseState()`（116→139 行：每次状态更新恢复全亮、停留 2s、0.8s 淡至 0.45——瞬态消息自行退后；连续信息不受影响）＋ shell_host `gpSetState` 3 行接入（注释压缩腾位 496→**499/500**）。**④ milestone「竣工」**＝`GPKnowledgeMilestones.GP_M_READY("first_ready")` + 内置包第 4 张成就卡 `k-core-milestone-first-ready`（difficulty 3），协调者在 <100%→100% 翻转处 `gpUnlock(..., gpCanvas.gpEvents)`（幂等 + 幽灵闸 + 总线发射→解锁庆祝 3C）。**⑤ 明细浮层**＝`GPHudReadiness` 点击开合（57→134 行：**top_level** PanelContainer——不扰 chip 手工布局、普通 Control 非 Window 不适用 ADR-48 独占席位；每准则一行 ✓/– + 各自比例，可见期间随 gpUpdate 重建）。GUT 套件 +3 用例（微光跨帧存活 / 浮层开合与行数 / 竣工卡映射显式钉）。教训延续：⑱不犯（里程碑测试数据驱动自动覆盖新键）；Edit 吞行再犯一次（edge_view 注释误删即时恢复——**大块 old_string 含注释时必先单独验证唯一性**）。门 2 13,619→**13,620**（+1，数据驱动里程碑循环）；GUT 27→**30/30**（4,280 asserts）。
> **W20 阶段 5 · 增量 3/4（端口爆环 + 落位涟漪，2026-12-30）**——绘制反馈动效两件：**A 端口爆环**＝连线拖拽命中的合法端口命中瞬间爆环扩散衰减（瞬态、零新配色、`GPRenderStyle.gpMotionEnabled` 闸）；**B 落位涟漪**＝符号放置落位涟漪（同闸、同瞬态纪律）。GUT 30→**34/34**（4,290 asserts）。
> **W20 阶段 5 · 增量 5（逐段点亮扫光 + 光标流光，2026-12-30）＋ exclusive 席位冲突修复**——**修复（用户实机报错）**：`gpPopupContentFitted` 弹确认框时撞上 root 已有 exclusive 子窗（AcceptDialog/ConfirmationDialog **默认 exclusive=true**，探针实证）。修复＝`window_fit.gd` 新 `gpReleaseExclusiveSeat(gpHost)`：弹出前遍历宿主后代，对可见且 exclusive 者降级 `exclusive=false`（**交接须先降级持席者**，import_wizard 2026-12-18 先例单点化）；双保险＝`canvas_context_menu._gpRefuseDrop` 信息性提示框显式 `exclusive=false` 不申请席位（949>945 预算压缩归位）。新 GUT 套件 `test_window_exclusive_seat`（降级保可见/不可见不误降/宿主不降）。**C 逐段点亮扫光**＝`GPEdgePainter.gpDrawSweep` 加 `gpBaseCol`：施工填充时头端身后段以全强度重绘于 0.35 幽灵化基底之上（`GP_SWEEP_GHOST` 常量），逐段点亮且保持常亮；`GPEdgeView._draw` 基底按衰减系数调暗。**D 光标流光**＝`pipe_tool.gpDrawOverlay` 光标端三层呼吸光晕（14/5.5/2.5px，GP_SEL_OUTLINE 派生；相位＝纯函数 `gpBreathPhase` 1.6Hz；动效关＝静态中值）；**零自驱动动画回路**——搭乘手势本就触发的重绘。**教训入册：⒜ `_draw` 期间 queue_redraw 的标志被本次绘制消费——自续帧必须延迟重排；而延迟重排在 headless 下放大至消息队列 OOM（每帧 draw 多次触发指数放大）→ 结论：瞬态光效绝不做自驱动动画回路；⒝ 类型化 `CanvasItem` 变量调用原生方法（draw_circle/queue_redraw）是静态绑定，脚本覆写拦不住——桩拦截不可行，须以真实 draw 回调行为钉代替（draw 信号 headless 会触发，探针实证）；`draw_polyline`/`draw_line` 的 width 默认 -1.0，覆写签名不匹配＝Parse Error；覆写原生方法须 `@warning_ignore("native_method_override")`。** 门 2 13,620→**13,620**（0）；GUT 34→**42/42**（4,313 asserts）。
> **W20 · 交互式新手教程阶段 1 MVP（2026-12-30）**——《G-PID交互式新手引导设计方案》D1=内置 demo、D3=可跳过可重入，示例取当前 W20 项目（泵+换热器+储罐一行工艺）。**`src/ui/shell/tutorial/` 四新文件**：`GPTutorialSteps`（步骤数据：GP_HOOKS=["selection","node_added"]；t0_roam 巡航运镜+focus P-101 / t1_place 图元库引导）；`GPTutorialDemo`（纯 gpPlan() 布点 150/240/330 一行工艺，gpPlant(gpActions) 走正规放置路径=命令+事件+可撤销）；`GPTutorialController`（Node，`gp_tutorial_host` 组——组查找解耦，GPBootRoot 先例；缝口 gpPlantFn/gpCamFit/gpCamFocus/gpSettingsNode，控制器零画布/UI 认知；gpStart 幂等〔skipped/毕业/运行中静默〕+ 断点续学〔首个未完成步〕；gpEnterStep 先重定节点基线再植入运镜；gpBindBus 重挂=警示②；持久化 gpHudUi["tutorial"]）；`GPTutorialOverlay`（全幅 MOUSE_FILTER_IGNORE「行动即教程」；任务条 PRESET_CENTER_TOP+GPHudProgressBar+计数+跳过；gpToast 自散；聚光四暗板+静态描边〔无呼吸回路=教训⒜〕）。**接线**：`hud_intro_card` +「新手教程」主按钮（二选一）；`menu_bar` 帮助菜单顶部+重入项；`menu_coordinator` 经组查找调 gpStart（找不到=经典模式诚实提示 tutorial.unavailable）；`hud_coordinator` 幂等装配 _gpEnsureTutorial（plant→Demo、camFit→视图控制器 gpFitSheet、camFocus→gpPanToWorld、overlay gpScreenOf/gpLibraryRect=左栏矩形近似）+ 中途运行自动续学 + gpBindCanvas 转发 gpBindBus。i18n 增 12 键。**MVP 已知偏差（待用户裁定，代码注释已记）**：示例图元植入当前图纸而非 D1 文档沙箱替换（完整沙箱+警示①保存阻断延至阶段 2）；T1 图元库聚光＝左栏矩形近似。GUT 新套件 `test_tutorial` 7 用例（步骤契约/demo 计划/控制器推进结课持久化/跳过/断点续学/浮层接线/聚光双 provider）。**教训入册：⒞ 预算贴限压缩双语注释三犯（canvas_context_menu 949、menu_coordinator 512→500/500）——贴限文件加行前先压缩注释；⒟ `RefCounted` 无 get_tree——协调者须经 gpHost.get_tree() 出借。** 门 2 13,620→**13,628**（+8，i18n refs 数据驱动）；GUT 42→**50/50**（4,359 asserts）。
> **W20 HUD · 增量 6（B 键图元库鼠标处弹出 + M 键全图纸概览地图，2026-12-31）**——**6A**：`GPHudFloatPanel.gpShowAt(pos)`（286 行）——**临时落位**语义：钳制屏内（同 gpApplyGeometry 钳制式）、**绝不写 panel_geo 存储**（此后手动拖动照常持久化）；chrome `_shortcut_input` 无修饰区扩三键 match：**KEY_B → gpToggleLibraryAtMouse**（打开时面板落在鼠标处=右键菜单式；关闭时正常收）——**HUD 模式的 B 从背包改绑图元库**（`_shortcut_input` 先于根类 unhandled-key 阶段，main_window 的 KEY_B=背包分支在 HUD 模式不再触发，main_window 零改动；经典模式无 chrome，B 仍=背包，背包保留 chip 按钮入口）；chip「▸ 图元库」按钮保持默认停靠语义。hud_chrome 492→**500/500 贴限**（注释压缩腾位，教训⒞ 熟路）。**6B**：新 `GPHudSheetMap`（ui/shell，196 行）——游戏地图式全图纸概览：每张图纸一张卡片内嵌 **GPSheetPreview 真实缩影**（与 DXF/PDF 导出器同一 GPPrintModel 实体流，预览与导出几何永不分家），**当前图纸 accent 描边 +「你在这里」**，点击卡经注入缝口 `gpCenter.gpActivateSheet` 跳转（ADR-44 活动窗格落位）并自动关闭；点击遮罩空白处关闭；**四 Callable 缝口**（sheets/activeId/defs/jump）——地图对外壳零认知，GUT 桩 provider 直驱；列数=近方格钳制 [1,4]；每次打开重建卡片（图纸增删改名即时反映）。接线：chrome 发 `gpSheetMapRequested` → 协调者 `_gpOnSheetMapRequested`（幂等惰性创建 + gpToggle）→ `_gpEnsureSheetMap` 四缝口（Callable(gpCenter,"gpToSheets")/Callable(self,"_gpActiveSheetId")/Callable(gpHost,"gpDefsSnapshot")/Callable(gpCenter,"gpActivateSheet")）。i18n +3 键（hud.sheet_map / sheet_map_hint / you_are_here）。**KEY_M 亦走 chrome `_shortcut_input`**（HUD 模式专属，经典模式无此键）。GUT 新套件 `test_hud_sheet_map` 6 用例（gpShowAt 屏内钳制 / 不写存储几何 / i18n 三键解析 / 每图纸一卡+当前标记 / 列数钳制 / 按卡发 id+跳转缝口+自动关闭〔探针模式：直发卡片 pressed〕）。门 2 13,628→**13,628**（0，core 零改动）；GUT 50→**56/56**（4,378 asserts）。
> **W20 HUD · 增量 6 追加（弹出面板自适应入屏，2026-12-31 用户反馈）**——实机发现 B 键弹出只钳了**左上角**（旧式 60px 余量），存储大尺寸或鼠标靠屏缘时面板整体伸出画布。修复＝`GPHudFloatPanel._gpFitOnScreen(pos, size)` 统一入屏适配：**尺寸先封顶到父区**（保 GP_MIN_SIZE 下限）→ **位置再钳到整个矩形在屏内**；`gpApplyGeometry`（停靠路径）同样收敛到此式——旧 60px 余量钳制退役。**追加二（同日）：弹出形状随鼠标位置自适应**——`gpShowAt` 升级为成形策略：图面中部（四向自由空间均 ≥200px）⇒ **方形**（两向 0.8× 取小）；贴边角 ⇒ **长方形**（自由向 0.8× 撑开，长宽比随自由象限）；朝各轴更空一侧展开、离鼠标 12px、`_gpFitOnScreen` 最终保险。GUT 钉升级：方形钉 + 贴缘长条钉（**探针发现 GUT headless 视口 1600×1600 方形——环境长宽比不可依赖，长条钉改用「贴右缘垂直居中」场景**）+ 面板不压鼠标点。门 2 13,628→**13,628**（0，core 零改动）；GUT 57→**58/58**（4,388 asserts）。
> **W20 HUD · 增量 6 追加三（弹窗一律 ESC 可关，2026-12-31）**——盘点：命令面板（内部 ESC ✓）、☰ 菜单层与背包（PopupPanel 引擎自带 ESC ✓）、各类对话框（AcceptDialog 内建 cancel ✓）已覆盖；缺口＝两个自绘 Control。修复＝**GPHudFloatPanel** 发 `gpEscPressed`（仅可见时；`_shortcut_input` 阶段先于 gui/unhandled）——属性面板自连 `gpSlideOut`（滑出语义而非裸隐藏）、chrome 连左栏 `_gpSetLeftOpen(false)` 走同一条旗标路径；**GPHudSheetMap** `_shortcut_input` 可见时自关。**隐藏面板让 ESC 落空 → 画布工具取消路径（canvas_shortcuts KEY_ESCAPE）不受抢占**。chrome 500→498（注释压缩腾位，教训⒞ 熟路）。GUT +3 用例（可见/隐藏地图 + 浮板信号可见性闸门——**新建 Control 默认 visible=true，测试须显式隐藏**）。门 2 13,628→**13,628**（0）；GUT 58→**60/60**（4,394 asserts）。
> **本文件是基线数字的唯一出处** —— 其它文档引用它，不复制（复制来的数字第二次修改就会变成谎）。与代码冲突之处，一律以代码为准。
> 门禁：导入 0 错 · GPGTest **155 套 / 13,628 断言 / 0 失败** · GUT 60/60 passing（含 GPGTest 桥接，4,394 asserts）· 编译与冒烟 `SCRIPT ERROR` 实测 **0**（2026-12-31 W20 HUD 增量 6：入屏适配 + 形状自适应 + ESC 可关）。`src/**/*.gd` **412 文件 / 107,932 行**，Godot 4.7。

## Layers · 分层

| 层 | 路径 | 规模 | 职责 | 说明 |
|---|---|---|---|---|
| UI | `src/ui` | 160 文件 / 47,277 行 | shell（组合根 `GPMainWindow` + 外壳契约 `GPShellHost` + 7 协调者 + 跨图纸控制器 + DRC 呈现器 + **`atelier/` 图元工坊应用（ADR-55）：外壳四标签 = 图鉴 / 全屏编辑宿主 / 卡牌制作 / 图元库（导入入口宿主）+ `GPAtelierHandoff` 1D 移交权威**）、canvas（`GPCanvas2D` + 16 个协作者 + `GPMinimap` 导航小地图含离页出口标记与视口夹取 + `GPStreamTraceLayer` 流程追踪高亮）、tools、panels（含 `GPPIDToolbar` + `GPPaletteCategory` 类目可见性策略 + `GPKnowledgeCardPanel` 知识卡标签页/图鉴启动注册点 + `GPKnowledgeMilestones` 行为里程碑解锁权威）、dialogs（含 `symbol_editor/`（含 `GPSymbolSaveService` 保存权威）+ `GPKnowledgeCodex` 图鉴·含嵌入面 gpBuildContent + `GPCodexProgress` 完成度权威 + **卡牌动效/材质权威 `GPCodexCardMotion`/`GPCodexCardMaterials`（批次 3A/3B/3C：动效 + shader + 解锁庆祝）+ 运转原理动画 `GPCodexAnimArchetypes`（原型注册表·六原型·归一化绘制权威）/`GPCodexAnimView`（详情栏播放器）/`GPCodexAnimExport`（一键导出面·传播卡合成·批次 4A/4B/4C）**）、command（`GPCommandPalette` 命令面板）、review | 唯一依赖 Godot 控件与 autoload 的层 |
| App | `src/app` | 65 / 9,345 | 用例编排：命令栈 + **51 条命令** + `GPEditService` + `GPAppDocumentManager` + `GPEventBus` + `GPKnowledgeUnlockService` 放置→解锁纯解析器 + 自动保存 + `rules/` 实时 DRC 调度 | 纯 `RefCounted`，无 UI 引用 |
| Core | `src/core` | 111 / 29,625 | model（`GPPIDGraph` 聚合根）· geometry · validation（DRC 快照/规则/豁免）· view · service（含 `GPStreamTrace` 流程追踪遍历、`GPKnowledgePack` 图鉴卡片校验/匹配、`GPKnowledgePackCore` 内置卡包）· symbol · text · platform · constants | **111 个类无一个是 `Node`** → 可 headless 测试 |
| IO | `src/io` | 48 / 13,734 | `*.pid.json` 读写（`GPProjectIO`）+ 原子写 + schema 迁移 + **DEXPI（Proteus XML）** + **DXF R12 / PDF 1.4** + 导出注册表 + 知识卡包双通道（`GPKnowledgeStore`） | 唯一允许碰 `FileAccess` 的层；DXF/PDF 消费 `GPPrintModel`，自身不做几何 |
| Render | `src/render` | 9 / 2,252 | `GPSymbolView` / `GPEdgeView` 视图节点与绘制器、`GPFrameView`（图框）/ `GPBackgroundView`（底图） | 只读模型；3D 构建为空桩 |
| Autoload | `src/autoload` | 3 / 2,256 | `I18n`（zh/en）、`Settings`（`user://settings.cfg`）、`SnapState`（CAD 开关） | 3 个全局单例，**仅 ui 可依赖** |
| Addons | `src/addons` | 2 / 228 | `GPIPIDAddon` 商业化插件契约（**契约 v3，12 个钩子**）+ `GPAddonLoader` | 外挂能力不进入 core；⚠️ 加载器尚未被外壳挂载，见下 |

依赖方向严格自上而下：`ui → {app, io, render} → core`，`autoload` 只有 `ui` 可以碰。
`core` / `app` / `io` / `render` 对 `ui` 与 `autoload` 的引用**实测 0 处** —— 这是 headless 可测的前提，也是 10,759 条断言成立的原因。这条边界由机器守着，见下节「架构守卫」。

> **门面约定**：`GPMainWindow` / `GPCanvas2D` 对外只暴露语义化公开端口（`gp*`），内部协作结构（协调者 / 协作者）不外泄；调用方在其它类 → 方法必须公开，仅类内调用 → `_gp*` 私有。自 S8 起"私有不出对象边界"也是守卫项。

**DEXPI 子模块（第二个外部方言适配器，与 `*.pid.json` 平级）**：`GPDexpiSchema`（常量/版本能力表）、
`GPXmlText`（转义单点）、`GPDexpiMapping`（映射表 + `gpFlipY`/`gpNormRgb` 单点）、
`GPDexpiExporter`、`GPDexpiReader`、`GPDexpiValidator`、`GPDexpiImporter`、
`GPExporterRegistry`（新增格式不再改 UI 分发）。
三条硬不变量：① 所有世界坐标必须落在 Diagram Extent 之内（Extent 随几何一起翻转）；
② null 一律**省略** `Value` 属性，绝不写 `Value=""`；③ RDL URI 绝不臆造 ——
只有规范已核实的才写，其余留空并进报告。

## Architecture guard · 架构守卫

分层这类的说法，最容易被写进文档然后悄悄失效。本项目把它们变成 `tests/gp_test_architecture.gd`
里的断言（属于第 2 道门，随每次 GPGTest 全量运行）：

| 守卫 | 判据 | 违规键 |
|---|---|---|
| 层间引用 | 层矩阵白名单（`GP_LAYER_ALLOWED`）之外的类引用一律红 | `class\|<文件>\|<类>` |
| 资源路径 | `res://src/<层>/…` 只能指向本层或允许的同级层 | `path\|<文件>\|<路径>` |
| autoload 访问 | 不得绕过场景树取单例 | `autoload\|<文件>\|<名字>` |
| 文件写入 | `FileAccess.WRITE` 仅允许 `atomic_file.gd`（与 xlsx 模板例外） | `io\|<文件>\|<类>` |
| 跨对象私有 · 静态形态 | `Class._gpX` 且该类声明在**另一个文件** | `private\|<文件>\|Class._gpX` |
| 跨对象私有 · 实例形态 | `var x: GP某类` 的声明类型是**外来类**（自身类实例＝工厂，豁免；未标注/内建类型不判） | `private\|<文件>\|Class._gpX` |

- **已知违规登记表**（只减不增，当前 **0 条 / 上限 0**）：新增违规则红；修好却不删登记行报 `stale`，同样红。
- **预算门（ADR-47）**：文件软上限 **500 行**、函数软上限 **200 行**。超限者必须登记预算行，行值＝登记当天的实测值；当前 **35 个文件 / 4 个函数**超限。在用表与冻结快照**逐键一致**，**只减不增** —— 上调转红、陈旧行（文件已回落到阈值内却没删行）转红。
  含义很直接：**往最大的那几个文件里加一行，门 2 就会红**；新功能默认落新文件。
- **接线归属**：`connect` 必须写在持有该处理器的类里（"谁持有处理器，谁持有接线"）。三条钉分别覆盖跨图纸画布接线、面板接线、DRC 呈现 —— 因为"函数还在"不等于"有人调用它"。

> 守卫本身也被反向验证过：注入一条违规 → 对应键转红 → 还原 → 回绿。没做过反向验证的钉，只是一句注释。

## Single-file format · 独档格式

一个工程 = 一个 `*.pid.json`，当前 schema **v3**：

```
meta / sheets[] / library / config
```

每张图纸的 `nodes` / `edges` / `shapes` 收在 `sheets[]` 元素内（v1 时代的平铺键已迁移）。
用户自定义图元包（`library.packs`）**内嵌进存档**，因此文件自包含、可移植、无供应商锁定 —— 这是 G-PID 数据主权主张的落点。
写入采用**原子写**（`tmp → 校验 → bak → rename`，失败回滚）；schema 迁移链 v1→v2→v3 **幂等且只在读取路径**执行。
当前为**单图**；多文档与跨图连接属 W21 / W22 计划，**尚未实现**。

## Extension seams · 扩展接缝

- `GPCommand` + `GPCommandStack` —— 撤销/重做与未来协同共用的同一条命令流（命令是「自我求逆的值对象」，重做复用原对象）。
- `GPEventBus` —— 领域事件总线；UI 与插件据此订阅 `gpGraphChanged` 等事件，发布者无需知道订阅者。
- `GPCanvasToolRegistry` —— 新增画布交互 = 新增一个文件 + 注册表加一行，画布主体不改。
- `gen_symbol_packs.py` —— 图元数据驱动：声明几何与端口即可生成图元，无需为每个图元写类。
- `GPIPIDAddon` + `GPAddonLoader` —— 商业化插件契约**与加载器**：扫描目录 → 实例化 → 每条候选一条诊断 →
  隔离坏插件 → 按类返回要注入的工具 / 面板 / 导出器 / 图元包（Pro 代码不进本仓，核心只认契约）。
  **契约 v3** 共 12 个钩子，全部公开 `gp*` 命名（钩子是给另一个仓库覆写的，`_` 前缀会把它误标成私有）；
  除工具/面板/导出器/图元包外还有三处挂载点：`gpGetChatPanel()`（对话面板场景路径）、
  `gpGetToolDefs()`（与 MCP 共用的 `{id, description, args, handler}`）、`gpGetValidationHooks()`（追加校验规则）。
  版本协商：`gpContractVersion()` + `GPAddonContract.gpContractVerdict()` → `ok` / `older` / `newer` / `unknown`，结论进加载诊断的 `contract` 键。
  ⚠️ **诚实说明**：`GPAddonLoader` 在 `src/` 里目前**零调用点** —— 外壳还没挂载插件系统，契约只被测试行使。
  挂载属未排期功能，不是已有能力。
- `GPRulePack` + `GPFinding`（`src/core/validation/`）—— DRC 纯规则集（`GPDRCRules`，按 `drc.topo.*` / `drc.sem.*` / `drc.symbol.*` / `drc.doc.*` 等族组织）与发现值对象：不碰 Node、
  不碰 autoload，故 GUI 面板、headless 测试与将来的 CLI 门禁共用同一份实现。

## Testing & CI · 测试与持续集成

测试采用**双轨**：

| 轨 | 位置 | 规模 | 运行命令 |
|---|---|---|---|
| 自研 `GPGTest` | `tests/gp_test_*.gd` | **129 套 / 10,759 条断言**（含架构守卫） | `godot --headless --script res://tests/run_core_tests.gd` |
| `GUT 9.7.1` | `addons/gut`（vendored，MIT） | 5 passing / **3,409 asserts**（桥接 + 原生用例） | `godot --headless --script res://addons/gut/gut_cmdln.gd -gexit` |

桥接脚本 `tests/gut/test_gp_suites.gd` 让 GUT 反射驱动既有 GPGTest 套件，
**无需改写任何既有测试**；新增套件后必须同步 `GP_EXPECTED_SUITES` 常量（防套件静默不加载）。
GUT 的断言数是**弱信号**（桥接对每个方法只加 2 条），**权威永远是 GPGTest 的总断言数**。
GUT 编辑器插件默认**关闭**（常驻会占用约 35% 编辑器启动时间），命令行运行器不受影响。

`.github/workflows/ci.yml`（Godot 4.7，由 `GODOT_TAG` 单点控制版本）四道门禁：

1. `godot --headless --import` —— 注册 `GutTest` 等 class_name（缺此步 GUT 无法启动）
2. `godot --headless --editor --quit` —— 编译扫描
3. `godot --headless --script res://tests/run_core_tests.gd` —— GPGTest 全套（含架构守卫与预算门）
4. `godot --headless --script res://addons/gut/gut_cmdln.gd … -gexit` —— GUT（含桥接），产出 JUnit artifact

任一步失败即 CI 红（GUT 失败时退出码为 1，已实测）。
本地另有两道：单文件 `--check-only` 与运行时冒烟 `--quit-after 90 res://scenes/main.tscn`。

**三项必须同时看**：`failed=0` · 断言总数不下降 · `SCRIPT ERROR` 计数为 0。GDScript 只报错不中断，
套件也可能静默不加载 —— 只看第一项会漏掉后两类事故。
