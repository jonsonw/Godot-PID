class_name GPReviewListeners
extends RefCounted
# Copyright © 2026 Jonson Wang
#
# The review-state CHANGE-LISTENER registry (W16i: extracted verbatim from
# GPReviewCoordinator — the file budget cap forced the module out; the semantics are
# unchanged). Anyone who mutates review state the UI renders (wholesale comment replace,
# chain set) fires gpEmitAll; panels subscribe via gpListen / gpUnlisten. A Callable on a
# freed node reports invalid and is pruned at emit time. NOT cleared by gpReset (UI
# hooks, not session state).
# 校审状态**变更监听**注册表（W16i：从 GPReviewCoordinator 原样提取 —— 文件预算上限逼出
# 的模块，语义不变）。凡改写 UI 渲染的校审状态（意见整体替换、链设置）即发射 gpEmitAll；
# 面板经 gpListen / gpUnlisten 订阅。已释放节点的 Callable 发射时失效即剔除。gpReset
# **不**清空（UI 钩子，非会话状态）。
#
# Coding rule: every variable declares its type explicitly; every function is static.
# 编码规范：所有变量显式声明类型；函数全部静态。

static var _gpListeners: Array[Callable] = []


# Subscribe to review-state changes (panel refresh). / 订阅校审状态变更（面板刷新）。
static func gpListen(gpCb: Callable) -> void:
	if not _gpListeners.has(gpCb):
		_gpListeners.append(gpCb)


# Unsubscribe. / 退订。
static func gpUnlisten(gpCb: Callable) -> void:
	_gpListeners.erase(gpCb)


# Fire every live listener (pruning freed-node Callables on the way).
# 发射全部存活监听者（顺带剔除已释放节点的 Callable）。
static func gpEmitAll() -> void:
	for gpI in range(_gpListeners.size() - 1, -1, -1):
		var gpCb: Callable = _gpListeners[gpI]
		if not gpCb.is_valid():
			_gpListeners.remove_at(gpI)
			continue
		gpCb.call()
