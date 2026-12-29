## Modal windows of the battle and of the equipment screen. Positions are the ones of the original in
## its 320x240 pixels (Lettering.PX screen pixels each):
##   equip        equipment before a mission (ASR.RLC, MOD 03)
##   reward       gold, points and item of a chest or a beaten leader (SCHATZ.DAT, MOD 26:0x055A)
##   promotion    choice of a class (BEFOER.DAT, MOD 05:0x0212)
##   lmap         level map (LMAP.DAT, MOD 06:0x039A)
##   info         information on a leader (RAB.RLC, MOD 16:0x00B2)
##   death        last words of a leader (RAB.RLC, MOD 16:0x0BC2)
##   dialogue     one page of a dialogue (RAB.RLC, MOD 07:0x003A)
##   save_extras  disk menu (EXTRSCR.RLC, MOD 10)
class_name DosOverlays
extends Control

const Sprites := preload("res://src/ui/Sprites.gd")
const GraphicsMode := preload("res://src/ui/GraphicsMode.gd")

signal closed()
signal dialogue_next_requested()
signal promote_requested(leader_id: int, branch: int)
## The level map was left with its frame around this point (in tiles).
signal level_map_left(center: Vector2)
signal equip_hero_switch_requested(leader_id: int)
## Equipment screen: swap the item in `slot_idx` with the party-bag item at `bag_idx`.
signal equip_swap_requested(leader_id: int, slot_idx: int, bag_idx: int)
signal save_slot_requested(slot_idx: int)
signal load_slot_requested(slot_idx: int)
signal save_file_requested()
signal load_file_requested()
signal load_chapter_requested(chapter_idx: int)
signal music_toggled(enabled: bool)
signal confirm_toggled(enabled: bool)
signal quit_to_title_requested()

const W := 960.0
const H := 720.0
const PX := Lettering.PX
const YELLOW_RING := Color(0.96, 0.88, 0.14)
## Part of the map a screen shows, in tiles (320x192 pixels of 24x24).
const VIEW_TILES := Vector2(320.0 / 24.0, 8.0)
const LMAP_POS := Vector2(86, 5)
## Dots of a leader on the level map around the upper left dot of its cell (MOD 06:0x039A).
const LMAP_DISC := [[0, -1], [1, -1], [-1, 0], [0, 0], [1, 0], [2, 0], [-1, 1], [0, 1], [1, 1], [2, 1], [0, 2], [1, 2]]
const LMAP_RIM := [[3, 0], [3, 1], [2, 2], [1, 3], [0, 3], [-1, 2], [-2, 1], [-2, 0], [-1, -1], [0, -2], [1, -2], [2, -1]]

var mode := ""
var _page: Dictionary = {}          # death, dialogue: {portrait, lines}
var _recordings: Array = []  # names of those in which the text of the window is read aloud
var _promotion: Dictionary = {}     # {leader_id, name, options: [{title, sprite}]}
var _promo_focus := 0
var _leader_id := -1
var _leader_data: Dictionary = {}
var _equip_heroes: Array = [] # [{id, name, title, sprite, equip_slots}]
var _equip_hero_idx: int = 0  # 0..heroes.size()-1 = hero, heroes.size() = WEITER (Door)
var _equip_focus: int = 0     # 0..2 = left 3 red wax seals
var _bag_cursor: int = 0
## Static game tables (item names and values); set by the game root.
var data: DogData = null
var _party_bag: Array = []    # item ids in the hand
var _reward: Dictionary = {}  # {finder, gold, xp, item_id}
var _lmap_dog: DogEngine = null
var _lmap_center := Vector2.ZERO
var _info_lines: Array = []

# In-game Laden & Speichern (Disk & Extras / EXTRSCR.RLC + SAVLOA0..3.DAT) state
var _se_focus: int = 0          # 0..6 right menu row
var _se_submode := ""           # "" | "LOAD" | "SAVE" | "CHAPTER"
var _se_sub_focus: int = 0      # row of the open list
var _se_music_on: bool = true
var _se_confirm_on: bool = false
var _se_slots: Array = []       # level saved in each slot (0 = empty)
var _se_chapters: Array = []    # one entry per campaign level: [{code, label, level}] (level 0 = not reached)
const EQUIP_ROW_STEP := 72.0    # from one figure to the next in the row of the equipment screen
var _se_file_row := false       # the lists of the slots end with a row for a file
const LIST_ROWS := 6            # visible rows of the open list (scrolls with the focus)

var _hotspots: Array = [] # [{rect: Rect2, cb: Callable}]


func _ready() -> void:
	visible = false
	size = Vector2(W, H)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST



## "Nichts" in the language shown, other names through the item translations.
func _equipment_label(name: String) -> String:
	if name == "Nichts":
		return "Nothing" if Loc.is_english() else "Nichts"
	return Loc.item(name)


func item_info(item_id: int) -> Dictionary:
	var it: Dictionary = data.get_item(item_id) if data != null and item_id > 0 else {}
	return it if not it.is_empty() else {"id": item_id, "name": "Nichts", "ap_bonus": 0, "vp_bonus": 0}


func is_open() -> bool:
	return visible and not mode.is_empty()


func close() -> void:
	visible = false
	mode = ""
	_hotspots.clear()
	closed.emit()


## Hides the window without a `closed` signal (the game has gone on in another way).
func hide_now() -> void:
	visible = false
	mode = ""
	_hotspots.clear()


func _show(new_mode: String) -> void:
	mode = new_mode
	visible = true
	queue_redraw()


## Equipment screen with hero `leader_id` selected; `heroes` = [{id, name, title, sprite, equip_slots}].
## What the open window shows, as text, by mode; {} for windows without content of their own.
func info() -> Dictionary:
	if not visible:
		return {}
	match mode:
		"dialogue", "death":
			return {"portrait": str(_page.get("portrait", "")), "lines": (_page.get("lines", []) as Array).duplicate()}
		"reward":
			var out := _reward.duplicate()
			out["item"] = _item_name(int(_reward.get("item_id", 0)))
			return out
		"promotion":
			return {"leader_id": int(_promotion["leader_id"]), "name": str(_promotion["name"]),
				"classes": (_promotion["options"] as Array).map(func(o: Dictionary) -> String: return str(o["title"]))}
		"equip":
			return {"leader_id": _leader_id,
				"heroes": _equip_heroes.map(func(h: Dictionary) -> Dictionary:
					return {"id": int(h["id"]), "name": str(h["name"]), "title": str(h["title"]),
						"slots": (h["equip_slots"] as Array).map(func(v: Variant) -> Dictionary:
							return {"item_id": int(v), "item": _item_name(int(v))})}),
				"hand": _party_bag.map(func(v: Variant) -> Dictionary: return {"item_id": int(v), "item": _item_name(int(v))})}
		"info":
			return {"leader": str(_leader_data.get("name", "")), "lines": _info_lines.duplicate()}
	return {}


## The names of the recordings of the text in the open window.
func recordings() -> Array:
	return _recordings if is_open() and mode in ["dialogue", "death", "info"] else []


## Values of the leader the information window shows (PlayInput.leader_dict).
func leader_shown() -> Dictionary:
	return _leader_data


func _item_name(item_id: int) -> String:
	if item_id <= 0 or data == null:
		return ""
	return str(data.get_item(item_id).get("name", ""))


func open_equip(leader_id: int, heroes: Array, party_bag: Array) -> void:
	_party_bag = party_bag.duplicate()
	_equip_heroes = heroes.duplicate(true)
	_equip_hero_idx = 0
	for hi in range(_equip_heroes.size()):
		if int(_equip_heroes[hi]["id"]) == leader_id:
			_equip_hero_idx = hi
	if mode != "equip":
		_equip_focus = 0
	_leader_id = leader_id
	_leader_data = _equip_heroes[_equip_hero_idx]
	_bag_cursor = clampi(_bag_cursor, 0, maxi(0, _party_bag.size() - 1))
	_show("equip")


## The cursor goes to a slot of the hero shown and to an item in the bag.
func choose_equip(slot: int, bag_index: int) -> void:
	_equip_focus = slot
	_bag_cursor = clampi(bag_index, 0, maxi(0, _party_bag.size() - 1))
	queue_redraw()


func open_reward(finder: String, gold: int, xp: int, item_id: int) -> void:
	_reward = {"finder": finder, "gold": gold, "xp": xp, "item_id": item_id}
	_show("reward")


## `options` = [{title, sprite}], the classes the leader can choose from.
func open_promotion(leader_id: int, leader_name: String, options: Array) -> void:
	_promotion = {"leader_id": leader_id, "name": leader_name, "options": options}
	_promo_focus = 0
	_show("promotion")


## `recordings`: the names of those in which the text is read aloud, here and below.
func open_death(portrait: String, lines: Array, recordings: Array = []) -> void:
	_page = {"portrait": portrait, "lines": lines}
	_recordings = recordings
	_show("death")


## One page of a dialogue, {portrait, lines}; long lines wrap.
func open_dialogue(record: Dictionary, recordings: Array = []) -> void:
	_page = record
	_recordings = recordings
	_show("dialogue")


## Level map with its frame around the part of the map on screen (in tiles).
func open_level_map(eng: DogEngine, view: Rect2) -> void:
	_lmap_dog = eng
	_lmap_center = view.get_center()
	_show("lmap")


func open_info(leader_data: Dictionary, lore_lines: Array, recordings: Array = []) -> void:
	_leader_data = leader_data
	_info_lines = lore_lines
	_recordings = recordings
	_show("info")


func open_save_extras(music_on: bool, confirm_on: bool, slots: Array, chapters: Array, file_row: bool, initial_focus: int = 0, initial_submode: String = "") -> void:
	_se_music_on = music_on
	_se_confirm_on = confirm_on
	_se_slots = slots
	_se_chapters = chapters.duplicate(true)
	_se_file_row = file_row
	_se_focus = clampi(initial_focus, 0, 6)
	_se_submode = initial_submode
	_se_sub_focus = 0
	_show("save_extras")


func update_save_extras_slots(slots: Array) -> void:
	_se_slots = slots
	queue_redraw()


func _draw() -> void:
	if not visible:
		return
	_hotspots.clear()
	match mode:
		"equip":
			_draw_equip()
		"reward":
			_draw_reward()
		"promotion":
			_draw_promotion()
		"lmap":
			_draw_lmap()
		"info":
			_draw_info()
		"death", "dialogue":
			_draw_page()
		"save_extras":
			_draw_save_extras()


func _draw_ui(name_key: String, x: float, y: float, w: float, h: float) -> void:
	draw_texture_rect(DosAssets.get_ui(name_key), Rect2(x * PX, y * PX, w * PX, h * PX), false)


## RAB.RLC with a portrait.
func _draw_rab(portrait: String) -> void:
	draw_texture_rect(DosAssets.get_screen("rab"), Rect2(0, 0, W, H), false)
	var port := DosAssets.get_portrait(portrait)
	if port != null:
		draw_texture_rect(port, Rect2(96, 93, 192, 189), false)


func _draw_page() -> void:
	_draw_rab(str(_page["portrait"]))
	Lettering.wrapped(self, Lettering.page(_page["lines"]), 120, 30, Lettering.PAGE_W, Lettering.BLUE)


func _draw_equip() -> void:
	# Exact 1994 DOS ASR.RLC (verified live against asr_00_initial.png & asr_02_right2.png):
	var asr := DosAssets.get_screen("asr")
	if asr != null:
		draw_texture_rect(asr, Rect2(0, 0, W, H), false)

	var door := DosAssets.get_ui("door_icon")
	var on_weiter := (_equip_hero_idx >= _equip_heroes.size() and not _equip_heroes.is_empty())

	# 1. Top-left gold frame (exact ASR.RLC box: x=166..258, y=28..106 -> centered 48x48 sprite on black!)
	draw_rect(Rect2(170, 32, 84, 72), Color.BLACK, true)
	if on_weiter:
		if door != null:
			draw_texture_rect(door, Rect2(188, 44, 48, 48), false)
	else:
		# The modern figure stands in the frame at its full height
		var place := Rect2(176, 32, 72, 72) if GraphicsMode.is_modern() else Rect2(188, 44, 48, 48)
		Sprites.draw(self, _leader_data["sprite"], place)
	# Clicking top-left gold frame cycles to next hero / WEITER (or exits if on WEITER)
	_hotspots.append({"rect": Rect2(166, 28, 92, 78), "cb": func() -> void:
		if on_weiter:
			close()
		else:
			_cycle_equip_hero(1)
	})

	# 2. Left 3 red wax-seal circles (exact ASR.RLC centers: (218, 222), (218, 300), (218, 378))
	var slots: Array = _leader_data.get("equip_slots", [0, 0, 0])
	var seal_centers := [Vector2(218, 222), Vector2(218, 300), Vector2(218, 378)]
	for i in range(3):
		var c: Vector2 = seal_centers[i]
		var hit := Rect2(c.x - 36, c.y - 34, 72, 68)
		if on_weiter:
			if door != null:
				draw_texture_rect(door, Rect2(c.x - 24, c.y - 24, 48, 48), false)
			if i == _equip_focus:
				draw_arc(c, 34.0, 0.0, TAU, 36, YELLOW_RING, 3.0)
			_hotspots.append({"rect": hit, "cb": func() -> void: close()})
		else:
			var sid := int(slots[i]) if i < slots.size() else 0
			_draw_item(sid, c)
			if i == _equip_focus:
				draw_arc(c, 34.0, 0.0, TAU, 36, YELLOW_RING, 3.0)
			var slot_idx := i
			# The first click marks the slot and shows the item's name, a click on the marked slot swaps
			_hotspots.append({"rect": hit, "cb": func() -> void:
				if _equip_focus == slot_idx:
					equip_swap_requested.emit(_leader_id, slot_idx, _bag_cursor)
				else:
					_equip_focus = slot_idx
					queue_redraw()
			})

	# 3. Top parchment scroll (crimson red ink: Hero Name + Title, or WEITER!)
	if on_weiter:
		Lettering.put(self, "CONTINUE" if Loc.is_english() else "WEITER", 162, 45, Lettering.RED)
		_hotspots.append({"rect": Rect2(444, 108, 436, 108), "cb": func() -> void: close()})
	else:
		var lname := String(_leader_data.get("name", "Raven"))
		var ltitle := String(_leader_data.get("title", "Prinz"))
		Lettering.put(self, lname, 162, 53 - Lettering.dense(), Lettering.RED)
		Lettering.put(self, Loc.title(ltitle), 162, 53, Lettering.RED)

	# 4. Middle parchment scroll (crimson red ink: name of item in currently focused left seal!)
	if not on_weiter:
		var focus_sid := int(slots[_equip_focus]) if _equip_focus < slots.size() else 0
		if focus_sid > 0:
			var fit := item_info(focus_sid)
			var fname := Loc.item(String(fit.get("name", "Nichts")))
			Lettering.put(self, fname, 162, 94, Lettering.RED)

	# 5. Bottom parchment scroll + red wax-seal circle (held/swap item at seal center (508, 424)!)
	var held_id := int(_party_bag[_bag_cursor]) if not _party_bag.is_empty() else 0
	_draw_item(held_id, Vector2(508, 424))
	var held_name := Loc.item(String(item_info(held_id).get("name", "Nichts"))) if held_id > 0 else ("Nothing" if Loc.is_english() else "Nichts")
	Lettering.put(self, held_name, 194, 136, Lettering.RED)
	if _party_bag.size() > 1:
		Lettering.put(self, "%d/%d" % [_bag_cursor + 1, _party_bag.size()], 194, 146, Lettering.RED)
		_hotspots.append({"rect": Rect2(470, 382, 410, 86), "cb": func() -> void:
			_bag_cursor = (_bag_cursor + 1) % _party_bag.size()
			queue_redraw()
		})

	_draw_equip_row()


## The icon of an item around `center`: the one of its number, unless the item names another one ("icon").
func _draw_item(item_id: int, center: Vector2) -> void:
	var icon := int(item_info(item_id).get("icon", item_id))
	if item_id > 0 and icon >= 1:
		DosAssets.draw_part(self, "dos/ui/items_icons.png", Rect2(center - Vector2(24, 24), Vector2(48, 48)), Rect2((icon - 1) * 16, 0, 16, 16))


## The heroes and the door in a row, for the mouse (the original's screen has keys only): a click on a hero
## shows him, a click on the door goes on.
func _draw_equip_row() -> void:
	var count := _equip_heroes.size() + 1
	for i in range(count):
		var r := Rect2(W / 2 - count * EQUIP_ROW_STEP / 2 + i * EQUIP_ROW_STEP + 8, 576, 56, 56)
		var fig := Rect2(r.position + Vector2(4, 4), Vector2(48, 48))
		var shade := Color.WHITE if i == _equip_hero_idx else Color(0.45, 0.45, 0.45)
		draw_rect(r, Color.BLACK)
		if i < _equip_heroes.size():
			Sprites.draw(self, _equip_heroes[i]["sprite"], fig, 0, shade)
			_hotspots.append({"rect": r, "cb": _select_equip_hero.bind(i)})
		else:
			draw_texture_rect(DosAssets.get_ui("door_icon"), fig, false, shade)
			_hotspots.append({"rect": r, "cb": close})
		if i == _equip_hero_idx:
			draw_rect(r.grow(2), Color(0.88, 0.88, 0.90), false, 2.5)


func _cycle_equip_hero(step: int) -> void:
	_select_equip_hero(posmod(_equip_hero_idx + step, _equip_heroes.size() + 1))


## Shows the hero at `idx`, or the door page (WEITER) after the last one.
func _select_equip_hero(idx: int) -> void:
	_equip_hero_idx = idx
	if _equip_hero_idx < _equip_heroes.size():
		var hid := int((_equip_heroes[_equip_hero_idx] as Dictionary).get("id", -1))
		equip_hero_switch_requested.emit(hid)
	else:
		queue_redraw()


## Chest, or what the beaten leader had on him (MOD 26:0x055A). The status bar below is empty meanwhile.
func _draw_reward() -> void:
	var en := Loc.is_english()
	_draw_ui("menue_hud", 0, 192, 320, 48)
	_draw_ui("menu_scroll", 33, 18, 210, 97)
	_draw_ui("schatz", 219, 86, 64, 64)
	Lettering.put(self, "Death or Glory", 80, 23, Lettering.RED)
	Lettering.put(self, "%s %s" % [Loc.leader(_reward["finder"]), "gets:" if en else "bekommt:"], 70, 48, Lettering.RED)
	Lettering.put(self, "%s %s" % ["Item:" if en else "Extras:", _equipment_label(str(item_info(int(_reward["item_id"]))["name"]))], 80, 68, Lettering.RED)
	Lettering.put(self, "%d %s" % [_reward["gold"], "pieces of gold" if en else "Stücke Gold"], 70, 78, Lettering.RED)
	Lettering.put(self, "%d %s" % [_reward["xp"], "points" if en else "Punkte"], 70, 88, Lettering.RED)


func _draw_promotion() -> void:
	var en := Loc.is_english()
	_draw_ui("menu_scroll", 33, 18, 210, 97)
	_draw_ui("befoer", 219, 86, 64, 64)
	Lettering.put(self, "PROMOTION!" if en else "BEFOERDERUNG!", 87, 23, Lettering.RED)
	Lettering.put(self, str(_promotion["name"]), 83, 43, Lettering.RED)
	Lettering.put(self, "rises by one rank" if en else "steigt um einen Rang", 83, 53, Lettering.RED)
	var options: Array = _promotion["options"]
	for i in range(options.size()):
		var y := 64.0 + 20.0 * i
		draw_rect(Rect2(Vector2(55, y) * PX, Vector2(16, 17) * PX), Color.BLACK, true)
		Sprites.draw(self, options[i]["sprite"], Rect2(Vector2(55, y) * PX, Vector2(16, 16) * PX))
		if i == _promo_focus:
			_draw_ui("menu_bullet", 86, y + 2, 9, 9)
		Lettering.put(self, Loc.title(str(options[i]["title"])), 100, y + 1, Lettering.RED)
		_hotspots.append({"rect": Rect2(Vector2(55, y) * PX, Vector2(160, 18) * PX), "cb": func() -> void:
			promote_requested.emit(int(_promotion["leader_id"]), i)
		})


## Upper left dot of a map cell on the level map.
func _lmap_dot(x: float, y: float) -> Vector2:
	return LMAP_POS + Vector2(74.0 - _lmap_dog.state.map_w + 2.0 * x, 95.0 - _lmap_dog.state.map_h + 2.0 * y)


func _draw_lmap() -> void:
	var st := _lmap_dog.state
	draw_rect(Rect2((LMAP_POS + Vector2(11, 30)) * PX, Vector2(127, 129) * PX), Color.BLACK)
	draw_texture_rect_region(DosAssets.get_ui("lmap_frame"), Rect2(LMAP_POS * PX, Vector2(148, 30) * PX), Rect2(0, 0, 148, 30))
	draw_rect(Rect2((LMAP_POS + Vector2(11, 30)) * PX, Vector2(127, 129) * PX), Color(0.82, 0.65, 0.42), false, PX)
	for y in range(1, st.map_h):
		for x in range(1, st.map_w + 1):
			var dots: Array = _lmap_dog.data.tile_entry(st.level, st.view_tile(x, y))["map_colors"]
			for i in range(4):
				_draw_dot(_lmap_dot(x, y), i % 2, int(i / 2.0), Color(str(dots[i])))
	for e in st.entities.values():
		if str(e["kind"]) != "lead" or int(e["le"]) <= 0 or int(e["x"]) < 1:
			continue
		var faction := int(e["faction"])
		var col := Color8(208, 176, 0) if faction <= 1 else (Color8(144, 0, 0) if faction == 2 else Color8(84, 176, 236))
		var at := _lmap_dot(int(e["x"]), int(e["y"]))
		for o in LMAP_DISC:
			_draw_dot(at, o[0], o[1], col)
		for o in LMAP_RIM:
			_draw_dot(at, o[0], o[1], Color8(16, 16, 32))
		_draw_dot(at, 0, 0, Color8(224, 224, 240))
	var corner := _lmap_dot(_lmap_center.x - VIEW_TILES.x / 2.0, _lmap_center.y - VIEW_TILES.y / 2.0)
	_draw_ui("lmap_cursor", corner.x - 2, corner.y, 36, 19)


func _draw_dot(at: Vector2, dx: int, dy: int, col: Color) -> void:
	draw_rect(Rect2((at + Vector2(dx, dy)) * PX, Vector2(PX, PX)), col)


## Moves the frame of the level map, at most to the edges of the map.
func _move_lmap(to: Vector2) -> void:
	var half := VIEW_TILES / 2.0
	var map := Vector2(_lmap_dog.state.map_w, _lmap_dog.state.map_h)
	_lmap_center = to.clamp(half + Vector2.ONE, (map - half + Vector2.ONE).max(half + Vector2.ONE))
	queue_redraw()


func _leave_lmap() -> void:
	level_map_left.emit(_lmap_center)
	close()


func _draw_info() -> void:
	var d := _leader_data
	var own := int(d["faction"]) == 0
	_draw_rab(str(d["portrait"]))
	var lines := [Loc.leader(str(d["name"])), Loc.title(str(d["title"])) if own else "", Loc.stat("EP") + ": %d / %d" % [d["xp"], d["xp_threshold"]],
		"A1: " + _equipment_label(str(d["equip_names"][0])), "A2: " + _equipment_label(str(d["equip_names"][1])),
		"%d %s" % [d["soldiers"], "Armies" if Loc.is_english() else "Armeen"], "%d Gold" % d["gold"] if own else ""]
	for i in range(lines.size()):
		Lettering.put(self, str(lines[i]), 120, 30 + 10 * i, Lettering.BLUE)
	Lettering.put(self, Loc.stat("RA") + ": %d" % d["rank"], 250, 50, Lettering.BLUE)

	# Name, value before the sign (x 60), bonus with its sign (x 90) or plain value (x 100)
	var rows := [["AP", str(d["ap"]), d["equip_ap_bonus"], true], ["VP", str(d["vp"]), d["equip_vp_bonus"], true],
		["LE", "", d["le"], false], ["MP", "%d/" % d["max_mp"], d["mp"], false], ["MV", "", d["mv"], false],
		["BW", "", d["bw"], false], ["A+", "", d["a_plus"], true], ["V+", "", d["v_plus"], true]]
	for i in range(rows.size()):
		var y := 105.0 + 10.0 * i
		Lettering.put(self, Loc.stat(rows[i][0]), 30, y, Lettering.BLUE)
		Lettering.put(self, ":", 49, y, Lettering.BLUE)
		Lettering.put(self, rows[i][1], 60, y, Lettering.BLUE)
		var v := int(rows[i][2])
		if rows[i][3]:
			Lettering.put(self, "-" if v < 0 else "+", 90, y, Lettering.BLUE)
			v = absi(v)
		Lettering.put(self, str(v), 100, y, Lettering.BLUE)
	Lettering.wrapped(self, Lettering.page(_info_lines), 120, 105, Lettering.PAGE_W, Lettering.BLUE)


func _draw_save_extras() -> void:
	# Exact 1994 DOS Laden & Speichern (Disk & Extras / EXTRSCR.RLC + SAVLOA0..3.DAT)
	# Verified 1:1 against save_00_main.png, save_01_speichern_slots.png, save_03_kapitel_laden.png!
	var extr := DosAssets.get_screen("extrscr")
	if extr != null:
		draw_texture_rect(extr, Rect2(0, 0, W, H), false)
	else:
		draw_rect(Rect2(0, 0, W, H), Color(0.14, 0.14, 0.16), true)

	# 1. Top-left 64x63 dynamic SAVLOA0..3 icon at exact (32*3, 31*3) = (96, 93), size (192, 189)!
	var icon_idx := 0
	if _se_focus in [1, 2, 3] or _se_submode in ["LOAD", "SAVE", "CHAPTER"]:
		icon_idx = 1 # Blue 3.5" "Death or Glory" floppy disk
	elif _se_focus == 4:
		icon_idx = 2 # Equalizer + notes + oscilloscope + speaker
	elif _se_focus == 5:
		icon_idx = 3 # House + scroll + iron chain & padlock
	var icon_tex := DosAssets.get_ui("savloa%d" % icon_idx)
	if icon_tex != null:
		draw_texture_rect(icon_tex, Rect2(96, 93, 192, 189), false)

	# 2. Right 4 parchment strips with 7 crimson-ink menu items
	var en := Loc.is_english()
	var row_ys := [64.0, 90.0, 101.0, 126.0, 147.0, 157.0, 167.0]
	var labels := [
		"BACK TO GAME" if en else "ZURÜCK ZUM SPIEL",
		"LOAD GAME" if en else "SPIELSTAND LADEN",
		"SAVE GAME" if en else "SPIELSTAND SPEICHERN",
		"LOAD CHAPTER" if en else "KAPITEL LADEN",
		"MUSIC" if en else "MUSIK",
		"PROMPTS" if en else "ABFRAGEN" if GraphicsMode.is_modern() else "ABRFAGEN",  # written like this in 1994
		"MAIN MENU" if en else "HAUPTMENÜ",
	]
	for i in range(7):
		var ry: float = row_ys[i]
		if i == _se_focus and (_se_submode.is_empty() or _se_submode == "CHAPTER"):
			_draw_ui("menu_bullet", 111, ry, 9, 9)
		Lettering.put(self, labels[i], 122, ry, Lettering.RED, Lettering.Face.SMALL)
		if i >= 4 and i <= 5:
			var on := _se_music_on if i == 4 else _se_confirm_on
			Lettering.put(self, ("ON" if on else "OFF") if en else ("AN" if on else "AUS"), 180, ry, Lettering.RED, Lettering.Face.SMALL)
		var ridx := i
		_hotspots.append({"rect": Rect2(328, ry * PX, 520, 30), "cb": func() -> void:
			_se_focus = ridx
			_activate_save_extras_main(ridx)
		})

	# 3. Lower-left pure black picker box (exact save_00_main.png: covers slate-blue transparent fill in extrscr.png!)
	draw_rect(Rect2(69, 312, 226, 224), Color.BLACK, true)
	if not _se_submode.is_empty():
		_draw_save_list()


## The open list in the box on the lower left: the player slots or the chapters.
func _draw_save_list() -> void:
	var en := Loc.is_english()
	var heads := {"LOAD": ["LADEN", "LOAD"], "SAVE": ["SPEICHERN", "SAVE"], "CHAPTER": ["LEVEL LADEN", "LOAD LEVEL"]}
	Lettering.put(self, heads[_se_submode][1 if en else 0], 28, 108, Lettering.on_black(), Lettering.Face.SMALL)
	# The row for a file stays at the bottom, the rows above it scroll
	var file_row := _has_file_row()
	var count := _list_size() - int(file_row)
	var shown := LIST_ROWS - int(file_row)
	var first := clampi(mini(_se_sub_focus, count - 1) - shown + 1, 0, maxi(0, count - shown))
	var rows := range(first, mini(first + shown, count))
	if file_row:
		rows.append(count)
	for r in range(rows.size()):
		var i: int = rows[r]
		var y := 118.0 + 10.0 * r
		if i == _se_sub_focus:
			_draw_ui("menu_bullet", 26, y, 9, 9)
		var label: String
		var state: String
		if _se_submode == "CHAPTER":
			label = str(_se_chapters[i]["code"])
			state = str(_se_chapters[i]["label"])
		elif i == count:
			label = "FILE" if en else "DATEI"
			state = ""
		else:
			label = ("GAME%d" if en else "SPIEL%d") % (i + 1)
			state = "LV%d" % _se_slots[i] if int(_se_slots[i]) > 0 else "LV--"
		Lettering.put(self, label, 35, y, Lettering.on_black(), Lettering.Face.SMALL)
		Lettering.put(self, state, 97 - Lettering.width(state, Lettering.Face.SMALL), y, Lettering.on_black(), Lettering.Face.SMALL)
		_hotspots.append({"rect": Rect2(76, y * PX, 214, 30), "cb": func() -> void:
			_se_sub_focus = i
			_activate_save_extras_sub(i)
		})


func _list_size() -> int:
	return _se_chapters.size() if _se_submode == "CHAPTER" else _se_slots.size() + int(_se_file_row)


func _has_file_row() -> bool:
	return _se_file_row and _se_submode != "CHAPTER"


func _move_list_focus(step: int) -> void:
	_se_sub_focus = posmod(_se_sub_focus + step, _list_size())
	queue_redraw()


func _activate_save_extras_main(idx: int) -> void:
	match idx:
		0:
			close()
		1:
			_se_submode = "LOAD"
			_se_sub_focus = 0
			queue_redraw()
		2:
			_se_submode = "SAVE"
			_se_sub_focus = 0
			queue_redraw()
		3:
			_se_submode = "CHAPTER"
			_se_sub_focus = 0
			queue_redraw()
		4:
			_se_music_on = not _se_music_on
			music_toggled.emit(_se_music_on)
			queue_redraw()
		5:
			_se_confirm_on = not _se_confirm_on
			confirm_toggled.emit(_se_confirm_on)
			queue_redraw()
		6:
			close()
			quit_to_title_requested.emit()


func _activate_save_extras_sub(idx: int) -> void:
	if _has_file_row() and idx == _se_slots.size():
		# The window stays until a file is loaded: the player may cancel the choice
		if _se_submode == "SAVE":
			save_file_requested.emit()
			_se_submode = ""
		else:
			load_file_requested.emit()
		queue_redraw()
	elif _se_submode == "LOAD":
		_se_submode = ""
		close()
		load_slot_requested.emit(idx)
	elif _se_submode == "SAVE":
		save_slot_requested.emit(idx)
		_se_submode = ""
		queue_redraw()
	elif _se_submode == "CHAPTER":
		if idx < _se_chapters.size() and int((_se_chapters[idx] as Dictionary).get("level", 0)) > 0:
			var lvl := int((_se_chapters[idx] as Dictionary).get("level", 0))
			_se_submode = ""
			close()
			load_chapter_requested.emit(lvl)


## The reader is done with a page of a dialogue.
func advance_dialogue() -> void:
	if mode == "dialogue":
		hide_now()
		dialogue_next_requested.emit()


func _gui_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseButton and event.pressed:
		accept_event()
		if mode == "save_extras" and not _se_submode.is_empty():
			match event.button_index:
				MOUSE_BUTTON_WHEEL_UP:
					_move_list_focus(-1)
				MOUSE_BUTTON_WHEEL_DOWN:
					_move_list_focus(1)
				MOUSE_BUTTON_RIGHT:
					_se_submode = ""
					queue_redraw()
		if mode == "equip":
			match event.button_index:
				MOUSE_BUTTON_WHEEL_UP:
					_cycle_equip_hero(-1)
				MOUSE_BUTTON_WHEEL_DOWN:
					_cycle_equip_hero(1)
		if event.button_index != MOUSE_BUTTON_LEFT:
			return
		if mode == "dialogue":
			advance_dialogue()
			return
		if mode == "lmap":
			var cell: Vector2 = (event.position / PX - _lmap_dot(0, 0)) / 2.0
			if Rect2(Vector2.ZERO, Vector2(_lmap_dog.state.map_w + 1, _lmap_dog.state.map_h + 1)).has_point(cell):
				_move_lmap(cell)
			else:
				_leave_lmap()
			return
		for h in _hotspots:
			if (h["rect"] as Rect2).has_point(event.position):
				(h["cb"] as Callable).call()
				return
		if mode in ["reward", "info", "death"]:
			close()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed:
		get_viewport().set_input_as_handled()
		var accept: bool = event.keycode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]
		if mode == "lmap":
			match event.keycode:
				KEY_UP:
					_move_lmap(_lmap_center + Vector2.UP)
				KEY_DOWN:
					_move_lmap(_lmap_center + Vector2.DOWN)
				KEY_LEFT:
					_move_lmap(_lmap_center + Vector2.LEFT)
				KEY_RIGHT:
					_move_lmap(_lmap_center + Vector2.RIGHT)
				KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_ESCAPE:
					_leave_lmap()
			return
		if event.echo:
			return
		if mode == "dialogue":
			if accept:
				advance_dialogue()
			elif event.keycode == KEY_ESCAPE:
				close()
			return
		if mode == "promotion":
			if event.keycode in [KEY_UP, KEY_DOWN]:
				_promo_focus = posmod(_promo_focus + (1 if event.keycode == KEY_DOWN else -1), (_promotion["options"] as Array).size())
				queue_redraw()
			elif accept:
				promote_requested.emit(int(_promotion["leader_id"]), _promo_focus)
			return
		if mode == "equip":
			var on_weiter := (_equip_hero_idx >= _equip_heroes.size() and not _equip_heroes.is_empty())
			if event.keycode == KEY_ESCAPE:
				close()
			elif event.keycode == KEY_UP and not on_weiter:
				_equip_focus = (_equip_focus - 1 + 3) % 3
				queue_redraw()
			elif event.keycode == KEY_DOWN and not on_weiter:
				_equip_focus = (_equip_focus + 1) % 3
				queue_redraw()
			elif event.keycode == KEY_LEFT:
				_cycle_equip_hero(-1)
			elif event.keycode == KEY_RIGHT:
				_cycle_equip_hero(1)
			elif event.keycode == KEY_TAB and _party_bag.size() > 1:
				_bag_cursor = (_bag_cursor + 1) % _party_bag.size()
				queue_redraw()
			elif accept:
				if on_weiter:
					close()
				else:
					equip_swap_requested.emit(_leader_id, _equip_focus, _bag_cursor)
			return
		if mode == "save_extras":
			if event.keycode == KEY_ESCAPE:
				if not _se_submode.is_empty():
					_se_submode = ""
					queue_redraw()
				else:
					close()
			elif event.keycode in [KEY_UP, KEY_DOWN]:
				var step := -1 if event.keycode == KEY_UP else 1
				if _se_submode.is_empty():
					_se_focus = posmod(_se_focus + step, 7)
					queue_redraw()
				else:
					_move_list_focus(step)
			elif accept:
				if _se_submode.is_empty():
					_activate_save_extras_main(_se_focus)
				else:
					_activate_save_extras_sub(_se_sub_focus)
			return
		if accept or event.keycode == KEY_ESCAPE:
			close()
