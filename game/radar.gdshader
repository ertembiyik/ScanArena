shader_type canvas_item;
uniform vec2 origin;
uniform float heading;
uniform float range_units;

void fragment() {
	vec2 offset = UV * 2.0 - 1.0;
	float c = cos(heading);
	float s = sin(heading);
	vec2 pos = origin + mat2(vec2(c,-s),vec2(s,c)) * offset * range_units;
	vec2 uv = pos * TEXTURE_PIXEL_SIZE;
	float inside = step(0.,min(uv.x,uv.y)) * step(max(uv.x,uv.y),1.);
	float walkable = texture(TEXTURE,uv).r * inside;
	vec3 wash = mix(vec3(.045,.105,.18),vec3(.15,.33,.44),walkable);
	float cone = 1.0 - smoothstep(.0,.03, offset.y + abs(offset.x) * 0.70);
	wash += vec3(.09,.19,.2) * cone * (1.-length(offset));
	COLOR = vec4(wash, 0.85 * (1.-smoothstep(.98,1.,length(offset))));
}
