shader_type spatial;
uniform sampler2D picture : source_color, filter_linear_mipmap, repeat_disable;
uniform bool has_picture = false;
uniform bool lit = false;
uniform vec2 panel;
varying vec2 face;

void vertex() {
	face = VERTEX.xy / panel;
}

void fragment() {
	vec2 p = face + 0.5;
	vec3 reflected = reflect(-VIEW, NORMAL);
	float u = p.x + p.y*0.32 + reflected.x * 0.16;
	float glint = smoothstep(0.55,0.58,u) * (1.0-smoothstep(0.8,0.85,u));
	float fade = clamp(1.0 - dot(face,face) * 1.86,0.0,1.0);
	vec3 dark = vec3(0.009,0.013,0.029);
	ALBEDO = dark + vec3(0.035,0.054,0.087) * (p.y + glint);
	EMISSION = lit ? vec3(0.012,0.050,0.28) * (0.1 + fade + 0.28 * glint) : vec3(0.0);
	if (has_picture) {
		EMISSION = texture(picture, vec2(p.x, 1.0 - p.y)).rgb * 1.5;
		ALBEDO *= 0.27;
	}
	ROUGHNESS = 0.31;
	SPECULAR = 0.28;
}
