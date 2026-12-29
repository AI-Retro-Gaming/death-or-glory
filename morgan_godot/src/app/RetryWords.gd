## Why the watch mode begins a mission again, in the language of the game.
extends RefCounted

## What DogLevels.lose() says besides "… died" and the last round.
const DEFEATS := {
	"Cave collapsed": ["Die Höhle ist eingestürzt.", "The cave has collapsed."],
	"Enemy captured ship wheel": ["Der Feind hat das Steuerrad des Schiffs erobert.", "The enemy has captured the wheel of the ship."],
	"Rangor escaped to Oasis Kutar": ["Rangor ist in die Oase Kutar entkommen.", "Rangor has escaped to the oasis of Kutar."],
}
## Why a player gives up (AutoPlayer.given_up).
const GIVEN_UP := {
	"no_way": ["Es führt kein Weg mehr zum Ziel.", "There is no way to the goal any more."],
	"held_back": ["Für die nächste Mission fehlt eine Beförderung, die hier nicht mehr zu erreichen ist.", "The next mission needs a promotion that can no longer be reached here."],
	"too_early": ["Raven ist zu früh befördert worden: Je stärker er ist, desto stärker sind später seine Wächter.", "Raven was promoted too early: the stronger he is, the stronger his guards will be later."],
	"wish": ["Ein Held ist gefallen: Der Spieler will es noch einmal versuchen.", "A hero has fallen: the player wants to try again."],
	"standstill": ["Schon zu lange ist kein Feind mehr gefallen: Es geht nicht mehr weiter.", "No enemy has fallen for far too long: nothing goes on."],
}


## The page before the next attempt, two lines: `fallen` are the names of the heroes who have fallen, `given_up` is a key of GIVEN_UP
## or "".
static func page(st: DogState, fallen: Array, given_up: String, attempt: int) -> String:
	return "%s\n%s" % [reason(st, fallen, given_up), _pick([
		"Die Mission beginnt von vorn: %d. Versuch." % attempt, "The mission begins again: attempt %d." % attempt])]


static func reason(st: DogState, fallen: Array, given_up: String) -> String:
	if not fallen.is_empty():
		return _fallen(fallen, st.round_num)
	if st.game_over:
		return _defeat(st)
	return _pick(GIVEN_UP[given_up])


static func _fallen(names: Array, in_round: int) -> String:
	var who := names.map(func(name: String) -> String: return Loc.leader(name))
	var and_ := _pick([" und ", " and "])
	var all := str(who[0]) if who.size() == 1 else ", ".join(who.slice(0, -1)) + and_ + str(who[-1])
	return _pick([
		"%s %s in Runde %d gefallen." % [all, "ist" if who.size() == 1 else "sind", in_round],
		"%s fell in round %d." % [all, in_round]])


static func _defeat(st: DogState) -> String:
	if DEFEATS.has(st.lose_reason):
		return _pick(DEFEATS[st.lose_reason])
	if st.lose_reason.ends_with(" died"):
		return _fallen([st.lose_reason.trim_suffix(" died")], st.round_num)
	if st.lose_reason.begins_with("Round limit"):
		return _pick(["Die Zeit ist um: Die letzte Runde ist gespielt.", "Time is up: the last round has been played."])
	return _pick(["Die Mission ist verloren.", "The mission is lost."])


static func _pick(texts: Array) -> String:
	return texts[1 if Loc.is_english() else 0]
