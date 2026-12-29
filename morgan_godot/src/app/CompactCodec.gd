## Compact binary form of a value as JSON knows it (dictionaries, lists, texts, numbers, true, false, null), for
## the files players take away: saves (SaveCodec.gd) and campaigns (CampaignCodec.gd). A file is a mark of four
## letters, the version of its form, then one value, compressed with Deflate (zlib).
##
## A value starts with a whole number (seven bits per byte, the lowest first): its three lowest bits name
## the kind, the others are the argument.
##   0 number                      4 list: length
##   1 negative number: -n - 1     5 dictionary: length, then the keys, then the values
##   2 new text: bytes             6 special: see below
##   3 text known already: index   7 table: a dictionary of dictionaries, see _put_table
## Texts are numbered as they come, after the words of the form. A key that is a number is written as one.
## Special values: 0 null, 1 false, 2 true, 3 fraction (64 bits, lowest byte first), 4 list of bytes (length,
## bytes), 5 text that is the Base64 of bytes (length, bytes): written only where the form allows it.
## Morgan Studio has the same in morgan_editor/lib/models/compact_codec.dart.
extends RefCounted

const MAX_DEPTH := 16
## Texts at least this long that are Base64 are written as their bytes (where the form allows it).
const MIN_BASE64 := 16

enum { NUMBER, NEGATIVE, TEXT, KNOWN_TEXT, LIST, DICT, SPECIAL, TABLE }
enum { NULL, FALSE, TRUE, FRACTION, BYTES, BASE64 }

var _buf := PackedByteArray()
var _pos := 0
var _failed := false
var _texts: Array = []        # reading: index -> text
var _indices: Dictionary = {} # writing: text -> index
var _base64 := false

static var _base64_text := RegEx.create_from_string("^[A-Za-z0-9+/]+={0,2}$")


func _init(words: Array, base64: bool) -> void:
	_texts = words.duplicate()
	for i in range(words.size()):
		_indices[words[i]] = i
	_base64 = base64


## `value` in the form `mark` (four letters) of `version`, whose texts start with `words`; with `base64`, long
## Base64 texts are written as their bytes.
static func encode(value: Variant, mark: String, version: int, words: Array, base64: bool = false) -> PackedByteArray:
	var codec := new(words, base64)
	codec._put(_as_json(value))
	var out := mark.to_ascii_buffer()
	out.append(version)
	out.append_array(codec._buf.compress(FileAccess.COMPRESSION_DEFLATE))
	return out


static func is_encoded(bytes: PackedByteArray, mark: String) -> bool:
	return bytes.slice(0, mark.length()) == mark.to_ascii_buffer()


## The value, or null when the bytes are damaged, of another form or version, or unpack to more than `limit` bytes.
static func decode(bytes: PackedByteArray, mark: String, version: int, words: Array, limit: int) -> Variant:
	var head := mark.length() + 1
	if not is_encoded(bytes, mark) or bytes.size() <= head or bytes[head - 1] != version:
		return null
	var codec := new(words, false)
	codec._buf = bytes.slice(head).decompress_dynamic(limit, FileAccess.COMPRESSION_DEFLATE)
	var value: Variant = codec._take(0)
	return null if codec._failed or codec._pos != codec._buf.size() else value


# ------------------------------------------------------------------- writing

## The value as a JSON file would hold it (keys as texts, packed arrays as lists, other kinds as their text), with
## numbers exactly as they are: going through JSON text would change some fractions on some platforms.
static func _as_json(v: Variant) -> Variant:
	match typeof(v):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING:
			return v
		TYPE_DICTIONARY:
			var out := {}
			for key in v:
				out[str(key)] = _as_json(v[key])
			return out
		TYPE_ARRAY, TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, \
				TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_STRING_ARRAY:
			return Array(v).map(_as_json)
	return str(v)


func _put_int(n: int) -> void:
	while n > 127:
		_buf.append(n & 127 | 128)
		n >>= 7
	_buf.append(n)


func _put_head(kind: int, arg: int) -> void:
	_put_int(arg << 3 | kind)


func _put_text(text: String) -> void:
	if _indices.has(text):
		_put_head(KNOWN_TEXT, _indices[text])
		return
	if _base64 and text.length() >= MIN_BASE64 and text.length() % 4 == 0 and _base64_text.search(text) != null:
		var raw := Marshalls.base64_to_raw(text)
		if not raw.is_empty() and Marshalls.raw_to_base64(raw) == text:
			_put_head(SPECIAL, BASE64)
			_put_int(raw.size())
			_buf.append_array(raw)
			return
	_indices[text] = _indices.size()
	var utf8 := text.to_utf8_buffer()
	_put_head(TEXT, utf8.size())
	_buf.append_array(utf8)


func _put_key(key: String) -> void:
	if key.length() < 10 and str(key.to_int()) == key and key.to_int() >= 0:
		_put_head(NUMBER, key.to_int())
	else:
		_put_text(key)


func _put(v: Variant) -> void:
	match typeof(v):
		TYPE_NIL:
			_put_head(SPECIAL, NULL)
		TYPE_BOOL:
			_put_head(SPECIAL, TRUE if v else FALSE)
		TYPE_INT, TYPE_FLOAT:
			if v != floorf(v) or absf(v) > 1e15:
				_put_head(SPECIAL, FRACTION)
				_buf.resize(_buf.size() + 8)
				_buf.encode_double(_buf.size() - 8, v)
			elif v >= 0:
				_put_head(NUMBER, int(v))
			else:
				_put_head(NEGATIVE, -int(v) - 1)
		TYPE_STRING:
			_put_text(v)
		TYPE_ARRAY:
			if v.size() > 16 and v.all(_is_byte):
				_put_head(SPECIAL, BYTES)
				_put_int(v.size())
				_buf.append_array(PackedByteArray(v))
			else:
				_put_head(LIST, v.size())
				for x in v:
					_put(x)
		TYPE_DICTIONARY:
			if v.size() > 1 and v.values().all(func(x: Variant) -> bool: return x is Dictionary and not x.is_empty()):
				_put_table(v)
			else:
				_put_head(DICT, v.size())
				for key in v:
					_put_key(key)
				for key in v:
					_put(v[key])


static func _is_byte(x: Variant) -> bool:
	return (x is float or x is int) and x >= 0 and x < 256 and x == floorf(x)


## Rows with the same fields form a group, whose values follow field by field; equal values then stand
## next to each other and compress well.
func _put_table(table: Dictionary) -> void:
	var fields: Array = []  # per group: its field names
	var groups: Array = []  # per group: its rows
	_put_head(TABLE, table.size())
	for key in table:
		var group := fields.find(table[key].keys())
		if group < 0:
			group = fields.size()
			fields.append(table[key].keys())
			groups.append([])
		groups[group].append(table[key])
		_put_key(key)
		_put_int(group)
		if groups[group].size() == 1:
			_put_int(fields[group].size())
			for field in fields[group]:
				_put_key(field)
	for group in range(groups.size()):
		for field in fields[group]:
			for row in groups[group]:
				_put(row[field])


# ------------------------------------------------------------------- reading

func _fail() -> Variant:
	_failed = true
	return null


## A whole number; 0 after the end of the data.
func _take_int() -> int:
	var n := 0
	for shift in range(0, 63, 7):
		if _pos >= _buf.size():
			break
		var b := _buf[_pos]
		_pos += 1
		n |= (b & 127) << shift
		if b < 128:
			return n
	_failed = true
	return 0


## A count of things that take at least a byte each.
func _take_count(n: int) -> int:
	if n < 0 or n > _buf.size() - _pos:
		_failed = true
		return 0
	return n


func _take_bytes(n: int) -> PackedByteArray:
	n = _take_count(n)
	_pos += n
	return _buf.slice(_pos - n, _pos)


func _take_key() -> String:
	var v: Variant = _take(MAX_DEPTH)
	if v is int or v is String:
		return str(v)
	_failed = true
	return ""


func _take(depth: int) -> Variant:
	var head := _take_int()
	if _failed:
		return null
	var arg := head >> 3
	match head & 7:
		NUMBER:
			return arg
		NEGATIVE:
			return -arg - 1
		TEXT:
			_texts.append(_take_bytes(arg).get_string_from_utf8())
			return _texts[-1]
		KNOWN_TEXT:
			return _texts[arg] if arg < _texts.size() else _fail()
		SPECIAL:
			return _take_special(arg)
	if depth >= MAX_DEPTH:
		return _fail()
	arg = _take_count(arg)
	match head & 7:
		LIST:
			var list: Array = []
			for i in range(arg):
				list.append(_take(depth + 1))
				if _failed:
					return null
			return list
		DICT:
			var keys: Array = []
			for i in range(arg):
				keys.append(_take_key())
			var dict := {}
			for key in keys:
				dict[key] = _take(depth + 1)
				if _failed:
					return null
			return dict
	return _take_table(arg, depth)


func _take_special(what: int) -> Variant:
	match what:
		NULL:
			return null
		FALSE:
			return false
		TRUE:
			return true
		FRACTION:
			var bytes := _take_bytes(8)
			return _fail() if _failed else bytes.decode_double(0)
		BYTES:
			return Array(_take_bytes(_take_int()))
		BASE64:
			var raw := _take_bytes(_take_int())
			return _fail() if _failed or raw.is_empty() else Marshalls.raw_to_base64(raw)
	return _fail()


func _take_table(count: int, depth: int) -> Variant:
	var table := {}
	var fields: Array = []
	var groups: Array = []
	for i in range(count):
		var key := _take_key()
		var group := _take_int()
		if _failed or group > fields.size():
			return _fail()
		if group == fields.size():
			var names: Array = []
			for j in range(_take_count(_take_int())):
				names.append(_take_key())
			fields.append(names)
			groups.append([])
		table[key] = {}
		groups[group].append(table[key])
	for group in range(groups.size()):
		for field in fields[group]:
			for row in groups[group]:
				row[field] = _take(depth + 1)
				if _failed:
					return null
	return table
