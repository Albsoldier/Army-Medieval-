## PE1 step 2 (PE1_STEP2_CHARACTER_CUSTOMIZATION_REPORT.md): character
## customization, tested through the game's own code paths:
##   options     every option's values have names; the wire sizes match the room's
##   clean       missing, unknown and tampered values become the defaults (never a
##               path or file name); a look from before PE1 (hood/outfit) maps over
##   wire        every value of every option survives the trip to the room and back;
##               values out of range, of the wrong type or too few become defaults
##   every_value every value of every option on the real survivor: the shader's
##               settings, the helmet (or none), the shell, drawn walking and running
##   cosmetic    armour, damage, health, speed and the pack are the same whatever the look
##   save        the look is saved, comes back on loading, and in this browser's
##               profile; a save from before PE1 keeps the profile's look; a tampered
##               one gives the defaults
##   screen      the character screen: opens over the game (which waits), each arrow
##               changes the preview at once, Default, Cancel (nothing changes), Save,
##               keys; and from the pause menu, saving it changes the survivor
## Prints APP_TEST <name> PASS|FAIL <detail>, then APP_TEST_DONE <passed>/<total>.
extends SceneTree

const Appearance = preload("res://scripts/character_appearance.gd")
const SaveGame = preload("res://scripts/save_game.gd")
const Api = preload("res://scripts/api.gd")
const PlayerScript = preload("res://scripts/player.gd")

var main: Node
var passed := 0
var total := 0
## The room's sizes (server/src/mp.js LOOK_CHOICES), in the wire's order.
const ROOM_LOOK_CHOICES := [6, 4, 3, 2, 8, 6, 8, 5]


func _initialize() -> void:
	create_timer(1200.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _check(ok: bool, name: String, detail := "") -> void:
	total += 1
	if ok:
		passed += 1
	print("APP_TEST %s %s %s" % [name, "PASS" if ok else "FAIL", detail])


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(5)
	if main.get("hud") == null:
		print("APP_TEST_FAILED the game didn't load (a script error above)")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	await _frames(5)
	_options()
	_clean()
	_wire()
	await _every_value()
	_cosmetic()
	await _save()
	await _screen()
	print("APP_TEST_DONE %d/%d" % [passed, total])
	quit(0 if passed == total else 1)


# ---------- The data ----------

func _options() -> void:
	var named := true
	var missing := []
	for opt in Appearance.OPTIONS:
		for v in opt[1]:
			if not (opt[2] as Dictionary).has(v):
				named = false
				missing.append("%s=%s" % [opt[0], v])
	var w := Appearance.to_wire(Appearance.clean({}))
	var sizes := [Appearance.ARMOURS.size(), Appearance.HEADGEAR.size(), Appearance.HAIR.size(), 2,
		Appearance.CLOTHING.size(), Appearance.ACCENTS.size(), Appearance.HERALDRY.size(), Appearance.HAIR_COLOURS.size()]
	_check(named and (w["c"] as Array).size() == 8 and sizes == ROOM_LOOK_CHOICES, "options_named_and_match_room",
		"unnamed %s; sizes %s (room %s)" % [missing, sizes, ROOM_LOOK_CHOICES])


func _clean() -> void:
	var d := Appearance.clean({})
	var defaults_ok := true
	for k in ["armour", "headgear", "hair", "beard", "clothing", "accent", "heraldry", "hair_colour"]:
		if d.get(k) != Appearance.DEFAULT[k]:
			defaults_ok = false
	var bad := Appearance.clean({"armour": "res://models/evil.tscn", "headgear": "../../x", "hair": 7, "beard": "yes",
		"clothing": "#ff00ff", "accent": null, "heraldry": ["a"], "hair_colour": {"r": 1}, "skin": 99, "backpack": "no"})
	var bad_ok := true
	for k in ["armour", "headgear", "hair", "beard", "clothing", "accent", "heraldry", "hair_colour", "skin", "backpack"]:
		if bad.get(k) != d.get(k):
			bad_ok = false
	var strings_only := true
	for v in bad.values():
		if typeof(v) == TYPE_STRING and (str(v).contains("/") or str(v).contains(".")):
			strings_only = false
	var old := Appearance.clean({"hood": false, "outfit": "earth", "skin": "dark", "backpack": false})
	_check(defaults_ok and d["headgear"] == "hood" and d["armour"] == "worn", "clean_defaults", "default %s" % [d])
	_check(bad_ok and strings_only, "clean_tampered_gives_defaults", "%s" % [bad])
	_check(old["headgear"] == "none" and old["clothing"] == "earth" and old["skin"] == "dark" and old["backpack"] == false and not old["hood"],
		"clean_old_look_maps_over", "%s" % [old])


func _wire() -> void:
	var trips := 0
	var broken := []
	for opt in Appearance.OPTIONS:
		for v in opt[1]:
			var look := Appearance.clean({opt[0]: v})
			var w := Appearance.to_wire(look)
			var back := Appearance.from_wire(w["a"], w["c"])
			trips += 1
			if back != look:
				broken.append("%s=%s" % [opt[0], v])
	_check(broken.is_empty() and trips > 40, "wire_every_value_round_trip", "%d values, broken %s" % [trips, broken])
	var d := Appearance.clean({})
	var w0 := Appearance.to_wire(d)
	var cases := [
		[w0["a"], [99, 99, 99, 99, 99, 99, 99, 99]],
		[w0["a"], [-1, -5, -1, -1, -1, -1, -1, -1]],
		[w0["a"], ["res://evil.tscn", null, 1.5, {}, [], "x", true, 0]],
		[w0["a"], [1, 2]],
		[w0["a"], "plate"],
		[[], []],
		[null, null],
	]
	var all_default := true
	for c in cases:
		var got := Appearance.from_wire(c[0], c[1])
		for k in ["armour", "headgear", "hair", "beard", "clothing", "accent", "heraldry", "hair_colour"]:
			if got.get(k) != d.get(k):
				all_default = false
	# An older game sends no c: its MP2 look, with the new options at their defaults.
	var older := Appearance.from_wire([0, 3, 1, 0], [])
	_check(all_default and older["headgear"] == "none" and older["clothing"] == "earth" and older["armour"] == "worn" and not older["backpack"], "wire_invalid_gives_defaults",
		"%d bad cases; older game's look %s" % [cases.size(), older])


# ---------- On the survivor ----------

func _every_value() -> void:
	var p = main.player
	var mi: GeometryInstance3D = p._look_mesh
	if mi == null:
		_check(false, "every_value_on_survivor", "no ranger mesh")
		return
	var wrong := []
	var count := 0
	for opt in Appearance.OPTIONS:
		for v in opt[1]:
			var look := Appearance.clean({opt[0]: v})
			p.set_look(look)
			await _frames(2)
			count += 1
			var head := str(look["headgear"])
			var helm: bool = p._helmet != null and is_instance_valid(p._helmet) and not p._helmet.is_queued_for_deletion()
			if helm != head.ends_with("helm"):
				wrong.append("%s=%s helmet %s" % [opt[0], v, helm])
			var style: float = float(mi.get_instance_shader_parameter("armour_style"))
			var want_style: float = {"plate": 0.0, "mail": 1.0, "leather": 2.0, "gambeson": 3.0}.get(str(look["armour"]), style)
			if absf(style - want_style) > 0.01:
				wrong.append("%s=%s style %.1f" % [opt[0], v, style])
			var hood: float = float(mi.get_instance_shader_parameter("hood_up"))
			if (hood > 0.5) != (head == "hood"):
				wrong.append("%s=%s hood %.1f" % [opt[0], v, hood])
			var tab: Color = mi.get_instance_shader_parameter("tabard")
			var shell_shown: bool = str(look["armour"]) not in ["worn", "tunic"]
			if shell_shown and (tab.a > 0.5) != (look["heraldry"] != "none"):
				wrong.append("%s=%s tabard %.1f" % [opt[0], v, tab.a])
	_check(wrong.is_empty(), "every_value_on_survivor", "%d values; wrong %s" % [count, wrong])
	# Every armour with every headgear, walking and running (the skinned shell and
	# the helmet on the head bone follow the clips; checked: no errors, the helmet
	# stays at the head).
	var off := []
	var body = load("res://scripts/player.gd").new()
	body.remote = true
	body.remote_point = p.global_position + Vector3(3, 0, 0)
	body.remote_anim = "idle"
	main.add_child(body)
	await _frames(2)
	for armour in Appearance.ARMOURS:
		for head in Appearance.HEADGEAR:
			body.set_look({"armour": armour, "headgear": head})
			for clip in ["walk", "run", "idle"]:
				body.remote_anim = clip
				for i in 6:
					body.tick_visuals(1.0 / 30.0)
					await process_frame
				if body._helmet != null and is_instance_valid(body._helmet):
					var hp: Vector3 = (body._helmet as Node3D).global_position
					var feet: Vector3 = body.global_position
					if hp.y - feet.y < 1.2 or hp.y - feet.y > 2.2 or Vector2(hp.x - feet.x, hp.z - feet.z).length() > 0.6:
						off.append("%s/%s/%s %.2f" % [armour, head, clip, hp.y - feet.y])
				elif head.ends_with("helm"):
					off.append("%s/%s/%s no helmet" % [armour, head, clip])
	body.queue_free()
	_check(off.is_empty(), "armour_headgear_combinations_animate",
		"%d combinations x 3 clips; helmet off the head: %s" % [Appearance.ARMOURS.size() * Appearance.HEADGEAR.size(), off])
	p.set_look(PlayerScript.appearance)


func _cosmetic() -> void:
	var p = main.player
	var before := [p.armour_reduction(), p.attack_damage(), p.health, p.wearing_armour(), main.inventory.duplicate(true) if main.get("inventory") != null else {}]
	var looks := [{"armour": "plate", "headgear": "closed_helm"}, {"armour": "tunic", "headgear": "none"}, {"armour": "gambeson", "heraldry": "gold"}]
	var same := true
	for l in looks:
		p.set_look(l)
		var now := [p.armour_reduction(), p.attack_damage(), p.health, p.wearing_armour(), main.inventory.duplicate(true) if main.get("inventory") != null else {}]
		if now != before:
			same = false
	p.set_look(PlayerScript.appearance)
	_check(same, "cosmetic_only", "armour reduction %.2f, damage %d, health %.0f, armour worn %s: unchanged" % [before[0], before[1], before[2], before[3]])


# ---------- Saving ----------

func _save() -> void:
	var knight := Appearance.clean({"armour": "plate", "headgear": "closed_helm", "clothing": "royal_blue", "accent": "gold", "heraldry": "crimson", "hair": "cropped", "beard": false})
	main.set_appearance(knight)
	main.save_game()
	await _frames(2)
	var data := SaveGame.read()
	var cfg := ConfigFile.new()
	cfg.load(Api.PROFILE_PATH)
	var in_profile: Variant = cfg.get_value("appearance", "look", {})
	_check(Appearance.clean(data.get("appearance", {})) == knight and Appearance.clean(in_profile) == knight, "save_writes_look",
		"save %s, profile %s" % [data.get("appearance", {}).get("armour"), in_profile.get("armour") if in_profile is Dictionary else in_profile])
	# Gone from memory, then loaded back.
	PlayerScript.appearance = Appearance.clean({})
	main.player.set_look(PlayerScript.appearance)
	var ok: bool = main._apply_save(data)
	await _frames(2)
	_check(ok and PlayerScript.appearance == knight and main.player.look == knight, "load_restores_look",
		"applied %s; now %s, survivor %s" % [ok, PlayerScript.appearance.get("headgear"), main.player.look.get("headgear")])
	# A save from before PE1 (no look): the profile's look stays.
	var older := data.duplicate(true)
	older.erase("appearance")
	main._apply_save(older)
	_check(PlayerScript.appearance == knight, "old_save_keeps_profile_look", "%s" % PlayerScript.appearance.get("armour"))
	# A tampered save: the defaults.
	var bad := data.duplicate(true)
	bad["appearance"] = {"armour": "res://evil.tscn", "headgear": 12, "clothing": "../../x"}
	main._apply_save(bad)
	_check(PlayerScript.appearance["armour"] == "worn" and PlayerScript.appearance["headgear"] == "hood" and PlayerScript.appearance["clothing"] == "green",
		"tampered_save_gives_defaults", "%s" % [PlayerScript.appearance])
	main.set_appearance(knight)


# ---------- The screen ----------

func _screen() -> void:
	var hud = main.hud
	var start: Dictionary = PlayerScript.appearance.duplicate()
	var result := []
	hud.open_creator(start, func(saved: bool, look: Dictionary) -> void: result.append([saved, look]))
	await _frames(3)
	var cr = hud.creator()
	_check(hud.is_creator_open() and hud.is_modal() and cr._body != null and cr._body.look == start, "screen_opens_with_look",
		"open %s, game waits %s" % [hud.is_creator_open(), hud.is_modal()])
	cr._on_action("cc_next:armour")
	await _frames(2)
	var after_next: Dictionary = cr._body.look
	cr._on_action("cc_prev:headgear")
	cr._on_action("cc_next:clothing")
	await _frames(2)
	_check(after_next["armour"] != start["armour"] and cr._body.look["headgear"] != start["headgear"] and cr._body.look["clothing"] != start["clothing"] and cr.draft == cr._body.look,
		"screen_arrows_change_preview", "armour %s->%s, headgear %s->%s" % [start["armour"], after_next["armour"], start["headgear"], cr._body.look["headgear"]])
	cr._on_action("cc_reset")
	await _frames(1)
	_check(cr.draft == Appearance.clean({}) and cr._body.look == Appearance.clean({}), "screen_default_resets", "%s" % cr.draft.get("armour"))
	cr._on_action("cc_cancel")
	await _frames(2)
	_check(not hud.is_creator_open() and result.size() == 1 and result[0][0] == false and result[0][1] == start and PlayerScript.appearance == start,
		"screen_cancel_changes_nothing", "%s" % [result])
	# Keys: Down to headgear, Right, then Enter saves.
	result.clear()
	hud.open_creator(start, func(saved: bool, look: Dictionary) -> void: result.append([saved, look]))
	await _frames(2)
	for k in [KEY_DOWN, KEY_RIGHT, KEY_ENTER]:
		var ev := InputEventKey.new()
		ev.keycode = k
		ev.pressed = true
		cr.handle_key(ev)
		await _frames(1)
	_check(result.size() == 1 and result[0][0] == true and result[0][1]["headgear"] != start["headgear"] and result[0][1]["armour"] == start["armour"],
		"screen_keys_and_enter_save", "%s" % [result[0][1].get("headgear") if result.size() > 0 else "no result"])
	# From the pause menu: Save changes the survivor (shown at once, kept).
	main._on_menu_action("char_look")
	await _frames(2)
	_check(hud.is_creator_open(), "pause_menu_opens_screen")
	cr._on_action("cc_next:heraldry")
	var chosen: Dictionary = cr.draft.duplicate()
	cr._on_action("cc_save")
	await _frames(2)
	var cfg := ConfigFile.new()
	cfg.load(Api.PROFILE_PATH)
	_check(PlayerScript.appearance == chosen and main.player.look == chosen and Appearance.clean(cfg.get_value("appearance", "look", {})) == chosen,
		"screen_save_changes_survivor", "heraldry %s" % chosen.get("heraldry"))
	if hud.is_modal():
		hud.hide_menu()
