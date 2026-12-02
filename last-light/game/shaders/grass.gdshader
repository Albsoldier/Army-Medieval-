// Grass clumps: dark at the root, lighter at the tip, bending in the wind.
shader_type spatial;
render_mode cull_disabled;

// Phase 6A (GRAPHICS_PHASE_6A_DYNAMIC_WEATHER.md): the weather's wind (1 = as
// before) and lean, and how wet things are (0 = dry, as before).
global uniform float weather_wind;
global uniform float weather_lean;
global uniform vec2 weather_wind_dir;
global uniform float weather_wet;

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float bend = UV.y * UV.y;  // only the tips move
	float gust = sin(TIME * 1.7 + world.x * 0.4 + world.z * 0.3) * 0.5 + sin(TIME * 3.1 + world.x * 1.3) * 0.2;
	vec3 wind = vec3(gust * 0.12, 0.0, gust * 0.06) * bend * weather_wind + vec3(weather_wind_dir.x, 0.0, weather_wind_dir.y) * bend * 0.12 * weather_lean;
	VERTEX += (inverse(MODEL_MATRIX) * vec4(wind, 0.0)).xyz;
}

void fragment() {
	// Light every blade as if it faced the sky, whichever side we see,
	// so the backs of blades don't turn black.
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	ALBEDO = COLOR.rgb * mix(0.7, 1.12, UV.y);
	ROUGHNESS = 0.95;
	SPECULAR = 0.1;
	// Phase 6A: wet in the rain, a little darker and glossier.
	ALBEDO *= 1.0 - 0.18 * weather_wet;
	ROUGHNESS = mix(ROUGHNESS, ROUGHNESS * 0.55, weather_wet);
}
