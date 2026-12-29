## Session state of the running game: owned by the game root (src/Main.gd) and
## shared by the app parts through AppPart.session. The engine state lives in
## DogEngine; this holds what the screens and the campaign flow add to it.
extends RefCounted

const Campaign := preload("res://src/app/Campaign.gd")
const CampaignLibrary := preload("res://src/app/CampaignLibrary.gd")
const SaveGames := preload("res://src/app/SaveGames.gd")

## Flow states (the values appear as "flow" in the agent API output).
const FLOW_TITLE := "title"
const FLOW_INTRO := "intro"
const FLOW_RECRUIT := "recruit"
const FLOW_EQUIP := "equip"
const FLOW_CHAPTER := "chapter"
const FLOW_BRIEFING := "briefing"
const FLOW_PLAY := "play"
const FLOW_PROLOGUE := "prologue"
const FLOW_SAVED := "saved"
const FLOW_NOTICE := "notice"
const FLOW_DEFEAT := "defeat"
const FLOW_ENDING := "ending"

var flow_state := FLOW_TITLE
## Status line shown in the HUD.
var message := ""
## Map cursor and the selected figure (-1 = none).
var sel_tile := Vector2i(-1, -1)
var dog_selected_eid := -1
## {caster_id, spell_id, st} while choosing a spell target, with {x, y} once one is chosen.
var pending_spell: Dictionary = {}
## "Abfragen" switch of the save menu: ask before a round ends and before an attack is given up.
var confirm_enabled := false
## The mission follows on a won one (DogEngine.deploy_level); not after loading.
var won_before := false
## Level whose map the map view shows.
var shown_level := 0
## Seed of the random numbers of a new game.
var game_seed := 1337
var campaign: Campaign = null
var campaigns := CampaignLibrary.new()
var saves: SaveGames = null
