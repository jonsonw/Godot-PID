extends GutTest
# Copyright © 2026 Jonson Wang
# GUT-NATIVE pins for the codex card materials (ADR-55 batch 3B). GPGTest's _initialize phase
# has NO ready tree (probe-proven, batch 3A), so the IN-TREE behavior — a sheen really
# attaching on hover/selected, the reveal really dissolving and stripping its material at
# the end, the theme refresh really re-dressing live materials — can only be pinned here,
# where views are REALLY in the tree (lesson ⑤).
# 卡牌材质的 **GUT 原生钉**（ADR-55 批次 3B）。GPGTest 的 _initialize 阶段**树永不就绪**
#（批次 3A 探针实证），故入树行为 —— 悬停/选中真挂流光、揭示真溶解且结束剥离材质、主题
# 刷新真给活材质换装 —— 只能在此钉住：GUT 下视图**真实在树**（教训⑤）。

# Locked face wears the grain; the sheen is REFUSED (grain never sparkles — ADR-54).
# 锁面穿灰噪；流光**被拒**（灰噪绝不闪光 —— ADR-54）。
func test_locked_face_refuses_sheen() -> void:
	var gpW: GPCodexCardWidget = GPCodexCardWidget.new()
	add_child_autofree(gpW)
	gpW.gpSetup({"id": "gm1", "tier": "community", "title": {"zh": "阀", "en": "Valve"},
			"match": [{"category": "valve"}]}, "zh", true)
	assert_true(gpW.material is ShaderMaterial, "the locked face wears a material / 锁面穿材质")
	assert_eq(str(gpW.get_meta(GPCodexCardMaterials.GP_META_MAT_KIND)), "locked",
			"the meta names the grain / meta 标注灰噪")
	gpW._gpOnHover(true)
	assert_eq(str(gpW.get_meta(GPCodexCardMaterials.GP_META_MAT_KIND)), "locked",
			"hover on a locked card keeps the grain / 锁卡悬停仍是灰噪")


# A collected card attaches the sheen on hover/selected and returns to NO material at rest.
# 已收集卡在悬停/选中时挂流光，静止时回到**无材质**。
func test_sheen_attaches_and_rest_strips() -> void:
	var gpW: GPCodexCardWidget = GPCodexCardWidget.new()
	add_child_autofree(gpW)
	gpW.gpSetup({"id": "gm2", "tier": "verified", "title": {"zh": "泵", "en": "Pump"},
			"match": [{"category": "pump"}]}, "zh", false)
	assert_null(gpW.material, "a collected face starts bare / 已收集面起步无材质")
	gpW._gpOnHover(true)
	var gpMat: ShaderMaterial = gpW.material as ShaderMaterial
	assert_true(gpMat != null
			and str(gpW.get_meta(GPCodexCardMaterials.GP_META_MAT_KIND)) == "sheen",
			"hover attaches the sheen / 悬停挂上流光")
	if gpMat != null:
		assert_eq(float(gpMat.get_shader_parameter("gp_active")), 1.0,
				"the sheen is ACTIVE while hovered / 悬停期间流光**激活**")
	gpW._gpOnHover(false)
	assert_null(gpW.material, "rest strips the sheen entirely / 静止完全剥离流光")
	assert_false(gpW.has_meta(GPCodexCardMaterials.GP_META_MAT_KIND),
			"rest clears the material meta / 静止清掉材质 meta")
	# The selection route attaches it too (same state source, spec §6A.1).
	# 选中路由同样挂流光（同一状态源，规格 §6A.1）。
	gpW.gpSetSelected(true)
	assert_eq(str(gpW.get_meta(GPCodexCardMaterials.GP_META_MAT_KIND)), "sheen",
			"selection attaches the sheen / 选中挂上流光")
	gpW.gpSetSelected(false)
	assert_null(gpW.material, "deselect returns to bare / 取消选中回到无材质")


# The reveal really dissolves: material attached + meta-tracked tween, then BOTH stripped.
# 揭示真溶解：材质挂上 + tween 被 meta 跟踪，随后**两者**都被剥离。
func test_reveal_dissolves_then_strips() -> void:
	var gpW: GPCodexCardWidget = GPCodexCardWidget.new()
	add_child_autofree(gpW)
	gpW.gpSetup({"id": "gm3", "tier": "community", "title": {"zh": "罐", "en": "Tank"},
			"match": [{"category": "tank"}]}, "zh", false)
	GPCodexCardMotion.gpPlayReveal(gpW, true)
	assert_eq(str(gpW.get_meta(GPCodexCardMaterials.GP_META_MAT_KIND)), "reveal",
			"the reveal claims the material slot / 揭示占用材质槽位")
	assert_true(gpW.has_meta(GPCodexCardMotion.GP_META_TWEEN),
			"the reveal tween is live / 揭示 tween 已存活")
	# Past the 0.5 s window: the material and BOTH metas are gone (no idle cost).
	# 越过 0.5s 窗口：材质与**两个** meta 全部消失（零空闲成本）。
	await wait_seconds(0.7)
	assert_null(gpW.material, "the reveal material is stripped at the end / 揭示材质最终剥离")
	assert_false(gpW.has_meta(GPCodexCardMaterials.GP_META_MAT_KIND),
			"the kind meta is released / 类别 meta 已释放")
	assert_false(gpW.has_meta(GPCodexCardMotion.GP_META_TWEEN),
			"the tween slot is released / tween 槽位已释放")


# Discipline ⑤ live: the theme refresh re-dresses the CURRENT materials (locked tint,
# sheen color) — both palettes verified on a live widget.
# 纪律⑤**活验证**：主题刷新给**当前**材质重新换装（灰噪色调、流光颜色）—— 双调色板都在
# 活控件上验证。
func test_theme_refresh_redresses_live_materials() -> void:
	var gpW: GPCodexCardWidget = GPCodexCardWidget.new()
	add_child_autofree(gpW)
	gpW.gpSetup({"id": "gm4", "tier": "community", "title": {"zh": "管", "en": "Pipe"},
			"match": [{"category": "pipe"}]}, "zh", true)
	GPCodexCardMaterials.gpRefreshTheme([gpW], false)
	assert_eq((gpW.material as ShaderMaterial).get_shader_parameter("gp_tint"),
			GPCodexCardMaterials.GP_LOCKED_TINT_LIGHT,
			"the locked tint follows the light palette / 灰噪色调随浅色调色板")
	GPCodexCardMaterials.gpRefreshTheme([gpW], true)
	assert_eq((gpW.material as ShaderMaterial).get_shader_parameter("gp_tint"),
			GPCodexCardMaterials.GP_LOCKED_TINT_DARK,
			"the locked tint follows the dark palette / 灰噪色调随深色调色板")
	gpW.gpSetup({"id": "gm5", "tier": "verified", "title": {"zh": "线", "en": "Line"},
			"match": [{"category": "line"}]}, "zh", false)
	gpW._gpOnHover(true)
	GPCodexCardMaterials.gpRefreshTheme([gpW], false)
	assert_eq((gpW.material as ShaderMaterial).get_shader_parameter("gp_sheen_color"),
			GPCodexCardMaterials.GP_SHEEN_COLOR_LIGHT,
			"the sheen color follows the light palette / 流光颜色随浅色调色板")
