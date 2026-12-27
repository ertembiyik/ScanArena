shader_type spatial;
instance uniform float charge = 1.0;
uniform sampler2D surface_detail : repeat_enable, filter_linear_mipmap;
varying vec3 p;
varying vec3 axis;

void vertex() {
	p = VERTEX;
	axis = NORMAL;
}

void fragment() {
	vec3 mask = abs(axis);
	vec2 uv = mask.x>max(mask.y,mask.z) ? p.zy : (mask.y>mask.z ? p.xz : p.xy);
	vec3 relief=texture(surface_detail,uv*5.0).rgb;
	float grip = 1.0-step(0.1,COLOR.a);
	float lamp = step(0.9,COLOR.a);
	float metal = step(0.5,COLOR.a)*(1.-lamp);
	vec3 tint = pow(COLOR.rgb,vec3(2.2));
	float scuff = smoothstep(0.06,0.19,length(relief.rg-0.5));
	if (lamp > 0.5 && p.z > 0.13) {
		float cell = floor(p.x/0.032 + 1.5);
		float lit = step(cell+0.001,charge*3.);
		tint = mix(vec3(0.025), tint, lit);
		lamp *= lit;
	}
	ALBEDO = mix(tint,vec3(0.23,0.21,0.20),scuff*0.16);
	ROUGHNESS = clamp(.27+.27*grip+.07*metal+.15*(relief.b-.7)+.22*scuff,.2,.9);
	METALLIC = 0.56*metal;
	CLEARCOAT = 0.39*(1.-grip);
	CLEARCOAT_ROUGHNESS = 0.3;
	EMISSION = tint * lamp * 2.6;
}
