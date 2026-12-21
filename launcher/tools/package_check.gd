## The launcher against a real release package (tools/package_windows.sh output):
##   godot --headless --path launcher --script res://tools/package_check.gd -- --release=<build/release> --work=<empty dir>
## Copies the portable folder's game files into a folder with spaces and non-English
## characters, then: the installed version is read from IronLine.exe; Verify passes;
## a damaged IronLine.pck is found and repaired from the real portable ZIP; the real
## update package passes every check the updater makes before installing (size,
## SHA-256, contents, the .exe's version) against the real manifest.
extends SceneTree

const Repair = preload("res://scripts/repair.gd")
const GameInstall = preload("res://scripts/game_install.gd")
const Updater = preload("res://scripts/updater.gd")
const Manifest = preload("res://scripts/manifest.gd")

var _passed := 0
var _total := 0


func _initialize() -> void:
	var release := ""
	var work := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--release="):
			release = a.trim_prefix("--release=")
		elif a.begins_with("--work="):
			work = a.trim_prefix("--work=")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Repair.RECORDED_MANIFEST))
	var m: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(release.path_join("manifest.json")))
	var v := String(m.version)
	var portable := release.path_join("IronLine-%s-windows" % v)
	var game := work.path_join("Program Files Été/Iron Line 鉄線")
	DirAccess.make_dir_recursive_absolute(game)
	for f in ["IronLine.exe", "IronLine.pck", "manifest.json"]:
		DirAccess.copy_absolute(portable.path_join(f), game.path_join(f))
	_check("folder_ok", GameInstall.check_folder(game) == "", game)
	_check("installed_version", GameInstall.read_exe_version(GameInstall.exe_path(game)) == v, GameInstall.read_exe_version(GameInstall.exe_path(game)))
	_check("launcher_version_stamped", GameInstall.read_exe_version(portable.path_join("IronLineLauncher.exe")) != "", "")
	var r := Repair.verify(game)
	_check("verify_real_package", r.ok, String(r.message))
	# Damage the .pck (same size), then repair from the real portable ZIP.
	var f := FileAccess.open(game.path_join("IronLine.pck"), FileAccess.READ_WRITE)
	f.seek(4096)
	var b := f.get_8()
	f.seek(4096)
	f.store_8(b ^ 0xFF)
	f = null
	r = Repair.verify(game)
	_check("damage_found", not r.ok, str(r.get("problems", [])))
	var data := work.path_join("launcher data")
	r = Repair.repair_from_zip(release.path_join("IronLine-%s-windows.zip" % v), game, data, data.path_join("journal.json"))
	_check("repair_from_portable_zip", r.ok and Repair.verify(game).ok, String(r.message))
	r = Repair.repair_from_zip(release.path_join("IronLine-%s-windows-x86_64.zip" % v), game, data, "")
	_check("repair_from_update_zip", r.ok, String(r.message))
	# The update package, as the updater would check it before installing.
	var mf := m.duplicate(true)
	if String(mf.package.url) == "":
		mf.package.url = "https://downloads.example.test/iron-line/windows/stable/%s/IronLine-%s-windows-x86_64.zip" % [v, v]
	var parsed := Manifest.parse(JSON.stringify(mf), PackedStringArray(["downloads.example.test"]))
	_check("manifest_valid_for_launcher", parsed.get("ok", false), str(parsed.get("error", parsed.get("reason", ""))))
	var p := Updater.prepare_package(release.path_join("IronLine-%s-windows-x86_64.zip" % v), m, work.path_join("staging"))
	_check("update_package_accepted", p.ok, String(p.get("message", "")))
	print("PACKAGE_CHECK_DONE %d/%d" % [_passed, _total])
	quit(0 if _passed == _total else 1)


func _check(name: String, ok: bool, info: String) -> void:
	_total += 1
	if ok:
		_passed += 1
	print("PACKAGE_CHECK %s %s %s" % [name, "PASS" if ok else "FAIL", info.replace("\n", " ")])
