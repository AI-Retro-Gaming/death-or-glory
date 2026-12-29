## Which language model plays: the service, its address, the player's key and the name of the model, and how much advice it
## may take. Kept in a file of its own beside the saved games; the key only when the player wants that.
extends RefCounted

const ModelProtocol := preload("res://src/model/ModelProtocol.gd")
const PlanAccount := preload("res://src/model/PlanAccount.gd")

const FILE := "model.cfg"
const SECTION := "model"
const OWN := "own"
const PLAN := "chatgpt"
## Services with an address that is known; programs on the player's computer need no key. PLAN needs none either, but
## somebody who is signed in (PlanAccount.gd).
const SERVICES := {
	PLAN: {"name": "", "address": PlanAccount.HOME + PlanAccount.SERVICE},
	"openai": {"name": "OpenAI", "address": "https://api.openai.com/v1"},
	"anthropic": {"name": "Anthropic", "address": "https://api.anthropic.com/v1", "form": ModelProtocol.MESSAGES},
	"google": {"name": "Google Gemini", "address": "https://generativelanguage.googleapis.com/v1beta/openai"},
	"openrouter": {"name": "OpenRouter", "address": "https://openrouter.ai/api/v1"},
	"mistral": {"name": "Mistral", "address": "https://api.mistral.ai/v1"},
	"xai": {"name": "xAI", "address": "https://api.x.ai/v1"},
	"deepseek": {"name": "DeepSeek", "address": "https://api.deepseek.com/v1"},
	"groq": {"name": "Groq", "address": "https://api.groq.com/openai/v1"},
	"ollama": {"name": "Ollama", "address": "http://localhost:11434/v1"},
	"lmstudio": {"name": "LM Studio", "address": "http://localhost:1234/v1"},
	OWN: {"name": "", "address": ""},
}
const MOST_ADVICE := 9

var service := "openai"
var address: String = SERVICES["openai"]["address"]
var key := ""
var model := ""
## So often in a mission the built-in player may be asked what it would do.
var advice := 3
## Whether the key is kept for the next time.
var keeps_key := false


func choose(name: String) -> void:
	if name == service:
		return
	service = name
	address = PlanAccount.home() + PlanAccount.SERVICE if name == PLAN else str(SERVICES[name]["address"])
	key = ""
	model = ""


func form() -> String:
	return SERVICES[service].get("form", ModelProtocol.CHAT)


## Why nobody can be asked with this, "" when somebody can: "address", "unsafe", "key" or "model".
func lack() -> String:
	var reach := reach_lack()
	return reach if not reach.is_empty() else "model" if model.strip_edges().is_empty() else ""


## The same for the question which models there are.
func reach_lack() -> String:
	var host := host_of(address)
	if host.is_empty():
		return "address"
	if not address.begins_with("https://") and not is_near(host):
		return "unsafe"
	return "key" if key.is_empty() and not is_near(host) else ""


static func host_of(url: String) -> String:
	if not url.begins_with("https://") and not url.begins_with("http://"):
		return ""
	var place: String = Array(url.get_slice("://", 1).get_slice("/", 0).split("@"))[-1]
	return place.get_slice("]", 0).trim_prefix("[") if place.begins_with("[") else place.get_slice(":", 0)


## Whether a host is this computer or one in the same house: there a key may go without encryption, or be missing.
static func is_near(host: String) -> bool:
	if host in ["localhost", "::1"] or host.ends_with(".local"):
		return true
	var parts := Array(host.split("."))
	if parts.size() != 4 or not parts.all(func(part: String) -> bool: return part.is_valid_int()):
		return false
	var numbers := parts.map(func(part: String) -> int: return part.to_int())
	return numbers[0] in [10, 127] or numbers[0] == 192 and numbers[1] == 168 or numbers[0] == 172 and numbers[1] >= 16 and numbers[1] <= 31


# ------------------------------------------------------------------ the file

## Without a file the page of the local server begins with the plan: that is what people start the server for.
func read(dir: String) -> void:
	var file := ConfigFile.new()
	if file.load(dir.path_join(FILE)) != OK:
		if OS.has_feature("web") and not PlanAccount.home().is_empty():
			choose(PLAN)
		return
	var known := str(file.get_value(SECTION, "service", service))
	choose(known if SERVICES.has(known) else OWN)
	if service != PLAN:
		address = str(file.get_value(SECTION, "address", address))
	model = str(file.get_value(SECTION, "model", ""))
	advice = clampi(int(file.get_value(SECTION, "advice", advice)), 0, MOST_ADVICE)
	keeps_key = bool(file.get_value(SECTION, "keeps_key", false))
	key = str(file.get_value(SECTION, "key", ""))


func write(dir: String) -> void:
	var file := ConfigFile.new()
	for name: String in ["service", "address", "model", "advice", "keeps_key"]:
		file.set_value(SECTION, name, get(name))
	if keeps_key:
		file.set_value(SECTION, "key", key)
	file.save(dir.path_join(FILE))
