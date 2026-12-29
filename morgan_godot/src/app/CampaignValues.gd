## Single values of a campaign file ("values"), written into its tables when it is read:
## all behind that knows whole tables only.
extends RefCounted

## Tables whose records are a list inside of them.
const LISTS := {"spells": "spells", "start_armies": "leaders"}


## Puts the values of `doc` into its tables, or into copies of the original ones. Returns what cannot be used, like
## "values / items / 40", and leaves `doc` as it is then; "" when all is well.
static func apply(doc: Dictionary) -> String:
	if not doc.has("values"):
		return ""
	if not doc["values"] is Dictionary:
		return "values"
	if not doc.get("tables", {}) is Dictionary:
		return "tables"
	var tables: Dictionary = doc.get("tables", {}).duplicate()
	for name in doc["values"]:
		var at := "values / %s" % name
		var changes: Variant = doc["values"][name]
		if not DogData.CAMPAIGN_TABLES.has(name) or not changes is Dictionary:
			return at
		var table: Variant = tables[name] if tables.has(name) else DogData.original_table(name)
		if table is Dictionary or table is Array:
			table = table.duplicate(true)
		var records: Variant = table.get(LISTS[name]) if LISTS.has(name) and table is Dictionary else table
		if not records is Array:
			return "tables / %s" % name
		var indices: Array = changes.keys()
		indices.sort_custom(func(a: String, b: String) -> bool: return int(a) < int(b))
		for index: String in indices:
			var i := int(index)
			if index != str(i) or i < 0 or i > records.size():
				return "%s / %s" % [at, index]
			if i == records.size():
				records.append(changes[index])
			else:
				records[i] = _changed(records[i], changes[index])
		tables[name] = table
	doc["tables"] = tables
	doc.erase("values")
	return ""


## Fields are changed one by one; everything else, null included, is replaced.
static func _changed(old: Variant, change: Variant) -> Variant:
	if not old is Dictionary or not change is Dictionary:
		return change
	var out: Dictionary = old.duplicate()
	for key in change:
		out[key] = _changed(old.get(key), change[key])
	return out
