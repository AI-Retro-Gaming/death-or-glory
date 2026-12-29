## Entity records and ids. Leaders (kind "lead") and squad units (kind "unit") are Dictionaries in
## DogState.entities, keyed by their id.
## Leader ids: heroes by name (OWN_LEAD slots), enemy slots 0..7 = 80, 90, ..., 150. Behind the eight heroes of the
## original come those an own campaign adds, "Hero9" to "Hero22": START.DAT has empty records for them.
## Unit ids: member slot k (0..7) of leader L holds unit L + 1 + k; Raven (id 9) holds 1 + k.
extends RefCounted

const HERO_IDS := {
	"Raven": 9, "Cerano": 10, "Armitas": 20, "Berettar": 30,
	"Nyana": 40, "Xhor": 50, "Tscharkas": 60, "Werthas": 70,
	"Hero9": 200, "Hero10": 210, "Hero11": 220, "Hero12": 230, "Hero13": 240, "Hero14": 250, "Hero15": 260,
	"Hero16": 270, "Hero17": 280, "Hero18": 290, "Hero19": 300, "Hero20": 310, "Hero21": 320, "Hero22": 330,
}
## The heroes whose figures, and those of their units, come from the sheets of the heroes (Sprites.gd); Tscharkas and
## Werthas are drawn like the other leaders. The first six throw a weapon of their own.
const OWN_FIGURES := [9, 10, 20, 30, 40, 50, 200, 210, 220, 230, 240, 250, 260, 270, 280, 290, 300, 310, 320, 330]
const OWN_WEAPONS := 6
## Record index of each hero in START.DAT.
const HERO_SLOTS := {
	"Raven": 0, "Cerano": 1, "Armitas": 2, "Berettar": 3,
	"Nyana": 4, "Xhor": 5, "Tscharkas": 6, "Werthas": 7,
	"Hero9": 8, "Hero10": 9, "Hero11": 10, "Hero12": 11, "Hero13": 12, "Hero14": 13, "Hero15": 14,
	"Hero16": 15, "Hero17": 16, "Hero18": 17, "Hero19": 18, "Hero20": 19, "Hero21": 20, "Hero22": 21,
}
const ENEMY_SLOT_IDS := [80, 90, 100, 110, 120, 130, 140, 150]
const RAVEN_ID := 9
## What only some leader records carry: "paralyzes" (a fight with his side costs the opponent the next
## turn), "ghoul" (it kills the opponent, who rises as a unit of his), "berserk" (attacks any neighbour after
## his move), "march_first" (marches before his squad acts), "drop_item" (item he leaves behind), "sounds" (of
## his battles; {"shot", "clash", "cry"}, which his squad can have too).
const OPTIONAL_KEYS := ["paralyzes", "ghoul", "berserk", "march_first", "drop_item", "sounds"]


## Leader record from a START.DAT / EN_L*.DAT record (start_armies.json, enemy_armies.json).
static func new_leader_from_dat(rec: Dictionary, eid: int, default_faction: int) -> Dictionary:
	var sq: Dictionary = rec.get("squad", {})
	var rw: Dictionary = rec.get("rewards", {})
	var mask_hex: String = str(rec.get("spell_mask_hex", "0x00000000"))
	var mask_val: int = mask_hex.hex_to_int()
	var lead := {
		"id": eid,
		"kind": "lead",
		"name": str(rec.get("name", "Leader_%d" % eid)),
		"title": str(rec.get("title", "")),
		"faction": int(rec.get("faction", default_faction)),
		"le": 9 if int(rec.get("le", 9)) <= 0 else int(rec.get("le", 9)),
		"max_le": 9,
		"acted": 0,
		"flags": 0,
		"rank": int(rec.get("rank", 1)),
		"bb_or_ai": int(rec.get("bb_or_ai", 6)),
		"mv": int(rec.get("mv", 0)),
		"ap": int(rec.get("ap", 12)),
		"vp": int(rec.get("vp", 10)),
		"bw": int(rec.get("bw", 6)),
		"a_plus": int(rec.get("a_plus", 0)),
		"v_plus": int(rec.get("v_plus", 0)),
		"mp": int(rec.get("mp", 0)),
		"max_mp": int(rec.get("max_mp", 0)),
		"spell_mask": mask_val,
		"equip_slots": rec.get("equip_slots", [0, 0, 0]).duplicate(),
		"equip_ap_bonus": int(rec.get("equip_ap_bonus", 0)),
		"equip_vp_bonus": int(rec.get("equip_vp_bonus", 0)),
		"move_type": int(rec.get("leader_move_type", 0)),
		"initials": str(rec.get("initials", "")),
		"portrait_id": int(rec.get("portrait_id", 0)),
		"portrait": str(rec.get("portrait", "rav")),
		"combat_archetype": int(rec.get("combat_archetype", 0)),
		"info_text": int(rec.get("info_text", 0)),
		"death_text": int(rec.get("death_text", 0)),
		"tactic": int(rec.get("tactic", 0)),
		"xp": int(rec.get("xp", 0)),
		"xp_threshold": int(rec.get("xp_threshold", 0)),
		"recruit_types": rec.get("recruit_types", []).duplicate(),
		"next_classes": rec.get("next_classes", []).duplicate(),
		# Member slots filled in the DAT record (contiguous from slot 0).
		"dat_squad_count": int(rec.get("squad_count", 8)),
		"squad": {
			"name": str(sq.get("name", "Soldiers")),
			"ap": int(sq.get("ap", 12)),
			"vp": int(sq.get("vp", 10)),
			"bw": int(sq.get("bw", 6)),
			"move_type": int(sq.get("move_type", 0)),
		},
		"rewards": {
			"unit_xp": int(rw.get("unit_xp", 5)),
			"leader_xp": int(rw.get("leader_xp", 25)),
			"unit_gold": int(rw.get("unit_gold", 10)),
			"leader_gold": int(rw.get("leader_gold", 50)),
		},
		"unit_ids": [],
		"x": -1,
		"y": -1,
	}
	for key in OPTIONAL_KEYS:
		if rec.has(key):
			lead[key] = rec[key]
	if sq.has("sounds"):
		lead["squad"]["sounds"] = sq["sounds"]
	return lead


## A fresh unit of the leader's squad (LE 9, not acted, off the map). The caller stores it.
static func new_unit(lead: Dictionary, uid: int) -> Dictionary:
	return {
		"id": uid,
		"kind": "unit",
		"owner_id": int(lead["id"]),
		"name": str(lead.get("squad", {}).get("name", "")),
		"le": 9,
		"max_le": 9,
		"acted": 0,
		"flags": 0,
		"x": -1,
		"y": -1,
	}


static func unit_base(lid: int) -> int:
	return 0 if lid == RAVEN_ID else lid


## Unit id of member slot k (0..7) of leader lid.
static func unit_id(lid: int, k: int) -> int:
	return unit_base(lid) + 1 + k


## The unit id of the leader's lowest member slot not held by one of its units, or -1.
static func free_unit_id(lead: Dictionary) -> int:
	var lid: int = int(lead["id"])
	var uids: Array = lead.get("unit_ids", [])
	for k in range(8):
		var uid: int = unit_id(lid, k)
		if not uids.has(uid):
			return uid
	return -1
