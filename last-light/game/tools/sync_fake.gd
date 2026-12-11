## MP2 tests (sync_test.gd): stand-ins. As a survivor: the fields remote_players.gd
## reads from your own player.gd. As a connection: the signals and calls it uses
## from net_client.gd, with a clock the test sets.
extends Node3D

signal joined(room: String, you: Dictionary, members: Array)
signal states_received(states: Array)
signal player_moved(msg: Dictionary)
signal presence(event: String, who: Dictionary, members: Array)
signal closed(code: String, text: String)
signal look_received(msg: Dictionary)

# As a survivor
var facing := Vector2.DOWN
var _moving_last := false
var block_pose := false
var sprinting := false
var riding := false
var on_boat := false
var dead := false
var torch_time := 0.0
var armour := false
var armour_on := true
var floor_level := 0
var equipped := "hands"
var spear_tier := -1
var sword_tier := -1
var armour_tier := -1
var shield_tier := -1
var boat_deep := false

# As a connection
var members: Array = []
var movement_supported := true
var clock_ms := 0.0
var sent: Array = []


func is_joined() -> bool:
	return true


func is_playing() -> bool:
	return true


func server_now_ms() -> float:
	return clock_ms


func send_move(p: Vector3, yaw: float, s: int, f: int) -> bool:
	sent.append({"p": p, "y": yaw, "s": s, "f": f})
	return true
