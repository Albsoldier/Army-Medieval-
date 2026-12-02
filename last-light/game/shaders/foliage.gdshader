// Leaves, needles and bushes: colour from the instance, and a soft sway in the wind.
shader_type spatial;
render_mode cull_disabled;

// Phase 6A (GRAPHICS_PHASE_6A_DYNAMIC_WEATHER.md): the weather's wind (1 = as
// before) and lean, and how wet things are (0 = dry, as before).
global uniform float weather_wind;
global uniform float weather_lean;
global uniform vec2 weather_wind_dir;
global uniform float weather_wet;

uniform float sway = 0.05;

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float phase = world.x * 0.35 + world.z * 0.27;
	vec3 wind = vec3(sin(TIME * 1.3 + phase), 0.0, cos(TIME * 1.1 + phase * 1.3)) * sway * weather_wind + vec3(weather_wind_dir.x, 0.0, weather_wind_dir.y) * sway * weather_lean;
	VERTEX += (inverse(MODEL_MATRIX) * vec4(wind, 0.0)).xyz;
}

void fragment() {
	// A touch of light through the leaves at grazing angles.
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	ALBEDO = COLOR.rgb * (0.92 + rim * 0.25);
	ROUGHNESS = 0.9;
	SPECULAR = 0.15;
	// Phase 6A: wet in the rain, a little darker and glossier.
	ALBEDO *= 1.0 - 0.18 * weather_wet;
	ROUGHNESS = mix(ROUGHNESS, ROUGHNESS * 0.55, weather_wet);
}
