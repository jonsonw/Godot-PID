// =====================================================================
// G-PID Worker 脚本（静态资产 + R2 混合路由）
// 职责单一：/index.wasm 从 R2 流式转发（gzip 预压缩，带 Content-Encoding）；
// 其余请求默认先命中静态资产（不进本脚本），未命中才落到这里并 404。
// 说明：Workers 静态资产单文件上限 25 MiB（全计划硬限制），
//      Godot 引擎 wasm ~38 MB 无法直接入库，故走 R2。
// R2 对象：index.wasm.gz（由 tools/cf_build_web.sh 每次构建上传）
// =====================================================================
export default {
	async fetch(request, env) {
		const url = new URL(request.url);

		// --- 仅处理 wasm 路径；其余未命中路径一律 404 ---
		if (url.pathname !== "/index.wasm") {
			return new Response("Not Found", { status: 404 });
		}

		// --- 客户端必须接受 gzip（所有现代浏览器默认接受）---
		const acceptEnc = request.headers.get("Accept-Encoding") || "";
		if (!acceptEnc.includes("gzip")) {
			return new Response("gzip encoding required", { status: 406 });
		}

		// --- 从 R2 流式读取 gzip 预压缩的 wasm ---
		const obj = await env.WASM_BUCKET.get("index.wasm.gz");
		if (obj === null) {
			return new Response("wasm artifact not uploaded yet", { status: 503 });
		}

		const headers = new Headers();
		headers.set("Content-Type", "application/wasm");
		headers.set("Content-Encoding", "gzip");
		headers.set("Cache-Control", "public, max-age=86400");
		headers.set("ETag", obj.httpEtag);
		return new Response(obj.body, { headers });
	},
};
