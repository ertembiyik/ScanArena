shader_type spatial;
render_mode unshaded;
uniform sampler2D garden : filter_linear, repeat_enable;

void fragment() {
	vec3 ray = normalize(mat3(INV_VIEW_MATRIX)*-VIEW);
	vec2 uv=vec2(atan(ray.x,-ray.z)*0.15915494+0.5,acos(clamp(ray.y,-1.,1.))*0.31830988);
	ALBEDO=vec3(0.14,0.18,0.23)+textureLod(garden,uv,1.7).rgb*1.8;
}
