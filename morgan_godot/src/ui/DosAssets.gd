class_name DosAssets
extends RefCounted

const OwnPictures := preload("res://src/ui/OwnPictures.gd")

## Central loader for the pictures of the original (assets/dos). In English the pictures in assets/en take
## the place of those with German writing (same names). Those of the campaign
## being played (OwnPictures.gd) come before both.

static var _tex_cache: Dictionary = {}


static func get_tex(rel_path: String) -> Texture2D:
	var own: Texture2D = OwnPictures.texture("dos/%s%s.png" % [rel_path.trim_suffix(".png"), OwnPictures.ENGLISH]) if Loc.is_english() else null
	if own == null:
		own = OwnPictures.texture("dos/" + rel_path)
	if own != null:
		return own
	var tex: Texture2D = _load_tex("res://assets/en/" + rel_path) if Loc.is_english() else null
	return tex if tex != null else _load_tex("res://assets/dos/" + rel_path)


static func _load_tex(full: String) -> Texture2D:
	if _tex_cache.has(full):
		return _tex_cache[full]
	var tex: Texture2D = null
	if ResourceLoader.exists(full):
		tex = load(full) as Texture2D
	if tex == null:
		var abs_p := ProjectSettings.globalize_path(full)
		if FileAccess.file_exists(abs_p):
			var img := Image.load_from_file(abs_p)
			if img != null and not img.is_empty():
				tex = ImageTexture.create_from_image(img)
	_tex_cache[full] = tex
	return tex


## The tile pictures of a set, with those of the campaign.
static func get_tiles(tile_set: int) -> Texture2D:
	var own := OwnPictures.texture("tiles/mappic%d.png" % tile_set)
	if own != null:
		return own
	var tex := _load_tex("res://assets/tiles/mappic%d.png" % tile_set)
	return tex if tex != null else _load_tex("res://assets/tiles/mappic1.png")


## Draws a part of a sheet (`file` below assets/), in the modern look the finer picture the campaign has for it.
## Nothing where the sheet has no such part.
static func draw_part(ci: CanvasItem, file: String, dst: Rect2, part: Rect2, mod: Color = Color.WHITE) -> void:
	var fine := OwnPictures.fine(file, part)
	if not fine.is_empty():
		ci.draw_texture_rect_region(fine[0], dst, fine[1], mod)
		return
	var sheet := get_tiles(file.trim_prefix("tiles/mappic").to_int()) if file.begins_with("tiles/") else get_tex(file.trim_prefix("dos/"))
	if Rect2(Vector2.ZERO, sheet.get_size()).encloses(part):
		ci.draw_texture_rect_region(sheet, dst, part, mod)


static func get_screen(name_no_ext: String) -> Texture2D:
	return get_tex("screens/" + name_no_ext.to_lower() + ".png")


static func get_ui(name_no_ext: String) -> Texture2D:
	return get_tex("ui/" + name_no_ext.to_lower() + ".png")


## Portrait by the name of its file.
static func get_portrait(portrait: String) -> Texture2D:
	return get_tex("portraits/" + portrait + ".png")


static func get_sprite_sheet(sheet_name: String) -> Texture2D:
	return get_tex("sprites/" + sheet_name + ".png")


static func get_battle(name_no_ext: String) -> Texture2D:
	return get_tex("battle/" + name_no_ext + ".png")


static func get_battle_bg(idx: int) -> Texture2D:
	return _numbered("battle/fgthg%d.png", idx, 4)


static func get_battle_fg(idx: int) -> Texture2D:
	return _numbered("battle/fgt%d.png", idx, 60)


## Picture `idx`, which can be an own one; the last of the original's when there is none.
static func _numbered(rel_path: String, idx: int, last: int) -> Texture2D:
	var tex := get_tex(rel_path % idx)
	return tex if tex != null else get_tex(rel_path % clampi(idx, 0, last))
