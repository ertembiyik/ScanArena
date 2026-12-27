shader_type spatial;
render_mode cull_disabled;

uniform float openness = 1.0;
uniform float radius;
uniform float inset;
varying vec2 eye;

void vertex() {
	VERTEX.yz = mix(UV, VERTEX.yz, openness);
	eye = (VERTEX.xy - vec2(inset, 0.001)) / radius;
}

float disk(vec2 at, float size, float aa) {
	return 1.0 - smoothstep(size-aa, size+aa, length(at));
}

void fragment() {
	vec3 ink = vec3(0.009, 0.006, 0.019);
	float aa = clamp(fwidth(eye.x) * 0.6, 0.012, 0.38);
	vec3 sclera = mix(vec3(0.97,0.9,0.84), vec3(0.43,0.36,0.48), smoothstep(0.35,0.82,COLOR.a));
	vec3 hue = pow(COLOR.rgb, vec3(2.2));
	vec3 iris = mix(hue * 1.4, ink, smoothstep(-0.7,0.45,eye.y));
	iris += hue * 0.7 * disk(eye + vec2(0.0,0.56),0.26,0.22);
	vec3 paint = mix(sclera,ink,disk(eye,1.0,aa));
	paint = mix(paint,iris,disk(eye,0.885,aa));
	paint = mix(paint,ink,disk(eye-vec2(0.0,0.05),0.535,aa));
	float light = disk(eye-vec2(0.27,0.34),0.19,aa) + disk(eye+vec2(0.38,0.45),0.076,aa);
	paint = mix(paint,vec3(1.0),light);
	paint = mix(paint,ink,step(0.9,COLOR.a));
	ALBEDO = paint * 0.73;
	EMISSION = paint * 0.28;
	ROUGHNESS = 0.56;
	SPECULAR = 0.09;
}
