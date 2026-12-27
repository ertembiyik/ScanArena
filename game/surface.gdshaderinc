uniform sampler2D scan_color : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 footprint = vec4(0.0);
uniform vec4 average : source_color;
varying vec2 surface_uv;

vec3 painted(vec3 base, float top) {
	if (footprint.z <= 0.0) {
		return base;
	}
	vec4 patch = texture(scan_color, surface_uv, 0.7);
	vec3 delta = (patch.rgb - average.rgb) / (average.rgb + 0.06);
	vec3 pigment = mix(base, average.rgb, 0.32);
	vec3 variation = 0.23 * clamp(delta, vec3(-0.5), vec3(0.5));
	return mix(base, pigment * (1.0 + variation * patch.a), smoothstep(0.2, 0.92, top));
}
