class_name GPFileCoordinator
extends RefCounted
# Copyright © 2026 Jonson Wang Project file lifecycle: save / open / import / export / the unsaved-changes close guard. GPMainWindow had grown to 1,759 lines carrying eight unrelated responsibilities; the file lifecycle alone was ~360 of them. This coordinator owns that one use case end to end — the file dialog, the current-path bookkeeping, the dirty-flag settlement and the exit three-way — so the root keeps only assembly — the sibling relays live in the GPShellHost contract. - the root creates this coordinator and injects itself as gpHost (composition root); - the root forwards menu / toolbar actions here, never the other way round — this class does not reach back into menus or the ribbon; - UI refresh goes through gpHost.gpSetState() / the docks it owns. Coding rule: every variable declares its type explicitly.
# 工程文件生命周期：保存 / 打开 / 导入 / 导出 / 未保存关闭拦截。 WHY THIS EXISTS / 为何存在： GPMainWindow 一度膨胀到 1,759 行、承载八类互不相关的职责，其中文件生命周期独占约 360 行。 本协调者端到端接管这一用例 —— 文件对话框、当前路径记账、脏标记结算与退出三选一 —— 使根类只保留装配 —— 兄弟中继已在 GPShellHost 契约里。 Interaction / 交互方式： 根类创建本协调者并把自身注入为 gpHost（组合根装配）； 根类把菜单/工具栏动作转发到此处，绝不反向 —— 本类不回指菜单或 Ribbon； UI 刷新经由 gpHost.gpSetState() 及其持有的停靠栏完成。 编码规范：所有变量均显式声明类型。

# The SHELL CONTRACT, not the scene root: this type declares every member a coordinator may touch, so an undeclared reach is a parse error at gate 5 instead of a code review miss.
# **外壳契约**，而非场景根类：该类型声明了协调者可以触碰的每个成员，故未声明的伸手在门 5 就是解析错误，而不是评审疏忽。
var gpHost: GPShellHost = null

# Web file channel (picks staged into user://, then rerouted through gpOnFileSelected). / Web 文件通道（选择结果暂存进 user://，再经 gpOnFileSelected 重路由）。
var gpWeb: GPWebTransfer = null


func _init() -> void:
	gpWeb = GPWebTransfer.new()
	gpWeb.gpStaged.connect(gpOnFileSelected)
	gpWeb.gpPickFailed.connect(_gpOnWebPickFail)
	# FS Access handle writes report their own honest status lines. / FS Access 句柄写入各自如实上报状态行。
	gpWeb.gpFsWritten.connect(func() -> void:
		gpHost.gpSetState("status.web_saved_local", [gpHost.gpCurrentPath.get_file()]))
	gpWeb.gpFsSaveFailed.connect(_gpOnWebPickFail)

# Autosave POLICY + its timer. gpAutoSave holds the STATE (armed? which cadence); the Timer is the MECHANISM. Armed only after the first successful manual save (ADR-9).
# 自动保存**策略** + 计时器。gpAutoSave 持有**状态**（是否启用？用哪档节拍）；Timer 是**机制**。 仅在首次手动保存成功后启用（ADR-9）。
var gpAutoSave: GPAutoSaveService = GPAutoSaveService.new()
var gpAutoSaveTimer: Timer = null

# True while the exit three-way dialog is open. Autosave is paused then so it cannot overwrite the file behind a "Don't Save" choice — the guard must be able to honour a discard.
# 退出三选一打开期间为真。此时暂停自动保存，使其不会在用户选「不保存」时从背后改写文件 —— 护栏必须能兑现「丢弃」这一选择。
var _gpExitPromptOpen: bool = false
var _gpWebQuick: Timer = null # Web quick-save debounce (one-shot 2.5 s). / Web 快存防抖（单发 2.5 秒）。

# True while the list-export directory picker is open. A separate flag from gpPendingFileAction because the dir_selected signal has no action payload.
# 清单导出目录选择器打开期间为真。与 gpPendingFileAction 分开， 因为 dir_selected 信号不携带动作负载。
var _gpPickingListDir: bool = false


# ============================ autosave (ADR-9) ============================ Build the autosave Timer and start listening to dirty-flag flips. Called ONCE by the composition root. The timer stays idle until the first manual save arms it.
# ============================ 自动保存（ADR-9） ============================ 构建自动保存 Timer 并开始监听脏标记翻转。由组合根调用一次。计时器空闲，直至首次手动保存启用它。
func gpSetupAutoSave() -> void:
	gpAutoSaveTimer = Timer.new()
	gpAutoSaveTimer.one_shot = false
	gpAutoSaveTimer.wait_time = gpAutoSave.gpActiveInterval()
	gpAutoSaveTimer.autostart = false
	gpAutoSaveTimer.timeout.connect(gpOnAutoSaveTick)
	gpHost.add_child(gpAutoSaveTimer)
	# Re-time the moment the dirty flag flips, so a fresh edit drops the wait to the 1-minute cadence instead of sitting out the idle 5-minute one.
	# 脏标记翻转的瞬间即重新计时，使新改动把等待降到 1 分钟节拍，而不必熬满空闲的 5 分钟。
	gpHost.gpDocManager.gpBus.gpDirtyChanged.connect(gpOnDirtyChanged)
	# WEB QUICK-SAVE (2027-01-02 user loss report): desktop ADR-9 arms autosave only after
	# the first manual save, but a web user who never presses Ctrl+S loses EVERYTHING on
	# refresh. On web every edit debounce-writes the canonical copy (user:// + localStorage
	# mirror + live FS handle) a couple of seconds later — the "drawn = saved" mental model.
	# WEB 快速保存（2027-01-02 丢失报告）：桌面 ADR-9 在首次手动保存后才启用自动保存，而
	# 从不按 Ctrl+S 的 Web 用户刷新即全部丢失。Web 上每次编辑后防抖数秒写正本（user:// +
	# localStorage 镜像 + 存活 FS 句柄）—— 落实「画了＝存了」的心智模型。
	if GPWebTransfer.gpIsWeb():
		_gpWebQuick = Timer.new()
		_gpWebQuick.one_shot = true
		_gpWebQuick.wait_time = 2.5
		_gpWebQuick.timeout.connect(_gpOnWebQuickSave)
		gpHost.add_child(_gpWebQuick)


# Debounced web quick-save: restart the countdown on every dirty flip. / 防抖 Web 快存：每次脏翻转都重启倒计时。
func _gpOnWebQuickSave() -> void:
	if _gpExitPromptOpen or gpHost.gpCurrentPath == "":
		return
	print("[G-PID] web quick-save -> ", gpHost.gpCurrentPath)
	gpWriteProject(gpHost.gpCurrentPath, true)


# Arm autosave the first time a manual save succeeds, then start the countdown. / 首次手动保存成功时启用自动保存，然后开始计时。
func gpArmAutoSaveIfNeeded() -> void:
	if gpAutoSave.gpIsArmed():
		return
	gpAutoSave.gpArm()
	gpRescheduleAutoSave()


# (Re)start the timer on the cadence that matches the current dirty state. / 依据当前脏状态，用对应的节拍（重新）启动计时器。
func gpRescheduleAutoSave() -> void:
	if gpAutoSaveTimer == null:
		return
	gpAutoSaveTimer.stop()
	gpAutoSaveTimer.wait_time = gpAutoSave.gpIntervalFor(gpHost.gpDocManager.gpIsDirty())
	gpAutoSaveTimer.start()


# Pause autosave while the exit prompt is open (see _gpExitPromptOpen). / 退出提示打开期间暂停自动保存（见 _gpExitPromptOpen）。
func gpPauseAutoSaveForExitPrompt() -> void:
	_gpExitPromptOpen = true
	if gpAutoSaveTimer != null:
		gpAutoSaveTimer.stop()


# Resume the cadence after the user cancels the exit prompt. / 用户在退出提示选「取消」后恢复节拍。
func gpResumeAutoSaveAfterCancel() -> void:
	_gpExitPromptOpen = false
	if gpAutoSave.gpIsArmed():
		gpRescheduleAutoSave()


# Timer fired: persist the active document if autosave is armed and a path exists. / 计时器到点：若自动保存已启用且存在路径，落盘当前文档。
func gpOnAutoSaveTick() -> void:
	if _gpExitPromptOpen or not gpAutoSave.gpIsArmed():
		return
	if gpHost.gpCurrentPath == "":
		return
	gpWriteProject(gpHost.gpCurrentPath, true)


# Dirty flag flipped: re-time the countdown so the cadence tracks the document state. / 脏标记翻转：重新计时，使节拍跟随文档状态。
func gpOnDirtyChanged(_gpDirty: bool) -> void:
	# Web: the quick-save debounce runs regardless of the ADR-9 arm state. / Web：快存防抖不受 ADR-9 启用态约束。
	if GPWebTransfer.gpIsWeb() and gpHost.gpCurrentPath != "":
		if _gpWebQuick != null:
			_gpWebQuick.start()
		return
	if _gpExitPromptOpen or not gpAutoSave.gpIsArmed():
		return
	gpRescheduleAutoSave()


# ============================ close guard ============================ Intercept the window close so an unsaved drawing is never lost silently. which means a user who simply forgets to press it would lose everything with no warning. The guard is the safety net that makes an explicit-save model safe to adopt. root), NOT _notification(NOTIFICATION_WM_CLOSE_REQUEST). On a Control scene root the WM notification is not reliably delivered in Godot 4, so the dialog would silently fail to appear. The signal fires on the real Window and is the canonical interception point.
# ============================ 关闭拦截 ============================ 拦截窗口关闭，使未保存的图纸永不静默丢失。 WHY THIS IS NEEDED / 为何需要：saving is explicit (ADR-7: Ctrl+S is the only save path), 保存是显式的（ADR-7：Ctrl+S 是唯一保存路径），这意味着仅仅**忘记按**的用户会 毫无警告地丢失全部内容。这道护栏正是让「显式保存」模型可以被安全采用的安全网。 NOTE / 注：the close is intercepted through get_window.close_requested (wired by the 关闭经由 get_window.close_requested（由根类接线）拦截，而非 _notification(NOTIFICATION_WM_CLOSE_REQUEST)。在 Control 场景根上该 WM 通知在 Godot 4 中不可靠地送达，对话框会静默不出现。信号在真正的 Window 上触发，是权威拦截点。


# Close path: clean -> quit immediately; dirty -> ask, never decide for the user. / 关闭路径：干净 -> 立即退出；脏 -> 询问，绝不替用户决定。
func gpOnCloseRequested() -> void:
	if not gpHost.gpDocManager.gpIsDirty():
		gpHost.gpIdentity.gpReleaseOnExit(); gpHost.get_tree().quit() # W14 T5mini: release lock / 释放锁
		return
	gpAskUnsaved()


# Three-way confirmation: Save / Don't Save / Cancel. "Don't Save" is offered because a user may be closing precisely BECAUSE the edit was a mistake — forcing a save in that case would overwrite a good file with a bad one.
# 三选一确认：保存 / 不保存 / 取消。 提供「不保存」是因为用户关闭窗口**恰恰可能**因为这次编辑是个错误 —— 此时强制保存会用坏数据覆盖好文件。
func gpAskUnsaved() -> void:
	# Pause autosave while the prompt is open: the user is deciding whether the work is worth keeping, and a background save would silently overrule a "Don't Save" choice.
	# 提示期间暂停自动保存：用户正在决定这份工作是否值得保留， 后台保存会静默否决「不保存」的选择。
	gpPauseAutoSaveForExitPrompt()
	var gpDlg: ConfirmationDialog = ConfirmationDialog.new()
	gpDlg.title = I18n.gpTr("dialog.unsaved_title")
	gpDlg.dialog_text = I18n.gpTr("dialog.unsaved_text")
	gpDlg.get_ok_button().text = I18n.gpTr("dialog.unsaved_save")
	gpDlg.get_cancel_button().text = I18n.gpTr("dialog.cancel")
	gpDlg.add_button(I18n.gpTr("dialog.unsaved_discard"), true, "discard")
	gpDlg.confirmed.connect(gpOnUnsavedSave.bind(gpDlg))
	gpDlg.canceled.connect(gpOnUnsavedCancel.bind(gpDlg))
	gpDlg.custom_action.connect(gpOnUnsavedDiscard.bind(gpDlg))
	gpHost.add_child(gpDlg)
	gpDlg.popup_centered()


# "Cancel" chosen: keep the window open and resume the autosave cadence. / 选择了「取消」：保持窗口打开并恢复自动保存节拍。
func gpOnUnsavedCancel(gpDlg: ConfirmationDialog) -> void:
	gpDlg.queue_free()
	gpResumeAutoSaveAfterCancel()


# "Save" chosen: save (asking for a path first when there is none), then quit. / 选择了「保存」：先保存（无路径时先询问路径），再退出。
func gpOnUnsavedSave(gpDlg: ConfirmationDialog) -> void:
	gpDlg.queue_free()
	if gpHost.gpCurrentPath == "":
 # No path yet: the save-as dialog must run first, and the quit waits for it. / 尚无路径：必须先走另存为对话框，退出等它完成。
		gpHost.gpQuitAfterSave = true
		gpSaveProject(true)
		return
	gpSaveProject(false)
	# Only quit if the save actually cleared the dirty flag; a failed save must leave the window open, otherwise the guard would be the thing that loses the work.
	# 仅在保存确实清除了脏标记后才退出；保存失败必须让窗口保持打开， 否则这道护栏本身就变成了丢失工作的原因。
	if not gpHost.gpDocManager.gpIsDirty():
		gpHost.gpIdentity.gpReleaseOnExit(); gpHost.get_tree().quit() # W14 T5mini: release lock / 释放锁


# "Don't Save" chosen: discard and quit. / 选择了「不保存」：丢弃并退出。
func gpOnUnsavedDiscard(gpAction: StringName, gpDlg: ConfirmationDialog) -> void:
	if str(gpAction) != "discard":
		return
	gpDlg.queue_free()
	gpHost.gpIdentity.gpReleaseOnExit(); gpHost.get_tree().quit() # W14 T5mini: release lock / 释放锁


# ============================ project save / open ============================ Save the active project. Reuses the last path unless gpForcePick is true (Save As).
# ============================ 工程存盘 / 打开 ============================ 保存当前工程。除非 gpForcePick 为真（另存为），否则复用上次的路径。
func gpSaveProject(gpForcePick: bool) -> void:
	if gpForcePick or gpHost.gpCurrentPath == "":
		# Web: no host filesystem — open the picker inside the user:// (IndexedDB) virtual FS. ACCESS_RESOURCES cannot browse user:// (engine restriction); ACCESS_FILESYSTEM lands on the /home/web_user IDBFS mount. / Web：无宿主文件系统 —— 选择器开在 user://（IndexedDB）虚拟目录内。ACCESS_RESOURCES 摸不到 user://（引擎限制）；ACCESS_FILESYSTEM 落在 /home/web_user 的 IDBFS 挂载上。
		if GPWebTransfer.gpIsWeb():
			gpHost.gpFileDialog.current_dir = "user://"
		gpHost.gpPendingFileAction = "save"
		gpHost.gpFileDialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
		_gpApplyDialogFilters("")
		gpHost.gpFileDialog.popup_centered()
		return
	gpWriteProject(gpHost.gpCurrentPath)


# Open an existing project from disk. / 从磁盘打开已有工程。
func gpOpenProject() -> void:
	# Web: FileAccess cannot reach real disk — go through the browser file picker instead. / Web：FileAccess 摸不到真实磁盘 —— 改走浏览器文件选择器。
	if GPWebTransfer.gpIsWeb():
		gpWebPick([".pid.json"], "open")
		return
	gpHost.gpPendingFileAction = "open"
	gpHost.gpFileDialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_gpApplyDialogFilters("")
	gpHost.gpFileDialog.popup_centered()


# Merge an archive INTO the current drawing (non-destructive: nothing here is replaced). / 把档案**合并进**当前图纸（非破坏：此处不替换任何东西）。
func gpImportProject() -> void:
	# Web: the same browser picker covers merged import (.pid.json / .pid.xml). / Web：同一浏览器选择器同样覆盖合并导入（.pid.json / .pid.xml）。
	if GPWebTransfer.gpIsWeb():
		gpWebPick([".pid.json", ".pid.xml"], "import")
		return
	gpHost.gpPendingFileAction = "import"
	gpHost.gpFileDialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_gpApplyImportFilters()
	gpHost.gpFileDialog.popup_centered()


# The merged import dialog offers BOTH container formats: a *.pid.json merge archive and a DEXPI *.pid.xml. Offering only *.pid.json forced users through "All Files", and the file they picked then failed with a misleading "open failed" — the format was fine, the ROUTING was not (see gpOnFileSelected).
# 合并式导入对话框同时提供**两种**容器格式：*.pid.json 合并档案与 DEXPI *.pid.xml。 只给 *.pid.json 会逼用户走「All Files」，随后选中的文件还以误导性的「打开失败」告终 —— 格式本身没问题，错的是**分发**（见 gpOnFileSelected）。
func _gpApplyImportFilters() -> void:
	gpHost.gpFileDialog.clear_filters()
	gpHost.gpFileDialog.add_filter("*.pid.json", I18n.gpTr("doc.pid_filter"))
	gpHost.gpFileDialog.add_filter("*.pid.xml", I18n.gpTr("doc.dexpi_filter"))


# Web entry: open the browser picker; the staged user:// path comes back through gpStaged → gpOnFileSelected, so EVERY downstream routing (open / import / DEXPI) reuses the exact same branch as desktop — zero duplicate format handling.
# Web 入口：打开浏览器选择器；暂存出的 user:// 路径经 gpStaged → gpOnFileSelected 返回， 故**所有**下游分发（打开 / 导入 / DEXPI）与桌面复用完全相同分支 —— 零重复格式处理。
func gpWebPick(gpExts: PackedStringArray, gpAction: String) -> void:
	gpHost.gpPendingFileAction = gpAction
	gpWeb.gpPickAndStage(gpExts)


# Web pick failure / cancellation: one honest status line, the pending action stays set exactly like an abandoned desktop dialog does.
# Web 选择失败 / 取消：一条诚实状态行；待处理动作保持设置，与桌面放弃对话框的语义一致。
func _gpOnWebPickFail(gpReason: String) -> void:
	gpHost.gpSetState("status.web_pick_failed", [gpReason])


# Ask where to read a DEXPI XML file from. Reuses the shared dialog but with the DEXPI filter, so the user can actually SELECT a .pid.xml — the bare import dialog only offered *.pid.json, which is the SAME silent-feature class the export side had before the fix.
# 询问从哪个 DEXPI XML 文件读取。复用共享对话框但套用 DEXPI 过滤器， 使用户**能选**到 .pid.xml —— 裸导入对话框此前只会提供 *.pid.json， 与导出侧修复前「选不了 DEXPI」是同一类静默功能缺失。
func gpPickImportDexpiPath() -> void:
	# Web: browser picker, staged under its .pid.xml name (routing keys on the extension). / Web：浏览器选择器，按 .pid.xml 原名暂存（路由以扩展名为键）。
	if GPWebTransfer.gpIsWeb():
		gpWebPick([".pid.xml"], "import_dexpi")
		return
	gpHost.gpPendingFileAction = "import_dexpi"
	gpHost.gpFileDialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_gpApplyDialogFilters("dexpi")
	gpHost.gpFileDialog.popup_centered()


# Ask where to write an export container. Export is NOT save-as: the current path is untouched and the in-memory drawing is not modified.
# 询问导出容器写到哪里。导出不是另存为：当前路径不变，内存中的图纸也不被修改。
func gpPickExportPath(gpKind: String) -> void:
	# Web: exports must land somewhere writable — the user:// (IndexedDB) virtual FS, then a browser download fires in gpOnFileSelected (export_ branch). / Web：导出必须落在可写位置 —— user://（IndexedDB）虚拟目录，随后在 gpOnFileSelected（export_ 分支）触发浏览器下载。
	if GPWebTransfer.gpIsWeb():
		gpHost.gpFileDialog.current_dir = "user://"
	gpHost.gpPendingFileAction = "export_" + gpKind
	gpHost.gpFileDialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	_gpApplyDialogFilters(gpKind)
	# Prefill from the current project name so the default already carries the RIGHT extension — the save dialog never appends one on its own.
	# 以当前工程名预填，使默认名已带**正确**的扩展名 —— 保存对话框从不会自动补扩展名。
	gpHost.gpFileDialog.current_file = _gpSuggestedExportName(gpKind)
	gpHost.gpFileDialog.popup_centered()


# Pick the FOLDER that receives the equipment lists. GPListBasic writes ONE CSV PER CATEGORY into a directory — a deliverable shaped like "one file per discipline" — so the natural picker is a directory picker, not a save-file picker. A separate flag (not gpPendingFileAction) guards the dir_selected handler: that signal fires for any future directory-mode use of the shared dialog, and an unguarded handler would export lists on a stranger's directory pick.
# 选择接收设备清单的**目录**。GPListBasic 向一个目录写入「一类别一 CSV」—— 交付物天然是「一专业一文件」的形态，故用目录选择器而非保存文件选择器。 用独立标志（而非 gpPendingFileAction）守卫 dir_selected 处理器：共享对话框将来 还会有别的目录模式用法，不带守卫的处理器会在别人选目录时顺手导出清单。
func gpPickListExportDir() -> void:
	_gpPickingListDir = true
	gpHost.gpFileDialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	_gpApplyDialogFilters("")
	# Open in the project's own folder when there is one, so the default is already close to where the user keeps their deliverables.
	# 有当前工程时打开其所在目录，使默认位置已贴近用户存放交付物的地方。
	var gpDir: String = gpHost.gpCurrentPath.get_base_dir()
	if gpDir != "":
		gpHost.gpFileDialog.current_dir = gpDir
	gpHost.gpFileDialog.popup_centered()


# Handle the directory pick. Only meaningful while the list-export picker is open; any other use of directory mode arrives here too and must fall through silently.
# 处理目录选择。仅当清单导出选择器打开时有意义；目录模式的其它用法也会到达此处， 必须静默穿过。
func gpOnListDirSelected(gpDir: String) -> void:
	if not _gpPickingListDir:
		return
	_gpPickingListDir = false
	var gpOut: Dictionary = GPListBasic.gpExportLists(gpHost.gpActiveGraph(), gpDir,
		gpHost.gpDefs)
	# B08: the open-end sheet rides along with the category lists (ADR-34 D6). Written even when gpOut is empty, because a sheet with only open ends (no equipment) must still export them.
	# B08：开口端工作表随各类清单一起写出（ADR-34 D6）。即使 gpOut 为空也写 —— 一张只有开口端（没有设备）的图纸仍须把它们导出来。
	GPListBasic.gpExportOpenEnds(gpHost.gpActiveGraph(), gpDir)
	if gpOut.is_empty():
		# An empty graph yields no categories — say so instead of a success line with 0. / 空图产出不了类别 —— 明说，而非报一条带 0 的成功。
		gpHost.gpSetState("status.export_empty")
		return
	gpHost.gpSetState("status.list_exported", [gpOut.size(), gpDir])


# Point the shared dialog's filters at the right format before EVERY popup. Without this the dialog keeps whichever filters it had at startup — which is exactly how "Export DEXPI XML" ended up offering only *.pid.json: the menu entry existed, the registry knew the extension, but nothing told the dialog.
# 每次**弹窗前**把共享对话框的过滤器指到正确格式。否则对话框沿用启动时的过滤器 —— 「导出 DEXPI XML」只提供 *.pid.json 正是这么来的：菜单项存在、注册表知道扩展名， 却没有任何东西告诉对话框。
func _gpApplyDialogFilters(gpKind: String) -> void:
	gpHost.gpFileDialog.clear_filters()
	var gpPattern: String = GPExporterRegistry.gpFilterPatternOf(gpKind)
	var gpLabelKey: String = GPExporterRegistry.gpFilterKeyOf(gpKind)
	if gpPattern.is_empty() or gpLabelKey.is_empty():
		# Not an export (open / save-as / import): the project container is the only format. / 非导出（打开 / 另存为 / 导入）：工程容器是唯一格式。
		gpPattern = "*.pid.json"
		gpLabelKey = "doc.pid_filter"
	gpHost.gpFileDialog.add_filter(gpPattern, I18n.gpTr(gpLabelKey))


# "…/W6.pid.json" -> "W6.pid.xml"; no current project -> "" (the field stays blank). The basename of "W6.pid.json" is "W6.pid" — an INCOMPLETE container name, not a prefix to double. Strip the trailing ".pid" before attaching the registry extension, or the pre-filled default lands on disk as "W6.pid.pid.xml" (observed in the wild).
# 「…/W6.pid.json」->「W6.pid.xml」；无当前工程则返回空串（输入框保持空白）。 「W6.pid.json」的 basename 是「W6.pid」—— 那是个**没写完**的容器名，不是用来翻倍的前缀。 追加注册表扩展名前必须先剥掉结尾的「.pid」，否则预填的默认名会以 「W6.pid.pid.xml」的形态落到磁盘上（实际发生过）。
func _gpSuggestedExportName(gpKind: String) -> String:
	var gpExt: String = GPExporterRegistry.gpExtensionOf(gpKind)
	var gpBase: String = gpHost.gpCurrentPath.get_file().get_basename()
	if gpBase.is_empty() or gpExt.is_empty():
		return ""
	if gpBase.ends_with(".pid"):
		gpBase = gpBase.trim_suffix(".pid")
	return gpBase + "." + gpExt


# Forward the file-dialog result to the right handler. / 把文件对话框的结果转交给对应处理。
func gpOnFileSelected(gpPath: String) -> void:
	# Web: collapse the IDBFS mount spelling (/home/web_user/...) to user:// once at the funnel — every downstream writer keeps one spelling. / Web：在汇流点把 IDBFS 挂载拼写（/home/web_user/...）收敛为 user:// —— 所有下游写方只认一种拼写。
	gpPath = GPWebTransfer.gpToStagedPath(gpPath)
	if gpHost.gpPendingFileAction == "save":
		gpWriteProject(gpPath)
		# Web: deliver the written file — through the live FS-Access handle to the REAL local disk when one exists (from web create), else a browser download. "local" reports via gpFsWritten.
		# Web：交付写好的文件 —— 有存活的 FS Access 句柄（Web 创建时取得）则流式写**真实本地磁盘**， 否则浏览器下载。"local" 的结果经 gpFsWritten 上报。
		var gpWebSavePath: String = GPProjectIO.gpEnsurePidExt(gpPath)
		if GPWebTransfer.gpIsWeb():
			var gpMode: String = gpWeb.gpDeliverStaged(gpWebSavePath)
			if gpMode == "download":
				gpHost.gpSetState("status.web_downloaded", [gpWebSavePath.get_file()])
	elif gpHost.gpPendingFileAction == "open":
		gpReadProject(gpPath)
	elif gpHost.gpPendingFileAction == "import":
		# Route by FORMAT, not by menu item: a .xml picked through the merged import dialog is DEXPI, whatever entry opened the dialog. Routing it to the JSON reader produced the misleading "open failed" the user actually hit.
		# 按**格式**而非菜单项分发：合并导入对话框里选到的 .xml 就是 DEXPI， 与从哪个菜单项打开对话框无关。把它送进 JSON 读取器，就是用户实际撞上的 那个误导性「打开失败」。
		if gpPath.get_file().ends_with(".xml"):
			gpDoImportDexpi(gpPath)
		else:
			gpDoImport(gpPath)
	elif gpHost.gpPendingFileAction == "import_dexpi":
		gpDoImportDexpi(gpPath)
	elif gpHost.gpPendingFileAction.begins_with("export_"):
		gpDoExport(gpPath, gpHost.gpPendingFileAction.trim_prefix("export_"))
		# Web: deliver what the exporter wrote — handle when the extension matches, else download (no-op when the export failed). / Web：交付导出产物 —— 扩展名匹配则走句柄，否则下载（导出失败自动跳过）。
		if GPWebTransfer.gpIsWeb():
			var gpMode: String = gpWeb.gpDeliverStaged(gpPath)
			if gpMode == "download":
				gpHost.gpSetState("status.web_downloaded", [gpPath.get_file()])


# Serialize the active graph (with embedded user packs) and write it to disk. The actual file mechanics live in GPProjectIO (single source of truth for *.pid.json); this method only owns UI-side concerns (embedding packs, status, path bookkeeping).
# 把活动图（含内嵌用户图元包）序列化并写入磁盘。 真正的文件机制在 GPProjectIO（*.pid.json 的单一事实来源）；本方法仅负责 UI 关注点 （嵌入图元包、状态栏、路径记账）。
func gpWriteProject(gpPath: String, gpIsAuto: bool = false) -> void:
	# Embed custom user packs so the file is self-contained (data sovereignty). / 嵌入用户自定义图元包，使文件自包含（数据主权）。
	gpHost.gpActiveGraph().gpEmbedUserPacks(GPSymbolLibrary.gpUserPacks())
	# stamp the library's schema fingerprints into the file so a later open can detect that a field was added, renamed or deleted in the meantime.
	# 把库的 schema 指纹盖进文件，使日后打开能察觉期间字段被增 / 改名 / 删过。
	gpHost.gpActiveGraph().gpSchemaFingerprints = GPPropertyResolver.gpFingerprintsFor(gpHost.gpDefs)
	var gpFilePath: String = GPProjectIO.gpEnsurePidExt(gpPath)
	if not gpHost.gpRevisionGuard.gpGateSave(gpFilePath): return # W14 pre-save gate / 保存前闸
	# Prefer the GPIOResult API: it carries a machine-readable code plus an i18n reason key, so the shell can explain WHY a save failed instead of only knowing that it did. Multi-sheet projects are written as a v3 container; a single-sheet project keeps the v2 shape so archives written before this feature stay byte-stable.
	# 优先使用 GPIOResult API：它携带机器可读码与 i18n 原因键，使外壳能解释保存「为何」失败， 而不只是知道失败了。 多图纸工程写成 v3 容器；单图纸工程保持 v2 形态，使本功能之前写出的存档保持字节稳定。
	var gpSheets: Array = gpHost.gpCenter.gpToSheets()
	var gpWriteResult: GPIOResult
	if gpSheets.size() > 1:
		gpWriteResult = GPProjectIO.gpWriteSheetsResult(gpSheets, gpFilePath,
			gpHost.gpCenter.gpOffPageLinks, gpHost.gpCurrentUser, Time.get_datetime_string_from_system(),
			gpHost.gpLoadedRevisions, gpHost.gpLoadedMembers, GPReviewCoordinator.gpReviewForSave())
	else:
		# A single-sheet archive keeps the v2 shape, which has NO sheets[] section — so the tab title must be stamped into meta["title"], or the migration chain reconstructs the first sheet's name from an empty/default title and the user's tab rename is silently lost on reload (showed the default "Sheet 1" again).
		# 单图纸存档保持 v2 形态，其中**没有** sheets[] 段 —— 故必须把标签标题盖进 meta["title"]，否则迁移链会用空/默认标题重建首张图纸名，用户改过的标签名 在重载时被静默丢弃（重开后又显示默认的「Sheet 1」）。
		var gpFirst: GPSheet = gpSheets[0] as GPSheet
		if gpFirst != null and gpFirst.gpName != "":
			(gpFirst.gpGraph if gpFirst.gpGraph != null else gpHost.gpActiveGraph()).gpMeta["title"] = gpFirst.gpName
		# P0-5: a single-sheet v2 archive has no sheets[] section, so the per-sheet symbol_scale would be lost. Stamp it into meta (0.5 legacy / 1.0 new) so the compatibility decision survives a v2 round trip.
		# P0-5：单图纸 v2 存档没有 sheets[] 段，逐图纸 symbol_scale 会丢失。把它盖进 meta （旧档 0.5 / 新档 1.0），使兼容决定在 v2 往返后仍存活。
		if gpFirst != null:
			(gpFirst.gpGraph if gpFirst.gpGraph != null else gpHost.gpActiveGraph()).gpMeta["symbol_scale"] = gpFirst.gpSymbolScale
		gpWriteResult = GPProjectIO.gpWriteProjectResult(gpHost.gpActiveGraph(), gpFilePath,
			gpHost.gpCurrentUser, Time.get_datetime_string_from_system(), gpHost.gpLoadedRevisions)
	if not gpWriteResult.gpIsOk():
		# Console diagnostics (2027-01-02): write failures were toast-only, leaving remote
		# "cannot save" reports undiagnosable. / 控制台诊断（2027-01-02）：写入失败此前只有
		# toast，远端「无法保存」报告无从定位。
		print("[G-PID] save FAILED code=", gpWriteResult.gpCode, " path=", gpFilePath)
		gpHost.gpSetState("status.save_fail", [gpFilePath])
		return
	gpHost.gpCurrentPath = gpFilePath
	# Web: the refresh-resume key must follow the CANONICAL save spelling, or a refresh
	# reopens the creation-time stub while the drawing lives in the ensured-ext file
	# (2027-01-02 loss). / Web：刷新续开键必须跟随**规范**保存拼写，否则刷新会打开创建
	# 时刻的空壳，而图纸在补全扩展名的文件里（2027-01-02 丢失）。
	if GPWebTransfer.gpIsWeb():
		Settings.gpTouchLastArchive(gpFilePath)
	gpHost.gpRevisionGuard.gpRefreshAfterSave(gpFilePath) # W14: refresh session revision state / 刷新会话修订状态
	# Web: mirror the archive out or the save dies with the tab (IDBFS syncs only at quit).
	# Web：把存档镜像出去，否则保存随标签页消失（IDBFS 仅退出时同步）。
	var gpMirror: String = GPWebMirror.gpMirrorFile(gpFilePath)
	if GPWebTransfer.gpIsWeb():
		print("[G-PID] saved ", gpFilePath, " mirror=", gpMirror)
	# Web: stream the fresh bytes through the live FS Access handle too, or the REAL local
	# file stays at its creation-time empty snapshot forever (the user-reported defect).
	# Web：把新字节经存活的 FS Access 句柄同步流出，否则真实本地文件将永远停留在创建
	# 时刻的空快照（用户报告的缺陷）。
	if GPWebTransfer.gpDeliveryMode(gpFilePath) == "local":
		gpWeb.gpFsWriteStaged(gpFilePath)
	# A successful save clears the unsaved-dirty flag (title bar / project tree sync). 保存成功清除脏标记，使标题栏/工程树同步。
	gpHost.gpDocManager.gpClearDirty()
	# W20 stage 1: a successful save unlocks the "first save" milestone card (idempotent). W20 阶段 1：保存成功解锁「首存」成就卡（幂等）。
	GPKnowledgeMilestones.gpUnlock(GPKnowledgeMilestones.GP_M_SAVE, gpHost.gpDocManager.gpBus)
	# The FIRST successful save arms autosave: only now does a real path exist to protect (ADR-9); arming is idempotent.
	# **首次**成功保存启用自动保存：此时才存在值得保护的真实路径（ADR-9）；启用是幂等的。
	gpArmAutoSaveIfNeeded()
	# Honour a pending quit from the close guard (path-less save-as on exit). / 兑现关闭拦截留下的待退出（退出时无路径的另存为）。
	if gpHost.gpQuitAfterSave:
		gpHost.gpQuitAfterSave = false
		gpHost.gpIdentity.gpReleaseOnExit(); gpHost.get_tree().quit() # W14 T5mini: release lock / 释放锁
		return
	if gpIsAuto:
		# A quieter, distinct line so the user can tell a background checkpoint apart from their own explicit Ctrl+S. / 更安静且独立的一行，使后台复检与用户自己的 Ctrl+S 可区分。
		gpHost.gpSetState("status.autosaved", [gpFilePath])
		return
	var gpPackCount: int = gpHost.gpActiveGraph().gpUserSymbolPacks.size()
	gpHost.gpSetState("status.saved_with_packs", [gpFilePath, gpPackCount])


# Read a project from disk and swap it into the active canvas. File parsing/decoding is delegated to GPProjectIO; the graph-swap and UI refresh that follow stay here because they touch the canvas, dock and selection state.
# 从磁盘读入工程并替换为当前活动画布。 文件解析/解码交给 GPProjectIO；其后的图切换与 UI 刷新仍在此处，因为它们涉及画布、停靠栏与选择状态。
func gpReadProject(gpPath: String) -> void:
	# Read as SHEETS, not as one graph: a v3 file may carry several pages, and even a v1/v2 file comes back as a one-element list, so there is no special case. GPIOResult distinguishes a missing file from malformed JSON, and gpReadSheetsWithLinks() keeps that taxonomy (io.open_failed vs io.parse_failed). The payload carries BOTH the sheets and the container-level off-page links (ADR-43).
	# 以**图纸**为单位读取，而非读成一张图：v3 文件可能含多页， 即便 v1/v2 文件也返回单元素列表，故无特例分支。 GPIOResult 区分「文件缺失」与「JSON 损坏」，gpReadSheetsWithLinks() 保持该分类 （io.open_failed 与 io.parse_failed）。载荷同时携带图纸与容器级跨图纸连接（ADR-43）。
	var gpSheetsResult: GPIOResult = GPProjectIO.gpReadSheetsWithLinks(gpPath)
	if not gpSheetsResult.gpIsOk():
		gpHost.gpSetState("status.load_fail", [gpPath])
		return
	var gpPayload: Dictionary = gpSheetsResult.gpPayload as Dictionary
	var gpSheets: Array = gpPayload.get("sheets", []) as Array
	gpHost.gpRevisionGuard.gpCaptureOnLoad(gpPayload) # W14: baseline for the optimistic check / 乐观校验基线
	if gpSheets.is_empty():
		GPFreshOpen.gpOpen(gpHost, gpPath)
		return
	var gpNewGraph: GPPIDGraph = (gpSheets[0] as GPSheet).gpGraph
	# Rebuild EVERY tab, not just the active one: a multi-sheet file whose extra sheets were silently dropped would look fine until the engineer printed the missing page.
	# 重建**每个**标签页，而不只是活动页：一个多图纸文件若其余图纸被静默丢弃， 在工程师打印那张缺页之前看起来一切正常。
	gpHost.gpCenter.gpLoadSheets(gpSheets)
	# ADR-43: install the container-level links AFTER the tabs are rebuilt (S3/S4 commands and DRC read them through gpCenter). Defensive re-typing: the payload array is already typed, but a future payload change must not crash the shell here.
	# ADR-43：在标签页重建**之后**安装容器级连接（S3/S4 命令与 DRC 经 gpCenter 读取）。 防御性重铸类型：载荷数组本已带类型，但将来载荷变化不得让外壳在此崩溃。
	var gpLinksNew: Array[GPOffPageLink] = []
	var gpLinksRaw: Variant = gpPayload.get("links", null)
	if gpLinksRaw is Array:
		for gpL in gpLinksRaw as Array:
			var gpModel: GPOffPageLink = gpL as GPOffPageLink
			if gpModel != null:
				gpLinksNew.append(gpModel)
	gpHost.gpCenter.gpSetOffPageLinks(gpLinksNew)
	gpHost.gpActiveCanvas().gpGraph = gpNewGraph
	# swap the active document in the manager (resets dirty, announces the change on the bus). / 在管理器中切换当前文档（重置脏标记并总线通告变更）。
	gpHost.gpDocManager.gpSetGraph(gpNewGraph)
	# P0-5: the project's era drives the shared library's symbol scale. Do it BEFORE handing the defs to the palette / inspector / canvas, so nothing renders one frame at the wrong footprint.
	# P0-5：工程世代决定共享图元库的尺度。在把 defs 交给图元库 / 检查器 / 画布**之前** 设置，避免任何东西先按错误包络渲染一帧。
	GPSymbolLibrary.gpSetDocSizeScale((gpSheets[0] as GPSheet).gpSymbolScale)
	gpHost.gpDefs = GPSymbolLibrary.gpDefaultDefs()
	gpHost.gpSyncInspectorDefs()
	# the library may have moved on since this file was saved. Migrate renamed fields first (values follow the rename), then TELL the user — an unreported field change is how a drawing quietly stops matching the plant.
	# 自本文件存盘以来，库可能已经变了。先迁移改名字段（取值跟随改名）， 再**告知**用户 —— 不报告的字段变更正是图纸悄悄与现场脱节的原因。
	gpHost.gpReconcileLibraryDrift(gpNewGraph)
	gpHost.gpLeftDock.gpPopulate(gpHost.gpDefs)
	gpHost.gpActiveCanvas().gpDefs = gpHost.gpDefs
	gpHost.gpActiveCanvas().gpClearSelection()
	gpHost.gpActiveCanvas().gpConnectFrom = ""
	gpHost.gpActiveCanvas().gpShapeSel.clear()
	gpHost.gpActiveCanvas().queue_redraw()
	gpHost.gpCurrentPath = gpPath; gpHost.gpIdentity.gpOnProjectLoaded(gpPath) # W14: login prompt on multi-member projects / 多人工程提示登录
	gpHost.gpLoadedPath = gpPath # the save gate compares only the spelling it loaded / 保存闸只与实际载入的拼写比对
	Settings.gpTouchLastArchive(gpPath) # web refresh auto-resume key. / Web 刷新续开键。
	gpHost.gpSetState("status.loaded_with_packs", [gpPath, gpNewGraph.gpUserSymbolPacks.size()])


# Merge an archive into the active drawing. The archive may be v1/v2/v3: the migration chain runs inside gpReadArchive(), so an old file is upgraded rather than rejected.
# 把档案合并进活动图纸。 档案可以是 v1/v2/v3：迁移链在 gpReadArchive() 内部运行，故旧文件被升级而非拒绝。
func gpDoImport(gpPath: String) -> void:
	var gpRead: GPIOResult = GPProjectImport.gpReadArchive(gpPath)
	if not gpRead.gpIsOk():
		gpHost.gpSetState(gpRead.gpMessageKey, [gpPath])
		return
	var gpGraph: GPPIDGraph = gpHost.gpActiveGraph()
	var gpBefore: int = gpGraph.gpNodes.size()
	var gpMerge: GPIOResult = GPProjectImport.gpMergeInto(gpGraph,
		gpRead.gpPayload as Dictionary)
	if not gpMerge.gpIsOk():
		gpHost.gpSetState("status.import_fail", [gpPath])
		return
	var gpReport: GPImportReport = gpMerge.gpPayload as GPImportReport
	# Imported symbols may be new to the library, so both docks must be rebuilt. / 导入的图元对库可能是新的，故两个停靠栏都必须重建。
	gpHost.gpDefs = GPSymbolLibrary.gpDefaultDefs()
	gpHost.gpLeftDock.gpPopulate(gpHost.gpDefs)
	gpHost.gpActiveCanvas().gpDefs = gpHost.gpDefs
	gpHost.gpActiveCanvas().queue_redraw()
	# An import IS an edit: the drawing changed, so the dirty flag must follow. / 导入**就是**一次编辑：图纸变了，脏标记必须跟着走。
	gpHost.gpDocManager.gpMarkDirty()
	gpHost.gpSetState("status.imported", [gpPath, gpReport.gpCountOf(GPImportReport.GP_ERROR),
		gpReport.gpCountOf(GPImportReport.GP_WARNING)])
	# Warnings are not shown inline yet; the count in the status bar is the honest minimum (a silent "imported OK" would hide a renamed tag).
	# 警告尚未内联展示；状态栏里的计数是诚实的最低限度 （一句静默的「导入成功」会掩盖被改名的位号）。
	if gpReport.gpCountOf(GPImportReport.GP_ERROR) > 0:
		print("G-PID import report: ", gpReport.gpSummary())


# Import a DEXPI XML file: read -> validate -> convert -> merge into the active drawing. Same non-destructive merge contract as gpDoImport (GPProjectImport): an import never shrinks the drawing. The DEXPI container reuses gpMergeInto, so it inherits every guarantee (uid reassignment, tag de-dup, non-destructive merge) for free — there is no second, divergent import implementation.
# 导入 DEXPI XML 文件：读取 -> 校验 -> 转换 -> 合并进当前图纸。 与 gpDoImport 相同的非破坏合并契约（GPProjectImport）：导入永不缩减图纸。 DEXPI 容器复用 gpMergeInto，故免费获得全部保障（uid 重分配、位号去重、非破坏合并）， 不存在第二套分叉的导入实现。
func gpDoImportDexpi(gpPath: String) -> void:
	# One entry point for the whole DEXPI import chain: the reader, validator and converter are NOT called individually from the shell. This keeps the UI trivial and the contract in exactly one place (see GPDexpiImporter.gpReadFileToV3). The def lookup lets the importer REBIND each pipe end to the port nearest its stored endpoint — without it, port_id stays "" and the renderer degrades to "first nozzle port", drawing pipes on the wrong sides of the symbols.
	# DEXPI 导入整条链路只有一个入口：reader / validator / converter 不单独由外壳调用， 使界面保持简单、契约只落在一处（见 GPDexpiImporter.gpReadFileToV3）。 定义查找让导入器把每根管线端**重绑**到离其已存端点最近的端口 —— 不传则 port_id 保持空串，渲染器降级到「期望用途第一个端口」， 管线会被画到符号的错误侧面。 Bare method reference: parse-time checked, rename-safe. / 裸方法引用：解析期受检，重命名安全。
	var gpRes: GPIOResult = GPDexpiImporter.gpReadFileToV3(gpPath, gpHost.gpDefFor)
	if not gpRes.gpIsOk():
		gpHost.gpSetState(gpRes.gpMessageKey, [gpPath])
		return
	var gpPayload: Dictionary = gpRes.gpPayload as Dictionary
	var gpV3: Dictionary = gpPayload.get("v3", {}) as Dictionary
	var gpReport: GPImportReport = gpPayload.get("report", null) as GPImportReport
	var gpGraph: GPPIDGraph = gpHost.gpActiveGraph()
	var gpMerge: GPIOResult = GPProjectImport.gpMergeInto(gpGraph, gpV3,
		GPProjectImport.GP_MODE_MERGE)
	if not gpMerge.gpIsOk():
		gpHost.gpSetState("status.import_fail", [gpPath])
		return
	# Imported symbols may be new to the library, so both docks must be rebuilt (same as gpDoImport). / 导入的图元对库可能为新，故两个停靠栏都要重建（同 gpDoImport）。
	gpHost.gpDefs = GPSymbolLibrary.gpDefaultDefs()
	gpHost.gpLeftDock.gpPopulate(gpHost.gpDefs)
	gpHost.gpActiveCanvas().gpDefs = gpHost.gpDefs
	gpHost.gpActiveCanvas().queue_redraw()
	# An import IS an edit: the drawing changed, so the dirty flag must follow. / 导入**就是**一次编辑：图纸变了，脏标记必须跟着走。
	gpHost.gpDocManager.gpMarkDirty()
	var gpErr: int = 0
	var gpWarn: int = 0
	if gpReport != null:
		gpErr = gpReport.gpCountOf(GPImportReport.GP_ERROR)
		gpWarn = gpReport.gpCountOf(GPImportReport.GP_WARNING)
	gpHost.gpSetState("status.imported", [gpPath, gpErr, gpWarn])
	if gpErr > 0 and gpReport != null:
		print("G-PID DEXPI import report: ", gpReport.gpSummary())


# "Print" on a desktop = produce a print-ready PDF and hand it to the operating system, which owns the printer list, paper selection and driver quirks. Godot exposes no print API, so pretending to print in-engine would be the one thing worse than not printing at all. Two honest limitations, stated where the user can see them:   * the file lands in user://print/ and is opened with the default viewer, so the OS preview is     the print dialog's front door (that is how most viewers print);   * a failure to hand off still leaves a valid PDF on disk, and the status says where.
# 「打印」在桌面上的正确实现 = 生成可打印的 PDF 并交给操作系统 —— 打印机列表、纸张选择与驱动细节 都归它。Godot 没有打印 API，因此在引擎内假装打印，比不打印更糟。 两处诚实限制，写在用户看得到的地方：文件落在 user://print/ 并用默认查看器打开（系统预览正是 打印对话框的前门 —— 多数查看器就是这么打印的）；交接失败时磁盘上仍留有有效 PDF，状态栏会给出位置。
func gpPrintSheet() -> void:
	var gpSheet: GPSheet = _gpActiveSheet()
	if gpSheet == null:
		gpHost.gpSetState("status.export_empty")
		return
	var gpDir: String = "user://print"
	GPFileGateway.gpEnsureDir(gpDir)
	var gpStamp: String = Time.get_datetime_string_from_system().replace(":", "-")
	var gpName: String = gpHost.gpCurrentPath.get_file().get_basename()
	if gpName == "":
		gpName = "G-PID"
	var gpPath: String = "%s/%s-%s.pdf" % [gpDir, gpName, gpStamp]
	# 2026-11-26: the export-with-marks checkable decides whether red ink rides the PDF. / 2026-11-26：「导出含标注」勾选项决定红笔是否随 PDF 出纸。
	var gpOut: GPIOResult = GPExporterRegistry.gpExport("pdf", gpPath,
		gpHost.gpActiveGraph(), GPSymbolLibrary.gpUserPacks(), gpSheet,
		GPReviewCoordinator.gpExportMarks())
	if not gpOut.gpIsOk():
		gpHost.gpSetState(gpOut.gpMessageKey, [gpPath])
		return
	var gpAbs: String = ProjectSettings.globalize_path(gpPath)
	# Best-effort hand-off: a headless / locked-down environment has no viewer — the PDF exists and the status says where; that must not look like a failed export.
	# 尽力交接：无界面或被锁死的环境没有查看器 —— PDF 已存在、状态栏给出位置，不算失败。
	OS.shell_open(gpAbs)
	gpHost.gpSetState("status.print_handoff", [gpAbs])


# Write one export container, whichever the registry says gpKind maps to. The dispatch lives in the registry, so adding a format never touches this method again.
# 写出 gpKind 在注册表中对应的那一种导出容器。 分派逻辑在注册表中，故新增格式再也不会碰到本方法。
func gpDoExport(gpPath: String, gpKind: String) -> void:
	# The save dialog does not append extensions: completion lives in the registry (single source of truth) — it finishes a trailing ".pid" instead of doubling it.
	# 保存对话框不补扩展名：补全逻辑归注册表（单一事实来源）—— 补完结尾「.pid」而非翻倍。
	var gpExt: String = GPExporterRegistry.gpExtensionOf(gpKind)
	gpPath = GPExporterRegistry.gpFinishName(gpPath, gpExt)
	# ADR-39 / E05: PDF and DXF are delivery artefacts — the SAME DRC gate that guards XLSX guards them; a blocked export writes no file and says why.
	# ADR-39 / E05：PDF 与 DXF 是交付物 —— 守卫 XLSX 的**同一套** DRC 闸门也守卫它们； 被阻断的导出不写文件并说明原因。
	if gpKind == GPExporterRegistry.GP_PDF or gpKind == GPExporterRegistry.GP_DXF:
		var gpSheetGate: GPSheet = _gpActiveSheet()
		if gpSheetGate != null:
			var gpStd: GPProjectStandard = null
			if gpSheetGate.gpGraph != null:
				gpStd = gpSheetGate.gpGraph.gpStandard
			var gpGate: Dictionary = GPExportGate.gpCheck([gpSheetGate], gpHost.gpDefs, gpStd)
			if bool(gpGate.get("blocked", false)):
				gpHost.gpSetState("drc.export_blocked", [int(gpGate.get("errors", 0))])
				return
	var gpPacks: Array = GPSymbolLibrary.gpUserPacks()
	var gpMarkRide: Array = [] if gpKind != GPExporterRegistry.GP_PDF \
		else GPReviewCoordinator.gpExportMarks()
	var gpOut: GPIOResult = GPExporterRegistry.gpExport(gpKind, gpPath,
		gpHost.gpActiveGraph(), gpPacks, _gpActiveSheet(), gpMarkRide)
	if not gpOut.gpIsOk():
		gpHost.gpSetState(gpOut.gpMessageKey, [gpPath])
		return
	var gpStats: Dictionary = gpOut.gpPayload as Dictionary
	# A failed cast yields null — calling .get() on null would abort AFTER the file was
	# already written. 失败的转换产出 null —— 对 null 调 .get() 会在文件已写好**之后**中断。
	if gpStats == null:
		gpHost.gpSetState("status.exported", [gpPath, 0, 0])
		return
	gpHost.gpSetState("status.exported", [gpPath, int(gpStats.get("nodes", 0)),
		int(gpStats.get("edges", 0))])


# The sheet behind the active canvas. DEXPI needs it for the Diagram extent; other formats ignore it. / 活动画布背后的图纸。DEXPI 需要它来给出 Diagram 范围；其它格式忽略它。
func _gpActiveSheet() -> GPSheet:
	var gpCanvas: GPCanvas2D = gpHost.gpActiveCanvas()
	if gpCanvas == null:
		return null
	return gpCanvas.gpSheet
