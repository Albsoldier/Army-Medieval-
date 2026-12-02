// Phase 5E.1 (GRAPHICS_PHASE_5E1_RENDERING_OPTIMIZATION.md): the shadow proxy
// of a tree or bush as one surface (world.gd _one_surface_shadow), only ever
// drawn into the sun's shadow map. Its vertices move exactly as with the two
// materials it replaces: the leaves (UV2.y > 0, prop_leaves.gdshader) sway in
// the wind and hide when the branches are bare; the trunk and berries
// (prop_rigid.gdshader) stand still, the berries hiding in winter. Both sides
// of every face are drawn, as the leaves were; the trunks are closed, so
// their shadow is the same.
shader_type spatial;
render_mode cull_disabled;

#include "res://shaders/props.gdshaderinc"

// Phase 6A (GRAPHICS_PHASE_6A_DYNAMIC_WEATHER.md): the weather's wind (1 = as
// before) and lean, and how wet things are (0 = dry, as before).
global uniform float weather_wind;
global uniform float weather_lean;
global uniform vec2 weather_wind_dir;
global uniform float weather_wet;

void vertex() {
	float vslot = prop_slot(UV2.y);
	float part = UV2.y - 8.0 * vslot;
	if (prop_hidden(part, INSTANCE_CUSTOM) || prop_other_slot(vslot, INSTANCE_CUSTOM)) {
		VERTEX = vec3(0.0);
	}
	float sway = max(part, 0.0);
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float phase = world.x * 0.35 + world.z * 0.27;
	vec3 wind = vec3(sin(TIME * 1.3 + phase), 0.0, cos(TIME * 1.1 + phase * 1.3)) * sway * weather_wind + vec3(weather_wind_dir.x, 0.0, weather_wind_dir.y) * sway * weather_lean;
	VERTEX += (inverse(MODEL_MATRIX) * vec4(wind, 0.0)).xyz;
}

void fragment() {
	ALBEDO = vec3(0.3);
	ROUGHNESS = 0.9;
}
