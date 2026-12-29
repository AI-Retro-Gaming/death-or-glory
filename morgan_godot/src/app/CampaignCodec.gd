## Campaign files to pass on (*.dogcampaign): a campaign (data/campaign_schema.json) in the compact form of
## CompactCodec.gd, marked "DOGC", whose texts start with the words of data/campaign_words.json for its version.
## Maps and other Base64 texts are kept as their bytes. Morgan Studio writes and reads the same.
extends RefCounted

const CompactCodec := preload("res://src/app/CompactCodec.gd")

const MAGIC := "DOGC"
const VERSION := 1
const WORDS_FILE := "res://data/campaign_words.json"
## Limit for the unpacked content.
const MAX_SIZE := 64 << 20
const ENDING := "dogcampaign"

static var _words: Array = []


## Nothing when the words are missing: a file written without them could not be read.
static func encode(doc: Dictionary) -> PackedByteArray:
	return PackedByteArray() if words().is_empty() else CompactCodec.encode(doc, MAGIC, VERSION, words(), true)


static func is_encoded(bytes: PackedByteArray) -> bool:
	return CompactCodec.is_encoded(bytes, MAGIC)


## The campaign, {} when the bytes are damaged, of another version or no dictionary.
static func decode(bytes: PackedByteArray) -> Dictionary:
	var value: Variant = null if words().is_empty() else CompactCodec.decode(bytes, MAGIC, VERSION, words(), MAX_SIZE)
	return value if value is Dictionary else {}


## The words of this VERSION.
static func words() -> Array:
	if _words.is_empty():
		var lists: Variant = JSON.parse_string(FileAccess.get_file_as_string(WORDS_FILE))
		_words = lists.get(str(VERSION), []) if lists is Dictionary else []
		if _words.is_empty():
			push_error("%s has no words for version %d" % [WORDS_FILE, VERSION])
	return _words
