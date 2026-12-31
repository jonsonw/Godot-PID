class_name GPKnowledgePackCore
extends RefCounted
# Copyright © 2026 Jonson Wang
# The BUILT-IN knowledge card pack (ADR-54 batch C). Pure DATA — no file access, no state;
# consumed by GPKnowledgeStore.gpCollectAll() as the always-present baseline channel so the
# codex is never empty on a fresh install.
# 内置知识卡包（ADR-54 批次 C）。**纯数据** —— 零文件访问、零状态；由
# GPKnowledgeStore.gpCollectAll() 作为常驻基线通道消费，保证全新安装下图鉴不为空。
#
# WHY HERE / 为何在 core：
# The pack must be reachable from io (below app, below ui). A core const dict is the only
# layering-legal home; content lives beside the validator (GPKnowledgePack) it must satisfy.
# 卡包必须可从 io 层到达（低于 app 与 ui）。core 常量字典是唯一层级合法的家；内容与它必须
# 通过的校验器（GPKnowledgePack）同层而居。
#
# MATCH KEYS / 匹配键：
# Rules use the REAL palette categories (general / valve / pump / tank / instrument, see
# GPSymbolCategories) and REAL dexpi pack display names (assets/symbol_packs/dexpi), so the
# four-rank resolution actually hits the shipped library.
# 规则使用**真实**调色板类别键（general / valve / pump / tank / instrument，见
# GPSymbolCategories）与 dexpi 符号包的真实显示名（assets/symbol_packs/dexpi），
# 使四秩解析真正命中随包符号库。
#
# RED LINE (ADR-54): collection/ difficulty is professional depth, NOT rarity; no gacha,
# no paid unlock. / 红线：星级 = 专业深度，**不是**稀有度；无抽卡、无付费解锁。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

const GP_PACK_NAME: String = "core"
const GP_SOURCE: String = "builtin"

# The whole pack as one dict, validator-shaped (schema v1). Kept as a FUNCTION (not a const)
# so every caller gets a fresh deep copy — a const dict is shared and one consumer's mutation
# would poison every other reader.
# 整包一个字典，按校验器形态（schema v1）。写成**函数**而非 const：每次调用返回全新深拷贝
# —— const 字典是共享的，一个消费方的改动会毒害所有其他读取方。
static func gpPackDict() -> Dictionary:
	# Three card groups assemble the pack (each helper stays under the 200-line FUNCTION
	# budget — ADR-47; the literals are re-evaluated per call, so the fresh-copy semantics
	# of the old single literal are preserved exactly).
	# 三个卡组拼装整包（每个助手都留在 200 行**函数**预算内 —— ADR-47；字面量每次调用
	# 重新求值，旧单字面量的全新拷贝语义原样保留）。
	return {
		"schema_version": 1,
		"pack_name": GP_PACK_NAME,
		"cards": _gpCardsA() + _gpCardsB() + _gpMilestoneCards(),
	}


# Card group A: valves + pump + vessel (safety valve / ball valve / centrifugal pump /
# check valve / vessel). / 卡组 A：阀 + 泵 + 容器（安全阀 / 球阀 / 离心泵 / 止回阀 / 容器）。
static func _gpCardsA() -> Array:
	return [
			{
				"id": "k-core-safety-valve",
				"tier": "verified",
				"difficulty": 4,
				"match": [
					{"category": "valve", "display_name": "角式弹簧安全阀"},
					{"display_name": "Angle Spring-Loaded Safety Valve"},
				],
				"title": {"zh": "安全阀：最后一道独立防线", "en": "Safety Valve: The Last Independent Barrier"},
				"summary": {"zh": "整定压力按最大允许工作压力设定，泄放面积必须覆盖最坏工况的泄放量。",
					"en": "Set pressure follows MAWP; the relief area must cover the worst-case relieving rate."},
				"principle": {"zh": "安全阀是机械自作用式保护，不依赖仪表、电源或人工——因此校验与铅封状态是工艺安全的硬约束。入口压降不得超过整定压力的 3%，出口背压计入平衡与选型。",
					"en": "A safety valve is self-acting mechanical protection independent of instruments, power or operators — its certification and seal state are hard constraints. Inlet loss must stay under 3% of set pressure; outlet back-pressure enters balancing and sizing."},
				"typical_params": [
					{"name": {"zh": "入口压降上限", "en": "Max inlet loss"}, "value": "3", "unit": "%", "note": {"zh": "占整定压力", "en": "of set pressure"}},
					{"name": {"zh": "启闭压差", "en": "Blowdown"}, "value": "7-10", "unit": "%", "note": {"zh": "弹簧式典型值", "en": "typical for spring type"}},
				],
				"safety_points": [
					{"zh": "铅封破损或校验过期 = 保护层失效，按保护层分析降级处理。", "en": "A broken seal or expired certificate = a degraded protection layer per LOPA."},
					{"zh": "泄放管汇不得存液积聚，否则背压抬升实际启跳点。", "en": "Never let the relief header hold liquid: accumulated back-pressure shifts the real set point."},
				],
				"mistakes": [
					{"zh": "把安全阀当截止阀用：加堵板或闸阀隔离而不挂锁。", "en": "Treating it as an isolation valve: blanking or gating it off without a lock."},
				],
				"author": "G-PID Core Team",
				"license": "MIT",
				"rev": "1.0",
			},
			{
				"id": "k-core-ball-valve",
				"tier": "verified",
				"difficulty": 1,
				"match": [
					{"display_name": "球阀"},
					{"display_name": "Ball Valve"},
				],
				"title": {"zh": "球阀：切断而非调节", "en": "Ball Valve: On/Off, Not Throttling"},
				"summary": {"zh": "全通径快开切断阀，软密封不耐高温高速节流磨损。",
					"en": "A full-bore quick-opening shut-off valve; soft seats do not survive hot throttling."},
				"principle": {"zh": "球阀的语义是「开或关」。长期半开节流会把软座冲出沟槽，失去关断能力——图纸上球阀出现在调节回路的执行机构下游时，评审就应追问。",
					"en": "A ball valve's semantic is open or shut. Left half-open for throttling, the soft seat erodes into a leak path — on a P&ID, a ball valve downstream of a control actuator deserves a review question."},
				"author": "G-PID Core Team",
				"license": "MIT",
				"rev": "1.0",
			},
			{
				"id": "k-core-centrifugal-pump",
				"tier": "verified",
				"difficulty": 3,
				"archetype": "pump",
				"match": [
					{"display_name": "离心泵"},
					{"display_name": "Centrifugal Pump"},
					{"category": "pump"},
				],
				"title": {"zh": "离心泵：NPSHa 是生存条件", "en": "Centrifugal Pump: NPSHa Is a Survival Condition"},
				"summary": {"zh": "有效汽蚀余量必须高于必需值并留裕量，否则汽蚀剥蚀叶轮并掉头。",
					"en": "Available NPSH must exceed required NPSH with margin, or cavitation chews the impeller and the head collapses."},
				"principle": {"zh": "NPSHa 由吸入侧布置决定（罐位、管阻、蒸汽压），与泵本身无关——这正是 P&ID 评审的内容：吸入管短而直、罐最低液位到泵入口的高差、最小回流线保护低流量工况。",
					"en": "NPSHa is set by the suction-side layout (level, line loss, vapour pressure), not by the pump — which is exactly what a P&ID review checks: short straight suction, elevation from minimum liquid level, and a minimum-flow line for low-load duty."},
				"typical_params": [
					{"name": {"zh": "NPSH 裕量", "en": "NPSH margin"}, "value": "0.6-1.0", "unit": "m", "note": {"zh": "HI 推荐 ≥0.6 m，烃类更高", "en": "HI recommends >=0.6 m, more for hydrocarbons"}},
				],
				"safety_points": [
					{"zh": "密闭输送易汽化介质时，泵入口侧压力表是汽蚀的第一观测点。", "en": "For vaporising media in closed transfer, the suction gauge is the first cavitation witness."},
				],
				"author": "G-PID Core Team",
				"license": "MIT",
				"rev": "1.0",
			},
			{
				"id": "k-core-check-valve",
				"tier": "verified",
				"difficulty": 2,
				# Explicit archetype: the category map sends "valve" to the GATE drawer, but a
				# check valve swinging shut is a DIFFERENT principle — declare it, never guess.
				# 显式原型：类别映射把 "valve" 送进闸阀绘制器，但止回阀铰接关断是**另一个**
				# 原理 —— 显式声明，绝不瞎猜。
				"archetype": "check",
				"match": [
					{"display_name_re": "止回阀|Check Valve"},
				],
				"title": {"zh": "止回阀：方向防线与水锤", "en": "Check Valve: Direction Barrier and Water Hammer"},
				"summary": {"zh": "防倒流单阀，关闭特性决定水锤烈度。",
					"en": "A one-flow barrier whose closing behaviour decides surge severity."},
				"principle": {"zh": "旋启式止回阀适合低流速大管径；长距离液柱倒流时应考虑缓闭或带阻尼形式。止回阀故障模式是「卡在开位」——它失效后系统往往没有第二道方向防线。",
					"en": "Swing checks suit low-velocity large-bore lines; long liquid columns reversing call for damped or slow-closing types. The failure mode is stuck-open — and downstream of it there is usually no second direction barrier."},
				"author": "G-PID Core Team",
				"license": "MIT",
				"rev": "1.0",
			},
			{
				"id": "k-core-vessel",
				"tier": "verified",
				"difficulty": 3,
				"match": [
					{"category": "tank"},
				],
				"title": {"zh": "容器与储罐：液位即安全裕度", "en": "Vessels and Tanks: Level IS the Safety Margin"},
				"summary": {"zh": "高液位联锁、低液位泵保护与满溢路径都写在一张图上。",
					"en": "High-level trips, pump protection and overfill paths all live on one drawing."},
				"principle": {"zh": "图上每个容器都应能回答四个问题：高高液位去哪（泄放或联锁）、低低液位保护谁（泵）、满溢后往哪流（围堰/导流）、异常工况下呼吸/泄放是否够用。",
					"en": "Every vessel on a drawing should answer four questions: where high-high level goes (relief or trip), who low-low level protects (the pump), where an overfill flows (bund/diversion), and whether breathing/relief capacity covers upsets."},
				"author": "G-PID Core Team",
				"license": "MIT",
				"rev": "1.0",
			},
	]


# Card group B: instrument + valves + exchangers + reciprocating pump (instrument bubble /
# globe valve / butterfly valve / floating-head exchanger / plate exchanger / reciprocating
# pump). / 卡组 B：仪表 + 阀 + 换热器 + 往复泵（仪表气泡 / 截止阀 / 蝶阀 / 浮头式换热器 /
# 板式换热器 / 往复泵）。
static func _gpCardsB() -> Array:
	return [
			{
				"id": "k-core-instrument-bubble",
				"tier": "verified",
				"difficulty": 2,
				"match": [
					{"category": "instrument"},
				],
				"title": {"zh": "仪表气泡：字母位号即功能", "en": "Instrument Bubbles: Letters Are Functions"},
				"summary": {"zh": "首位字母 = 测量变量，后继字母 = 功能；圆内线段区分中控与现场。",
					"en": "First letter = measured variable, succeeding letters = function; the bubble's inner line splits control room from field."},
				"principle": {"zh": "T 代表变送、I 代表指示、C 代表控制、S 代表开关/联锁。PLC/DCS 用方块套气泡表示。评审时联锁类位号（S 结尾）必须能追溯到因果表或 SIL 回路。",
					"en": "T transmits, I indicates, C controls, S switches/interlocks. Shared display gets a square around the bubble. Any interlock tag (ending in S) must trace to a cause & effect table or an SIL loop."},
				"author": "G-PID Core Team",
				"license": "MIT",
				"rev": "1.0",
			},
			{
				"id": "k-core-globe-valve",
				"tier": "verified",
				"difficulty": 2,
				"match": [
					{"display_name": "截止阀"},
					{"display_name": "Globe Valve"},
				],
				"title": {"zh": "截止阀：调节与切断兼得的默认阀型", "en": "Globe Valve: The Default Valve for Throttling AND Shut-off"},
				"summary": {"zh": "阀座与流向垂直的球形阀体，启闭兼可节流，是调节回路最常用的切断阀。",
					"en": "A globe body with a seat perpendicular to flow: it throttles and shuts off, the workhorse of control loops."},
				"principle": {"zh": "截止阀的阀芯行程与流量近似线性（等百分比阀芯更好），允许长期节流——这正是它与球阀的分工。安装有方向：「低进高出」使阀芯承受的冲刷发生在开启侧，关闭密封面不受高速流冲蚀。",
					"en": "Disc travel maps near-linearly to flow (equal-percentage trims do better) and sustained throttling is allowed — the exact opposite of the ball valve's contract. Directional: flow goes UNDER the disc and up, so the seat sees erosion on the opening side, not on the sealing face."},
				"typical_params": [
					{"name": {"zh": "流向", "en": "Flow direction"}, "value": "低进高出", "note": {"zh": "阀体箭头方向，装反加速冲蚀", "en": "follow the body arrow; reversed flow erodes the seat"}},
				],
				"mistakes": [
					{"zh": "把截止阀装反：关闭密封面变成冲刷面，大差压下几次行程就内漏。", "en": "Installing it backwards: the sealing face becomes the erosion face and leaks after a few strokes at high dp."},
				],
				"author": "G-PID Core Team",
				"license": "MIT",
				"rev": "1.0",
			},
			{
				"id": "k-core-butterfly-valve",
				"tier": "verified",
				"difficulty": 2,
				"match": [
					{"display_name": "蝶阀"},
					{"display_name": "Butterfly Valve"},
				],
				"title": {"zh": "蝶阀：大口径的经济阀", "en": "Butterfly Valve: The Large-Bore Economy Valve"},
				"summary": {"zh": "90° 旋转的圆盘阀板，重量与成本随口径增长最慢，大口径水管线的默认选择。",
					"en": "A 90° rotating disc whose weight and cost grow slowest with bore size — the default for large water lines."},
				"principle": {"zh": "蝶阀的开度-流量特性强烈非线性：小开度流量爬升快、易汽蚀冲蚀阀板边缘。中线式（弹性座）适合低压；双偏心/三偏心式才能担当大差压切断。阀板在管内占位，球阀换蝶阀时要核对安装与清管空间。",
					"en": "Its opening-to-flow curve is strongly non-linear: flow ramps fast at small openings and the disc edge cavitates. Concentric resilient seats suit low pressure; double/triple eccentric designs are required for high-dp isolation. The disc lives INS the bore — swapping a ball valve for a butterfly one demands re-checking clearance and pigging space."},
				"typical_params": [
					{"name": {"zh": "适用口径", "en": "Typical bore"}, "value": "DN80 以上", "note": {"zh": "口径越大经济性越显著", "en": "the economy grows with size"}},
				],
				"author": "G-PID Core Team",
				"license": "MIT",
				"rev": "1.0",
			},
			{
				"id": "k-core-floating-head-exchanger",
				"tier": "verified",
				"difficulty": 4,
				"match": [
					{"display_name": "浮头式管束换热器"},
					{"display_name": "Floating-Head Tube-Bundle Heat Exchanger"},
				],
				"title": {"zh": "浮头式换热器：热应力与清洗的平衡解", "en": "Floating-Head Exchanger: Balancing Thermal Stress and Cleaning"},
				"summary": {"zh": "管束一端自由浮动的管壳式换热器——温差大不怕热应力，管束可抽出清洗。",
					"en": "A shell-and-tube unit whose bundle floats freely at one end — large temperature differences without thermal stress, and the bundle pulls out for cleaning."},
				"principle": {"zh": "固定管板式换热器在壳程与管程温差大时，管束与壳体互相拉扯产生热应力；浮头式让管束自由伸缩化解这一矛盾，并允许整束抽出机械清洗。代价是浮头处的内漏通道隐蔽：试压必须管程、壳程分别覆盖，浮头密封是检修重点。",
					"en": "A fixed-tubesheet unit under a large shell/tube temperature difference stretches the tubes against the shell — thermal stress. The floating head lets the bundle expand freely and pull out whole for mechanical cleaning. The price: the floating-head joint is a HIDDEN leak path — hydrotest both sides separately and treat the head gasket as the maintenance focus."},
				"typical_params": [
					{"name": {"zh": "壳程/管程温差适用", "en": "Shell/tube dT"}, "value": "> 50", "unit": "°C", "note": {"zh": "超过即优先浮头或 U 形管", "en": "beyond this prefer floating-head or U-tube"}},
				],
				"safety_points": [
					{"zh": "管束内漏（如壳侧低压腐蚀性介质窜入管侧产品）是隐蔽污染源——试压与组分监控双保险。", "en": "A tube leak quietly contaminates the tube-side product from the shell side — hydrotest both sides AND monitor composition."},
				],
				"author": "G-PID Core Team",
				"license": "MIT",
				"rev": "1.0",
			},
			{
				"id": "k-core-plate-exchanger",
				"tier": "verified",
				"difficulty": 3,
				"match": [
					{"display_name": "板式换热器"},
					{"display_name": "Plate-Type Heat Exchanger"},
				],
				"title": {"zh": "板式换热器：高效但娇气的紧凑传热", "en": "Plate Exchanger: Compact and Efficient, but Demanding"},
				"summary": {"zh": "波纹板片间薄流道传热，传热系数数倍于管壳式；垫片与间隙是它的软肋。",
					"en": "Corrugated plates form thin channels with several times the heat-transfer coefficient of shell-and-tube; gaskets and clearances are its soft spots."},
				"principle": {"zh": "薄流道 + 波纹扰动使传热系数可达管壳式的 3-5 倍，且接近逆流温差的极限（温度交叉可行）。代价：板片间隙小（毫米级），含颗粒/纤维介质易堵，优先用于洁净介质；垫片材料决定耐温与耐介质上限，选型时逐项核对化学相容性。",
					"en": "Thin channels with corrugation-induced turbulence reach 3-5x the shell-and-tube coefficient and allow temperature cross (near counter-current limits). The price: millimetre-scale clearances clog with particles or fibres — clean duties only; the gasket compound sets the temperature and media ceiling, so verify chemical compatibility item by item."},
				"author": "G-PID Core Team",
				"license": "MIT",
				"rev": "1.0",
			},
			{
				"id": "k-core-reciprocating-pump",
				"tier": "verified",
				"difficulty": 3,
				# Explicit yet UNREGISTERED archetype: the category map would lend the centrifugal
				# impeller drawer to a positive-displacement pump — a FAKE animation. Declaring a
				# key nobody registered yields the honest blank instead (discipline ⑥).
				# 显式但**未注册**的原型：类别映射会把离心叶轮绘制器借给容积式泵 —— 那是假动画。
				# 声明一个无人注册的键换来诚实的空白（纪律⑥）。
				"archetype": "reciprocating",
				"match": [
					{"display_name": "往复泵"},
					{"display_name": "Reciprocating Pump"},
				],
				"title": {"zh": "往复泵：流量不问背压，出口必须泄放", "en": "Reciprocating Pump: Flow Ignores Back-pressure; The Discharge MUST Relieve"},
				"summary": {"zh": "容积式泵，流量由冲程决定、与管路背压无关；脉动输出，出口闭死即超压。",
					"en": "A positive-displacement pump: flow is set by the stroke, indifferent to line back-pressure; pulsating output, and a dead-headed discharge overpressurizes."},
				"principle": {"zh": "容积式泵每冲程排送固定体积，理论上压力可无限升高——出口管线闭死时泵会顶破最薄弱处，因此出口必须设安全泄放阀。流量脉动需要缓冲罐稳压；吸入侧还要校核加速度头（惯性损失），它常比 NPSHr 更早卡死选型。",
					"en": "Each stroke displaces a fixed volume and the pressure can, in theory, rise without bound — dead-head the discharge and the pump bursts the weakest point, so a relief valve on the discharge is mandatory. Pulsating flow needs a pulsation dampener; the suction side additionally checks ACCELERATION head, which usually binds the selection before NPSHr does."},
				"typical_params": [
					{"name": {"zh": "出口泄放", "en": "Discharge relief"}, "value": "必须", "note": {"zh": "容积泵闭死运行 = 超压事故", "en": "dead-heading a PD pump IS an overpressure event"}},
				],
				"safety_points": [
					{"zh": "严禁在往复泵出口设置截止阀而无泄放保护——这是容积泵与离心泵最本质的安全差异。", "en": "Never allow a block valve on the discharge without relief — the single most important safety difference from a centrifugal pump."},
				],
				"author": "G-PID Core Team",
				"license": "MIT",
				"rev": "1.0",
			},
	]


# Card group C: the MILESTONE (achievement) cards. Their only match category is
# "milestone" — no shipped symbol carries it, so the PLACEMENT funnel can never unlock
# them; the behavior milestones in GPKnowledgeMilestones (ui) are the ONLY unlock path.
# 卡组 C：**成就**卡。唯一匹配类别是 "milestone" —— 随包符号无一携带，**放置**漏斗
# 永远解锁不了它们；GPKnowledgeMilestones（ui）的行为里程碑是唯一解锁路径。
static func _gpMilestoneCards() -> Array:
	return [
			{
				"id": "k-core-milestone-first-save",
				"tier": "verified",
				"difficulty": 1,
				"match": [
					{"category": "milestone"},
				],
				"unlock_hint": {"zh": "成就卡：首次保存工程后自动解锁。", "en": "Milestone card: unlocks after your first project save."},
				"title": {"zh": "首存：一个文件就是全部数据", "en": "First Save: One File IS All the Data"},
				"summary": {"zh": "第一次把图纸存成 *.pid.json —— 你的图元包、符号与配置都嵌在这一个文件里。",
					"en": "The first save writes a *.pid.json — your symbol packs, symbols and settings all ride inside that single file."},
				"principle": {"zh": "G-PID 的数据主权主张落在存盘动作上：自定义图元包默认嵌入 *.pid.json（自包含、可移植、无锁定），换一台机器打开同一个文件，符号与图面一个不少。保存是所有后续协作（校审、修订、加密）的前提。",
					"en": "G-PID's data-sovereignty claim lands on the save action: custom symbol packs embed into the *.pid.json by default (self-contained, portable, no lock-in) — open the same file on another machine and not one symbol is missing. Saving is the prerequisite for everything downstream: review, revisions, encryption."},
				"author": "G-PID Core Team",
				"license": "MIT",
				"rev": "1.0",
			},
			{
				"id": "k-core-milestone-first-review",
				"tier": "verified",
				"difficulty": 2,
				"match": [
					{"category": "milestone"},
				],
				"unlock_hint": {"zh": "成就卡：图纸首次通过校审（到达审定态）后自动解锁。", "en": "Milestone card: unlocks the first time a sheet passes review (reaches approved)."},
				"title": {"zh": "首审：校审链是组织防线", "en": "First Review: The Chain Is the Organisational Barrier"},
				"summary": {"zh": "第一次走完校审链到达「审定」——设计、校对、审核、审定四级签字全部落袋。",
					"en": "The first sheet reaches APPROVED — designer, checker, auditor and final approver have all signed."},
				"principle": {"zh": "四级校审不是仪式，是独立保护层：设计错误由不同的人、以不同的关注点拦截（设计看工艺意图、校对看管线/标注完整性、审核看安全设施、审定看全局）。图纸未经审定不可出图——这与安全阀铅封同一个道理：签字状态就是保护层状态。",
					"en": "The four-level chain is not ceremony; it is a layer of protection: different people with different focus catch different errors (intent vs completeness vs safety devices vs the whole). No issue without approval — the same logic as a sealed relief valve: the signature state IS the protection-layer state."},
				"author": "G-PID Core Team",
				"license": "MIT",
				"rev": "1.0",
			},
			{
				"id": "k-core-milestone-first-import",
				"tier": "verified",
				"difficulty": 2,
				"match": [
					{"category": "milestone"},
				],
				"unlock_hint": {"zh": "成就卡：首次通过导入向导落库图元后自动解锁。", "en": "Milestone card: unlocks the first time the import wizard lands symbols into your library."},
				"title": {"zh": "首导：你的符号资产库开始生长", "en": "First Import: Your Symbol Library Starts Growing"},
				"summary": {"zh": "第一次把 SVG / DXF 图元导入图元库——从此它跟着卡包与图纸走。",
					"en": "The first SVG / DXF symbols land in your library — from now on they travel with your packs and drawings."},
				"principle": {"zh": "导入不是复制粘贴：图元经归一化（统一比例与锚点）、编号分配（max+1 永不回收）后落库为可复用资产。DXF/SVG 导入的图元与内置图元在图面上应等比例呈现——若导入符号巨大而内置符号正常，那是注册路径漏了归一化，重开图纸即可治愈。",
					"en": "Import is not copy-paste: symbols are canonicalized (uniform scale and anchors), numbered (max+1, never recycled) and stored as reusable assets. An imported symbol and a built-in one must render at the SAME scale — an oversized import means a registration path skipped canonicalization; reopening the drawing heals it."},
				"author": "G-PID Core Team",
				"license": "MIT",
				"rev": "1.0",
			},
			{
				"id": "k-core-milestone-first-ready",
				"tier": "verified",
				"difficulty": 3,
				"match": [
					{"category": "milestone"},
				],
				"unlock_hint": {"zh": "成就卡：图纸就绪度首次达到 100% 后自动解锁。", "en": "Milestone card: unlocks the first time drawing readiness reaches 100%."},
				"title": {"zh": "竣工：完成是可核验的状态", "en": "Completion: Finished Is a Verifiable State"},
				"summary": {"zh": "第一次把就绪度推满——管线无悬空、位号齐全、标题栏就位。",
					"en": "The first time you max out readiness — no dangling pipes, tags complete, title block filled."},
				"principle": {"zh": "「画完了」不该凭感觉，而是可核验的状态：就绪度把图面合规拆成逐条可检查的准则（悬空、位号、标题栏，后续还会并入 DRC 与校审）。满格不是终点而是起点——校审链与修订都建立在一张就绪的图上。",
					"en": "\"Finished\" should not be a feeling but a verifiable state: readiness breaks drawing compliance into checkable criteria (dangling ends, tags, title block — DRC and review join later). A full bar is a beginning, not an end: the review chain and revisions all build on a ready drawing."},
				"author": "G-PID Core Team",
				"license": "MIT",
				"rev": "1.0",
			},
	]
