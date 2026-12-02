// Phase 5E.2 (GRAPHICS_PHASE_5E2_LOD_DISTANCE_OPTIMIZATION.md): the far tree and
// bush models (past NATURE_NEAR, 40 m) as one surface each, instead of two
// (bark and leaves, or leaves and flowers): one draw call per far kind per
// chunk. It draws each part exactly as its own material did:
//
//  - bark: as prop_tex_rigid.gdshader, lit by Godot's default lighting (the
//    Burley diffuse and Schlick-GGX specular of the Compatibility renderer,
//    copied below, as the bark had no light() of its own);
//  - leaves, needles and flowers: as prop_tex_leaves.gdshader (sway, bare
//    branches, hidden flowers, rim, soft shadows on leaves, alpha cut-out).
//
// The textures are one texture array (world.gd _far_texture_array): bark,
// pine needles, leaves and flowers at 256 px, each from its own mipmaps, so a
// far tree samples the same texels as before.
//
// Per vertex: UV = texture coordinates; UV2.x = part + 4 * texture layer
// (part: 0 = bark, 1 = leaves, -1 = flowers); UV2.y = bark shading or leaf
// sway. Per instance: as props.gdshaderinc.
shader_type spatial;
render_mode cull_disabled;

#include "res://shaders/props.gdshaderinc"

// Phase 6A (GRAPHICS_PHASE_6A_DYNAMIC_WEATHER.md): the weather's wind (1 = as
// before) and lean, and how wet things are (0 = dry, as before).
global uniform float weather_wind;
global uniform float weather_lean;
global uniform vec2 weather_wind_dir;
global uniform float weather_wet;

uniform sampler2DArray albedo : filter_linear_mipmap, repeat_enable;
uniform float alpha_cut = 0.35;
const float SHADOW_ON_LEAVES = 0.35;

varying vec4 tint;
varying vec4 custom;
varying flat float part;
varying flat float layer;
varying flat float rigid;
varying float shading;

void vertex() {
	layer = floor((UV2.x + 1.5) / 4.0);
	part = UV2.x - 4.0 * layer;
	rigid = abs(part) < 0.5 ? 1.0 : 0.0;
	shading = UV2.y;
	if (rigid < 0.5) {
		if (prop_hidden(part, INSTANCE_CUSTOM)) {
			VERTEX = vec3(0.0);
		}
		vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		float phase = world.x * 0.35 + world.z * 0.27;
		vec3 wind = vec3(sin(TIME * 1.3 + phase), 0.0, cos(TIME * 1.1 + phase * 1.3)) * UV2.y * weather_wind + vec3(weather_wind_dir.x, 0.0, weather_wind_dir.y) * UV2.y * weather_lean;
		VERTEX += (inverse(MODEL_MATRIX) * vec4(wind, 0.0)).xyz;
		shading = 1.0;
	}
	tint = COLOR;
	custom = INSTANCE_CUSTOM;
}

void fragment() {
	vec4 t = texture(albedo, vec3(UV, layer));
	if (rigid > 0.5) {
		ALBEDO = prop_color(t.rgb * shading, 0.0, tint, custom);
		ROUGHNESS = 0.95;
		ALPHA = 1.0;
	} else {
		float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
		ALBEDO = prop_color(t.rgb, part, tint, custom) * (0.92 + rim * 0.25);
		ALPHA = t.a;
		ROUGHNESS = 0.9;
		SPECULAR = 0.15;
	}
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
	// Phase 6A: wet in the rain, a little darker and glossier.
	ALBEDO *= 1.0 - 0.18 * weather_wet;
	ROUGHNESS = mix(ROUGHNESS, ROUGHNESS * 0.55, weather_wet);
}

float schlick_fresnel(float u) {
	float m = 1.0 - u;
	float m2 = m * m;
	return m2 * m2 * m;
}

void light() {
	if (rigid < 0.5) {
		// The leaves' own lighting (prop_tex_leaves.gdshader).
		float shadow = LIGHT_IS_DIRECTIONAL ? mix(1.0, ATTENUATION, SHADOW_ON_LEAVES) : ATTENUATION;
		DIFFUSE_LIGHT += clamp(dot(NORMAL, LIGHT), 0.0, 1.0) * shadow * LIGHT_COLOR / PI;
	} else {
		// The bark: Godot 4.4's default light_compute in the Compatibility
		// renderer (Burley diffuse, Schlick-GGX specular), for specular 0.5,
		// metallic 0.
		float NdotL = min(dot(NORMAL, LIGHT), 1.0);
		float cNdotL = max(NdotL, 0.0);
		float cNdotV = max(dot(NORMAL, VIEW), 1e-4);
		vec3 H = normalize(VIEW + LIGHT);
		float cNdotH = clamp(dot(NORMAL, H), 0.0, 1.0);
		float cLdotH = clamp(dot(LIGHT, H), 0.0, 1.0);
		float FD90_minus_1 = 2.0 * cLdotH * cLdotH * ROUGHNESS - 0.5;
		float FdV = 1.0 + FD90_minus_1 * schlick_fresnel(cNdotV);
		float FdL = 1.0 + FD90_minus_1 * schlick_fresnel(cNdotL);
		DIFFUSE_LIGHT += LIGHT_COLOR * ((1.0 / PI) * FdV * FdL * cNdotL) * ATTENUATION;
		float alpha_ggx = ROUGHNESS * ROUGHNESS;
		float a = cNdotH * alpha_ggx;
		float k = alpha_ggx / (1.0 - cNdotH * cNdotH + a * a);
		float D = k * k * (1.0 / PI);
		float G = 0.5 / mix(2.0 * cNdotL * cNdotV, cNdotL + cNdotV, alpha_ggx);
		float f0 = 0.16 * 0.5 * 0.5;
		float f90 = clamp(50.0 * f0, 0.0, 1.0);
		float F = f0 + (f90 - f0) * schlick_fresnel(cLdotH);
		SPECULAR_LIGHT += cNdotL * D * F * G * LIGHT_COLOR * ATTENUATION * SPECULAR_AMOUNT;
	}
}
