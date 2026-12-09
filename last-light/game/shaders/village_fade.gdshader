// Phase 14B (GRAPHICS_PHASE_14B_ENTERABLE_BUILDINGS.md): a building's roof and
// upper walls (scripts/enterable_models.gd) fading while you're inside it, or
// it stands between the camera and you. The village material (village.gdshader)
// with a screen-door fade: pixels drop out in an ordered 4x4 pattern as `fade`
// falls, so it stays opaque (no sorting against the rest, and it still writes
// depth), at the cost of a fine pattern while it fades. Only the buildings
// fading use it (one material each, made when they start to fade); the rest
// keep the shared village material.
shader_type spatial;
render_mode cull_disabled;

uniform sampler2DArray textures : source_color, filter_linear_mipmap, repeat_enable;
uniform float fade = 1.0;
global uniform float weather_wet;

void fragment() {
	ivec2 p = ivec2(FRAGCOORD.xy) % 4;
	int i = p.x + p.y * 4;
	// The 4x4 Bayer matrix, as thresholds in (0, 1).
	float bayer[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
	if (fade < (bayer[i] + 0.5) / 16.0) {
		discard;
	}
	vec3 albedo = texture(textures, vec3(UV, floor(UV2.x + 0.5))).rgb;
	ALBEDO = albedo * COLOR.rgb;
	ROUGHNESS = 0.9;
	METALLIC = 0.0;
	SPECULAR = 0.3;
	ALBEDO *= 1.0 - 0.16 * weather_wet;
	ROUGHNESS = mix(ROUGHNESS, ROUGHNESS * 0.6, weather_wet);
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
}
