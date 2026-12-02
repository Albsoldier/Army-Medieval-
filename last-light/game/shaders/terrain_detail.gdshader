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
// Phase 5C.2 (GRAPHICS_PHASE_5C2_ROAD_SURFACES.md): the road surfaces. 0 =
// the 5C.1 look (?roadSurface=0). `paved`: where roads are cobbled, as
// (x, z, radius) in metres (scripts/roads.gd); unused entries far away.
uniform float road_surface = 0.0;
// Phase 5C.4 (GRAPHICS_PHASE_5C4_ROADSIDE_DETAILS.md): the ground beside the
// roads (trampled, uneven, leaf litter in autumn), mud on low ground near
// water, and forest trails that show against the forest floor. 0 = off
// (?roadside=0: the 5C.2 look).
uniform float roadside = 0.0;
// Phase 5D.1 (GRAPHICS_PHASE_5D1_ROCKS_CLIFFS.md): rock ground and steep slopes
// as layered stone: bands along the height, warmer and cooler layers, darker
// seams, and a softer, earthier edge where rock meets turf. 0 = off (?rocks=0).
uniform float rock_layers = 0.0;
// Phase 5D.2 (GRAPHICS_PHASE_5D2_FOREST_FLOOR.md): the forest floor: patches of
// needle and leaf litter, moss, darker damp soil and paler forest grass,
// instead of one even colour; more fallen leaves in autumn. 0 = off
// (?forestFloor=0).
uniform float forest_floor = 0.0;
uniform vec3 paved[16];
// Phase 5E.1 (GRAPHICS_PHASE_5E1_RENDERING_OPTIMIZATION.md): skip the work a
// pixel can't show: a ground type's textures where its weight is exactly 0,
// the forest floor away from the forest, the swash away from the waterline,
// the light patterns above the water and the relief where it has faded out.
// The picture is the same; textures in those branches are read with explicit
// gradients so their mipmaps match. 0 = off (?renderOpt=0): everything is
// worked out for every pixel, as before.
uniform float fast_paths = 0.0;
// Phase 5E.2 (GRAPHICS_PHASE_5E2_LOD_DISTANCE_OPTIMIZATION.md): far ground is
// shaded cheaply. The textures' detail already fades with distance (to 55%
// at 90 m); from far_start it fades the rest of the way, and past far_end
// only the ground's plain colours are worked out (the palette, its broad
// variation, roads, snow, wet ground, the shore and the water), with no
// texture reads, forest-floor patches, rock layers or road surface detail.
// By then the fog hides most of the colour (60% at 85 m, 77% at 100 m).
// 0 = off (?lodOff=terrain, ?lod=0).
uniform float far_detail = 0.0;
// Phase 6A (GRAPHICS_PHASE_6A_DYNAMIC_WEATHER.md): the weather (scripts/
// weather.gd). Wet ground in the rain: darker, glossier, puddles in the ruts
// and hollows of roads and bare earth, and drops splashing near the camera;
// low mist over low ground and in the forest. All 0 with no weather (the
// shader is then exactly as before).
global uniform float weather_wet;
global uniform float weather_rain;
global uniform float weather_mist;
global uniform float weather_mist_near;
global uniform vec4 weather_mist_color;
uniform float far_start = 85.0;
uniform float far_end = 100.0;
uniform vec3 cobble_a : source_color = vec3(0.50, 0.48, 0.44);
uniform vec3 cobble_b : source_color = vec3(0.45, 0.40, 0.33);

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

// Phase 5C.2: cobblestones. Irregular stones (a jittered cell pattern, so no
// grid): returns (distance to the stone's edge, a number for the stone, the
// way to its middle).
vec2 hash2(vec2 p) {
	return fract(sin(vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)))) * 43758.5453);
}

vec4 cobbles(vec2 x) {
	vec2 n = floor(x);
	vec2 f = fract(x);
	float d1 = 8.0;
	float d2 = 8.0;
	vec2 id = vec2(0.0);
	vec2 toc = vec2(0.0);
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = vec2(float(i), float(j));
			vec2 r = g + hash2(n + g) * 0.85 + 0.075 - f;
			float d = dot(r, r);
			if (d < d1) {
				d2 = d1;
				d1 = d;
				id = n + g;
				toc = r;
			} else if (d < d2) {
				d2 = d;
			}
		}
	}
	return vec4((sqrt(d2) - sqrt(d1)) * 0.5, hash(id + 3.7), toc);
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

// Phase 5E.1: the same, with the gradients of `p` given (dx, dy), so it can be
// read inside a branch.
vec3 layer_g(int i, vec2 p, float mixer, vec2 dx, vec2 dy) {
	vec2 uv1 = p / tile;
	vec2 q = vec2(p.x * 0.8 - p.y * 0.6, p.x * 0.6 + p.y * 0.8);
	vec2 uv2 = q / (tile * 2.7) + vec2(0.37, 0.71);
	vec2 qx = vec2(dx.x * 0.8 - dx.y * 0.6, dx.x * 0.6 + dx.y * 0.8) / (tile * 2.7);
	vec2 qy = vec2(dy.x * 0.8 - dy.y * 0.6, dy.x * 0.6 + dy.y * 0.8) / (tile * 2.7);
	vec3 a = textureGrad(ground, vec3(uv1, float(i)), dx / tile, dy / tile).rgb;
	vec3 b = textureGrad(ground, vec3(uv2, float(i)), qx, qy).rgb;
	return mix(a, b, mixer);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 p = world_pos.xz;
	float dist = length(world_pos - CAMERA_POSITION_WORLD);
	bool fast = fast_paths > 0.5;
	// Phase 5E.2: how far into the cheap far shading this pixel is.
	float far_w = (fast && far_detail > 0.5) ? smoothstep(far_start, far_end, dist) : 0.0;
	bool far_only = far_w >= 1.0;
	float broad = fbm(p * 0.035);
	float mid = fbm(p * 0.25);
	float fine = vnoise(p * 2.7);
	float edge = vnoise(p * 1.3) - 0.5;   // breaks up the tile-grid edges of the blend
	float mixer = far_only ? 0.5 : smoothstep(0.35, 0.65, fbm(p * 0.09 + 31.0));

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
	vec2 p_dx = dFdx(p);
	vec2 p_dy = dFdy(p);
	vec3 t_grass = vec3(0.5);   // (far: the textures' average)
	vec3 t_dirt = vec3(0.5);
	vec3 t_rock = vec3(0.5);
	if (!fast) {
		t_grass = layer(GRASS, p, mixer);
		t_dirt = layer(DIRT, p, 1.0 - mixer);
		t_rock = layer(ROCK, p * 0.8, mixer);
	} else if (!far_only) {
		t_grass = layer_g(GRASS, p, mixer, p_dx, p_dy);
		t_dirt = layer_g(DIRT, p, 1.0 - mixer, p_dx, p_dy);
		t_rock = layer_g(ROCK, p * 0.8, mixer, p_dx, p_dy);
	}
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
	// Phase 5E.1: the forest floor and sand only where they show.
	vec3 t_forest = vec3(0.5);
	vec3 t_sand = vec3(0.5);
	if (!far_only && (!fast || forest_w > 0.0)) {
		t_forest = fast ? layer_g(FOREST, p, mixer, p_dx, p_dy) : layer(FOREST, p, mixer);
	}
	if (!far_only && (!fast || sand_w > 0.0)) {
		t_sand = fast ? layer_g(SAND, p, mixer, p_dx, p_dy) : layer(SAND, p, mixer);
	}
	vec3 forest_col = forest * t_forest * 2.0;
	if (forest_floor > 0.5 && !far_only && (!fast || forest_w > 0.0)) {
		float f1 = vnoise(p * 0.21 + 33.0);
		float f2 = vnoise(p * 0.47 + 71.0);
		float f3 = vnoise(p * 1.1 + 5.0);
		// Needle litter: warm brown, fine grain.
		vec3 needles = vec3(0.36, 0.25, 0.14) * mix(0.85, 1.1, f3) * t_forest * 2.0;
		forest_col = mix(forest_col, needles, smoothstep(0.45, 0.68, f1) * 0.85);
		// Leaf litter: patchy, browner (and more of it, and oranger, in autumn).
		vec3 leaves = mix(vec3(0.38, 0.28, 0.15), vec3(0.55, 0.32, 0.12), autumn) * mix(0.85, 1.15, f3) * t_forest * 2.0;
		forest_col = mix(forest_col, leaves, smoothstep(0.55 - autumn * 0.15, 0.75 - autumn * 0.15, f2) * 0.85);
		// Moss: soft green cushions.
		vec3 moss = vec3(0.24, 0.33, 0.13) * mix(0.85, 1.12, f3) * t_grass * 2.0;
		forest_col = mix(forest_col, moss, smoothstep(0.55, 0.75, vnoise(p * 0.33 + 120.0)) * (1.0 - autumn * 0.4) * 0.85);
		// Patches of forest grass, and of bare damp soil.
		forest_col = mix(forest_col, grass * t_grass * 1.9, smoothstep(0.66, 0.85, vnoise(p * 0.15 + 9.0)) * 0.55);
		forest_col = mix(forest_col, dirt * 0.78 * t_dirt * 2.0, smoothstep(0.72, 0.88, vnoise(p * 0.4 + 44.0)) * 0.6);
	}
	col = mix(col, forest_col, forest_w);
	col = mix(col, sand * t_sand * 2.0, sand_w);
	vec3 rock_col = rock * t_rock * 2.0;
	float rock_edge = rock_w;
	if (rock_layers > 0.5 && !far_only) {
		// Bands follow the height (strata), bent a little by noise.
		float strata = world_pos.y * 1.7 + vnoise(p * 0.35) * 1.2;
		float band = fract(strata);
		rock_col *= mix(0.84, 1.05, smoothstep(0.05, 0.35, band));
		rock_col *= mix(vec3(0.95, 0.97, 1.02), vec3(1.06, 1.0, 0.9), step(0.5, fract(strata * 0.5 + 0.13)));
		rock_col *= mix(0.92, 1.06, vnoise(p * 0.9 + 17.0));
		// The edge: earth and grit before turf, not a sharp change.
		rock_edge = smoothstep(0.08, 0.9, rock_w + (h_rock - 0.5) * 0.3);
		rock_col = mix(dirt * t_dirt * 1.8, rock_col, smoothstep(0.15, 0.55, rock_w));
	}
	col = mix(col, rock_col, rock_edge);

	// Phase 5C.1: roads and trails. The edge is broken up by noise and by the
	// ground's own texture, so grass and forest floor creep in irregularly.
	// Roads: compacted, slightly darker dirt with a paler, worn crown, two
	// darker wheel ruts and small stones; trails: lighter, patchier earth that
	// the grass keeps reclaiming, the more so the less a trail is used.
	float road_w = 0.0;
	float rut = 0.0;
	float road_rough = 0.9;
	float pave = 0.0;
	vec2 cob_n = vec2(0.0);
	float spring = clamp(1.0 - summer - autumn - snow, 0.0, 1.0);
	if (roads > 0.5) {
		vec2 rm = texture(road_mask, p / island_size).rg;
		if (road_surface < 0.5) {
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
		} else if (rm.r > 0.004) {
			// Phase 5C.2: the road surfaces.
			float wear = rm.r;
			float is_road = step(0.02, rm.g);
			float ragged = (vnoise(p * 0.85 + 21.0) - 0.5) * mix(0.55, 0.4, is_road) + (vnoise(p * 2.9 + 5.0) - 0.5) * 0.25 + (h_grass - 0.5) * 0.6;
			road_w = smoothstep(0.3, 0.62, wear + ragged);
			road_w *= mix(smoothstep(0.25, 0.6, vnoise(p * 1.7 + 4.0) + wear * 0.55), 1.0, is_road);
			if (!far_only) {   // (Phase 5E.2: far away, only where the road is)
			// Earth that changes along the way: patches of darker and paler
			// dirt, and a slow change in tone from one stretch to the next.
			float along = vnoise(p * 0.07 + 13.0);
			float patch = vnoise(p * 0.45 + 2.0);
			vec3 earth = road_dirt * mix(0.9, 1.06, along) * mix(0.93, 1.05, patch) * mix(t_dirt, t_grass, 0.22) * 2.0;
			earth = mix(earth, col, 0.12 * (1.0 - smoothstep(0.6, 0.95, rm.g)));
			// The driving line: between the tracks the earth is packed hard,
			// paler and smoother; outside them it's looser, with gravel.
			float driven = smoothstep(0.36, 0.5, rm.g) * is_road;
			earth *= mix(1.0, 1.06, driven);
			// Cart tracks: two ruts a little in from each edge, varying in width
			// and in how plain they are; their bed is darker, compressed earth,
			// with a faint lighter rim where the earth was pushed up.
			float rut_w = 0.055 + 0.035 * vnoise(p * 0.13 + 8.0);
			float rut_at = abs(rm.g - 0.42 + (vnoise(p * 0.6) - 0.5) * 0.08);
			float rut_seen = is_road * mix(0.35, 1.0, vnoise(p * 0.09 + 3.0));
			rut = rut_seen * (1.0 - smoothstep(rut_w * 0.4, rut_w, rut_at));
			float rim = rut_seen * smoothstep(rut_w * 0.8, rut_w * 1.2, rut_at) * (1.0 - smoothstep(rut_w * 1.2, rut_w * 1.9, rut_at));
			earth *= (1.0 - rut * 0.12) * (1.0 + rim * 0.04);
			// Gravel and small stones, more at the sides than where wheels run.
			float loose = 1.0 - driven * 0.6 - rut * 0.8;
			float gravel = smoothstep(0.72, 0.9, vnoise(p * 9.0 + 1.0)) * loose;
			earth = mix(earth, earth * mix(0.82, 1.18, step(0.5, hash(floor(p * 9.0)))), gravel * 0.55);
			float stones = smoothstep(0.86, 0.94, vnoise(p * 4.3 + 9.0)) * mix(0.3, 0.8, is_road) * loose;
			earth = mix(earth, rock * t_rock * 1.5, stones * 0.5);
			earth = mix(earth * 1.05, earth, is_road);   // trails: paler, patchier
			// Phase 5C.4: trails through forest stand out a little from the dark
			// forest floor; low ground by the water turns to mud in places.
			earth *= mix(1.0, 1.14, forest_w * (1.0 - is_road) * roadside);
			float low = roadside * smoothstep(0.5, 0.08, world_pos.y) * smoothstep(-0.4, 0.0, world_pos.y);
			float low_mud = low * smoothstep(0.45, 0.72, vnoise(p * 0.5 + 60.0) + rut * 0.2);
			earth = mix(earth, earth * vec3(0.68, 0.62, 0.55), low_mud * 0.85);
			// Seasons: spring mud in patches and in the ruts, damp earth; dry,
			// dusty roads in summer; fallen leaves at the sides in autumn.
			float mud = spring * smoothstep(0.66, 0.86, vnoise(p * 0.45 + 40.0) + rut * 0.3);
			earth *= mix(1.0, 0.95, spring);
			earth = mix(earth, earth * vec3(0.7, 0.64, 0.56), mud);   // dark, brown mud
			earth = mix(earth, earth * vec3(1.06, 1.05, 1.02), summer * 0.6);
			float leaves = autumn * smoothstep(0.74, 0.9, vnoise(p * 3.1 + 70.0)) * (1.0 - driven * 0.7);
			earth = mix(earth, mix(vec3(0.55, 0.28, 0.10), vec3(0.62, 0.45, 0.16), hash(floor(p * 3.1))), leaves * 0.7);
			road_rough = mix(0.92 - driven * 0.05 - rut * 0.1, 0.62, max(mud, low_mud));
			// Phase 5C.4: the ground beside the way: trampled and uneven, grass a
			// little paler where people step off the road, the same mud on low
			// ground by the water, and leaf litter gathered there in autumn.
			if (roadside > 0.5) {
				float side = smoothstep(0.01, 0.22, rm.r) * (1.0 - road_w);
				col *= mix(1.0, mix(0.88, 1.03, vnoise(p * 1.3 + 50.0)), side * 0.8);
				col = mix(col, col * vec3(1.05, 1.01, 0.88), side * 0.3);
				col = mix(col, col * vec3(0.7, 0.64, 0.56), side * low_mud * 0.7);
				float litter = autumn * side * smoothstep(0.66, 0.86, vnoise(p * 2.6 + 90.0));
				col = mix(col, mix(vec3(0.52, 0.27, 0.10), vec3(0.6, 0.43, 0.15), hash(floor(p * 2.6))), litter * 0.75);
			}
			// Cobbles: where the roads are paved, on the road itself; their
			// edge breaks up into dirt with stones missing.
			if (is_road > 0.5) {
				for (int k = 0; k < 16; k++) {
					vec3 q = paved[k];
					float dq = length(p - q.xy) + (vnoise(p * 0.6 + float(k)) - 0.5) * 3.0;
					pave = max(pave, 1.0 - smoothstep(q.z * 0.55, q.z, dq));
				}
				pave *= smoothstep(0.55, 0.85, wear);
			}
			if (pave > 0.001) {
				vec4 cb = cobbles(p / 0.19);
				float present = step(0.08 + (1.0 - pave) * 0.9, hash(floor(p / 0.19) + 1.3) * 0.92 + 0.08);
				float stone_id = cb.y;
				vec3 stone = mix(cobble_a, cobble_b, stone_id) * mix(0.88, 1.06, fract(stone_id * 7.13)) * mix(vec3(1.0), t_rock * 2.0, 0.35);
				stone = mix(stone, earth, 0.15);   // dust and earth worked into the stones
				// Domed stones: lit a little more in the middle, darker to the edge.
				float dome = 1.0 - smoothstep(0.0, 0.42, length(cb.zw));
				stone *= mix(0.9, 1.05, dome);
				stone = mix(stone, stone * vec3(0.92, 1.0, 0.88), spring * 0.3);   // a little damp moss in spring
				float gap = 1.0 - smoothstep(0.01, 0.045, cb.x);
				vec3 joint = road_dirt * 0.72;
				vec3 cobble_col = mix(stone, joint, gap);
				cobble_col = mix(earth, cobble_col, present);
				earth = mix(earth, cobble_col, pave);
				cob_n = -cb.zw * 0.45 * pave * present * (1.0 - gap) * (1.0 - smoothstep(15.0, 45.0, length(world_pos - CAMERA_POSITION_WORLD)));
				road_rough = mix(road_rough, mix(0.7, 0.95, gap), pave * present);
			}
			col = mix(col, earth, road_w);
			}
		}
	}

	// The detail fades a little far from the camera (no shimmer, no visible repeat).
	float keep = detail * mix(1.0, 0.55, smoothstep(25.0, 90.0, dist)) * (1.0 - far_w);
	vec3 plain = mix(mix(mix(grass * (1.0 - dirt_w) + dirt * dirt_w, forest, forest_w), sand, sand_w), rock, rock_w);
	plain = mix(plain, road_dirt * mix(0.88, 1.06, mid), road_w);
	col = mix(plain, col, keep);

	// Winter: snow settles on flat ground above the waterline, over the detail.
	float flat_ground = smoothstep(0.55, 0.85, world_normal.y);
	float snow_w = snow * flat_ground * smoothstep(-0.2, 0.3, world_pos.y) * (0.82 + 0.18 * fine);
	snow_w *= 1.0 - road_w * (road_surface > 0.5 ? 0.3 + 0.5 * rut : 0.25 + 0.35 * rut);   // trodden roads: thinner snow, ruts showing
	col = mix(col, vec3(0.74, 0.78, 0.85) * (0.9 + 0.12 * mid), snow_w);
	// Phase 5C.2: in winter the cart tracks show as two lines of grey slush.
	col = mix(col, col * vec3(0.82, 0.84, 0.88), snow * rut * road_w * road_surface * 0.6);

	// Darker, wet ground at and below the waterline.
	float wet = smoothstep(0.35, -0.15, world_pos.y);
	col *= mix(1.0, 0.72, wet);

	// Phase 5B.2: the swash. Each stretch of shore has its own rhythm (about
	// every 6 s); the last wave's reach is ragged, and what it wetted dries
	// over a couple of seconds. None in winter (the water is frozen).
	float swash = 0.0;
	// (Phase 5E.1: the wave never reaches above 0.2 m or wets below -0.3 m.)
	if (shore > 0.5 && (!fast || (world_pos.y < 0.2 && world_pos.y > -0.3))) {
		float along = vnoise(p * 0.3 + 11.0);
		float cycle = fract(TIME * 0.16 + along * 2.0);
		float reach = 0.03 + 0.09 * smoothstep(0.0, 0.35, cycle) + (vnoise(p * 2.3 + 3.0) - 0.5) * 0.035;
		float fresh = 1.0 - smoothstep(0.35, 1.0, cycle) * 0.7;   // drying after the wave
		swash = (1.0 - smoothstep(reach - 0.02, reach + 0.05, world_pos.y)) * smoothstep(-0.3, -0.02, world_pos.y);
		swash *= fresh * (1.0 - snow) * (1.0 - smoothstep(40.0, 120.0, dist));
		col *= mix(1.0, 0.86, swash);
	}

	// Phase 6A: rain. Not under snow, and the sea floor is wet already.
	float puddle = 0.0;
	float rain_wet = weather_wet * (1.0 - snow_w) * (1.0 - wet);
	if (rain_wet > 0.0) {
		col *= mix(1.0, 0.78, rain_wet);
		// Puddles: in the ruts and hollows of roads and trails, and of bare
		// earth, where the ground is flat; they fill as it gets wetter.
		float hollow = smoothstep(0.6, 0.8, vnoise(p * 0.42 + 300.0) + rut * 0.5);
		float muddy = clamp(road_w * (0.6 + rut) + dirt_w * 0.8, 0.0, 1.0);
		puddle = hollow * muddy * smoothstep(0.88, 0.97, world_normal.y) * smoothstep(0.45, 1.0, rain_wet);
		col = mix(col, col * 0.5 + vec3(0.02, 0.025, 0.03), puddle * 0.85);
		// Drops splashing: a small ring of spray where each lands, near the camera.
		if (weather_rain > 0.0 && dist < 28.0) {
			vec2 cell = floor(p / 0.5);
			vec2 f = fract(p / 0.5);
			float r0 = hash(cell + 11.0);
			vec2 at = vec2(hash(cell + 1.7), hash(cell + 3.1)) * 0.6 + 0.2;
			float ph = fract(TIME * 1.7 + r0 * 7.0);
			float ring = 1.0 - smoothstep(0.0, 0.05, abs(length(f - at) - ph * 0.32));
			float shown = step(r0, weather_rain * 0.8) * (1.0 - ph) * smoothstep(0.75, 0.9, world_normal.y) * (1.0 - smoothstep(16.0, 28.0, dist));
			col = mix(col, col * 1.4 + vec3(0.05), ring * shown * 0.6);
		}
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
		// (Phase 5E.1: none outside 0.05–1.3 m deep or beyond 30 m.)
		if (!fast || (uw_depth > 0.05 && uw_depth < 1.3 && dist < 30.0)) {
		vec2 cq = p * 2.4;
		float ca = vnoise(cq + vec2(TIME * 0.42, TIME * 0.23));
		float cb = vnoise(cq * 1.31 + vec2(-TIME * 0.31, TIME * 0.36) + 7.3);
		float caustic = smoothstep(0.94, 1.0, 1.0 - abs(ca - cb));
		caustic *= smoothstep(0.05, 0.3, uw_depth) * (1.0 - smoothstep(0.5, 1.3, uw_depth));
		caustic *= (1.0 - smoothstep(12.0, 30.0, dist)) * (0.6 + 0.4 * vnoise(p * 0.3 + TIME * 0.05));
		col *= 1.0 + caustic * 0.22;
		}
	}

	// Relief from the dominant ground type's normal map, in world space.
	int top = GRASS;
	float best = (1.0 - forest_w) * (1.0 - sand_w) * (1.0 - rock_w);
	if (forest_w * (1.0 - sand_w) * (1.0 - rock_w) > best) { top = FOREST; best = forest_w * (1.0 - sand_w) * (1.0 - rock_w); }
	if (sand_w * (1.0 - rock_w) > best) { top = SAND; best = sand_w * (1.0 - rock_w); }
	if (rock_w > best) { top = ROCK; }
	if (road_w > 0.5) { top = DIRT; }
	float strength = relief * (1.0 - snow_w) * mix(1.0, 0.0, smoothstep(30.0, 80.0, dist)) * (1.0 - smoothstep(0.3, 2.0, uw_depth));
	vec3 nt = vec3(0.0);
	if (!fast) {
		nt = texture(ground_normal, vec3(p / tile, float(top))).rgb * 2.0 - 1.0;
	} else if (strength > 0.0) {
		// Phase 5E.1: no relief left to show past 80 m, under deep snow or water.
		nt = textureGrad(ground_normal, vec3(p / tile, float(top)), p_dx / tile, p_dy / tile).rgb * 2.0 - 1.0;
	}
	strength *= 1.0 - puddle;   // Phase 6A: standing water is smooth
	vec3 n_world = normalize(world_normal + vec3(nt.x, 0.0, -nt.y) * strength + vec3(cob_n.x, 0.0, cob_n.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}

	// Phase 6A: low mist, in low ground by the water and in the forest, past
	// what the camera looks at; it blends towards the fog's own colour, as fog
	// does, after the lighting (so it is as bright by day and dark by night).
	float mist = 0.0;
	if (weather_mist > 0.0) {
		float low = max(1.0 - smoothstep(0.4, 4.5, world_pos.y), forest_w * 0.6);
		mist = weather_mist * low * smoothstep(weather_mist_near, weather_mist_near + 30.0, dist)
			* mix(0.7, 1.0, vnoise(p * 0.05 + TIME * 0.02)) * 0.75;
		EMISSION = weather_mist_color.rgb * mist;
	}
	ALBEDO = col * (1.0 - mist);
	float r_type = mix(mix(mix(mix(0.92, 0.95, forest_w), 0.88, sand_w), 0.82, rock_w), road_surface > 0.5 ? road_rough : 0.9 - rut * 0.08, road_w);
	ROUGHNESS = mix(mix(r_type + (0.5 - dot(col, vec3(0.33))) * 0.1, 0.55, wet), 0.32, swash);
	ROUGHNESS = mix(mix(ROUGHNESS, ROUGHNESS * 0.62, rain_wet), 0.08, puddle);   // Phase 6A
	SPECULAR = 0.25;
}
