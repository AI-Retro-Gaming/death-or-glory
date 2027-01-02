## What the player knows of a battle while he thinks about an order: who is there, where the enemies can strike, how far
## it is from everywhere to a place. Each thing is found out once and kept as long as it holds.
extends RefCounted

const Floods := preload("res://src/play/Floods.gd")
const Goals := preload("res://src/play/Goals.gd")
const Past := preload("res://src/play/Past.gd")
const Ways := preload("res://src/play/Ways.gd")

## The ways of the player's figures lead round those who turn the dead into their own: near them every step counts as one
## more for every step nearer than they can come in so many rounds.
const ROUNDS_AWAY := 2
## Who has gone out of sight is reckoned with for so many rounds where he was last seen.
const REMEMBERED := 4

## Whoever has not moved in so many rounds is not going to come.
const SETTLED := 2
## A way takes somewhat longer than it would without enemies: so many times as long when somebody wants to be sure of it,
## and at the least.
const SURELY := 1.5
const AT_LEAST := 1.25
## How many steps longer a way seems over a cell that will be closed by then.
const STEPS_ROUND_FLOODS := 60
## Whoever has fewer rounds left to leave a cell before water or lava cuts it off should go; with less than one it is too late.
const LEAVE := 3.0
## The effect of a spell that takes LE (spells.json).
const DAMAGE := 1

var eng: DogEngine
var st: DogState
var goals: Goals
var past := Past.new()
## What the mission wants now (Goals.now).
var goal := {}
## The enemies in sight.
var foes: Array = []

## For so many rounds the groups wait (Temper.wait).
var _wait: float
## What it costs to come where slower enemies can strike (Temper.detour).
var _detour: float
var _round := -1
## Cell index -> the enemies that can strike there.
var _threat := {}
## Cell index -> how many LE the spells of the enemies cost a leader there.
var _magic := {}
## The enemies who can strike an ally the mission is lost with, whom nobody can call back, by id.
var _hunters := {}
## Fields of ways (way_to), kept like _ranges: a friend who has gone on since hardly changes a way.
var _fields := {}
## What some cells cost more on these ways, by points of movement: {cell index: cost}.
var _tolls := {}
## The same near those who turn the dead: cell index -> cost; null until somebody asks.
var _tolls_of_ghouls: Variant = null
## Cells an enemy can strike, by _place_of, {cell: true}: kept for the round, as long as nobody of the player's side comes
## or goes there and closes or opens a way.
var _strikes := {}
## Where the player's side stood when that was found out: cell index by id.
var _stood := {}
## Who stood where when _threat was found out.
var _threat_of: Array = []
## The cells the player's own figures can go to, kept until an enemy falls or the ground changes: by _place_of,
## {cell: true}.
var _ranges := {}
var _known_of := Vector2i.ZERO
## Cell index -> in how many rounds a flood closes it; null until somebody asks.
var _closing: Variant = null
## How far every cell is from the ground that stays open, floods included (rounds_left), kept like _fields.
var _refuges := {}
## Attack and defence of the enemies where they stand, by id.
var _powers := {}
## Whether an enemy leader comes back when he falls, by id.
var _rising := {}


func _init(engine: DogEngine, wait := 0.0, detour := 0.0) -> void:
	eng = engine
	_wait = wait
	_detour = detour
	st = engine.state
	goals = Goals.new(engine)


## Whether a new round has begun since the last call.
func begin_round() -> bool:
	st = eng.state
	if _round == st.round_num:
		return false
	var are_foes_near := own().any(func(f: Dictionary) -> bool: return is_leader(f) and not foes_near(f).is_empty())
	past.begin_round(st.round_num, _wait, _gains(), _marchers(), are_foes_near)
	past.note_the_wounded(_wounded_foes())
	_look_into_the_dark()
	_round = st.round_num
	_strikes.clear()
	_ranges.clear()
	_forget_ways()
	_threat.clear()
	_magic.clear()
	_threat_of = []
	return true


## The ids of the enemy leaders in sight who are wounded.
func _wounded_foes() -> Array:
	return st.entities.values().filter(func(f: Dictionary) -> bool:
		return is_leader(f) and is_there(f) and int(f["le"]) < 9 and not st.is_allied_to_player(f) and not st.is_fogged(int(f["x"]), int(f["y"]))).map(func(f: Dictionary) -> int: return int(f["id"]))


## The leaders who go somewhere: those with men, and those whose death is the defeat.
func _marchers() -> Array:
	return own().filter(func(f: Dictionary) -> bool: return is_leader(f) and (is_precious(f) or not men_of(f).is_empty()))


## How many enemies have fallen and events have happened: both bring the player on.
func _gains() -> int:
	return goals.count_of_events() + st.entities.values().filter(func(f: Dictionary) -> bool:
		return int(f["le"]) <= 0 and int(st.get_owner_leader(f).get("faction", 0)) == 2).size()


## Who is in sight, and what the mission wants.
func look() -> void:
	st = eng.state
	_closing = null
	foes = st.entities.values().filter(func(f: Dictionary) -> bool:
		return is_there(f) and not st.is_allied_to_player(f) and not st.is_fogged(int(f["x"]), int(f["y"])))
	for foe: Dictionary in foes:
		past.sightings[int(foe["id"])] = [st.round_num, cell_of(foe), foe["name"]]
	past.lives.clear()
	for lead: Dictionary in own().filter(is_leader):
		past.lives[int(lead["id"])] = int(lead["le"])
	_powers.clear()
	_rising.clear()
	_watch_for_newcomers()
	goal = goals.now()
	var now := Vector2i(foes.size(), goals.count_of_events())
	if now != _known_of:
		_known_of = now
		_ranges.clear()
		_forget_ways()


## A leader has been hit since the last look, and nobody in sight can have done it: a magician stands in the dark. His name is
## all the player learns of him, so he counts as if he stood in the nearest cell nobody can see.
func _look_into_the_dark() -> void:
	for lead: Dictionary in own().filter(is_leader):
		if int(lead["le"]) >= int(past.lives.get(int(lead["id"]), 0)):
			continue
		var magicians := st.entities.values().filter(func(foe: Dictionary) -> bool:
			return is_there(foe) and not st.is_allied_to_player(foe) and is_leader(foe) and _spell_of(foe).x >= 0)
		if magicians.is_empty():
			continue
		var near := func(foe: Dictionary) -> int: return absi(int(foe["x"]) - int(lead["x"])) + absi(int(foe["y"]) - int(lead["y"]))
		var magician: Dictionary = magicians.reduce(func(a: Dictionary, b: Dictionary) -> Dictionary: return b if near.call(b) < near.call(a) else a)
		if not st.is_fogged(int(magician["x"]), int(magician["y"])):
			continue
		var way := way_to([cell_of(lead)], magician)
		var dark := range(way.size()).filter(func(idx: int) -> bool: return way[idx] < Ways.FAR and st.is_fogged(DogState.idx_to_xy(idx).x, DogState.idx_to_xy(idx).y))
		if not dark.is_empty():
			var place := dark.reduce(func(a: int, b: int) -> int: return b if way[b] < way[a] else a) as int
			past.sightings[int(magician["id"])] = [st.round_num, DogState.idx_to_xy(place), magician["name"]]


func _forget_ways() -> void:
	_fields.clear()
	_refuges.clear()
	_tolls.clear()
	_tolls_of_ghouls = null


func _watch_for_newcomers() -> void:
	for foe: Dictionary in foes:
		var who := [int(foe["id"]), str(foe["name"])]
		if is_leader(foe) and not past.seen.has(who) and not turns_the_dead(foe):
			past.seen[who] = cell_of(foe)
			past.lull = 0


## Whether the groups let the enemies come: not when somebody gets away meanwhile, not when they have somewhere to go and
## ghouls are near, and not for ever because a single one comes, strikes and goes again.
func is_waiting() -> bool:
	return past.lull < _wait and not past.formation.get("is_out", false) and past.standstill < Past.IN_VAIN and is_anybody_coming() and goals.fugitive().is_empty() and not (goal.has("who") and is_haunted())


## Whether one of the enemy leaders seen so far is on his way, as far as the player can see: some hold their place.
func is_anybody_coming() -> bool:
	return past.lull < SETTLED or past.seen.keys().any(func(who: Array) -> bool:
		var foe := st.get_entity(who[0])
		return is_there(foe) and foe["name"] == who[1] and (st.is_fogged(int(foe["x"]), int(foe["y"])) or cell_of(foe) != past.seen[who]))


## How many enemies are in sight, and how many events have happened.
func known() -> Vector2i:
	return _known_of


## Looks round before the next order. What is left to find out: where each enemy can strike, then all of them.
func survey() -> Array:
	look()
	_forget_strikes_at(_changed_cells())
	var strikers := (foes + _out_of_sight()).filter(func(foe: Dictionary) -> bool: return not is_dazed(foe))
	var there := strikers.map(_place_of)
	var unknown := strikers.filter(func(foe: Dictionary) -> bool: return not _strikes.has(_place_of(foe)))
	if there == _threat_of and unknown.is_empty():
		return []
	_threat_of = there
	return unknown.map(func(foe: Dictionary) -> Callable: return _strikes_of.bind(foe)) + [_add_up.bind(strikers)]


## The enemies seen in the last rounds who are hidden now, each as he would be where he was last seen, unless the player
## can see that he is not there any more.
func _out_of_sight() -> Array:
	var out := []
	for id: int in past.sightings:
		var foe := st.get_entity(id)
		var last: Vector2i = past.sightings[id][1]
		if st.round_num - int(past.sightings[id][0]) > REMEMBERED or foe.is_empty() or int(foe["le"]) <= 0 \
				or foe["name"] != past.sightings[id][2] or not st.is_fogged(last.x, last.y) \
				or not st.is_fogged(int(foe["x"]), int(foe["y"])):
			continue
		var image := foe.duplicate()
		image["x"] = last.x
		image["y"] = last.y
		out.append(image)
	return out


## The cells somebody of the player's side has left or taken since the last time.
func _changed_cells() -> Array:
	var stands := {}
	for f: Dictionary in friends():
		stands[int(f["id"])] = idx_of(f)
	var cells := []
	for id: int in stands.merged(_stood):
		if stands.get(id, -1) != _stood.get(id, -1):
			cells.append_array([stands.get(id, -1), _stood.get(id, -1)])
	_stood = stands
	return cells


func _forget_strikes_at(cells: Array) -> void:
	for place: Vector3i in _strikes.keys() if not cells.is_empty() else []:
		if cells.any(func(cell: int) -> bool: return _strikes[place].has(cell)):
			_strikes.erase(place)


func _add_up(strikers: Array) -> void:
	_threat.clear()
	_magic.clear()
	for foe: Dictionary in strikers.filter(is_led):
		for idx: int in _strikes_of(foe):
			if not _threat.has(idx):
				_threat[idx] = []
			_threat[idx].append(foe)
		if is_leader(foe) and int(foe["mp"]) > 0:
			_add_spell(foe)
	_hunters.clear()
	for f: Dictionary in st.entities.values():
		if is_there(f) and int(f.get("faction", 2)) == 1 and is_precious(f):
			for foe: Dictionary in threats(idx_of(f)):
				_hunters[int(foe["id"])] = true


## The computer casts the first spell of a leader, at its full strength, at a leader he sees from where he stands.
func _add_spell(foe: Dictionary) -> void:
	var spell := _spell_of(foe)
	if spell.x < 0:
		return
	var lost := float(eng.data.get_spell(spell.x)["levels"][spell.y - 1]["ring_values"][0])
	for idx: int in st.range_cells(int(foe["x"]), int(foe["y"]), eng.ai.spell_radius(foe)):
		_magic[idx] = _magic.get(idx, 0.0) + lost


## The spell an enemy leader hits others with, as (id, strength), or (-1, 0).
func _spell_of(foe: Dictionary) -> Vector2i:
	var spell := eng.ai.first_spell(foe)
	return spell if spell.x >= 0 and int(eng.data.get_spell(spell.x)["effect_type"]) == DAMAGE else Vector2i(-1, 0)


## Whether a spell keeps an enemy from doing anything in this round: the others are all free again when it begins.
static func is_dazed(foe: Dictionary) -> bool:
	return int(foe["acted"]) != 0


## Whether an enemy does anything: when a leader falls, his men stand still.
func is_led(foe: Dictionary) -> bool:
	return is_there(st.get_owner_leader(foe))


## The enemies that can strike a cell in their next round.
func threats(idx: int) -> Array:
	return _threat.get(idx, [])


func is_threatened(idx: int) -> bool:
	return _threat.has(idx)


## Whether an enemy can be at a cell in some rounds.
func comes_near(foe: Dictionary, at: Vector2i) -> bool:
	return is_led(foe) and absi(at.x - int(foe["x"])) + absi(at.y - int(foe["y"])) <= ROUNDS_AWAY * eng.rules.get_entity_bw(foe)


## How many LE the spells of the enemies may cost a figure on a cell: they are aimed at leaders.
func magic(f: Dictionary, idx: int) -> float:
	return _magic.get(idx, 0.0) if is_leader(f) else 0.0


## Whether the mission wants an enemy dead.
func is_wanted(foe: Dictionary) -> bool:
	return (goal.get("foes", []) as Array).has(int(st.get_owner_leader(foe)["id"]))


## Whether an enemy leader comes back with a new army as soon as he falls.
func rises_again(foe: Dictionary) -> bool:
	var id := int(foe["id"])
	if not _rising.has(id):
		_rising[id] = is_leader(foe) and goals.rises_again(foe)
	return _rising[id]


## The enemies who can be at a figure in some rounds when none of them is worth a fight, because all of them would come
## back; [] when there is somebody else.
func pests_near(f: Dictionary) -> Array:
	var near := foes_near(f)
	return near if near.all(rises_again) else []


## The enemies who can be at a figure in some rounds.
func foes_near(f: Dictionary) -> Array:
	return foes.filter(func(foe: Dictionary) -> bool: return int(foe["le"]) > 0 and comes_near(foe, cell_of(f)))


## The enemies who can strike an ally the mission is lost with.
func hunters() -> Array:
	return foes.filter(is_hunter)


func is_hunter(foe: Dictionary) -> bool:
	return _hunters.has(int(foe["id"]))


## Whether whoever fights an enemy dies and rises as one of his people, even if he wins (the ghouls).
func turns_the_dead(foe: Dictionary) -> bool:
	return bool(st.get_owner_leader(foe).get("ghoul", false))


## Whether the death of a figure on the player's side is the defeat.
func is_precious(f: Dictionary) -> bool:
	return is_leader(f) and st.must_survive.any(func(key: Variant) -> bool: return eng.rules.must_survive_leader(str(key)).get("id", -1) == f["id"])


## The leaders with men who can go ahead of those whose death is the defeat.
func guides() -> Array:
	return own().filter(func(f: Dictionary) -> bool: return is_leader(f) and not is_precious(f) and not men_of(f).is_empty())


## Whether nobody can do anything to a figure on a cell, nor water or lava.
func is_safe(f: Dictionary, idx: int) -> bool:
	return not _threat.has(idx) and magic(f, idx) == 0.0 and rounds_left(f, idx) >= LEAVE


static func _place_of(f: Dictionary) -> Vector3i:
	return Vector3i(int(f["id"]), int(f["x"]), int(f["y"]))


## The cells beside those an enemy reaches: cell index -> true.
func _strikes_of(foe: Dictionary) -> Dictionary:
	var key := _place_of(foe)
	if not _strikes.has(key):
		var cells := {}
		var from := eng.rules.walkable_from(foe)
		from[idx_of(foe)] = true
		for idx: int in from:
			for step: int in DogData.CMTAB_STEP:
				cells[idx + step] = true
		_strikes[key] = cells
	return _strikes[key]


## The cells a figure of the player can go to, its own among them, taken or free: cell index -> true. Friends let each
## other pass, so that only enemies and the ground stand in its way.
func range_of(f: Dictionary) -> Dictionary:
	var key := _place_of(f)
	if not _ranges.has(key):
		var cells := eng.rules.walkable_cells(int(f["id"]))
		cells[idx_of(f)] = true
		_ranges[key] = cells
	return _ranges[key]


## Where a figure can get to one of some others, for way_to().
func cells_at(others: Array, f: Dictionary) -> Array:
	return Ways.at_or_beside(eng, others.map(cell_of), eng.rules.get_entity_move_type(f), eng.rules.get_entity_bw(f))


## How far it is from everywhere to one of the cells for a figure that moves like this one (Ways.field).
func way_to(cells: Array, f: Dictionary, opened: Dictionary = {}) -> PackedInt32Array:
	var type := eng.rules.get_entity_move_type(f)
	var bw := eng.rules.get_entity_bw(f)
	var tolls := _tolls_for(bw) if st.is_allied_to_player(f) else {}
	var key := [cells, type, bw, opened, tolls.is_empty()]
	if not _fields.has(key):
		_fields[key] = Ways.field(eng, cells, type, bw, opened, tolls)
	return _fields[key]


## Whether one of the player's leaders is near somebody who turns the dead into his own.
func is_haunted() -> bool:
	return own().any(func(f: Dictionary) -> bool: return is_leader(f) and _tolls_round_ghouls().has(idx_of(f)))


## What the ways cost more for the player's figures with so many points of movement: near ghouls, and on the way to a place
## where slower enemies can strike and over ground that will be closed by then.
func _tolls_for(bw: int) -> Dictionary:
	if not _tolls.has(bw):
		var tolls := _tolls_round_ghouls().duplicate()
		if goal.has("who"):
			for foe: Dictionary in foes.filter(is_led) if _detour > 0.0 else []:
				if eng.rules.get_entity_bw(foe) < bw and not is_wanted(foe) and not turns_the_dead(foe):
					_add_toll(tolls, _strikes_of(foe).keys(), int(256 * _detour))
			_add_toll(tolls, _closed_by_then(), 256 * STEPS_ROUND_FLOODS)
		_tolls[bw] = tolls
	return _tolls[bw]


static func _add_toll(tolls: Dictionary, cells: Array, cost: int) -> void:
	for idx: int in cells:
		tolls[idx] = tolls.get(idx, 0) + cost


## The cells water or lava closes before those who have to get somewhere can be there.
func _closed_by_then() -> Array:
	if closing().is_empty():
		return []
	var ways: Array = []
	for times: float in [SURELY, AT_LEAST, 1.0]:
		ways = (goal["who"] as Array).map(func(id: int) -> PackedInt32Array: return _ways_in_time(st.get_entity(id), times))
		if ways.any(func(way: PackedInt32Array) -> bool: return _is_reached(way, goal["cells"])):
			break
	return closing().keys().filter(func(idx: int) -> bool: return ways.all(func(way: PackedInt32Array) -> bool: return way[idx] >= Ways.FAR))


## How far it is for a figure to every cell it can reach before water or lava closes the way, if everything takes so many
## times as long as without enemies.
func _ways_in_time(f: Dictionary, times: float) -> PackedInt32Array:
	var bw := eng.rules.get_entity_bw(f)
	var limits := {}
	for idx: int in closing():
		limits[idx] = int(closing()[idx] * 256 * bw / times)
	return Ways.field(eng, [cell_of(f)], eng.rules.get_entity_move_type(f), bw, {}, {}, limits)


## Whether a figure can still get to one of the cells before water or lava closes the way.
func is_in_time(f: Dictionary, cells: Array) -> bool:
	if closing().is_empty():
		return true
	return _is_reached(_ways_in_time(f, AT_LEAST), cells)


static func _is_reached(way: PackedInt32Array, cells: Array) -> bool:
	return cells.any(func(cell: Vector2i) -> bool: return way[DogState.cell_idx(cell.x, cell.y)] < Ways.FAR)


func _tolls_round_ghouls() -> Dictionary:
	if _tolls_of_ghouls == null:
		_tolls_of_ghouls = {}
		for foe: Dictionary in foes.filter(turns_the_dead):
			var near := ROUNDS_AWAY * eng.rules.get_entity_bw(foe) + 1
			for dy in range(-near, near + 1):
				for dx in range(absi(dy) - near, near - absi(dy) + 1):
					var at := cell_of(foe) + Vector2i(dx, dy)
					if st.in_bounds(at.x, at.y):
						var idx := DogState.cell_idx(at.x, at.y)
						_tolls_of_ghouls[idx] = maxi(_tolls_of_ghouls.get(idx, 0), 256 * (near + 1 - absi(dx) - absi(dy)))
	return _tolls_of_ghouls


## Whether the mission wants a figure at a place.
func is_wanted_there(f: Dictionary) -> bool:
	return (goal.get("who", []) as Array).has(int(f["id"]))


## How many rounds a figure can stay on a cell before water or lava cuts it off from the ground that stays open, or, when
## the mission wants it at a place, from there; INF where that never happens.
func rounds_left(f: Dictionary, idx: int) -> float:
	if not closing().has(idx):
		return INF
	var type := eng.rules.get_entity_move_type(f)
	var bw := eng.rules.get_entity_bw(f)
	var end: int = (closing().values().max() + 1) * 256 * bw
	var key := [type, bw, is_wanted_there(f)]
	if not _refuges.has(key):
		_refuges[key] = _way_to_refuge(type, bw, end, goal["cells"] if is_wanted_there(f) else [])
	var way: PackedInt32Array = _refuges[key]
	return (end - way[idx]) / 256.0 / bw if way[idx] < Ways.FAR else float(closing()[idx])


## The later a cell has to be left, the nearer it is to the end of all floods: from there the ways are reckoned backwards.
func _way_to_refuge(type: int, bw: int, end: int, others: Array) -> PackedInt32Array:
	var floors := {}
	for idx: int in closing():
		floors[idx] = end - int(closing()[idx]) * 256 * bw
	var open := Ways.ground(eng, type, bw).filter(func(idx: int) -> bool: return not floors.has(idx))
	return Ways.field(eng, open.map(DogState.idx_to_xy) + others, type, bw, {}, {}, {}, floors)


## In how many rounds floods close which cells (Floods.closing).
func closing() -> Dictionary:
	if _closing == null:
		_closing = Floods.closing(eng)
	return _closing


## The figures the player commands.
func own() -> Array:
	return st.entities.values().filter(func(f: Dictionary) -> bool:
		return is_there(f) and int(st.get_owner_leader(f).get("faction", 2)) == 0)


## The player's figures and those of his allies.
func friends() -> Array:
	return st.entities.values().filter(func(f: Dictionary) -> bool: return is_there(f) and st.is_allied_to_player(f))


## Whether a figure lives and has not acted in this round.
func is_ready(f: Dictionary) -> bool:
	return is_there(f) and int(f["acted"]) == 0


## The living men of a leader.
func men_of(lead: Dictionary) -> Array:
	return (lead["unit_ids"] as Array).map(st.get_entity).filter(func(u: Dictionary) -> bool: return not u.is_empty() and int(u["le"]) > 0)


## Attack and defence of a figure on a cell, without the ground.
func power(f: Dictionary, at: Vector2i) -> Vector2i:
	if is_leader(f):
		return Vector2i(int(f["ap"]) + int(f["equip_ap_bonus"]), int(f["vp"]) + int(f["equip_vp_bonus"]))
	var lead := st.get_owner_leader(f)
	var squad: Dictionary = lead["squad"]
	var led := eng.in_command_radius(lead, at.x, at.y)
	return Vector2i(int(squad["ap"]) + (int(lead["a_plus"]) if led else 0), int(squad["vp"]) + (int(lead["v_plus"]) if led else 0))


## The hardest blow some enemies can deal.
func most_attack(among: Array) -> int:
	return among.reduce(func(most: int, foe: Dictionary) -> int: return maxi(most, power_of_foe(foe).x), 0)


## The same of an enemy where he stands.
func power_of_foe(foe: Dictionary) -> Vector2i:
	var id := int(foe["id"])
	if not _powers.has(id):
		_powers[id] = power(foe, cell_of(foe))
	return _powers[id]


## From how many sides a figure on a cell can be attacked: not where a friend stands or nobody can stand.
func open_sides(f: Dictionary, at: Vector2i) -> int:
	return sides(at).size() - friends_beside(f, at).size()


## The friends of a figure who stand beside a cell: cell -> figure.
func friends_beside(f: Dictionary, at: Vector2i) -> Dictionary:
	var out := {}
	for cell: Vector2i in sides(at):
		var there := st.get_entity(st.get_occ(cell.x, cell.y))
		if not there.is_empty() and there != f and st.is_allied_to_player(there):
			out[cell] = there
	return out


## The cells beside a cell on which somebody can stand.
func sides(at: Vector2i) -> Array:
	return DogData.CARDINAL_DIRS.map(func(step: Vector2i) -> Vector2i: return at + step).filter(func(cell: Vector2i) -> bool:
		return st.in_bounds(cell.x, cell.y) and eng.data.tile_move_cost(st.level, st.view_tile(cell.x, cell.y), 0) < 3000)


static func is_there(f: Dictionary) -> bool:
	return int(f["le"]) > 0 and int(f["x"]) > 0


static func is_leader(f: Dictionary) -> bool:
	return str(f["kind"]) == "lead"


## One of those the story is about, who go from mission to mission: whoever of them falls is missed in all that follow.
static func is_hero(st: DogState, f: Dictionary) -> bool:
	return is_leader(f) and int(f["faction"]) == 0 and st.hero_ids_by_name.values().has(int(f["id"]))


## How many heroes have died in the campaign so far.
static func fallen_heroes(st: DogState) -> int:
	return st.entities.values().filter(func(f: Dictionary) -> bool: return is_hero(st, f) and int(f["le"]) <= 0).size()


static func cell_of(f: Dictionary) -> Vector2i:
	return Vector2i(int(f["x"]), int(f["y"]))


static func idx_of(f: Dictionary) -> int:
	return DogState.cell_idx(int(f["x"]), int(f["y"]))
