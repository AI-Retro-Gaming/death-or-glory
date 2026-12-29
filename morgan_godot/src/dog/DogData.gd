## Static data of the campaign being played: the original one (DOG.EXE), extracted into
## res://data/dog_extracted/, or an own campaign (use_campaign), whose file brings its missions and those
## tables that differ from the original ones.
class_name DogData
extends RefCounted

const DogEntities := preload("res://src/dog/DogEntities.gd")
const DATA_ROOT := "res://data/dog_extracted/"
## Light and weather over the maps of the original in the look "Modern (3D)", by mission ("light" of a mission).
const LIGHT := "res://data/original_light.json"

## Tables an own campaign can replace: file name -> variable.
const CAMPAIGN_TABLES := {
	"tile_table": "tile_table", "spells": "spells_doc", "items": "items", "enemy_equipment_names": "enemy_equipment_names",
	"recruit_units": "recruit_units", "classes": "classes", "start_armies": "start_armies",
}

## The original's 18 and those an own campaign can add.
const MAX_SPELLS := 28

const MOVE_CLASS_COL := [0, 2, 8, 0, 0, 6, 0, 4, 4, 0, 6]
const MOVE_CLASS_KEYS := {
	0: "foot",
	2: "mounted",
	4: "hover",
	6: "flier",
	8: "aquatic",
}

const FORMATION_OFFSETS := [
	Vector2i(-1, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1),
	Vector2i(0, -2), Vector2i(0, 2), Vector2i(-2, 0), Vector2i(2, 0),
]

const CARDINAL_DIRS := [
	Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1),
]

## CMTAB.DAT step directions as cell-index offsets in the 64-wide grid: 0 = north, 1 = east, 2 = south, 3 = west.
const CMTAB_STEP := [-64, 1, 64, -1]
## Steps of a path in it.
const CMTAB_STEPS := 8

var tile_table: Array = []          # 391 entries (DS:0x0DAC)
var spells_doc: Dictionary = {}:
	set(value):
		spells_doc = value
		spells = value.get("spells", [])
		aoe_tables = value.get("aoe_tables", {})
var spells: Array = []              # 18 entries
var aoe_tables: Dictionary = {}     # half_plane_counts, tile_offsets, ring_distances
var items: Array = []               # 15 entries
var enemy_equipment_names: Array = []  # 44 display names (DS:0x862A) with their worth: {name, ap, vp}; plain names in older campaigns
var recruit_units: Array = []       # 61 entries
var classes: Array = []             # 30 entries
var start_armies: Dictionary = {}   # leaders[22], members[200]
var enemy_armies: Dictionary = {}   # "1".."16" -> {leaders, members}
var enl16_waves: Dictionary = {}    # "1".."8" -> {leaders, members, gfx_ids}
var lfc_tables: Dictionary = {}     # tile set "1".."20" -> terrain (tile_table index) of each tile picture
var floods: Dictionary = {}         # "floodl5a.tab" -> {waves: ...}
var levels_by_id: Dictionary = {}   # int(level) -> "mission" of data/campaign_schema.json
var cmtab_paths: PackedInt64Array = PackedInt64Array()  # 1400 CMTAB.DAT path codes
## CMTAB.DAT as a prefix tree: paths that share their first steps share nodes. Node 0 is the root, and the nodes below a
## node come right after it. For node n: its step direction, depth (1 = first step), parent, the first node that is not
## below it any more, and the lowest CMTAB index of the paths that start with the steps leading to n.
var cmtab_dir: PackedInt32Array = PackedInt32Array()
var cmtab_depth: PackedInt32Array = PackedInt32Array()
var cmtab_parent: PackedInt32Array = PackedInt32Array()
var cmtab_after: PackedInt32Array = PackedInt32Array()
var cmtab_first_path: PackedInt32Array = PackedInt32Array()
var loaded: bool = false
## The own campaign in use (the content of its file), {} for the original one.
var campaign: Dictionary = {}
## What the own pictures of the campaign say of the rules: tile set -> {tile: tile_table index}, and "sheet/row" of a
## figure -> the original row whose way of fighting it has.
var _picture_terrain: Dictionary = {}
var _fights_like: Dictionary = {}
var _original: Dictionary = {}      # variable name -> value of the original campaign


## A table of the original an own campaign can change, as it is changed: the names of the equipment with their worth.
static func original_table(key: String) -> Variant:
	var table: Variant = JSON.parse_string(FileAccess.get_file_as_string("%s%s.json" % [DATA_ROOT, key]))
	if key != "enemy_equipment_names":
		return table
	var worth: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/equipment_values.json"))
	return range(table.size()).map(func(i: int) -> Dictionary: return {"name": table[i], "ap": worth[i][0], "vp": worth[i][1]})


func reload_all() -> bool:
	loaded = false
	return load_all()


## Switches to an own campaign, or with {} back to the original one.
func use_campaign(doc: Dictionary) -> void:
	load_all()
	campaign = doc
	for key in _original:
		set(key, _original[key])
	_read_pictures(doc.get("pictures", {}))
	if doc.is_empty():
		return
	var tables: Dictionary = doc.get("tables", {})
	for key in CAMPAIGN_TABLES:
		if tables.has(key):
			set(CAMPAIGN_TABLES[key], tables[key])
	levels_by_id = {}
	enemy_armies = {}
	for m in doc["missions"]:
		levels_by_id[int(m["level"])] = m
		enemy_armies[str(int(m["level"]))] = {"leaders": m.get("army", [])}


func _read_pictures(pictures: Dictionary) -> void:
	_picture_terrain = {}
	_fights_like = {}
	for id: String in pictures:
		var names := id.split("/")
		if names[0] == "tile" and pictures[id].has("terrain"):
			_picture_terrain.get_or_add(int(names[1]), {})[int(names[2])] = int(pictures[id]["terrain"])
		elif names[0] == "figure" and pictures[id].has("like"):
			_fights_like["%s/%s" % [names[1], names[2]]] = int(pictures[id]["like"])


## The original figure whose way of fighting the units of a leader have (DogBattle): their own, or the one an own
## picture names.
func fighting_figure(lead: Dictionary) -> int:
	var row := int(lead.get("combat_archetype", 0))
	var sheet := "oa" if DogEntities.OWN_FIGURES.has(int(lead.get("id", -1))) else "ea"
	return int(_fights_like.get("%s/%d" % [sheet, row], row))


func load_all() -> bool:
	if loaded:
		return true
	tile_table = _read_json(DATA_ROOT + "tile_table.json")
	spells_doc = _read_json(DATA_ROOT + "spells.json")
	items = _read_json(DATA_ROOT + "items.json")
	enemy_equipment_names = original_table("enemy_equipment_names")
	recruit_units = _read_json(DATA_ROOT + "recruit_units.json")
	classes = _read_json(DATA_ROOT + "classes.json")
	start_armies = _read_json(DATA_ROOT + "start_armies.json")
	enemy_armies = _read_json(DATA_ROOT + "enemy_armies.json")
	enl16_waves = _read_json(DATA_ROOT + "enl16_waves.json")
	lfc_tables = _read_json(DATA_ROOT + "lfc_tables.json")
	floods = _read_json(DATA_ROOT + "floods.json")
	levels_by_id = {}
	var lights: Dictionary = _read_json(LIGHT)
	for lv in _read_json(DATA_ROOT + "levels.json"):
		levels_by_id[int(lv["level"])] = _mission_form(lv).merged({"light": lights[str(int(lv["level"]))]})
	for key in CAMPAIGN_TABLES.values() + ["levels_by_id", "enemy_armies"]:
		_original[key] = get(key)
	campaign = {}
	var cm: Dictionary = _read_json(DATA_ROOT + "cmtab.json")
	_build_cmtab(cm.get("paths", []))
	loaded = not tile_table.is_empty() and not spells.is_empty() and not levels_by_id.is_empty() and not cmtab_paths.is_empty()
	return loaded


## A record of levels.json in the form of a mission.
static func _mission_form(lv: Dictionary) -> Dictionary:
	var m: Dictionary = lv.duplicate()
	m.erase("flags")
	m.erase("rules")
	var flags: Dictionary = lv.get("flags", {})
	m["own_heroes"] = lv["own_heroes"].duplicate()
	for h in flags.get("extra_own", []):
		m["own_heroes"].append(h.merged({"guest": true}))
	m["start_dialogues"] = flags.get("stseq", []).map(func(n: float) -> String: return "stseq%d" % int(n))
	if bool(flags.get("fog", false)):
		m["fog"] = {}
	m["compact_heroes"] = bool(flags.get("compact_heroes", false))
	if lv.has("marker"):
		m["closed_cells"] = [[lv["marker"]["x"], lv["marker"]["y"]]]
	if lv.has("parent_level"):
		m["second_map_of"] = lv["parent_level"]
	return m


func _build_cmtab(paths: Array) -> void:
	cmtab_paths = PackedInt64Array(paths)
	cmtab_dir = PackedInt32Array()
	cmtab_depth = PackedInt32Array()
	cmtab_parent = PackedInt32Array()
	cmtab_after = PackedInt32Array()
	cmtab_first_path = PackedInt32Array()
	# A branch: its direction, its lowest path, the branches from there.
	var root := [-1, 0, []]
	for p in cmtab_paths.size():
		var branch := root
		for k in range(CMTAB_STEPS):
			var d: int = (cmtab_paths[p] >> (2 * k)) & 3
			var next: Array = branch[2].filter(func(b: Array) -> bool: return b[0] == d)
			if next.is_empty():
				next = [[d, p, []]]
				branch[2].append(next[0])
			branch = next[0]
	_number_cmtab(root, 0, -1)


func _number_cmtab(branch: Array, depth: int, parent: int) -> void:
	var node: int = cmtab_dir.size()
	cmtab_dir.append(branch[0])
	cmtab_depth.append(depth)
	cmtab_parent.append(parent)
	cmtab_after.append(0)
	cmtab_first_path.append(branch[1])
	var below: Array = branch[2]
	below.reverse()
	for b: Array in below:
		_number_cmtab(b, depth + 1, node)
	cmtab_after[node] = cmtab_dir.size()


func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		push_error("DogData: missing file " + path)
		return {}
	var txt: String = FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(txt)
	if parsed == null:
		push_error("DogData: invalid JSON in " + path)
		return {}
	return parsed


## The 64 x 65 tiles of a mission: its "map" (base64), or mapdat/MAPDAT{level}.DAT of the original.
func load_level_map_grid(level_id: int) -> PackedByteArray:
	var grid: PackedByteArray
	if levels_by_id.get(level_id, {}).has("map"):
		grid = Marshalls.base64_to_raw(levels_by_id[level_id]["map"])
	else:
		grid = FileAccess.get_file_as_bytes(DATA_ROOT + "mapdat/MAPDAT%d.DAT" % level_id)
	if grid.size() < 64 * 65:
		push_error("DogData: no map for mission %d" % level_id)
	grid.resize(64 * 65)
	return grid


## The set of tile pictures of a mission (assets/tiles/mappic<n>.png).
func tile_set(level_id: int) -> int:
	return int(levels_by_id.get(level_id, {}).get("tile_set", level_id if campaign.is_empty() else 1))


func move_class_for_type(move_type: int) -> String:
	var col: int = 0
	if move_type >= 0 and move_type < MOVE_CLASS_COL.size():
		col = MOVE_CLASS_COL[move_type]
	return str(MOVE_CLASS_KEYS.get(col, "foot"))


## Tile table entry of a raw map tile: TILE_TAB[LFC<level>[raw]] (MOD 22:0x0120, MOD 20:0x116A). A mission
## can name other terrain for single tiles of its set ("terrain": raw tile -> tile table index), and the own
## picture of a tile for the whole campaign.
## An index outside the table is a data error: it is reported and an empty entry is returned,
## which tile_move_cost treats as impassable.
func tile_entry(level_id: int, raw_tile_id: int) -> Dictionary:
	var own: Dictionary = levels_by_id.get(level_id, {}).get("terrain", {})
	var set_number := tile_set(level_id)
	var pictured: Dictionary = _picture_terrain.get(set_number, {})
	var lfc: Array = lfc_tables.get(str(set_number), [])
	var tab_idx: int = raw_tile_id
	if not own.is_empty() and own.has(str(raw_tile_id)):
		tab_idx = int(own[str(raw_tile_id)])
	elif pictured.has(raw_tile_id):
		tab_idx = int(pictured[raw_tile_id])
	elif raw_tile_id >= 0 and raw_tile_id < lfc.size():
		tab_idx = int(lfc[raw_tile_id])
	if tab_idx >= 0 and tab_idx < tile_table.size():
		return tile_table[tab_idx]
	push_error("DogData: level %d raw tile %d maps to tile table index %d outside 0..%d" % [level_id, raw_tile_id, tab_idx, tile_table.size() - 1])
	return {}


func tile_move_cost(level_id: int, raw_tile_id: int, move_type: int) -> int:
	var te: Dictionary = tile_entry(level_id, raw_tile_id)
	var mc: Dictionary = te.get(move_class_for_type(move_type), {})
	return int(mc.get("cost", 3000))


func tile_combat_bonus(level_id: int, raw_tile_id: int, move_type: int) -> int:
	var te: Dictionary = tile_entry(level_id, raw_tile_id)
	var mc: Dictionary = te.get(move_class_for_type(move_type), {})
	return int(mc.get("bonus", 0))


## Highest spell level (ST) a spell mask grants (MOD 09:0x00EC): spells 0..13 use two bits each
## (bits 2*id, 2*id+1), spells 14..17 one bit each (bits 28..31). Those an own campaign adds, 18..27, have two bits
## each behind them.
static func spell_max_st(mask: int, spell_id: int) -> int:
	if spell_id < 0 or spell_id >= MAX_SPELLS:
		return 0
	if spell_id >= 18:
		return (mask >> (32 + (spell_id - 18) * 2)) & 3
	if spell_id < 14:
		return (mask >> (spell_id * 2)) & 3
	return (mask >> (14 + spell_id)) & 1


func get_spell(spell_id: int) -> Dictionary:
	if spell_id >= 0 and spell_id < spells.size():
		return spells[spell_id]
	return {}


func get_item(item_id: int) -> Dictionary:
	if item_id >= 0 and item_id < items.size():
		return items[item_id]
	return {}


## Name of an equipment slot value as the information screen shows it (MOD 16:0x9A77E): for a
## hero of faction 0 the value is an item id (item table DS:0x419A); for any other faction it
## indexes the display names of DS:0x862A, which carry no item effect.
func equipment_name(value: int, faction: int) -> String:
	if faction == 0:
		return str(get_item(value).get("name", "Nichts")) if value > 0 else "Nichts"
	if value >= 0 and value < enemy_equipment_names.size():
		var piece: Variant = enemy_equipment_names[value]
		return str(piece["name"]) if piece is Dictionary else str(piece)
	return "Nichts"


## What the pieces in the hands of an enemy leader add to his AP and VP together. DOG.EXE has only their names, and the
## sum with every leader; equipment_values.json has the worth of each that explains these sums.
func equipment_bonus(slots: Array) -> Vector2i:
	var sum := Vector2i.ZERO
	for value in slots.slice(0, 2):
		var piece: Variant = enemy_equipment_names[int(value)] if int(value) < enemy_equipment_names.size() else null
		if piece is Dictionary:
			sum += Vector2i(int(piece.get("ap", 0)), int(piece.get("vp", 0)))
	return sum


## The heroes there are: the original's, and those the campaign has added a record for.
func hero_keys() -> Array:
	return DogEntities.HERO_IDS.keys().filter(func(key: String) -> bool:
		var leaders: Array = start_armies.get("leaders", [])
		var place: int = DogEntities.HERO_SLOTS[key]
		return place < leaders.size() and leaders[place] is Dictionary and not str(leaders[place].get("name", "")).is_empty())


func get_recruit_unit(unit_type_id: int) -> Dictionary:
	if unit_type_id >= 0 and unit_type_id < recruit_units.size():
		return recruit_units[unit_type_id]
	return {}


func get_promo_class(class_id: int) -> Dictionary:
	if class_id >= 0 and class_id < classes.size():
		return classes[class_id]
	return {}
