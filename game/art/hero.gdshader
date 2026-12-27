shader_type spatial;

uniform sampler2D weave : filter_linear_mipmap, repeat_enable;
varying vec3 local;

void vertex() {
	local = VERTEX;
}

void fragment() {
	vec3 paint = mix(pow((COLOR.rgb + 0.055) / 1.055, vec3(2.4)), COLOR.rgb / 12.92, lessThan(COLOR.rgb, vec3(0.04045)));
	float gloss = COLOR.a;
	float skin = smoothstep(0.12,0.36,COLOR.r-COLOR.b) * (1.0-smoothstep(0.34,0.53,gloss));
	float cloth = (1.0 - skin * smoothstep(0.21,0.3,gloss)) * (1.0 - smoothstep(0.29,0.49,gloss));
	vec2 grain = local.xy + local.z * vec2(0.54, -0.65);
	vec3 thread = texture(weave, grain * 1.65).rgb;
	ALBEDO = paint * (1.0 + (thread.r - 0.5) * cloth * 1.1);
	ROUGHNESS = clamp(0.86 - gloss*0.73 + cloth*(thread.b-0.64)*0.5 - skin*0.09,0.18,0.94);
	METALLIC = smoothstep(0.72,0.94,gloss) * 0.61;
	SPECULAR = mix(0.13,0.48,gloss) - skin*0.075;
	EMISSION = paint * (0.075 + skin*0.11);
	RIM = 0.075 + cloth * 0.16;
	RIM_TINT = 0.7;
}
