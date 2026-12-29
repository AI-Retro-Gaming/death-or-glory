## Compares the content of a campaign file with the description of the format (data/campaign_schema.json,
## which Morgan Studio reads as well), so that the game can rely on every field it finds.
extends RefCounted

const FILE := "res://data/campaign_schema.json"
const MAX_DEPTH := 60

static var _types: Dictionary = {}
static var _patterns: Dictionary = {}


## Where a value is not what `type` says, like "missions 2 / events 1 / at", or "" when all is well.
static func fault(value: Variant, type: Variant = "campaign", at: String = "", depth: int = 0) -> String:
	if _types.is_empty():
		_types = JSON.parse_string(FileAccess.get_file_as_string(FILE))["types"]
	if type is String:
		type = _types[type]
	var here := at if not at.is_empty() else "format"
	if depth > MAX_DEPTH:
		return here
	if type.has("nullable"):
		return "" if value == null else fault(value, type["nullable"], at, depth + 1)
	if type.has("or"):
		# The fault of the only kind that fits the value says more than that none fits.
		for t in type["or"]:
			if fault(value, t, at, depth + 1).is_empty():
				return ""
		return here if not value is Dictionary and not value is Array else fault(value, type["or"].back(), at, depth + 1)
	if type.has("fields"):
		return _fields_fault(value, type, at, depth) if value is Dictionary else here
	if type.has("map"):
		if not value is Dictionary:
			return here
		for key in value:
			var wrong := fault(value[key], type["map"], _under(at, str(key)), depth + 1)
			if not wrong.is_empty():
				return wrong
		return ""
	if type.has("list") or type.has("tuple"):
		if not value is Array:
			return here
		var tuple: Array = type.get("tuple", [])
		if not tuple.is_empty() and value.size() != tuple.size() or value.size() < int(type.get("min", 0)) \
				or value.size() > int(type.get("max", 100)):
			return here
		for i in value.size():
			var wrong := fault(value[i], type["list"] if tuple.is_empty() else tuple[i], "%s %d" % [at, i + 1], depth + 1)
			if not wrong.is_empty():
				return wrong
		return ""
	return "" if _is_plain(value, type) else here


static func _under(at: String, key: String) -> String:
	return key if at.is_empty() else "%s / %s" % [at, key]


static func _fields_fault(value: Dictionary, type: Dictionary, at: String, depth: int) -> String:
	for name in type["fields"]:
		var key := str(name).trim_suffix("!")
		if value.has(key):
			var wrong := fault(value[key], type["fields"][name], _under(at, key), depth + 1)
			if not wrong.is_empty():
				return wrong
		elif key != name:
			return _under(at, key)
	if not type.has("by") or not value.has(type["by"]):
		return ""
	var kind: Variant = value[type["by"]]
	if not kind is String or not type["cases"].has(kind):
		return _under(at, str(type["by"]))
	return fault(value, type["cases"][kind], at, depth + 1)


static func _is_plain(value: Variant, type: Dictionary) -> bool:
	if type.has("bool"):
		return value is bool
	if type.has("int") or type.has("number"):
		var limits: Array = type["int"] if type.has("int") else type["number"]
		if not (value is float or value is int) or not is_finite(value) or value < limits[0] or value > limits[1]:
			return false
		return type.has("number") or value == floorf(value)
	if not value is String:
		return false
	if type.has("one"):
		return type["one"].has(value)
	if type.has("pattern"):
		var pattern := str(type["pattern"])
		if not _patterns.has(pattern):
			_patterns[pattern] = RegEx.create_from_string(pattern)
		return _patterns[pattern].search(value) != null
	return value.length() >= int(type.get("min", 0)) and value.length() <= int(type["text"])
