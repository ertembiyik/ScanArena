shader_type spatial;
render_mode unshaded, depth_draw_never;
instance uniform vec2 footprint;
instance uniform float softness;

void fragment() {
	vec2 q = (abs(UV-0.5)-0.5) * footprint + abs(UV-0.5)*softness*2.0;
	float d = length(max(vec2(0.0),q));
	ALBEDO = vec3(0.032,0.009,0.005);
	ALPHA = 0.47 * pow(1.0-smoothstep(0.0,softness,d),2.4);
}
