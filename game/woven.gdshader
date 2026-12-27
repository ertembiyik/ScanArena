shader_type spatial;
varying vec2 uv_floor;
uniform sampler2D yarn : source_color,filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D fiber : filter_linear_mipmap_anisotropic,repeat_enable;

void vertex() {
	uv_floor = VERTEX.xz;
}

void fragment() {
	float r = length(uv_floor);
	float theta = atan(uv_floor.y,uv_floor.x);
	float strand = r * 36.0;
	float twist = theta * floor(r * 27.0) + 0.7 * sin(strand);
	float detail = 1.0 - smoothstep(0.8, 3.1, fwidth(strand));
	float weave = (cos(strand) * 0.12 + sin(twist) * 0.09) * detail;
	float rim = smoothstep(7.32, 7.42, r);
	vec2 uv = uv_floor * 1.5;
	float fuzz = texture(yarn,uv).g-0.4;
	weave += fuzz*1.25;
	NORMAL_MAP = vec3(texture(fiber,uv).rg,1.);
	NORMAL_MAP_DEPTH = 0.95;
	ALBEDO = mix(vec3(0.47,0.26,0.125),vec3(0.30,0.13,0.05),rim) * (0.86 + weave + 0.05*cos(r*8.0));
	ROUGHNESS = 0.91;
}
