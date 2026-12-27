class_name GPCodexCardMaterials
extends RefCounted
# Copyright © 2026 Jonson Wang
# The MATERIAL AUTHORITY of the codex card board (ADR-55 batch 3B, spec §6A.2/6A.3): every
# ShaderMaterial a card wears is built HERE — pure static, dual-theme uniform palettes,
# no state kept. Discipline ② of the motion spec: a RESTING collected card wears NO
# material (zero GPU cost); the locked face wears the grain material constantly (low
# frequency by design); the reveal material exists ONLY inside its 0.5 s window.
# 图鉴卡牌看板的**材质权威**（ADR-55 批次 3B，规格 §6A.2/6A.3）：卡牌穿戴的每枚
# ShaderMaterial 都在这里构建 —— 纯静态、双主题 uniform 调色板、不持状态。动效纪律②：
# 静止的已收集卡**不挂任何材质**（零 GPU 成本）；锁态面**低频常驻**灰噪材质；揭示材质
# 只存在于其 0.5s 窗口内。
#
# Discipline ⑤: dual-theme uniforms — dark/light palettes are both wired here and refreshed
# via gpRefreshTheme. The app currently ships ONE dark theme (Settings._gpLoadTheme loads
# gp_dark.tres as the root theme base), so gpThemeIsDark() returns true; the moment a light
# theme ships, flipping that single query (or passing an explicit flag) re-dresses every card.
# 纪律⑤：双主题 uniform —— 深/浅两套调色板都在此处接线，经 gpRefreshTheme 刷新。应用
# 当前只有**一套深色主题**（Settings._gpLoadTheme 以 gp_dark.tres 作根主题基底），故
# gpThemeIsDark() 返回 true；浅色主题上线之日，翻转这一个查询（或显式传参）即可给所有卡
# 换装。
#
# ADR-54 red lines ride along: locked grain is a COLLECTION state, never a rarity visual;
# the reveal is the unlock-CONFIRM effect (翻转), never pack-opening (开包).
# ADR-54 红线随行：灰噪是收集状态，绝非稀有度视觉；揭示是解锁确认效果（翻转），绝非开包。
#
# Coding rule: every variable declares its type explicitly.
# 编码规范：所有变量均显式声明类型。

# The three shader resources (spec §6A.2 — new files, budget-table exempt).
# 三枚 shader 资源（规格 §6A.2 —— 新文件，预算表外）。
const GP_SHADER_SHEEN: Shader = preload("res://assets/shaders/card_sheen.gdshader")
const GP_SHADER_LOCKED: Shader = preload("res://assets/shaders/card_locked.gdshader")
const GP_SHADER_REVEAL: Shader = preload("res://assets/shaders/card_reveal.gdshader")

# Meta key naming WHICH material a widget currently wears (sheen/locked/reveal).
# meta 键：标注控件当前穿的是**哪**枚材质（sheen/locked/reveal）。
const GP_META_MAT_KIND: String = "gp_mat_kind"
const GP_KIND_SHEEN: String = "sheen"
const GP_KIND_LOCKED: String = "locked"
const GP_KIND_REVEAL: String = "reveal"

# DARK palette (the effective theme). Amber sheen reads hot on the dark chrome; the locked
# tint leans cold so uncollected faces visibly recede; the reveal edge is the same amber.
# **深色**调色板（当前生效主题）。琥珀流光在深色底上读作炽热；锁态色调偏冷使未收集面
# 明显后退；揭示前沿用同一琥珀。
const GP_SHEEN_COLOR_DARK: Color = Color(1.0, 0.82, 0.38)
const GP_SHEEN_INTENSITY_DARK: float = 0.38
const GP_LOCKED_TINT_DARK: Color = Color(0.78, 0.80, 0.84)
const GP_REVEAL_EDGE_DARK: Color = Color(1.0, 0.80, 0.35)

# LIGHT palette (wired, dormant until a light theme ships). Deeper amber (a pale band would
# wash out on light chrome), warmer locked tint, slightly softer intensities.
# **浅色**调色板（已接线，浅色主题上线前休眠）。更深的琥珀（浅底上淡光带会被冲淡）、
# 锁态色调更暖、强度略柔。
const GP_SHEEN_COLOR_LIGHT: Color = Color(0.85, 0.62, 0.15)
const GP_SHEEN_INTENSITY_LIGHT: float = 0.30
const GP_LOCKED_TINT_LIGHT: Color = Color(0.72, 0.73, 0.76)
const GP_REVEAL_EDGE_LIGHT: Color = Color(0.82, 0.58, 0.12)


# The theme query every factory rides. ONE dark theme today; the flip point when light ships.
# 所有工厂共用的主题查询。今天只有深色；浅色上线时的翻转点。
static func gpThemeIsDark() -> bool:
	return true


# The sheen material, INACTIVE by default (a freshly attached sheen draws nothing until the
# motion routing turns gp_active on).
# 流光材质，**默认未激活**（刚挂上的流光在动效路由打开 gp_active 前什么都不画）。
static func gpSheenMaterial(gpDark: bool) -> ShaderMaterial:
	var gpMat: ShaderMaterial = ShaderMaterial.new()
	gpMat.shader = GP_SHADER_SHEEN
	gpMat.set_shader_parameter("gp_active", 0.0)
	gpMat.set_shader_parameter("gp_sheen_color",
			GP_SHEEN_COLOR_DARK if gpDark else GP_SHEEN_COLOR_LIGHT)
	gpMat.set_shader_parameter("gp_intensity",
			GP_SHEEN_INTENSITY_DARK if gpDark else GP_SHEEN_INTENSITY_LIGHT)
	return gpMat


# The locked grain material (low-frequency constant wear, spec §6A.2-②).
# 灰噪材质（低频常驻，规格 §6A.2-②）。
static func gpLockedMaterial(gpDark: bool) -> ShaderMaterial:
	var gpMat: ShaderMaterial = ShaderMaterial.new()
	gpMat.shader = GP_SHADER_LOCKED
	gpMat.set_shader_parameter("gp_tint",
			GP_LOCKED_TINT_DARK if gpDark else GP_LOCKED_TINT_LIGHT)
	return gpMat


# The reveal dissolve material, parked at progress 0 (fully intact until the tween drives it).
# 揭示 dissolve 材质，停在进度 0（tween 驱动前完全完整）。
static func gpRevealMaterial(gpDark: bool) -> ShaderMaterial:
	var gpMat: ShaderMaterial = ShaderMaterial.new()
	gpMat.shader = GP_SHADER_REVEAL
	gpMat.set_shader_parameter("gp_progress", 0.0)
	gpMat.set_shader_parameter("gp_edge_color",
			GP_REVEAL_EDGE_DARK if gpDark else GP_REVEAL_EDGE_LIGHT)
	return gpMat


# Sheen routing for ONE widget: on = attach the sheen material; off = restore the honest
# rest face (locked -> grain material, collected -> NO material). Tree-less widgets are an
# honest no-op (discipline ① — headless gates always see the final state).
# 单控件的流光路由：on = 挂流光材质；off = 还原诚实的静止面（锁卡 -> 灰噪材质，已收集 ->
# **无**材质）。不入树的控件是诚实 no-op（纪律① —— headless 门禁永远看到终态）。
static func gpApplySheen(gpW: Control, gpOn: bool) -> void:
	if gpW == null or not gpW.is_inside_tree():
		return
	# A LIVE reveal owns the face — a hover landing during a celebration must not steal the
	# dissolve material (batch 3C; the off path already declines via _gpRestoreRest).
	# 进行中的揭示**拥有**卡面 —— 庆祝期间落下的悬停绝不抢走 dissolve 材质（批次 3C；
	# off 路径已由 _gpRestoreRest 让位）。
	if gpW.has_meta(GP_META_MAT_KIND) \
			and str(gpW.get_meta(GP_META_MAT_KIND)) == GP_KIND_REVEAL:
		return
	if gpOn:
		var gpMat: ShaderMaterial = gpSheenMaterial(gpThemeIsDark())
		gpMat.set_shader_parameter("gp_active", 1.0)
		gpW.material = gpMat
		gpW.set_meta(GP_META_MAT_KIND, GP_KIND_SHEEN)
	else:
		_gpRestoreRest(gpW)


# Rest face after any effect ends: locked keeps its grain, collected wears nothing.
# 任何效果结束后的静止面：锁卡保留灰噪，已收集卡不穿材质。
static func _gpRestoreRest(gpW: Control) -> void:
	if gpW.has_meta(GP_META_MAT_KIND) \
			and str(gpW.get_meta(GP_META_MAT_KIND)) == GP_KIND_REVEAL:
		return  # A live reveal owns the material — never steal it mid-dissolve. / 揭示进行中 —— 绝不中途抢走材质。
	var gpLocked: bool = gpW.has_meta(GP_META_MAT_KIND) \
			and str(gpW.get_meta(GP_META_MAT_KIND)) == GP_KIND_LOCKED
	if gpLocked:
		gpW.material = gpLockedMaterial(gpThemeIsDark())
	else:
		gpW.material = null
		gpW.remove_meta(GP_META_MAT_KIND)


# Discipline ⑤ entry point: re-dress every widget's CURRENT material for the given theme.
# Locked/sheen materials are rebuilt; a live reveal is refreshed IN PLACE (its tween holds
# the material reference — replacing it would orphan the progress drive).
# 纪律⑤入口：按给定主题给每块控件的**当前**材质重新换装。锁态/流光材质重建；进行中的
# 揭示**原位**刷新 uniform（其 tween 持有材质引用 —— 换材质会孤儿化进度驱动）。
static func gpRefreshTheme(gpWidgets: Array, gpDark: bool) -> void:
	for gpV in gpWidgets:
		var gpW: Control = gpV as Control
		if gpW == null or not gpW.has_meta(GP_META_MAT_KIND):
			continue
		var gpKind: String = str(gpW.get_meta(GP_META_MAT_KIND))
		if gpKind == GP_KIND_REVEAL:
			var gpMat: ShaderMaterial = gpW.material as ShaderMaterial
			if gpMat != null:
				gpMat.set_shader_parameter("gp_edge_color",
						GP_REVEAL_EDGE_DARK if gpDark else GP_REVEAL_EDGE_LIGHT)
		elif gpKind == GP_KIND_LOCKED:
			gpW.material = gpLockedMaterial(gpDark)
		elif gpKind == GP_KIND_SHEEN:
			gpW.material = gpSheenMaterial(gpDark)
