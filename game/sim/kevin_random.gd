class_name KevinRandom
extends RefCounted
## get_kevinrandom (seg002): the original's global byte generator.

## g_kevinrandom_seed: "kevin", which the original then advances by a
## timing-dependent amount at start-up (random_wait); here it is not.
var _seed := PackedByteArray([107, 101, 118, 105, 110, 0])


## get_kevinrandom: a byte.
func random() -> int:
	_seed[4] = (_seed[4] + _seed[5]) & 0xFF
	_seed[3] = (_seed[3] + _seed[4]) & 0xFF
	_seed[2] = (_seed[2] + _seed[3]) & 0xFF
	_seed[1] = (_seed[1] + _seed[2]) & 0xFF
	_seed[0] = (_seed[0] + _seed[1]) & 0xFF
	for i in range(5, -1, -1):
		_seed[i] = (_seed[i] + 1) & 0xFF
		if _seed[i] != 0:
			break
	return _seed[0]
