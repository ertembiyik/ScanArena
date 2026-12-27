shader_type spatial;

uniform float pulse = 0.0;
uniform float travel = 0.0;
varying vec2 local;

void vertex() {
	local = VERTEX.xz;
	float falloff = max(0.0, 1.0 - dot(local, local));
	VERTEX.y += travel * falloff * falloff;
	vec2 slope = 4.0 * travel * local * falloff;
	NORMAL = normalize(vec3(slope.x, 1.0, slope.y));
}

void fragment() {
	float radius = length(local);
	if (radius > 1.01) {
		discard;
	}
	float age = fract(TIME * 0.86);
	float ripple = (1.0 - smoothstep(0.01, 0.085, abs(radius - age))) * (1.0 - age);
	float grid = sin(local.x * 54.0) * sin(local.y * 54.0);
	float edge = smoothstep(0.77, 0.96, radius);
	float chevron = abs(abs(local.y - 0.68 * abs(local.x) + 0.19) - 0.215);
	float aa = max(0.008, fwidth(chevron));
	float arrow = (1.0 - smoothstep(0.075 - aa, 0.075 + aa, chevron))
		* (1.0 - smoothstep(0.48, 0.54, abs(local.x)));
	ALBEDO = vec3(0.013, 0.07, 0.16) * (0.8 + grid * 0.22);
	EMISSION = vec3(0.04, 0.91, 0.8) * (ripple * 0.46 + 0.58 * edge + pulse)
		+ vec3(0.14, 1.0, 0.87) * arrow * (1.15 + pulse);
	ROUGHNESS = 0.55;
}
