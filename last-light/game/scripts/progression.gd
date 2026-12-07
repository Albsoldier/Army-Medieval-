## Phase 12A (GRAPHICS_PHASE_12A_PLAYER_PROGRESSION.md): the survivor's
## experience, level, skill points and skills. Pure rules and state, no nodes:
## main.gd awards experience for what you do (award()), the character
## screen's Progression page shows it and spends points (learn()), and the
## save keeps it (to_dict() / from_dict()).
##
## Experience: each source belongs to a kind of activity, and the everyday
## ones (gathering, crafting, building, fighting) stop paying out after a
## day's worth (DAILY_CAP, counted per game day): repeating a trivial action
## all day doesn't level you. One-off events (places discovered, first time
## crafting or building something, a camp cleared, a dawn lived to) are
## counted once each and have no cap.
##
## Levels: xp_to_next(level) = round(XP_BASE * level ^ XP_GROWTH), up to
## MAX_LEVEL; each level gives POINTS_PER_LEVEL skill point(s).
##
## Skills: each changes ONE existing value of the game by a fixed amount per
## rank (see SKILLS). No two skills touch the same value, so bonuses can't
## stack into one another; each has a rank cap, a point cost per rank and a
## level needed per rank (the second and third ranks open at levels 4 and 8),
## so early upgrades stay small.
##
## Validity: points are never stored as such: available = earned by your
## level - spent on your ranks. A save whose ranks cost more than its level
## earned, or exceed a skill's cap or level requirement, is repaired by
## from_dict() (the ranks are dropped and the points returned), never trusted.
## The Worker checks the same rules on cloud saves (server/src/progression.js).
extends RefCounted

# ---------- Configuration (thresholds and rewards) ----------

const VERSION := 1
const XP_BASE := 80.0         # experience from level 1 to 2
const XP_GROWTH := 1.3        # how much steeper each level is
const MAX_LEVEL := 20
const POINTS_PER_LEVEL := 1

## The kinds of activity experience comes from, in the order the screen lists them.
## (Phase 12B: "objectives", the Journal's rewards, each paid once by its one-off key.)
const SOURCES := ["combat", "gathering", "crafting", "building", "exploration", "survival", "objectives"]
const SOURCE_NAMES := {"combat": "Combat", "gathering": "Gathering", "crafting": "Crafting",
	"building": "Building", "exploration": "Exploration", "survival": "Survival", "objectives": "Objectives"}
## The most experience each everyday activity gives in one game day (16 minutes).
## Exploration and survival come from one-off events only, so they have no cap.
const DAILY_CAP := {"combat": 250, "gathering": 150, "crafting": 120, "building": 150}

## Experience rewards (main.gd awards these; listed here so they're in one place).
const XP_GATHER := {"wood": 1, "stone": 1, "ore": 3, "gold": 4, "berries": 3}  # per gathering action
const XP_HARVEST_FIELD := 5          # reaping a ripe field yourself
const XP_KILL := {"grey": 4, "timber": 8, "dire": 15, "raider": 10, "raider_chief": 25}  # enemies you bring down yourself
const XP_CAMP_CLEARED := 60          # a raider camp cleared
const XP_CAMP_SPOTTED := 20          # a raider camp found
const XP_PLACE_FOUND := 30           # a place discovered
const XP_DAWN := 20                  # living to see a new day (once per day)
const XP_CRAFT := 4                  # a recipe made at a station (salve, iron, bread…)
const XP_CRAFT_SMALL := 2            # a torch by hand, smoking or cooking a batch of meat
const XP_CRAFT_TOOL := 20            # a tool (axe, pickaxe, lantern…), made once
const XP_GEAR_BASE := 15             # a spear, sword or armour: 15 + 10 per tier
const XP_GEAR_PER_TIER := 10
const XP_CAMPFIRE := 5
const XP_FIRST_TIME := 10            # extra, the first time you make or build a kind of thing
const XP_BUILD_MIN := 4              # a building: 4 + its materials / 4, at most 30
const XP_BUILD_MAX := 30

const CATEGORIES := ["combat", "gathering", "crafting", "survival", "exploration"]
const CATEGORY_NAMES := {"combat": "Combat", "gathering": "Gathering", "crafting": "Crafting",
	"survival": "Survival", "exploration": "Exploration"}

## The skills. `per_rank`: how much the one value changes per rank (a fraction,
## or a count for "count" units). `costs[r]`: points for rank r+1. `levels[r]`:
## the level needed for rank r+1. Keep server/src/progression.js in step
## (its test compares them).
const SKILLS := [
	{"id": "quick_hands", "name": "Quick Hands", "category": "combat", "max": 3, "costs": [1, 1, 2], "levels": [2, 4, 8],
		"per_rank": 0.05, "unit": "less", "value": "Time between your strikes",
		"desc": "Practised swings: less time between your strikes, with any weapon."},
	{"id": "thick_skin", "name": "Thick Skin", "category": "combat", "max": 3, "costs": [1, 1, 2], "levels": [2, 4, 8],
		"per_rank": 0.05, "unit": "less", "value": "Damage from bites and blows",
		"desc": "Scars and grit: wolves and raiders hurt you a little less. Counts after your armour."},
	{"id": "woodcutter", "name": "Woodcutter", "category": "gathering", "max": 3, "costs": [1, 1, 2], "levels": [2, 4, 8],
		"per_rank": 0.10, "unit": "more", "value": "Wood per chop",
		"desc": "Cleaner cuts: more wood from every chop, by hand or with an axe."},
	{"id": "quarryman", "name": "Quarryman", "category": "gathering", "max": 3, "costs": [1, 1, 2], "levels": [2, 4, 8],
		"per_rank": 0.10, "unit": "more", "value": "Stone, ore and gold per strike",
		"desc": "You read the stone: more stone, iron ore and gold from every strike."},
	{"id": "forager", "name": "Forager", "category": "gathering", "max": 2, "costs": [1, 2], "levels": [2, 4],
		"per_rank": 1.0, "unit": "count", "value": "Berries per bush",
		"desc": "You know where to look: one more handful of berries from every bush."},
	{"id": "torchmaker", "name": "Torchmaker", "category": "crafting", "max": 2, "costs": [1, 2], "levels": [2, 4],
		"per_rank": 0.25, "unit": "more", "value": "How long a torch burns",
		"desc": "Tighter wraps and better pitch: the torches you make burn longer."},
	{"id": "mender", "name": "Mender", "category": "crafting", "max": 2, "costs": [1, 2], "levels": [2, 4],
		"per_rank": 0.10, "unit": "points", "value": "Repaired per patch-up",
		"desc": "Sound joinery: each repair of your buildings restores more of their strength."},
	{"id": "endurance", "name": "Endurance", "category": "survival", "max": 3, "costs": [1, 1, 2], "levels": [2, 4, 8],
		"per_rank": 0.10, "unit": "more", "value": "Stamina recovery",
		"desc": "Deeper breath: your stamina comes back faster after running, fighting or blocking."},
	{"id": "hardy", "name": "Hardy", "category": "survival", "max": 2, "costs": [1, 2], "levels": [2, 4],
		"per_rank": 0.10, "unit": "less", "value": "Warmth lost to the cold",
		"desc": "Used to the weather: the cold takes its toll on you more slowly."},
	{"id": "pathfinder", "name": "Pathfinder", "category": "exploration", "max": 3, "costs": [1, 1, 2], "levels": [2, 4, 8],
		"per_rank": 0.10, "unit": "less", "value": "Stamina spent sprinting",
		"desc": "Sure-footed: sprinting tires you less."},
	{"id": "keen_eye", "name": "Keen Eye", "category": "exploration", "max": 2, "costs": [1, 2], "levels": [2, 4],
		"per_rank": 0.25, "unit": "more", "value": "Distance you notice places from",
		"desc": "A watchful eye: you discover places from farther away."},
]

# ---------- State ----------

var level := 1
var xp := 0                 # towards the next level
var ranks := {}             # skill id -> rank (only ranks above 0)
var day_counted := 0        # the game day daily_earned is for
var daily_earned := {}      # source -> experience earned today (capped sources)
var firsts := {}            # one-off keys already rewarded (e.g. "craft:axe", "build:wall")
var dawn_day := 0           # the last day whose dawn was rewarded
var totals := {}            # source -> all experience ever earned from it


static func xp_to_next(lvl: int) -> int:
	if lvl >= MAX_LEVEL:
		return 0
	return int(round(XP_BASE * pow(float(maxi(lvl, 1)), XP_GROWTH)))


static func skill(id: String) -> Dictionary:
	for s in SKILLS:
		if s["id"] == id:
			return s
	return {}


static func points_for_level(lvl: int) -> int:
	return (clampi(lvl, 1, MAX_LEVEL) - 1) * POINTS_PER_LEVEL


## Points it costs to hold `rank` ranks of a skill.
static func cost_of_ranks(s: Dictionary, rank: int) -> int:
	var total := 0
	for r in mini(rank, int(s["max"])):
		total += int(s["costs"][r])
	return total


func points_earned() -> int:
	return points_for_level(level)


func points_spent() -> int:
	var total := 0
	for id in ranks:
		total += cost_of_ranks(skill(id), int(ranks[id]))
	return total


func points() -> int:
	return points_earned() - points_spent()


func rank(id: String) -> int:
	return int(ranks.get(id, 0))


## The skill's change to its one value at its current rank (0 when unlearned).
func effect(id: String) -> float:
	var s := skill(id)
	return 0.0 if s.is_empty() else float(s["per_rank"]) * rank(id)


## Why the next rank of `id` can't be learned now, or "" if it can.
func cannot_learn(id: String) -> String:
	var s := skill(id)
	if s.is_empty():
		return "There's no such skill."
	var r := rank(id)
	if r >= int(s["max"]):
		return "Mastered: %s is at its highest rank." % s["name"]
	var need_level := int(s["levels"][r])
	if level < need_level:
		return "Rank %d needs level %d." % [r + 1, need_level]
	var cost := int(s["costs"][r])
	if points() < cost:
		return "Rank %d costs %d point%s; you have %d." % [r + 1, cost, "" if cost == 1 else "s", points()]
	return ""


## Learns the next rank of `id`. Returns "" on success, or why not (and
## changes nothing). Safe to call with anything: unknown ids, ranks at their
## cap or too few points are refused.
func learn(id: String) -> String:
	var why := cannot_learn(id)
	if why != "":
		return why
	ranks[id] = rank(id) + 1
	return ""


## Adds `amount` experience from `source` on game day `day`. Everyday sources
## stop at their DAILY_CAP for the day. `first_key` (optional): a one-off reward
## (e.g. "craft:axe"); if it was already given, nothing is awarded, and if not,
## `amount` is uncapped. Returns {"gained", "levels", "capped"}.
func award(source: String, amount: int, day: int, first_key := "") -> Dictionary:
	var out := {"gained": 0, "levels": 0, "capped": false}
	if amount <= 0 or not SOURCES.has(source):
		return out
	if first_key != "":
		if firsts.has(first_key):
			return out
		firsts[first_key] = true
	elif DAILY_CAP.has(source):
		if day != day_counted:
			day_counted = day
			daily_earned.clear()
		var room := int(DAILY_CAP[source]) - int(daily_earned.get(source, 0))
		if room <= 0:
			out["capped"] = true
			return out
		if amount > room:
			amount = room
			out["capped"] = true
		daily_earned[source] = int(daily_earned.get(source, 0)) + amount
	out["gained"] = amount
	totals[source] = int(totals.get(source, 0)) + amount
	if level >= MAX_LEVEL:
		return out
	xp += amount
	while level < MAX_LEVEL and xp >= xp_to_next(level):
		xp -= xp_to_next(level)
		level += 1
		out["levels"] = int(out["levels"]) + 1
	if level >= MAX_LEVEL:
		xp = 0
	return out


## Experience left today from a capped source (-1 for uncapped ones).
func room_today(source: String, day: int) -> int:
	if not DAILY_CAP.has(source):
		return -1
	if day != day_counted:
		return int(DAILY_CAP[source])
	return maxi(int(DAILY_CAP[source]) - int(daily_earned.get(source, 0)), 0)


# ---------- Saving ----------

func to_dict() -> Dictionary:
	return {"v": VERSION, "level": level, "xp": xp, "ranks": ranks.duplicate(),
		"day": day_counted, "today": daily_earned.duplicate(), "firsts": firsts.keys(),
		"dawn": dawn_day, "totals": totals.duplicate()}


## A progression from saved data, repaired where it's out of bounds (never
## trusted): missing data gives a fresh level-1 survivor (saves from before
## 12A), levels and experience are clamped, unknown skills are dropped, ranks
## are capped by each skill's maximum and level requirement, and if the ranks
## cost more points than the level earned, they're all dropped (the points come back).
static func from_dict(d: Variant) -> RefCounted:
	var p = load("res://scripts/progression.gd").new()
	if typeof(d) != TYPE_DICTIONARY:
		return p
	p.level = clampi(int(d.get("level", 1)), 1, MAX_LEVEL)
	p.xp = clampi(int(d.get("xp", 0)), 0, maxi(xp_to_next(p.level) - 1, 0))
	var r: Variant = d.get("ranks", {})
	if typeof(r) == TYPE_DICTIONARY:
		for id in r:
			var s := skill(str(id))
			if s.is_empty():
				continue
			var n := clampi(int(r[id]), 0, int(s["max"]))
			while n > 0 and p.level < int(s["levels"][n - 1]):
				n -= 1
			if n > 0:
				p.ranks[str(id)] = n
	if p.points() < 0:
		p.ranks.clear()
	p.day_counted = maxi(int(d.get("day", 0)), 0)
	var today: Variant = d.get("today", {})
	if typeof(today) == TYPE_DICTIONARY:
		for k in today:
			if DAILY_CAP.has(str(k)):
				p.daily_earned[str(k)] = clampi(int(today[k]), 0, int(DAILY_CAP[str(k)]))
	var f: Variant = d.get("firsts", [])
	if typeof(f) == TYPE_ARRAY:
		for k in f:
			if typeof(k) == TYPE_STRING and k.length() <= 64:
				p.firsts[k] = true
	p.dawn_day = maxi(int(d.get("dawn", 0)), 0)
	var t: Variant = d.get("totals", {})
	if typeof(t) == TYPE_DICTIONARY:
		for k in t:
			if SOURCES.has(str(k)):
				p.totals[str(k)] = maxi(int(t[k]), 0)
	return p


## What a skill does at `r` ranks, in words ("+20% wood per chop").
static func effect_text(s: Dictionary, r: int) -> String:
	var v := float(s["per_rank"]) * r
	match str(s["unit"]):
		"count":
			return "+%d" % int(v)
		"points":
			return "+%d%% of full strength" % int(round(v * 100.0))
		"less":
			return "-%d%%" % int(round(v * 100.0))
	return "+%d%%" % int(round(v * 100.0))
