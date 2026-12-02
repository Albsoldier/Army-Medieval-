// Phase 6A (GRAPHICS_PHASE_6A_DYNAMIC_WEATHER.md): a raindrop as a thin streak
// along its fall. The particle's Y axis points along its velocity
// (particle_flag_align_y), so the quad is stretched along that axis and turned
// around it to face the camera: streaks slant with the wind. Soft edges and
// ends, no lighting, no depth writes: cheap, and little overdraw at this width.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform, shadows_disabled;

uniform vec4 tint : source_color = vec4(0.72, 0.76, 0.82, 0.45);
uniform float streak_length = 0.8;
uniform float streak_width = 0.022;

void vertex() {
	vec3 centre = MODEL_MATRIX[3].xyz;
	vec3 axis = normalize(MODEL_MATRIX[1].xyz);
	vec3 to_cam = normalize(CAMERA_POSITION_WORLD - centre);
	vec3 side = cross(axis, to_cam);
	float sl = length(side);
	side = sl > 0.001 ? side / sl : vec3(1.0, 0.0, 0.0);
	// A little wider far away, so distant drops don't flicker below a pixel.
	float d = length(CAMERA_POSITION_WORLD - centre);
	float width = streak_width * (1.0 + d * 0.04);
	vec3 world = centre + side * VERTEX.x * width + axis * VERTEX.y * streak_length;
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
}

void fragment() {
	float across = 1.0 - abs(UV.x * 2.0 - 1.0);
	float along = smoothstep(0.0, 0.35, UV.y) * smoothstep(1.0, 0.55, UV.y);
	ALBEDO = tint.rgb;
	// Fading out right in front of the camera, like the snow.
	float near_fade = smoothstep(0.8, 3.0, length(VERTEX));
	ALPHA = tint.a * across * along * COLOR.a * near_fade;
}
