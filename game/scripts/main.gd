## Starts the game: loads settings, builds the chosen mode (the training ground or
## an arena match) with the gameplay authority, the player and the HUD, and handles
## mouse capture, pausing and the end of a match (the browser needs a click before it
## lets a page lock the mouse pointer).
##
## Every mode runs through a gameplay authority (game_authority.gd), as a LAN host
## does; combat_presenter.gd shows its effects, and local_input.gd drives this
## computer's player.
##
## LAN (desktop only): the LAN screen (lan_menu.gd) and session (network_manager.gd)
## are created the first time they're opened. In a LAN match the host builds the
## match from the lobby's approved settings and runs it (the gameplay authority); a
## client builds only what it needs to show it: the map, its own predicted player,
## and the others as puppets (net_match.gd). LAN matches don't pause.
extends Node3D

const AttachmentPanel := preload("res://scripts/dev/attachment_panel.gd")
const ProgressionDev := preload("res://scripts/dev/progression_dev.gd")
const ProgressionPanel := preload("res://scripts/dev/progression_panel.gd")
const WeaponMaterials := preload("res://scripts/weapons/weapon_materials.gd")
const Settings := preload("res://scripts/settings.gd")
const RangeLevel := preload("res://scripts/range_level.gd")
const ArenaLevel := preload("res://scripts/arena_level.gd")
const Weather := preload("res://scripts/weather.gd")
const MapCatalog := preload("res://scripts/map_catalog.gd")
const Skirmish := preload("res://scripts/skirmish.gd")
const ProgressPreview := preload("res://scripts/progress_preview.gd")
const Loadouts := preload("res://scripts/loadouts.gd")
const PlayerScript := preload("res://scripts/player.gd")
const Hud := preload("res://scripts/hud.gd")
const MatchSettings := preload("res://scripts/match_settings.gd")
const Adaptive := preload("res://scripts/adaptive_difficulty.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const Profile := preload("res://scripts/profile.gd")
const GameAuthority := preload("res://scripts/game_authority.gd")
const CombatPresenter := preload("res://scripts/combat_presenter.gd")
const LocalInput := preload("res://scripts/local_input.gd")
const NetMatch := preload("res://scripts/net_match.gd")
const NetCombat := preload("res://scripts/net_combat.gd")
const Graphics := preload("res://scripts/graphics.gd")
const EnvironmentKit := preload("res://scripts/environment_kit.gd")
const Benchmark := preload("res://scripts/benchmark.gd")
const Ambience := preload("res://scripts/ambience.gd")
const Sfx := preload("res://scripts/sfx.gd")
const UI := preload("res://scripts/ui_theme.gd")
const LAN_NOTE := "LAN match: bots are run by the host."
## LAN: after a respawn, other players can't hurt you for this long (seconds).
const LAN_SPAWN_PROTECTION := 1.0

const MODES := ["range", "arena"]

var mode := "range"
var difficulty := "regular"
## The arena match's settings (match_settings.gd).
var match_settings: Dictionary = MatchSettings.defaults()
var level: Node3D
## Phase 23: the weather of the map loaded (weather.gd id).
var weather := "clear"
## The world's environment and sun (graphics.gd adjusts them).
var environment: Environment
var sun: DirectionalLight3D
## Decides all combat (game_authority.gd); rebuilt with each mode.
var authority: GameAuthority
var presenter: CombatPresenter
var player: PlayerScript
var skirmish: Skirmish  # only in the arena
var hud: Hud
## The development attachment panel when open (Phase 16, dev/attachment_panel.gd).
var attachment_panel: AttachmentPanel
## The development progression panel when open (Phase 19, dev/progression_panel.gd).
var progression_panel: ProgressionPanel
## This computer's player profile (profile.gd), loaded at start-up.
var profile
## What the last match earned: {xp_gained, level_up, new_unlocks, saved, note}.
var last_match_progress := {}
## The in-match progression preview (Phase 19), for the HUD's notices.
var progress_preview: ProgressPreview
var playing := false
## True once a game has been started (the menu then offers "Continue").
var started := false
var _collect_wait := 1.0
## Browsers lock the pointer a moment after the request, or refuse it: only pause
## for a lost mouse once the game has really had it.
var _had_capture := false
var _capture_wait := 0.0

## LAN: the session and its screen (null until first opened), whether the LAN screen
## is showing, and the settings of the LAN match being played (host).
var network
var lan_menu
var lan_open := false
var _lan_match := {}
## The LAN match's approved configuration, and its synchronisation (null otherwise).
var _lan_config := {}
var net_match: NetMatch
var net_combat: NetCombat
## A LAN client's view of the match for the HUD (net_match_view.gd).
var lan_view
## True while this computer shows a LAN match as a client.
var lan_client_match := false
## How long the last profile save took (ms), for measurements.
var last_save_msec := 0.0
var _quitting := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Settings.load_settings()
	Settings.apply_video_at_start()
	get_window().theme = UI.theme()  # the interface's look, for every screen (Phase 12)
	Settings.ensure_input_map()
	Sfx.load_all()  # (about 25 ms, once: no loading in the middle of a fight)
	match_settings = MatchSettings.sanitize(Settings.match_settings)
	match_settings.player_plays = true
	if Settings.match_settings.is_empty():
		match_settings.difficulty = Settings.difficulty
	difficulty = match_settings.difficulty
	_build_environment()
	# Phase 19: development builds can use an isolated test profile (the progression
	# tools refuse any other).
	if ProgressionDev.enabled() and "--iron-line-dev-profile" in OS.get_cmdline_user_args():
		Profile.file = ProgressionDev.DEV_PROFILE
	profile = Profile.load_profile()
	apply_active_loadout()  # (Phase 20: the menu's weapons come from the active loadout)
	hud = Hud.new()
	hud.name = "Hud"
	hud.main = self
	add_child(hud)
	EnvironmentKit.use_map(String(match_settings.get("map", "compound")))
	if Benchmark.requested():
		var bench := Benchmark.new()  # `-- --iron-line-benchmark`: measure, report, quit
		bench.main = self
		add_child(bench)
	load_mode("range")
	_set_state("start")


## Builds a mode from scratch: "range" (training ground) or "arena" (bots).
## `lan_role`: "host" builds a LAN match it runs; "client" builds a LAN match it only
## shows (no match rules, the gameplay authority off).
func load_mode(new_mode: String, new_difficulty := "", lan_role := "") -> void:
	if network != null and network.is_client() and lan_role != "client":
		push_error("A LAN client doesn't run matches: the host does.")
		return
	if new_difficulty != "":
		difficulty = new_difficulty
	mode = new_mode
	for node in [net_combat, net_match, skirmish, player, level, presenter, authority]:
		if node != null and is_instance_valid(node):
			remove_child(node)
			node.queue_free()
	skirmish = null
	net_match = null
	net_combat = null
	lan_view = null

	authority = GameAuthority.new()
	authority.name = "Authority"
	# Single player and a LAN host run the simulation; a LAN client never does.
	authority.is_authority = lan_role != "client" and (network == null or not network.is_client())
	authority.spawn_protection = LAN_SPAWN_PROTECTION if lan_role == "host" else 0.0
	authority.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(authority)

	var arena_settings: Dictionary = _lan_match if not _lan_match.is_empty() else match_settings
	# The map (Phase 13: the match's choice; map_catalog.gd).
	level = MapCatalog.make_level(String(arena_settings.get("map", "compound"))) if mode == "arena" else RangeLevel.new()
	level.name = "Level"
	level.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(level)
	# Phase 23: the match's weather (its setting, or the map's default), fixed for the
	# match; the training ground is always clear.
	weather = Weather.resolve(String(arena_settings.get("weather", "map")), MapCatalog.weather_of(String(arena_settings.get("map", "compound")))) \
			if mode == "arena" else "clear"
	level.add_child(Weather.make_node(weather, level.indoor_boxes if "indoor_boxes" in level else []))
	# Phase 23: the interactive environment is decided by the authority (a LAN client
	# applies what the host sends).
	if level.get("interactive") != null:
		level.interactive.authority = lan_role != "client"
	# Wind, room tone in the map's buildings, its machines' hum (Phase 11).
	if mode == "arena":
		level.add_child(Ambience.new(true, level.indoor_boxes, level.hum_points))
	else:
		level.add_child(Ambience.new(false))
	_apply_map_atmosphere()

	presenter = CombatPresenter.new()
	presenter.name = "Presenter"
	add_child(presenter)
	presenter.bind(authority, level)

	player = PlayerScript.new()
	player.name = "Player"
	player.process_mode = Node.PROCESS_MODE_PAUSABLE
	player.position = level.spawn_point
	player.rotation.y = level.spawn_yaw
	player.loadout = range_loadout() if mode == "range" else WeaponData.loadout(arena_settings.primary, arena_settings.get("sidearm", "pistol"))
	player.camo = profile.worn_camo()
	player.attachments.load_configs(profile.loadout_configs())  # (Phase 16) cleaned; (19) locked parts show the default; (20) the active loadout's
	add_child(player)
	var input := LocalInput.new()
	input.name = "LocalInput"
	player.add_child(input)
	player.weapon.infinite_reserve = mode == "range"

	if lan_role != "":
		net_match = NetMatch.new()
		net_match.main = self
		net_match.network = network
		net_match.is_host = lan_role == "host"
		net_combat = NetCombat.new()
		net_combat.main = self
		net_combat.net_match = net_match
		net_combat.is_host = lan_role == "host"
		if lan_role == "client":
			add_child(net_combat)  # before net_match says it's ready: events may follow at once
			lan_view = net_combat.make_view(arena_settings, String(_lan_config.get("match_id", "")))
			# Phase 13: the map's zones (the host sends their state) and the countdown.
			if lan_view.mode == "dom":
				lan_view.set_zones(level.zones, float(level.zone_radius))
			lan_view.set_countdown(float(arena_settings.get("countdown", 0)))
			authority.combat_enabled = lan_view.countdown_left <= 0.0
			add_child(net_match)
			lan_view.match_over.connect(_on_lan_client_over)
	if mode == "arena" and lan_role != "client":
		arena_settings.difficulty = difficulty
		skirmish = Skirmish.new()
		skirmish.name = "Skirmish"
		skirmish.process_mode = Node.PROCESS_MODE_PAUSABLE
		var others := []
		if lan_role == "host":
			add_child(net_match)
			others = net_match.host_spawn_remotes(_lan_config, level)
			skirmish.match_id = String(_lan_config.get("match_id", ""))  # the same id everywhere
			# The bots the lobby approved, by team; the host runs them (Phase 6).
			skirmish.bot_plan = _lan_config.get("bots", [])
			skirmish.spawn_bots = not skirmish.bot_plan.is_empty()
		skirmish.setup(level, player, arena_settings, others)
		add_child(skirmish)
		if level.get("interactive") != null:
			level.interactive.soldiers = skirmish.soldiers  # (doors open for them)
		if lan_role == "host":
			net_match.host_register_bots(skirmish.bots)
			add_child(net_combat)
			net_combat.bind_skirmish(skirmish)  # first, so clients hear the result before teardown
		skirmish.match_over.connect(_on_match_over)
		# Phase 19: notices as the player's events pass a level, a mastery level or an
		# unlock (a preview; the award is made once, at the end).
		if skirmish.settings.player_plays:
			progress_preview = ProgressPreview.new()
			progress_preview.start(profile, String(skirmish.difficulty))
			skirmish.progress_counted.connect(_on_progress_counted)
	hud.bind(player, lan_view if lan_role == "client" else skirmish)
	if mode == "arena":
		Sfx.ui(hud, "notify_start")
	_set_state("playing" if playing else "start")


## From the menu: play a mode (rebuilt fresh) at a difficulty. The arena uses the
## current match settings.
func play(new_mode: String, new_difficulty: String) -> void:
	_lan_match = {}
	Settings.difficulty = new_difficulty
	load_mode(new_mode, new_difficulty)
	start_playing()


## Starts a new arena match with these settings (match_settings.gd), and remembers them.
func play_match(settings: Dictionary) -> void:
	match_settings = MatchSettings.sanitize(settings)
	# Weapons not unlocked yet fall back to the rifle.
	if not profile.has_unlock("weapon", match_settings.primary):
		match_settings.primary = "rifle"
	if not profile.has_unlock("weapon", match_settings.sidearm):
		match_settings.sidearm = "pistol"
	# Phase 24: adaptive difficulty (single player; off unless the player turned it on).
	match_settings.bot_skill_at = Adaptive.skill_at(Settings, String(match_settings.difficulty)) if bool(match_settings.player_plays) else -1.0
	var remembered := match_settings.duplicate()
	remembered.erase("player_plays")  # a bots-only match is for tests; the menu always plays
	remembered.erase("bot_skill_at")
	Settings.match_settings = remembered
	Settings.difficulty = match_settings.difficulty
	play("arena", match_settings.difficulty)


func _on_progress_counted(soldier: Node) -> void:
	if soldier != player or progress_preview == null or skirmish == null:
		return
	for n in progress_preview.update(skirmish.report_for(player)):
		hud.notices.push(String(n.title), String(n.detail), UI.GOLD if n.kind in ["level", "challenge"] else UI.OLIVE_BRIGHT,
				String(n.get("extra", "")))


func _on_match_over(_result: Dictionary) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	last_match_progress = {}
	_set_state("ended")
	if skirmish.settings.player_plays:
		var report: Dictionary = skirmish.player_match_report()
		report.lan = lan_match_running()
		last_match_progress = record_match(report)
		# Phase 24: adaptive difficulty moves for the next match (never in LAN).
		if not report.lan and Settings.adaptive_range > 0:
			Adaptive.after_match(Settings, String(skirmish.difficulty), report)
			Settings.save_settings()
		hud.show_progress(last_match_progress)
	if lan_match_running():
		network.lobby.end_match()  # everyone back to the lobby
		_stop_net_match()


## Counts a completed match in this computer's profile, once (a match id already in
## the history is refused), and saves it. Returns profile.gd apply_match()'s result plus
## {saved, note}.
func record_match(report: Dictionary) -> Dictionary:
	# Phase 21: the loadout used (this computer's own choice, for the "different
	# loadouts" challenge; it can't change during a match).
	if not report.has("loadout"):
		report.loadout = String(profile.loadouts.get("active", ""))
	var res: Dictionary = profile.apply_match(report)
	if res.duplicate:
		res.saved = true
		res.note = "This match was already counted."
		return res
	var started := Time.get_ticks_usec()
	res.saved = profile.save()
	last_save_msec = (Time.get_ticks_usec() - started) / 1000.0
	res.note = "" if res.saved else (
			"Progress isn't saved: this profile belongs to a newer version of Iron Line." if profile.read_only
			else "Your progress couldn't be saved: Iron Line can't write to its save folder (%APPDATA%\\IronLine). Check the disk isn't full and the folder isn't read-only.")
	return res


## Left a LAN match before it ended: counted as abandoned, no XP.
func _abandon_lan_match() -> void:
	profile.record_abandoned()
	profile.save()


func back_to_menu() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if lan_client_match:
		if lan_view != null and lan_view.over:
			end_lan_client_match()  # the match is over: back to the lobby
		else:
			_abandon_lan_match()
			network.leave()  # leaving a running match leaves the LAN game
		return
	if network != null and network.is_online():
		# A LAN host leaving its match goes back to its lobby, with everyone else.
		if lan_match_running():
			_abandon_lan_match()
			network.lobby.end_match()
			_stop_net_match()
		_lan_match = {}
		open_lan()
		return
	# A match that can't be continued (it ended, or you left it) is unloaded: the
	# training ground goes back behind the menu, as at startup, and the match's map,
	# bots and textures are freed (Phase 14). A paused match stays for "Continue".
	var can_continue: bool = started and (mode != "arena" or (skirmish != null and not skirmish.over))
	if mode == "arena" and not can_continue:
		load_mode("range")
		started = false
	_set_state("start")


## "Play again" on the end screen: the same match, or a new LAN match from the lobby.
func play_again() -> void:
	if lan_client_match:
		back_to_menu()  # the host starts the next one
		return
	if network != null and network.is_host():
		var why: String = network.lobby.start_match()
		if why != "":
			open_lan()
		return
	play_match(match_settings)


# --- LAN ------------------------------------------------------------------------------

## LAN play needs the desktop build (the browser can't open UDP sockets).
func lan_available() -> bool:
	return load("res://scripts/network_manager.gd").is_supported()


## Shows the LAN screen: find or host games, or the lobby if in one.
func open_lan() -> void:
	if not lan_available():
		return
	if network == null:
		network = load("res://scripts/network_manager.gd").new()
		add_child(network)
		network.status_changed.connect(func(_s: int) -> void:
			# A LAN client is never the gameplay authority, even for the paused
			# training ground behind the menu.
			if authority != null and is_instance_valid(authority):
				authority.is_authority = not network.is_client() and not lan_client_match)
		network.lobby.match_finished.connect(func() -> void:
			# After a result, the end screen stays until the player leaves it.
			if lan_client_match and not (lan_view != null and lan_view.over):
				end_lan_client_match())
		network.session_ended.connect(_on_session_ended)
		lan_menu = load("res://scripts/lan_menu.gd").new()
		lan_menu.name = "LanMenu"
		lan_menu.main = self
		lan_menu.network = network
		add_child(lan_menu)
	lan_open = true
	_set_state("lan")
	lan_menu.open()


## Back to the main menu from the LAN screen (only when not in a lobby).
func close_lan() -> void:
	if network != null and network.is_online():
		network.leave()
	if lan_menu != null:
		lan_menu.close()
	lan_open = false
	_lan_match = {}
	_set_state("start")


## True while this computer is hosting a running LAN match.
func lan_match_running() -> bool:
	return network != null and network.is_host() and network.lobby.in_match() and not _lan_match.is_empty()


## True while a LAN match is on screen here (hosting or as a client): it never pauses.
func lan_live() -> bool:
	return lan_client_match or lan_match_running()


## The host starts the match the lobby approved: every player in it, no bots yet.
## Clients never call this.
func start_lan_match(config: Dictionary) -> void:
	if network == null or not network.is_host():
		return
	var m := MatchSettings.sanitize(config.get("match_settings", {}))
	m.player_plays = true
	m.primary = lan_primary()
	m.sidearm = lan_sidearm()
	_lan_match = m
	_lan_config = config
	if lan_menu != null:
		lan_menu.close()
	lan_open = false
	load_mode("arena", m.difficulty, "host")
	start_playing()
	hud.add_note(LAN_NOTE)


## A client shows the match the host started: the same map, its own player
## (predicted, placed by the host) and the other players.
func start_lan_client_match(config: Dictionary) -> void:
	if network == null or not network.is_client():
		return
	var m := MatchSettings.sanitize(config.get("match_settings", {}))
	m.player_plays = true
	m.primary = lan_primary()
	m.sidearm = lan_sidearm()
	_lan_match = m
	_lan_config = config
	lan_client_match = true
	if lan_menu != null:
		lan_menu.close()
	lan_open = false
	load_mode("arena", m.difficulty, "client")
	start_playing()
	hud.add_note(LAN_NOTE)


## The main weapon this player brings to a LAN match: the menu's choice, if unlocked
## in this computer's profile.
func lan_primary() -> String:
	var w: String = match_settings.get("primary", "rifle")
	return w if w in WeaponData.PRIMARIES and profile.has_unlock("weapon", w) else "rifle"


## The sidearm this player brings to a LAN match (Phase 18), the same way.
func lan_sidearm() -> String:
	var w: String = match_settings.get("sidearm", "pistol")
	return w if w in WeaponData.SIDEARMS and profile.has_unlock("weapon", w) else "pistol"


## Phase 20: the active loadout becomes the menu's weapon choice (what matches, LAN
## and the training ground use), as it can be used now. Called at start-up and after
## any loadout change; the profile is saved by whoever changed it.
func apply_active_loadout() -> void:
	var u: Dictionary = profile.usable_loadout()
	match_settings.primary = String(u.primary)
	match_settings.sidearm = String(u.secondary)
	var remembered: Dictionary = Settings.match_settings.duplicate()
	remembered.primary = match_settings.primary
	remembered.sidearm = match_settings.sidearm
	Settings.match_settings = remembered
	if hud != null:
		hud.loadout_changed()


## Phase 20: makes loadout `id` active (menus, the LAN lobby) and saves. "" when done.
func select_loadout(id: String) -> String:
	var why := Loadouts.set_active(profile.loadouts, id)
	if why != "":
		return why
	profile.save()
	apply_active_loadout()
	if lan_open and network != null and network.lobby != null and network.lobby.joined and not network.lobby.in_match():
		network.lobby.my_attachments = profile.loadout_configs()
		network.lobby.change_loadout(lan_primary(), lan_sidearm(), profile.loadout_configs())
	return ""


## The training ground's weapons: all six of the original set (keys 1 to 6), then the
## menu's chosen primary and sidearm if they aren't among them (Phase 18: try any
## weapon on the range).
func range_loadout() -> Array:
	var out: Array = WeaponData.RANGE_LOADOUT.duplicate()
	for w in [String(match_settings.get("primary", "rifle")), String(match_settings.get("sidearm", "pistol"))]:
		if w not in out and WeaponData.WEAPONS.has(w):
			out.append(w)
	return out


## A LAN client: the host ended the match. The result goes into this computer's own
## profile.
func _on_lan_client_over(_result: Dictionary) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_set_state("ended")
	last_match_progress = record_match(lan_view.report())
	hud.show_progress(last_match_progress)


## The host's match ended: back to the lobby (the map stays behind the menu).
func end_lan_client_match() -> void:
	lan_client_match = false
	_stop_net_match()
	_lan_match = {}
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	open_lan()


func _stop_net_match() -> void:
	if net_combat != null and is_instance_valid(net_combat):
		if net_combat.get_parent() == self:
			remove_child(net_combat)
		net_combat.queue_free()
	net_combat = null
	if net_match != null and is_instance_valid(net_match):
		if net_match.get_parent() == self:
			remove_child(net_match)  # stops at once, before the map goes
		net_match.queue_free()
	net_match = null


## "Main menu" from a LAN match's results (or mid-match): leave the LAN game and go
## back to single player. Leaving a match that is still running counts as abandoned.
func leave_lan_to_menu() -> void:
	if (lan_client_match and lan_view != null and not lan_view.over) or lan_match_running():
		_abandon_lan_match()
	var was_client := lan_client_match
	lan_client_match = false
	_stop_net_match()
	_lan_match = {}
	if network != null and network.is_online():
		network.leave()
	if lan_menu != null:
		lan_menu.close()
	lan_open = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if was_client or mode == "arena":
		load_mode("range")  # the LAN match's map isn't needed any more (Phase 14: the host's too)
	_set_state("start")


## The LAN session ended (we left, or the host closed or dropped).
func _on_session_ended(reason: String) -> void:
	if not lan_client_match and net_match == null:
		return
	lan_client_match = false
	_stop_net_match()
	_lan_match = {}
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	load_mode("range")  # offline again: back to the training ground behind the menu
	open_lan()
	lan_menu.show_reason(reason)


func _build_environment() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.24, 0.4, 0.66)
	sky_mat.sky_horizon_color = Color(0.6, 0.67, 0.74)
	sky_mat.ground_horizon_color = Color(0.6, 0.6, 0.58)
	sky_mat.ground_bottom_color = Color(0.3, 0.29, 0.27)
	sky_mat.sun_angle_max = 20.0
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.4
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.7, 0.72, 0.72)
	env.fog_density = 0.002
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)
	environment = env

	sun = DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-52.0), deg_to_rad(35.0), 0.0)
	sun.light_energy = 0.95
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 70.0
	sun.shadow_blur = 1.5
	add_child(sun)
	apply_graphics()


## Phase 9: graphics quality and the Compound's look (graphics.gd), applied now: the
## window (MSAA, shadow map), the sun's shadows, sky and atmosphere, shared
## materials, and the arena's dressing if it is loaded.
func apply_graphics() -> void:
	if sun == null:
		return
	Graphics.apply_viewport(get_viewport())
	Graphics.apply_sun_shadows(sun)
	_apply_map_atmosphere()
	EnvironmentKit.apply_quality()
	WeaponMaterials.apply_quality()
	if level != null and is_instance_valid(level) and level.has_method("apply_environment"):
		level.apply_environment()


## The shared sky, light and haze for the graphics settings, then the map's own touch
## (Phase 13: the woodland's fog, the district's haze; the Compound keeps the shared one).
func _apply_map_atmosphere() -> void:
	if sun == null:
		return
	Graphics.apply_atmosphere(environment, sun)
	if level != null and is_instance_valid(level) and level.has_method("adjust_atmosphere"):
		level.adjust_atmosphere(environment, sun)
	# Phase 23: the weather on top, then the Forward+ effects (Windows).
	Weather.apply(environment, sun, weather)
	Graphics.apply_effects(environment)


func start_playing() -> void:
	Settings.save_settings()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	started = true
	_had_capture = false
	_capture_wait = 2.0
	player.ignore_mouse_until = 1 << 62  # until the lock is confirmed in _process
	_set_state("playing")


func pause() -> void:
	if not playing:
		return
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_set_state("paused")


func quit_game() -> void:
	_before_quit()
	get_tree().quit()


## Closing the game (Quit, or the window's close button): a LAN match left before
## its end counts as abandoned, the others are told at once, settings are saved.
func _before_quit() -> void:
	if _quitting:
		return
	_quitting = true
	if (lan_client_match and lan_view != null and not lan_view.over) or lan_match_running():
		_abandon_lan_match()
	if network != null and network.is_online():
		network.shutdown_now()
	Settings.save_settings()


func _set_state(state: String) -> void:
	if state != "playing":
		close_attachment_panel()
		if player != null and is_instance_valid(player) and player.weapon != null:
			player.weapon.reset_ads()  # (Phase 17) no aimed view or scope under a menu
	if state != "lan" and lan_open and lan_menu != null:
		lan_menu.close()
		lan_open = false
	playing = state == "playing"
	if player != null:
		player.input_enabled = playing
	get_tree().paused = not playing and not lan_live()
	if state == "start":
		Sfx.stop_world(self)  # the main menu is silent (and nothing waits, paused, until quit)
	hud.show_state(state)


## Opens the development attachment panel: the player stops, the mouse is free.
func toggle_progression_panel() -> void:
	if progression_panel != null:
		progression_panel.queue_free()
		progression_panel = null
		return
	var layer := CanvasLayer.new()
	layer.layer = 20
	progression_panel = ProgressionPanel.new()
	layer.add_child(progression_panel)
	add_child(layer)
	progression_panel.setup(self)
	progression_panel.tree_exited.connect(func() -> void: layer.queue_free())


func open_attachment_panel() -> void:
	if attachment_panel != null or player == null:
		return
	attachment_panel = AttachmentPanel.new()
	attachment_panel.name = "AttachmentPanel"
	add_child(attachment_panel)
	attachment_panel.setup(self)
	player.input_enabled = false
	_had_capture = false
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close_attachment_panel() -> void:
	if attachment_panel == null:
		return
	attachment_panel.queue_free()
	attachment_panel = null
	if player != null:
		player.input_enabled = playing
	if playing and DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Phase 24: the development-only bot AI overlay (scripts/dev/ai_debug.gd), on or off.
func toggle_ai_debug() -> bool:
	if skirmish == null or not ProgressionDev.enabled():
		return false
	var old := skirmish.get_node_or_null("AiDebug")
	if old != null:
		old.queue_free()
		return false
	var d: Node3D = load("res://scripts/dev/ai_debug.gd").new()
	d.skirmish = skirmish
	skirmish.add_child(d)
	return true


func _unhandled_input(event: InputEvent) -> void:
	if hud.is_end_screen_open() or lan_open:
		return
	# The development progression panel (Phase 19): F9 in the menu or on the range.
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F9 \
			and ProgressionDev.enabled() and (not playing or mode == "range"):
		toggle_progression_panel()
		get_viewport().set_input_as_handled()
		return
	# The bot AI debug overlay (Phase 24): F10 in a match this game runs the bots of.
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F10 \
			and ProgressionDev.enabled() and playing and skirmish != null:
		toggle_ai_debug()
		get_viewport().set_input_as_handled()
		return
	# The development attachment panel (Phase 16): F8 on the training ground.
	if attachment_panel != null:
		if event.is_action_pressed("pause") or (event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F8):
			close_attachment_panel()
			get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F8 \
			and playing and mode == "range" and AttachmentPanel.enabled():
		open_attachment_panel()
		get_viewport().set_input_as_handled()
		return
	if hud.is_profile_open():
		if event.is_action_pressed("pause"):
			hud.close_profile()
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("pause"):
		if playing:
			pause()
		elif hud.is_pause_menu_open() or (hud.is_menu_open() and started):
			start_playing()
		get_viewport().set_input_as_handled()
	elif not playing and not hud.is_pause_menu_open() and event is InputEventJoypadButton and event.pressed:
		play(mode, difficulty)


func _process(delta: float) -> void:
	_collect_wait -= delta
	if _collect_wait <= 0.0:
		_collect_wait = 1.0
		EnvironmentKit.collect_stale()  # other maps' finished background loads (Phase 14)
	if not playing or player.scripted or DisplayServer.get_name() == "headless" or attachment_panel != null:
		return
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if not _had_capture:
			player.ignore_mouse_until = Time.get_ticks_msec() + 150
		_had_capture = true
	elif _had_capture:
		# In a browser, Esc releases the mouse without the game seeing the key: pause.
		pause()
	else:
		_capture_wait -= delta
		if _capture_wait <= 0.0:
			_set_state("start")  # the browser refused the pointer lock: ask for a click again


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and playing:
		pause()
	elif what == NOTIFICATION_WM_CLOSE_REQUEST:
		_before_quit()

