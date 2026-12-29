## Save-game files in the "dog_save_v4" format:
##   {"format": "dog_save_v4", "label", "time", "campaign_id",
##    "number" (own campaigns): place of the mission in the campaign,
##    "state": DogEngine.save_state()}   (holds the party bag, state.party_bag)
## "dog_save_v3" files (party bag at the top level) still load: upgrade() moves the bag into the state.
## Player slots: <dir>/dog_save_<1..20>.json (the original has 4). Chapter saves (written when a mission is
## prepared, loaded from "Kapitel laden"): <dir>/dog_kap_<campaign>_<NN>.json.
## A save to take to another computer is the same dictionary in the binary form of SaveCodec.gd.
extends RefCounted

const SaveCodec := preload("res://src/app/SaveCodec.gd")
const Campaign := preload("res://src/app/Campaign.gd")

const FORMAT := "dog_save_v4"
const FORMAT_V3 := "dog_save_v3"
const SLOT_COUNT := 20

var dir := "user://"


func slot_path(slot_idx: int) -> String:
	return dir.path_join("dog_save_%d.json" % (clampi(slot_idx, 0, SLOT_COUNT - 1) + 1))


func level_path(campaign_id: String, level: int) -> String:
	return dir.path_join("dog_kap_%s_%02d.json" % [campaign_id, level])


## This file exists as soon as the campaign has been won once.
func won_path(campaign_id: String) -> String:
	return dir.path_join("dog_kap_%s_won" % campaign_id)


func note_won(campaign_id: String) -> void:
	var f := FileAccess.open(won_path(campaign_id), FileAccess.WRITE)
	if f != null:
		f.store_8(1)


## Save dictionary for the engine's current state.
static func build(eng: DogEngine, campaign: Campaign, label: String) -> Dictionary:
	var save := {
		"format": FORMAT,
		"label": label,
		"time": Time.get_datetime_string_from_system(),
		"campaign_id": campaign.id,
		"state": eng.save_state(),
	}
	if not campaign.is_original():
		save["number"] = campaign.number_of(eng.state.campaign_level())
	return save


## "" when `parsed` is a usable save, else the reason it is rejected.
static func validate(parsed: Variant) -> String:
	if typeof(parsed) != TYPE_DICTIONARY:
		return "corrupt save file"
	var d: Dictionary = parsed
	var fmt := str(d.get("format", ""))
	if fmt != FORMAT and fmt != FORMAT_V3:
		return "unsupported save format '%s' (expected %s)" % [fmt, FORMAT]
	if typeof(d.get("state", null)) != TYPE_DICTIONARY:
		return "save has no game state"
	var st: Dictionary = d["state"]
	if not st.has("level") or typeof(st.get("entities", null)) != TYPE_DICTIONARY:
		return "save state is incomplete"
	return ""


## {"ok": true, "data": Dictionary} or {"ok": false, "error": String}, with "missing" when there is no file.
static func read_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "missing": true, "error": "no save at %s" % path}
	return read_bytes(FileAccess.get_file_as_bytes(path))


## Like read_file, for the content of a save file: JSON or the binary form.
static func read_bytes(bytes: PackedByteArray) -> Dictionary:
	var parsed: Variant = null
	if SaveCodec.is_encoded(bytes):
		parsed = SaveCodec.decode(bytes)
	else:
		var json := JSON.new()
		if json.parse(bytes.get_string_from_utf8()) != OK:
			return {"ok": false, "error": "corrupt save file (%s)" % json.get_error_message()}
		parsed = json.data
	var err := validate(parsed)
	if not err.is_empty():
		return {"ok": false, "error": err}
	return {"ok": true, "data": upgrade(parsed)}


static func write_file(path: String, data: Dictionary) -> bool:
	var base := path.get_base_dir()
	if not base.is_empty() and not DirAccess.dir_exists_absolute(base):
		DirAccess.make_dir_recursive_absolute(base)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_warning("SaveGames: cannot write %s (%s)" % [path, error_string(FileAccess.get_open_error())])
		return false
	f.store_string(JSON.stringify(data, "\t"))
	f.close()
	return true


## A validated save in the current format: the party bag of a dog_save_v3 save moves into the state.
static func upgrade(d: Dictionary) -> Dictionary:
	if str(d.get("format", "")) != FORMAT_V3:
		return d
	var out := d.duplicate(true)
	out["format"] = FORMAT
	var raw: Variant = out.get("party_bag", [])
	out.erase("party_bag")
	var st: Dictionary = out["state"]
	if not st.has("party_bag"):
		st["party_bag"] = (raw as Array).map(func(v: Variant) -> int: return int(v)) if raw is Array else []
	return out


## Number of the mission shown for a save file (0 when empty or unusable).
static func level_of(path: String) -> int:
	var r := read_file(path)
	if not bool(r.get("ok", false)):
		return 0
	return int(r["data"].get("number", r["data"]["state"].get("level", 0)))
