## The client half of lan_process_test.gd: a second Godot process running the real
## game. It opens the LAN screen, finds the host by discovery, joins it from the list,
## and writes what it saw to a result file for the host's test to check.
## Arguments (after --): --iron-line-port=N --iron-line-discovery-port=N --result=path
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")

var _result_path := ""
var _result := {"found": false, "joined": false, "names": [], "settings": {}, "match_id": "",
		"authority_off": false, "no_match_built": false, "back_in_lobby": false, "end_reason": "", "events": []}


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--result="):
			_result_path = arg.get_slice("=", 1)
	Settings.file = "user://test_lan_client_settings.cfg"
	Profile.file = "user://test_lan_client_profile.json"
	for path in [Settings.file, Profile.file]:
		for ext in ["", ".tmp", ".bak"]:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path + ext))
	create_timer(90.0).timeout.connect(func() -> void:
		_note("timed out")
		_finish())
	_run.call_deferred()


func _run() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 10:
		await process_frame
	main.profile.name = "Proc"
	main.open_lan()  # the network manager reads the ports from the command line
	var net = main.network
	var lobby = net.lobby
	lobby.match_starting.connect(func(cfg: Dictionary) -> void:
		_result.match_id = String(cfg.get("match_id", ""))
		_result.authority_off = not main.authority.is_authority
		_result.no_match_built = main.skirmish == null and not main.lan_match_running()
		_note("match started"))
	lobby.match_finished.connect(func() -> void:
		_result.back_in_lobby = not lobby.in_match()
		_note("back in lobby"))
	net.session_ended.connect(func(reason: String) -> void:
		_result.end_reason = reason
		_note("session ended: " + reason)
		_finish())
	net.connection_failed.connect(func(reason: String) -> void:
		_note("failed: " + reason)
		_finish())

	# Find the host through discovery, then join it from the list.
	var found := []
	for i in 600:
		found = net.discovery.game_list()
		if not found.is_empty():
			break
		await process_frame
	if found.is_empty():
		_note("no game found")
		_finish()
		return
	_result.found = true
	_note("found %s at %s:%d" % [found[0].name, found[0].address, int(found[0].port)])
	main.lan_menu.join_game(found[0])
	for i in 600:
		if lobby.joined:
			break
		await process_frame
	_result.joined = lobby.joined
	_note("joined" if lobby.joined else "didn't join")
	# Keep recording the lobby as it changes, until the host closes the game.
	lobby.changed.connect(func() -> void:
		if not lobby.players().is_empty():
			_result.names = lobby.players().map(func(p: Dictionary) -> String: return String(p.name))
			_result.settings = lobby.settings().duplicate())
	_result.names = lobby.players().map(func(p: Dictionary) -> String: return String(p.name))
	_result.settings = lobby.settings().duplicate()


func _note(text: String) -> void:
	_result.events.append(text)
	print("[client] " + text)


func _finish() -> void:
	if _result_path != "":
		var f := FileAccess.open(_result_path, FileAccess.WRITE)
		f.store_string(JSON.stringify(_result))
		f.close()
	quit(0)
