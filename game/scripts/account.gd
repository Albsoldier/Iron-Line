## The player's account and progress, online or not.
## - Offline (no server configured, signed out, or unreachable): progress is kept on
##   this device (profile.gd).
## - Signed in: the server keeps the real profile and works out the XP for each
##   match; settings are saved to the cloud and the newer copy wins.
## On first sign-in, progress made offline is imported into an empty account.
## Matches played while signed in but unable to reach the server wait in the profile
## ("pending") and are sent on the next start-up or sign-in.
## The session token is kept in user://account.cfg.
extends Node

const Api := preload("res://scripts/api.gd")
const Profile := preload("res://scripts/profile.gd")
const Settings := preload("res://scripts/settings.gd")

signal changed

const ACCOUNT_PATH := "user://account.cfg"

## Tests point this at their own file.
static var file := ACCOUNT_PATH

var api: Api
var profile  # profile.gd
var username := ""
var signed_in := false
var last_error := ""
var _pushed_saved_at := -1


func _ready() -> void:
	# Requests must finish while the game is paused (menus, the end screen).
	process_mode = Node.PROCESS_MODE_ALWAYS
	api = Api.new()
	api.name = "Api"
	add_child(api)
	profile = Profile.load_profile()
	var cfg := ConfigFile.new()
	if cfg.load(file) == OK:
		var token := String(cfg.get_value("account", "token", ""))
		if token != "":
			api.token = token
			username = String(cfg.get_value("account", "username", ""))
			signed_in = true
	if signed_in and api.is_configured():
		refresh()


func online_available() -> bool:
	return api.is_configured()


## Re-reads the profile from the server (after start-up, for example).
func refresh() -> void:
	var r: Dictionary = await api.call_api(HTTPClient.METHOD_GET, "/api/me")
	if r.ok:
		username = String(r.data.account.username)
		_use_server_profile(r.data.profile)
		await send_pending()
		await _sync_settings()
	elif r.status == 401:
		_forget_session()
	changed.emit()


func create_account(user: String, password: String) -> Dictionary:
	return await _enter("/api/register", user, password)


func sign_in(user: String, password: String) -> Dictionary:
	return await _enter("/api/login", user, password)


func _enter(path: String, user: String, password: String) -> Dictionary:
	last_error = ""
	var r: Dictionary = await api.call_api(HTTPClient.METHOD_POST, path, {"username": user, "password": password}, false)
	if not r.ok:
		last_error = r.error
		changed.emit()
		return r
	api.token = String(r.data.token)
	username = String(r.data.account.username)
	signed_in = true
	var cfg := ConfigFile.new()
	cfg.set_value("account", "token", api.token)
	cfg.set_value("account", "username", username)
	cfg.save(file)
	var server: Dictionary = r.data.profile
	if profile.has_progress() and int(server.get("matches", 0)) == 0 and int(server.get("xp", 0)) == 0:
		# Bring the progress made on this device into the new, empty account.
		var imported: Dictionary = await api.call_api(HTTPClient.METHOD_POST, "/api/profile/import", profile.to_dict())
		if imported.ok:
			server = imported.data.profile
	_use_server_profile(server)
	await send_pending()
	await _sync_settings()
	changed.emit()
	return r


func sign_out() -> void:
	if signed_in:
		api.call_api(HTTPClient.METHOD_POST, "/api/logout")  # no need to wait
	_forget_session()
	changed.emit()


func _forget_session() -> void:
	signed_in = false
	username = ""
	api.token = ""
	var cfg := ConfigFile.new()
	cfg.save(file)


func _use_server_profile(p: Dictionary) -> void:
	profile.set_from(p)
	# The local copy keeps waiting matches counted until the server has them.
	for m in profile.pending:
		profile.apply_match(m)
	profile.save()


## Sends matches that couldn't be sent earlier. Stops at the first that still can't.
func send_pending() -> void:
	while signed_in and not profile.pending.is_empty():
		var m: Dictionary = profile.pending[0]
		var r: Dictionary = await api.call_api(HTTPClient.METHOD_POST, "/api/matches", m)
		if r.status == 0 or r.status >= 500:
			return  # still unreachable: try again next time
		profile.pending.pop_front()
		if r.ok:
			_use_server_profile(r.data.profile)
		else:
			profile.save()  # refused (for example too many): dropped


## Records a finished match: {mode, difficulty, result, kills, deaths, headshots}.
## Returns {xp_gained, level_up, new_unlocks, online, note}.
func report_match(m: Dictionary) -> Dictionary:
	if signed_in and api.is_configured():
		var r: Dictionary = await api.call_api(HTTPClient.METHOD_POST, "/api/matches", m)
		if r.ok:
			_use_server_profile(r.data.profile)
			changed.emit()
			return {"xp_gained": int(r.data.xp_gained), "level_up": bool(r.data.level_up),
					"new_unlocks": r.data.new_unlocks, "online": true, "note": ""}
		if r.status == 0 or r.status >= 500:
			# Unreachable: count it here now and send it later.
			var waiting := _apply_locally(m)
			profile.pending.append(m)
			profile.save()
			waiting.note = "Couldn't reach the server: this match will be saved online next time."
			return waiting
		if r.status == 401:
			_forget_session()
			var local := _apply_locally(m)
			local.note = "You were signed out: this match was saved on this device."
			return local
		return {"xp_gained": 0, "level_up": false, "new_unlocks": [], "online": false,
				"note": "The server didn't count this match (%s)." % r.error}
	return _apply_locally(m)


func _apply_locally(m: Dictionary) -> Dictionary:
	var res: Dictionary = profile.apply_match(m)
	profile.save()
	changed.emit()
	res.online = false
	res.note = ""
	return res


## Sends the settings to the cloud if they changed since the last time.
func push_settings() -> void:
	if not signed_in or not api.is_configured() or Settings.saved_at == _pushed_saved_at:
		return
	_pushed_saved_at = Settings.saved_at
	await api.call_api(HTTPClient.METHOD_PUT, "/api/save", {"saved_at": Settings.saved_at, "data": Settings.to_dict()})


## After signing in: the newer copy of the settings wins.
func _sync_settings() -> void:
	var r: Dictionary = await api.call_api(HTTPClient.METHOD_GET, "/api/save")
	if not r.ok:
		return
	var save = r.data.get("save")
	if save is Dictionary and int(save.saved_at) > Settings.saved_at:
		Settings.from_dict(save.data)
		Settings.saved_at = int(save.saved_at)
		Settings.save_settings("", false)
		Settings.apply_audio()
		_pushed_saved_at = Settings.saved_at
	else:
		await push_settings()
