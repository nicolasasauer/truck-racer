shader_type spatial;
render_mode specular_disabled;
// UV.x = Abstand zur Fahrbahnmitte in Metern (mit Vorzeichen)
varying vec3 wpos;
uniform vec3 road : source_color = vec3(0.77, 0.66, 0.53);
uniform vec3 rut : source_color = vec3(0.62, 0.51, 0.40);
uniform vec3 verge : source_color = vec3(0.66, 0.65, 0.42);
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.99, 78.23))) * 43758.5); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float n = vnoise(wpos.xz * 0.35);
	// UV.y (Betrag) verhindert Scheinstraßen, wo das Vorzeichen abseits umspringt
	float d = max(abs(UV.x), UV.y - 4.0) + (n - 0.5) * 0.9;
	float w = fwidth(d) + 0.04;
	float on = 1.0 - smoothstep(5.0 - w, 5.0 + w, d);
	float edge = 1.0 - smoothstep(6.3 - w, 6.3 + w, d);
	vec3 fl = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	if (dot(fl, VIEW) < 0.0) fl = -fl;
	NORMAL = normalize(mix(fl, NORMAL, max(on, 0.35)));
	float r = smoothstep(0.75, 0.35, abs(abs(UV.x + (n - 0.5) * 0.5) - 1.5));
	vec3 rc = mix(road, rut, r * 0.65);
	rc *= 0.975 + 0.05 * step(0.55, vnoise(wpos.xz * 1.3));
	vec3 c = mix(COLOR.rgb, verge, edge);
	ALBEDO = mix(c, rc, on);
	ROUGHNESS = 1.0;
}
