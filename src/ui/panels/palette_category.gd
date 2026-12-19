class_name GPPaletteCategory
extends RefCounted
# Copyright © 2026 Jonson Wang
#
# Single owner of ONE category block's VISIBILITY policy in the left symbol dock:
# the preview cap (default first N tiles), the expand / collapse toggle and the
# per-symbol gear checklist. The checklist was moved here verbatim from toolbar.gd so
# the dock could take the preview feature WITHOUT growing past its ADR-47 budget
# (budgets only go down; toolbar.gd's row is frozen at 827).
# 左侧图元库单个类目块「可见性策略」的唯一归属：预览上限（默认前 N 个图块）、展开 /
# 收起开关与逐图元齿轮清单。齿轮清单自 toolbar.gd 原样迁入 —— 使停靠栏在不突破
# ADR-47 预算的前提下获得预览功能（预算只减不增；toolbar.gd 行数冻结在 827）。
#
# Design notes / 设计要点:
# 1. One policy owner: BOTH the gear checklist and the preview cap write child visibility
#    through gpApplyPreview(), so the two can never fight each other (before this, the gear
#    wrote visible directly and any future cap would have silently overwritten it).
#    唯一策略归属：齿轮清单与预览上限都经由 gpApplyPreview() 写子项可见性，二者永不打架
#   （此前齿轮直接写 visible，将来一旦加上限就会被静默覆盖）。
# 2. All functions are STATIC and stateless — the expanded state lives in the dock's
#    gpExpanded Dictionary (dictionaries pass by reference), so a re-render (search /
#    locale / font) preserves it under exactly the same contract as gpCollapsed.
#    全部静态且无状态 —— 展开状态保存在停靠栏的 gpExpanded 字典（字典按引用传递），
#    搜索 / 语言 / 字号重渲染后与 gpCollapsed 在同一契约下保持不变。
# 3. The preview counts only symbols the user has NOT unticked in the gear menu, so the
#    first-20 preview never leaves hidden holes (GPSymbolGrid lays out visible children
#    only).
#    预览只统计齿轮菜单未取消勾选的图元，前 20 预览不留隐藏空洞
#   （GPSymbolGrid 只排布可见子项）。

# Default number of tiles a category shows before the expand toggle appears.
# 出现展开开关之前，每个类目默认显示的图块数。
const GP_PREVIEW_COUNT: int = 20


# Apply the visibility policy onto one category grid: a tile shows iff its symbol is not
# gear-hidden AND (preview cap not yet reached OR the category is expanded). Returns the
# number of non-hidden symbols — the total the expand button displays.
# 把可见性策略应用到类目网格：图块可见 ⟺ 未被齿轮隐藏 且（未触及预览上限 或 类目已展开）。
# 返回未隐藏图元数 —— 即展开按钮显示的总数。
static func gpApplyPreview(gpGrid: GPSymbolGrid, gpCat: String, gpExpanded: Dictionary) -> int:
	var gpShown: int = 0
	for gpC in gpGrid.get_children():
		var gpItem: GPSymbolPaletteItem = gpC as GPSymbolPaletteItem
		if gpItem == null or gpItem.gpDef == null:
			continue
		var gpAllowed: bool = not bool(Settings.gpPaletteHidden.get(gpItem.gpDef.gpId, false))
		if gpAllowed:
			gpItem.visible = gpShown < GP_PREVIEW_COUNT or bool(gpExpanded.get(gpCat, false))
			gpShown += 1
		else:
			gpItem.visible = false
	gpGrid.update_minimum_size()
	gpGrid.queue_sort()
	return gpShown


# Build the flat expand / collapse toggle shown under a truncated category grid. The
# caption derives from the CURRENT state, so the caller may create the button before or
# after gpApplyPreview().
# 构建截断类目网格下方的扁平「展开 / 收起」开关。文案由**当前状态**推导，
# 调用方在 gpApplyPreview() 之前或之后创建按钮均可。
static func gpExpandButton(gpGrid: GPSymbolGrid, gpCat: String, gpExpanded: Dictionary) -> Button:
	var gpBtn: Button = Button.new()
	gpBtn.flat = true
	gpBtn.focus_mode = Control.FOCUS_NONE
	gpBtn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	gpBtn.clip_text = true
	gpBtn.add_theme_font_size_override("font_size", maxi(11, Settings.gpEffectiveFontSize() - 2))
	gpBtn.text = gpButtonText(bool(gpExpanded.get(gpCat, false)),
		gpApplyPreview(gpGrid, gpCat, gpExpanded))
	return gpBtn


# Button caption: "Expand all (N)" while folded / "Collapse" while expanded — the arrow
# follows the category headers' ▾ / ▸ convention.
# 按钮文案：折叠态「展开全部 (N)」/ 展开态「收起」—— 箭头沿用类目标题的 ▾ / ▸ 惯例。
static func gpButtonText(gpShowAll: bool, gpTotal: int) -> String:
	if gpShowAll:
		return "▸ " + I18n.gpTr("symbol_lib.collapse_all")
	return "▾ %s (%d)" % [I18n.gpTr("symbol_lib.expand_all"), gpTotal]


# Flip the category's expanded state, re-apply the preview and refresh the caption.
# 翻转类目的展开状态，重应用预览并刷新文案。
static func gpTogglePreview(gpGrid: GPSymbolGrid, gpCat: String, gpExpanded: Dictionary,
		gpBtn: Button) -> void:
	gpExpanded[gpCat] = not bool(gpExpanded.get(gpCat, false))
	var gpTotal: int = gpApplyPreview(gpGrid, gpCat, gpExpanded)
	gpBtn.text = gpButtonText(bool(gpExpanded[gpCat]), gpTotal)


# ---- gear checklist (moved verbatim from toolbar.gd; the dock is now a parameter) ----
# ---- 齿轮清单（自 toolbar.gd 原样迁入；停靠栏改为参数传入）----

# Open the per-category visibility checklist: one check item per symbol (localized name),
# plus "Show All". Toggling flips the hidden record and persists the choice in Settings;
# the preview is re-applied afterwards, so a symbol beyond the first-20 cap stays folded
# until the user expands the category.
# 打开类目的可见性复选清单：每个图元一个复选项（本地化名），外加「全部显示」。
# 切换即翻转隐藏记录并持久化到 Settings；随后**重应用预览** —— 超出前 20 上限的图元
# 在用户展开类目之前保持折叠。
static func gpShowVisibilityMenu(gpDock: Control, gpCat: String, gpDefsIn: Array,
		gpGrid: GPSymbolGrid, gpExpanded: Dictionary) -> void:
	var gpMenu: PopupMenu = PopupMenu.new()
	var gpIdx: int = 0
	for gpD in gpDefsIn:
		var gpDef: GPSymbolDef = gpD as GPSymbolDef
		if gpDef == null:
			continue
		gpMenu.add_check_item(I18n.gpTr(gpDef.gpDisplayName), gpIdx)
		gpMenu.set_item_checked(gpIdx, not bool(Settings.gpPaletteHidden.get(gpDef.gpId, false)))
		gpMenu.set_item_metadata(gpIdx, gpDef.gpId)
		gpIdx += 1
	if gpIdx > 0:
		gpMenu.add_separator()
	gpMenu.add_item(I18n.gpTr("symbol_lib.show_all"), gpIdx)
	gpMenu.set_item_metadata(gpIdx, "__show_all__")
	gpMenu.id_pressed.connect(GPPaletteCategory.gpOnVisibilityToggled.bind(
		gpMenu, gpGrid, gpCat, gpExpanded))
	gpDock.add_child(gpMenu)
	GPPopupHelper.gpPopupAtMouse(gpMenu, gpGrid)
	# Free the popup after it closes so this dock can be released later.
	# 弹层关闭后释放，使停靠栏此后仍可释放。
	gpMenu.popup_hide.connect(gpMenu.queue_free)


# One checklist row was toggled: flip that symbol's hidden record, persist, and
# re-apply the preview (the single visibility writer — see design note 1).
# 清单的一行被切换：翻转该图元的隐藏记录，持久化，并重应用预览
#（可见性唯一写入方 —— 见设计要点 1）。
static func gpOnVisibilityToggled(gpId: int, gpMenu: PopupMenu, gpGrid: GPSymbolGrid,
		gpCat: String, gpExpanded: Dictionary) -> void:
	var gpMeta: String = str(gpMenu.get_item_metadata(gpId))
	if gpMeta == "__show_all__":
		# Show All: clear every hidden entry of this category's symbols.
		# 全部显示：清空本类目各图元的隐藏记录。
		for gpI in range(gpMenu.item_count):
			var gpMid: String = str(gpMenu.get_item_metadata(gpI))
			if gpMid != "__show_all__" and gpMid != "":
				Settings.gpPaletteHidden.erase(gpMid)
		Settings.gpSave()
		gpApplyPreview(gpGrid, gpCat, gpExpanded)
		return
	var gpHide: bool = not bool(Settings.gpPaletteHidden.get(gpMeta, false))
	if gpHide:
		Settings.gpPaletteHidden[gpMeta] = true
	else:
		Settings.gpPaletteHidden.erase(gpMeta)
	Settings.gpSave()
	gpApplyPreview(gpGrid, gpCat, gpExpanded)
