## Last Light launcher (LAST_LIGHT_LAUNCHER_STEP1_REPORT.md): the update manifest.
## A small JSON file describing the latest release; the launcher reads it, checks
## every field, and uses only what it understands. It never runs anything the
## manifest names: the only program the launcher ever starts is LastLight.exe in
## the chosen game folder.
##
##   {
##     "schema": 1,
##     "product": "last-light",
##     "channel": "stable",
##     "platform": "windows-x86_64",
##     "version": "0.2.0",
##     "released": "2027-01-10",
##     "min_launcher": "0.1.0",
##     "notes": "What's new, plain text (no markup), at most 4000 characters.",
##     "package": {"url": "https://<downloads host>/last-light/windows/stable/0.2.0/LastLight-0.2.0-windows-x86_64.zip",
##                 "size": 42928888, "sha256": "<64 hex>"},
##     "files": [{"path": "LastLight.exe", "size": 97520128, "sha256": "<64 hex>"},
##               {"path": "LastLight.pck", "size": 11909744, "sha256": "<64 hex>"}]
##   }
##
## Signed manifests (LAST_LIGHT_PRODUCTION_RELEASE_GUIDE.md): the release tool
## (tools/release/release.mjs) signs the exact bytes of manifest.json, as served (no
## re-formatting, no canonicalisation: any change to any byte breaks it), with an RSA
## private key kept offline (never in the repository or the launcher): RSA PKCS#1
## v1.5 over SHA-256, the signature base64-encoded (one line) as manifest.json.sig.
## The launcher holds only public keys.
##
## A signed manifest names the key and its kind, inside the signed bytes:
##   "signing": {"environment": "production" | "test", "key_id": "<64 hex>"}
## key_id is the SHA-256 of the public key's DER (SubjectPublicKeyInfo) encoding,
## the same as `openssl pkey -pubin -outform DER | sha256sum`. A release launcher
## accepts only "production" manifests signed by a key it embeds.
extends RefCounted

const VersionUtil = preload("res://scripts/version_util.gd")

const SCHEMA := 1
const PRODUCT := "last-light"
const PLATFORM := "windows-x86_64"
const MAX_BYTES := 64 * 1024          # a manifest is small; anything larger is refused
const MAX_NOTES := 4000
const MAX_PACKAGE := 2 * 1024 * 1024 * 1024   # 2 GiB
## The only files an update may contain (no folders, no other names).
const ALLOWED_FILES := ["LastLight.exe", "LastLight.pck"]


## Parses and checks a manifest. Returns {"ok": true, "manifest": {...}} with only
## the checked fields, or {"ok": false, "error": "<reason>"}.
## `allowed_hosts`: the hosts packages may be downloaded from (HTTPS only).
static func parse(text: String, allowed_hosts: PackedStringArray, local_dev := false) -> Dictionary:
	if text.length() > MAX_BYTES:
		return _bad("too_large")
	var json := JSON.new()
	if json.parse(text) != OK or typeof(json.data) != TYPE_DICTIONARY:
		return _bad("not_json")
	var d: Dictionary = json.data
	if not _is_int(d.get("schema")) or int(d["schema"]) != SCHEMA:
		return _bad("schema")
	if d.get("product") != PRODUCT:
		return _bad("product")
	if d.get("platform") != PLATFORM:
		return _bad("platform")
	if typeof(d.get("channel")) != TYPE_STRING or not _is_word(str(d["channel"])):
		return _bad("channel")
	if not VersionUtil.is_valid(d.get("version")):
		return _bad("version")
	if not VersionUtil.is_valid(d.get("min_launcher")):
		return _bad("min_launcher")
	if typeof(d.get("released")) != TYPE_STRING or not _is_date(str(d["released"])):
		return _bad("released")
	var notes: Variant = d.get("notes", "")
	if typeof(notes) != TYPE_STRING or str(notes).length() > MAX_NOTES:
		return _bad("notes")
	var pkg: Variant = d.get("package")
	if typeof(pkg) != TYPE_DICTIONARY:
		return _bad("package")
	var url_check := check_url(str(pkg.get("url", "")), allowed_hosts, local_dev)
	if url_check != "":
		return _bad("package_url_" + url_check)
	if not _is_int(pkg.get("size")) or int(pkg["size"]) <= 0 or int(pkg["size"]) > MAX_PACKAGE:
		return _bad("package_size")
	if not _is_sha256(pkg.get("sha256")):
		return _bad("package_sha256")
	var signing := {}
	if d.has("signing"):
		var s: Variant = d["signing"]
		if typeof(s) != TYPE_DICTIONARY or not str(s.get("environment", "")) in ["production", "test"] or not _is_sha256(s.get("key_id")):
			return _bad("signing")
		signing = {"environment": str(s["environment"]), "key_id": str(s["key_id"]).to_lower()}
	var files: Variant = d.get("files")
	if typeof(files) != TYPE_ARRAY or (files as Array).size() != ALLOWED_FILES.size():
		return _bad("files")
	var seen := {}
	var clean_files := []
	for f in files:
		if typeof(f) != TYPE_DICTIONARY:
			return _bad("files")
		var path: Variant = f.get("path")
		if typeof(path) != TYPE_STRING or not ALLOWED_FILES.has(path) or seen.has(path):
			return _bad("file_path")
		if not _is_int(f.get("size")) or int(f["size"]) <= 0 or int(f["size"]) > MAX_PACKAGE:
			return _bad("file_size")
		if not _is_sha256(f.get("sha256")):
			return _bad("file_sha256")
		seen[path] = true
		clean_files.append({"path": str(path), "size": int(f["size"]), "sha256": str(f["sha256"]).to_lower()})
	return {"ok": true, "manifest": {
		"version": str(d["version"]), "min_launcher": str(d["min_launcher"]), "released": str(d["released"]),
		"channel": str(d["channel"]), "notes": str(notes),
		"package": {"url": str(pkg["url"]), "size": int(pkg["size"]), "sha256": str(pkg["sha256"]).to_lower()},
		"files": clean_files, "signing": signing}}


## "" if `url` is an allowed download address, else the reason. HTTPS only, to a
## host on the list; plain http only to this computer, and only in development.
static func check_url(url: String, allowed_hosts: PackedStringArray, local_dev := false) -> String:
	if url.length() > 512 or url.contains(" ") or url.contains("\\") or url.contains("@"):
		return "malformed"
	var local := url.begins_with("http://127.0.0.1:") or url.begins_with("http://localhost:")
	if local:
		return "" if local_dev else "not_https"
	if not url.begins_with("https://"):
		return "not_https"
	var rest := url.trim_prefix("https://")
	var host := rest.split("/")[0].split(":")[0].to_lower()
	if host == "" or not allowed_hosts.has(host):
		return "host_not_allowed"
	return ""


## Checks a detached signature (base64) over the exact manifest bytes with the
## launcher's public key (PEM). True only if it verifies.
static func signature_ok(manifest_bytes: PackedByteArray, signature_b64: String, public_key_pem: String) -> bool:
	if public_key_pem == "" or signature_b64.strip_edges() == "":
		return false
	var key := CryptoKey.new()
	if key.load_from_string(public_key_pem, true) != OK:
		return false
	var sig := Marshalls.base64_to_raw(signature_b64.strip_edges())
	if sig.is_empty():
		return false
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(manifest_bytes)
	var digest := ctx.finish()
	return Crypto.new().verify(HashingContext.HASH_SHA256, digest, sig, key)


## A public key's id: the SHA-256 (hex) of its DER SubjectPublicKeyInfo, taken from a
## "-----BEGIN PUBLIC KEY-----" PEM. "" if it isn't one.
static func key_id(pem: String) -> String:
	var begin := "-----BEGIN PUBLIC KEY-----"
	var end := "-----END PUBLIC KEY-----"
	var a := pem.find(begin)
	var b := pem.find(end)
	if a < 0 or b < a:
		return ""
	var body := pem.substr(a + begin.length(), b - a - begin.length()).replace("\r", "").replace("\n", "").replace(" ", "")
	var der := Marshalls.base64_to_raw(body)
	if der.size() < 64:
		return ""
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(der)
	return ctx.finish().hex_encode()


## The SHA-256 of a file, lowercase hex, read in 1 MiB pieces ("" if unreadable).
static func file_sha256(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	while not f.eof_reached():
		var chunk := f.get_buffer(1024 * 1024)
		if chunk.is_empty():
			break
		ctx.update(chunk)
	return ctx.finish().hex_encode()


static func _bad(reason: String) -> Dictionary:
	return {"ok": false, "error": reason}


static func _is_int(v: Variant) -> bool:
	# (JSON numbers arrive as floats: whole numbers only)
	return (typeof(v) == TYPE_INT) or (typeof(v) == TYPE_FLOAT and is_finite(v) and float(v) == floorf(v))


static func _is_sha256(v: Variant) -> bool:
	if typeof(v) != TYPE_STRING or str(v).length() != 64:
		return false
	for c in str(v).to_lower():
		if not "0123456789abcdef".contains(c):
			return false
	return true


static func _is_date(s: String) -> bool:
	if s.length() != 10 or s[4] != "-" or s[7] != "-":
		return false
	var y := s.substr(0, 4)
	var m := s.substr(5, 2)
	var dd := s.substr(8, 2)
	return y.is_valid_int() and m.is_valid_int() and dd.is_valid_int() and int(m) >= 1 and int(m) <= 12 and int(dd) >= 1 and int(dd) <= 31


static func _is_word(s: String) -> bool:
	if s == "" or s.length() > 32:
		return false
	for c in s:
		if not "abcdefghijklmnopqrstuvwxyz0123456789-_".contains(c):
			return false
	return true
