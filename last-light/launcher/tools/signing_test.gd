## Production signing (LAST_LIGHT_PRODUCTION_RELEASE_GUIDE.md): the launcher's own
## signature decision (check_signature), on manifests made and signed by the real
## release tool with disposable keys (tools/make_signing_fixtures.mjs). Run through
## tools/run_signing_test.sh. Prints SIGNING_TEST <name> PASS|FAIL <detail>, then
## SIGNING_TEST_DONE <passed>/<total>.
extends SceneTree

const Manifest = preload("res://scripts/manifest.gd")
const HOSTS := ["downloads.example.test"]

var passed := 0
var total := 0
var dir := ""
var L: Control
var ids := {}


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	create_timer(120.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _check(ok: bool, name: String, info := "") -> void:
	total += 1
	if ok:
		passed += 1
	print("SIGNING_TEST %s %s %s" % [name, "PASS" if ok else "FAIL", info])


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _pem(name: String) -> String:
	return FileAccess.get_file_as_string(dir.path_join(name))


## The launcher's verdict on fixture <name>: "" (accepted) or why not.
func _verdict(name: String) -> String:
	var bytes := FileAccess.get_file_as_bytes(dir.path_join(name + ".json"))
	var sig_path := dir.path_join(name + ".json.sig")
	var sig := FileAccess.get_file_as_string(sig_path) if FileAccess.file_exists(sig_path) else ""
	var parsed := Manifest.parse(bytes.get_string_from_utf8(), PackedStringArray(HOSTS))
	if not parsed["ok"]:
		return "parse:" + str(parsed["error"])
	if sig == "":
		return "no_signature"
	return L.check_signature(bytes, sig, parsed["manifest"])


func _run() -> void:
	ids = JSON.parse_string(_pem("ids.json"))
	# key_id: GDScript and the Node tool agree.
	_check(Manifest.key_id(_pem("prod_public.pem")) == ids["prod"] and Manifest.key_id(_pem("test_public.pem")) == ids["test"]
		and Manifest.key_id(_pem("prod_private.pem")) == "" and Manifest.key_id("garbage") == "",
		"key_id_matches_release_tool", ids["prod"].substr(0, 16))

	L = load("res://main.tscn").instantiate()
	root.add_child(L)
	await _frames(3)
	# A RELEASE launcher: no --dev, and the production keys it was built with.
	L.dev = false
	L.production_keys = {ids["prod"]: _pem("launcher-keys/manifest_public.pem"), ids["next"]: _pem("launcher-keys/manifest_public_next.pem")}
	L.test_public_key = _pem("test_public.pem")   # (ignored: not --dev)
	var want := {
		"prod_good": "", "next_good": "",
		"test_good": "test_signed", "unsigned": "no_signature", "tampered": "bad_signature", "no_block": "unsigned_metadata",
		"other_claims_prod": "bad_signature", "other_own_id": "unknown_key", "test_relabelled": "unknown_key",
		"test_claims_prod_id": "test_signed", "bad_env": "parse:signing", "bad_key_id": "parse:signing",
	}
	for name in want:
		var got := _verdict(name)
		_check(got == want[name], "release_" + name, "want '%s', got '%s'" % [want[name], got])

	# Only the CURRENT key embedded (before a rotation): the next key's releases are refused.
	L.production_keys = {ids["prod"]: _pem("launcher-keys/manifest_public.pem")}
	_check(_verdict("next_good") == "unknown_key" and _verdict("prod_good") == "", "rotation_needs_next_key_embedded", _verdict("next_good"))
	# No production key embedded at all: nothing is accepted.
	L.production_keys = {}
	_check(_verdict("prod_good") == "unknown_key" and _verdict("test_good") == "test_signed", "no_embedded_key_accepts_nothing")

	# A DEBUG launcher in --dev: test-signed manifests too, but only with the test key,
	# and a test manifest may never name a production key.
	L.dev = true
	L.production_keys = {ids["prod"]: _pem("launcher-keys/manifest_public.pem")}
	_check(_verdict("test_good") == "" and _verdict("prod_good") == "" and _verdict("tampered") == "bad_signature"
		and _verdict("test_claims_prod_id") == "unknown_key" and _verdict("test_relabelled") == "unknown_key",
		"dev_accepts_test_key_only_for_test_manifests", "%s / %s" % [_verdict("test_claims_prod_id"), _verdict("test_relabelled")])
	L.test_public_key = _pem("other_public.pem")
	_check(_verdict("test_good") == "unknown_key", "dev_wrong_test_key_refused", _verdict("test_good"))
	L.test_public_key = ""
	_check(_verdict("test_good") == "unknown_key" and _verdict("no_block") == "unsigned_metadata", "dev_without_test_key")

	# End to end through the network flow (a --dev launcher, local server): the state
	# and message a player would see for a test-signed manifest when not trusted.
	L.test_public_key = ""
	L.require_signature = true
	L.allowed_hosts = PackedStringArray(HOSTS)
	L.manifest_url = "http://127.0.0.1:8872/test_good.json"
	L.check_for_update()
	var t := 0.0
	while L.state == "checking" and t < 15.0:
		await process_frame
		t += 1.0 / 60.0
	_check(L.state == "signature_failed" and L.latest.is_empty() and not L.signature_verified, "flow_untrusted_manifest_refused", "%s: %s" % [L.state, L.detail])
	L.manifest_url = "http://127.0.0.1:8872/prod_good.json"
	L.check_for_update()
	t = 0.0
	while L.state == "checking" and t < 15.0:
		await process_frame
		t += 1.0 / 60.0
	_check(L.signature_verified and L.signature_problem == "" and str(L.latest.get("version", "")) == "0.2.0" and L.state in ["update_available", "no_game"],
		"flow_production_manifest_accepted", "%s: %s" % [L.state, L.detail])
	print("SIGNING_TEST_DONE %d/%d" % [passed, total])
	quit(0 if passed == total else 1)
