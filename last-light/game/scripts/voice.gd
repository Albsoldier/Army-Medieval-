## NPC voices (GRAPHICS_PHASE_16C_NPC_DIALOGUE.md, "Voices"): what NPCs say in
## a conversation is heard as well as read.
##
## Spoken: the text-to-speech voices the browser or the computer has (Godot's
## DisplayServer TTS: the Web Speech API in a browser). Each NPC keeps one
## voice, pitch and pace of its own (picked from its name), so the same person
## always sounds the same; soldiers a little lower and steadier. Nothing is
## downloaded: no recordings, no voice files.
##
## Murmur: where there are no voices (some browsers and devices, or the
## "Murmur" setting), a soft made-up murmur in the speaker's own pitch, a
## syllable at a time as the line is written out: made here, sample by sample,
## through one AudioStreamGenerator.
##
## Settings (Esc > Settings > Sound): Voices on or off, Spoken or Murmur;
## kept in settings.cfg. ?voice=0: no voices at all, as before.
extends Node

static var use_voice := true

const MIX_RATE := 22050.0
const SYLLABLE_CHARS := 3          # a syllable for about every three letters written
const SYLLABLE_S := 0.085          # how long one lasts
const MURMUR_DB := -14.0

var enabled := true                # the Voices setting
var spoken := true                 # Spoken (if the device has voices) or Murmur
var mode := ""                     # what the last line used: "speech", "murmur" or ""
var lines := 0                     # lines voiced (for the tests)
var syllables := 0                 # murmur syllables made (for the tests)
var muted_by_sound := false        # the game's sound is off: no voices either

var _player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _rng := RandomNumberGenerator.new()
var _left := 0                     # murmur syllables still to say
var _gap := 0.0
var _base := 160.0                 # the speaker's pitch (Hz)
var _phase := 0.0


func _ready() -> void:
	_player = AudioStreamPlayer.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = MIX_RATE
	gen.buffer_length = 0.3
	_player.stream = gen
	_player.volume_db = MURMUR_DB
	# (Made as it plays: a browser's default "sample" playback can't play it.)
	_player.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	add_child(_player)
	set_process(false)


## Whether this device has text-to-speech voices to speak with.
static func can_speak() -> bool:
	if not ProjectSettings.get_setting("audio/general/text_to_speech", false):
		return false
	return not DisplayServer.tts_get_voices().is_empty()


## Says a line: `who` keeps their own voice (their key, e.g. "settler:Wenna"),
## `low` for soldiers. Stops whatever was being said.
func say(who: String, text: String, low := false) -> void:
	stop()
	if not use_voice or not enabled or muted_by_sound or text.strip_edges() == "":
		mode = ""
		return
	lines += 1
	var h := absi(hash(who))
	if spoken and can_speak():
		mode = "speech"
		var voices: Array = DisplayServer.tts_get_voices()
		var english := voices.filter(func(v): return str(v.get("language", "")).begins_with("en"))
		var pool: Array = english if not english.is_empty() else voices
		var v: Dictionary = pool[h % pool.size()]
		var pitch := 0.85 + float(h % 31) / 100.0 - (0.12 if low else 0.0)   # 0.73..1.15
		var rate := 0.95 + float((h / 31) % 15) / 100.0 - (0.04 if low else 0.0)
		DisplayServer.tts_speak(_clean(text), str(v.get("id", "")), 80, clampf(pitch, 0.5, 1.5), clampf(rate, 0.8, 1.2), 0, true)
		return
	# The murmur: a syllable for every few letters of the line.
	mode = "murmur"
	_rng.seed = h
	_base = (105.0 if low else 150.0) + float(h % 70)
	_left = clampi(text.length() / SYLLABLE_CHARS, 2, 60)
	_gap = 0.0
	if not _player.playing:
		_player.play()
	_playback = _player.get_stream_playback() as AudioStreamGeneratorPlayback
	set_process(true)


func stop() -> void:
	_left = 0
	set_process(false)
	if mode == "speech" and DisplayServer.tts_is_speaking():
		DisplayServer.tts_stop()
	if _player and _player.playing:
		_player.stop()
	_playback = null


## What's read aloud: the line without the marks a voice would read out.
static func _clean(text: String) -> String:
	return text.replace("\"", "").replace("...", ", ").replace("\n", " ").strip_edges()


func _process(delta: float) -> void:
	if _left <= 0 or _playback == null:
		stop()
		return
	_gap -= delta
	if _gap > 0.0:
		return
	# One syllable: a voiced buzz through a vowel's two formants, shaped by a
	# soft envelope, at the speaker's pitch with a little lilt.
	var frames := int(SYLLABLE_S * MIX_RATE)
	if _playback.get_frames_available() < frames:
		return
	var vowels := [[700.0, 1200.0], [400.0, 2000.0], [300.0, 2300.0], [500.0, 900.0], [350.0, 800.0]]
	var f: Array = vowels[_rng.randi() % vowels.size()]
	var pitch := _base * _rng.randf_range(0.9, 1.15)
	for i in frames:
		var t := float(i) / MIX_RATE
		var env := sin(PI * float(i) / frames)   # up and down
		_phase = fmod(_phase + pitch / MIX_RATE, 1.0)
		var buzz := 2.0 * _phase - 1.0              # a saw: the voice's buzz
		var s := buzz * (0.5 * sin(TAU * float(f[0]) * t) + 0.3 * sin(TAU * float(f[1]) * t))
		s *= env * 0.35
		_playback.push_frame(Vector2(s, s))
	syllables += 1
	_left -= 1
	_gap = SYLLABLE_S + _rng.randf_range(0.01, 0.05)   # (a breath between some)
