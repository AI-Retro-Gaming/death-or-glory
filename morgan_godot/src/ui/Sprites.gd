## Sprite-sheet rows of the figures. Each figure carries its row (MOD 19): a hero's class id - 100 in
## ol_sprites.png, any other leader's in el_sprites.png; the squad type of a hero's units in
## oa_sprites.png, of other units in ea_sprites.png.
extends RefCounted

## First portrait id; the rows of both leader sheets start with it.
const FIRST_PORTRAIT := 100
## The heroes with their own sheets.
const DogEntities := preload("res://src/dog/DogEntities.gd")
const HERO_IDS := DogEntities.OWN_FIGURES
## Arrows and magic of a squad (MOD 02:0x04CC).
const MAGIC := {"sheet": "el_sprites", "row": 4, "column": 2}


static func leader_row(lead: Dictionary) -> int:
	return maxi(0, int(lead.get("portrait_id", FIRST_PORTRAIT)) - FIRST_PORTRAIT)


## {"sheet": first part of the sheet names, "row": int} of a leader or of a unit of `owner`.
static func figure(ent: Dictionary, owner: Dictionary) -> Dictionary:
	var hero: bool = HERO_IDS.has(int(owner.get("id", -1)))
	if str(ent.get("kind", "")) == "lead":
		return {"sheet": "ol" if hero else "el", "row": leader_row(ent)}
	return {"sheet": "oa" if hero else "ea", "row": int(owner.get("combat_archetype", 0))}


## The picture of a figure as the 3D view and the sounds name it, "" for none.
static func look(sprite: Dictionary) -> String:
	return "" if sprite.is_empty() else "%s%d" % [sprite["sheet"], sprite["row"]]


## Pictures of the weapon a leader throws: the six heroes have their own, the others throw
## Raven's (MOD 02:0x0288), any other leader's follow his walking pictures.
static func weapon(lead: Dictionary) -> Dictionary:
	var id: int = int(lead["id"])
	if HERO_IDS.has(id) or id in [60, 70]:
		var row: int = HERO_IDS.find(id)
		return {"sheet": "hero_weapons", "row": row if row > 0 and row < DogEntities.OWN_WEAPONS else 0, "column": 0}
	return {"sheet": "el_sprites", "row": leader_row(lead), "column": 2}


## Draws the 16x16 picture `frame` (0, 1 = walking) of a figure into dst.
static func draw(ci: CanvasItem, fig: Dictionary, dst: Rect2, frame: int = 0, mod: Color = Color.WHITE, mirrored: bool = false) -> void:
	_draw_cell(ci, "%s_sprites" % fig["sheet"], dst, Rect2(frame * 16, int(fig["row"]) * 16, 16, 16), mod, mirrored)


## Draws the 16x7 picture of a figure that lies on the ground.
static func draw_fallen(ci: CanvasItem, fig: Dictionary, dst: Rect2, mirrored: bool = false) -> void:
	_draw_cell(ci, "%s_fallen" % fig["sheet"], dst, Rect2(0, int(fig["row"]) * 7, 16, 7), Color.WHITE, mirrored)


## Draws picture `frame` (0..3) of a thrown weapon (`weapon`, MAGIC).
static func draw_weapon(ci: CanvasItem, pictures: Dictionary, dst: Rect2, frame: int) -> void:
	_draw_cell(ci, str(pictures["sheet"]), dst, Rect2((int(pictures["column"]) + frame) * 16, int(pictures["row"]) * 16, 16, 16))


static func _draw_cell(ci: CanvasItem, sheet: String, dst: Rect2, cell: Rect2, mod: Color = Color.WHITE, mirrored: bool = false) -> void:
	if mirrored:
		dst.size.x = -dst.size.x
	DosAssets.draw_part(ci, "dos/sprites/%s.png" % sheet, dst, cell, mod)
