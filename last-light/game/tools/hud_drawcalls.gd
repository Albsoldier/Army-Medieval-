## Phase 8A (GRAPHICS_PHASE_8A_HUD_STATUS_INTERFACE.md): the HUD's draw calls, in
## all and by part (each part hidden in turn), in the village at 1280x720.
##   xvfb-run godot --path last-light/game --rendering-driver opengl3 --resolution 1280x720 \
##       --script res://tools/hud_drawcalls.gd [-- --hud=0]   (prints HUD_DC)
extends SceneTree
func _initialize():
	_run.call_deferred()
func _dc() -> int:
	for i in 3:
		await process_frame
	var d := []
	for i in 5:
		await process_frame
		d.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	d.sort()
	return d[2]
func _run():
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.hud.is_modal():
		main.hud._choose(0)
	main.bench_mode = true
	for k in main.player.inventory:
		main.player.inventory[k] = 3
	for i in 30:
		await process_frame
	var hud = main.hud
	var all: int = await _dc()
	var parts := {}
	var nodes := {"status": hud._status_box if hud._status_box else hud._bars.get_parent().get_parent(), "help": hud._help, "minimap": hud.minimap, "hotbar": hud._hotbar, "toasts": hud._toasts, "hint": hud._hint_label}
	for k in nodes:
		var n: CanvasItem = nodes[k]
		var was := n.visible
		n.visible = false
		parts[k] = all - await _dc()
		n.visible = was
	hud._root.visible = false
	var none: int = await _dc()
	print("HUD_DC total_hud ", all - none, " parts ", parts, " classic ", hud.classic)
	quit()
