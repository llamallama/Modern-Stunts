class_name SafeWrite
## Refuses to write or remove a file that is a symbolic link: a downloaded folder
## may hold a link named like a game file that points outside the game folders.


## True when the file `path` itself is a symbolic link. Folders are not tested.
static func is_link(path: String) -> bool:
	var here := DirAccess.open(path.get_base_dir())
	return here != null and here.is_link(path.get_file())


## True when any of `paths` (empty ones are skipped) is a link.
static func any_link(paths: Array) -> bool:
	for p: String in paths:
		if not p.is_empty() and is_link(p):
			return true
	return false
