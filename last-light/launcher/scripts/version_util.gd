## Last Light launcher (LAST_LIGHT_LAUNCHER_STEP1_REPORT.md): versions are
## "MAJOR.MINOR.PATCH", three whole numbers (e.g. 0.1.0). Anything else is invalid.
extends RefCounted


## [major, minor, patch], or [] if `v` isn't a valid version.
static func parse(v: Variant) -> Array:
	if typeof(v) != TYPE_STRING:
		return []
	var s := str(v)
	if s.length() > 32:
		return []
	var parts := s.split(".")
	if parts.size() != 3:
		return []
	var out := []
	for p in parts:
		if p == "" or p.length() > 9 or not p.is_valid_int() or p.begins_with("+") or p.begins_with("-"):
			return []
		if p.length() > 1 and p.begins_with("0"):
			return []   # (no leading zeros: "0.01.0" is not a version)
		out.append(int(p))
	return out


static func is_valid(v: Variant) -> bool:
	return not parse(v).is_empty()


## -1 if a < b, 0 if equal, 1 if a > b. Both must be valid (else 0).
static func compare(a: String, b: String) -> int:
	var pa := parse(a)
	var pb := parse(b)
	if pa.is_empty() or pb.is_empty():
		return 0
	for i in 3:
		if pa[i] != pb[i]:
			return -1 if pa[i] < pb[i] else 1
	return 0
