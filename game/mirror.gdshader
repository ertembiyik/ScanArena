shader_type spatial;
render_mode unshaded;
uniform sampler2D scene : filter_linear, repeat_disable;

void fragment() {
	vec3 room = texture(scene, vec2(1.0 - SCREEN_UV.x, SCREEN_UV.y)).rgb;
	ALBEDO = room * vec3(0.81, 0.87, 0.92) + vec3(0.038, 0.046, 0.055);
}
