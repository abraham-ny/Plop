class_name Semver
extends RefCounted

static func _parts(v: String) -> Array[int]:
	var s := v.strip_edges().trim_prefix("v")
	var core := s.split("-")[0].split("+")[0]
	var out: Array[int] = []
	for p in core.split("."):
		out.append(int(p))
	while out.size() < 3:
		out.append(0)
	return out

## -1 if a<b, 0 if equal, 1 if a>b
static func compare(a: String, b: String) -> int:
	var pa := _parts(a)
	var pb := _parts(b)
	for i in 3:
		if pa[i] != pb[i]:
			return -1 if pa[i] < pb[i] else 1
	return 0
