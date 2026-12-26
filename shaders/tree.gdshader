shader_type spatial;
render_mode specular_disabled;
// Bäume zwischen Kamera und LKW werden ausgeblendet, damit er sichtbar bleibt.
global uniform vec3 truck_pos;
varying vec3 wpos;
vec3 lin(vec3 c) { return pow(c, vec3(2.2)); }
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	COLOR.rgb = lin(COLOR.rgb);
}
void fragment() {
	vec3 ab = truck_pos - CAMERA_POSITION_WORLD;
	float t = clamp(dot(wpos - CAMERA_POSITION_WORLD, ab) / dot(ab, ab), 0.0, 0.93);
	float d = distance(wpos, CAMERA_POSITION_WORLD + ab * t);
	float keep = smoothstep(2.5, 6.5, d);
	vec2 p = mod(floor(FRAGCOORD.xy), 2.0);
	float th = (p.x * 2.0 + p.y * 3.0 - p.x * p.y * 4.0 + 0.5) / 4.0;
	if (keep < th * 0.98) discard;
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 1.0;
}
