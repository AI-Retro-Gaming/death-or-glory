class_name DosFont
extends RefCounted

## Pixel-perfect renderer for the original 1994 DOS GOTHIC1.FON bitmap font, used by Lettering.gd. The font holds three
## alphabets (Lettering.Face): the gothic one, small plain capitals and large capitals. Its letters have four tones,
## coloured by the ink (MOD 31:0x1B74).

const StoryText := preload("res://src/core/StoryText.gd")

const SPACE_W := 8.0

static var _atlases: Dictionary = {}  # ink -> Texture2D
static var _glyphs: Dictionary = {}
static var _loaded: bool = false

## The font has no apostrophe and the original leaves it out; the English texts and own campaigns show a raised comma.
const APOSTROPHE := 39
const COMMA := 44
## Letters of the small and the large capitals are this + their place in the font.
const CODE_BASE := 0xE000
## The large capitals have no other umlaut than Ö: Ä and Ü are A and U with its dots, at this + the place of the letter.
const DOTTED_BASE := 0xE100
const LARGE_O_UMLAUT := 182
const DOTS_H := 2.0
const SMALL_UMLAUTS := {"Ü": 221, "Ä": 222, "ß": 223, "Ö": 224, "?": 226, "-": 238}

const UNICODE_TO_CP850 := {
	0x00FC: 129, # ü
	0x00E9: 130, # é
	0x00E4: 132, # ä
	0x00F6: 148, # ö
	0x00C4: 222, # Ä
	0x00D6: 224, # Ö
	0x00DC: 221, # Ü
	0x00DF: 225, # ß
	0x2013: 45,  # – -> -
	0x2014: 45,  # — -> -
	0x3B: 44,    # ; -> ,
	0x201E: 34,  # „ -> "
	0x201C: 34,  # “ -> "
	0x201D: 34,  # ” -> "
	0x2018: 39,  # ‘ -> '
	0x2019: 39,  # ’ -> '
}


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	for ink: String in ["red", "blue", "ending", "ink"]:
		_atlases[ink] = DosAssets.get_tex("font/gothic1_%s.png" % ink)
	var jp := "res://assets/dos/font/gothic1.json"
	if FileAccess.file_exists(jp):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(jp))
		if parsed is Dictionary:
			_glyphs = parsed.get("glyphs", {})


static func _char_to_cp850(ch: String) -> int:
	if ch.is_empty():
		return 32
	var cp := ch.unicode_at(0)
	if cp >= CODE_BASE and cp < DOTTED_BASE + 256:
		return (cp - CODE_BASE) % 256
	if UNICODE_TO_CP850.has(cp):
		return UNICODE_TO_CP850[cp]
	if cp < 256:
		return cp
	return 63


## The text as the places its letters have in the alphabet of a face.
static func _in_face(text: String, face: int) -> String:
	return [text, _small(text), _large(text)][face]


## The text in the small plain capitals of the disk menu (MOD 09:0x034E).
static func _small(text: String) -> String:
	var out := ""
	for ch in text.to_upper():
		var cp := ch.unicode_at(0)
		if SMALL_UMLAUTS.has(ch):
			out += char(CODE_BASE + int(SMALL_UMLAUTS[ch]))
		elif cp >= 48 and cp <= 57:
			out += char(CODE_BASE + cp + 180)
		elif cp >= 65 and cp <= 90:
			out += char(CODE_BASE + cp + 130)
		else:
			out += ch
	return out


## The text in the large capitals of the chapter titles (MOD 09:0x0576).
static func _large(text: String) -> String:
	var out := ""
	for ch in text.to_upper():
		var cp := ch.unicode_at(0)
		if ch == "\"":
			out += char(CODE_BASE + 181)
		elif ch == "Ö":
			out += char(CODE_BASE + LARGE_O_UMLAUT)
		elif ch in ["Ä", "Ü"]:
			out += char(DOTTED_BASE + ("A" if ch == "Ä" else "U").unicode_at(0) + 90)
		elif cp >= 65 and cp <= 90:
			out += char(CODE_BASE + cp + 90)
		else:
			out += ch
	return out


## The alphabet of large capitals has every letter of the text: no digits.
static func is_large(text: String) -> bool:
	for ch in text.to_upper():
		if not ch in "ABCDEFGHIJKLMNOPQRSTUVWXYZÄÖÜ\" .,-!":
			return false
	return true


## Width of a text in original pixels.
static func width(text: String, face := 0) -> float:
	_ensure_loaded()
	text = _in_face(text, face)
	var w := 0.0
	for i in range(text.length()):
		w += _advance(_char_to_cp850(text.substr(i, 1)))
	return w


static func _shows_apostrophe() -> bool:
	return Loc.is_english() or not StoryText.campaign.is_empty()


static func _advance(code: int) -> float:
	var g: Variant = _glyphs.get(str(code), null)
	if code == 32:
		return SPACE_W
	if code == APOSTROPHE and _shows_apostrophe():
		return _advance(COMMA)
	return float(g["w"]) if g is Dictionary else 0.0


static func draw_text(ci: CanvasItem, text: String, pos: Vector2, ink: String, scale: float, face := 0) -> void:
	_ensure_loaded()
	text = _in_face(text, face)
	var atlas: Texture2D = _atlases.get(ink, null)
	if atlas == null:
		return
	var cx := pos.x
	for i in range(text.length()):
		var code := _char_to_cp850(text.substr(i, 1))
		var raised := code == APOSTROPHE and _shows_apostrophe()
		var g: Variant = _glyphs.get(str(COMMA if raised else code), null)
		if g is Dictionary and code != 32:
			var src := Rect2(float(g["x"]), float(g["y"]), float(g["w"]), float(g["h"]))
			var y := pos.y - (5.0 * scale if raised else 0.0)
			ci.draw_texture_rect_region(atlas, Rect2(Vector2(cx, y), src.size * scale), src)
			if text.unicode_at(i) >= DOTTED_BASE and text.unicode_at(i) < DOTTED_BASE + 256:
				var o: Dictionary = _glyphs[str(LARGE_O_UMLAUT)]
				var dots := Rect2(float(o["x"]), float(o["y"]), float(o["w"]), DOTS_H)
				ci.draw_texture_rect_region(atlas, Rect2(cx, y - 3.0 * scale, dots.size.x * scale, DOTS_H * scale), dots)
		cx += _advance(code) * scale
