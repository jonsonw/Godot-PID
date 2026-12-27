shader_type canvas_item;
render_mode blend_mix;

// G-PID card REVEAL shader (ADR-55 batch 3B, spec §6A.2-③): noise-threshold DISSOLVE —
// gp_progress 0→1 erodes the card's alpha with a hot edge at the frontier (silhouette
// tears away, the full-color face below shows through). Active ONLY inside the 0.5 s
// reveal window; the motion authority removes the material when the tween ends, so no
// idle cost. TERMINOLOGY RED LINE: this is the UNLOCK-CONFIRM effect (翻转), never a
// pack-opening animation (开包) — one shot per unlock crossing, ADR-54 §6.4.
// 卡牌**揭示**着色器（ADR-55 批次 3B，规格 §6A.2-③）：噪声阈值 **dissolve** ——
// gp_progress 0→1 以热度前沿侵蚀卡面 alpha（剪影撕裂，下方全彩卡面透出）。**仅**
// 0.5s 揭示窗口内激活；动效权威在 tween 结束即移除材质，零空闲成本。**术语红线**：
// 这是解锁确认效果（翻转），**绝不是**开包动画（开包）—— 每次解锁跨变仅一次，
// ADR-54 §6.4。

// Dissolve progress: 0 = intact, 1 = fully torn away.
// 溶解进度：0 = 完整，1 = 完全撕离。
uniform float gp_progress = 0.0;
// Hot-edge color + width. / 前沿热度颜色与宽度。
uniform vec4 gp_edge_color : source_color = vec4(1.0, 0.80, 0.35, 1.0);
uniform float gp_edge_width = 0.10;
// Two noise scales mixed = chunky bite + fine bite. / 双噪声尺度混合 = 大块咬合 + 细碎咬合。
uniform float gp_noise_scale = 24.0;

float gp_hash(vec2 gp_p) {
	return fract(sin(dot(gp_p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec4 gp_base = COLOR;
	float gp_mask = mix(gp_hash(floor(UV * gp_noise_scale)),
			gp_hash(floor(UV * gp_noise_scale * 2.7)), 0.5);
	// Threshold walks -w .. 1+w so progress 0 keeps everything and 1 clears everything.
	// 阈值从 -w 走到 1+w：进度 0 全保留，进度 1 全清空。
	float gp_th = mix(-gp_edge_width, 1.0 + gp_edge_width, clamp(gp_progress, 0.0, 1.0));
	float gp_keep = step(gp_th, gp_mask);
	// Hot edge: pixels just above the threshold glow. / 热前沿：阈值上方的像素发光。
	float gp_hot = gp_keep * (1.0 - smoothstep(0.0, gp_edge_width, gp_mask - gp_th));
	vec3 gp_rgb = mix(gp_base.rgb, gp_edge_color.rgb, gp_hot * 0.85);
	COLOR = vec4(gp_rgb, gp_base.a * gp_keep);
}
