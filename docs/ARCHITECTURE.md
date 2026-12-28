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
> **本文件是基线数字的唯一出处** —— 其它文档引用它，不复制（复制来的数字第二次修改就会变成谎）。与代码冲突之处，一律以代码为准。
> 门禁：导入 0 错 · GPGTest **155 套 / 13,560 断言 / 0 失败** · GUT 17/17 passing · 编译与冒烟 `SCRIPT ERROR` 实测 **0**（2026-12-28 W20 图元库管理复核）。`src/**/*.gd` **396 文件 / 104,308 行**，Godot 4.7。

## Layers · 分层

| 层 | 路径 | 规模 | 职责 | 说明 |
|---|---|---|---|---|
| UI | `src/ui` | 158 文件 / 46,853 行 | shell（组合根 `GPMainWindow` + 外壳契约 `GPShellHost` + 7 协调者 + 跨图纸控制器 + DRC 呈现器 + **`atelier/` 图元工坊应用（ADR-55）：外壳四标签 = 图鉴 / 全屏编辑宿主 / 卡牌制作 / 图元库（导入入口宿主）+ `GPAtelierHandoff` 1D 移交权威**）、canvas（`GPCanvas2D` + 16 个协作者 + `GPMinimap` 导航小地图含离页出口标记与视口夹取 + `GPStreamTraceLayer` 流程追踪高亮）、tools、panels（含 `GPPIDToolbar` + `GPPaletteCategory` 类目可见性策略 + `GPKnowledgeCardPanel` 知识卡标签页/图鉴启动注册点）、dialogs（含 `symbol_editor/`（含 `GPSymbolSaveService` 保存权威）+ `GPKnowledgeCodex` 图鉴·含嵌入面 gpBuildContent + **卡牌动效/材质权威 `GPCodexCardMotion`/`GPCodexCardMaterials`（批次 3A/3B/3C：动效 + shader + 解锁庆祝）+ 运转原理动画 `GPCodexAnimArchetypes`（原型注册表·六原型·归一化绘制权威）/`GPCodexAnimView`（详情栏播放器）/`GPCodexAnimExport`（一键导出面·传播卡合成·批次 4A/4B/4C）**）、command（`GPCommandPalette` 命令面板）、review | 唯一依赖 Godot 控件与 autoload 的层 |
| App | `src/app` | 65 / 9,345 | 用例编排：命令栈 + **51 条命令** + `GPEditService` + `GPAppDocumentManager` + `GPEventBus` + `GPKnowledgeUnlockService` 放置→解锁纯解析器 + 自动保存 + `rules/` 实时 DRC 调度 | 纯 `RefCounted`，无 UI 引用 |
| Core | `src/core` | 111 / 29,414 | model（`GPPIDGraph` 聚合根）· geometry · validation（DRC 快照/规则/豁免）· view · service（含 `GPStreamTrace` 流程追踪遍历、`GPKnowledgePack` 图鉴卡片校验/匹配、`GPKnowledgePackCore` 内置卡包）· symbol · text · platform · constants | **111 个类无一个是 `Node`** → 可 headless 测试 |
| IO | `src/io` | 48 / 13,730 | `*.pid.json` 读写（`GPProjectIO`）+ 原子写 + schema 迁移 + **DEXPI（Proteus XML）** + **DXF R12 / PDF 1.4** + 导出注册表 + 知识卡包双通道（`GPKnowledgeStore`） | 唯一允许碰 `FileAccess` 的层；DXF/PDF 消费 `GPPrintModel`，自身不做几何 |
| Render | `src/render` | 9 / 2,252 | `GPSymbolView` / `GPEdgeView` 视图节点与绘制器、`GPFrameView`（图框）/ `GPBackgroundView`（底图） | 只读模型；3D 构建为空桩 |
| Autoload | `src/autoload` | 3 / 2,237 | `I18n`（zh/en）、`Settings`（`user://settings.cfg`）、`SnapState`（CAD 开关） | 3 个全局单例，**仅 ui 可依赖** |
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
