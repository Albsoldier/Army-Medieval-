// Terrain, phase 5A (GRAPHICS_PHASE_5A_TERRAIN.md): the original terrain shader's
// colours (terrain.gdshader: the palette, its broad variation, dry patches,
// bare earth, slopes turning to rock, the seasons, snow and the wet shore), with
// real ground textures laid into them.
//
// `ground` is a texture array of five CC0 ground textures (grass, forest floor,
// dirt, sand, rock; tools/build_terrain_textures.gd), each normalised to 0.5
// grey: they add surface detail and small hue shifts to the palette colour
// rather than replacing it. Against tiling: each is sampled at two scales, one
// rotated, mixed by noise. Transitions between ground types are broken up by
// fine noise and by the textures themselves (stones show through sand first,
// grass gives way to earth in its own bare patches), so the 1 m tile grid
// under the blend weights no longer shows. Normal maps (`ground_normal`) bend
// the light for close-up relief, in world space (the terrain mesh has no
// tangents). Detail fades a little with distance, against shimmer.
//
// Vertex colour carries the blend weights, as before: r = sand, g = forest
// floor, b = rock (grass is what's left).
shader_type spatial;
render_mode cull_disabled;

uniform vec3 grass_a : source_color = vec3(0.30, 0.37, 0.19);
uniform vec3 grass_b : source_color = vec3(0.40, 0.44, 0.23);
uniform vec3 dry_grass : source_color = vec3(0.53, 0.49, 0.31);
uniform vec3 dirt : source_color = vec3(0.42, 0.34, 0.24);
uniform vec3 forest_a : source_color = vec3(0.22, 0.27, 0.14);
uniform vec3 forest_b : source_color = vec3(0.33, 0.29, 0.18);
uniform vec3 sand_a : source_color = vec3(0.66, 0.59, 0.45);
uniform vec3 sand_b : source_color = vec3(0.56, 0.50, 0.38);
uniform vec3 rock_a : source_color = vec3(0.45, 0.43, 0.40);
uniform vec3 rock_b : source_color = vec3(0.58, 0.56, 0.51);
uniform float snow = 0.0;    // winter
uniform float autumn = 0.0;
uniform float summer = 0.0;

uniform sampler2DArray ground : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2DArray ground_normal : filter_linear_mipmap, repeat_enable;
uniform float tile = 3.5;           // metres per texture repeat (the near scale)
uniform float detail = 0.9;         // how much of the textures' detail shows
uniform float relief = 0.7;         // normal map strength
// Phase 5B.3 (GRAPHICS_PHASE_5B3_WATER_DEPTH.md): ground under the water, tinted
// by its depth. 0 = off (?waterDepth=0): the shader is then exactly phase 5A's.
uniform float underwater = 0.0;
// Phase 5B.2 (GRAPHICS_PHASE_5B2_SHORELINE.md): waves washing up the shore and
// back, leaving a band of freshly wet, darker and glossier ground that dries
// as it recedes. 0 = off (?shore=0).
uniform float shore = 0.0;
uniform float water_level = 0.0;
// How fast each colour of light is lost per metre of water (red first).
uniform vec3 absorb = vec3(0.95, 0.42, 0.33);
// The colour the water itself gives off as it deepens (light scattered back).
uniform vec3 water_glow : source_color = vec3(0.05, 0.17, 0.19);
// Phase 5C.1 (GRAPHICS_PHASE_5C1_ROADS_PATHS.md): dirt roads and walking trails,
// from scripts/roads.gd's mask (one pixel per tile over the island): R = how
// much road or trail (a trail's strength says how worn), G = on roads, how near
// the middle. 0 = off (?roads=0, or no roads).
uniform float roads = 0.0;
uniform sampler2D road_mask : filter_linear_mipmap, repeat_disable;
uniform float island_size = 1024.0;
uniform vec3 road_dirt : source_color = vec3(0.45, 0.39, 0.30);

varying vec3 world_pos;
varying vec3 world_normal;

const int GRASS = 0;
const int FOREST = 1;
const int DIRT = 2;
const int SAND = 3;
const int ROCK = 4;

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

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p *= 2.03;
		a *= 0.5;
	}
	return v;
}

// A layer's colour detail (about 0.5 on average), sampled twice against tiling:
// at the near scale, and at a larger, rotated scale, mixed by noise.
vec3 layer(int i, vec2 p, float mixer) {
	vec2 uv1 = p / tile;
	vec2 q = vec2(p.x * 0.8 - p.y * 0.6, p.x * 0.6 + p.y * 0.8);
	vec2 uv2 = q / (tile * 2.7) + vec2(0.37, 0.71);
	vec3 a = texture(ground, vec3(uv1, float(i))).rgb;
	vec3 b = texture(ground, vec3(uv2, float(i))).rgb;
	return mix(a, b, mixer);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 p = world_pos.xz;
	float broad = fbm(p * 0.035);
	float mid = fbm(p * 0.25);
	float fine = vnoise(p * 2.7);
	float edge = vnoise(p * 1.3) - 0.5;   // breaks up the tile-grid edges of the blend
	float mixer = smoothstep(0.35, 0.65, fbm(p * 0.09 + 31.0));

	// The original palette colours, unchanged.
	vec3 grass = mix(grass_a, grass_b, smoothstep(0.3, 0.7, broad));
	grass = mix(grass, dry_grass, smoothstep(0.62, 0.85, fbm(p * 0.06 + 13.0)) * 0.7);
	grass *= 0.88 + 0.2 * mid;
	float bare = smoothstep(0.66, 0.82, fbm(p * 0.18 + 7.0)) * 0.55;
	grass = mix(grass, dry_grass * 1.05, summer * 0.3);
	grass = mix(grass, vec3(0.50, 0.38, 0.20) * (0.9 + 0.2 * mid), autumn * 0.45);
	vec3 forest = mix(forest_a, forest_b, mid);
	forest = mix(forest, vec3(0.38, 0.25, 0.13) * (0.9 + 0.2 * mid), autumn * 0.4);
	vec3 sand = mix(sand_a, sand_b, mid * 0.7);
	vec3 rock = mix(rock_a, rock_b, mid);

	// Texture detail for each ground type.
	vec3 t_grass = layer(GRASS, p, mixer);
	vec3 t_forest = layer(FOREST, p, mixer);
	vec3 t_dirt = layer(DIRT, p, 1.0 - mixer);
	vec3 t_sand = layer(SAND, p, mixer);
	vec3 t_rock = layer(ROCK, p * 0.8, mixer);
	float h_grass = dot(t_grass, vec3(0.33));
	float h_rock = dot(t_rock, vec3(0.33));

	// Bare earth: the original dirt patches, edged by the grass texture's own soil.
	float dirt_w = clamp(bare + (0.5 - h_grass) * 0.35 * step(0.02, bare), 0.0, 0.8);
	vec3 col_grass = mix(grass * t_grass * 2.0, dirt * t_dirt * 2.0, dirt_w);

	float slope = 1.0 - clamp(world_normal.y, 0.0, 1.0);
	float rock_w = clamp(COLOR.b + smoothstep(0.28, 0.5, slope + (mid - 0.5) * 0.15) + (h_rock - 0.5) * 0.5 * step(0.05, COLOR.b + slope), 0.0, 1.0);
	float forest_w = smoothstep(0.1, 0.9, COLOR.g + (mid - 0.5) * 0.3 + edge * 0.35);
	float sand_w = smoothstep(0.15, 0.85, COLOR.r + (mid - 0.5) * 0.25 + edge * 0.4);

	vec3 col = col_grass;
	col = mix(col, forest * t_forest * 2.0, forest_w);
	col = mix(col, sand * t_sand * 2.0, sand_w);
	col = mix(col, rock * t_rock * 2.0, rock_w);

	// Phase 5C.1: roads and trails. The edge is broken up by noise and by the
	// ground's own texture, so grass and forest floor creep in irregularly.
	// Roads: compacted, slightly darker dirt with a paler, worn crown, two
	// darker wheel ruts and small stones; trails: lighter, patchier earth that
	// the grass keeps reclaiming, the more so the less a trail is used.
	float road_w = 0.0;
	float rut = 0.0;
	if (roads > 0.5) {
		vec2 rm = texture(road_mask, p / island_size).rg;
		if (rm.r > 0.004) {
			float wear = rm.r;
			float is_road = step(0.02, rm.g);
			float ragged = (vnoise(p * 0.85 + 21.0) - 0.5) * mix(0.55, 0.4, is_road) + (vnoise(p * 2.9 + 5.0) - 0.5) * 0.25 + (h_grass - 0.5) * 0.6;
			road_w = smoothstep(0.3, 0.62, wear + ragged);
			// Trails: worn patches, grass showing through between them.
			road_w *= mix(smoothstep(0.25, 0.6, vnoise(p * 1.7 + 4.0) + wear * 0.55), 1.0, is_road);
			vec3 earth = road_dirt * mix(0.88, 1.06, mid) * mix(t_dirt, t_grass, 0.25) * 2.0;
			earth = mix(earth, col, 0.12 * (1.0 - smoothstep(0.6, 0.95, rm.g)));   // a little of the ground beneath shows
			// The worn crown of a road, and its ruts a little in from each edge.
			earth *= mix(1.0, 1.07, smoothstep(0.7, 0.95, rm.g) * is_road);
			rut = is_road * (1.0 - smoothstep(0.0, 0.11, abs(rm.g - 0.42 + (vnoise(p * 0.6) - 0.5) * 0.08)));
			earth *= 1.0 - rut * 0.1;
			// Small stones pressed into the road.
			float stones = smoothstep(0.86, 0.94, vnoise(p * 4.3 + 9.0)) * mix(0.3, 0.8, is_road) * (1.0 - rut);
			earth = mix(earth, rock * t_rock * 1.5, stones * 0.5);
			// Trails are paler and patchier.
			earth = mix(earth * 1.05, earth, is_road);
			col = mix(col, earth, road_w);
		}
	}

	// The detail fades a little far from the camera (no shimmer, no visible repeat).
	float dist = length(world_pos - CAMERA_POSITION_WORLD);
	float keep = detail * mix(1.0, 0.55, smoothstep(25.0, 90.0, dist));
	vec3 plain = mix(mix(mix(grass * (1.0 - dirt_w) + dirt * dirt_w, forest, forest_w), sand, sand_w), rock, rock_w);
	plain = mix(plain, road_dirt * mix(0.88, 1.06, mid), road_w);
	col = mix(plain, col, keep);

	// Winter: snow settles on flat ground above the waterline, over the detail.
	float flat_ground = smoothstep(0.55, 0.85, world_normal.y);
	float snow_w = snow * flat_ground * smoothstep(-0.2, 0.3, world_pos.y) * (0.82 + 0.18 * fine);
	snow_w *= 1.0 - road_w * (0.25 + 0.35 * rut);   // trodden roads: thinner snow, ruts showing
	col = mix(col, vec3(0.74, 0.78, 0.85) * (0.9 + 0.12 * mid), snow_w);

	// Darker, wet ground at and below the waterline.
	float wet = smoothstep(0.35, -0.15, world_pos.y);
	col *= mix(1.0, 0.72, wet);

	// Phase 5B.2: the swash. Each stretch of shore has its own rhythm (about
	// every 6 s); the last wave's reach is ragged, and what it wetted dries
	// over a couple of seconds. None in winter (the water is frozen).
	float swash = 0.0;
	if (shore > 0.5) {
		float along = vnoise(p * 0.3 + 11.0);
		float cycle = fract(TIME * 0.16 + along * 2.0);
		float reach = 0.03 + 0.09 * smoothstep(0.0, 0.35, cycle) + (vnoise(p * 2.3 + 3.0) - 0.5) * 0.035;
		float fresh = 1.0 - smoothstep(0.35, 1.0, cycle) * 0.7;   // drying after the wave
		swash = (1.0 - smoothstep(reach - 0.02, reach + 0.05, world_pos.y)) * smoothstep(-0.3, -0.02, world_pos.y);
		swash *= fresh * (1.0 - snow) * (1.0 - smoothstep(40.0, 120.0, dist));
		col *= mix(1.0, 0.86, swash);
	}

	// Phase 5B.3: under the water, the ground loses its colour with depth (red
	// first, so sand turns green-turquoise and then blue-green), takes on the
	// water's own colour, and loses detail, as if seen through the water;
	// soft moving light patterns play over the shallows.
	float uw_depth = 0.0;
	if (underwater > 0.5) {
		uw_depth = max(water_level - world_pos.y, 0.0) * smoothstep(0.0, 0.15, water_level - world_pos.y);
		col = mix(col, plain * mix(1.0, 0.72, wet), smoothstep(0.6, 2.6, uw_depth) * 0.75);
		vec3 through = exp(-absorb * uw_depth);
		col = col * through + water_glow * (1.0 - dot(through, vec3(0.333)));
		// Light patterns: where two drifting noises meet, fading out by 1.6 m and far away.
		vec2 cq = p * 2.4;
		float ca = vnoise(cq + vec2(TIME * 0.42, TIME * 0.23));
		float cb = vnoise(cq * 1.31 + vec2(-TIME * 0.31, TIME * 0.36) + 7.3);
		float caustic = smoothstep(0.94, 1.0, 1.0 - abs(ca - cb));
		caustic *= smoothstep(0.05, 0.3, uw_depth) * (1.0 - smoothstep(0.5, 1.3, uw_depth));
		caustic *= (1.0 - smoothstep(12.0, 30.0, dist)) * (0.6 + 0.4 * vnoise(p * 0.3 + TIME * 0.05));
		col *= 1.0 + caustic * 0.22;
	}

	// Relief from the dominant ground type's normal map, in world space.
	int top = GRASS;
	float best = (1.0 - forest_w) * (1.0 - sand_w) * (1.0 - rock_w);
	if (forest_w * (1.0 - sand_w) * (1.0 - rock_w) > best) { top = FOREST; best = forest_w * (1.0 - sand_w) * (1.0 - rock_w); }
	if (sand_w * (1.0 - rock_w) > best) { top = SAND; best = sand_w * (1.0 - rock_w); }
	if (rock_w > best) { top = ROCK; }
	if (road_w > 0.5) { top = DIRT; }
	vec3 nt = texture(ground_normal, vec3(p / tile, float(top))).rgb * 2.0 - 1.0;
	float strength = relief * (1.0 - snow_w) * mix(1.0, 0.0, smoothstep(30.0, 80.0, dist)) * (1.0 - smoothstep(0.3, 2.0, uw_depth));
	vec3 n_world = normalize(world_normal + vec3(nt.x, 0.0, -nt.y) * strength);
	NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}

	ALBEDO = col;
	float r_type = mix(mix(mix(mix(0.92, 0.95, forest_w), 0.88, sand_w), 0.82, rock_w), 0.9 - rut * 0.08, road_w);
	ROUGHNESS = mix(mix(r_type + (0.5 - dot(col, vec3(0.33))) * 0.1, 0.55, wet), 0.32, swash);
	SPECULAR = 0.25;
}
