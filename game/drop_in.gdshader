shader_type canvas_item;
render_mode unshaded;
uniform float progress;
uniform vec2 beacon;

void fragment() {
	vec2 p = (UV - beacon) * vec2(SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x, 1.);
	float r = length(p);
	float wave = progress * 1.7;
	float pulse = 0.5 + 0.5 * cos(progress * 30.);
	float pin = 1.0 - smoothstep(0.012, 0.014, r);
	float hoop = 1.0 - smoothstep(0.002, 0.005, abs(r - 0.034 - 0.009 * pulse));
	float scan = exp(-abs(r-wave)*45.) * 0.62;
	float halo = 0.32 * exp(-19.*r);
	vec2 grid = abs(fract(p * 17.0) - 0.5);
	float wire = smoothstep(0.474, 0.50, max(grid.x, grid.y)) * 0.13;
	float reveal = smoothstep(wave - 0.22, wave, r);
	float a = (pin + hoop + scan + halo + reveal*(0.16 + wire)) * (1.0-smoothstep(0.44, 0.65, progress));
	vec3 tint = mix(vec3(0.00,0.46,0.77), vec3(0.22,1.,0.89), clamp(hoop + halo + scan + wire, 0., 1.));
	COLOR = vec4(mix(tint,vec3(1.),pin), clamp(a,0.,1.));
}
