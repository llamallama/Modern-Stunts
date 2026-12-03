class_name UnpackCache
extends RefCounted
## Unpacked bytes by what they were unpacked from, so each file unpacks once a
## run. A changed file is a new key, so nothing goes stale.

## Bytes kept, keys and values; past it the cache starts over. The original's
## packed files come to about 2.5 MB unpacked.
const BUDGET := 16 * 1024 * 1024

var _entries := {}
var _bytes := 0


## The bytes kept for `key` (packed bytes and the unpack's other arguments),
## else `unpack`'s result, kept unless empty (a failure) or over BUDGET.
func fetch(key: Array, unpack: Callable) -> PackedByteArray:
	# packed arrays share their bytes between variables: keep and give copies
	var kept: Variant = _entries.get(key)
	if kept != null:
		return (kept as PackedByteArray).duplicate()
	var out: PackedByteArray = unpack.call()
	if out.is_empty():
		return out
	var size := out.size()
	for part: Variant in key:
		if part is PackedByteArray:
			size += (part as PackedByteArray).size()
	if size > BUDGET:
		return out
	if _bytes + size > BUDGET:
		_entries.clear()
		_bytes = 0
	_entries[key.duplicate(true)] = out.duplicate()
	_bytes += size
	return out
