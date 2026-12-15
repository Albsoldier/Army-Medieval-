## MP8: a persistent world's session (MULTIPLAYER_MP8_PERSISTENT_WORLDS.md).
##
## The room loads the world from the server's database when it's opened, keeps
## it while you play and saves it (every few seconds while something changed,
## and when everyone has left). This game only listens and confirms:
##   wi   which world this is (its id, name, seed, saved version, and how many
##        changed cells and buildings it holds); checked against this island's seed
##   wk   sent back once the world is shown: what this game loaded (the room
##        sends it again if it doesn't match: wko)
##   wsv  the room saved the world (its version), or couldn't (retrying, or
##        someone else's newer save: then it stops saving)
## Nothing here changes the world: the room and the shared_* nodes do.
extends Node

var net: Node
var main: Node
var log_lines := false

var info := {}          # the last "wi"
var acked := false
var stats := {"wi": 0, "wk_sent": 0, "wko_ok": 0, "wko_bad": 0, "saves": 0, "save_errors": 0, "version": -1, "seed_ok": true}
var _told_retry := false


func attach(client: Node, game: Node) -> void:
	net = client
	main = game
	net.message_received.connect(_on_message)


func _on_message(m: Dictionary) -> void:
	match str(m.get("t", "")):
		"wi":
			info = m
			acked = false
			stats["wi"] += 1
			stats["version"] = int(m.get("wv", 0))
			stats["seed_ok"] = int(m.get("seed", 0)) == main.WORLD_SEED
			if not stats["seed_ok"]:
				main.hud.notify("This world was made on another island; what you see may not match it.", "warning")
			if int(m.get("wd", 0)) == 1 and main.shared_world != null:
				main.shared_world.items_ready = false   # (the chests' contents the room kept come next)
			if not m.has("again"):
				var when := ""
				if float(m.get("saved_at", 0)) > 0.0:
					when = ", last saved %s" % Time.get_datetime_string_from_unix_time(int(float(m["saved_at"]) / 1000.0), true).left(16)
				main.hud.notify("World: %s%s." % [str(m.get("name", "")), when], "success")
			if log_lines:
				print("NET_WORLDS wi %s v%d np=%d nb=%d wd=%d seed_ok=%s%s" % [str(m.get("id", "")), int(m.get("wv", 0)), int(m.get("np", 0)),
					int(m.get("nb", 0)), int(m.get("wd", 0)), stats["seed_ok"], " again" if m.has("again") else ""])
		"wko":
			if int(m.get("bad", 0)) == 1:
				stats["wko_bad"] += 1
			else:
				stats["wko_ok"] += 1
			if log_lines:
				print("NET_WORLDS wko v%d %s" % [int(m.get("wv", 0)), "MISMATCH" if int(m.get("bad", 0)) == 1 else "ok"])
		"wsv":
			var err := str(m.get("err", ""))
			if err == "":
				stats["saves"] += 1
				stats["version"] = int(m.get("v", 0))
				_told_retry = false
			else:
				stats["save_errors"] += 1
				if err in ["conflict", "lease_lost"]:
					main.hud.notify("This world was saved from somewhere else since; changes made here can't be saved.", "warning")
				elif not _told_retry:
					_told_retry = true
					main.hud.toast("The world can't be saved right now; the room keeps trying.")
			if log_lines:
				print("NET_WORLDS wsv v%d %s" % [int(m.get("v", 0)), err if err != "" else "saved"])


func _process(_delta: float) -> void:
	if info.is_empty() or acked or main.shared_props == null or main.shared_building == null:
		return
	var np: int = main.shared_props.last_snapshot_rows
	var nb: int = main.shared_building.last_rows
	if np < 0 or nb < 0:
		return
	acked = true
	net.send_message({"t": "wk", "wv": int(info.get("wv", 0)), "np": np, "nb": nb})
	stats["wk_sent"] += 1
	if log_lines:
		print("NET_WORLDS wk v%d np=%d nb=%d" % [int(info.get("wv", 0)), np, nb])
