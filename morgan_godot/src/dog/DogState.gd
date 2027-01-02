## Exact runtime state for Death or Glory (DOG.EXE).
## Mirrors DS:0x5CE0 (OWN_LEAD), DS:0x6470 (EN_LEAD), DS:0x51EE/564E (MEMB),
## map_grid (64x65), occ_grid (64x65), flood cursors, and per-level event flags.
class_name DogState
extends RefCounted

const GRID_W := 64
const GRID_H := 65
const GRID_SIZE := 64 * 65  # 4160
## Events that are only shown on the map (TurnReplay): no save keeps them, a new turn drops old ones.
const REPLAY_EVENTS := ["spawn", "move", "attack", "rest", "spell", "player_done"]
## Value of the waypoint marker in occ_grid (MOD 17): figures pass its cell, none may stop there.
const MARKER_ID := 190

## Map being played: selects the map grid, the tile set, the mission record and, in own missions, the events.
var level: int = 1
## The mission of the campaign. It differs from `level` on a second map inside a mission (the prison, map 20,
## belongs to mission 12) and selects the level script, the enemy armies, spawn tables and boss drops.
var main_level: int = 1
var map_w: int = 30
var map_h: int = 43
## Number of the running round. A new game and a mission entered by winning the one before start at 1, a
## loaded chapter at 0 (main image, file 0x3E8A, 0x4705).
var round_num: int = 1
## Phases of the computer player (DS:0x7DE8). No level start resets it.
var enemy_phase: int = 0
var gold: int = 300
## In which way the built-in player plays this campaign (play/Style.gd), 0: not chosen.
var style: int = 0
## Heroes of the level list who recruit and equip before this mission.
var recruiters: Array = []
## Between DogEngine.prepare_level and deploy_level: the player recruits and equips, nobody is on the map.
var mustering: bool = false
## Leaders waiting for the player's choice of a class, fixed when the original checks for promotions.
var promotion_queue: Array = []
## Figures of the last battle or lethal spell (DS:0xE25A, DS:0x0204): rewards for a death go to the
## side of the other one (MOD 26:0x0800). -1 = none.
var last_attacker: int = -1
var last_defender: int = -1
## Leader id -> what the last equipment pass added to MV (Feuerstab, DS:0x0054) and to the command radius
## (Nachtschwert, DS:0x5B8A). Every range around the latter is wider by the same amount (MOD 21:0x0180).
## bb_raised: what it added to BB itself.
var mv_raised: Dictionary = {}
var radius_raised: Dictionary = {}
var bb_raised: Dictionary = {}
## Hero list of the equipment screen (MOD 03:0x098A): a shorter list leaves the old entries behind it.
var equip_list: Array = []
## Picture behind the battle scene (DS:0x86E2).
var battle_background: int = 0

var stage: int = 0            # DS:0x7DE6
var stage2: int = 0           # DS:0x7EF2
var gate_flag: int = 0        # DS:0x7ED6 (L6)
var flood_stage: int = 0      # DS:0x7ED8 (L6)
var collapse_active: bool = false
var submap_20: bool = false   # DS:0x803C (L12 -> L20)
var fog_enabled: bool = false # DS:0x7EDA (L7, L11)
## Fog of war (MOD 20:0x0ED8): map_grid holds the true tiles (DS:0x1D94 copy); a cell with
## fog_mask 1 shows fog_tile on the displayed map (DS:0xE690).
var fog_tile: int = 0          # DS:0x7EF0
var fog_mask := PackedByteArray()

## flood_name -> {"pos": next wave or record, "steps": waves or records per turn (0 = idle),
## "unit": "waves" | "triplets", "done": bool}; "wave" mirrors "pos". In own missions the key is the id
## of the mission's flood and "steps" may change by an event.
var flood_cursors: Dictionary = {}
var monk_respawns: Dictionary = {1: 0, 2: 0, 3: 0}  # L15 EN[1..3] evolution counters (DS:0x86FC, 0x86F8, 0x86FA)

## Hero leaders of the level list (DS:0xE638), built at level start from the listed heroes alive.
var own_list: Array = []
## Leaders in the order of the computer-player list (DS:0x7A5E / DS:0xE100 positions).
var ai_order: Array = []
## Set by the computer-player loop when a leader with faction >= 2 was processed (DS:0x7DE4).
var ai_hostile_seen: bool = false
## Heroes that are not on this level's map, kept for the next level (hero key -> leader record).
var benched_heroes: Dictionary = {}
## Script "original" (DOG.EXE level scripts, DogLevels) or "" (events of an own mission, DogEvents).
var level_script: String = ""
## Own missions: event id -> {"round": round it last happened in, "count": times it happened}.
var happened: Dictionary = {}
## Opened chests as "level:index".
var opened_chests: Array = []
## An enemy leader has stood on this map, so "all enemy leaders defeated" can be met (own missions).
var enemies_seen: bool = false
## Raw tiles that kill whoever stands on them and cannot enter them.
var deadly_tiles: Array = []
## Music pieces chosen by an event for the player's and the computer's round, [] = those of the mission.
var music: Array = []
## Text under the picture of the defeat {"de", "en"} (own missions).
var defeat_text: Dictionary = {}

var game_over: bool = false   # DS:0x7EE8
var level_won: bool = false
var campaign_won: bool = false # DS:0x7EE6
var lose_reason: String = ""
var win_reason: String = ""

var map_grid := PackedByteArray()  # raw MAPDAT tile IDs (64x65)
var occ_grid := PackedInt32Array() # 0 = empty, >0 = entity runtime ID

## Entity registry: id (int) -> Dictionary
## Leaders have kind == "lead", squad units have kind == "unit".
var entities: Dictionary = {}
var hero_ids_by_name: Dictionary = {}     # "Raven" -> id
var enemy_ids_by_slot: Dictionary = {}    # 0..7 -> id
var active_enemy_slots: Array = []        # ordered list of active enemy leader entity IDs
var ai_targets: Dictionary = {}           # enemy_leader_id -> target_entity_id (or -1 for waypoint)
var waypoint: Vector2i = Vector2i(7, 14)
var must_survive: Array = []              # entity IDs or hero names
## Not set by the rules: a berserk attack happens inside DogRules.move_unit and is returned as "auto_attack".
var berserk_flag: bool = false
## Unit that may still attack after an interactive move: MOD 22:0x1234 highlights the adjacent
## targets (DS:0x7C40 = 1) and the next click attacks (MOD 09:0x1BA1 -> MOD 26:0x13E4).
var post_move_attack_eid: int = -1
## Items in the player's hand on the equipment screen: in the original missions the reward of the last
## won mission, at most one; other levels collect chest finds and boss drops here.
var party_bag: Array = []
## Human-readable text log (last 64 lines); event_seq counts every line written.
var event_log: Array = []
var event_seq: int = 0
## Events for the UI in the order they happened; the UI takes them (take_events). Each is a
## Dictionary with "type":
##   stseq   {key}                                  dialogue sequence (STSEQ) to play
##   chest   {x, y, gold, xp, item_id, by}          a chest was opened by figure `by`
##   death   {eid, figure, name, portrait, death_text}   a figure died, `figure` as it stood there; only
##                                                  a leader has a name and last words (MOD 16:0x0BC2)
##   reward  {name, gold, xp, item_id}              a leader was defeated (MOD 26:0x055A); item_id names
##                                                  the mission's item, which comes with the victory
##                                                  (levels without the original script: at once)
##   promotion {leader_id}                          the player has to choose a class (pending_promotion)
##   quake   {duration}                             the map shakes (L7), 0.9 seconds without a duration
##   land    {tiles}                                tiles have changed: [[x, y, tile, the tile before]]
##   submap  {level}                                the map switched (L12 -> L20)
##   view    {x, y}                                 the view goes to a cell (own missions)
##   sound   {name}                                 a sound (own missions)
##   music   {}                                     the music of the battle has changed (own missions)
##   blink   {ids}                                  figures that have appeared blink (own missions)
##   leave   {figures, blink}                       figures leave the map (own missions)
##   rest    {eid, name, healed}                    healed: [{id, le}] of all figures that rested
##   spell   {caster_id, name, spell_id, tx, ty, cells, affected}   cells: where its pictures appear
## and, only while end_turn runs:
##   spawn   {eid, entity}                          a figure appears
##   move    {id, eid, name, from, to, path, area, faction}   area: the cells lit (DogRules.move_area)
##   attack  {att_id, def_id, att_snap, def_snap, AP/VP values, att_le, def_le, x, y, lit}   lit: the
##                                                  cells of both and of all the attacker could strike
##   player_done {}                                 the player's squads have moved, the computer follows
var events: Array = []
## The entities the recorded events start from: as end_turn began, or after the last promotion in it.
var turn_start_entities: Dictionary = {}
var rng := ExeRandom.new()


## The C runtime rand() of DOG.EXE (0x9B0:0x0CE8): state = state * 0x343FD + 0x269EC3 (32 bit),
## result = (state >> 16) & 0x7FFF. Setting seed works like srand(seed).
class ExeRandom:
	var state: int = 0
	var seed: int = 0:
		set(value):
			seed = value
			state = value & 0xFFFFFFFF

	func rand() -> int:
		state = (state * 0x343FD + 0x269EC3) & 0xFFFFFFFF
		return (state >> 16) & 0x7FFF


func _init() -> void:
	map_grid.resize(GRID_SIZE)
	map_grid.fill(0)
	occ_grid.resize(GRID_SIZE)
	occ_grid.fill(0)
	fog_mask.resize(GRID_SIZE)
	fog_mask.fill(0)
	rng.seed = 1337


## A copy that shares nothing with this state.
func copy() -> DogState:
	var c := DogState.new()
	c.assign(self)
	return c


## Takes over every value of src (deep copies). References to this state stay valid.
func assign(src: DogState) -> void:
	for p in get_property_list():
		if (int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE) == 0:
			continue
		var key: String = str(p["name"])
		var v: Variant = src.get(key)
		if key == "rng":
			rng.seed = src.rng.seed
			rng.state = src.rng.state
		elif v is Array or v is Dictionary:
			set(key, v.duplicate(true))
		elif v is PackedByteArray or v is PackedInt32Array:
			set(key, v.duplicate())
		else:
			set(key, v)


func campaign_level() -> int:
	return main_level


func add_event(ev: Dictionary) -> void:
	events.append(ev)


## Removes and returns the events whose type is in `types` (all events when empty), from index
## `from` on, in order; the other events stay. What changes the land without a pause is one event.
func take_events(types: Array = [], from: int = 0) -> Array:
	var taken: Array = []
	var kept: Array = events.slice(0, from)
	for i in range(from, events.size()):
		var ev: Dictionary = events[i]
		if types.is_empty() or types.has(str(ev.get("type", ""))):
			if str(ev.get("type", "")) == "land" and not taken.is_empty() and str(taken[-1]["type"]) == "land":
				taken[-1] = {"type": "land", "tiles": taken[-1]["tiles"] + ev["tiles"]}
			else:
				taken.append(ev)
		else:
			kept.append(ev)
	events = kept
	return taken


## Keys of the dialogue sequences waiting in the event list.
func stseq_keys() -> Array:
	var out: Array = []
	for ev in events:
		if str(ev.get("type", "")) == "stseq":
			out.append(str(ev.get("key", "")))
	return out


static func cell_idx(x: int, y: int) -> int:
	return y * GRID_W + x


static func idx_to_xy(idx: int) -> Vector2i:
	return Vector2i(idx & 63, idx >> 6)


## Cells of the range diamond of MOD 21:0x0072 around (cx, cy), as grid indices in row-major order:
## the centre and, for a + b <= r, (x+a, y-b) if x+a < W and y-b > 1; (x-a, y+b) if x-a > 1 and
## y+b < H-1; (x+b, y+a) if y+a < H-1 and x+b < W; (x-b, y-a) if y-a > 1 and x-1 > 1.
func range_cells(cx: int, cy: int, r: int) -> Array:
	var c: int = cell_idx(cx, cy)
	var seen := {c: true}
	for a in range(max(r, 0) + 1):
		for b in range(r + 1 - a):
			if cx + a < map_w and cy - b > 1:
				seen[c - b * 64 + a] = true
			if cx - a > 1 and cy + b < map_h - 1:
				seen[c + b * 64 - a] = true
			if cy + a < map_h - 1 and cx + b < map_w:
				seen[c + a * 64 + b] = true
			if cy - a > 1 and cx - 1 > 1:
				seen[c - a * 64 - b] = true
	var out: Array = []
	for k in seen:
		if int(k) >= 0 and int(k) < GRID_SIZE:
			out.append(int(k))
	out.sort()
	return out


## Whether a cell of the map is one of range_cells.
func is_in_range(cx: int, cy: int, r: int, x: int, y: int) -> bool:
	var dx: int = x - cx
	var dy: int = y - cy
	if dx == 0 and dy == 0:
		return true
	if absi(dx) + absi(dy) > r:
		return false
	if dy <= 0 and y > 1 and (dx >= 0 and x < map_w or dx <= 0 and cx > 2):
		return true
	return dy >= 0 and y < map_h - 1 and (dx >= 0 and x < map_w or dx <= 0 and x > 1)


func in_bounds(x: int, y: int) -> bool:
	return x >= 0 and x < map_w and y >= 0 and y < map_h


func get_tile(x: int, y: int) -> int:
	if x < 0 or x >= GRID_W or y < 0 or y >= GRID_H:
		return 0
	return int(map_grid[y * GRID_W + x])


func set_tile(x: int, y: int, tid: int) -> void:
	var before := get_tile(x, y)
	if x >= 0 and x < GRID_W and y >= 0 and y < GRID_H and before != tid & 0xFF:
		map_grid[y * GRID_W + x] = tid & 0xFF
		add_event({"type": "land", "tiles": [[x, y, tid & 0xFF, before]]})


func is_fogged(x: int, y: int) -> bool:
	if not fog_enabled or x < 0 or x >= GRID_W or y < 0 or y >= GRID_H:
		return false
	return fog_mask[y * GRID_W + x] != 0


## Tile of the displayed map (DS:0xE690): the fog tile on fogged cells, else the true tile.
func view_tile(x: int, y: int) -> int:
	if is_fogged(x, y):
		return fog_tile
	return get_tile(x, y)


## Tile whose movement cost applies (MOD 22:0x0168): with fog on, a mover whose leader faction is 0
## pays the displayed map (fog tile on fogged cells), every other mover the true map.
func movement_tile_idx(idx: int, mover_faction: int) -> int:
	if idx < 0 or idx >= GRID_SIZE:
		return 0
	if fog_enabled and mover_faction == 0 and fog_mask[idx] != 0:
		return fog_tile
	return int(map_grid[idx])


func get_occ(x: int, y: int) -> int:
	if x < 0 or x >= GRID_W or y < 0 or y >= GRID_H:
		return 0
	return int(occ_grid[y * GRID_W + x])


## Id of the figure on a cell, 0 without one (the waypoint marker is none).
func figure_at(x: int, y: int) -> int:
	var occ: int = get_occ(x, y)
	return 0 if occ == MARKER_ID else occ


func set_occ(x: int, y: int, eid: int) -> void:
	if x >= 0 and x < GRID_W and y >= 0 and y < GRID_H:
		occ_grid[y * GRID_W + x] = eid


func get_entity(eid: int) -> Dictionary:
	return entities.get(eid, {})


func get_owner_leader(ent: Dictionary) -> Dictionary:
	if ent.is_empty():
		return {}
	if str(ent.get("kind", "")) == "lead":
		return ent
	return entities.get(int(ent.get("owner_id", 0)), {})


func is_hostile(ent_a: Dictionary, ent_b: Dictionary) -> bool:
	var la: Dictionary = get_owner_leader(ent_a)
	var lb: Dictionary = get_owner_leader(ent_b)
	if la.is_empty() or lb.is_empty():
		return false
	var fa: int = int(la.get("faction", 0))
	var fb: int = int(lb.get("faction", 0))
	if fa == 1:
		fa = 0
	if fb == 1:
		fb = 0
	return fa != fb


func is_allied_to_player(ent: Dictionary) -> bool:
	var l: Dictionary = get_owner_leader(ent)
	if l.is_empty():
		return false
	return int(l.get("faction", 0)) < 2


## random(n) of MOD 09:0x0000: 0 for n <= 0, otherwise rand() values are drawn until one is
## in 0..n, so the result is uniform over 0..n inclusive.
func rand_int(n: int) -> int:
	if n <= 0:
		return 0
	while true:
		var r: int = rng.rand()
		if r <= n:
			return r
	return 0


func log_event(msg: String) -> void:
	event_seq += 1
	event_log.append(msg)
	if event_log.size() > 64:
		event_log.pop_front()


func queue_stseq(key: String) -> void:
	if not key.is_empty():
		add_event({"type": "stseq", "key": key.to_lower()})


func place_entity(ent: Dictionary, x: int, y: int) -> bool:
	if not in_bounds(x, y):
		return false
	var old_x: int = int(ent.get("x", -1))
	var old_y: int = int(ent.get("y", -1))
	var eid: int = int(ent["id"])
	if old_x >= 0 and old_y >= 0 and get_occ(old_x, old_y) == eid:
		set_occ(old_x, old_y, 0)
	ent["x"] = x
	ent["y"] = y
	set_occ(x, y, eid)
	return true


func remove_entity_from_grid(eid: int) -> void:
	var ent: Dictionary = entities.get(eid, {})
	if ent.is_empty():
		return
	var x: int = int(ent.get("x", -1))
	var y: int = int(ent.get("y", -1))
	if x >= 0 and y >= 0 and get_occ(x, y) == eid:
		set_occ(x, y, 0)
	ent["x"] = -1
	ent["y"] = -1


func rebuild_occupancy() -> void:
	for i in range(GRID_SIZE):
		if occ_grid[i] != MARKER_ID:
			occ_grid[i] = 0
	for k in entities:
		var ent: Dictionary = entities[k]
		if int(ent.get("le", 0)) <= 0:
			continue
		var x: int = int(ent.get("x", -1))
		var y: int = int(ent.get("y", -1))
		if x >= 0 and y >= 0 and in_bounds(x, y):
			set_occ(x, y, int(ent.get("id", int(k))))


func to_dict() -> Dictionary:
	return {
		"level": level,
		"main_level": main_level,
		"map_w": map_w,
		"map_h": map_h,
		"round": round_num,
		"enemy_phase": enemy_phase,
		"gold": gold,
		"style": style,
		"mustering": mustering,
		"recruiters": recruiters.duplicate(),
		"promotion_queue": promotion_queue.duplicate(),
		"last_attacker": last_attacker,
		"last_defender": last_defender,
		"mv_raised": mv_raised.duplicate(),
		"radius_raised": radius_raised.duplicate(),
		"bb_raised": bb_raised.duplicate(),
		"equip_list": equip_list.duplicate(),
		"battle_background": battle_background,
		"stage": stage,
		"stage2": stage2,
		"gate_flag": gate_flag,
		"flood_stage": flood_stage,
		"collapse_active": collapse_active,
		"submap_20": submap_20,
		"fog_enabled": fog_enabled,
		"fog_tile": fog_tile,
		"fog_mask": Array(fog_mask),
		"own_list": own_list.duplicate(),
		"ai_order": ai_order.duplicate(),
		"ai_hostile_seen": ai_hostile_seen,
		"benched_heroes": benched_heroes.duplicate(true),
		"script": level_script,
		"happened": happened.duplicate(true),
		"opened_chests": opened_chests.duplicate(),
		"enemies_seen": enemies_seen,
		"deadly_tiles": deadly_tiles.duplicate(),
		"music": music.duplicate(),
		"defeat_text": defeat_text.duplicate(),
		"game_over": game_over,
		"level_won": level_won,
		"campaign_won": campaign_won,
		"lose_reason": lose_reason,
		"win_reason": win_reason,
		"waypoint": [waypoint.x, waypoint.y],
		"must_survive": must_survive.duplicate(),
		"party_bag": party_bag.duplicate(),
		"flood_cursors": flood_cursors.duplicate(true),
		"monk_respawns": monk_respawns.duplicate(true),
		"entities": entities.duplicate(true),
		"hero_ids_by_name": hero_ids_by_name.duplicate(true),
		"enemy_ids_by_slot": enemy_ids_by_slot.duplicate(true),
		"active_enemy_slots": active_enemy_slots.duplicate(),
		"ai_targets": ai_targets.duplicate(true),
		"map_grid": Array(map_grid),
		"occ_grid": Array(occ_grid),
		"rng_seed": str(rng.seed),
		"rng_state": str(rng.state),
		"berserk_flag": berserk_flag,
		"post_move_attack_eid": post_move_attack_eid,
		"events": _saved_events(),
	}


## Events kept in a save: the turn replay is not (it is shown while end_turn's result is played).
func _saved_events() -> Array:
	var out: Array = []
	for ev in events:
		if not REPLAY_EVENTS.has(str(ev.get("type", ""))):
			out.append(ev.duplicate(true))
	return out


## JSON turns every number into a float; the state only holds whole numbers.
static func _ints(v: Variant) -> Variant:
	match typeof(v):
		TYPE_FLOAT:
			return int(v) if v == floorf(v) else v
		TYPE_ARRAY:
			var a: Array = []
			for x in v:
				a.append(_ints(x))
			return a
		TYPE_DICTIONARY:
			var out: Dictionary = {}
			for k in v:
				out[k] = _ints(v[k])
			return out
	return v


## Older states name one holder of the Feuerstab (5) and of the Nachtschwert (8), or none.
func _raised_by(d: Dictionary, key: String, item: int) -> Dictionary:
	if d.has(key):
		return {} if int(d[key]) < 0 else {int(d[key]): 1}
	for id in entities:
		var l: Dictionary = entities[id]
		if str(l.get("kind", "")) == "lead" and int(l.get("faction", 2)) == 0 and (l["equip_slots"] as Array).slice(0, 2).has(item) \
				and (item != 5 or int(l["max_mp"]) != 0):
			return {int(id): 1}
	return {}


static func _int_keys(d: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in d:
		out[int(k)] = d[k]
	return out


func from_dict(src: Dictionary) -> void:
	var d: Dictionary = _ints(src)
	level = int(d.get("level", 1))
	main_level = int(d.get("main_level", 12 if level == 20 else level))
	map_w = int(d.get("map_w", 30))
	map_h = int(d.get("map_h", 43))
	round_num = int(d.get("round", 1))
	enemy_phase = int(d.get("enemy_phase", 0))
	gold = int(d.get("gold", 300))
	style = int(d.get("style", 0))
	recruiters = d.get("recruiters", []).duplicate()
	mustering = bool(d.get("mustering", false))
	promotion_queue = d.get("promotion_queue", []).duplicate()
	last_attacker = int(d.get("last_attacker", -1))
	last_defender = int(d.get("last_defender", -1))
	equip_list = d.get("equip_list", []).duplicate()
	battle_background = int(d.get("battle_background", 0))
	stage = int(d.get("stage", 0))
	stage2 = int(d.get("stage2", 0))
	gate_flag = int(d.get("gate_flag", 0))
	flood_stage = int(d.get("flood_stage", 0))
	collapse_active = bool(d.get("collapse_active", false))
	submap_20 = bool(d.get("submap_20", false))
	fog_enabled = bool(d.get("fog_enabled", false))
	fog_tile = int(d.get("fog_tile", 0))
	var fm: Array = d.get("fog_mask", [])
	fog_mask.resize(GRID_SIZE)
	fog_mask.fill(0)
	for i in range(min(fm.size(), GRID_SIZE)):
		fog_mask[i] = int(fm[i]) & 0xFF
	own_list = d.get("own_list", []).duplicate()
	ai_order = d.get("ai_order", []).duplicate()
	ai_hostile_seen = bool(d.get("ai_hostile_seen", false))
	benched_heroes = d.get("benched_heroes", {}).duplicate(true)
	level_script = str(d.get("script", ""))
	happened = d.get("happened", {}).duplicate(true)
	opened_chests = d.get("opened_chests", []).duplicate()
	enemies_seen = bool(d.get("enemies_seen", false))
	deadly_tiles = d.get("deadly_tiles", []).duplicate()
	music = d.get("music", []).duplicate()
	defeat_text = d.get("defeat_text", {}).duplicate()
	game_over = bool(d.get("game_over", false))
	level_won = bool(d.get("level_won", false))
	campaign_won = bool(d.get("campaign_won", false))
	lose_reason = str(d.get("lose_reason", ""))
	win_reason = str(d.get("win_reason", ""))
	var wp: Array = d.get("waypoint", [0, 0])
	waypoint = Vector2i(int(wp[0]), int(wp[1]))
	must_survive = d.get("must_survive", []).duplicate()
	party_bag = _ints(d.get("party_bag", []))
	flood_cursors = d.get("flood_cursors", {}).duplicate(true)
	monk_respawns.clear()
	var raw_mr: Dictionary = d.get("monk_respawns", {1: 0, 2: 0, 3: 0})
	for k in raw_mr:
		monk_respawns[int(k)] = int(raw_mr[k])
	entities.clear()
	var raw_ents: Dictionary = d.get("entities", {})
	for k in raw_ents:
		entities[int(k)] = raw_ents[k].duplicate(true)
	mv_raised = _int_keys(d["mv_raised"]) if d.has("mv_raised") else _raised_by(d, "feuerstab_holder", 5)
	radius_raised = _int_keys(d["radius_raised"]) if d.has("radius_raised") else _raised_by(d, "nachtschwert_holder", 8)
	bb_raised = _int_keys(d["bb_raised"]) if d.has("bb_raised") else radius_raised.duplicate()
	hero_ids_by_name = d.get("hero_ids_by_name", {}).duplicate(true)
	enemy_ids_by_slot.clear()
	var raw_es: Dictionary = d.get("enemy_ids_by_slot", {})
	for k in raw_es:
		enemy_ids_by_slot[int(k)] = int(raw_es[k])
	active_enemy_slots = d.get("active_enemy_slots", []).duplicate()
	ai_targets.clear()
	var raw_at: Dictionary = d.get("ai_targets", {})
	for k in raw_at:
		ai_targets[int(k)] = int(raw_at[k])
	var mg: Array = d.get("map_grid", [])
	map_grid.resize(GRID_SIZE)
	for i in range(min(mg.size(), GRID_SIZE)):
		map_grid[i] = int(mg[i]) & 0xFF
	var og: Array = d.get("occ_grid", [])
	occ_grid.resize(GRID_SIZE)
	for i in range(min(og.size(), GRID_SIZE)):
		occ_grid[i] = int(og[i])
	berserk_flag = bool(d.get("berserk_flag", false))
	post_move_attack_eid = int(d.get("post_move_attack_eid", -1))
	events.clear()
	turn_start_entities.clear()
	for ev in d.get("events", []):
		if ev is Dictionary:
			events.append(ev.duplicate(true))
	# Older states: queued dialogue keys and an uncollected boss drop.
	for key in d.get("pending_stseqs", []):
		queue_stseq(str(key))
	var drop: int = int(d.get("pending_item_id", 0))
	if drop > 0:
		party_bag.append(drop)
	if d.has("rng_seed"):
		rng.seed = str(d["rng_seed"]).to_int()
	if d.has("rng_state"):
		rng.state = str(d["rng_state"]).to_int() & 0xFFFFFFFF
