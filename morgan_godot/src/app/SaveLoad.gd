## Save slots, chapter saves ("Kapitel laden") and loading, all in the
## save format of SaveGames.gd. A load replaces the whole engine state,
## and resets the map's input mode.
extends "res://src/app/AppPart.gd"

const Campaign := preload("res://src/app/Campaign.gd")
const SaveGames := preload("res://src/app/SaveGames.gd")
const SaveCodec := preload("res://src/app/SaveCodec.gd")
const FileTransfer := preload("res://src/app/FileTransfer.gd")
const CampaignLibrary := preload("res://src/app/CampaignLibrary.gd")
const CampaignCodec := preload("res://src/app/CampaignCodec.gd")

var files := FileTransfer.new()

const NO_BATTLE := ["Speichern nur während einer Schlacht", "Saving is only possible during a battle"]

var _leave_after_save := false


func open_save_extras(initial_focus: int = 0, submode: String = "") -> void:
	_leave_after_save = false
	overlays.open_save_extras(audio.music_enabled, session.confirm_enabled, slot_levels(), chapter_rows(),
		FileTransfer.available(), initial_focus, submode)


## The list of the slots to save in; with `leave` the title follows the save.
func open_save_list(leave: bool = false) -> void:
	open_save_extras(2, "SAVE")
	_leave_after_save = leave


## A slot of the list was chosen.
func save_chosen(slot_idx: int) -> void:
	if bool(save_slot(slot_idx)["ok"]) and _leave_after_save:
		main.flow.show_title()


## The level saved in each player slot (0 = empty or unusable).
func slot_levels() -> Array:
	return range(SaveGames.SLOT_COUNT).map(func(i: int) -> int: return SaveGames.level_of(session.saves.slot_path(i)))


## One row per campaign level after the first; rows without a chapter save are disabled (level 0).
func chapter_rows() -> Array:
	var out: Array = []
	for lv in session.campaign.level_ids.slice(1):
		var has_file := FileAccess.file_exists(session.saves.level_path(session.campaign.id, int(lv)))
		out.append({
			"code": "KP%02d" % session.campaign.number_of(lv),
			"label": "OK" if has_file else ("EMPTY" if is_english() else "LEER"),
			"level": int(lv) if has_file else 0,
		})
	return out


func save_slot(slot_idx: int) -> Dictionary:
	if session.flow_state != Session.FLOW_PLAY:
		var msg: String = NO_BATTLE[1 if is_english() else 0]
		session.message = msg
		return {"ok": false, "error": msg}
	var path: String = session.saves.slot_path(slot_idx)
	var data := SaveGames.build(eng, session.campaign, "SPIEL%d" % (slot_idx + 1))
	if not SaveGames.write_file(path, data):
		session.message = "Cannot write %s" % path
		return {"ok": false, "error": session.message}
	session.message = "Saved slot %d" % (slot_idx + 1) if is_english() else "Spielstand %d gespeichert" % (slot_idx + 1)
	if overlays.is_open() and overlays.mode == "save_extras":
		overlays.update_save_extras_slots(slot_levels())
	if session.flow_state == Session.FLOW_PLAY:
		hud.message(session.message)
	return {"ok": true, "slot": slot_idx, "path": path, "level": eng.state.level}


## The battle as a file for the player to keep, in the binary form of SaveCodec.gd.
func save_to_file() -> void:
	if session.flow_state != Session.FLOW_PLAY:
		hud.message(NO_BATTLE[1 if is_english() else 0])
		return
	var leave := _leave_after_save
	var bytes := SaveCodec.encode(SaveGames.build(eng, session.campaign, "FILE"))
	var file_name := "death-or-glory-%02d-%02d.dogsave" % [session.campaign.number_of(eng.state.campaign_level()), eng.state.round_num]
	files.save("Save game" if is_english() else "Spielstand speichern", file_name, bytes, func(ok: bool) -> void:
		if not ok:
			_report_error("Cannot write the file" if is_english() else "Datei nicht gespeichert")
		elif leave:
			main.flow.show_title()
		else:
			hud.message("Saved as a file" if is_english() else "Als Datei gespeichert"))


## A file the player chooses: a saved game, or an own campaign, which is kept.
func load_from_file() -> void:
	files.pick("Load game" if is_english() else "Spielstand laden", CampaignLibrary.MAX_SIZE, func(bytes: PackedByteArray) -> void:
		overlays.close()
		var doc := {} if SaveCodec.is_encoded(bytes) else CampaignLibrary.parse(bytes)
		if not doc.is_empty():
			add_campaign(doc)
			return
		if CampaignCodec.is_encoded(bytes):
			_report_error("Campaign file damaged or made for a newer game" if is_english() else "Kampagnendatei beschädigt oder für ein neueres Spiel")
			return
		var r := SaveGames.read_bytes(bytes)
		if not bool(r["ok"]):
			_report_unreadable(r)
		elif bool(apply(r["data"])["ok"]):
			hud.message("Saved game loaded" if is_english() else "Spielstand geladen"))


## Keeps the campaign of a file and, on the title screen, chooses it.
func add_campaign(doc: Dictionary) -> void:
	var err: String = session.campaigns.install(doc)
	if not err.is_empty():
		_report_error(("Campaign not usable: " if is_english() else "Kampagne nicht spielbar: ") + err)
	elif session.flow_state == Session.FLOW_TITLE:
		title.set_error("")
		main.flow.use_campaign(session.campaigns.find(str(doc["id"])))
	else:
		hud.message("Campaign kept: choose it on the title screen" if is_english() else "Kampagne geladen: Auswahl im Titelbild")


func load_bytes(bytes: PackedByteArray) -> Dictionary:
	return _apply_read(SaveGames.read_bytes(bytes))


## Chapter save of the prepared campaign level (before its recruit window).
func write_level_start() -> bool:
	var lvl := eng.state.level
	var data := SaveGames.build(eng, session.campaign, "KP%02d" % lvl)
	return SaveGames.write_file(session.saves.level_path(session.campaign.id, lvl), data)


func has_level_start(level: int) -> bool:
	return FileAccess.file_exists(session.saves.level_path(session.campaign.id, level))


func load_slot(slot_idx: int) -> Dictionary:
	var r := load_file(session.saves.slot_path(slot_idx))
	if bool(r.get("ok", false)):
		session.message = "Loaded slot %d" % (slot_idx + 1) if is_english() else "Spielstand %d geladen" % (slot_idx + 1)
		hud.message(session.message)
	return r


func load_level_start(level: int) -> Dictionary:
	var r := load_file(session.saves.level_path(session.campaign.id, level))
	if bool(r.get("ok", false)):
		var number := session.campaign.number_of(level)
		session.message = "Chapter %02d loaded" % number if is_english() else "Kapitel %02d geladen" % number
	return r


func load_file(path: String) -> Dictionary:
	return _apply_read(SaveGames.read_file(path))


func _apply_read(r: Dictionary) -> Dictionary:
	if not bool(r.get("ok", false)):
		_report_unreadable(r)
		return r
	return apply(r["data"])


## Applies a validated save and goes on where it was made: in the battle, or before the recruit window
## (chapter saves).
func apply(data: Dictionary) -> Dictionary:
	var err := SaveGames.validate(data)
	if not err.is_empty():
		_report_error(err)
		return {"ok": false, "error": err}
	data = SaveGames.upgrade(data)
	var campaign_id := str(data.get("campaign_id", Campaign.ORIGINAL_ID))
	var campaign: Campaign = session.campaign if campaign_id == session.campaign.id else session.campaigns.find(campaign_id)
	if campaign == null:
		err = ("The campaign of this saved game is missing: %s" if is_english() else "Die Kampagne zu diesem Spielstand fehlt: %s") % campaign_id.replace("_", "-")
	elif not campaign.has_level(int(data["state"]["level"])) or not campaign.has_level(int(data["state"].get("main_level", data["state"]["level"]))):
		err = "The mission of this saved game is gone" if is_english() else "Die Mission zu diesem Spielstand fehlt"
	if not err.is_empty():
		_report_error(err)
		return {"ok": false, "error": err}
	if campaign != session.campaign:
		main.flow.reset_session_ui()
		main.flow.use_campaign(campaign)
	main.flow.reset_session_ui()
	eng.load_state(data["state"])
	session.won_before = false
	main.flow.resume()
	return {"ok": true, "level": eng.state.level, "round": eng.state.round_num, "flow": session.flow_state}


## Tells the player, in the language of the game, that SaveGames.gd got nothing out of a file.
func _report_unreadable(r: Dictionary) -> void:
	if r.has("missing"):
		_report_error("There is no saved game" if is_english() else "Hier ist kein Spielstand")
	else:
		_report_error("Not a saved game" if is_english() else "Kein gültiger Spielstand")


func _report_error(err: String) -> void:
	if session.flow_state == Session.FLOW_TITLE:
		title.set_error(err)
	else:
		session.message = err
		hud.message(err)
