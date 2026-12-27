shader_type spatial;
#include "res://indirect.gdshaderinc"
uniform sampler2D wood : source_color,filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D relief : filter_linear_mipmap_anisotropic,repeat_enable;
uniform vec4 stain : source_color = vec4(0.84,0.68,0.50,1.0);
varying vec2 grain;

void vertex() {
	surface_world = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
	surface_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	grain = plane_uv(VERTEX,NORMAL);
	if (abs(NORMAL.y)<0.5) grain=grain.yx;
	grain = grain / vec2(20.,8.) + MODEL_MATRIX[3].xz * 0.13;
}

void fragment() {
	vec3 tint=texture(wood,grain).rgb;
	vec3 bump=texture(relief,grain).rgb;
	ALBEDO = stain.rgb * pow(tint/vec3(0.76,0.60,0.46),vec3(2.4)) * 0.76;
	EMISSION = indirect(ALBEDO);
	ROUGHNESS = clamp(0.17+0.52*bump.b,0.22,0.75);
	SPECULAR = 0.38;
	NORMAL_MAP=vec3(bump.rg,1.);
	NORMAL_MAP_DEPTH=0.58;
}
