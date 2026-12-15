## How a character drawn with shaders/character_atlas.gdshader looks: hood up
## or down, skin tone, outfit, backpack and worn armour (phase 4C,
## GRAPHICS_PLAYER_REFINEMENT.md), and since PE1 step 2
## (PE1_STEP2_CHARACTER_CUSTOMIZATION_REPORT.md) the player's chosen look: armour
## style, headgear (hood, helmets), hairstyle, beard, clothing dye, armour accent,
## heraldic tabard and hair colour. Everything is set with instance uniforms on
## the character's MeshInstance3D, so characters that look different still
## share one mesh and one material; helmets are small extra meshes
## (character_helmets.gd). All of it is cosmetic: none of it changes armour,
## health, damage or anything in play.
##
## A look is a Dictionary of option names; on the network it is a few small
## numbers (to_wire / from_wire), each an index into the lists below. Anything
## unknown becomes the default (clean): a look can never name a file, a
## resource or an arbitrary colour.
extends RefCounted

## The skin texture's average colour (sRGB), measured over the kit's skin
## textures: the "medium" tone, as the kit made it.
const SKIN_REFERENCE := Color8(167, 116, 81)
## Skin colours (sRGB) for each tone, as albedo. Skin is multiplied by
## tone / reference (in linear light), so the texture's own shading, pores
## and blush stay; nothing is painted over. The steps are closer than real
## albedo would be: the game's filmic tone mapping crushes dark albedo, so
## these were chosen from renders (GRAPHICS_PLAYER_REFINEMENT.md) to read as
## evenly spaced tones by day, with the darkest still showing the face.
const SKIN_TONES := {
	"light": Color8(184, 132, 94),
	"medium": Color8(167, 116, 81),
	"tan": Color8(156, 106, 71),
	"dark": Color8(147, 98, 65),
	"deep": Color8(131, 85, 56),
}
## Outfits: the same clothes in the kit's two colourways (GRAPHICS_PLAYER_OUTFITS.md).
## ranger: the original green; earth: beige linen and brown leathers (T_Ranger_3).
const OUTFITS := ["ranger", "earth"]
const OUTFIT_NAMES := {"ranger": "green (original)", "earth": "beige and brown"}

# ---------- PE1 step 2: the chosen look ----------

## Armour style. "worn": the armour you wear in play shows, as before (none, hide,
## bronze...); the rest always show that style, whatever you wear (cosmetic).
const ARMOURS := ["worn", "tunic", "gambeson", "leather", "mail", "plate"]
const ARMOUR_NAMES := {"worn": "As worn", "tunic": "Tunic only", "gambeson": "Gambeson",
	"leather": "Leather", "mail": "Chainmail", "plate": "Plate"}
## Shader style, colours (sRGB) and metal for each cosmetic armour.
const ARMOUR_LOOKS := {
	"gambeson": {"style": 3, "color": Color8(196, 182, 150), "metal": 0.0},
	"leather": {"style": 2, "color": Color8(112, 74, 46), "metal": 0.0},
	"mail": {"style": 1, "color": Color8(150, 154, 160), "metal": 0.85},
	"plate": {"style": 0, "color": Color8(170, 174, 182), "metal": 0.85},
}
const HEADGEAR := ["hood", "none", "open_helm", "closed_helm"]
const HEADGEAR_NAMES := {"hood": "Hood", "none": "Bare-headed", "open_helm": "Open helmet", "closed_helm": "Closed helmet"}
const HAIR := ["long", "cropped", "bald"]
const HAIR_NAMES := {"long": "Long", "cropped": "Cropped", "bald": "Shaven"}
## Clothing: the outfit's colour. "green" and "earth" are the kit's own colourways;
## the others dye the green outfit's cloth (leather keeps its colour).
const CLOTHING := ["green", "earth", "crimson", "royal_blue", "charcoal", "ochre", "russet", "white"]
const CLOTHING_NAMES := {"green": "Forest green", "earth": "Beige and brown", "crimson": "Crimson",
	"royal_blue": "Royal blue", "charcoal": "Charcoal", "ochre": "Ochre", "russet": "Russet", "white": "Bleached linen"}
const DYES := {"crimson": Color8(150, 28, 30), "royal_blue": Color8(36, 62, 140), "charcoal": Color8(62, 62, 66),
	"ochre": Color8(176, 130, 40), "russet": Color8(128, 64, 32), "white": Color8(214, 208, 194)}
## Armour accent: the trim of armour and the edge of the tabard.
const ACCENTS := ["iron", "brass", "blackened", "gold", "crimson", "royal_blue"]
const ACCENT_NAMES := {"iron": "Iron", "brass": "Brass", "blackened": "Blackened", "gold": "Gilded", "crimson": "Crimson", "royal_blue": "Royal blue"}
const ACCENT_COLOURS := {"iron": Color8(96, 98, 104), "brass": Color8(170, 132, 62), "blackened": Color8(38, 38, 42),
	"gold": Color8(212, 172, 72), "crimson": Color8(140, 26, 28), "royal_blue": Color8(34, 56, 128)}
## Heraldry: a tabard over the armour, front and back, in this colour (none: no tabard).
const HERALDRY := ["none", "crimson", "royal_blue", "forest", "gold", "black", "white", "purple"]
const HERALDRY_NAMES := {"none": "None", "crimson": "Crimson", "royal_blue": "Royal blue", "forest": "Forest green",
	"gold": "Gold", "black": "Sable", "white": "Argent", "purple": "Purpure"}
const HERALDRY_COLOURS := {"crimson": Color8(160, 24, 30), "royal_blue": Color8(30, 60, 150), "forest": Color8(30, 92, 46),
	"gold": Color8(214, 168, 46), "black": Color8(30, 30, 34), "white": Color8(226, 222, 212), "purple": Color8(96, 40, 118)}
const HAIR_COLOURS := ["brown", "black", "blond", "auburn", "grey"]
const HAIR_COLOUR_NAMES := {"brown": "Brown", "black": "Black", "blond": "Fair", "auburn": "Auburn", "grey": "Grey"}
const HAIR_TINTS := {"black": Color8(34, 28, 24), "blond": Color8(186, 150, 92), "auburn": Color8(130, 58, 30), "grey": Color8(150, 146, 140)}

const DEFAULT := {"hood": true, "skin": "medium", "outfit": "ranger", "backpack": true,
	"armour": "worn", "headgear": "hood", "hair": "long", "beard": true, "clothing": "green",
	"accent": "iron", "heraldry": "none", "hair_colour": "brown"}

## The options a player chooses from, in the order the customization screen shows them:
## [key, list of values, names of values].
const OPTIONS := [
	["armour", ARMOURS, ARMOUR_NAMES],
	["headgear", HEADGEAR, HEADGEAR_NAMES],
	["clothing", CLOTHING, CLOTHING_NAMES],
	["accent", ACCENTS, ACCENT_NAMES],
	["heraldry", HERALDRY, HERALDRY_NAMES],
	["hair", HAIR, HAIR_NAMES],
	["hair_colour", HAIR_COLOURS, HAIR_COLOUR_NAMES],
	["beard", [true, false], {true: "Beard", false: "Clean-shaven"}],
	["skin", ["light", "medium", "tan", "dark", "deep"], {"light": "Light", "medium": "Medium", "tan": "Tan", "dark": "Dark", "deep": "Deep"}],
	["backpack", [true, false], {true: "Backpack", false: "No backpack"}],
]


## A look with every key set to a known value: unknown or missing ones become the
## default. Keeps the old keys (hood, outfit) in step with the new ones.
static func clean(look: Dictionary) -> Dictionary:
	var out := DEFAULT.duplicate()
	for opt in OPTIONS:
		var key: String = opt[0]
		if look.has(key) and (opt[1] as Array).has(look[key]):
			out[key] = look[key]
	# Older looks (before PE1) say hood and outfit only.
	if not look.has("headgear") and look.has("hood"):
		out["headgear"] = "hood" if bool(look["hood"]) else "none"
	if not look.has("clothing") and look.has("outfit"):
		out["clothing"] = "earth" if str(look["outfit"]) == "earth" else "green"
	out["hood"] = out["headgear"] == "hood"
	out["outfit"] = "earth" if out["clothing"] == "earth" else "ranger"
	return out


## Sets everything but the armour. look: as DEFAULT; missing keys keep the default.
static func apply(mi: GeometryInstance3D, look: Dictionary) -> void:
	var l := clean(look)
	mi.set_instance_shader_parameter("hood_up", 1.0 if l["hood"] else 0.0)
	mi.set_instance_shader_parameter("backpack_on", 1.0 if l["backpack"] else 0.0)
	mi.set_instance_shader_parameter("outfit", float(maxi(OUTFITS.find(str(l["outfit"])), 0)))
	mi.set_instance_shader_parameter("skin_gain", skin_gain(str(l["skin"])))
	var helmet := 0 if not str(l["headgear"]).ends_with("helm") else (1 if l["headgear"] == "open_helm" else 2)
	mi.set_instance_shader_parameter("head", float(HAIR.find(str(l["hair"])) + 3 * (1 if l["beard"] else 0) + 6 * helmet))
	var dye: Color = DYES.get(str(l["clothing"]), Color.BLACK)
	mi.set_instance_shader_parameter("cloth_dye", Color(dye.r, dye.g, dye.b, 1.0 if DYES.has(str(l["clothing"])) else 0.0))
	var hair: Color = HAIR_TINTS.get(str(l["hair_colour"]), Color.BLACK)
	mi.set_instance_shader_parameter("hair_tint", Color(hair.r, hair.g, hair.b, 1.0 if HAIR_TINTS.has(str(l["hair_colour"])) else 0.0))


## The armour shell for a look: `worn` is what the character wears in play
## (on, colours, metal). Cosmetic styles show whatever is worn; "worn" shows what
## is worn exactly as before (phase 4C); "tunic" shows none. The accent and
## tabard dress whichever shell shows.
static func apply_armour(mi: GeometryInstance3D, look: Dictionary, worn_on: bool, worn_color := Color.GRAY,
		worn_trim := Color.DIM_GRAY, worn_metal := 0.75) -> void:
	var l := clean(look)
	var style: String = l["armour"]
	var accent: Color = ACCENT_COLOURS.get(str(l["accent"]), ACCENT_COLOURS["iron"])
	var custom: bool = str(l["accent"]) != "iron"
	if style == "worn":
		set_armour(mi, worn_on, worn_color, accent if custom else worn_trim, worn_metal)
		mi.set_instance_shader_parameter("armour_style", 0.0)
	elif style == "tunic":
		set_armour(mi, false)
	else:
		var al: Dictionary = ARMOUR_LOOKS[style]
		var col: Color = al["color"]
		if style == "gambeson" and DYES.has(str(l["clothing"])):
			col = (DYES[str(l["clothing"])] as Color).lerp(col, 0.35)
		set_armour(mi, true, col, accent, al["metal"])
		mi.set_instance_shader_parameter("armour_style", float(al["style"]))
	var tab: Color = HERALDRY_COLOURS.get(str(l["heraldry"]), Color.BLACK)
	mi.set_instance_shader_parameter("tabard", Color(tab.r, tab.g, tab.b, 1.0 if HERALDRY_COLOURS.has(str(l["heraldry"])) else 0.0))


## Worn armour: off, or on in the colours (sRGB) and finish of what it's made of.
static func set_armour(mi: GeometryInstance3D, on: bool, color := Color.GRAY, trim := Color.DIM_GRAY, metal := 0.75) -> void:
	mi.set_instance_shader_parameter("armour_on", 1.0 if on else 0.0)
	if on:
		mi.set_instance_shader_parameter("armour_color", color)
		mi.set_instance_shader_parameter("armour_trim", trim)
		mi.set_instance_shader_parameter("armour_metal", metal)


## The multiplier (linear light) that turns the reference skin into `tone`.
static func skin_gain(tone: String) -> Vector3:
	var to: Color = SKIN_TONES.get(tone, SKIN_REFERENCE)
	var a := to.srgb_to_linear()
	var b := SKIN_REFERENCE.srgb_to_linear()
	return Vector3(a.r / b.r, a.g / b.g, a.b / b.b)


# ---------- On the network (MP2's "lk": a; PE1: c) ----------

## a: [hood, skin, outfit, backpack] (MP2, as before); c: [armour, headgear, hair,
## beard, clothing, accent, heraldry, hair colour], each an index (server/src/mp.js
## validateLook checks the same ranges).
static func to_wire(look: Dictionary) -> Dictionary:
	var l := clean(look)
	var skins: Array = SKIN_TONES.keys()
	var a := [1 if l["hood"] else 0, maxi(skins.find(str(l["skin"])), 0), maxi(OUTFITS.find(str(l["outfit"])), 0), 1 if l["backpack"] else 0]
	var c := [ARMOURS.find(l["armour"]), HEADGEAR.find(l["headgear"]), HAIR.find(l["hair"]), 1 if l["beard"] else 0,
		CLOTHING.find(l["clothing"]), ACCENTS.find(l["accent"]), HERALDRY.find(l["heraldry"]), HAIR_COLOURS.find(l["hair_colour"])]
	return {"a": a, "c": c}


## The look another player sent; anything missing or out of range is the default.
static func from_wire(a: Variant, c: Variant) -> Dictionary:
	var look := {}
	var skins: Array = SKIN_TONES.keys()
	# (whole numbers only: JSON gives floats, so 2.0 counts and 1.5 does not)
	var pick := func(list: Array, v: Variant) -> Variant:
		var i := -1
		if typeof(v) == TYPE_INT or (typeof(v) == TYPE_FLOAT and is_finite(v) and float(v) == floorf(v)):
			i = int(v)
		return list[i] if i >= 0 and i < list.size() else null
	if typeof(a) == TYPE_ARRAY and (a as Array).size() == 4:
		var hood: Variant = pick.call([false, true], a[0])
		if hood != null:
			look["hood"] = hood
		var s: Variant = pick.call(skins, a[1])
		if s != null:
			look["skin"] = s
		var outfit: Variant = pick.call(["ranger", "earth"], a[2])
		if outfit != null:
			look["outfit"] = outfit
		var pack: Variant = pick.call([false, true], a[3])
		if pack != null:
			look["backpack"] = pack
	if typeof(c) == TYPE_ARRAY and (c as Array).size() == 8:
		var lists := [["armour", ARMOURS], ["headgear", HEADGEAR], ["hair", HAIR], ["beard", [false, true]],
			["clothing", CLOTHING], ["accent", ACCENTS], ["heraldry", HERALDRY], ["hair_colour", HAIR_COLOURS]]
		for i in 8:
			var v: Variant = pick.call(lists[i][1], c[i])
			if v != null:
				look[lists[i][0]] = v
	return clean(look)


# ---------- Developer options (URL) ----------

## A look from URL-style options (?hood=down&skin=dark&outfit=earth&backpack=0;
## outfit=beige also works);
## unknown values are ignored.
static func from_options(options: Dictionary) -> Dictionary:
	var look := DEFAULT.duplicate()
	if options.has("hood"):
		look["hood"] = str(options["hood"]) not in ["down", "0", "off"]
	if SKIN_TONES.has(str(options.get("skin", ""))):
		look["skin"] = str(options["skin"])
	var outfit := str(options.get("outfit", ""))
	if outfit in ["beige", "brown"]:
		outfit = "earth"
	elif outfit in ["green", "original"]:
		outfit = "ranger"
	if outfit in OUTFITS:
		look["outfit"] = outfit
	if options.has("backpack"):
		look["backpack"] = str(options["backpack"]) not in ["0", "off"]
	look.erase("headgear")
	look.erase("clothing")
	return clean(look)
