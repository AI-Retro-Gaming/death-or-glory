## What is heard of the land: what surrounds a battle, and when it changes: water comes, or something that was closed is
## open now, or the other way round.
extends RefCounted

const Foley := preload("res://src/ui/Foley.gd")
const TIME := "morning"
const WEATHER := "clear"

## A cell that costs so much cannot be entered on foot.
const CLOSED := 3000
## So little a step costs who swims, only in water.
const WET := 384

var _map := PackedByteArray()
var _level := -1


## The sounds of the battlefield, {"beds": [name], "others": [name]}, by what it is made of, the time and the weather:
## of the rules in data/sounds.json ("lands") every one that fits adds its own.
static func around(eng: DogEngine) -> Dictionary:
	var light: Dictionary = eng.data.levels_by_id[eng.state.level].get("light", {})
	var made_of := _shares(eng)
	var out := {"beds": [], "others": []}
	for rule: Dictionary in Foley.table()["lands"]:
		var share := 0.0
		for name: String in rule.get("of", []):
			share += float(made_of.get(name, 0.0))
		if share < float(rule.get("share", 0.0)) or not str(light.get("time", TIME)) in rule.get("times", [light.get("time", TIME)]) \
				or not str(light.get("weather", WEATHER)) in rule.get("weathers", [light.get("weather", WEATHER)]):
			continue
		for part: String in out:
			for sound: String in rule.get(part, []):
				if not out[part].has(sound):
					out[part].append(sound)
	return out


## Name of a terrain -> its share of the cells.
static func _shares(eng: DogEngine) -> Dictionary:
	var out := {}
	var one := 1.0 / (eng.state.map_w * eng.state.map_h)
	for y in range(1, eng.state.map_h + 1):
		for x in range(1, eng.state.map_w + 1):
			var name := str(_tile(eng, eng.state.get_tile(x, y)).get("name", ""))
			out[name] = float(out.get(name, 0.0)) + one
	return out


## What is new since the last call: "flood", "gate" or neither. `now`: the tiles as they are shown.
func news(eng: DogEngine, now: PackedByteArray) -> Array:
	var out: Array = []
	if eng.state.level == _level and now != _map and now.size() == _map.size():
		for i in now.size():
			if now[i] != _map[i]:
				_compare(_tile(eng, _map[i]), _tile(eng, now[i]), out)
	_map = now.duplicate()
	_level = eng.state.level
	return out


## Another battlefield, or an earlier state of this one.
func forget() -> void:
	_level = -1


static func _tile(eng: DogEngine, tile: int) -> Dictionary:
	return eng.data.tile_entry(eng.state.level, tile)


static func _compare(before: Dictionary, now: Dictionary, out: Array) -> void:
	if before.is_empty() or now.is_empty():
		return
	var what := ""
	if _is_water(now) and not _is_water(before):
		what = "flood"
	elif _is_closed(now) != _is_closed(before) and not _is_water(before):
		what = "gate"
	if not what.is_empty() and not out.has(what):
		out.append(what)


static func _is_closed(entry: Dictionary) -> bool:
	return int(entry["foot"]["cost"]) >= CLOSED


static func _is_water(entry: Dictionary) -> bool:
	return int(entry["aquatic"]["cost"]) <= WET
