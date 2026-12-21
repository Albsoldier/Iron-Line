## Iron Line launcher: verifying and repairing the installed game, offline
## (docs/PHASE_8_WINDOWS_RELEASE.md).
##
## Verify: IronLine.exe and IronLine.pck are compared (size, SHA-256, the .exe's
## version) with the release's version manifest: the one the launcher recorded after
## its last update (user://updates/installed_manifest.json), or else manifest.json
## beside the game, which every release package carries.
##
## Repair: the player chooses the release ZIP they installed from (the portable
## package or the update package). Only IronLine.exe and IronLine.pck are taken from
## it, at the top of the ZIP or in its one top folder; anything else in it is left
## alone. Both must match the manifest exactly (size and SHA-256, before and after
## unpacking) and the .exe must say the manifest's version. Then the updater's own
## install runs: a journal, a checked backup, a swap, a check, and a rollback on any
## failure. Player data (%APPDATA%\IronLine) is never touched.
extends RefCounted

const Manifest = preload("res://scripts/manifest.gd")
const GameInstall = preload("res://scripts/game_install.gd")
const Updater = preload("res://scripts/updater.gd")

const LOCAL_MANIFEST := "manifest.json"
const RECORDED_MANIFEST := "user://updates/installed_manifest.json"


## The manifest to check the game folder against: {"ok", "manifest", "source"} or
## {"ok": false, "message"}.
static func manifest_for(game_dir: String) -> Dictionary:
	var installed := GameInstall.read_exe_version(GameInstall.exe_path(game_dir))
	var candidates := [[RECORDED_MANIFEST, "the launcher's record of its last update"],
			[game_dir.path_join(LOCAL_MANIFEST), "manifest.json beside the game"]]
	var first_error := ""
	for c in candidates:
		var r := read_manifest(String(c[0]))
		if not r.ok:
			if first_error == "" and FileAccess.file_exists(String(c[0])):
				first_error = r.message
			continue
		if installed == "" or String(r.manifest.version) == installed:
			return {"ok": true, "manifest": r.manifest, "source": c[1]}
	if first_error != "":
		return {"ok": false, "message": first_error}
	return {"ok": false, "message": "There is no version manifest to check against: manifest.json isn't beside IronLine.exe. Reinstall from the release ZIP, which includes it."}


## Reads and checks a version manifest's shape (version and the two game files).
static func read_manifest(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "message": "%s is missing." % path.get_file()}
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (data is Dictionary):
		return {"ok": false, "message": "%s isn't readable (damaged?)." % path.get_file()}
	var v := String(data.get("version", ""))
	if v.split(".").size() != 3 or not v.replace(".", "").is_valid_int():
		return {"ok": false, "message": "%s has no valid version." % path.get_file()}
	var files = data.get("files", [])
	if not (files is Array):
		return {"ok": false, "message": "%s lists no files." % path.get_file()}
	var seen := {}
	for e in files:
		if not (e is Dictionary) or not Updater.GAME_FILES.has(String(e.get("path", ""))):
			return {"ok": false, "message": "%s lists an unexpected file." % path.get_file()}
		var sha := String(e.get("sha256", ""))
		if sha.length() != 64 or not sha.is_valid_hex_number() or int(e.get("size", -1)) <= 0:
			return {"ok": false, "message": "%s has a bad size or checksum." % path.get_file()}
		seen[String(e.path)] = true
	if seen.size() != Updater.GAME_FILES.size():
		return {"ok": false, "message": "%s doesn't list both game files." % path.get_file()}
	return {"ok": true, "manifest": data}


## {"ok", "version", "source", "problems": [String], "message"}.
static func verify(game_dir: String) -> Dictionary:
	var why := GameInstall.check_folder(game_dir)
	if why == "no_folder":
		return {"ok": false, "problems": ["the game folder doesn't exist"], "message": "Choose the game folder in Settings first."}
	var mr := manifest_for(game_dir)
	if not mr.ok:
		return {"ok": false, "problems": [], "message": mr.message}
	var m: Dictionary = mr.manifest
	var problems := []
	for e in m.files:
		var p := game_dir.path_join(String(e.path))
		if not FileAccess.file_exists(p):
			problems.append("%s is missing" % e.path)
			continue
		var f := FileAccess.open(p, FileAccess.READ)
		var size := f.get_length() if f != null else -1
		f = null
		if size != int(e.size):
			problems.append("%s has the wrong size (%d bytes, expected %d)" % [e.path, size, int(e.size)])
		elif Manifest.file_sha256(p) != String(e.sha256):
			problems.append("%s is damaged or changed (its checksum doesn't match)" % e.path)
	var version := GameInstall.read_exe_version(GameInstall.exe_path(game_dir))
	if problems.is_empty() and version != String(m.version):
		problems.append("IronLine.exe says version %s, not %s" % [version if version != "" else "unknown", m.version])
	var ok := problems.is_empty()
	var message := ("Iron Line %s is installed correctly: both game files match the release." % m.version) if ok else \
			("Problems found:\n- " + "\n- ".join(problems) + "\n\nPress Repair and choose the Iron Line %s release ZIP to fix them. Your profile and settings are not affected." % m.version)
	return {"ok": ok, "version": String(m.version), "source": mr.source, "problems": problems, "message": message}


## Repairs the game folder from a release ZIP. Blocking (run it on a thread).
## {"ok", "outcome", "message"}.
static func repair_from_zip(zip_path: String, game_dir: String, data_root: String, journal := "") -> Dictionary:
	var mr := manifest_for(game_dir)
	if not mr.ok:
		return {"ok": false, "outcome": "no_manifest", "message": mr.message}
	var m: Dictionary = mr.manifest
	var dir := Updater.zip_directory(zip_path)
	if not dir.ok:
		return {"ok": false, "outcome": "bad_zip", "message": "That file isn't a valid ZIP archive (%s). Nothing was changed." % dir.error}
	var plan := repair_plan(dir.entries.map(func(e: Dictionary) -> String: return String(e.name)))
	if not plan.ok:
		return {"ok": false, "outcome": "bad_contents", "message": "That ZIP isn't an Iron Line release (%s). Nothing was changed." % plan.error}
	var by_name := {}
	for e in dir.entries:
		by_name[String(e.name)] = e
	var expected := {}
	for e in m.files:
		expected[String(e.path)] = e
	for name in Updater.GAME_FILES:
		var e: Dictionary = by_name[String(plan.files[name])]
		if int(e.usize) != int(expected[name].size):
			return {"ok": false, "outcome": "wrong_version", "message": "%s in that ZIP isn't the one from Iron Line %s (wrong size). Choose the %s release ZIP. Nothing was changed." % [name, m.version, m.version]}
		if int(e.flags) & 1 or not int(e.method) in [0, 8]:
			return {"ok": false, "outcome": "bad_zip", "message": "%s in that ZIP can't be unpacked. Nothing was changed." % name}
	var staging := data_root.path_join("staging").path_join("repair-" + String(m.version))
	DirAccess.make_dir_recursive_absolute(staging)
	for name in Updater.GAME_FILES:
		var r := Updater.extract_entry(zip_path, by_name[String(plan.files[name])], staging.path_join(name))
		if not r.ok:
			_clear(staging)
			return {"ok": false, "outcome": "bad_zip", "message": "%s couldn't be unpacked (%s). Nothing was changed." % [name, r.error]}
		if String(r.sha256) != String(expected[name].sha256):
			_clear(staging)
			return {"ok": false, "outcome": "wrong_version", "message": "%s in that ZIP doesn't match Iron Line %s (checksum). Nothing was changed." % [name, m.version]}
	if GameInstall.read_exe_version(staging.path_join(GameInstall.EXE)) != String(m.version):
		_clear(staging)
		return {"ok": false, "outcome": "wrong_version", "message": "IronLine.exe in that ZIP isn't version %s. Nothing was changed." % m.version}
	# A missing game file: put the checked copy in place first (nothing to back up),
	# so the full install below can back up, swap and check both as usual.
	for name in Updater.GAME_FILES:
		var dest := game_dir.path_join(name)
		if not FileAccess.file_exists(dest):
			var tmp := dest + ".update"
			if not Updater._fs_copy(staging.path_join(name), tmp) or Manifest.file_sha256(tmp) != String(expected[name].sha256) \
					or not Updater._fs_replace(tmp, dest):
				DirAccess.remove_absolute(tmp)
				_clear(staging)
				return {"ok": false, "outcome": "install_failed", "message": "%s couldn't be written into the game folder (is it read-only, or full?)." % name}
	var r := Updater.install_files(game_dir, staging, data_root.path_join("backup"), m, -1, journal)
	_clear(staging)
	if not r.ok:
		return {"ok": false, "outcome": String(r.get("outcome", "install_failed")), "message": String(r.get("message", "The repair failed; the game files were put back as they were."))}
	return {"ok": true, "outcome": "repaired", "message": "Iron Line %s is repaired: both game files were replaced from the release and checked. Your profile and settings were not touched." % m.version}


## Like Updater.zip_plan(), but a full release ZIP may hold other files (the
## launcher, guides): only the two game files are taken, from the top or the one top
## folder. Unsafe names anywhere refuse the whole archive.
static func repair_plan(entries: Array) -> Dictionary:
	var files := {}
	var top := ""
	for raw in entries:
		var e := String(raw)
		if e == "" or e.length() > 260 or e.contains("\\") or e.begins_with("/") or e.contains(":") or e.contains("//"):
			return {"ok": false, "error": "an unsafe path"}
		var parts := e.trim_suffix("/").split("/")
		for p in parts:
			if p == ".." or p == "." or p == "":
				return {"ok": false, "error": "an unsafe path"}
		if parts.size() >= 2:
			if top == "":
				top = parts[0]
			elif top != parts[0]:
				return {"ok": false, "error": "more than one top folder"}
		var leaf := parts[parts.size() - 1]
		if Updater.GAME_FILES.has(leaf) and not e.ends_with("/") and parts.size() <= 2:
			if files.has(leaf):
				return {"ok": false, "error": "%s twice" % leaf}
			files[leaf] = e
	for name in Updater.GAME_FILES:
		if not files.has(name):
			return {"ok": false, "error": "%s isn't in it" % name}
	return {"ok": true, "files": files}


## The launcher records the manifest of each version it installs, for Verify.
static func record_manifest(m: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(RECORDED_MANIFEST.get_base_dir()))
	var f := FileAccess.open(RECORDED_MANIFEST, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(m, "  "))


static func _clear(dir: String) -> void:
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)
