shader_type spatial;
#include "res://reflection.gdshaderinc"
varying vec2 water;
void vertex() {
	water = (MODEL_MATRIX * vec4(VERTEX,1.0)).xz;
	reflected_position = project_floor(water);
}
vec2 ripple(vec2 p,vec2 axis,float k,float t) {
	return axis*cos(k*dot(axis,p)+t);
}
void fragment(){
	vec2 w = ripple(water,vec2(.84,.54),1.8,TIME*1.5)
		+ .68*ripple(water,vec2(-.55,.83),3.2,TIME*2.1)
		+ .36*ripple(water,vec2(.41,.91),6.4,-TIME*2.9)
		+ .29*ripple(water,vec2(.93,-.37),11.2,TIME*3.7);
	NORMAL=normalize(NORMAL+mat3(VIEW_MATRIX)*vec3(w.x*.044,0.,w.y*.044));
	float fresnel=.035+.58*pow(1.-max(dot(VIEW,NORMAL),0.),4.);
	vec2 tiles=abs(fract(water*1.35+w*.065)-.5);
	float grout=smoothstep(.43,.5,max(tiles.x,tiles.y));
	float edge=smoothstep(.0,4.,min(min(-16.-water.x,water.x+48.),min(water.y-1.,31.-water.y)));
	ALBEDO=mix(vec3(.04,.31,.25),vec3(.008,.253,.246),edge)*(1.-fresnel)*(1.+.15*grout);
	EMISSION=mirrored(w*.018,0.4)*fresnel;
	ROUGHNESS=.095;
	SPECULAR=.22;
}
