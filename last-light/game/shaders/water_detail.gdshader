// Water, phase 5B.1 (GRAPHICS_PHASE_5B1_WATER_SURFACE.md): the same sheet of
// water as water.gdshader (the same swell, moving the same way, at the same
// level), drawn more naturally:
//  - Its colour comes from how deep the water is under each point, read from
//    the scene's depth: clear and green-turquoise over the shallows, where the
//    seabed and shore show through, deepening to a dark blue-green offshore.
//  - It fades out at the waterline instead of ending in a hard line, with a
//    faint, broken lap of light water along the shore and around anything
//    standing in it.
//  - Small wind ripples (textures/water/ripples_normal.png, made in
//    tools/build_water_textures.gd) drift across it in two directions over
//    the old broad swell, fading with distance.
//  - Softer highlights (roughness about 0.1-0.16 rather than 0.06) and a
//    muted sky sheen at low angles, rather than glare.
// No reflections are rendered: the sky sheen is a colour, as before.
shader_type spatial;
render_mode cull_disabled, blend_mix, depth_draw_opaque;

uniform vec3 deep : source_color = vec3(0.03, 0.12, 0.19);
uniform vec3 mid_water : source_color = vec3(0.05, 0.22, 0.28);
uniform vec3 shallow : source_color = vec3(0.11, 0.35, 0.34);
uniform vec3 sky_tint : source_color = vec3(0.42, 0.55, 0.63);
uniform vec3 lap : source_color = vec3(0.70, 0.76, 0.72);
uniform sampler2D ripples : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform float ripple_strength = 0.55;
uniform float clarity = 0.75;        // metres of water before it is mostly opaque
// Phase 5B.3 (GRAPHICS_PHASE_5B3_WATER_DEPTH.md): 1 when the ground under the
// water is tinted by its depth (terrain_detail.gdshader). The water's own
// layer is then clearer over the shallows, since the ground carries the
// colour, and closes in more slowly and evenly towards the deep. 0 = phase 5B.1.
uniform float depth_mode = 0.0;
uniform float clarity_deep = 1.9;
// Phase 5B.2 (GRAPHICS_PHASE_5B2_SHORELINE.md): surf. Soft lines of foam roll in
// towards the shore and break up as they reach it: gentle everywhere, stronger
// where deep water comes close to the shore. 0 = off (?shore=0).
uniform float shore = 0.0;
uniform vec3 foam : source_color = vec3(0.80, 0.84, 0.82);    // with depth_mode: metres before mostly opaque

// Phase 6A (GRAPHICS_PHASE_6A_DYNAMIC_WEATHER.md): the weather. Rain makes
// rings on the water near the camera, wind roughens the ripples, low mist lies
// over the water. With no weather (rain and mist 0, wind 1) exactly as before.
global uniform float weather_rain;
global uniform float weather_wind;
global uniform float weather_mist;
global uniform float weather_mist_near;
global uniform vec4 weather_mist_color;

varying vec3 world_pos;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// The swell, exactly as before.
	VERTEX.y += sin(world_pos.x * 0.21 + TIME * 0.9) * 0.05 + sin(world_pos.z * 0.17 + TIME * 0.7) * 0.05;
}

void fragment() {
	vec2 p = world_pos.xz;
	float t = TIME;
	float dist = length(world_pos - CAMERA_POSITION_WORLD);

	// How deep the water is here: the scene behind this point, in world space.
	float d = texture(depth_tex, SCREEN_UV).r;
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d * 2.0 - 1.0, 1.0);
	behind.xyz /= behind.w;
	vec3 behind_world = (INV_VIEW_MATRIX * vec4(behind.xyz, 1.0)).xyz;
	float depth = max(world_pos.y - behind_world.y, 0.0);
	// Along the line of sight too, so that steep views into deep water stay deep.
	float through = max(length(behind.xyz) - length(VERTEX), 0.0);
	float shade_depth = mix(depth, through, 0.3);

	// The old broad swell, softened, with the ripples over it.
	vec3 n = vec3(
		sin(p.x * 0.8 + t * 1.2) * 0.04 + sin(p.y * 1.9 - t * 0.8) * 0.025,
		1.0,
		cos(p.y * 0.7 + t * 1.0) * 0.04 + cos(p.x * 2.1 + t * 0.6) * 0.025);
	vec2 r1 = texture(ripples, p / 5.5 + vec2(t * 0.021, t * 0.013)).rg * 2.0 - 1.0;
	vec2 r2 = texture(ripples, vec2(p.x * 0.6 - p.y * 0.8, p.x * 0.8 + p.y * 0.6) / 13.0 - vec2(t * 0.011, -t * 0.017)).rg * 2.0 - 1.0;
	float near = 1.0 - smoothstep(35.0, 140.0, dist);
	vec2 r = (r1 * 0.6 + r2 * 0.4) * ripple_strength * mix(0.25, 1.0, near);
	r *= 1.0 + max(weather_wind - 1.0, 0.0) * 0.3;   // Phase 6A: rougher in the wind
	n.x += r.x;
	n.z -= r.y;
	// Phase 6A: raindrops: a ring spreading from where each lands.
	if (weather_rain > 0.0 && dist < 32.0) {
		vec2 cell = floor(p / 0.6);
		vec2 f = fract(p / 0.6);
		float r0 = hash(cell + 5.0);
		vec2 at = vec2(hash(cell + 2.3), hash(cell + 4.9)) * 0.6 + 0.2;
		float ph = fract(t * 1.5 + r0 * 9.0);
		vec2 away = f - at;
		float d = length(away);
		float ring = 1.0 - smoothstep(0.0, 0.07, abs(d - ph * 0.38));
		float shown = step(r0, weather_rain * 0.85) * (1.0 - ph) * (1.0 - smoothstep(18.0, 32.0, dist));
		vec2 push = d > 0.001 ? away / d : vec2(0.0);
		n.x += push.x * ring * shown * 0.35;
		n.z += push.y * ring * shown * 0.35;
	}
	n = normalize(n);
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}

	// Colour by depth, with a slow drift between greener and bluer water.
	float drift = vnoise(p * 0.018 + 5.0);
	vec3 shallow_c = mix(shallow, shallow * vec3(0.9, 1.0, 1.1), drift);
	vec3 col = mix(shallow_c, mid_water, smoothstep(0.0, 1.4, shade_depth));
	col = mix(col, deep, smoothstep(1.0, 4.0, shade_depth));

	// A muted sky sheen at low angles.
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = 0.02 + 0.98 * pow(1.0 - facing, 5.0);
	col = mix(col, sky_tint, clamp(fresnel, 0.0, 1.0) * 0.32);

	// A faint, broken lap of light water along the waterline.
	float edge = 1.0 - smoothstep(0.0, 0.12, depth);
	float broken = smoothstep(0.35, 0.75, vnoise(p * 1.7 + vec2(t * 0.25, -t * 0.18)) + r.x * 0.4);
	float lap_w = edge * broken * 0.35 * smoothstep(0.004, 0.03, depth);
	col = mix(col, lap, lap_w);

	// Phase 5B.2: surf near the shore.
	float foam_w = 0.0;
	if (shore > 0.5 && depth < 1.3 && depth > 0.0) {
		// Which way is out to sea: down the slope of the ground under the water
		// (from how the ground's height changes across the screen), then looks
		// at the scene depth further that way: open deep water out there means
		// an exposed shore.
		vec3 bx = dFdx(behind_world);
		vec3 by = dFdy(behind_world);
		float det = bx.x * by.z - bx.z * by.x;
		float open = 0.0;
		if (abs(det) > 1e-6) {
			vec2 g = vec2(bx.y * by.z - by.y * bx.z, bx.x * by.y - by.x * bx.y) / det;
			float gl = length(g);
			if (gl > 0.03) {
				vec2 seaward = -g / gl;
				// Two looks out to sea, 8 m and 22 m: the deeper one counts.
				float deepest = 0.0;
				for (int k = 0; k < 2; k++) {
					float reach_m = k == 0 ? 8.0 : 22.0;
					vec4 clip = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world_pos.x + seaward.x * reach_m, 0.0, world_pos.z + seaward.y * reach_m, 1.0);
					vec2 puv = clip.xy / clip.w * 0.5 + 0.5;
					if (clip.w > 0.0 && puv.x > 0.0 && puv.y > 0.0 && puv.x < 1.0 && puv.y < 1.0) {
						float pd = texture(depth_tex, puv).r;
						vec4 pb = INV_PROJECTION_MATRIX * vec4(puv * 2.0 - 1.0, pd * 2.0 - 1.0, 1.0);
						pb.xyz /= pb.w;
						deepest = max(deepest, -(INV_VIEW_MATRIX * vec4(pb.xyz, 1.0)).y);
					}
				}
				open = smoothstep(1.3, 2.3, deepest);
			}
		}
		// A wave every few seconds, in step with the swash on the ground
		// (terrain_detail.gdshader uses the same rhythm): its foamy crest runs
		// in from about half a metre deep to the waterline, leaving fading whitewash
		// behind it, then the foam dies away until the next one. Noise bends the
		// crest so it doesn't follow the depth contours exactly.
		float along = vnoise(p * 0.3 + 11.0);
		float cycle = fract(t * 0.16 + along * 2.0);
		float run = smoothstep(0.0, 0.35, cycle);
		float front = mix(0.55, 0.0, run) + (vnoise(p * 0.8 + 2.0) - 0.5) * 0.18;
		float crest = 1.0 - smoothstep(0.0, 0.2, abs(depth - front));
		float wash = step(depth, front) * exp(-(front - depth) * 4.0);
		float tatter = smoothstep(0.05, 0.6, vnoise(p * vec2(1.3, 2.1) + vec2(t * 0.35, -t * 0.1)) + r.y * 0.5);
		float fade = 1.0 - smoothstep(0.35, 0.8, cycle);
		foam_w = (crest * 0.55 + wash * 0.35) * tatter * fade * smoothstep(0.0, 0.04, depth) * smoothstep(0.75, 0.5, depth);
		foam_w *= mix(0.6, 1.0, open) * mix(1.0, 0.5, smoothstep(60.0, 200.0, dist));
		col = mix(col, foam, foam_w);
	}

	// Phase 6A: low mist over the water, past what the camera looks at.
	float mist = 0.0;
	if (weather_mist > 0.0) {
		mist = weather_mist * smoothstep(weather_mist_near, weather_mist_near + 30.0, dist)
			* mix(0.7, 1.0, vnoise(p * 0.05 + t * 0.02)) * 0.75;
		EMISSION = weather_mist_color.rgb * mist;
	}
	ALBEDO = col * (1.0 - mist);
	// Clear in the shallows (the seabed shows), fading in at the waterline.
	float opacity = 1.0 - exp(-shade_depth / clarity);
	float alpha_min = 0.18;
	float alpha_max = 0.94;
	if (depth_mode > 0.5) {
		opacity = 1.0 - exp(-shade_depth / clarity_deep);
		alpha_min = 0.06;
		alpha_max = 0.9;
	}
	ALPHA = clamp(mix(alpha_min, alpha_max, opacity) + fresnel * 0.3 + lap_w * 0.5 + foam_w * 0.7, 0.0, 0.96) * smoothstep(0.0, 0.06, depth);
	ROUGHNESS = mix(0.1, 0.16, near * clamp(length(r) * 2.0, 0.0, 1.0));
	SPECULAR = 0.5;
}
