shader_type spatial;
render_mode cull_disabled;

uniform vec3 coat : source_color;
varying vec3 local;

void vertex() {
	local = VERTEX;
}

void fragment() {
	vec3 n = FRONT_FACING ? NORMAL : -NORMAL;
	float f = 1.0 - max(dot(n, VIEW), 0.);
	float brow = smoothstep(-0.02, 0.06, local.y);
	vec3 ray = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, n), 0.)).xyz;
	float strip = smoothstep(0.24, 0.29, ray.y) * (1.0 - smoothstep(0.33, 0.57, ray.y));
	float sheen = strip * (0.3 + 0.7 * smoothstep(-0.2, 0.8, abs(ray.x)));
	ALBEDO = mix(coat, vec3(0.005, 0.012, 0.018), 0.7 + 0.28 * brow);
	EMISSION = mix(coat, vec3(0.9,0.97,1.), 0.44) * (0.035 + 0.29 * sheen * smoothstep(0.005,0.04,local.y) + f * 0.32);
	ALPHA = min(0.94, 0.16 + 0.26*brow + 0.54*f + sheen*0.08);
	ROUGHNESS = 0.15;
	METALLIC = 0.34;
	SPECULAR = 0.42;
}
