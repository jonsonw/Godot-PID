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
	return {
		"schema_version": 1,
		"pack_name": GP_PACK_NAME,
		"cards": [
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
		],
	}
