## Verify and Repair (scripts/repair.gd), headless:
##   godot --headless --path launcher --script res://tools/repair_test.gd -- --dir=<packages from make_test_packages.py> --work=<empty dir>
## (tools/run_repair_test.sh does both.) The game folder is in a path with spaces and
## non-English characters. A stand-in %APPDATA%\IronLine must come through unchanged.
extends SceneTree

const Repair = preload("res://scripts/repair.gd")
const Manifest = preload("res://scripts/manifest.gd")
const GameInstall = preload("res://scripts/game_install.gd")

var _pkgs := ""
var _work := ""
var _passed := 0
var _total := 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			_pkgs = a.trim_prefix("--dir=")
		elif a.begins_with("--work="):
			_work = a.trim_prefix("--work=")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Repair.RECORDED_MANIFEST))
	var game := _work.path_join("Jeux Été/Iron Line 游戏 0.2")
	var appdata := _work.path_join("AppData Roaming/IronLine")
	DirAccess.make_dir_recursive_absolute(game)
	DirAccess.make_dir_recursive_absolute(appdata)
	_write(appdata.path_join("profile.json"), '{"version": 3, "xp": 1234}')
	_write(appdata.path_join("settings.cfg"), "[audio]\nvolume=0.5\n")
	var before_data := _snapshot(appdata)
	var exe := FileAccess.get_file_as_bytes(_pkgs.path_join("new_IronLine.exe"))
	var pck := FileAccess.get_file_as_bytes(_pkgs.path_join("new_IronLine.pck"))
	var old_exe := FileAccess.get_file_as_bytes(_pkgs.path_join("installed/IronLine.exe"))
	var old_pck := FileAccess.get_file_as_bytes(_pkgs.path_join("installed/IronLine.pck"))
	var version := GameInstall.read_exe_version(_pkgs.path_join("new_IronLine.exe"))
	_store(game.path_join("IronLine.exe"), exe)
	_store(game.path_join("IronLine.pck"), pck)
	var m := {"schema": 1, "product": "iron-line", "version": version, "files": [
		{"path": "IronLine.exe", "size": exe.size(), "sha256": _sha(exe)},
		{"path": "IronLine.pck", "size": pck.size(), "sha256": _sha(pck)}]}
	_write(game.path_join("manifest.json"), JSON.stringify(m))

	# Verify.
	_check("unicode_path_found", GameInstall.check_folder(game) == "", game)
	var v := Repair.verify(game)
	_check("verify_ok", v.ok and v.version == version, String(v.message))
	var good_pck := pck.duplicate()
	pck.append(7)
	_store(game.path_join("IronLine.pck"), pck)
	v = Repair.verify(game)
	_check("verify_wrong_size", not v.ok and str(v.problems).contains("wrong size"), str(v.problems))
	pck = good_pck.duplicate()
	pck[100] = pck[100] ^ 0xFF
	_store(game.path_join("IronLine.pck"), pck)
	v = Repair.verify(game)
	_check("verify_damaged", not v.ok and str(v.problems).contains("damaged"), str(v.problems))
	_check("verify_says_how_to_fix", String(v.message).contains("Repair") and String(v.message).contains("profile"), String(v.message))
	DirAccess.remove_absolute(game.path_join("IronLine.pck"))
	v = Repair.verify(game)
	_check("verify_missing", not v.ok and str(v.problems).contains("missing"), str(v.problems))

	# Repair from a full (portable) release ZIP: the launcher, guides and all.
	var portable := _work.path_join("IronLine-portable test.zip")
	_zip(portable, {"IronLine-%s-windows/" % version: PackedByteArray(),
		"IronLine-%s-windows/IronLine.exe" % version: exe,
		"IronLine-%s-windows/IronLine.pck" % version: good_pck,
		"IronLine-%s-windows/IronLineLauncher.exe" % version: PackedByteArray([1, 2, 3]),
		"IronLine-%s-windows/README.txt" % version: "readme".to_utf8_buffer(),
		"IronLine-%s-windows/docs/LAN_GUIDE.txt" % version: "lan".to_utf8_buffer()})
	var data_root := _work.path_join("launcher data")
	var r := Repair.repair_from_zip(portable, game, data_root, data_root.path_join("journal.json"))
	_check("repair_missing_file", r.ok, String(r.message))
	v = Repair.verify(game)
	_check("verified_after_repair", v.ok, String(v.message))
	_check("only_game_files_taken", not FileAccess.file_exists(game.path_join("IronLineLauncher.exe")) and not FileAccess.file_exists(game.path_join("README.txt")), "")
	# A damaged file, repaired from the plain update package layout (files at the top).
	pck = good_pck.duplicate()
	pck[5] = pck[5] ^ 0x55
	_store(game.path_join("IronLine.pck"), pck)
	var flat := _work.path_join("flat.zip")
	_zip(flat, {"IronLine.exe": exe, "IronLine.pck": good_pck})
	r = Repair.repair_from_zip(flat, game, data_root, data_root.path_join("journal.json"))
	_check("repair_damaged_file", r.ok and Repair.verify(game).ok, String(r.message))
	_check("no_journal_left", not FileAccess.file_exists(data_root.path_join("journal.json")), "")

	# Refusals: the wrong version, unsafe names, not a release. Nothing changes.
	pck = good_pck.duplicate()
	pck[9] = pck[9] ^ 0x11
	_store(game.path_join("IronLine.pck"), pck)
	var damaged_sha := _sha(pck)
	var wrong := _work.path_join("wrong version.zip")
	_zip(wrong, {"IronLine-0.1.0/IronLine.exe": old_exe, "IronLine-0.1.0/IronLine.pck": old_pck})
	r = Repair.repair_from_zip(wrong, game, data_root, "")
	_check("refuses_other_version", not r.ok and r.outcome == "wrong_version", String(r.message))
	var unsafe := _work.path_join("unsafe.zip")
	_zip(unsafe, {"../IronLine.exe": exe, "IronLine.pck": good_pck})
	r = Repair.repair_from_zip(unsafe, game, data_root, "")
	_check("refuses_unsafe_names", not r.ok and r.outcome == "bad_contents", String(r.message))
	var other := _work.path_join("other.zip")
	_zip(other, {"photos/cat.jpg": PackedByteArray([1, 2])})
	r = Repair.repair_from_zip(other, game, data_root, "")
	_check("refuses_other_zip", not r.ok and r.outcome == "bad_contents", String(r.message))
	_write(_work.path_join("not a zip.zip"), "hello")
	r = Repair.repair_from_zip(_work.path_join("not a zip.zip"), game, data_root, "")
	_check("refuses_non_zip", not r.ok and r.outcome == "bad_zip", String(r.message))
	_check("refusals_change_nothing", Manifest.file_sha256(game.path_join("IronLine.pck")) == damaged_sha, "")

	# No manifest anywhere: a clear message.
	DirAccess.remove_absolute(game.path_join("manifest.json"))
	v = Repair.verify(game)
	_check("no_manifest_message", not v.ok and String(v.message).contains("manifest.json"), String(v.message))
	# The launcher's own record (after an update) is used when it matches.
	Repair.record_manifest(m)
	_store(game.path_join("IronLine.pck"), good_pck)
	v = Repair.verify(game)
	_check("recorded_manifest_used", v.ok and String(v.source).contains("launcher"), String(v.source))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Repair.RECORDED_MANIFEST))

	_check("player_data_untouched", _snapshot(appdata) == before_data, str(_snapshot(appdata).keys()))
	print("REPAIR_TEST_DONE %d/%d" % [_passed, _total])
	quit(0 if _passed == _total else 1)


func _check(name: String, ok: bool, info: String) -> void:
	_total += 1
	if ok:
		_passed += 1
	print("REPAIR_TEST %s %s %s" % [name, "PASS" if ok else "FAIL", info.replace("\n", " ")])


func _sha(b: PackedByteArray) -> String:
	var c := HashingContext.new()
	c.start(HashingContext.HASH_SHA256)
	c.update(b)
	return c.finish().hex_encode()


func _store(path: String, b: PackedByteArray) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(b)


func _write(path: String, s: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(s)


func _zip(path: String, entries: Dictionary) -> void:
	var z := ZIPPacker.new()
	z.open(path)
	for name in entries:
		z.start_file(name)
		if not String(name).ends_with("/"):
			z.write_file(entries[name])
		z.close_file()
	z.close()


func _snapshot(dir: String) -> Dictionary:
	var out := {}
	for f in DirAccess.get_files_at(dir):
		out[f] = Manifest.file_sha256(dir.path_join(f))
	return out
