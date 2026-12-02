// Phase 5D.3 (GRAPHICS_PHASE_5D3_ENVIRONMENTAL_PROPS.md): the abandoned wooden
// props (scripts/env_meshes.gd). The same as prop_rigid.gdshader (part colours,
// frost in winter, per-prop shade, scatter-batch slots), with wood grain on the
// wooden parts (UV2.y part = -0.5): the plank band of the village kit's wood
// trim texture (Quaternius Medieval Village MegaKit, CC0; layer 0 of
// models/village/village_textures.png), projected along the part's faces in
// object space. The texture's light and dark grain is laid over the part's own
// weathered colour, so the props keep their greys and browns.
shader_type spatial;

#include "res://shaders/props.gdshaderinc"

// Phase 6A (GRAPHICS_PHASE_6A_DYNAMIC_WEATHER.md): how wet things are in the
// rain (0 = dry, as before).
global uniform float weather_wet;

uniform sampler2DArray wood_tex : source_color, filter_linear_mipmap, repeat_enable;

varying vec3 part_color;
varying vec3 obj_pos;
varying vec3 obj_n;
varying float grain;

void vertex() {
	float vslot = prop_slot(UV2.y);
	float part = UV2.y - 8.0 * vslot;
	if (prop_hidden(part, INSTANCE_CUSTOM) || prop_other_slot(vslot, INSTANCE_CUSTOM)) {
		VERTEX = vec3(0.0);
	}
	grain = (part < -0.25 && part > -0.75) ? 1.0 : 0.0;
	part_color = prop_color(vec3(UV.x, UV.y, UV2.x), grain > 0.5 ? 0.0 : part, COLOR, INSTANCE_CUSTOM);
	obj_pos = VERTEX;
	obj_n = NORMAL;
}

void fragment() {
	vec3 col = part_color;
	if (grain > 0.5) {
		// Box projection, grain along the longest run of each face.
		vec3 a = abs(obj_n);
		vec2 q;
		if (a.y >= a.x && a.y >= a.z) {
			q = obj_pos.xz;
		} else if (a.x >= a.z) {
			q = obj_pos.zy;
		} else {
			q = obj_pos.xy;
		}
		// The plank band is the top quarter of the trim texture.
		vec2 uv = vec2(q.x * 0.9, fract(q.y * 2.2) * 0.26 + 0.01);
		vec3 t = texture(wood_tex, vec3(uv, 0.0)).rgb;
		float lum = dot(t, vec3(0.333));
		// Grain and a little of the texture's own colour over the weathered tone.
		col *= mix(0.66, 1.22, smoothstep(0.12, 0.5, lum));
		col = mix(col, col * (t / max(lum, 0.05)), 0.1);
		col = mix(col, vec3(dot(col, vec3(0.333))), 0.25);   // weathered: a little greyer
	}
	ALBEDO = col;
	ROUGHNESS = 0.92;
	// Phase 6A: wet in the rain, a little darker and glossier.
	ALBEDO *= 1.0 - 0.18 * weather_wet;
	ROUGHNESS = mix(ROUGHNESS, ROUGHNESS * 0.55, weather_wet);
}
