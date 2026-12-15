## Last Light launcher (LAST_LIGHT_LAUNCHER_STEP1_REPORT.md): where the game is,
## which version it is, and whether it's running.
##
## The game folder is not assumed to be anywhere fixed. In order:
##   1. --game-dir=<folder> on the launcher's command line;
##   2. the folder chosen in the launcher's Settings (saved in its own user data);
##   3. the launcher's own folder (the launcher shipped beside LastLight.exe).
## A folder counts only if it holds LastLight.exe (and LastLight.pck beside it).
##
## The installed version is read from LastLight.exe itself: the Windows build
## writes the game's version (project.godot config/version) into the program's
## version resource (VS_FIXEDFILEINFO), so no extra file is needed and the game
## needn't change. It reads only the headers and the resource section.
extends RefCounted

const EXE := "LastLight.exe"
const PCK := "LastLight.pck"


static func exe_path(dir: String) -> String:
	return dir.path_join(EXE)


## "" if `dir` holds a usable game, else the reason ("no_folder", "no_exe", "no_pck").
static func check_folder(dir: String) -> String:
	if dir == "" or not DirAccess.dir_exists_absolute(dir):
		return "no_folder"
	if not FileAccess.file_exists(dir.path_join(EXE)):
		return "no_exe"
	if not FileAccess.file_exists(dir.path_join(PCK)):
		return "no_pck"
	return ""


## The game folder by the rules above (may be "" if none is found).
static func find_folder(saved: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--game-dir="):
			return a.trim_prefix("--game-dir=")
	if saved != "" and check_folder(saved) == "":
		return saved
	var own := OS.get_executable_path().get_base_dir()
	if check_folder(own) == "":
		return own
	return saved


## The version written in a Windows program's version resource, "MAJOR.MINOR.PATCH",
## or "" if the file isn't a Windows program or has none.
static func read_exe_version(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() < 512:
		return ""
	if f.get_buffer(2) != PackedByteArray([0x4D, 0x5A]):   # "MZ"
		return ""
	f.seek(0x3C)
	var pe := f.get_32()
	if pe <= 0 or pe > f.get_length() - 248:
		return ""
	f.seek(pe)
	if f.get_32() != 0x00004550:   # "PE\0\0"
		return ""
	f.seek(pe + 6)
	var sections := f.get_16()
	f.seek(pe + 20)
	var opt_size := f.get_16()
	var table := pe + 24 + opt_size
	for i in mini(sections, 96):
		f.seek(table + i * 40)
		var name := f.get_buffer(8).get_string_from_ascii()
		if name != ".rsrc":
			continue
		f.seek(table + i * 40 + 16)
		var raw_size := f.get_32()
		var raw_at := f.get_32()
		if raw_size == 0 or raw_size > 64 * 1024 * 1024 or raw_at + raw_size > f.get_length():
			return ""
		f.seek(raw_at)
		var data := f.get_buffer(raw_size)
		# VS_FIXEDFILEINFO: signature 0xFEEF04BD, struct version, then FileVersionMS, FileVersionLS.
		var at := _find(data, PackedByteArray([0xBD, 0x04, 0xEF, 0xFE]), 0)
		if at < 0 or at + 16 > data.size():
			return ""
		var ms := data.decode_u32(at + 8)
		var ls := data.decode_u32(at + 12)
		return "%d.%d.%d" % [ms >> 16, ms & 0xFFFF, ls >> 16]
	return ""


static func _find(hay: PackedByteArray, needle: PackedByteArray, from: int) -> int:
	var n := needle.size()
	var i := hay.find(needle[0], from)
	while i >= 0 and i + n <= hay.size():
		if hay.slice(i, i + n) == needle:
			return i
		i = hay.find(needle[0], i + 1)
	return -1


## True if a LastLight.exe is running on this computer (Windows: tasklist, a fixed
## system command with fixed arguments). Elsewhere false: the launcher then relies
## on tracking the copy it started itself.
static func game_running_elsewhere() -> bool:
	if OS.get_name() != "Windows":
		return false
	var out := []
	var code := OS.execute("tasklist", ["/FI", "IMAGENAME eq " + EXE, "/FO", "CSV", "/NH"], out)
	return code == 0 and not out.is_empty() and str(out[0]).to_lower().contains(EXE.to_lower())
