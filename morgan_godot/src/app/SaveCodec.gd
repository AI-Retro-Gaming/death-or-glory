## Save files to take away (*.dogsave): a save of SaveGames.gd in the compact form of CompactCodec.gd, about a
## fortieth of its JSON text, marked "DOGS".
extends RefCounted

const CompactCodec := preload("res://src/app/CompactCodec.gd")

const MAGIC := "DOGS"
const VERSION := 1
## Limit for the size of a file and of its unpacked content.
const MAX_SIZE := 1 << 20

## The texts most saves have. Files refer to them by their place: add new ones only together with a new
## VERSION. A text that is missing here is written out.
const WORDS := [
	"AR", "Amazonen", "Armitas", "BE", "Berettar", "Bogenschützen", "CE", "Cerano",
	"Eiserner Ritter", "GH", "Henker", "Magierfürst", "Magierheiler", "NY", "Nyana", "Prinz", "RA", "Ratgeber",
	"Raven", "Schwarzer Magier", "Schwertkämpfer", "Tscharkas", "Weiße Mönche", "Werthas", "Xhor", "a_plus",
	"acted", "active_enemy_slots", "ai_hostile_seen", "ai_order", "ai_targets", "ap", "battle_background",
	"bb_or_ai", "benched_heroes", "berserk_flag", "bw", "campaign_id", "campaign_won", "collapse_active",
	"combat_archetype", "dat_squad_count", "death_text", "description", "dog_save_v4", "done", "eid",
	"enemy_ids_by_slot", "enemy_phase", "enemy_slot", "entities", "equip_ap_bonus", "equip_list", "equip_slots",
	"equip_vp_bonus", "events", "faction", "feuerstab_holder", "fired_triggers", "flags", "flood_cursors",
	"flood_stage", "floodl10.tab", "floodl6a.tab", "floodl6b.tab", "fog_enabled", "fog_mask", "fog_tile",
	"format", "game_over", "gate_flag", "gold", "hero_ids_by_name", "hero_key", "id", "info_text", "initials",
	"key", "kind", "label", "last_attacker", "last_defender", "le", "lead", "leader_gold", "leader_xp", "level",
	"level_won", "lose_reason", "map_grid", "map_h", "map_w", "max_le", "max_mp", "monk_respawns", "move_type",
	"mp", "must_survive", "mustering", "mv", "nachtschwert_holder", "name", "next_classes", "occ_grid",
	"opened_chests", "original", "own_list", "owner_id", "party_bag", "portrait_id", "pos",
	"post_move_attack_eid", "promotion_queue", "rank", "recruit_types", "recruiters", "rewards", "rng_seed",
	"rng_state", "round", "script", "spell_mask", "squad", "stage", "stage2", "state", "steps", "stseq",
	"submap_20", "tactic", "time", "title", "type", "unit", "unit_gold", "unit_ids", "unit_type_id", "unit_xp",
	"v_plus", "vp", "wave", "waypoint", "win_reason", "xp", "xp_threshold",
]


static func encode(save: Dictionary) -> PackedByteArray:
	return CompactCodec.encode(save, MAGIC, VERSION, WORDS)


static func is_encoded(bytes: PackedByteArray) -> bool:
	return CompactCodec.is_encoded(bytes, MAGIC)


## The save, or null when the bytes are damaged or of another version.
static func decode(bytes: PackedByteArray) -> Variant:
	return CompactCodec.decode(bytes, MAGIC, VERSION, WORDS, MAX_SIZE)
