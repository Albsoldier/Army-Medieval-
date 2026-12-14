## MP1: the developer network panel. Connection state, room, players, round
## trip, messages and bytes each way, reconnect attempts and recent errors.
##
## Off for players. It exists only when ?netdebug=1 (or --netdebug=1) is asked
## for AND the build allows developer tools: a debug build, or the project
## setting last_light/debug/net_debug (false by default). A release export
## therefore never shows it, whatever the URL says. F4 hides and shows it.
extends CanvasLayer

const REFRESH := 0.25

var net: Node   # the NetClient
var sync: Node  # MP2: remote_players.gd (null before MP2 or in tests)
var building: Node  # MP6: shared_building.gd (null before MP6 or in tests)
var _label: Label
var _panel: PanelContainer
var _refresh := 0.0
var _last := {"sent": 0, "received": 0, "bytes_sent": 0, "bytes_received": 0, "t": 0.0}
var _rate := {"sent": 0.0, "received": 0.0, "up": 0.0, "down": 0.0}


static func allowed() -> bool:
	return OS.is_debug_build() or bool(ProjectSettings.get_setting("last_light/debug/net_debug", false))


static func requested() -> bool:
	if "--netdebug=1" in OS.get_cmdline_user_args():
		return true
	if not OS.has_feature("web"):
		return false
	var v: Variant = JavaScriptBridge.eval("new URLSearchParams(window.location.search).get('netdebug') || ''", true)
	return typeof(v) == TYPE_STRING and str(v) == "1"


static func enabled() -> bool:
	return allowed() and requested()


func _init(client: Node = null) -> void:
	net = client


func _ready() -> void:
	layer = 120
	_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.06, 0.04, 0.82)
	sb.border_color = Color(0.72, 0.58, 0.32, 0.9)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	_panel.add_theme_stylebox_override("panel", sb)
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.anchor_left = 1.0
	_panel.anchor_right = 1.0
	_panel.offset_left = -300
	_panel.offset_right = -10
	_panel.offset_top = 70
	add_child(_panel)
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 12)
	_label.add_theme_color_override("font_color", Color(0.93, 0.88, 0.76))
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_panel.add_child(_label)
	_update()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F4:
		visible = not visible


func _process(delta: float) -> void:
	_refresh -= delta
	if _refresh > 0.0:
		return
	_refresh = REFRESH
	_update()


## The panel's text (also used by tests).
func text() -> String:
	if net == null:
		return "Network: off"
	var s: Dictionary = net.stats
	var now := Time.get_ticks_msec() / 1000.0
	var dt := now - float(_last["t"])
	if dt >= 1.0:
		_rate["sent"] = (int(s["sent"]) - int(_last["sent"])) / dt
		_rate["received"] = (int(s["received"]) - int(_last["received"])) / dt
		_rate["up"] = (int(s["bytes_sent"]) - int(_last["bytes_sent"])) / dt
		_rate["down"] = (int(s["bytes_received"]) - int(_last["bytes_received"])) / dt
		_last = {"sent": s["sent"], "received": s["received"], "bytes_sent": s["bytes_sent"],
			"bytes_received": s["bytes_received"], "t": now}
	var lines := PackedStringArray()
	lines.append("NETWORK (dev)  F4 hides")
	lines.append("State: %s" % net.state_name())
	lines.append("Room: %s" % (net.room if net.room != "" else "-"))
	var away := 0
	for m in net.members:
		if bool(m.get("away", false)):
			away += 1
	lines.append("Players: %d / 8%s" % [net.members.size(), (" (%d away)" % away) if away > 0 else ""])
	if not net.you.is_empty():
		lines.append("You: %s  (seat %d, id %s)" % [str(net.you.get("name", "?")), int(net.you.get("n", 0)),
			str(net.you.get("id", "?")).left(12)])
	var rtt := float(s["rtt_ms"])
	lines.append("Ping: %s (avg %s)" % ["-" if rtt < 0.0 else "%.0f ms" % rtt,
		"-" if float(s["rtt_avg_ms"]) < 0.0 else "%.0f ms" % float(s["rtt_avg_ms"])])
	lines.append("Messages: %d sent, %d received" % [int(s["sent"]), int(s["received"])])
	lines.append("Rate: %.1f/s out, %.1f/s in, %d B/s up, %d B/s down" % [_rate["sent"], _rate["received"], int(_rate["up"]), int(_rate["down"])])
	lines.append("Reconnects: %d (attempt %d)" % [int(s["reconnects"]), int(s["attempt"])])
	if float(s["connect_ms"]) >= 0.0:
		lines.append("Joined in: %.0f ms" % float(s["connect_ms"]))
	if sync != null:
		var ss: Dictionary = sync.stats
		lines.append("Remote players: %d  %s" % [sync.remote_count(), str(sync.seats())])
		lines.append("Moves: %.1f/s sent, %.1f/s received%s" % [float(ss["send_rate"]), float(ss["recv_rate"]),
			"" if net.movement_supported else "  (room doesn't take movement)"])
		lines.append("Interp: %d ms behind, buffer %.1f, extrapolating %d, waiting %d" % [int(sync.delay_ms),
			float(ss["buffer_avg"]), int(ss["extrapolating"]), int(ss["holding"])])
		lines.append("Update age: %.0f ms; snaps %d; late %d; refused %d" % [float(ss["last_lag_ms"]), int(ss["snaps"]),
			int(ss["late_dropped"]), int(s.get("mv_refused", 0))])
	if building != null and building.supported:
		var bs: Dictionary = building.stats
		lines.append("Settlement: %d buildings (v%d)%s; asked %d, done %d, refused %d, waiting %d; last %.0f ms" % [building.ids.size(),
			int(building.version), "  host only builds" if int(building.builders) == 1 else "", int(bs["requests"]), int(bs["done"]),
			int(bs["refused"]), building.pending.size(), float(bs["last_answer_ms"])])
	var errs: Array = s["errors"]
	if errs.is_empty():
		lines.append("Errors: none")
	else:
		lines.append("Errors:")
		for i in range(maxi(0, errs.size() - 3), errs.size()):
			lines.append("  " + str(errs[i]))
	return "\n".join(lines)


func _update() -> void:
	if _label != null:
		_label.text = text()
