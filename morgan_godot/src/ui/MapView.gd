## 1994 DOS strategic map renderer and mouse input on top of DogEngine state
## (MAPDAT tiles, entity sprites, cursors, turn-replay overlay).
class_name MapView
extends Control

signal tile_left(x: int, y: int)
signal tile_right(x: int, y: int)
## The figures or the ground may look different now.
signal changed

const Sprites := preload("res://src/ui/Sprites.gd")
const OwnPictures := preload("res://src/ui/OwnPictures.gd")
const TILE := 24       # Native original DOS tile size (24x24)
const ORIGIN := Vector2.ZERO
const VIEW_W := 960.0  # 320 * 3
const VIEW_H := 576.0  # 192 * 3 (exact DOS map viewport above 320x48 MENUE.DAT HUD)
const ZOOM_MIN := 1.0
const ZOOM_MAX := 3.0
## Pace of glide_to(): so much of the rest of the way in a second, and so many pixels at least.
const GLIDE := 5.0
const GLIDE_LEAST := 90.0

var dog_engine: DogEngine = null
var dog_selected_eid: int = -1
var dog_reachable: Dictionary = {}   # Vector2i -> true
var dog_attackable: Dictionary = {}  # Vector2i -> target_eid
var dog_input_mode := "IDLE"         # IDLE | MOVE | ATTACK | SPELL
## Cells of a shown move area, command radius or spell range (Vector2i -> true); everything else is dimmed.
var range_tiles: Dictionary = {}

## The cells commanded by the leader under the cursor (Vector2i -> true), marked while nothing else is
## shown; not in the original.
var command_tiles: Dictionary = {}
var command_faction := 0

var sel_tile := Vector2i(-1, -1)
var hover_tile := Vector2i(-1, -1)
var shimmer_t := 0.0
var cam := Vector2.ZERO
var zoom := 3.0 # Exact 3x integer pixel upscale (72px per 24x24 DOS tile -> 13.3x8 tiles visible, identical to DOS!)
var _idle_t := 0.0

# Animated speaker selector (exact DOG.EXE MOD 8:0x003A pan-to-speaker before dialogue)
var _spk_active := false
## Where the view is gliding to; not finite when it stands still.
var _glide_to := Vector2.INF
var _spk_from := Vector2.ZERO
var _spk_to := Vector2.ZERO
var _spk_t := 0.0
var _spk_dur := 0.55
var _spk_guest_tile := Vector2i(-1, -1)
## Figure (Sprites.figure) of a speaker who is not on the map.
var _spk_guest_sprite: Dictionary = {}

## A picture of a spell or rest animation: part of a texture, drawn into each of some cells.
var _picture := ""
var _picture_region := Rect2()
var _picture_offset := Vector2.ZERO
var _picture_cells: Array = []

## The figures as they are shown while a walk or the turn is replayed; empty: the engine's.
var replay_entities: Dictionary = {}
## The tiles as they are shown while a change of them is still to be replayed; empty: the engine's.
var replay_tiles := PackedByteArray()
## The figure that walks: it covers a figure whose cell it passes.
var walking_eid: int = -1
## Off while the pictures of a spell or rest are shown and while a dying figure blinks.
var cursor_shown := true
## While figures blink: those that are no longer on the map, and the ids of those on it that are not drawn.
var parting_figures: Array = []
var hidden_ids: Array = []

const DIMMED := Color(0.50, 0.50, 0.54)
## Colour of the command radius by the leader's faction: own, neutral, enemy.
const COMMAND_COLORS := [Color(1.0, 0.86, 0.30), Color(0.50, 0.72, 1.0), Color(1.0, 0.42, 0.32)]
var _shake_t := 0.0


func _ready() -> void:
	size = Vector2(VIEW_W, VIEW_H)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _map_w() -> int:
	return dog_engine.state.map_w if dog_engine != null else 0


func _map_h() -> int:
	return dog_engine.state.map_h if dog_engine != null else 0


func _in_bounds(x: int, y: int) -> bool:
	if dog_engine == null:
		return false
	return x >= 1 and y >= 1 and x <= dog_engine.state.map_w and y <= dog_engine.state.map_h


func setup_dog(eng: DogEngine, focus_tile: Vector2i = Vector2i(-1, -1)) -> void:
	dog_engine = eng
	dog_selected_eid = -1
	reset_input_mode()
	dog_reachable.clear()
	dog_attackable.clear()
	size = Vector2(VIEW_W, VIEW_H)
	zoom = 3.0
	if focus_tile.x >= 0:
		center_on(Vector2(focus_tile.x + 0.5, focus_tile.y + 0.5) * TILE)
	else:
		center_on(Vector2(_map_w() * 0.5, _map_h() * 0.5) * TILE)
	refresh()


## Back to plain selection: no move/attack/spell targeting, no command-radius view.
func reset_input_mode() -> void:
	dog_input_mode = "IDLE"
	range_tiles.clear()
	queue_redraw()


## Shows the given cells (DogState.range_cells) bright and the rest of the map dimmed.
func show_range(cells: Array) -> void:
	range_tiles = _tile_set(cells)
	queue_redraw()


## Marks the cells a leader of that faction commands; [] for none.
func show_command(cells: Array, faction: int) -> void:
	command_tiles = _tile_set(cells)
	command_faction = faction
	queue_redraw()


static func _tile_set(cells: Array) -> Dictionary:
	var tiles := {}
	for idx in cells:
		tiles[DogState.idx_to_xy(int(idx))] = true
	return tiles


func has_range() -> bool:
	return not range_tiles.is_empty()


## Map part on screen, in tiles.
func view_tiles() -> Rect2:
	return Rect2((cam - ORIGIN) / (TILE * zoom), Vector2(VIEW_W, VIEW_H) / (TILE * zoom))


func _clamp_cam() -> void:
	cam = _clamped(cam)


func _clamped(pos: Vector2) -> Vector2:
	var min_x := float(TILE) * zoom if dog_engine != null else 0.0
	var min_y := float(TILE) * zoom if dog_engine != null else 0.0
	var wpx := float(_map_w() + (1 if dog_engine != null else 0)) * TILE * zoom
	var hpx := float(_map_h() + (1 if dog_engine != null else 0)) * TILE * zoom
	return Vector2(clampf(pos.x, min_x, maxf(wpx - VIEW_W, min_x)), clampf(pos.y, min_y, maxf(hpx - VIEW_H, min_y)))


## Camera position nearest to `from` that shows `tile` with a cell around it (MOD 13:0x0000); `from`
## itself when it does.
func cam_showing(tile: Vector2i, from: Vector2) -> Vector2:
	var cell := TILE * zoom
	var low := Vector2(tile + Vector2i(2, 2)) * cell - Vector2(VIEW_W, VIEW_H)
	var high := Vector2(tile - Vector2i(1, 1)) * cell
	return _clamped(from.clamp(low, high))


func set_cam(pos: Vector2) -> void:
	cam = pos
	_glide_to = Vector2.INF
	queue_redraw()


func _tile_top(tx: int, ty: int) -> Vector2:
	return Vector2(tx, ty) * TILE * zoom + ORIGIN - cam


## Moves the view over to a cell, if it does not show it already.
func glide_to(tile: Vector2i) -> void:
	_glide_to = cam_showing(tile, cam)


func _glide(delta: float) -> void:
	cam = cam.move_toward(_glide_to, maxf(GLIDE_LEAST, cam.distance_to(_glide_to) * GLIDE) * delta)
	if cam == _glide_to:
		_glide_to = Vector2.INF
	queue_redraw()


func center_on(world_point: Vector2) -> void:
	_glide_to = Vector2.INF
	cam = world_point * zoom + ORIGIN - Vector2(VIEW_W, VIEW_H) * 0.5
	_clamp_cam()
	queue_redraw()


func start_speaker_pan(target_tile: Vector2i, duration: float = 0.55, guest_sprite: Dictionary = {}) -> void:
	var cur_center := (cam - ORIGIN + Vector2(VIEW_W, VIEW_H) * 0.5) / zoom
	_spk_from = cur_center
	_spk_to = Vector2(float(target_tile.x) + 0.5, float(target_tile.y) + 0.5) * TILE
	_spk_t = 0.0
	_spk_dur = maxf(0.15, duration)
	_spk_active = true
	# The guest stays until stop_speaker_pan(), also while others speak.
	if not guest_sprite.is_empty():
		_spk_guest_tile = target_tile
		_spk_guest_sprite = guest_sprite
	sel_tile = target_tile
	queue_redraw()


## Figure of the speaker who is not on the map, {} without one.
func guest() -> Dictionary:
	return _spk_guest_sprite if _spk_guest_tile == sel_tile else {}


func stop_speaker_pan() -> void:
	_spk_active = false
	_spk_guest_tile = Vector2i(-1, -1)
	queue_redraw()


## Shakes the map view (the quake of level 7, Donner).
func start_shake(duration: float = 0.9) -> void:
	_shake_t = maxf(_shake_t, duration)
	queue_redraw()


func is_shaking() -> bool:
	return _shake_t > 0.0


## Draws a part of a picture (DosAssets ui) into each of the cells, `offset` pixels from its corner.
func show_picture(picture: String, region: Rect2, offset: Vector2, cells: Array) -> void:
	_picture = "dos/ui/%s.png" % picture
	_picture_region = region
	_picture_offset = offset
	_picture_cells = cells
	queue_redraw()


func hide_picture() -> void:
	_picture_cells = []
	queue_redraw()


## Shows figures that have died or left the map; [] hides them.
func show_parting(figures: Array) -> void:
	parting_figures = figures
	queue_redraw()


## Leaves figures of the map out of the picture; [] shows them again.
func hide_figures(ids: Array) -> void:
	hidden_ids = ids
	queue_redraw()


func _screen_to_tile(pos: Vector2) -> Vector2i:
	var wp := (pos + cam - ORIGIN) / zoom
	return Vector2i(int(floor(wp.x / TILE)), int(floor(wp.y / TILE)))


func _visible_rect() -> Rect2i:
	if dog_engine == null:
		return Rect2i()
	var t0 := _screen_to_tile(Vector2.ZERO)
	var t1 := _screen_to_tile(Vector2(VIEW_W, VIEW_H))
	return Rect2i(t0.x, t0.y, maxi(t1.x - t0.x + 2, 0), maxi(t1.y - t0.y + 2, 0))


func tiles_shown() -> PackedByteArray:
	return dog_engine.state.map_grid if replay_tiles.is_empty() else replay_tiles


## The replay has come to a change of the map: [[x, y, tile, …]].
func change_tiles(changes: Array) -> void:
	if replay_tiles.is_empty():
		return
	for change: Array in changes:
		replay_tiles[DogState.cell_idx(int(change[0]), int(change[1]))] = int(change[2])
	refresh()


func refresh() -> void:
	queue_redraw()
	changed.emit()


func _process(delta: float) -> void:
	if _spk_active:
		_spk_t = minf(_spk_t + delta, _spk_dur)
		var u := _spk_t / _spk_dur
		var ease_u := 1.0 - pow(1.0 - u, 3.0)
		var cur_wp := _spk_from.lerp(_spk_to, ease_u)
		center_on(cur_wp)
		queue_redraw()
	if _glide_to.is_finite():
		_glide(delta)
	if _shake_t > 0.0:
		_shake_t = maxf(0.0, _shake_t - delta)
		queue_redraw()
	if dog_engine != null:
		_idle_t += delta
		shimmer_t += delta
		if fmod(_idle_t, 0.45) < delta:
			queue_redraw()


func _draw() -> void:
	if dog_engine != null:
		_draw_dog()


func _draw_dog() -> void:
	var st := dog_engine.state
	var tile_set := dog_engine.data.tile_set(st.level)
	var sheet := "tiles/mappic%d.png" % tile_set
	var vr := _visible_rect()
	var x0 := clampi(vr.position.x, 1, st.map_w)
	var y0 := clampi(vr.position.y, 1, st.map_h)
	var x1 := clampi(vr.end.x, 1, st.map_w + 1)
	var y1 := clampi(vr.end.y, 1, st.map_h + 1)

	var attack_mode := dog_input_mode == "ATTACK" and dog_selected_eid > 0 and not dog_attackable.is_empty()
	var range_mode := has_range()
	var sel_ent_tile := Vector2i(-1, -1)
	if dog_selected_eid > 0:
		var se := st.get_entity(dog_selected_eid)
		if not se.is_empty():
			sel_ent_tile = Vector2i(int(se.get("x", -1)), int(se.get("y", -1)))

	if _shake_t > 0.0:
		# MOD 29:0x0134: every picture is moved by 0..8 pixels to the left and 0..4 up.
		draw_set_transform(-Vector2(randi_range(0, 8), randi_range(0, 4)) * zoom)
	var draw_ents: Dictionary = replay_entities if not replay_entities.is_empty() else st.entities

	# 1. Terrain: the displayed map (fogged cells show the level's fog tile on L7/L11)
	var tiles := tiles_shown()
	for y in range(y0, y1):
		for x in range(x0, x1):
			var dst := Rect2(_tile_top(x, y), Vector2(TILE, TILE) * zoom)
			# Authentic DOS 50% Half-Bright dimming:
			#   - ATTACK mode: dim everything except attacker & attackable enemies (pm_01_after_move_adj.png)
			#   - otherwise: dim everything outside the shown move area, command radius or spell range
			var mod := Color.WHITE if _is_lit(Vector2i(x, y), attack_mode, sel_ent_tile) else DIMMED
			var g := OwnPictures.tile_place(tile_set, st.fog_tile if st.is_fogged(x, y) else tiles[DogState.cell_idx(x, y)])
			DosAssets.draw_part(self, sheet, dst, Rect2((g % 10) * 24, int(g / 10.0) * 24, 24, 24), mod)

	# 2. Units & Leaders from DogState.entities (exact DOS 16x16 sprites + 3-bank LISYMB!)
	var anim_frame := int(_idle_t * 2.2) % 2
	var walker_tile := Vector2i(-1, -1)
	if draw_ents.has(walking_eid):
		walker_tile = Vector2i(int(draw_ents[walking_eid]["x"]), int(draw_ents[walking_eid]["y"]))

	for eid_v in draw_ents:
		var ent: Dictionary = draw_ents[eid_v]
		var cell := Vector2i(int(ent.get("x", -1)), int(ent.get("y", -1)))
		if int(ent.get("le", 0)) <= 0 or hidden_ids.has(int(eid_v)) or (cell == walker_tile and int(eid_v) != walking_eid):
			continue
		_draw_figure(ent, cell, draw_ents, anim_frame, not _is_lit(cell, attack_mode, sel_ent_tile))
	for figure: Dictionary in parting_figures:
		var cell := Vector2i(int(figure["x"]), int(figure["y"]))
		_draw_figure(figure, cell, draw_ents, anim_frame, not _is_lit(cell, attack_mode, sel_ent_tile))

	if not range_mode and dog_input_mode == "IDLE" and replay_entities.is_empty():
		_draw_command_radius()

	# 3. Authentic contextual MOUSE.DAT cursor (exact live DOS frames: 0=corners, 1=4 arrows, 2=sword, 3=magic!)
	var curs := DosAssets.get_ui("mouse_cursors")
	if cursor_shown and sel_tile.x >= x0 and sel_tile.y >= y0 and sel_tile.x < x1 and sel_tile.y < y1:
		var stop := _tile_top(sel_tile.x, sel_tile.y)
		var srect := Rect2(stop - Vector2(4.5, 4.0) * zoom, Vector2(33, 32) * zoom)
		if curs != null:
			var cframe := 0
			if dog_input_mode == "SPELL":
				cframe = 3
			elif dog_input_mode == "ATTACK":
				cframe = 2
			elif dog_input_mode == "MOVE":
				cframe = 1
			draw_texture_rect_region(curs, srect, Rect2(cframe * 33, 0, 33, 32))
		else:
			draw_rect(Rect2(stop, Vector2(TILE, TILE) * zoom), Color(1.0, 0.86, 0.30), false, 2.0)

	# 3b. Hovered tile gets contextual cursor when different from sel_tile
	if hover_tile != sel_tile and hover_tile.x >= x0 and hover_tile.y >= y0 and hover_tile.x < x1 and hover_tile.y < y1 and curs != null:
		var htop := _tile_top(hover_tile.x, hover_tile.y)
		var hrect := Rect2(htop - Vector2(4.5, 4.0) * zoom, Vector2(33, 32) * zoom)
		if dog_input_mode == "SPELL":
			draw_texture_rect_region(curs, hrect, Rect2(3 * 33, 0, 33, 32))
		elif dog_attackable.has(hover_tile):
			draw_texture_rect_region(curs, hrect, Rect2(2 * 33, 0, 33, 32))
		elif dog_input_mode == "MOVE" and dog_reachable.has(hover_tile):
			draw_texture_rect_region(curs, hrect, Rect2(1 * 33, 0, 33, 32))

	# Speaker without a figure on the map (Tscharkas in the hut at (28,34) in the opening of level 1)
	if _spk_guest_tile.x >= 0:
		var gtop := _tile_top(_spk_guest_tile.x, _spk_guest_tile.y)
		Sprites.draw(self, _spk_guest_sprite, _figure_place(gtop), anim_frame)
		# With the yellow "Warten" badge of a leader.
		_draw_badge(gtop + Vector2(TILE - 7, TILE - 7) * zoom, 0, 11)

	for cell in _picture_cells:
		DosAssets.draw_part(self, _picture,
			Rect2(_tile_top(cell.x, cell.y) + _picture_offset * zoom, _picture_region.size * zoom), _picture_region)

	# Animated DOS map selector gliding to the speaking unit before dialogue (MOD 8:0x003A)
	if _spk_active:
		var u := _spk_t / maxf(0.01, _spk_dur)
		var ease_u := 1.0 - pow(1.0 - u, 3.0)
		var cur_wp := _spk_from.lerp(_spk_to, ease_u)
		var scr := cur_wp * zoom - cam + ORIGIN
		var srect := Rect2(scr - Vector2(16.5, 16.0) * zoom, Vector2(33.0, 32.0) * zoom)
		if curs != null:
			draw_texture_rect_region(curs, srect, Rect2(0, 0, 33, 32))


## False for the cells dimmed while a figure attacks or a range is shown.
func _is_lit(cell: Vector2i, attack_mode: bool, attacker_tile: Vector2i) -> bool:
	if attack_mode:
		return dog_attackable.has(cell) or cell == attacker_tile
	return range_tiles.is_empty() or range_tiles.has(cell)


## Figure with its badge (LISYMB.DAT: yellow own, blue neutral, red enemy): a leader's tactic or a squad's
## LE, and "E" left of it when the figure has acted.
func _draw_figure(ent: Dictionary, cell: Vector2i, entities: Dictionary, anim_frame: int, dim: bool) -> void:
	if dog_engine.state.is_fogged(cell.x, cell.y):
		return
	var top := _tile_top(cell.x, cell.y)
	if not Rect2(-TILE * zoom, -TILE * zoom, VIEW_W + TILE * zoom, VIEW_H + TILE * zoom).has_point(top):
		return
	var owner: Dictionary = entities.get(int(ent["owner_id"]), {}) if ent.has("owner_id") else ent
	if owner.is_empty():
		owner = dog_engine.state.get_owner_leader(ent)
	Sprites.draw(self, Sprites.figure(ent, owner), _figure_place(top), anim_frame, DIMMED if dim else Color.WHITE)
	var bank := clampi(int(owner.get("faction", 2)), 0, 2)
	var slot := clampi(int(ent["le"]), 0, 9)
	if str(ent["kind"]) == "lead":
		slot = 11 + clampi(int(ent.get("tactic", 0)), 0, 2)
	_draw_badge(top + Vector2(TILE - 7, TILE - 7) * zoom, bank, slot)
	if int(ent.get("acted", 0)) != 0:
		_draw_badge(top + Vector2(TILE - 13, TILE - 7) * zoom, bank, 10)


## Where a figure is drawn in the cell at `top`.
func _figure_place(top: Vector2) -> Rect2:
	return Rect2(top + Vector2((TILE - 16) / 2.0, 2) * zoom, Vector2(16, 16) * zoom)


func _draw_badge(pos: Vector2, bank: int, slot: int) -> void:
	draw_texture_rect_region(DosAssets.get_ui("lisymb"), Rect2(pos, Vector2(6, 6) * zoom), Rect2(slot * 6, bank * 6, 6, 6))


## The cells commanded by the leader under the cursor: a faint tint with a thin outline.
func _draw_command_radius() -> void:
	var color: Color = COMMAND_COLORS[clampi(command_faction, 0, 2)]
	var size_px := Vector2(TILE, TILE) * zoom
	for cell: Vector2i in command_tiles:
		if not _in_bounds(cell.x, cell.y):
			continue
		var box := Rect2(_tile_top(cell.x, cell.y), size_px)
		draw_rect(box, Color(color, 0.10))
		for side in [[Vector2i.UP, box.position, Vector2(size_px.x, zoom)], [Vector2i.LEFT, box.position, Vector2(zoom, size_px.y)],
				[Vector2i.DOWN, box.position + Vector2(0, size_px.y - zoom), Vector2(size_px.x, zoom)],
				[Vector2i.RIGHT, box.position + Vector2(size_px.x - zoom, 0), Vector2(zoom, size_px.y)]]:
			if not command_tiles.has(cell + side[0]):
				draw_rect(Rect2(side[1], side[2]), Color(color, 0.55))


func _gui_input(event: InputEvent) -> void:
	if dog_engine == null:
		return
	if event is InputEventMouseMotion:
		var ht := _screen_to_tile(event.position)
		if ht != hover_tile:
			hover_tile = ht
			queue_redraw()
		return
	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				_zoom_at(event.position, 1.25)
				accept_event()
			MOUSE_BUTTON_WHEEL_DOWN:
				_zoom_at(event.position, 0.8)
				accept_event()
			MOUSE_BUTTON_MIDDLE:
				var t := _screen_to_tile(event.position)
				if _in_bounds(t.x, t.y):
					center_on(Vector2(t.x + 0.5, t.y + 0.5) * TILE)
					accept_event()
			MOUSE_BUTTON_LEFT:
				var idx := _screen_to_tile(event.position)
				if _in_bounds(idx.x, idx.y):
					accept_event()
					tile_left.emit(idx.x, idx.y)
			MOUSE_BUTTON_RIGHT:
				var idx2 := _screen_to_tile(event.position)
				if _in_bounds(idx2.x, idx2.y):
					accept_event()
					tile_right.emit(idx2.x, idx2.y)


func _zoom_at(screen_pos: Vector2, factor: float) -> void:
	var old := zoom
	zoom = clampf(zoom * factor, ZOOM_MIN, ZOOM_MAX)
	if is_equal_approx(zoom, old):
		return
	var wp := (screen_pos + cam - ORIGIN) / old
	cam = wp * zoom + ORIGIN - screen_pos
	_clamp_cam()
	queue_redraw()


func zoom_center(factor: float) -> void:
	_zoom_at(Vector2(VIEW_W, VIEW_H) * 0.5, factor)


func pan_by(delta_screen: Vector2) -> void:
	cam += delta_screen
	_clamp_cam()
	queue_redraw()


func pan_step() -> float:
	return TILE * zoom * 2.0


func screen_pos_of(tx: int, ty: int) -> Vector2:
	return _tile_top(tx, ty) + Vector2(TILE, TILE) * zoom * 0.5
