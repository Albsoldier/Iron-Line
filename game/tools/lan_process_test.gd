## Two Godot instances on this computer, run in CI:
##   godot --headless --path game --script res://tools/lan_process_test.gd
## This process hosts a LAN game. It starts a second Godot process
## (lan_process_client.gd) running the real game, which finds the host by discovery
## and joins it. The host changes settings, starts and ends a match, then closes the
## game; the client writes down what it saw, and this test checks it.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const NetworkManager := preload("res://scripts/network_manager.gd")
const LanLobby := preload("res://scripts/lan_lobby.gd")

const PORT := 27801
const DISCOVERY_PORT := 27802

var _failed := false
var _count := 0


func _initialize() -> void:
	load("res://scripts/lan_lobby.gd").countdown = 0  # (no "get ready" countdown: these tests fire at once)
	Settings.file = "user://test_lan_host_settings.cfg"
	Profile.file = "user://test_lan_host_profile.json"
	create_timer(180.0).timeout.connect(func() -> void:
		_fail("timed out: the test stopped part-way (see errors above)")
		quit(1))
	_run.call_deferred()


func _until(cond: Callable, seconds: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if cond.call():
			return true
		await process_frame
	return bool(cond.call())


func _run() -> void:
	var host := NetworkManager.new()
	host.game_port = PORT
	host.discovery_port = DISCOVERY_PORT
	# The real game's path for the lobby, so the other process's messages arrive.
	var main_stub := Node.new()
	main_stub.name = "Main"
	root.add_child(main_stub)
	main_stub.add_child(host)
	_check(host.host("Ana", LanLobby.default_settings()) == OK, "this process hosts a game")

	var result_path := ProjectSettings.globalize_path("user://test_lan_process_result.json")
	DirAccess.remove_absolute(result_path)
	var args := ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--script", "res://tools/lan_process_client.gd",
			"--", "--iron-line-port=%d" % PORT, "--iron-line-discovery-port=%d" % DISCOVERY_PORT, "--result=" + result_path]
	var pid := OS.create_process(OS.get_executable_path(), args)
	_check(pid > 0, "a second Godot process starts as a client (pid %d)" % pid)

	_check(await _until(func() -> bool: return host.lobby.players().size() == 2, 60.0), "the other process finds the game and joins")
	var names: Array = host.lobby.players().map(func(p: Dictionary) -> String: return String(p.name))
	_check(names == ["Ana", "Proc"], "the host's lobby lists both players (%s)" % str(names))
	_check(host.lobby.set_settings({"team_size": 3, "difficulty": "hard", "mode": "tdm"}) == "", "the host changes settings")
	await _until(func() -> bool: return false, 1.0)
	_check(host.lobby.start_match() == "", "the host starts the match")
	var match_id := String(host.lobby.last_match_config.get("match_id", ""))
	await _until(func() -> bool: return false, 1.5)
	host.lobby.end_match()
	await _until(func() -> bool: return false, 1.0)
	host.leave()
	_check(await _until(func() -> bool: return not OS.is_process_running(pid), 30.0), "the other process sees the game close and exits")

	var text := FileAccess.get_file_as_string(result_path)
	var r = JSON.parse_string(text) if text != "" else null
	_check(r is Dictionary, "it wrote what it saw")
	if r is Dictionary:
		print("  info client events: %s" % str(r.events))
		_check(r.found and r.joined, "it found the host by discovery and joined from the list")
		_check(r.names == ["Ana", "Proc"], "its lobby showed both players (%s)" % str(r.names))
		_check(r.settings.get("team_size") == 3.0 and r.settings.get("difficulty") == "hardened", "it received the host's settings")
		_check(r.match_id == match_id and match_id != "", "it received the same match (%s)" % match_id)
		_check(r.authority_off and r.no_match_built, "as a client it is not the gameplay authority and built no match of its own")
		_check(r.back_in_lobby, "it went back to the lobby when the match ended")
		_check(r.end_reason == "The host closed the game.", "it was told the host closed the game (%s)" % r.end_reason)
	DirAccess.remove_absolute(result_path)
	print("")
	if _failed:
		print("LAN PROCESS TEST FAILED")
		quit(1)
	else:
		print("lan process test passed: %d checks" % _count)
		quit(0)


func _check(ok: bool, what: String) -> void:
	_count += 1
	if ok:
		print("  ok   " + what)
	else:
		_fail(what)


func _fail(what: String) -> void:
	_failed = true
	print("  FAIL " + what)
