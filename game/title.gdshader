shader_type canvas_item;
render_mode unshaded;
uniform sampler2D photo : source_color,filter_linear;
void fragment() {
	float aspect = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	vec2 framing = min(vec2(1.), vec2(aspect*0.5625,1.77778/aspect));
	vec2 at = vec2(.68,.31);
	vec2 p = (UV-at)*framing*(.985+.014*cos(TIME*.38))+at;
	vec3 scene = texture(photo,p).rgb;
	float fade = smoothstep(.20,.63,UV.x-.07*UV.y);
	vec3 ink = vec3(.018,.052,.082);
	COLOR = vec4(mix(ink,scene,0.16+0.84*fade),1.);
}
