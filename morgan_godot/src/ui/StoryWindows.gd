## Full-screen windows around the battles, with the texts at the original's positions (320x240 pixels,
## Lettering.PX screen pixels each):
##   intro      opening text of an own campaign over a picture, the island map without another choice
##   recruit    ARK.RLC (MOD 04): the heroes and the door on top, the unit types on the left
##   chapter    "KAPITEL n" with the titles (UEHG.RLC, MOD 01:0x0580)
##   briefing   enemy, task and loss condition (RAB.RLC, MOD 01:0x185A)
##   prologue   story after a victory (SKELETT.RLC, MOD 16:0x0E74)
##   saved      notice of the chapter save (UEHG.RLC, MOD 29:0x0000)
##   defeat     GAMEOVER.RLC with a line of text
##   ending     sword in the stone, the speeches (MOD 01:0x43CE) and THE_END.RLC
class_name StoryWindows
extends Control

signal progress
signal recruit_requested(leader_id: int, unit_type_id: int, count: int)

const GraphicsMode := preload("res://src/ui/GraphicsMode.gd")
const Sprites := preload("res://src/ui/Sprites.gd")
const W := 960.0
const H := 720.0
const PX := Lettering.PX

## The ending: the sword falls for 140 pictures, then 20 pictures of the sparks, 8 ticks each (70 Hz).
const FALL_DUR := 2.0
const SPARK_DUR := 8.0 / 70.0
const SPARK_COUNT := 20

var mode := ""
var _header_text := ""
var _picture := ""              # screen behind intro, briefing and prologue
var _pages: Array = []          # texts; in the ending {portrait, text}, the last one is the end picture
var _page := 0
var _recordings: Array = []     # of each page the names of those in which it is read aloud, or one list for all pages
var _card: Array = []           # [title, line below] of the chapter card
var _briefing: Dictionary = {}  # {name, portrait, taunt, goal, loss}
var _ending_t := 0.0
var _recruit_chest := 0
var _recruit_rows_data: Array = []
var _recruit_first := 0        # the hero in the first of the six boxes
var _recruit_focus := 0        # 0..rows.size()-1 = heroes, rows.size() = WEITER (Door)
var _recruit_in_units := false # false = top hero/Door row, true = left unit-type column
var _recruit_unit_focus := 0
var _ark_hotspots: Array = []  # [{rect: Rect2, cb: Callable, rcb: Callable}]


func _ready() -> void:
	visible = false
	size = Vector2(W, H)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func is_open() -> bool:
	return visible


## What the window shows, as text: the page and, by mode, its header, card, briefing, recruit rows or speech.
func info() -> Dictionary:
	if not visible:
		return {}
	var out := {"mode": mode, "page": _page + 1, "pages": _pages.size()}
	var shown: Variant = _pages[_page] if _page < _pages.size() else ""
	match mode:
		"intro":
			out["header"] = _header_text
			out["text"] = str(shown)
		"chapter":
			out["header"] = _header_text
			out["card"] = _card.duplicate()
		"briefing":
			out["briefing"] = _briefing.duplicate()
		"recruit":
			out["gold"] = _recruit_chest
			out["leaders"] = _recruit_rows_data.map(func(r: Dictionary) -> Dictionary:
				var row := r.duplicate(true)
				row.erase("sprite")
				row["options"] = (row["options"] as Array).map(func(o: Dictionary) -> Dictionary:
					var opt := o.duplicate()
					opt.erase("sprite")
					return opt)
				return row)
		"ending":
			if shown is Dictionary:
				out["portrait"] = str(shown.get("portrait", ""))
				out["text"] = str(shown.get("text", ""))
		_:
			out["text"] = str(shown)
	return out


func open_intro(header: String, text: String, picture: String) -> void:
	_header_text = header
	_picture = picture
	_show("intro", [text])


## `card` = StoryText.chapter_card(): [title, line below].
func open_chapter_card(number: int, card: Array, recordings: Array = []) -> void:
	_header_text = "%s %d" % ["CHAPTER" if Loc.is_english() else "KAPITEL", number]
	_card = card
	_show("chapter", [""], [recordings])


## `briefing` = StoryText.briefing(): {name, portrait, taunt, goal, loss}.
func open_briefing(briefing: Dictionary, picture: String, recordings: Array = []) -> void:
	_briefing = briefing
	_picture = picture
	_show("briefing", [""], [recordings])


## The recordings go on from page to page.
func open_prologue(pages: Array, picture: String = "skelett", recordings: Array = []) -> void:
	_picture = picture
	_show("prologue", pages, [recordings])


func open_saved() -> void:
	_show("saved", ["The chapter has been saved..." if Loc.is_english() else "Das Kapitel wurde gespeichert..."])


## Something the player has to know before the mission goes on, a sentence in every line.
func open_notice(text: String) -> void:
	_show("notice", [text])


func open_defeat(text: String) -> void:
	_show("defeat", [text])


## `speeches` = [{portrait, text}]; after them the picture "The End". `sword`: first the sword falls. `recordings`: of
## each speech.
func open_ending(speeches: Array, sword: bool, recordings: Array = []) -> void:
	_ending_t = 0.0 if sword else INF
	_show("ending", speeches + [{}], recordings + [[]])


func open_recruit(chest: int, rows: Array) -> void:
	_recruit_chest = chest
	_recruit_rows_data = rows.duplicate(true)
	_recruit_first = 0
	_recruit_focus = 0
	_recruit_in_units = false
	_recruit_unit_focus = 0
	_show("recruit", [""])


func refresh_recruit(chest: int, rows: Array) -> void:
	if not visible or mode != "recruit":
		return
	_recruit_chest = chest
	_recruit_rows_data = rows.duplicate(true)
	_recruit_focus = clampi(_recruit_focus, 0, _recruit_rows_data.size())
	queue_redraw()


## The leader the recruit window shows, -1 at the door.
func recruiter() -> int:
	return int(_recruit_rows_data[_recruit_focus]["id"]) if _recruit_focus < _recruit_rows_data.size() else -1


## The window turns to a leader, with the cursor on a kind of men, as far as they are in it.
func choose_recruit(leader_id: int, unit_type_id: int) -> void:
	var row := _recruit_rows_data.find_custom(func(r: Dictionary) -> bool: return int(r["id"]) == leader_id)
	if row < 0:
		return
	var kinds: Array = _recruit_rows_data[row]["options"]
	_recruit_focus = row
	_recruit_in_units = true
	_recruit_unit_focus = maxi(0, kinds.find_custom(func(o: Dictionary) -> bool: return int(o["type"]) == unit_type_id))
	queue_redraw()


func close_now() -> void:
	visible = false


## The names of the recordings of what is shown.
func recordings() -> Array:
	if not visible or _recordings.is_empty() or mode == "ending" and not _ending_animation_over():
		return []
	return _recordings[mini(_page, _recordings.size() - 1)]


func _show(new_mode: String, pages: Array, recordings_of_pages: Array = []) -> void:
	mode = new_mode
	_pages = pages
	_recordings = recordings_of_pages
	_page = 0
	visible = true
	queue_redraw()


func _process(delta: float) -> void:
	if visible and mode == "ending" and not _ending_animation_over():
		_ending_t += delta
		queue_redraw()


func _ending_animation_over() -> bool:
	return _ending_t >= FALL_DUR + SPARK_DUR * SPARK_COUNT


func _draw() -> void:
	if not visible:
		return
	draw_rect(Rect2(0, 0, W, H), Color.BLACK, true)

	match mode:
		"intro":
			_draw_screen(_picture)
			# Both boxes grow with their text, the lower one upwards.
			var header := Lettering.wrap_text(_header_text, 264)
			draw_rect(Rect2(60, 26, 840, 40 + 30 * header.size()), Color(0, 0, 0, 0.72), true)
			Lettering.wrapped(self, _header_text, 30, 16, 264, Lettering.BLUE)
			var more := maxi(0, Lettering.wrap_text(str(_pages[0]), 264).size() - 4)
			draw_rect(Rect2(60, 540 - 30 * more, 840, 150 + 30 * more), Color(0, 0, 0, 0.78), true)
			Lettering.wrapped(self, str(_pages[0]), 28, 185 - 10 * more, 264, Lettering.BLUE)
		"recruit":
			_draw_recruit()
		"chapter":
			_draw_chapter()
		"briefing":
			_draw_briefing()
		"prologue":
			_draw_screen(_picture)
			var lines := Lettering.wrap_text(str(_pages[_page]), 290)
			_shade_picture(5, 24, 310, 10 * lines.size() + 10)
			for i in range(lines.size()):
				Lettering.centered(self, lines[i], 160, 30 + 10 * i, Lettering.BLUE)
		"saved":
			_draw_screen("uehg")
			Lettering.centered(self, str(_pages[0]), 160, 100, Lettering.RED)
		"notice":
			_draw_notice()
		"defeat":
			_draw_screen("gameover")
			var lines := Lettering.wrap_text(str(_pages[0]), 300)
			for i in range(lines.size()):
				Lettering.centered(self, lines[i], 160, 225 - 10 * (lines.size() - i), Lettering.BLUE)
		"ending":
			_draw_ending()


func _draw_screen(name_key: String) -> void:
	draw_texture_rect(DosAssets.get_screen(name_key), Rect2(0, 0, W, H), false)


## A dark field under the text on a painting. The two grounds of the original are made for text and need none.
func _shade_picture(x: float, y: float, w: float, h: float) -> void:
	if not _picture in ["rab", "skelett"]:
		draw_rect(Rect2(x * PX, y * PX, w * PX, h * PX), Color(0, 0, 0, 0.72), true)


func _draw_ui(name_key: String, x: float, y: float, w: float, h: float) -> void:
	draw_texture_rect(DosAssets.get_ui(name_key), Rect2(x * PX, y * PX, w * PX, h * PX), false)


func _draw_chapter() -> void:
	_draw_screen("uehg")
	Lettering.centered(self, _header_text, 160, 80, Lettering.RED, Lettering.Face.SMALL)
	var y := 90.0
	for line in Lettering.wrap_text('"%s"' % _card[0], 270, Lettering.Face.LARGE):
		Lettering.centered(self, line, 160, y, Lettering.RED, Lettering.Face.LARGE)
		y += 18
	Lettering.centered(self, str(_card[1]), 160, y, Lettering.RED, Lettering.Face.SMALL)


func _draw_notice() -> void:
	_draw_screen("uehg")
	var y := 80.0
	for sentence: String in str(_pages[0]).split("\n"):
		for line in Lettering.wrap_text(sentence, 250):
			Lettering.centered(self, line, 160, y, Lettering.RED)
			y += 12
		y += 8


func _draw_briefing() -> void:
	_draw_screen(_picture)
	var taunt := '"%s"' % _briefing["taunt"]
	_shade_picture(26, 25, 284, maxf(75, 10 * Lettering.wrap_text(taunt, 190).size() + 10))
	var port := DosAssets.get_portrait(str(_briefing["portrait"]))
	if port != null:
		draw_texture_rect(port, Rect2(96, 93, 192, 189), false)
	Lettering.wrapped(self, taunt, 110, 30, 190, Lettering.BLUE)
	var written: Array = []  # [column, row, line]
	var y := 110.0
	for part in [[Loc.ui("objective"), _briefing["goal"]], [Loc.ui("defeat"), _briefing["loss"]]]:
		written.append([30, y, str(part[0])])
		for line in Lettering.wrap_text(str(part[1]), 260):
			y += 10
			written.append([40, y, line])
		y = maxf(y + 15, 145)
	_shade_picture(26, 105, 284, float(written[-1][1]) + 14 - 105)
	for line in written:
		Lettering.put(self, line[2], line[0], line[1], Lettering.BLUE)


func _draw_ending() -> void:
	if _page == _pages.size() - 1:
		_draw_screen("the_end")
		return
	if _ending_t < FALL_DUR:
		_draw_ui("ending_sword", 152, 140.0 * _ending_t / FALL_DUR, 18, 88)
		_draw_ui("ending_stone", 129, 203, 71, 37)
		return
	var frame := SPARK_COUNT - 1 if _ending_animation_over() else int((_ending_t - FALL_DUR) / SPARK_DUR)
	draw_texture_rect_region(DosAssets.get_ui("ending_sparks"), Rect2(133 * PX, 130 * PX, 64 * PX, 100 * PX), Rect2(frame * 64, 0, 64, 100))
	if _ending_animation_over():
		var port := DosAssets.get_portrait(str(_pages[_page]["portrait"]))
		if port != null:
			draw_texture_rect(port, Rect2(96, 96, 192, 189), false)
		Lettering.wrapped(self, str(_pages[_page]["text"]), 100, 50, 220, Lettering.ENDING)


func _draw_recruit() -> void:
	# Top 6 black boxes = heroes (bright if active, dimmed if inactive; more of them move through the boxes: the
	# next one is always in sight); then the door (TUER.DAT);
	# the 3 boxes on the left = unit types; in a row beside them the units bought (0..8)
	_ark_hotspots.clear()
	_draw_screen("ark")
	var door := DosAssets.get_ui("door_icon")
	var bullet := DosAssets.get_ui("menu_bullet")

	var hero_xs := [94.0, 190.0, 286.0, 382.0, 478.0, 574.0]
	var n_heroes := _recruit_rows_data.size()
	var door_idx := n_heroes
	_recruit_focus = clampi(_recruit_focus, 0, door_idx)
	var on_door := (_recruit_focus == door_idx)

	# 1. Top 6 hero boxes
	_recruit_first = clampi(clampi(_recruit_first, _recruit_focus - 4, _recruit_focus - 1), 0, maxi(0, n_heroes - hero_xs.size()))
	for hi in range(_recruit_first, mini(n_heroes, _recruit_first + hero_xs.size())):
		var hr := Rect2(hero_xs[hi - _recruit_first], 158.0, 56.0, 56.0)
		var rd: Dictionary = _recruit_rows_data[hi]
		var is_sel := (hi == _recruit_focus)
		Sprites.draw(self, rd["sprite"], Rect2(hr.position + Vector2(4, 4), Vector2(48, 48)), 0, Color.WHITE if is_sel else Color(0.45, 0.45, 0.45))
		if is_sel:
			draw_rect(Rect2(hr.position - Vector2(2, 2), hr.size + Vector2(4, 4)), Color(0.88, 0.88, 0.90), false, 2.5)
		var target_hi := hi
		_ark_hotspots.append({"rect": hr, "cb": func() -> void:
			_recruit_focus = target_hi
			_recruit_in_units = true
			_recruit_unit_focus = 0
			queue_redraw()
		, "rcb": Callable()})

	# 2. Top-right 7th box = Wooden Door (TUER.DAT -> WEITER -> ASR.RLC)
	var exit_r := Rect2(710.0, 158.0, 58.0, 56.0)
	if door != null:
		var dmod := Color.WHITE if on_door else Color(0.55, 0.55, 0.55, 1.0)
		draw_texture_rect(door, Rect2(exit_r.position + Vector2(5, 4), Vector2(48, 48)), false, dmod)
	if on_door:
		draw_rect(Rect2(exit_r.position - Vector2(2, 2), exit_r.size + Vector2(4, 4)), Color(0.88, 0.88, 0.90), false, 2.5)
	_ark_hotspots.append({"rect": exit_r, "cb": func() -> void: progress.emit(), "rcb": Callable()})

	# 3. Left 3 vertical unit-type boxes + transparent owned unit row (0..8)
	var sel_row: Dictionary = _recruit_rows_data[_recruit_focus] if (not on_door and _recruit_focus < _recruit_rows_data.size()) else {}
	var opts: Array = sel_row.get("options", [])
	var owned_cnt := clampi(int(sel_row.get("soldiers", 0)), 0, 8)
	var active_type := int(sel_row.get("type", -1))
	_recruit_unit_focus = clampi(_recruit_unit_focus, 0, maxi(0, opts.size() - 1))
	var unit_ys := [236.0, 298.0, 360.0]

	if not on_door:
		for ui in range(mini(opts.size(), 3)):
			var ur := Rect2(94.0, unit_ys[ui], 56.0, 56.0)
			var od: Dictionary = opts[ui]
			Sprites.draw(self, od["sprite"], Rect2(ur.position + Vector2(4, 4), Vector2(48, 48)))
			if _recruit_in_units and ui == _recruit_unit_focus:
				draw_rect(Rect2(ur.position - Vector2(2, 2), ur.size + Vector2(4, 4)), Color(0.88, 0.88, 0.90), false, 2.5)
				if bullet != null:
					draw_texture_rect(bullet, Rect2(56.0, float(unit_ys[ui]) + 16.0, 24.0, 24.0), false)
			# Owned unit icons (0..8) drawn TRANSPARENTLY directly over stone (no boxes!)
			var show_row := (int(od.get("type", -1)) == active_type) or (opts.size() == 1)
			var lid_u := int(sel_row.get("id", -1))
			var stype_u := int(od.get("type", 0))
			var target_ui := ui
			if show_row:
				for k in range(owned_cnt):
					var ix: float = 166.0 + float(k) * 60.0
					var iy: float = float(unit_ys[ui]) + 4.0
					Sprites.draw(self, od["sprite"], Rect2(ix, iy, 48.0, 48.0))
					# Clicking an owned unit icon sells 1 unit (refunds gold!)
					_ark_hotspots.append({"rect": Rect2(ix, iy, 48.0, 48.0), "cb": func() -> void:
						_recruit_in_units = true
						_recruit_unit_focus = target_ui
						recruit_requested.emit(lid_u, stype_u, -1)
					, "rcb": func() -> void:
						recruit_requested.emit(lid_u, stype_u, -1)
					})
			# Left-click unit box buys +1; Right-click sells -1
			_ark_hotspots.append({"rect": ur, "cb": func() -> void:
				_recruit_in_units = true
				_recruit_unit_focus = target_ui
				recruit_requested.emit(lid_u, stype_u, 1)
			, "rcb": func() -> void:
				_recruit_in_units = true
				_recruit_unit_focus = target_ui
				recruit_requested.emit(lid_u, stype_u, -1)
			})

	var lead_name := ("CONTINUE" if Loc.is_english() else "WEITER") if on_door else str(sel_row["name"])
	var unit: Dictionary = opts[_recruit_unit_focus] if _recruit_in_units and _recruit_unit_focus < opts.size() else {}
	if GraphicsMode.is_modern():
		_write_recruit_table(lead_name, unit)
	else:
		_write_recruit_lines(lead_name, unit)


## The parchment of the original, laid out with spaces.
func _write_recruit_lines(lead_name: String, unit: Dictionary) -> void:
	var en := Loc.is_english()
	Lettering.put(self, "%s: %s" % ["Leader" if en else "Führer", lead_name], 35, 141, Lettering.RED)
	if not unit.is_empty():
		Lettering.put(self, "%s: %s" % ["Type  " if en else "Typ   ", Loc.unit(str(unit["name"]))], 35, 151, Lettering.RED)
		Lettering.put(self, "%s GOLD %d" % [_strengths_of(unit), unit["cost"]], 83, 161, Lettering.RED)
	Lettering.put(self, "Gold  :     %d" % _recruit_chest, 67, 171, Lettering.RED)


## The parchment of the modern look in two columns, for its letters are not all as wide.
func _write_recruit_table(lead_name: String, unit: Dictionary) -> void:
	var en := Loc.is_english()
	var rows := [["Leader:" if en else "Führer:", lead_name], ["", ""], ["", ""], ["Chest:" if en else "Kasse:", "%d Gold" % _recruit_chest]]
	if not unit.is_empty():
		rows[1] = ["Troop:" if en else "Truppe:", Loc.unit(str(unit["name"]))]
		rows[2] = ["", "%s, %d Gold" % [_strengths_of(unit), unit["cost"]]]
	for i in rows.size():
		Lettering.put(self, rows[i][0], 45, 141 + i * Lettering.LINE_H, Lettering.RED)
		Lettering.put(self, rows[i][1], 82, 141 + i * Lettering.LINE_H, Lettering.RED)


func _strengths_of(unit: Dictionary) -> String:
	var parts := [["AP", "ap"], ["VP", "vp"], ["BW", "bw"]].map(func(p: Array) -> String: return "%s%d" % [Loc.stat(p[0]) + (" " if GraphicsMode.is_modern() else ""), unit[p[1]]])
	return ("  " if GraphicsMode.is_modern() else " ").join(parts)


func advance() -> Dictionary:
	if not visible:
		return {"ok": false, "error": "no story window open"}
	if mode == "ending" and not _ending_animation_over():
		_ending_t = INF
		queue_redraw()
		return {"ok": true, "done": false, "mode": mode, "page": 1, "pages": _pages.size()}
	var done := _page >= _pages.size() - 1
	if not done:
		_page += 1
		queue_redraw()
	else:
		visible = false
	return {"ok": true, "done": done, "mode": mode, "page": _page + 1, "pages": _pages.size()}


func _gui_input(event: InputEvent) -> void:
	if not visible:
		return
	var mb := event as InputEventMouseButton
	if mb != null and mb.pressed and (mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT):
		accept_event()
		if mode == "recruit":
			for h in _ark_hotspots:
				if (h["rect"] as Rect2).has_point(mb.position):
					var cb: Callable = h["rcb"] if mb.button_index == MOUSE_BUTTON_RIGHT else h["cb"]
					if cb.is_valid():
						cb.call()
					return
			return
		progress.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	var kb := event as InputEventKey
	if kb == null or not kb.pressed:
		return
	get_viewport().set_input_as_handled()
	if kb.echo:
		return
	if mode == "recruit":
		var n_heroes := _recruit_rows_data.size()
		var total_top := n_heroes + 1 # heroes + Door (WEITER)
		if not _recruit_in_units:
			# Top row navigation: <- / -> selects hero or Door; ENTER enters unit column (or exits if on Door!)
			if kb.keycode == KEY_LEFT:
				_recruit_focus = (_recruit_focus - 1 + total_top) % total_top
				_recruit_unit_focus = 0
				queue_redraw()
				get_viewport().set_input_as_handled()
			elif kb.keycode == KEY_RIGHT:
				_recruit_focus = (_recruit_focus + 1) % total_top
				_recruit_unit_focus = 0
				queue_redraw()
				get_viewport().set_input_as_handled()
			elif kb.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_DOWN]:
				if _recruit_focus == n_heroes:
					progress.emit()
				elif _recruit_focus < n_heroes:
					var opts: Array = (_recruit_rows_data[_recruit_focus] as Dictionary).get("options", [])
					if not opts.is_empty():
						_recruit_in_units = true
						_recruit_unit_focus = 0
						queue_redraw()
				get_viewport().set_input_as_handled()
			elif kb.keycode == KEY_ESCAPE:
				progress.emit()
				get_viewport().set_input_as_handled()
		else:
			# Unit column navigation (exact live DOG.EXE ARK.RLC!):
			# UP/DOWN selects unit type, RIGHT buys +1, LEFT sells -1 (refunds gold!), ENTER/ESC returns to top hero row!
			var rd: Dictionary = _recruit_rows_data[_recruit_focus] if _recruit_focus < _recruit_rows_data.size() else {}
			var opts: Array = rd.get("options", [])
			if kb.keycode == KEY_UP and not opts.is_empty():
				_recruit_unit_focus = (_recruit_unit_focus - 1 + opts.size()) % opts.size()
				queue_redraw()
				get_viewport().set_input_as_handled()
			elif kb.keycode == KEY_DOWN and not opts.is_empty():
				_recruit_unit_focus = (_recruit_unit_focus + 1) % opts.size()
				queue_redraw()
				get_viewport().set_input_as_handled()
			elif kb.keycode == KEY_RIGHT and _recruit_unit_focus < opts.size():
				var od: Dictionary = opts[_recruit_unit_focus]
				recruit_requested.emit(int(rd["id"]), int(od["type"]), 1)
				get_viewport().set_input_as_handled()
			elif kb.keycode == KEY_LEFT and _recruit_unit_focus < opts.size():
				var od: Dictionary = opts[_recruit_unit_focus]
				recruit_requested.emit(int(rd["id"]), int(od["type"]), -1)
				get_viewport().set_input_as_handled()
			elif kb.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_ESCAPE]:
				_recruit_in_units = false
				queue_redraw()
				get_viewport().set_input_as_handled()
	else:
		if kb.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_ESCAPE]:
			get_viewport().set_input_as_handled()
			progress.emit()
