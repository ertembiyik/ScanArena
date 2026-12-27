shader_type spatial;
#include "res://indirect.gdshaderinc"
uniform bool use_map = false;
uniform sampler2D measured : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D cover : hint_default_black, filter_linear_mipmap, repeat_disable;
uniform vec2 room_size;
uniform sampler2D lime : source_color,filter_linear_mipmap,repeat_enable;
uniform sampler2D relief : filter_linear_mipmap,repeat_enable;

void vertex() {
	surface_world = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
	surface_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec2 at = (surface_world.xz + surface_normal.xz * 1.7) / room_size;
	float corner = textureLod(cover, at, 3.2).r;
	float skirt = smoothstep(0.0, 6.0, surface_world.y);
	float ceiling = smoothstep(23.0,28.0,surface_world.y);
	vec3 tint = vec3(0.75,0.70,0.62);
	if (use_map) {
		vec4 paint = textureLod(measured, surface_world.xz / room_size, 0.6);
		tint = mix(tint,paint.rgb,paint.a * 0.7);
	}
	vec2 uv = plane_uv(surface_world,surface_normal)/18.;
	vec3 bump = texture(relief,uv).rgb;
	float dust = texture(lime,uv).g*0.79 + texture(lime,uv.yx*0.36).r*0.21;
	float occlusion = (0.73+skirt*0.27)*(1.0-0.18*ceiling)*(1.0-corner*0.36);
	ALBEDO = tint*(0.81+0.75*dust)*occlusion;
	EMISSION = indirect(ALBEDO);
	NORMAL_MAP = vec3(bump.rg,1.);
	NORMAL_MAP_DEPTH = 0.32;
	ROUGHNESS = 0.68+0.25*bump.b;
	SPECULAR = 0.21;
}
