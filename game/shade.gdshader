shader_type spatial;
render_mode unshaded, depth_draw_never;

void fragment() {
	ALBEDO = vec3(0.045, 0.019, 0.008);
	ALPHA = 0.56 * (1.0 - smoothstep(0.15, 0.5, length(UV - vec2(0.5))));
}
