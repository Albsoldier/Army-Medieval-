## Phase 16A (GRAPHICS_PHASE_16A_MAIN_STORYLINE.md): the main storyline of
## Last Light. Pure data and a little state, no nodes. The story's missions
## are 12C's main quests (quests.gd: their stages, places, progress, rewards
## and saving); its first steps are 12B's main objectives (the prologue).
## This file tells the story around them: the island's history, its factions,
## its people, and each chapter's briefing, hook and ending. Nothing here
## counts progress or pays a reward: where you are in the story is read from
## the quests (which chapter is under way or done), so it can't disagree.
##
## Its own state is only what was shown: the chapters whose introduction card
## you've seen and whose ending you've read, so neither repeats. Saved under
## "story"; a save from before 16A shows the chapter under way once.
extends RefCounted

const VERSION := 1

const PREMISE := "Lantern Skerry was settled by the Island Company, and its lighthouse kept their ships off the rocks. Then the ships stopped coming. The keepers kept the light anyway, until wreckers began lighting false fires on the rocks to lure ships in and strip them. Now the light is dark, the keepers are gone, and you've woken on the shore of a wreck. Whoever keeps a fire, keeps a home."

## The island's history, oldest first (what the places' lore already tells,
## put in order).
const HISTORY := [
	["The Company years", "The Island Company settles Lantern Skerry: a granary, a chapel, watchtowers along the shore and the great light at the point. Rations are kept \"by order of the Keeper\"."],
	["The ships stop", "The Company's ships stop coming. Nobody on the island ever learns why. The keepers keep the light lit every night for ships that never come."],
	["The false lights", "Wreckers under a red sail take to the rocks. They light fires where no harbour is, and ships that steer for them break on the reefs. The wreckers strip them, and kill whoever comes ashore."],
	["The dark", "The watchtowers burn. The last keeper writes her ledger, hides it, and keeps the light until there's no one left to keep it. Wolves come out of the forest at night. The settlers who are left scatter to the caves and camps."],
	["Now", "Your ship steered for a light in the storm. It was a false one. You wake on the shore with nothing."],
]

## The factions: who they are, what they want, and what stands for them in the game.
const FACTIONS := [
	{"id": "keepers", "name": "The Keepers", "side": "yours",
		"about": "The order that kept Lantern Skerry Light. All gone now, but their towers, logs and ledger remain. Keeping a light is keeping faith that someone will come.",
		"wants": "The light kept: ships brought home, not onto the rocks.",
		"in_game": "The lighthouses, the ruined watchtowers, the lore at places; you, once you relight the light."},
	{"id": "settlers", "name": "The Settlers", "side": "yours",
		"about": "Company folk and castaways who outlived the dark in caves and camps. They come to a village that has food, walls and a fire.",
		"wants": "Safety, food, a roof; someone to keep the wolves and the wreckers off.",
		"in_game": "Your village's settlers: their routines, their requests (side quests), their cottages and fields."},
	{"id": "red_sail", "name": "The Red Sail", "side": "against",
		"about": "Wreckers led by Hask Varrow. They light false fires on the rocks, strip the wrecks and hold camps across the island. Varrow's captains lead them; Varrow himself is never seen ashore.",
		"wants": "The coast dark and every ship theirs. A light that works is a light that warns ships off their rocks.",
		"in_game": "Raiders, raider chiefs (Varrow's captains), raider camps, their raids and the purges a full vault draws."},
	{"id": "company", "name": "The Island Company", "side": "gone",
		"about": "The masters who settled the island and never came back. Their seal is still on pay chests buried along the coast.",
		"wants": "Unknown. Their ships stopped coming and nobody ever learned why.",
		"in_game": "Company ruins, the granary, hidden pay chests (treasure hoards on the islets)."},
	{"id": "the_dark", "name": "The Dark", "side": "against",
		"about": "Not a faction: the night itself, and the wolves that come with it. They fear fire.",
		"wants": "Nothing but to hunt.",
		"in_game": "Night, wolves (grey, timber, dire), the cold of winter."},
]

## The story's people. `bound`: what plays them in the game: an existing
## settler or soldier (who is picked), the raider chiefs, a voice in the
## lore, or the shrines. 16C (dialogue) will give them their lines; `voice`
## is how they speak, for that.
const CHARACTERS := [
	{"id": "keeper", "name": "Ione Marr, the last keeper", "faction": "keepers", "role": "The voice of the old light: her log at the lighthouses, her ledger (chapter IV).",
		"bound": {"kind": "lore"}, "voice": "Plain, tired, stubborn. Writes in the present tense."},
	{"id": "steward", "name": "The Steward", "faction": "settlers", "role": "The first settler to join your village. They speak for the settlers and keep the village's stores.",
		"bound": {"kind": "settler", "pick": "first"}, "voice": "Practical, wary, warm once trusted."},
	{"id": "captain", "name": "Your captain", "faction": "keepers", "role": "Your most experienced soldier: leads the company that breaks the Red Sail (chapter V).",
		"bound": {"kind": "soldier", "pick": "highest_rank"}, "voice": "Few words. A soldier's."},
	{"id": "varrow", "name": "Hask Varrow of the Red Sail", "faction": "red_sail", "role": "The wreckers' master: lights the false fires; never ashore. His captains are the raider chiefs.",
		"bound": {"kind": "raider_chief"}, "voice": "Mocking, patient. Speaks through his captains and the notes they leave."},
	{"id": "quiet", "name": "The Quiet Stones", "faction": "keepers", "role": "The shrines: old stones where the island feels still. They point the way (side quests) and steady you.",
		"bound": {"kind": "shrine"}, "voice": "No words; what you feel there."},
]

## The chapters. The prologue is 12B's main objectives (no quest); I to VI are
## 12C's main quests in order. intro: the briefing (read in the Quest log, its
## hook on the chapter card); ending: read when it's done. In texts, {place},
## {camp}, {steward} and {captain} are filled in by main.gd.
const CHAPTERS := [
	{"id": "prologue", "quest": "", "number": "Prologue", "title": "The Strange Shore",
		"hook": "You wake on the shore of a wreck with nothing.",
		"intro": "Your ship made for a light in the storm. It was a false one. The rocks took the ship, and the sea left you on a strange shore with nothing. Get through the first nights: wood, stone, fire, a roof. The island will show you the rest.",
		"ending": "You've lived ten days on Lantern Skerry. You have walls, a forge, people. Beyond them, the island is full of ruins, and somebody burned them.",
		"leads": ["forager", "wolf_hunter", "smoke_and_salt"]},
	{"id": "ch1", "quest": "ashes_of_the_watch", "number": "I", "title": "Ashes of the Watch",
		"hook": "Smoke once rose from a watch on this shore. Find out what's left.",
		"intro": "The settlers built watchtowers along the coast to watch for the Company's ships and to warn of the rocks. {place} was one of them. It burned. Find out what's left of it, then keep a watch of your own: fires and walls, so the dark knows someone is still here.",
		"ending": "In the ash of {place} you found the watch's last report: false fires seen on the rocks, and a ship with a red sail. Someone burned the watch so nobody could warn the ships.",
		"leads": ["keepers_light", "watchtower"]},
	{"id": "ch2", "quest": "wreckers_tide", "number": "II", "title": "Wreckers' Tide",
		"hook": "Ships don't run aground here by chance.",
		"intro": "{place} didn't run aground in a storm. The wreckers lit a fire where no harbour is, and she steered for it. They stripped her and they're camped close by, at {camp}. Break them, and build a dock: a safe harbour for anyone who still sails these waters.",
		"ending": "The wreckers at {camp} are broken. Among their things: a red sailcloth, and a tally of ships taken going back years. This wasn't one band of thieves. Someone leads them.",
		"leads": ["seafarer", "chieftain"]},
	{"id": "ch3", "quest": "the_last_light", "number": "III", "title": "The Last Light",
		"hook": "The lighthouse stands dark. Light it, and hold it through the night.",
		"intro": "{place} has been dark since the last keeper died. Climb it and read her log. Then hold it through a night against whatever comes out of the dark. If the light burns again, every ship and every castaway on the island will know someone still keeps it.",
		"ending": "The light burns again. In the keeper's log, her last words: \"The ledger is hidden where the Company kept its books. Whoever reads it will know who to blame.\"",
		"leads": ["keepers_light", "pilgrim"]},
	{"id": "ch4", "quest": "keepers_ledger", "number": "IV", "title": "The Keeper's Ledger",
		"hook": "The last keeper hid a ledger. It names the wreckers' master.",
		"intro": "Ione Marr, the last keeper, wrote everything down: every ship that came, every false light on the rocks, every settler she sheltered. She hid her ledger at {place}. Find it, keep it under lock in your treasury, and make your village a place the scattered settlers will come to. {steward} will help you keep the stores.",
		"ending": "The ledger names him: Hask Varrow, master of the Red Sail. Twenty years of false lights, and every ship he took is written down. The settlers who came to your light have heard the name before. They're afraid of it.",
		"leads": ["harvest_home", "gold_seeker"]},
	{"id": "ch5", "quest": "the_red_sail", "number": "V", "title": "The Red Sail",
		"hook": "Varrow's captains hold the island. Break them.",
		"intro": "Varrow never comes ashore. His captains do. Their men keep a store at {place}, and they hold {camp}. Raise a company of soldiers, with {captain} at its head, and break Varrow's captains one by one. Without them he has no hands on the island.",
		"ending": "Varrow's captains are broken, and his store at {place} is yours. A note was left on a captain's body, in a careful hand: \"Keep your little light, keeper. The sea is wide and the nights are long. I will come for it myself.\"",
		"leads": ["chieftain", "watchtower"]},
	{"id": "ch6", "quest": "keepers_of_the_light", "number": "VI", "title": "Keepers of the Light",
		"hook": "Varrow comes for the light himself. Hold it.",
		"intro": "Varrow is coming for the light, and every raider he has left is coming with him. Raise a fire the whole coast can see, set torches round your home, and hold it. The Red Sail's last tide is coming. Keep the light burning to the twentieth day, and it will never go dark again.",
		"ending": "The Red Sail's last tide broke on your walls. Varrow's red sail was seen once more, far out, turning away. The light holds. Ships will see it, and they'll steer for home and not for the rocks. You are the keeper now.",
		"leads": ["watchtower", "chieftain"]},
]

# ---------- State ----------

var seen := {}     # chapter id -> true: its introduction card shown
var ended := {}    # chapter id -> true: its ending shown
var names := {}    # chapter id -> {"place", "camp"}: its places' names (kept for its ending, once the quest forgets them)


static func chapter(id: String) -> Dictionary:
	for c in CHAPTERS:
		if c["id"] == id:
			return c
	return {}


static func chapter_of_quest(quest_id: String) -> Dictionary:
	if quest_id == "":
		return {}
	for c in CHAPTERS:
		if c["quest"] == quest_id:
			return c
	return {}


## The chapters that are quests (I to VI), in order.
static func quest_chapters() -> Array:
	return CHAPTERS.filter(func(c): return c["quest"] != "")


## Chapter number (1..) of a main quest, and how many there are: [n, of].
static func number_of(quest_id: String) -> Array:
	var qc := quest_chapters()
	for i in qc.size():
		if qc[i]["quest"] == quest_id:
			return [i + 1, qc.size()]
	return [0, qc.size()]


static func faction(id: String) -> Dictionary:
	for f in FACTIONS:
		if f["id"] == id:
			return f
	return {}


static func character(id: String) -> Dictionary:
	for c in CHARACTERS:
		if c["id"] == id:
			return c
	return {}


## Where the story is, read from the quests (12C) and objectives (12B):
## {"chapter": id, "status": "under way"/"next"/"done"/"prologue"}. The
## prologue runs until chapter I begins (12C starts it at once, so the
## prologue's objectives run alongside it).
static func where(quests: RefCounted) -> Dictionary:
	if quests == null:
		return {"chapter": "prologue", "status": "prologue"}
	var cur: String = quests.current_main()
	if cur != "":
		return {"chapter": str(chapter_of_quest(cur).get("id", "")), "status": "under way"}
	var nxt: String = quests.next_main()
	if nxt != "":
		return {"chapter": str(chapter_of_quest(nxt).get("id", "")), "status": "next"}
	return {"chapter": "ch6", "status": "done"}


# ---------- Saving ----------

func to_dict() -> Dictionary:
	return {"v": VERSION, "seen": seen.keys(), "ended": ended.keys(), "names": names.duplicate(true)}


## From saved data, repaired: known chapters only. Nothing saved (before 16A):
## the chapters `done_chapters` (read from the quests) count as seen and
## ended, so a returning player isn't shown old chapters again; the one under
## way is shown once.
static func from_dict(d: Variant, done_chapters: Array = []) -> RefCounted:
	var s = load("res://scripts/story.gd").new()
	if typeof(d) != TYPE_DICTIONARY:
		for id in done_chapters:
			s.seen[id] = true
			s.ended[id] = true
		return s
	for k in ["seen", "ended"]:
		var arr: Variant = d.get(k, [])
		if typeof(arr) == TYPE_ARRAY:
			for id in arr:
				if typeof(id) == TYPE_STRING and not chapter(id).is_empty():
					(s.seen if k == "seen" else s.ended)[id] = true
	var nm: Variant = d.get("names", {})
	if typeof(nm) == TYPE_DICTIONARY:
		for id in nm:
			var v: Variant = nm[id]
			if typeof(id) == TYPE_STRING and not chapter(id).is_empty() and typeof(v) == TYPE_DICTIONARY:
				s.names[id] = {"place": str(v.get("place", "")).left(64), "camp": str(v.get("camp", "")).left(64)}
	return s
