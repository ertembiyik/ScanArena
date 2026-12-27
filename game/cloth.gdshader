shader_type spatial;
#include "res://surface.gdshaderinc"
#include "res://indirect.gdshaderinc"
uniform sampler2D weft : source_color, filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D relief : filter_linear_mipmap_anisotropic,repeat_enable;
uniform bool pillow = false;
uniform bool quilt = false;
uniform bool seat = false;
uniform bool loaded_seat = false;
uniform vec3 drape;
uniform vec4 dye : source_color;
uniform vec3 half_size;
uniform vec3 curve;
varying vec3 local;
varying vec3 face;

void vertex() {
	surface_uv = ((MODEL_MATRIX * vec4(VERTEX, 1.0)).xz - footprint.xy) * footprint.zw;
	surface_world = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
	surface_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	local = VERTEX;
	face = NORMAL;
	vec3 unit = VERTEX / half_size;
	if (pillow) {
		vec2 edge = unit.xz * unit.xz;
		float puff = (1.0-edge.x) * (1.0-edge.y);
		VERTEX.y *= 0.36 + 0.89 * puff;
		VERTEX.xz *= 1.0 - 0.06 * edge.yx;
		NORMAL = normalize(NORMAL + vec3(unit.x * 0.32, 0., unit.z * 0.32) * abs(unit.y));
	}
	if (dot(drape, drape) > 0.0) {
		float fold = dot(VERTEX.xz, drape.zx) * 2.3 + unit.y * 0.6;
		float hang = 0.5 - unit.y * 0.5;
		VERTEX += drape * hang * 0.12 * sin(fold);
		VERTEX.y += hang * 0.15 * cos(fold);
		NORMAL = normalize(NORMAL - drape.zyx * hang * 0.39 * cos(fold) * dot(drape,NORMAL));
	}
	if (quilt) {
		float t = VERTEX.x * 1.12 + 0.48 * sin(VERTEX.z * 1.7);
		float s = VERTEX.z * 1.45 + 0.72 * sin(0.8 * VERTEX.x);
		VERTEX.y += 0.042 * sin(t) + 0.05 * sin(s);
		NORMAL = normalize(NORMAL - vec3(0.082 * cos(t),0.,0.115 * cos(s)) * abs(NORMAL.y));
	}
	// Curve the chair around its sitter, keeping the feet and seat joint fixed.
	float side = dot(unit, vec3(curve.z,0.0,curve.x));
	float height = unit.y * 0.5 + 0.5;
	VERTEX -= curve * (0.34 * side * side + 0.28 * (1.0-height));
	VERTEX.xz *= 1.0 - 0.085 * dot(curve,curve) * height * height;
	vec3 arc = 1.0 - unit * unit;
	if (seat) {
		float id = dot(MODEL_MATRIX[3].xz,vec2(0.58,0.93));
		float span = max(abs(unit.x),abs(unit.z));
		float tuck = smoothstep(0.56,0.96,span);
		float wrinkle = sin(local.x*3.7+id)*cos(local.z*3.1-id);
		VERTEX.y += (0.048*wrinkle*tuck + 0.14*(1.0-span*span) + 0.043*sin(id)*unit.x)*abs(NORMAL.y);
		VERTEX.xz += 0.05*NORMAL.xz*wrinkle;
		NORMAL=normalize(NORMAL + vec3(unit.x*0.12,0.,unit.z*0.14)*abs(NORMAL.y));
	}
	VERTEX += NORMAL * 0.095 * dot(abs(NORMAL),arc.yzx * arc.zxy);
	// A rigid object presses the crown down to the pad's support plane.
	if (loaded_seat && local.y > 0.0) {
		VERTEX.y = local.y;
	}
	NORMAL = normalize(NORMAL + 0.20 * unit + 0.44 * side * vec3(curve.z,0.0,curve.x) * dot(curve,NORMAL));
}

void fragment() {
	vec3 edges = half_size - abs(local);
	vec2 weave = plane_uv(local,face)/2.6;
	float groove = min(min(max(edges.x, edges.y), max(edges.y, edges.z)), max(edges.x, edges.z));
	float aa = max(fwidth(groove), 0.003);
	float piping = (1.0 - smoothstep(0.013, 0.023 + aa, abs(groove - 0.22))) * min(0.05 / aa, 1.0);
vec3 detail = texture(relief,weave).rgb;
float fibers = texture(weft,weave).g;
float shade = mix(0.52,1.,smoothstep(-half_size.y,0.6*half_size.y,local.y));
ALBEDO = painted(dye.rgb,face.y)*(0.52+fibers*1.15)*shade*(1.-0.42*piping);
EMISSION = indirect(ALBEDO);
NORMAL_MAP=vec3(detail.rg,1.);
NORMAL_MAP_DEPTH=0.64;
ROUGHNESS = 0.70 + detail.b*0.27;
SPECULAR = 0.21;
RIM = 0.18;
RIM_TINT = 0.7;

}
