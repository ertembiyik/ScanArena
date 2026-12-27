shader_type spatial;
render_mode unshaded, blend_premul_alpha, cull_disabled, depth_draw_never, shadows_disabled;

uniform sampler2D vapor : filter_linear_mipmap, repeat_enable;
varying flat vec4 style;

void vertex() {
	style = INSTANCE_CUSTOM;
	vec2 point = VERTEX.xy;
	vec3 center = MODELVIEW_MATRIX[3].xyz;
	vec3 offset;
	if (style.x < 0.5) {
		vec3 along = MODELVIEW_MATRIX[0].xyz;
		vec2 across = vec2(-along.y, along.x);
		across /= max(length(across), 0.00001);
		offset = point.x * along + vec3(point.y * across * style.y, 0.0);
	} else if (style.x > 3.5) {
		offset = mat3(MODELVIEW_MATRIX) * vec3(point.x,0.,point.y);
	} else {
		float c = cos(style.z);
		float s = sin(style.z);
		offset = vec3(mat2(vec2(c,s),vec2(-s,c)) * point,0.) * style.y;
	}
	POSITION = PROJECTION_MATRIX * vec4(center + offset, 1.0);
}

void fragment() {
	vec2 p = UV*2.0-1.0;
	float r = length(p);
	float t = style.w;
	float fade = COLOR.a * (1.0-smoothstep(0.05,1.0,t));
	vec3 light = COLOR.rgb;
	float opacity = 0.;
	if (style.x < 0.5) {
		float line = abs(p.y);
		float ends = smoothstep(0.,0.16,UV.x) * (1.0-smoothstep(0.83,1.,UV.x));
		light = (light * (0.76*exp(-line*4.0)+2.6*exp(-line*15.)) + vec3(1.25)*exp(-line*29.)) * ends;
	} else if (style.x < 1.5) {
		light *= 2.2*exp(-r*6.0) + 3.8*exp(-r*r*165.);
	} else if (style.x < 2.5) {
		vec2 st = UV * 0.65 + vec2(style.z, t*0.09);
		vec2 noise = texture(vapor,st).rg;
		float d = r + 0.55*(noise.x - 0.5);
		float w = (1.0-smoothstep(0.14,0.91,d)) * (0.33 + 0.83*noise.y);
		opacity = w * smoothstep(0.04,0.23,t);
		light *= opacity * (0.34 + noise.x);
	} else if (style.x < 3.5) {
		vec2 st = UV*0.72 + vec2(style.z,t*0.22);
		vec2 n = texture(vapor,st).rg;
		float d = r + 0.7*(n.x-0.5) + 0.36*(n.y-0.5) + t*0.27;
		float hot = 1.0-smoothstep(0.12,0.77,d);
		float flash = 1.-smoothstep(0.,0.32,t);
		vec3 heat = mix(vec3(1.35,0.12,0.008),vec3(2.1,0.85,0.2),flash);
		light = heat*hot*hot + vec3(2.2,1.25,0.9)*flash*pow(hot,6.);
	} else {
		float d = abs(r-0.87);
		light *= (0.93*exp(-d*54.)+0.37*exp(-d*13.));
	}
	ALBEDO = light * fade;
	ALPHA = opacity * fade;
}
