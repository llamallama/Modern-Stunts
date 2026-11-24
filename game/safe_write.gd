class_name SafeWrite
## Refuses to write or remove through a symbolic link: a downloaded folder may
## hold a link named like a game file that points outside the game folders.


## True when `path`, or the folder holding it, is a symbolic link.
static func is_link(path: String) -> bool:
	var dir := path.get_base_dir()
	var parent := DirAccess.open(dir.get_base_dir())
	if parent != null and parent.is_link(dir.get_file()):
		return true
	var here := DirAccess.open(dir)
	return here != null and here.is_link(path.get_file())


## True when any of `paths` (empty ones are skipped) is or sits in a link.
static func any_link(paths: Array) -> bool:
	for p: String in paths:
		if not p.is_empty() and is_link(p):
			return true
	return false
