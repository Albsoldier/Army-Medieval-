## Windows desktop export (WINDOWS_DESKTOP_EXPORT_REPORT.md): draws the game's own
## icon (icon.svg) at the sizes a Windows .ico holds, as PNGs; ImageMagick then
## packs them into icon.ico, the executable's icon:
##   godot --headless --path last-light/game --script res://tools/make_windows_icon.gd -- <out dir>
##   convert <out dir>/icon_{256,128,64,48,32,16}.png last-light/game/icon.ico
extends SceneTree


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0] if args.size() > 0 else OS.get_user_data_dir()
	var svg := FileAccess.get_file_as_string("res://icon.svg")
	for size in [256, 128, 64, 48, 32, 16]:
		var img := Image.new()
		var err := img.load_svg_from_string(svg, float(size) / 128.0)
		if err != OK:
			print("ICON_FAILED ", size)
			quit(1)
			return
		img.save_png(out.path_join("icon_%d.png" % size))
		print("ICON ", size, " ", img.get_size())
	quit(0)
