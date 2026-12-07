## Phase 12D (GRAPHICS_PHASE_12D_NEW_CONTENT_UNLOCKABLES.md): a stand-in for
## the player, for the Catalogue's preview: the fields character_preview.gd
## reads (what's worn and held), set to show one unlockable on your survivor
## (an officer's spear in hand, ember-forged armour worn, a pitch torch lit, a shield on the arm).
## Nothing else: no model, no gameplay; it's never added to the scene.
extends Node3D

var armour := false
var armour_on := true
var armour_tier := -1
var equipped := "hands"
var spear_tier := -1
var sword_tier := -1
var torch_time := 0.0
var shield_tier := -1
var shield_arm := true   # the Catalogue shows a shield on the arm


func has_shield() -> bool:
	return shield_tier >= 0


func shield_on_arm() -> bool:
	return has_shield() and shield_arm
var lantern := false
var lantern_on := false


func owns(tool: String) -> bool:
	return tool == equipped
