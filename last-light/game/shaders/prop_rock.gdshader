// Phase 5D.1 (GRAPHICS_PHASE_5D1_ROCKS_CLIFFS.md): the rocks of scripts/rock_meshes.gd
// (scattered stones, boulders, formations and layered outcrops). One material
// for all of them, the shared rock texture (models/nature/rock.png).
// Per vertex: UV = box-projected texture coordinates, COLOR = a slight tint,
// UV2.x = layered stone (outcrops: darker bands, warmer and cooler layers).
// Per instance: INSTANCE_CUSTOM = (shade, winter, moss, lichen).
//  - Weathering: darker in crevices low down, paler on the upper faces.
//  - Cracks: thin dark lines from noise.
//  - Moss on the upward faces where the instance says (forest, shade), lichen
//    spots on open ground.
//  - Winter: snow settles on the upward faces.
shader_type spatial;

// Phase 6A (GRAPHICS_PHASE_6A_DYNAMIC_WEATHER.md): how wet things are in the
// rain (0 = dry, as before).
global uniform float weather_wet;

uniform sampler2D albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 stone : source_color = vec3(0.56, 0.55, 0.52);
uniform vec3 moss_col : source_color = vec3(0.28, 0.36, 0.17);
uniform vec3 lichen_col : source_color = vec3(0.62, 0.62, 0.48);
uniform vec3 snow_col : source_color = vec3(0.86, 0.89, 0.94);

varying vec4 custom;
varying vec3 tint;
varying vec3 obj_pos;
varying vec3 world_n;
varying float layered;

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
	// Shared scatter batches: this vertex's kind is UV2.y / 8, the instance's is the
	// instance colour's alpha (COLOR.a); other kinds' vertices are dropped.
	float vslot = floor(UV2.y / 8.0 + 0.5);
	if (vslot > 0.5 && abs(vslot - COLOR.a) > 0.5) {
		VERTEX = vec3(0.0);
	}
	custom = INSTANCE_CUSTOM;
	tint = COLOR.rgb;
	obj_pos = VERTEX;
	layered = UV2.x;
	world_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 tex = texture(albedo, UV).rgb;
	float lum = dot(tex, vec3(0.333));
	// The texture's grain on the game's stone colour (as the terrain does).
	vec3 col = stone * tint * mix(0.75, 1.25, lum);
	vec2 q = obj_pos.xz * 3.0 + obj_pos.y * 2.0;
	// Weathering: paler upper faces, darker low down and in crevices.
	float up = clamp(world_n.y, 0.0, 1.0);
	col *= mix(0.82, 1.06, up) * mix(0.85, 1.0, smoothstep(-0.1, 0.5, obj_pos.y));
	col *= mix(0.9, 1.08, vnoise(q * 0.7));
	// Cracks.
	// Cracks: thin, broken, only here and there.
	float crack = 1.0 - smoothstep(0.0, 0.012, abs(vnoise(q * 1.9 + 5.0) - 0.5));
	crack *= smoothstep(0.55, 0.75, vnoise(q * 0.45 + 11.0));
	col *= 1.0 - crack * 0.3;
	// Layered stone: bands up the outcrop, warmer and cooler.
	if (layered > 0.5) {
		float band = fract(obj_pos.y * 2.6 + vnoise(obj_pos.xz * 0.8) * 0.6);
		col *= mix(0.86, 1.06, smoothstep(0.1, 0.4, band)) * mix(vec3(1.0), vec3(1.05, 1.0, 0.9), step(0.5, fract(obj_pos.y * 1.3)));
	}
	// Moss on the upward faces (forest, shade), lichen spots in the open.
	float m = custom.z * smoothstep(0.25, 0.75, up + (vnoise(q * 0.9 + 3.0) - 0.5) * 0.6);
	col = mix(col, moss_col * mix(0.8, 1.15, vnoise(q * 2.1)), m);
	float li = custom.w * smoothstep(0.78, 0.9, vnoise(q * 2.4 + 9.0));
	col = mix(col, lichen_col, li * 0.6);
	// Per-rock shade (as props).
	float shade = custom.x;
	col = shade > 0.0 ? col + (vec3(1.0) - col) * shade : col * (1.0 + shade);
	// Autumn (custom.y = -1, phase 5D.3): fallen leaves gathered on the upward
	// faces and in the hollows.
	vec2 lq = obj_pos.xz * 9.0;
	float leaves = step(custom.y, -0.5) * smoothstep(0.55, 0.8, up)
		* smoothstep(0.72, 0.86, vnoise(lq + 30.0)) * smoothstep(0.35, 0.6, vnoise(obj_pos.xz * 1.5 + 7.0));
	col = mix(col, mix(vec3(0.5, 0.26, 0.1), vec3(0.6, 0.42, 0.15), vnoise(lq * 0.7)), leaves * 0.65);
	// Winter: snow on the upward faces.
	float snow = max(custom.y, 0.0) * max(smoothstep(0.15, 0.55, up + (vnoise(q * 1.3) - 0.5) * 0.3), 0.3);
	col = mix(col, snow_col, snow);
	ALBEDO = col;
	ROUGHNESS = mix(0.9, 0.96, m);
	// Phase 6A: wet in the rain, a little darker and glossier.
	ALBEDO *= 1.0 - 0.18 * weather_wet;
	ROUGHNESS = mix(ROUGHNESS, ROUGHNESS * 0.55, weather_wet);
}
