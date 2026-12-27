shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec3 tint : source_color;
uniform sampler2D vapor : filter_linear_mipmap, repeat_enable;

void vertex() {
	float size = length(MODELVIEW_MATRIX[0].xyz);
	vec3 center = MODELVIEW_MATRIX[3].xyz;
	POSITION = PROJECTION_MATRIX * vec4(center+vec3(VERTEX.xy * size,0.),1.);
}

void fragment() {
	vec2 p = UV*2.0-1.0;
	vec2 n = texture(vapor,UV*0.64+vec2(0.0,TIME*1.6)).rg;
	float r = length(p);
	float d = r*(0.64+n.x*0.82);
	float plume = exp(-d*d*18.) * (0.15+1.7*n.y);
	float streak = exp(-abs(p.y)*65.-abs(p.x)*2.7);
	ALBEDO = tint * (plume*3.0+streak+exp(-r*4.)) + vec3(4.2)*exp(-d*d*92.);
	ALPHA = 1.0 - smoothstep(0.53,1.,r);
}
