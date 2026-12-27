uniform sampler3D field : filter_linear, repeat_disable, hint_default_black;
uniform vec3 volume_size = vec3(1.0);
varying vec3 surface_world;
varying vec3 surface_normal;


vec3 indirect(vec3 albedo) {
	if (any(lessThan(surface_world.xz, vec2(0.))) || any(greaterThan(surface_world.xz,volume_size.xz))) return vec3(0.);
	vec3 at = (surface_world + surface_normal * 1.35) / volume_size;
	return texture(field, at).rgb * albedo * 0.60;
}

vec2 plane_uv(vec3 p, vec3 n) {
	vec3 w = abs(n);
	if (w.y > max(w.x,w.z)) return p.xz;
	return w.x > w.z ? p.zy : p.xy;
}
