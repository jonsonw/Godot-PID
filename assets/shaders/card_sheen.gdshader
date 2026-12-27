shader_type canvas_item;
render_mode blend_mix;

// G-PID card SHEEN shader (ADR-55 batch 3B, spec §6A.2-①): an amber light band sweeps
// diagonally across the card face while gp_active is on (hover/selected only — a resting
// card carries NO material at all, so idle cost is literally zero, discipline ②).
// Theme uniforms (dark/light palettes) live in GPCodexCardMaterials — this file only draws.
// 卡牌**流光**着色器（ADR-55 批次 3B，规格 §6A.2-①）：gp_active 开启时（仅悬停/选中）
// 一条琥珀色光带斜向扫过卡面 —— 静止卡**完全不挂材质**，空闲成本严格为零（纪律②）。
// 双主题 uniform（深/浅两套参数）由 GPCodexCardMaterials 提供 —— 本文件只管画。

// Activation switch: 0 = pass-through (invisible), 1 = sweep runs.
// 激活开关：0 = 直通（不可见），1 = 光带运行。
uniform float gp_active = 0.0;
// Band color + strength. / 光带颜色与强度。
uniform vec4 gp_sheen_color : source_color = vec4(1.0, 0.82, 0.38, 1.0);
uniform float gp_intensity = 0.35;
// Band half-width (0..1 of the diagonal coordinate) and sweep speed.
// 光带半宽（对角坐标 0..1）与扫过速度。
uniform float gp_width = 0.16;
uniform float gp_speed = 0.55;

void fragment() {
	vec4 gp_base = COLOR;
	if (gp_active > 0.5) {
		// Diagonal coordinate (0..1) minus the moving band center, wrapped so the band
		// re-enters smoothly after leaving the far corner.
		// 对角坐标（0..1）减去移动的带心；取包裹距离使光带离开远角后平滑再入。
		float gp_diag = (UV.x + UV.y) * 0.5;
		float gp_center = fract(TIME * gp_speed);
		float gp_dist = abs(fract(gp_diag - gp_center + 0.5) - 0.5);
		float gp_glow = exp(-(gp_dist * gp_dist) / max(gp_width * gp_width, 1e-4));
		COLOR = vec4(mix(gp_base.rgb, gp_sheen_color.rgb, gp_glow * gp_intensity), gp_base.a);
	} else {
		COLOR = gp_base;
	}
}
