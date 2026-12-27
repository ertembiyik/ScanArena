shader_type spatial;
#include "res://indirect.gdshaderinc"
#include "res://reflection.gdshaderinc"
uniform bool use_map = false;
uniform bool use_grain = false;
uniform sampler2D measured : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D grain : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 floor_tint : source_color = vec4(0.86,0.84,0.78,1.0);
uniform sampler2D cover : hint_default_black, filter_linear_mipmap, repeat_disable;
uniform sampler2D contact : hint_default_white, filter_linear_mipmap, repeat_disable;
uniform vec2 room_size = vec2(1.0);
uniform sampler2D rock : source_color,filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D relief : filter_linear_mipmap_anisotropic,repeat_enable;

void vertex() {
	surface_world = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
	reflected_position = project_floor(surface_world.xz);
	surface_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec2 p = surface_world.xz;
	vec2 uv = p / 6.;
	vec2 d = abs(fract(uv + 0.5) - 0.5);
	vec2 aa = max(fwidth(uv),vec2(0.0001));
	vec2 line = (1.0 - smoothstep(vec2(0.0),aa + 0.003,d)) * min(vec2(1.0),0.006/aa);
	float joint = max(line.x,line.y);
	vec2 at = p / room_size;
	float occ = textureLod(cover,at,2.0).r * 0.50 + textureLod(cover,at,3.9).r * 0.50;
	vec3 stone = floor_tint.rgb;
	if (use_map) {
		vec4 pigment = textureLod(measured,at,1.0);
		stone = mix(stone, pigment.rgb, pigment.a * 0.68);
	}
	if (use_grain) {
		vec2 patch_uv = abs(fract(p / 13.0) * 2.0 - 1.0);
		vec3 patch = texture(grain, patch_uv).rgb;
		vec3 mean = textureLod(grain,vec2(0.5),6.0).rgb;
		stone *= clamp((patch+0.04)/(mean+0.04),vec3(0.74),vec3(1.28));
	}
	vec2 st = p / 14.0;
	vec3 bump = texture(relief,st).rgb;
	vec3 fine = texture(rock, st).rgb;
	float mottle = texture(rock,p.yx/31.7).g;
	stone *= 0.50+fine.g*1.56+mottle*0.7;
	stone *= (1.0-0.50*joint)*(1.0-0.71*occ);
	stone *= texture(contact, at).r;
	float rough = clamp(0.19+0.39*(bump.b-0.5)+joint*0.53+0.13*occ,0.13,0.85);
	vec2 slope = (bump.rg-0.5)*0.45 + 0.10*joint*sign(fract(uv)-0.5)*line;
	NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX)*vec3(slope.x,0.,slope.y));
	float grazing = pow(1.0-clamp(dot(NORMAL,VIEW),0.0,1.0),5.);
	float glaze = (0.065+0.91*grazing)*(1.0-rough)*(1.0-joint);
	ALBEDO = stone*(1.0-glaze);
	EMISSION = indirect(ALBEDO) + mirrored(slope*0.032,rough*6.0)*glaze;
	ROUGHNESS = rough;
	SPECULAR = 0.14;
}
