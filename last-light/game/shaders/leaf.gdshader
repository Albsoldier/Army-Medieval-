// Phase 6D (GRAPHICS_PHASE_6D_ENVIRONMENTAL_EFFECTS.md): a falling leaf. Each
// particle is one small quad shaped like a leaf (pointed, with a darker
// midrib), in its colour from the autumn trees' palette (the particle
// colour), tumbling about its own random axis as it drifts down: the spin
// angle comes from the particle (angular velocity), the axis from its seed.
// Lit like the leaves on the trees (both sides), fading in and out with its
// life (the particle colour's alpha) and right in front of the camera.
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

varying float fade;

mat3 spin(vec3 axis, float a) {
	float s = sin(a);
	float c = cos(a);
	float t = 1.0 - c;
	return mat3(vec3(t * axis.x * axis.x + c, t * axis.x * axis.y + s * axis.z, t * axis.x * axis.z - s * axis.y),
		vec3(t * axis.x * axis.y - s * axis.z, t * axis.y * axis.y + c, t * axis.y * axis.z + s * axis.x),
		vec3(t * axis.x * axis.z + s * axis.y, t * axis.y * axis.z - s * axis.x, t * axis.z * axis.z + c));
}

void vertex() {
	// The particle's spin (radians) and a seed for its own tumbling axis.
	float seed = fract(sin(float(INSTANCE_ID) * 12.9898) * 43758.5453);
	vec3 axis = normalize(vec3(sin(seed * 31.0), 0.7 + seed, cos(seed * 17.0)));
	mat3 r = spin(axis, INSTANCE_CUSTOM.x * 1.0 + seed * 6.283);
	VERTEX = r * VERTEX;
	NORMAL = r * NORMAL;
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float d = length(world - CAMERA_POSITION_WORLD);
	fade = smoothstep(1.2, 3.5, d);
}

void fragment() {
	// A leaf: an ellipse pinched to points at both ends, with a midrib.
	vec2 q = UV * 2.0 - 1.0;
	float w = (1.0 - q.y * q.y) * 0.62;
	float inside = 1.0 - smoothstep(w - 0.06, w + 0.02, abs(q.x));
	float rib = 1.0 - smoothstep(0.0, 0.06, abs(q.x));
	ALBEDO = COLOR.rgb * (1.0 - rib * 0.25);
	ALPHA = inside * COLOR.a * fade;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ROUGHNESS = 0.85;
}
