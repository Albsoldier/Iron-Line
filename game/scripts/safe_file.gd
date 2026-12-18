## Safe writing and reading of save files, so a crash or power cut never loses the
## last good copy.
##
## Writing `path`:
##   1. write path.tmp, close it, read it back and check it;
##   2. copy the current file to path.bak, if it's good (the last good copy);
##   3. replace path with path.tmp.
## Reading takes the first good one of path, path.tmp (a write interrupted after
## step 2), path.bak. A file that can't be read is kept as path.corrupt-<time>,
## never overwritten.
## Static: use it through `const SafeFile := preload("res://scripts/safe_file.gd")`.
extends RefCounted


## Writes `text` to `path` safely. `check(text) -> bool` says whether a text is a
## good file of this kind. Returns true when the new file is in place.
static func write_text(path: String, text: String, check: Callable) -> bool:
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	f.flush()
	f.close()
	var back := _read(tmp)
	if back != text or not check.call(back):
		DirAccess.remove_absolute(_abs(tmp))
		return false
	if FileAccess.file_exists(path):
		var current := _read(path)
		if check.call(current):
			_write_plain(path + ".bak", current)
		DirAccess.remove_absolute(_abs(path))
	return DirAccess.rename_absolute(_abs(tmp), _abs(path)) == OK


## The first good copy of `path`: {text, source ("file", "tmp", "backup" or ""),
## corrupt (the main file exists but isn't good)}.
static func read_good(path: String, check: Callable) -> Dictionary:
	var corrupt := false
	if FileAccess.file_exists(path):
		var text := _read(path)
		if check.call(text):
			return {"text": text, "source": "file", "corrupt": false}
		corrupt = true
	for alt in [[path + ".tmp", "tmp"], [path + ".bak", "backup"]]:
		if FileAccess.file_exists(alt[0]):
			var text := _read(alt[0])
			if check.call(text):
				return {"text": text, "source": alt[1], "corrupt": corrupt}
	return {"text": "", "source": "", "corrupt": corrupt}


## Keeps a copy of an unreadable `path` as path.corrupt-<unix time>. Returns its name.
static func keep_corrupt(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var bytes := FileAccess.get_file_as_bytes(path)
	var copy := "%s.corrupt-%d" % [path, int(Time.get_unix_time_from_system())]
	var f := FileAccess.open(copy, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_buffer(bytes)
	f.close()
	return copy.get_file()


## A copy that is written once and then never replaced.
static func write_once(path: String, text: String) -> void:
	if not FileAccess.file_exists(path):
		_write_plain(path, text)


static func exists_any(path: String) -> bool:
	return FileAccess.file_exists(path) or FileAccess.file_exists(path + ".tmp") or FileAccess.file_exists(path + ".bak")


static func _read(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var text := f.get_as_text()
	f.close()
	return text


static func _write_plain(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(text)
		f.close()


static func _abs(path: String) -> String:
	return ProjectSettings.globalize_path(path)
