## Phase 16C (GRAPHICS_PHASE_16C_NPC_DIALOGUE.md): conversations. Pure rules
## and state, no nodes.
##
## A conversation is a small graph of nodes, made for one NPC when you speak to
## them (main.gd's _talk_* builds it from dialogue_content.gd and the game's
## state; new NPCs are new builders over the same runner). A node:
##   {"speaker": who says it ("" = the narrator), "text": what's said,
##    "choices": [{"text": your answer, "to": the next node ("" ends it),
##                 "do": an action for main.gd to carry out first ("" none),
##                 "note": what it will do, shown with it ("Accept the quest")}],
##    "to": the next node when it has no choices ("" ends it)}
## Choosing runs the choice's action (main.gd does it through the game's own
## systems: a quest accepted, handed in, a reward claimed) and goes on; the
## action may rebuild the nodes (what's left to say has changed).
##
## The memory (saved, per player): whom you've met and when, the lines you've
## heard (so they aren't said again and again), and the quests you turned down
## and on which day (asked again the next day). Nothing here decides a quest
## or pays a reward: those stay 12C's and 12A's.
extends RefCounted

const VERSION := 1
const MAX_HEARD := 400

# ---------- A conversation ----------

var nodes := {}       # id -> node
var at := ""          # the node being said ("" when it's over)
var npc_key := ""     # whom it's with ("settler:Wenna", "soldier:Aldo")
var said: Array = []  # [speaker, text] lines said, in order (for the tests)


static func conversation(p_nodes: Dictionary, start: String, key: String) -> RefCounted:
	var c = load("res://scripts/dialogue.gd").new()
	c.nodes = p_nodes
	c.npc_key = key
	c.go(start)
	return c


func node() -> Dictionary:
	return nodes.get(at, {})


func is_over() -> bool:
	return at == "" or not nodes.has(at)


## Goes to node `id` ("" ends the conversation).
func go(id: String) -> void:
	at = id if nodes.has(id) else ""
	if at != "":
		var n: Dictionary = nodes[at]
		said.append([str(n.get("speaker", "")), str(n.get("text", ""))])


## The answers you can give now: the node's choices, or "Continue" on to its
## next node, or "Goodbye" at the end.
func choices() -> Array:
	if is_over():
		return []
	var n := node()
	var ch: Array = n.get("choices", [])
	if not ch.is_empty():
		return ch
	var nxt := str(n.get("to", ""))
	return [{"text": "Continue" if nxt != "" else "Goodbye", "to": nxt, "do": "", "note": ""}]


## Choice `i`: returns it (its "do" is for main.gd to carry out), and moves on
## to where it leads. An index out of range changes nothing (returns {}).
func choose(i: int) -> Dictionary:
	var ch := choices()
	if i < 0 or i >= ch.size():
		return {}
	var c: Dictionary = ch[i]
	go(str(c.get("to", "")))
	return c


## Ends the conversation (Esc, walking away, a danger).
func end() -> void:
	at = ""


# ---------- The memory (saved) ----------

var met := {}        # npc key -> the day you first spoke
var heard := {}      # line id -> true
var declined := {}   # quest id -> the day you turned it down


## A line from `variants` for `npc` on topic `topic`: one not heard yet if
## there is one (then it's heard), else one picked by the NPC's name, so the
## same NPC doesn't change its story. Returns [line, was it new].
func pick(topic: String, npc: String, variants: Array) -> Array:
	if variants.is_empty():
		return ["", false]
	var start := absi(hash(npc + topic)) % variants.size()
	for k in variants.size():
		var i := (start + k) % variants.size()
		var id := "%s:%d" % [topic, i]
		if not heard.has(id):
			if heard.size() < MAX_HEARD:
				heard[id] = true
			return [str(variants[i]), true]
	return [str(variants[start]), false]


func was_declined_today(quest_id: String, day: int) -> bool:
	return int(declined.get(quest_id, -1)) == day


func to_dict() -> Dictionary:
	return {"v": VERSION, "met": met.duplicate(), "heard": heard.keys(), "declined": declined.duplicate()}


## From saved data, repaired: whole days, short keys, at most MAX_HEARD lines.
## Nothing saved (before 16C): you've met nobody yet.
static func from_dict(d: Variant) -> RefCounted:
	var s = load("res://scripts/dialogue.gd").new()
	if typeof(d) != TYPE_DICTIONARY:
		return s
	var m: Variant = d.get("met", {})
	if typeof(m) == TYPE_DICTIONARY:
		for k in m:
			if typeof(k) == TYPE_STRING and k.length() <= 64 and typeof(m[k]) in [TYPE_INT, TYPE_FLOAT] and int(m[k]) >= 0:
				s.met[k] = int(m[k])
	var h: Variant = d.get("heard", [])
	if typeof(h) == TYPE_ARRAY:
		for id in h:
			if typeof(id) == TYPE_STRING and id.length() <= 64 and s.heard.size() < MAX_HEARD:
				s.heard[id] = true
	var dc: Variant = d.get("declined", {})
	if typeof(dc) == TYPE_DICTIONARY:
		for k in dc:
			if typeof(k) == TYPE_STRING and k.length() <= 64 and typeof(dc[k]) in [TYPE_INT, TYPE_FLOAT]:
				s.declined[k] = int(dc[k])
	return s
