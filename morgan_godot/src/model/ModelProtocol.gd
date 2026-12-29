## How a language model is asked over HTTP: the two forms its services speak. Requests are {"url", "headers", "method",
## "body"}, answers {"text", "read", "written"} with the tokens counted by the service, or {"error", "is_passing"}.
extends RefCounted

## The form most services speak, and the one of Anthropic.
const CHAT := "chat"
const MESSAGES := "messages"
const MESSAGES_VERSION := "2026-10-21"
## An answer in the second form has to have a limit; thoughts count.
const LONGEST := 16000
## These answers are worth another try a little later.
const PASSING := [408, 409, 425, 429, 500, 502, 503, 504, 520, 522, 524, 529]
## So much of an error the bar can show.
const LONGEST_ERROR := 160


## `texts`: what the model reads, the lasting first; services keep what was the same in the question before.
static func question(form: String, address: String, key: String, model: String, rules: String, texts: Array) -> Dictionary:
	var body := {"model": model}
	if form == MESSAGES:
		body["max_tokens"] = LONGEST
		body["system"] = _kept([rules])
		body["messages"] = [{"role": "user", "content": _kept(texts.slice(0, -1)) + [{"type": "text", "text": texts[-1]}]}]
	else:
		body["messages"] = [{"role": "system", "content": rules}, {"role": "user", "content": "\n\n".join(texts)}]
	return {"url": _joined(address, "messages" if form == MESSAGES else "chat/completions"), "method": HTTPClient.METHOD_POST,
		"headers": _headers(form, key), "body": JSON.stringify(body)}


## Asks which models the service has.
static func models(form: String, address: String, key: String) -> Dictionary:
	return {"url": _joined(address, "models"), "method": HTTPClient.METHOD_GET, "headers": _headers(form, key), "body": ""}


static func _kept(texts: Array) -> Array:
	return texts.map(func(text: String) -> Dictionary: return {"type": "text", "text": text, "cache_control": {"type": "ephemeral"}})


static func _joined(address: String, path: String) -> String:
	return address.trim_suffix("/") + "/" + path


static func _headers(form: String, key: String) -> PackedStringArray:
	var out := PackedStringArray(["Content-Type: application/json"])
	if form == MESSAGES:
		# The last one lets a web page ask, with the key of the person in front of it.
		out.append_array(["x-api-key: " + key, "anthropic-version: " + MESSAGES_VERSION, "anthropic-dangerous-direct-browser-access: true"])
	elif not key.is_empty():
		out.append("Authorization: Bearer " + key)
	return out


# ------------------------------------------------------------------- answers

static func answer(form: String, status: int, body: String) -> Dictionary:
	var doc: Variant = JSON.parse_string(body)
	if status < 200 or status > 299 or not doc is Dictionary:
		return failure(status, doc)
	return _message(doc) if form == MESSAGES else _choice(doc)


static func _message(doc: Dictionary) -> Dictionary:
	var parts: Array = (doc.get("content", []) as Array).filter(func(part: Dictionary) -> bool: return part.get("type", "") == "text")
	var usage: Dictionary = doc.get("usage", {})
	var read := 0
	for kind: String in ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"]:
		read += _count(usage, kind)
	return _told("".join(parts.map(func(part: Dictionary) -> String: return str(part["text"]))), str(doc.get("stop_reason", "")),
		read, _count(usage, "output_tokens"))


static func _choice(doc: Dictionary) -> Dictionary:
	var choices: Array = doc.get("choices", [])
	var choice: Dictionary = choices[0] if not choices.is_empty() else {}
	var message: Dictionary = choice.get("message", {})
	var content: Variant = message.get("content", "")
	var text := ""
	if content is Array:
		text = "".join((content as Array).map(func(part: Dictionary) -> String: return str(part.get("text", ""))))
	elif content != null:
		text = str(content)
	var usage: Dictionary = doc["usage"] if doc.get("usage") is Dictionary else {}
	return _told(text, str(choice.get("finish_reason", "")), _count(usage, "prompt_tokens"), _count(usage, "completion_tokens"))


static func _count(usage: Dictionary, kind: String) -> int:
	return int(usage[kind]) if usage.get(kind) != null else 0


## An answer without a word is none: `stop` says why.
static func _told(text: String, stop: String, read: int, written: int) -> Dictionary:
	if not text.strip_edges().is_empty():
		return {"text": text, "read": read, "written": written}
	var empty := "Empty answer" if Loc.is_english() else "Leere Antwort"
	return {"error": "%s (%s)" % [empty, stop] if not stop.is_empty() else empty, "is_passing": true, "read": read, "written": written}


## What a service says about a refused question. `status` 0: nobody has answered.
static func failure(status: int, doc: Variant) -> Dictionary:
	var said := ""
	var error: Variant = doc
	if error is Array and not (error as Array).is_empty():
		error = error[0]
	if error is Dictionary:
		error = error.get("error", error)
		said = str(error.get("message", "")) if error is Dictionary else str(error)
	said = " ".join(said.split("\n", false)).left(LONGEST_ERROR)
	return {"error": said if status == 0 else "%d %s" % [status, said], "is_passing": status in PASSING}


## The names of the models in the answer to models(), {"models"} or {"error"}.
static func model_names(status: int, body: String) -> Dictionary:
	var doc: Variant = JSON.parse_string(body)
	if status < 200 or status > 299 or not doc is Dictionary or not doc.get("data") is Array:
		return failure(status, doc)
	var names: Array = (doc["data"] as Array).map(func(model: Dictionary) -> String: return str(model.get("id", "")).trim_prefix("models/"))
	names.sort()
	return {"models": names.filter(func(name: String) -> bool: return not name.is_empty())}
