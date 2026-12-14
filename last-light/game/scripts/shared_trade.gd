## MP7 (MULTIPLAYER_MP7_SHARED_INVENTORY_AND_TRADING.md): trading and giving
## between players in a room. The room runs it (server/src/room_trade.js); this
## is the game's side:
## - the Party screen's Trade and Give beside each player start one;
## - a request from someone else asks you (Trade / Decline);
## - the trade screen is the storage screen (your pack on the left, your offer on
##   the right; drag, double-click or right-click to choose how many), with their
##   offer, who has confirmed, and Confirm / Cancel; closing it cancels;
## - when both have confirmed, the room asks your game whether you still hold your
##   offer (tc), then tells each game what to add and take away (tx). Each trade
##   is applied once (its id is kept in the save, "mp_trades"), said to the room
##   (tk), and the game saves at once (to the cloud too), so it's kept.
## Your pack stays yours: nothing here writes it but a trade the room has made.
extends Node

const KEEP_IDS := 16

var net: Node
var main: Node
var log_lines := false

var supported := false        # the room runs trades (it sent "lg" on joining)
var room_count := {}          # your pack as the room counts it
var trade := {}               # the trade you're in (the room's last word on it), or {}
var gift_to := -1             # the seat you're giving to (the screen open in gift mode), or -1
var draft := {}               # what you're putting up (sent as you change it; a gift's until "Give")
var _req := 0
var _pending := {}            # r -> {o, msg}
var _retry := {}              # requests refused for want of resources: sent again once the room has read your save
var _screen := false          # the trade screen is open (closing it cancels)

var stats := {"last_refusal": "", "asked": 0, "done": 0, "gifts_sent": 0, "received": 0, "refused": 0, "checks": 0, "applied": 0, "repeats_ignored": 0}


func attach(client: Node, game: Node) -> void:
	net = client
	main = game
	net.message_received.connect(_on_message)
	net.closed.connect(func(_c: String, _t: String) -> void:
		supported = false
		trade = {}
		_close_screen())


func _me() -> int:
	return int(net.you.get("n", 0))


func _name_of(n: int) -> String:
	for m in net.lobby.get("members", []):
		if int(m.get("n", 0)) == n:
			return str(m.get("name", "someone"))
	return "someone"


func _next_r() -> int:
	var now := int((Time.get_unix_time_from_system() - 1735689600.0) * 10.0)
	_req = maxi(_req + 1, now)
	return _req


func _send(msg: Dictionary, paced := false, saved := false) -> bool:
	msg["r"] = _next_r()
	if not net.send_message(msg):
		main.hud.toast("Not connected to the room.")
		return false
	_pending[msg["r"]] = {"o": str(msg.get("o", msg["t"])), "msg": msg, "paced": paced, "saved": saved}
	return true


# ---------- What the player does ----------

## Ask the player in seat `n` to trade.
func ask(n: int) -> void:
	if not supported:
		main.hud.toast("This room doesn't trade yet.")
		return
	if not trade.is_empty():
		main.hud.toast("You're already trading.")
		return
	if _send({"t": "tr", "o": "ask", "n": n}):
		stats["asked"] += 1
		main.hud.toast("Asking %s to trade..." % _name_of(n))


func accept() -> void:
	if not trade.is_empty():
		_send({"t": "tr", "o": "accept", "id": int(trade["id"])})


func decline() -> void:
	if not trade.is_empty():
		_send({"t": "tr", "o": "decline", "id": int(trade["id"])})


func cancel() -> void:
	if not trade.is_empty() and str(trade.get("st", "")) != "checking":
		_send({"t": "tr", "o": "cancel", "id": int(trade["id"])})


func confirm() -> void:
	if not trade.is_empty():
		_send({"t": "tr", "o": "confirm", "id": int(trade["id"]), "ov": int(trade.get("ov", 0))})


## Give to the player in seat `n`: the screen opens in gift mode.
func open_gift(n: int) -> void:
	if not supported:
		main.hud.toast("This room doesn't trade yet.")
		return
	if not trade.is_empty():
		main.hud.toast("Finish your trade first.")
		return
	gift_to = n
	draft = {}
	_show()


func give(n: int, items: Dictionary) -> bool:
	if items.is_empty():
		return false
	return _send({"t": "gv", "n": n, "it": items})


func _set_offer(items: Dictionary) -> void:
	draft = items
	if gift_to >= 0:
		_show()
		return
	if not trade.is_empty() and str(trade.get("st", "")) == "open":
		_send({"t": "tr", "o": "offer", "id": int(trade["id"]), "it": items})


# ---------- The room ----------

func _on_message(m: Dictionary) -> void:
	match str(m.get("t", "")):
		"lg":
			supported = true
			room_count = m.get("i", {})
		"tw":
			_on_trade(m)
		"ta":
			_on_answer(m)
		"tc":
			_on_check(m)
		"tx":
			_on_exchange(m)
		"kk":
			if m.has("lg"):
				room_count = m.get("lg", {})
			for r in _retry.keys():
				var msg: Dictionary = (_retry[r] as Dictionary).duplicate()
				_retry.erase(r)
				msg.erase("r")
				get_tree().create_timer(0.3).timeout.connect(_send.bind(msg, false, true))


func _mine_side() -> String:
	return "a" if int(trade.get("a", -1)) == _me() else "b"


func _other_seat() -> int:
	return int(trade.get("b", 0)) if _mine_side() == "a" else int(trade.get("a", 0))


func _on_trade(m: Dictionary) -> void:
	var st := str(m.get("st", ""))
	var was := trade.duplicate()
	trade = m.duplicate()
	if str(m.get("k", "")) == "gift":
		if st == "closed":
			trade = {}
			if int(m.get("done", 0)) == 0 and int(m.get("a", 0)) == _me():
				main.hud.toast("The gift didn't go: %s" % _why(str(m.get("w", ""))))
		elif st != "closed":
			trade = {}   # (a gift isn't a trade you're in: nothing to show while it's checked)
		return
	if st == "closed":
		trade = {}
		_close_screen()
		if int(m.get("done", 0)) == 1:
			return   # (the exchange itself says what changed)
		var w := str(m.get("w", ""))
		var who := _name_of(int(m.get("b", 0)) if int(m.get("a", 0)) == _me() else int(m.get("a", 0)))
		main.hud.toast({"declined": "%s declined to trade." % who, "cancelled": "The trade with %s was called off." % who,
			"expired": "The trade with %s ran out of time." % who, "away": "%s has gone: the trade is off." % who,
			"no_answer": "The trade with %s didn't go through (no answer)." % who}.get(w, "The trade is off."))
		return
	var mine := _mine_side()
	draft = (m.get("o" + mine, {}) as Dictionary).duplicate()
	if st == "asked" and int(m.get("b", 0)) == _me() and was.is_empty():
		# Someone asks you.
		main.hud.open_dialog("%s wants to trade" % str(m.get("an", "Someone")),
			"Trade items from your pack with %s? You both see each other's offer and must both confirm." % str(m.get("an", "them")),
			PackedStringArray(["Trade", "Decline"]), func(choice: int, _text: String) -> void:
				if choice == 0:
					accept()
				else:
					decline())
		return
	if m.has("w") and str(m.get("w", "")) != "":
		main.hud.toast(_why(str(m["w"])))
	if st in ["asked", "open", "checking"]:
		_show()


func _on_answer(m: Dictionary) -> void:
	var r := int(m.get("r", -1))
	var p: Dictionary = _pending.get(r, {})
	_pending.erase(r)
	if int(m.get("ok", 0)) == 1:
		if str(p.get("o", "")) == "gv":
			stats["gifts_sent"] += 1
			gift_to = -1
			draft = {}
			_close_screen()
		return
	stats["refused"] += 1
	var w := str(m.get("w", ""))
	stats["last_refusal"] = "%s: %s" % [p.get("o", "?"), w]
	if w == "too_fast" and not p.is_empty() and not bool(p.get("paced", false)):
		# (the room takes one trade request per player each 150 ms: again, a moment later)
		var again: Dictionary = (p["msg"] as Dictionary).duplicate()
		again.erase("r")
		get_tree().create_timer(0.25).timeout.connect(_send.bind(again, true, bool(p.get("saved", false))))
		return
	if w == "not_enough" and not p.is_empty() and not bool(p.get("saved", false)):
		# The room counts too little: it goes by your last save. Save, then try again once.
		_retry[r] = (p["msg"] as Dictionary).duplicate()
		main.mp_save_for_room()
		main.hud.toast("The room counts too little in your pack for that (it goes by your last save). Saving, then trying again...")
		return
	if w != "old_request":
		main.hud.toast(_why(w))
	if str(p.get("o", "")) == "ask":
		trade = {}


## The room asks: do you still hold your offer?
func _on_check(m: Dictionary) -> void:
	stats["checks"] += 1
	var ok := true
	var it: Dictionary = m.get("it", {})
	for k in it:
		if main.player.count(k) < int(it[k]):
			ok = false
	net.send_message({"t": "tv", "q": int(m.get("q", 0)), "ok": 1 if ok else 0})


## A trade or gift done: what to add to and take from your pack. Once per id.
func _on_exchange(m: Dictionary) -> void:
	var id := str(m.get("id", ""))
	if m.has("lg"):
		room_count = m.get("lg", {})
	if id == "" or main.mp_trades.has(id):
		stats["repeats_ignored"] += 1 if id != "" else 0
		net.send_message({"t": "tk", "x": id})
		return
	var d: Dictionary = m.get("d", {})
	var got := {}
	var gave := {}
	for k in d:
		var n := int(d[k])
		if n > 0:
			main.player.add_item(k, n)
			got[k] = n
		elif n < 0:
			main.player.add_item(k, -mini(-n, main.player.count(k)))
			gave[k] = -n
	main.mp_trades.append(id)
	while main.mp_trades.size() > KEEP_IDS:
		main.mp_trades.pop_front()
	stats["applied"] += 1
	if got.is_empty() == false and gave.is_empty() and str(m.get("k", "")) == "gift":
		stats["received"] += 1
	net.send_message({"t": "tk", "x": id})
	main.save_game(false, true)   # (kept: locally and in the cloud, at once)
	var who := _name_of(int(m.get("n", 0)))
	if str(m.get("k", "")) == "gift":
		main.hud.toast(("%s gave you %s." % [who, main._items_text(got)]) if not got.is_empty() else "You gave %s %s." % [who, main._items_text(gave)])
	else:
		stats["done"] += 1
		main.hud.toast("Traded with %s: you gave %s and got %s." % [who, main._items_text(gave) if not gave.is_empty() else "nothing",
			main._items_text(got) if not got.is_empty() else "nothing"])
	if log_lines:
		print("NET_TRADE applied %s %s" % [id, JSON.stringify(d)])
	if main.hud.is_inventory_open() and not _screen:
		main._open_inventory()


static func _why(w: String) -> String:
	return {"no_such_player": "They aren't here.", "not_yourself": "You can't trade with yourself.", "busy": "You're already trading.",
		"they_are_busy": "They're trading with someone else.", "not_enough": "You don't have that much.", "unknown_item": "That can't be traded.",
		"offer_changed": "The offers changed: look again, then confirm.", "nothing_offered": "Nobody has offered anything.",
		"not_in_pack": "Someone no longer holds what they offered: look again, then confirm.", "they_lack": "They no longer have what they offered.",
		"no_room": "That's more than a pack can hold.", "too_late": "It's being exchanged already.", "too_fast": "Not so fast.",
		"not_now": "Not now.", "not_started": "The game hasn't started.", "no_such_trade": "That trade is over."}.get(w, w)


# ---------- The trade screen (the storage screen) ----------

func _show() -> void:
	_screen = true
	main.hud.show_storage(_model(), _on_screen)


func _close_screen() -> void:
	if _screen:
		_screen = false
		if main.hud.is_inventory_open():
			main.hud.close_inventory()


func _process(_delta: float) -> void:
	# Closing the screen (Esc, the close button) calls the trade off, or drops a gift.
	if _screen and not main.hud.is_inventory_open():
		_screen = false
		if gift_to >= 0:
			gift_to = -1
			draft = {}
		elif not trade.is_empty() and str(trade.get("st", "")) in ["asked", "open"]:
			cancel()


func _model() -> Dictionary:
	var pack := []
	for item in main.player.inventory:
		var left: int = main.player.count(item) - int(draft.get(item, 0))
		if left > 0:
			pack.append({"id": item, "name": str(main.ITEM_NAMES.get(item, item)).capitalize(), "count": left})
	var store := []
	for item in draft:
		if int(draft[item]) > 0:
			store.append({"id": item, "name": str(main.ITEM_NAMES.get(item, item)).capitalize(), "count": int(draft[item])})
	var m := {"pack": pack, "store": store, "accepts": main.ITEM_NAMES.keys(), "refuse": "That can't be traded.",
		"store_title": "Your gift" if gift_to >= 0 else "Your offer", "store_short": "your gift" if gift_to >= 0 else "your offer",
		"store_icon": "saddlebag", "info": [], "buttons": [], "locked": ""}
	if gift_to >= 0:
		m["title"] = "Give to %s" % _name_of(gift_to)
		m["about"] = "Put in what to give, then Give. It leaves your pack once the room has checked you hold it."
		m["buttons"] = [{"label": "Give", "action": "give", "enabled": not draft.is_empty()}, {"label": "Cancel", "action": "close"}]
		return m
	var other := _other_seat()
	var mine := _mine_side()
	var theirs: Dictionary = trade.get("ob" if mine == "a" else "oa", {})
	var st := str(trade.get("st", ""))
	var i_ok := int(trade.get("c" + mine, 0)) == 1
	var they_ok := int(trade.get("cb" if mine == "a" else "ca", 0)) == 1
	m["title"] = "Trade with %s" % _name_of(other)
	m["about"] = {"asked": "Waiting for %s to accept..." % _name_of(other),
		"open": "Put in what you offer. When you both like what you see, both confirm. Any change unconfirms both.",
		"checking": "Both confirmed: exchanging..."}.get(st, "")
	m["info"] = [{"name": "%s offers" % _name_of(other), "value": main._items_text(theirs) if not theirs.is_empty() else "nothing yet"},
		{"name": "You", "value": "confirmed" if i_ok else "not confirmed"},
		{"name": _name_of(other), "value": "confirmed" if they_ok else "not confirmed"}]
	if st != "open":
		m["locked"] = "Nothing can change now." if st == "checking" else "Not open yet."
	m["buttons"] = [{"label": "Confirm", "action": "confirm", "enabled": st == "open" and not i_ok and not (draft.is_empty() and theirs.is_empty())},
		{"label": "Cancel", "action": "close", "enabled": st != "checking"}]
	return m


func _on_screen(action: String) -> void:
	var parts := action.split(":")
	match parts[0]:
		"move":
			if parts.size() < 4:
				return
			var item := parts[2]
			var n := int(parts[3])
			var d := draft.duplicate()
			if parts[1] == "in":
				n = mini(n, main.player.count(item) - int(d.get(item, 0)))
				if n <= 0:
					return
				d[item] = int(d.get(item, 0)) + n
			else:
				d[item] = maxi(0, int(d.get(item, 0)) - n)
				if int(d[item]) == 0:
					d.erase(item)
			_set_offer(d)
			if gift_to < 0:
				_show()
		"confirm":
			confirm()
		"give":
			give(gift_to, draft)
		"close":
			_close_screen()
			if gift_to >= 0:
				gift_to = -1
				draft = {}
			else:
				cancel()
