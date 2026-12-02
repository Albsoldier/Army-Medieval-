// Phase 6D (GRAPHICS_PHASE_6D_ENVIRONMENTAL_EFFECTS.md): a snowflake for the
// weather's snowfall (weather.gd, phase 6A), replacing its plain round quad.
// It faces the camera, sways a little from side to side as it falls (each
// at its own pace), is round and soft, and fades out right in front of the
// camera and gently into the distance, so the near flakes don't become
// squares and the far ones don't speckle.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform, shadows_disabled;

uniform float size = 0.13;
varying float fade;

void vertex() {
	vec3 centre = MODEL_MATRIX[3].xyz;
	float scale = length(MODEL_MATRIX[0].xyz);
	float seed = fract(sin(float(INSTANCE_ID) * 78.233) * 43758.5453);
	// Sway: a slow side-to-side drift, different for every flake.
	centre += vec3(sin(TIME * (0.6 + seed) + seed * 40.0), 0.0, cos(TIME * (0.5 + seed * 0.8) + seed * 25.0)) * (0.15 + 0.2 * seed);
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	vec3 up = INV_VIEW_MATRIX[1].xyz;
	vec3 world = centre + (right * VERTEX.x + up * VERTEX.y) * size * scale;
	float d = length(world - CAMERA_POSITION_WORLD);
	fade = smoothstep(0.6, 2.5, d) * (1.0 - 0.35 * smoothstep(35.0, 80.0, d));
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
}

void fragment() {
	float r = length(UV * 2.0 - 1.0);
	float dot_ = 1.0 - smoothstep(0.45, 1.0, r);
	ALBEDO = vec3(0.96, 0.97, 1.0);
	ALPHA = dot_ * 0.95 * fade * COLOR.a;
}
