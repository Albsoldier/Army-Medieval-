// A character built into one textured, skinned surface by
// tools/build_player_model.gd (phase 4C, GRAPHICS_PLAYER_REFINEMENT.md), with
// its appearance chosen per character by instance uniforms, so that many
// characters can share this one material (and one mesh) and still look
// different: hood up or down, skin tone, outfit, worn armour and backpack.
//
// UV is the texture atlas. UV2.x is the part a vertex belongs to, plus a
// lateral coordinate in its fraction (part + 0.05 + 0.9 * across); UV2.y is a
// height along the part (armour plates). Parts:
//   0 clothing, 1 skin, 2 the hood over the head (hood up only), 3 the hood
//   folded down (hood down only), 4 armour shell, 5 backpack, 6 beard, 7 long
//   hair, 8 cropped hair (PE1 step 2: hairstyle, beard and helmets; by default
//   drawn as before: long hair with the hood down, cropped under the hood up).
// Soldiers built with this shader use parts 0-5 only and never set the PE1
// uniforms: they look exactly as before.
// A hidden part's vertices are collapsed to one point: its triangles have no
// area and draw nothing, at no cost beyond the vertex itself.
//
// Lighting matches the StandardMaterial3D this replaces, with the finish
// character_model.gd's _enhance() gave it (specular 0.35, roughness x0.85,
// soft rim light; stronger rim on skin).
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_disable;
// The alternative outfit: the clothing half of the atlas (x < 0.5), recoloured.
uniform sampler2D outfit_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_disable;
// Roughness in G, metal in B.
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap, repeat_disable;

instance uniform float hood_up = 1.0;
instance uniform float armour_on = 0.0;
instance uniform float backpack_on = 1.0;
instance uniform float outfit = 0.0;  // 0: the original (green), 1: outfit_tex (beige and brown)
// Multiplies skin albedo (linear). It keeps the texture's own shading, pores
// and blush, unlike painting over it; 1 is the texture as made.
instance uniform vec3 skin_gain = vec3(1.0);
instance uniform vec4 armour_color : source_color = vec4(0.49, 0.505, 0.525, 1.0);
instance uniform vec4 armour_trim : source_color = vec4(0.365, 0.38, 0.4, 1.0);
instance uniform float armour_metal = 0.75;  // 0 for hide
// PE1 step 2 (PE1_STEP2_CHARACTER_CUSTOMIZATION_REPORT.md), all off by default:
// head: hair + 3 * beard + 6 * helmet, where hair is 0 long, 1 cropped, 2 none;
// beard 1 on, 0 off; helmet 0 none, 1 open, 2 closed (character_appearance.gd).
instance uniform float head = 3.0;
// armour_style: 0 plates (as before), 1 mail, 2 leather, 3 quilted gambeson.
instance uniform float armour_style = 0.0;
// A tabard over the armour, front and back: rgb, and a = 1 to show it.
instance uniform vec4 tabard : source_color = vec4(0.5, 0.1, 0.1, 0.0);
// The green cloth of the original outfit dyed: rgb, and a = 1 to dye.
instance uniform vec4 cloth_dye : source_color = vec4(0.4, 0.4, 0.4, 0.0);
// Hair and beard colour: rgb, and a = 1 to recolour (the kit's brown otherwise).
instance uniform vec4 hair_tint : source_color = vec4(0.3, 0.2, 0.12, 0.0);

varying float v_skin;
varying float v_armour;
varying vec2 v_plate;  // (across, height) on the armour
varying float v_hair;  // beard and hair

void vertex() {
	float part = floor(UV2.x);
	float hide = 0.0;
	if (part == 2.0) {
		hide = 1.0 - hood_up;
	} else if (part == 3.0) {
		hide = hood_up;
	} else if (part == 4.0) {
		hide = 1.0 - armour_on;
	} else if (part == 5.0) {
		hide = 1.0 - backpack_on;
	} else if (part >= 6.0) {
		float hair = mod(head, 3.0);
		float beard = mod(floor(head / 3.0), 2.0);
		float helmet = floor(head / 6.0);
		float hooded = hood_up * (helmet < 0.5 ? 1.0 : 0.0);
		if (part == 6.0) {
			hide = (beard > 0.5 && helmet < 1.5) ? 0.0 : 1.0;
		} else if (part == 7.0) {
			hide = (hair < 0.5 && hooded < 0.5 && helmet < 0.5) ? 0.0 : 1.0;
		} else {
			// cropped: under the hood (no bare scalp at the brow), under an open helmet
			// (unless bald), or chosen with no headgear
			bool show = hooded > 0.5 || (helmet > 0.5 && helmet < 1.5 && hair < 1.5) || (helmet < 0.5 && hooded < 0.5 && hair > 0.5 && hair < 1.5);
			hide = show ? 0.0 : 1.0;
		}
	}
	if (part == 2.0 && floor(head / 6.0) > 0.5) {
		hide = 1.0;   // (a helmet, not the hood)
	}
	if (part == 3.0 && floor(head / 6.0) > 0.5) {
		hide = 0.0;   // (the hood stays folded at the shoulders under a helmet)
	}
	if (hide > 0.5) {
		VERTEX = vec3(0.0);
	}
	v_skin = part == 1.0 ? 1.0 : 0.0;
	v_armour = part == 4.0 ? 1.0 : 0.0;
	v_hair = part >= 6.0 ? 1.0 : 0.0;
	v_plate = vec2((fract(UV2.x) - 0.05) / 0.9, UV2.y);
}

void fragment() {
	// The second outfit (GRAPHICS_PLAYER_OUTFITS.md) replaces the clothing half
	// of the atlas. `outfit` is the same over the whole character, so this
	// branch is uniform: mipmaps stay right, and the original outfit doesn't
	// pay for the second texture. The result is as before: the alternative
	// texture where UV.x < 0.5 (clothing), the atlas elsewhere (skin, hair, eyes).
	vec3 col = texture(albedo_tex, UV).rgb;
	if (outfit > 0.5) {
		vec3 alt = texture(outfit_tex, vec2(UV.x * 2.0, UV.y)).rgb;
		col = mix(col, alt, step(UV.x, 0.5));
	}
	// PE1: the original outfit's green cloth dyed (only its green: leather, metal and
	// skin keep their colours), keeping the cloth's own light and shade.
	if (cloth_dye.a > 0.5 && outfit < 0.5 && UV.x < 0.5) {
		float green = smoothstep(0.02, 0.08, col.g - max(col.r, col.b));
		float lum = dot(col, vec3(0.3, 0.59, 0.11));
		vec3 dyed = cloth_dye.rgb * (lum / 0.28);
		col = mix(col, clamp(dyed, 0.0, 1.0), green);
	}
	// PE1: hair and beard recoloured the same way.
	if (hair_tint.a > 0.5 && v_hair > 0.5) {
		float lum = dot(col, vec3(0.3, 0.59, 0.11));
		col = clamp(hair_tint.rgb * (lum / 0.22), 0.0, 1.0);
	}
	vec3 orm = texture(orm_tex, UV).rgb;
	vec3 nrm = texture(normal_tex, UV).rgb;
	float rough = orm.g * 0.85;
	float metal = orm.b;
	// Lighter tones scale highlights up too: those are scaled back as a whole
	// (keeping their hue) rather than clipped per channel, which turns them white.
	vec3 toned = col * skin_gain;
	toned *= min(1.0, 0.75 / max(max(toned.r, toned.g), max(toned.b, 0.001)));
	col = mix(col, toned, v_skin);

	// Armour: horizontal plates (lames) with dark seams, a raised centre
	// ridge, and a trim band at the neck and waist; smooth metal (or hide).
	float a = v_armour;
	float lame = fract(v_plate.y * 5.0);
	float seam = smoothstep(0.0, 0.07, lame) * smoothstep(1.0, 0.9, lame);
	float ridge = 1.0 - smoothstep(0.0, 0.05, abs(v_plate.x - 0.5));
	float trim = 1.0 - smoothstep(0.06, 0.1, min(v_plate.y, 1.0 - v_plate.y));
	vec3 plate = armour_color.rgb * mix(0.55, 1.0, seam) * (1.0 + 0.25 * ridge);
	float a_rough = mix(0.8, 0.32, armour_metal);
	float a_metal = armour_style > 1.5 ? 0.0 : armour_metal;
	// PE1: other styles of armour on the same shell.
	if (armour_style > 0.5 && armour_style < 1.5) {
		// mail: rows of small rings
		vec2 r = vec2(v_plate.x * 42.0, v_plate.y * 34.0);
		r.x += 0.5 * mod(floor(r.y), 2.0);
		float ring = length(fract(r) - 0.5);
		float link = smoothstep(0.18, 0.26, ring) * (1.0 - smoothstep(0.38, 0.48, ring));
		plate = armour_color.rgb * mix(0.35, 1.05, link);
		a_rough = 0.45;
	} else if (armour_style > 1.5 && armour_style < 2.5) {
		// leather: a few stitched panels, a little shine
		float panel = fract(v_plate.y * 3.0);
		float stitch = 1.0 - smoothstep(0.0, 0.04, min(panel, 1.0 - panel));
		float side = 1.0 - smoothstep(0.0, 0.03, abs(v_plate.x - 0.5));
		plate = armour_color.rgb * (1.0 - 0.35 * max(stitch, side));
		a_rough = 0.7;
	} else if (armour_style > 2.5) {
		// quilted gambeson: diamond stitching
		vec2 q = vec2(v_plate.x * 9.0 + v_plate.y * 9.0, v_plate.x * 9.0 - v_plate.y * 9.0);
		vec2 d = abs(fract(q) - 0.5);
		float quilt = smoothstep(0.42, 0.5, max(d.x, d.y));
		plate = armour_color.rgb * mix(1.0, 0.68, quilt) * (0.92 + 0.08 * (1.0 - length(fract(q) - 0.5)));
		a_rough = 0.88;
	}
	plate = mix(plate, armour_trim.rgb, trim);
	// PE1: a tabard (surcoat) down the middle, front and back, in heraldic colour.
	if (tabard.a > 0.5) {
		float width = abs(v_plate.x - 0.5);
		float body = 1.0 - smoothstep(0.17, 0.19, width);
		float edge = smoothstep(0.14, 0.15, width) * body;
		vec3 cloth = mix(tabard.rgb, armour_trim.rgb, edge);
		plate = mix(plate, cloth, body);
		a_rough = mix(a_rough, 0.85, body);
		a_metal = mix(a_metal, 0.0, body);
	}
	col = mix(col, plate, a);
	metal = mix(metal, a_metal, a);
	rough = mix(rough, a_rough, a);
	nrm = mix(nrm, vec3(0.5, 0.5, 1.0), a);

	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = mix(0.35, 0.45, v_skin);
	NORMAL_MAP = nrm;
	RIM = mix(0.18, 0.32, v_skin) * (1.0 - a * armour_metal);
	RIM_TINT = mix(0.6, 0.85, v_skin);
}
