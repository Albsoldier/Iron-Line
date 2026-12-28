## Headless test of local saves (profile_store.gd, safe_file.gd, settings.gd), run in CI:
##   godot --headless --path game --fixed-fps 60 --script res://tools/profile_store_test.gd
## Uses fixture files: a missing profile, version 1 files (with and without the old
## online "pending" queue), truncated and garbage files with and without a backup,
## an interrupted write, a file from a newer version, out-of-range values, daily
## backup rotation, damaged settings, and checks that account.cfg is never touched.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const ProfileStore := preload("res://scripts/profile_store.gd")
const Progression := preload("res://scripts/progression.gd")

const DIR := "user://store_test"

var _failed := false
var _count := 0


func _initialize() -> void:
	Settings.file = DIR + "/settings.cfg"
	_run.call_deferred()


func _run() -> void:
	_new_profile()
	_v1_with_pending()
	_v1_without_pending()
	_truncated_with_backup()
	_garbage_without_backup()
	_interrupted_write()
	_newer_version()
	_v2_migration()
	_unknown_keys_kept()
	_validation()
	_daily_backups()
	_match_round_trip()
	_settings_recovery()
	await _account_cfg_untouched()
	print("")
	if _failed:
		print("PROFILE STORE TEST FAILED")
		quit(1)
	else:
		print("profile store test passed: %d checks" % _count)
		quit(0)


# --- fixtures -----------------------------------------------------------------------

func _fresh(name: String) -> String:
	_wipe(DIR)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	var path := DIR + "/" + name + ".json"
	Profile.file = path
	return path


func _wipe(dir: String) -> void:
	var abs := ProjectSettings.globalize_path(dir)
	if not DirAccess.dir_exists_absolute(abs):
		return
	for sub in DirAccess.get_directories_at(abs):
		_wipe(dir.path_join(sub))
	for f in DirAccess.get_files_at(abs):
		DirAccess.remove_absolute(abs.path_join(f))
	DirAccess.remove_absolute(abs)


func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _read(path: String) -> String:
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""


func _corrupt_copies(path: String) -> Array:
	var stem := path.get_file()
	return Array(DirAccess.get_files_at(ProjectSettings.globalize_path(path.get_base_dir()))).filter(
			func(f: String) -> bool: return f.begins_with(stem + ".corrupt-"))


const V1 := '{"xp":300,"matches":3,"wins":2,"draws":0,"losses":1,"kills":30,"deaths":12,"headshots":6,"pending":[{"mode":"tdm","difficulty":"hard","result":"win","kills":8,"deaths":2,"headshots":3}]}'


# --- cases --------------------------------------------------------------------------

func _new_profile() -> void:
	var path := _fresh("p_new")
	var p = Profile.load_profile()
	_check(p.source == "new" and p.level() == 1 and p.notice == "", "no file: a new profile at level 1, no warning")
	_check(p.profile_id.length() == 32 and p.profile_id.is_valid_hex_number(), "it gets a random id")
	_check(p.save() and FileAccess.file_exists(path), "it saves")
	var data: Dictionary = JSON.parse_string(_read(path))
	_check(int(data.version) == ProfileStore.VERSION and data.has("stats") and data.has("progress") and data.has("weapons") and data.has("loadouts")
			and not data.has("pending"), "as the current version (weapon progress, loadouts), with no online queue")
	_check(not FileAccess.file_exists(path + ".tmp"), "no temporary file is left behind")
	p.xp = 50
	p.save()
	var bak: Dictionary = JSON.parse_string(_read(path + ".bak"))
	_check(int(bak.xp) == 0 and int(JSON.parse_string(_read(path)).xp) == 50, "the previous save is kept as .bak")


func _v1_with_pending() -> void:
	var path := _fresh("p_v1")
	_write(path, V1)
	Settings.camo = "desert"  # version 1 kept the camo in settings.cfg
	var p = Profile.load_profile()
	_check(p.source == "migrated", "a version 1 file is migrated")
	# (XP: x5 onto the Phase 7 scale, then onto the Phase 19 table at the same level.)
	_check(p.xp == Progression.migrate_v4_xp(1500) and p.level() == 3 and p.matches == 3 and p.wins == 2 and p.kills == 30 and p.headshots == 6,
			"the totals are kept, and the level (xp %d, level %d, matches %d)" % [p.xp, p.level(), p.matches])
	_check(p.camo == "desert", "the camo moves from the settings into the profile")
	_check(_read(path.get_basename() + ".v1.json") == V1, "the original is kept exactly, as .v1.json")
	_check(_read(path) == V1, "nothing is written until the next save")
	p.save()
	var data: Dictionary = JSON.parse_string(_read(path))
	_check(int(data.version) == ProfileStore.VERSION and not data.has("pending") and int(data.stats.matches) == 3,
			"saved as the current version: pending dropped, not counted twice")
	p.xp += 10
	p.save()
	_check(_read(path.get_basename() + ".v1.json") == V1, "the .v1.json copy is never replaced")
	Settings.camo = "woodland"


func _v1_without_pending() -> void:
	var path := _fresh("p_v1b")
	_write(path, '{"xp":120,"matches":1,"wins":1,"kills":5,"deaths":0,"headshots":1}')
	var p = Profile.load_profile()
	_check(p.source == "migrated" and p.xp == Progression.migrate_v4_xp(600) and p.level() == 2 and p.matches == 1 and p.draws == 0,
			"a version 1 file without pending also migrates (level 2 kept: %d XP)" % p.xp)


func _truncated_with_backup() -> void:
	var path := _fresh("p_trunc")
	var p = Profile.load_profile()
	p.xp = 700
	p.save()
	p.xp = 900
	p.save()  # .bak now has 700, the file 900
	var good := _read(path)
	_write(path, good.left(good.length() / 2))  # cut off, as by a crash
	var q = Profile.load_profile()
	_check(q.source == "backup" and q.xp == 700, "a truncated file: the last good copy is used (xp %d)" % q.xp)
	_check(q.notice.contains("damaged") and q.notice.contains("backup"), "with a message for the player")
	var copies := _corrupt_copies(path)
	_check(copies.size() == 1 and _read(DIR + "/" + copies[0]) == good.left(good.length() / 2), "the damaged file is kept, unchanged")
	q.save()
	_check(int(JSON.parse_string(_read(path)).xp) == 700, "saving again writes a good file")


func _garbage_without_backup() -> void:
	var path := _fresh("p_garbage")
	_write(path, "this is not json {{{")
	var p = Profile.load_profile()
	_check(p.source == "new" and p.xp == 0, "garbage and no backup: a new profile")
	_check(p.notice.contains("new profile") and _corrupt_copies(path).size() == 1, "the damaged file is kept and the player told")
	_write(path, "")
	var e = Profile.load_profile()
	_check(e.source == "new", "an empty file counts as damaged too")


func _interrupted_write() -> void:
	var path := _fresh("p_tmp")
	var p = Profile.load_profile()
	p.xp = 450
	p.save()
	# A write stopped after the old file was removed and before the rename.
	DirAccess.rename_absolute(ProjectSettings.globalize_path(path), ProjectSettings.globalize_path(path + ".tmp"))
	var q = Profile.load_profile()
	_check(q.source == "tmp" and q.xp == 450, "an interrupted write: the finished temporary file is used")


func _newer_version() -> void:
	var path := _fresh("p_new_version")
	var text := '{"version": 99, "xp": 2500, "stats": {"matches": 20, "wins": 12}, "name": "Ada", "future_thing": [1, 2]}'
	_write(path, text)
	var p = Profile.load_profile()
	_check(p.read_only and p.xp == 2500 and p.name == "Ada", "a newer version's file is read")
	_check(p.notice.contains("newer version"), "with a message")
	p.xp = 9999
	_check(not p.save() and _read(path) == text, "and never overwritten")


func _v2_migration() -> void:
	var path := _fresh("p_v2")
	var text := JSON.stringify({"version": 2, "xp": 250, "name": "Ada",
			"stats": {"matches": 2, "wins": 1, "draws": 0, "losses": 1, "kills": 9, "deaths": 4, "headshots": 2},
			"recent": [{"at": 1700000000, "mode": "tdm", "difficulty": "normal", "result": "win", "kills": 6, "deaths": 1, "headshots": 2, "xp": 180},
				{"at": 1700000500, "mode": "ffa", "difficulty": "easy", "result": "loss", "kills": 3, "deaths": 3, "headshots": 0, "xp": 70}]})
	_write(path, text)
	var p = Profile.load_profile()
	_check(p.source == "migrated" and p.xp == Progression.migrate_v4_xp(1250) and p.level() == 3,
			"a version 2 file is migrated: XP x5, then onto the 50-level table, keeps the level (%d XP, level %d)" % [p.xp, p.level()])
	_check(p.matches == 2 and p.kills == 9 and p.name == "Ada", "the totals and the name are kept")
	_check(p.recent.size() == 2 and int(p.recent[0].xp) == 900 and String(p.recent[0].match_id) != ""
			and String(p.recent[0].match_id) != String(p.recent[1].match_id), "history XP is scaled and each match gets an id")
	_check(p.best_rank == Progression.rank_index_for_xp(p.xp), "the highest rank starts at the current rank")
	_check(_read(path.get_basename() + ".v2.json") == text, "the original is kept exactly, as .v2.json")
	p.save()
	var data: Dictionary = JSON.parse_string(_read(path))
	_check(int(data.version) == ProfileStore.VERSION and int(data.xp) == Progression.migrate_v4_xp(1250), "saved as the current version, converted once")
	var again = Profile.load_profile()
	_check(again.source != "migrated" and again.xp == Progression.migrate_v4_xp(1250), "loading again doesn't convert a second time")
	_check(_read(path.get_basename() + ".v2.json") == text, "the .v2.json copy is never replaced")


func _unknown_keys_kept() -> void:
	var path := _fresh("p_extra")
	_write(path, '{"version": 2, "xp": 10, "stats": {}, "cosmetics": {"camo": "woodland"}, "mod_data": {"a": 1}}')
	var p = Profile.load_profile()
	p.save()
	var data: Dictionary = JSON.parse_string(_read(path))
	_check(data.has("mod_data") and int(data.mod_data.a) == 1, "keys this version doesn't know are kept")


func _validation() -> void:
	var path := _fresh("p_bad_values")
	# (A current-version file: an older one would first be converted, Phase 19.)
	_write(path, JSON.stringify({"version": 4, "xp": 99999999, "name": "  Way too long a name\u0007 for anyone  ",
			"stats": {"matches": 1, "wins": 4, "draws": 0, "losses": 0, "kills": 2, "deaths": -5, "headshots": 9},
			"cosmetics": {"camo": "pink"}, "recent": [1, "x", {"kills": 1}], "profile_id": "nope"}))
	var p = Profile.load_profile()
	_check(p.xp == Progression.max_xp(), "XP is capped")
	_check(p.deaths == 0 and p.matches >= p.wins + p.draws + p.losses and p.headshots <= p.kills, "totals are made consistent")
	_check(p.camo == "woodland", "an unknown camo falls back to woodland")
	_check(p.name.length() <= p.NAME_MAX and not p.name.contains("\u0007"), "the name is cleaned (%s)" % p.name)
	_check(p.recent.size() == 1, "bad match entries are dropped")
	_check(p.profile_id.length() == 32, "a bad id is replaced")


func _daily_backups() -> void:
	var path := _fresh("p_daily")
	var dir := DIR + "/backups"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	for d in range(1, 10):
		_write(dir + "/p_daily-2026-01-%02d.json" % d, "{}")
	var p = Profile.load_profile()
	p.save()
	var today := "p_daily-%s.json" % Time.get_date_string_from_system()
	var files := Array(DirAccess.get_files_at(ProjectSettings.globalize_path(dir))).filter(func(f: String) -> bool: return f.begins_with("p_daily-"))
	_check(today in files, "a backup of today is made")
	_check(files.size() == ProfileStore.DAILY_BACKUPS, "only the last %d days are kept (%d)" % [ProfileStore.DAILY_BACKUPS, files.size()])
	var first := _read(dir + "/" + today)
	p.xp = 123
	p.save()
	_check(_read(dir + "/" + today) == first, "one backup a day: later saves don't replace it")


func _match_round_trip() -> void:
	_fresh("p_match")
	var p = Profile.load_profile()
	var m := {"mode": "tdm", "difficulty": "normal", "result": "win", "kills": 7, "deaths": 2, "headshots": 2}
	var res: Dictionary = p.apply_match(m)
	_check(int(res.xp_gained) == Progression.xp_for_match(m), "XP follows the unchanged rules")
	p.save()
	var q = Profile.load_profile()
	_check(q.xp == p.xp and q.matches == 1 and q.recent.size() == 1 and int(q.recent[0].kills) == 7, "the match and its history are saved and read back")
	for i in 25:
		q.apply_match(m)
	_check(q.recent.size() == Profile.RECENT_MAX, "the history keeps the last %d matches" % Profile.RECENT_MAX)


func _settings_recovery() -> void:
	_wipe(DIR)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	Settings.notice = ""
	Settings.fov = 100.0
	Settings.save_settings()
	Settings.fov = 105.0
	Settings.save_settings()  # .bak has 100
	_write(Settings.file, "[video\nfov=oops")
	Settings.fov = 90.0
	Settings.load_settings()
	_check(is_equal_approx(Settings.fov, 100.0), "damaged settings: the backup is used (fov %.0f)" % Settings.fov)
	_check(Settings.notice.contains("damaged") and _corrupt_copies(Settings.file).size() == 1, "and the damaged file kept")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.file + ".bak"))
	_write(Settings.file, "garbage]]]")
	Settings.fov = 90.0
	Settings.load_settings()
	_check(is_equal_approx(Settings.fov, 90.0), "no good copy at all: defaults stay")


## The old online session file is never read, changed or deleted.
func _account_cfg_untouched() -> void:
	var path := "user://account.cfg"
	var existed := FileAccess.file_exists(path)
	var before := _read(path)
	if not existed:
		_write(path, "[account]\ntoken=\"test-token\"\nusername=\"tester\"\n")
		before = _read(path)
	Settings.file = DIR + "/settings_main.cfg"
	_fresh("p_main")
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 10:
		await process_frame
	main.play("range", "normal")
	for i in 10:
		await process_frame
	main.record_match({"mode": "tdm", "difficulty": "easy", "result": "draw", "kills": 1, "deaths": 1, "headshots": 0})
	main.queue_free()
	await process_frame
	_check(FileAccess.file_exists(path) and _read(path) == before, "account.cfg is left exactly as it was")
	if not existed:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	_wipe(DIR)


func _check(ok: bool, what: String) -> void:
	_count += 1
	if ok:
		print("  ok   " + what)
	else:
		_fail(what)


func _fail(what: String) -> void:
	_failed = true
	print("  FAIL " + what)
