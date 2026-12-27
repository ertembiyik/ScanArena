shader_type spatial;
#include "res://surface.gdshaderinc"
#include "res://indirect.gdshaderinc"
uniform vec4 dye : source_color;
uniform sampler2D stone : source_color,filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D relief : filter_linear_mipmap_anisotropic,repeat_enable;
varying float top;

void vertex() {
	surface_uv = ((MODEL_MATRIX * vec4(VERTEX, 1.0)).xz - footprint.xy) * footprint.zw;
	surface_world = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
	surface_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	top = NORMAL.y;
}

void fragment() {
	vec2 at = plane_uv(surface_world,surface_normal) / 23.;
	vec3 bump = texture(relief,at).rgb;
	ALBEDO = painted(dye.rgb, top) * (0.67+0.88*texture(stone,at).g);
	NORMAL_MAP = vec3(bump.rg,1.);
	NORMAL_MAP_DEPTH = 0.33;
	EMISSION = indirect(ALBEDO);
	ROUGHNESS = 0.19 + 0.22*bump.b;
	SPECULAR = 0.23;
}
