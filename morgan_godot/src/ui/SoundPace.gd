## Of the many blows and cries of a battle, how many are heard: in real time, whatever the speed of the game.
extends RefCounted

## Blows a second at normal speed, and how quickly that falls when the game runs faster.
const BLOWS := 5.0
const FALL := 0.87
## So many may come together after a pause.
const TOGETHER := 2.0
## Seconds between two cries at normal speed.
const CRIES := 2.0
## Seconds from the steps of one troop that are heard to the next.
const STEPS := 0.45
## After so many seconds of fighting without a pause only half as many blows are heard, until it was quiet for a moment.
const LONG := 8.0
const QUIET := 1.5

var _blows := TOGETHER
var _last := -INF  # seconds of the last blow, heard or not
var _since := 0.0  # when the fighting began
var _next_cry := -INF
var _next_step := -INF


## `now`: seconds; `rate`: how much faster than normal the game runs.
func allows(what: String, rate: float, now: float) -> bool:
	match what:
		"clash", "shot":
			return _allows_blow(maxf(rate, 1.0), now)
		"cry":
			return _allows_cry(maxf(rate, 1.0), now)
		"step":
			return _allows_step(now)
	return true


func _allows_blow(rate: float, now: float) -> bool:
	if now - _last > QUIET:
		_since = now
	var share := 0.5 if now - _since > LONG else 1.0
	_blows = minf(TOGETHER, _blows + (now - _last) * BLOWS * share / pow(rate, FALL))
	_last = now
	if _blows < 1.0:
		return false
	_blows -= 1.0
	return true


func _allows_step(now: float) -> bool:
	if now < _next_step:
		return false
	_next_step = now + STEPS
	return true


func _allows_cry(rate: float, now: float) -> bool:
	if now < _next_cry:
		return false
	_next_cry = now + CRIES * sqrt(rate)
	return true
