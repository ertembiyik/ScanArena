uniform sampler2D reflection : filter_linear,repeat_disable;
uniform bool reflecting = false;
uniform mat4 reflection_projection;
varying vec3 reflected_position;

vec3 project_floor(vec2 floor_xz) {
	return (reflection_projection * vec4(floor_xz.x, 0., floor_xz.y, 1.)).xyw;
}

vec3 mirrored(vec2 warp,float width) {
	if (!reflecting || reflected_position.z <= 0.0) return vec3(0.0);
	vec2 at = reflected_position.xy / reflected_position.z * 0.5 + 0.5 + warp;
	vec2 offset = vec2(0.00085,0.0024) * width;
	vec3 result = texture(reflection, at).rgb * 0.32;
	result += 0.17*(texture(reflection,at+offset).rgb+texture(reflection,at-offset).rgb);
	offset.x = -offset.x;
	result += 0.17*(texture(reflection,at+offset).rgb+texture(reflection,at-offset).rgb);
	return result;
}
