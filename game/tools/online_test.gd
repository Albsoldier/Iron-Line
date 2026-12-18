## Online test: the game against a running API Worker (CI starts one locally with
## `wrangler dev --local`). Needs IRON_LINE_API_URL, e.g. http://127.0.0.1:8787:
##   IRON_LINE_API_URL=http://127.0.0.1:8787 godot --headless --path game --script res://tools/online_test.gd
## Checks creating an account (bringing offline progress), match XP from the server,
## the cloud save of settings (newer wins), signing out and in, wrong passwords,
## staying signed in after a restart, and the profile screen.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const Account := preload("res://scripts/account.gd")
const Progression := preload("res://scripts/progression.gd")

var _failed := false
var _count := 0
var main


func _initialize() -> void:
	Settings.file = "user://test_online_settings.cfg"
	Profile.file = "user://test_online_profile.json"
	Account.file = "user://test_online_account.cfg"
	for f in [Settings.file, Profile.file, Account.file]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(f))
	create_timer(300.0).timeout.connect(func() -> void:
		_fail("timed out: the test stopped part-way (see errors above)")
		quit(1))
	_run.call_deferred()


func _run() -> void:
	if OS.get_environment("IRON_LINE_API_URL") == "":
		_fail("IRON_LINE_API_URL is not set: start the Worker (server/README.md) and set it")
		quit(1)
		return
	# Progress made offline before having an account.
	var offline = Profile.new()
	offline.set_from({"xp": 300, "matches": 3, "wins": 2, "losses": 1, "kills": 30, "deaths": 12, "headshots": 6})
	offline.save()
	Settings.load_settings()
	Settings.fov = 97.0
	Settings.save_settings()

	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(5)
	var acc = main.account
	_check(acc.online_available() and not acc.signed_in, "the server is configured; not signed in yet")

	# Health
	var h: Dictionary = await acc.api.call_api(HTTPClient.METHOD_GET, "/api/health", null, false)
	_check(h.ok, "the server answers")

	# Create an account: offline progress comes along, settings go to the cloud.
	var user := "t%d" % (Time.get_ticks_usec() % 100000000)
	var bad: Dictionary = await acc.create_account("x", "short")
	_check(not bad.ok and bad.error == "bad_username", "a bad username is refused (%s)" % bad.error)
	var made: Dictionary = await acc.create_account(user, "correct horse")
	_check(made.ok and acc.signed_in and acc.username == user, "creates an account and signs in")
	_check(acc.profile.xp == 300 and acc.profile.matches == 3, "progress made offline moves into the new account (xp %d)" % acc.profile.xp)
	var save: Dictionary = await acc.api.call_api(HTTPClient.METHOD_GET, "/api/save")
	_check(save.ok and save.data.save != null and is_equal_approx(float(save.data.save.data.fov), 97.0), "settings are saved online")
	var cfg := ConfigFile.new()
	cfg.load(Account.file)
	_check(String(cfg.get_value("account", "token", "")).length() > 30, "the session is remembered on this device")

	# A match: the server works out the XP.
	var m := {"mode": "tdm", "difficulty": "hard", "result": "win", "kills": 8, "deaths": 2, "headshots": 3}
	var r: Dictionary = await acc.report_match(m)
	_check(r.online and int(r.xp_gained) == Progression.xp_for_match(m), "a match is recorded online, same XP as the game works out (%s)" % r.xp_gained)
	_check(acc.profile.xp == 300 + Progression.xp_for_match(m) and acc.profile.matches == 4, "the profile is the server's (xp %d)" % acc.profile.xp)
	var before_unlocks := Progression.unlocks_for_level(Progression.level_for_xp(300))
	var after_unlocks := Progression.unlocks_for_level(Progression.level_for_xp(acc.profile.xp))
	var expect_new := after_unlocks.filter(func(u: String) -> bool: return u not in before_unlocks)
	_check(r.level_up and Array(r.new_unlocks) == expect_new and not expect_new.is_empty(), "level ups and unlocks come back from the server (%s)" % [r.new_unlocks])
	# The server can't be reached: the match waits on this device, then is sent.
	var real_url: String = acc.api.base_url
	acc.api.base_url = "http://127.0.0.1:9"  # nothing listens there
	var waiting: Dictionary = await acc.report_match(m)
	_check(not waiting.online and String(waiting.note).contains("next time") and acc.profile.pending.size() == 1, "unreachable: the match waits on this device, with a note")
	_check(acc.profile.matches == 5, "and already counts here")
	acc.api.base_url = real_url
	await acc.refresh()
	_check(acc.profile.pending.is_empty() and acc.profile.matches == 5, "when the server is back it is sent, counted once (%d matches)" % acc.profile.matches)
	var me: Dictionary = await acc.api.call_api(HTTPClient.METHOD_GET, "/api/me")
	_check(int(me.data.profile.matches) == 5 and int(me.data.profile.xp) == acc.profile.xp, "the server has it too")

	# The profile screen when signed in
	main.back_to_menu()
	main.hud.open_profile()
	await _frames(3)
	_check(_all_text(main.hud._profile_box).contains("Signed in as " + user), "the profile screen shows who is signed in")
	main.hud.close_profile()

	# Restart: a new account object finds the session and the server's profile.
	var xp_now: int = acc.profile.xp
	var acc2 = Account.new()
	root.add_child(acc2)
	await acc2.changed
	_check(acc2.signed_in and acc2.username == user and acc2.profile.xp == xp_now, "after a restart you're still signed in")
	acc2.queue_free()

	# Sign out, wrong password, sign in again.
	acc.sign_out()
	await _frames(2)
	cfg = ConfigFile.new()
	cfg.load(Account.file)
	_check(not acc.signed_in and String(cfg.get_value("account", "token", "")) == "", "signing out forgets the session")
	var wrong: Dictionary = await acc.sign_in(user, "wrong horse")
	_check(not wrong.ok and wrong.error == "wrong_login", "a wrong password is refused")
	_check(main.hud.friendly_error(wrong.error) == "Wrong username or password.", "with a clear message")

	# Settings changed on another device (newer) come down when signing in.
	var later := Settings.saved_at + 60_000
	var other: Dictionary = await acc.api.call_api(HTTPClient.METHOD_POST, "/api/login", {"username": user, "password": "correct horse"}, false)
	var tmp_token := String(other.data.token)
	var keep: String = acc.api.token
	acc.api.token = tmp_token
	var d := Settings.to_dict()
	d.fov = 104.0
	await acc.api.call_api(HTTPClient.METHOD_PUT, "/api/save", {"saved_at": later, "data": d})
	acc.api.token = keep
	var ok: Dictionary = await acc.sign_in(user, "correct horse")
	_check(ok.ok and acc.signed_in and acc.profile.xp == xp_now, "signing in again brings back the same profile")
	_check(is_equal_approx(Settings.fov, 104.0) and Settings.saved_at == later, "newer settings from another device are applied (fov %.0f)" % Settings.fov)

	main.queue_free()
	await process_frame
	print("")
	if _failed:
		print("ONLINE TEST FAILED")
		quit(1)
	else:
		print("online test passed: %d checks" % _count)
		quit(0)


func _all_text(node: Node) -> String:
	var out := ""
	for c in node.find_children("*", "Label", true, false):
		out += String(c.text) + "\n"
	return out


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _check(ok: bool, what: String) -> void:
	_count += 1
	if ok:
		print("  ok   " + what)
	else:
		_fail(what)


func _fail(what: String) -> void:
	_failed = true
	print("  FAIL " + what)
