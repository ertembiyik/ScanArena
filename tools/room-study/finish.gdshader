shader_type spatial;
render_mode unshaded, cull_disabled;
uniform sampler2D atlas : filter_linear_mipmap,repeat_disable;
void fragment() {
	vec3 photo = texture(atlas,UV).rgb;
	vec3 corrected = clamp(photo + COLOR.rgb - vec3(128.0/255.0),0.0,1.0);
	vec3 color = mix(COLOR.rgb,corrected,COLOR.a);
	ALBEDO = pow(color,vec3(2.2));
}
