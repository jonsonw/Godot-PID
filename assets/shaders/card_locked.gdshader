shader_type canvas_item;
render_mode blend_mix;

// G-PID card LOCKED shader (ADR-55 batch 3B, spec §6A.2-②): the uncollected face reads as
// grayscale + a slow grain flicker. LOW-FREQUENCY and CONSTANT by design (attached for the
// whole locked lifetime); unlocking swaps it for card_reveal (§6A.2-③). ADR-54 red lines
// hold: this is a collection state, NOT a rarity visual — no glow, no premium shimmer.
// 卡牌**灰噪**着色器（ADR-55 批次 3B，规格 §6A.2-②）：未收集面呈灰度 + 低频噪点颗粒。
// **低频常驻**（锁态全程挂着）；解锁即换 card_reveal（§6A.2-③）。ADR-54 红线照旧：
// 这是收集状态，**不是**稀有度视觉 —— 无辉光、无高级微光。

// Grayscale mix (1 = fully gray) and the cold tint multiplied on top.
// 灰度混合（1 = 全灰）与叠加的冷色调。
uniform float gp_gray = 0.85;
uniform vec4 gp_tint : source_color = vec4(0.78, 0.80, 0.84, 1.0);
// Grain amount + cell count + tick frequency (Hz) — the flicker is INTENTIONALLY slow.
// 噪点强度 + 单元数 + 跳动频率（Hz）—— 颗粒**有意**放慢。
uniform float gp_grain = 0.06;
uniform float gp_grain_scale = 90.0;
uniform float gp_grain_hz = 2.0;

// One octave of value noise. / 一层价值噪声。
float gp_hash(vec2 gp_p) {
	return fract(sin(dot(gp_p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec4 gp_base = COLOR;
	float gp_lum = dot(gp_base.rgb, vec3(0.299, 0.587, 0.114));
	vec3 gp_out = mix(gp_base.rgb, vec3(gp_lum), gp_gray) * gp_tint.rgb;
	// Blocky grain re-seeded on a slow tick (low frequency = cheap AND calm).
	// 块状噪点按慢节拍换种（低频 = 便宜且安稳）。
	float gp_noise = gp_hash(floor(UV * gp_grain_scale) + floor(TIME * gp_grain_hz) * 0.13);
	gp_out += (gp_noise - 0.5) * gp_grain;
	COLOR = vec4(clamp(gp_out, vec3(0.0), vec3(1.0)), gp_base.a);
}
