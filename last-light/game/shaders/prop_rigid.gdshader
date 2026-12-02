// Trunks, rocks, stumps, rubble and berries: the parts of props that don't
// sway. Matches the StandardMaterial3D they used before (instance colour as
// albedo, roughness 0.95, back faces culled).
shader_type spatial;

#include "res://shaders/props.gdshaderinc"

// Phase 6A (GRAPHICS_PHASE_6A_DYNAMIC_WEATHER.md): how wet things are in the
// rain (0 = dry, as before).
global uniform float weather_wet;

varying vec3 part_color;

void vertex() {
	float vslot = prop_slot(UV2.y);
	float part = UV2.y - 8.0 * vslot;
	if (prop_hidden(part, INSTANCE_CUSTOM) || prop_other_slot(vslot, INSTANCE_CUSTOM)) {
		VERTEX = vec3(0.0);
	}
	part_color = prop_color(vec3(UV.x, UV.y, UV2.x), part, COLOR, INSTANCE_CUSTOM);
}

void fragment() {
	// The colour as-is: measured against the old StandardMaterial3D renders,
	// which didn't convert these MultiMesh colours from sRGB either.
	ALBEDO = part_color;
	ROUGHNESS = 0.95;
	// Phase 6A: wet in the rain, a little darker and glossier.
	ALBEDO *= 1.0 - 0.18 * weather_wet;
	ROUGHNESS = mix(ROUGHNESS, ROUGHNESS * 0.55, weather_wet);
}
