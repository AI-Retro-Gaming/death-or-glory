## Own pictures of the campaign being played ("pictures" in its file): they stand in the place of the
## original's, or add new ones behind them. DosAssets asks here first, so all that draws cuts its pictures out of the
## sheets as before. In the modern look (GraphicsMode.gd) the `modern` ones count, four times as fine: whole pictures
## pretend to have the size of the pixel one, parts of a sheet are textures of their own (fine()).
## The original's pictures have finer ones as well: files of assets/modern under the same ids, some of them finer still;
## those of the leaders leave out the thrown weapon.
extends RefCounted

const GraphicsMode := preload("res://src/ui/GraphicsMode.gd")

const SIZES := {
	"tile": Vector2i(24, 24), "figure": Vector2i(32, 16), "fallen": Vector2i(16, 7), "portrait": Vector2i(64, 63), "item": Vector2i(16, 16),
	"spell": Vector2i(105, 16), "screen": Vector2i(320, 240), "battle": Vector2i(256, 79), "ground": Vector2i(128, 80),
}
## The parts of the windows that can be replaced ("window/NAME"): files of assets/dos/ui, "battle_" + NAME of assets/dos/battle.
const WINDOWS := {
	"menue_hud": Vector2i(320, 48), "menu_scroll": Vector2i(210, 97), "menu_bullet": Vector2i(9, 9), "menu_cursor": Vector2i(22, 20),
	"door_icon": Vector2i(16, 16), "lmap_frame": Vector2i(148, 160), "lisymb": Vector2i(90, 18), "befoer": Vector2i(64, 64),
	"schatz": Vector2i(64, 64), "savloa0": Vector2i(64, 63), "savloa1": Vector2i(64, 63), "savloa2": Vector2i(64, 63),
	"savloa3": Vector2i(64, 63), "ending_sword": Vector2i(18, 88), "ending_stone": Vector2i(71, 37), "ending_sparks": Vector2i(1280, 100),
	"battle_frame": Vector2i(320, 200), "battle_digits": Vector2i(168, 15),
}
## Screens and parts of windows with writing can have a second picture for the English mode, under their name with this.
const ENGLISH := "_en"
## The figures of leaders carry the four pictures of a thrown weapon as well.
const LEADER_SIZE := Vector2i(96, 16)
const MODERN_SCALE := 4
const SHIPPED := "res://assets/modern/"
## Kinds that are a part of a sheet; the others are files of their own.
const PARTS := ["tile", "figure", "fallen", "item", "spell"]
const BYTE := "(0|[1-9][0-9]?|1[0-9][0-9]|2[0-4][0-9]|25[0-5])"
const NUMBER := "(0|[1-9][0-9]?)"
const NAME := "[a-z0-9_-]{1,40}"
const ID := "^(tile/([1-9]|1[0-9]|20)/%s|(figure|fallen)/(ol|el|oa|ea)/%s|portrait/%s|item/(?!0)%s|spell/%s|screen/%s|battle/%s|ground/%s|window/[a-z0-9_]+)$" \
	% [BYTE, BYTE, NAME, BYTE, NUMBER, NAME, NUMBER, BYTE]
## Pictures of a tile set; behind them its sheet has darkened copies.
const TILES := 100

static var _pictures: Dictionary = {}
## File below assets/ -> ids of what is drawn into it.
static var _parts: Dictionary = {}
## File below assets/ -> place of a part, counted in parts -> id of a `modern` one.
static var _fine: Dictionary = {}
static var _textures: Dictionary = {}
## Ids of the finer pictures of the original.
static var _shipped: Dictionary = _find_shipped("")


## Takes the pictures of a campaign, with {} those of the original.
static func use(campaign: Dictionary) -> void:
	_pictures = campaign.get("pictures", {})
	_parts = {}
	_fine = {}
	_textures = {}
	for id: String in _pictures.keys() + _shipped.keys():
		if id.get_slice("/", 0) in PARTS and _is_fine(id):
			_fine.get_or_add(_file(id), {})[_corner(id) / size_of(id)] = id
	for id: String in _pictures:
		var names := id.split("/")
		if not _pictures[id].has("pixel"):
			continue
		_parts.get_or_add(_file(id), []).append(id)
		if names[0] == "figure" and not _pictures.get("fallen/%s/%s" % [names[1], names[2]], {}).has("pixel"):
			_parts.get_or_add(_file("fallen/%s/%s" % [names[1], names[2]]), []).append(id)


## Whether the campaign brings a picture of its own, for either language.
static func is_own(id: String) -> bool:
	return _pictures.has(id) or _pictures.has(id + ENGLISH)


## A file below assets/ with the own pictures in it; null when the campaign has none for it.
static func texture(file: String) -> Texture2D:
	if GraphicsMode.is_modern():
		var id := _whole(file)
		if _is_fine(id):
			return _modern(id)
	if not _parts.has(file):
		return null
	if not _textures.has(file):
		_textures[file] = ImageTexture.create_from_image(_composed(file))
	return _textures[file]


## In the modern look, the finer picture of a part of a sheet: [texture, the same part in it], [] if there is none.
static func fine(file: String, part: Rect2) -> Array:
	if not GraphicsMode.is_modern() or not _fine.has(file):
		return []
	for place: Vector2i in [Vector2i(part.position / part.size), Vector2i(0, int(part.position.y / part.size.y))]:
		var id: String = _fine[file].get(place, "")
		if not id.is_empty() and Rect2(_corner(id), _modern(id).get_size()).encloses(part):
			return [_modern(id), Rect2(part.position - Vector2(_corner(id)), part.size)]
	return []


## Whether there is a finer picture: of the campaign, or of the original where the campaign has put nothing in its
## place.
static func _is_fine(id: String) -> bool:
	if _pictures.has(id):
		return _pictures[id].has("modern")
	return _shipped.has(id)


static func _find_shipped(folder: String) -> Dictionary:
	var found := {}
	for name in ResourceLoader.list_directory(SHIPPED + folder):
		if name.ends_with("/"):
			found.merge(_find_shipped(folder + name))
		else:
			found[folder + name.get_basename()] = true
	return found


static func _modern(id: String) -> Texture2D:
	var key := id + "/modern"
	if not _textures.has(key):
		var image := _image(id, "modern")
		_textures[key] = ImageTexture.create_from_image(image)
		_textures[key].set_size_override(image.get_size() * size_of(id).y / image.get_height())
	return _textures[key]


## Place of a tile's picture in the sheet of its set.
static func tile_place(tile_set: int, tile: int) -> int:
	var id := "tile/%d/%d" % [tile_set, tile]
	return tile if _pictures.get(id, {}).has("pixel") or GraphicsMode.is_modern() and _is_fine(id) else tile % TILES


static func _file(id: String) -> String:
	var names := id.split("/")
	match names[0]:
		"tile":
			return "tiles/mappic%s.png" % names[1]
		"figure":
			return "dos/sprites/%s_sprites.png" % names[1]
		"fallen":
			return "dos/sprites/%s_fallen.png" % names[1]
		"portrait":
			return "dos/portraits/%s.png" % names[1]
		"item":
			return "dos/ui/items_icons.png"
		"spell":
			return "dos/ui/spells.png"
		"screen":
			return "dos/screens/%s.png" % names[1]
		"window":
			return "dos/battle/%s.png" % names[1].trim_prefix("battle_") if names[1].begins_with("battle_") else "dos/ui/%s.png" % names[1]
		"battle":
			return "dos/battle/fgthg%s.png" % names[1]
	return "dos/battle/fgt%s.png" % names[1]


## The id of the picture that is a file of its own, "" for sheets.
static func _whole(file: String) -> String:
	var name := file.get_file().get_basename()
	match file.get_base_dir():
		"dos/portraits":
			return "portrait/" + name
		"dos/screens":
			return "screen/" + name
		"dos/ui":
			return "window/" + name
		"dos/battle":
			if name.begins_with("fgt"):
				return "battle/" + name.trim_prefix("fgthg") if name.begins_with("fgthg") else "ground/" + name.trim_prefix("fgt")
			return "window/battle_" + name
	return ""


## Where a part stands in its sheet.
static func _corner(id: String) -> Vector2i:
	var names := id.split("/")
	var number := int(names[-1])
	match names[0]:
		"tile":
			return Vector2i(number % 10, number / 10) * 24
		"item":
			return Vector2i((number - 1) * 16, 0)
	return Vector2i(0, number * SIZES[names[0]].y)


static func _composed(file: String) -> Image:
	var path := "res://assets/" + file
	var original: Image = null
	if ResourceLoader.exists(path):
		original = (load(path) as Texture2D).get_image()
		original.convert(Image.FORMAT_RGBA8)
	var sheet := original
	for id: String in _parts[file]:
		if _file(id) != file:
			sheet = _with_fallen(sheet, original, id)
		elif id.get_slice("/", 0) in PARTS:
			sheet = _with(sheet, _image(id), _corner(id))
		else:
			sheet = _image(id)
	return sheet


## The figure lies on the ground like the original one it is made after ("like").
static func _with_fallen(sheet: Image, original: Image, figure: String) -> Image:
	var size: Vector2i = SIZES["fallen"]
	var corner := Vector2i(0, int(figure.get_slice("/", 2)) * size.y)
	var like := Rect2i(Vector2i(0, int(_pictures[figure].get("like", -1)) * size.y), size)
	if Rect2i(Vector2i.ZERO, original.get_size()).encloses(like):
		return _with(sheet, original.get_region(like), corner)
	# A new one without it: nothing is shown.
	return sheet if corner.y < sheet.get_height() else _with(sheet, Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8), corner)


static func _image(id: String, look: String = "pixel") -> Image:
	var image := Image.new()
	if _pictures.has(id):
		_load(image, Marshalls.base64_to_raw(_pictures[id][look]))
	else:
		image = (load("%s%s.webp" % [SHIPPED, id]) as Texture2D).get_image()
	image.convert(Image.FORMAT_RGBA8)
	return image


## PNG, and for `modern` pictures WebP.
static func _load(image: Image, bytes: PackedByteArray) -> Error:
	return image.load_webp_from_buffer(bytes) if _is_webp(bytes) else image.load_png_from_buffer(bytes)


## A sheet with a part in its place; it grows for new ones.
static func _with(sheet: Image, part: Image, corner: Vector2i) -> Image:
	var end := corner + part.get_size()
	var out := Image.create_empty(maxi(sheet.get_width(), end.x), maxi(sheet.get_height(), end.y), false, Image.FORMAT_RGBA8)
	out.blit_rect(sheet, Rect2i(Vector2i.ZERO, sheet.get_size()), Vector2i.ZERO)
	out.blit_rect(part, Rect2i(Vector2i.ZERO, part.get_size()), corner)
	return out


# --------------------------------------------------------------------- checking

## What is wrong with the pictures of a file: ["id" | "missing" | "damaged" | "size", the picture, its size], [] when
## nothing is.
static func fault(pictures: Dictionary) -> Array:
	var ids := RegEx.create_from_string(ID)
	for id: String in pictures:
		if ids.search(id) == null or id.begins_with("window/") and not WINDOWS.has(_window(id)):
			return ["id", id, Vector2i.ZERO]
		var picture: Dictionary = pictures[id]
		if not picture.has("pixel") and not picture.has("modern"):
			return ["missing", id, Vector2i.ZERO]
		for mode in ["pixel", "modern"]:
			if not picture.has(mode):
				continue
			var bytes := Marshalls.base64_to_raw(picture[mode])
			var size := size_of(id) * (MODERN_SCALE if mode == "modern" else 1)
			var given := _webp_size(bytes) if mode == "modern" and _is_webp(bytes) else _png_size(bytes)
			if given != Vector2i.ZERO and given != size:
				return ["size", "%s / %s" % [id, mode], size]
			var image := Image.new()
			if given == Vector2i.ZERO or _load(image, bytes) != OK or image.get_size() != size:
				return ["damaged", "%s / %s" % [id, mode], size]
	return []


static func _window(id: String) -> String:
	return id.trim_prefix("window/").trim_suffix(ENGLISH)


static func size_of(id: String) -> Vector2i:
	if id.begins_with("window/"):
		return WINDOWS[_window(id)]
	return LEADER_SIZE if id.begins_with("figure/el/") else SIZES[id.get_slice("/", 0)]


## The size a PNG names in its head, so that a huge one is not unpacked; zero if the bytes are none.
static func _png_size(bytes: PackedByteArray) -> Vector2i:
	if bytes.size() < 33 or bytes.slice(0, 8) != PackedByteArray([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]):
		return Vector2i.ZERO
	var head := StreamPeerBuffer.new()
	head.data_array = bytes.slice(16, 24)
	head.big_endian = true
	return Vector2i(head.get_32(), head.get_32())


static func _is_webp(bytes: PackedByteArray) -> bool:
	return bytes.size() > 30 and bytes.slice(0, 4).get_string_from_ascii() == "RIFF" and bytes.slice(8, 12).get_string_from_ascii() == "WEBP"


## The same for the three forms of a WebP: simple, lossless and extended.
static func _webp_size(bytes: PackedByteArray) -> Vector2i:
	match bytes.slice(12, 16).get_string_from_ascii():
		"VP8 ":
			return Vector2i(bytes.decode_u16(26) & 0x3FFF, bytes.decode_u16(28) & 0x3FFF)
		"VP8L":
			var both := bytes.decode_u32(21)
			return Vector2i((both & 0x3FFF) + 1, ((both >> 14) & 0x3FFF) + 1)
		"VP8X":
			return Vector2i((bytes.decode_u32(24) & 0xFFFFFF) + 1, (bytes.decode_u32(26) >> 8) + 1)
	return Vector2i.ZERO
