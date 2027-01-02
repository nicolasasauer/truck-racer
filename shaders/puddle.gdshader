shader_type spatial;
// Pfütze: dunkler nasser Rand, flach gesehen spiegelt sich der Himmel, dazu zwei Lichtstreifen
render_mode unshaded, cull_disabled, shadows_disabled;
uniform vec4 sky : source_color = vec4(0.56, 0.6, 0.64, 1.0);
void fragment() {
	float steep = clamp(dot(VIEW, normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz)), 0.0, 1.0);
	vec3 water = mix(sky.rgb * vec3(0.95, 1.05, 1.15), vec3(0.06, 0.11, 0.17), smoothstep(0.1, 0.9, steep) * 0.8);
	float band = UV2.x * 1.6 + UV2.y * 0.7 + sin(TIME * 0.7 + UV2.y * 5.0) * 0.04;
	float glint = step(abs(band - 0.25), 0.13) + step(abs(band - 0.55), 0.05);
	water = mix(water, sky.rgb * 1.6, glint * 0.45 * step(UV.x, 0.74));
	ALBEDO = UV.x > 0.84 ? vec3(0.13, 0.09, 0.06) : water;
	ALPHA = UV.x > 0.84 ? 0.5 : 0.92;
}
