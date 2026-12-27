uniform sampler2D reflection : filter_linear,repeat_disable;
uniform bool reflecting = false;

vec3 mirrored(vec2 uv,vec2 warp,float width) {
	if (!reflecting) return vec3(0.0);
	vec2 at = vec2(uv.x,1.0-uv.y) + warp;
	vec2 offset = vec2(0.00085,0.0024) * width;
	vec3 result = texture(reflection, at).rgb * 0.32;
	result += 0.17*(texture(reflection,at+offset).rgb+texture(reflection,at-offset).rgb);
	offset.x = -offset.x;
	result += 0.17*(texture(reflection,at+offset).rgb+texture(reflection,at-offset).rgb);
	return result;
}
