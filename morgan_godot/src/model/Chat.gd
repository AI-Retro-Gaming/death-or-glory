## What the person who watches and the language model that plays say to each other. The model is told with its next question
## (ModelPlayer.gd); what it plans in every round stands here as well.
extends RefCounted

signal changed

const LONGEST := 1000
const MOST := 200
## So much of the talk so far the model is told when the person goes on with it.
const RECENT := 8

enum Kind {
	## Said by the person; still to be told to the model.
	NEWS,
	## Said by the person; the model knows it.
	HEARD,
	## The model answers.
	REPLY,
	## What the model says it is up to in a round.
	PLAN,
}

## {"kind", "text", "when"}, the oldest first; `when`: the round of a plan, in the words of the game.
var lines: Array = []


func say(text: String) -> void:
	text = text.strip_edges().left(LONGEST)
	if not text.is_empty():
		_add(Kind.NEWS, text)


func reply(text: String) -> void:
	_add(Kind.REPLY, text)


## The plan of a round, once.
func plan(text: String, when: String) -> void:
	if not lines.has({"kind": Kind.PLAN, "text": text, "when": when}):
		_add(Kind.PLAN, text, when)


func has_news() -> bool:
	return lines.any(_is_news)


## What the model has not been told yet, "" when there is nothing, and what has been said before that; told once.
func tell() -> String:
	var news := lines.filter(_is_news)
	if news.is_empty():
		return ""
	var before := lines.filter(func(line: Dictionary) -> bool: return line["kind"] in [Kind.HEARD, Kind.REPLY]).slice(-RECENT)
	for line: Dictionary in news:
		line["kind"] = Kind.HEARD
	changed.emit()
	var out := "THE PERSON WHO WATCHES SAYS TO YOU\n" + "\n".join(news.map(_text_of))
	return out if before.is_empty() else "YOUR TALK WITH THE PERSON SO FAR\n%s\n\n%s" % ["\n".join(before.map(func(line: Dictionary) -> String:
		return "%s: %s" % ["Person" if line["kind"] == Kind.HEARD else "You", line["text"]])), out]


static func _is_news(line: Dictionary) -> bool:
	return line["kind"] == Kind.NEWS


static func _text_of(line: Dictionary) -> String:
	return line["text"]


func _add(kind: Kind, text: String, when := "") -> void:
	lines.append({"kind": kind, "text": text, "when": when})
	lines = lines.slice(-MOST)
	changed.emit()
