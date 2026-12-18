## Starts the game: loads settings, builds the chosen mode (the training ground or
## an arena match) with the gameplay authority, the player and the HUD, and handles
## mouse capture, pausing and the end of a match (the browser needs a click before it
## lets a page lock the mouse pointer).
##
## Every mode runs through a gameplay authority (game_authority.gd), as a LAN host
## will; combat_presenter.gd shows its effects, and local_input.gd drives this
## computer's player.
extends Node3D

const Settings := preload("res://scripts/settings.gd")
const RangeLevel := preload("res://scripts/range_level.gd")
const ArenaLevel := preload("res://scripts/arena_level.gd")
const Skirmish := preload("res://scripts/skirmish.gd")
const PlayerScript := preload("res://scripts/player.gd")
const Hud := preload("res://scripts/hud.gd")
const MatchSettings := preload("res://scripts/match_settings.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const Profile := preload("res://scripts/profile.gd")
const GameAuthority := preload("res://scripts/game_authority.gd")
const CombatPresenter := preload("res://scripts/combat_presenter.gd")
const LocalInput := preload("res://scripts/local_input.gd")

const MODES := ["range", "arena"]

var mode := "range"
var difficulty := "normal"
## The arena match's settings (match_settings.gd).
var match_settings: Dictionary = MatchSettings.defaults()
var level: Node3D
## Decides all combat (game_authority.gd); rebuilt with each mode.
var authority: GameAuthority
var presenter: CombatPresenter
var player: PlayerScript
var skirmish: Skirmish  # only in the arena
var hud: Hud
## This computer's player profile (profile.gd), loaded at start-up.
var profile
## What the last match earned: {xp_gained, level_up, new_unlocks, saved, note}.
var last_match_progress := {}
var playing := false
## True once a game has been started (the menu then offers "Continue").
var started := false
## Browsers lock the pointer a moment after the request, or refuse it: only pause
## for a lost mouse once the game has really had it.
var _had_capture := false
var _capture_wait := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Settings.load_settings()
	Settings.ensure_input_map()
	match_settings = MatchSettings.sanitize(Settings.match_settings)
	match_settings.player_plays = true
	if Settings.match_settings.is_empty():
		match_settings.difficulty = Settings.difficulty
	difficulty = match_settings.difficulty
	_build_environment()
	profile = Profile.load_profile()
	hud = Hud.new()
	hud.name = "Hud"
	hud.main = self
	add_child(hud)
	load_mode("range")
	_set_state("start")


## Builds a mode from scratch: "range" (training ground) or "arena" (bots).
func load_mode(new_mode: String, new_difficulty := "") -> void:
	if new_difficulty != "":
		difficulty = new_difficulty
	mode = new_mode
	for node in [skirmish, player, level, presenter, authority]:
		if node != null and is_instance_valid(node):
			remove_child(node)
			node.queue_free()
	skirmish = null

	authority = GameAuthority.new()
	authority.name = "Authority"
	authority.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(authority)

	level = ArenaLevel.new() if mode == "arena" else RangeLevel.new()
	level.name = "Level"
	level.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(level)

	presenter = CombatPresenter.new()
	presenter.name = "Presenter"
	add_child(presenter)
	presenter.bind(authority, level)

	player = PlayerScript.new()
	player.name = "Player"
	player.process_mode = Node.PROCESS_MODE_PAUSABLE
	player.position = level.spawn_point
	player.rotation.y = level.spawn_yaw
	player.loadout = WeaponData.RANGE_LOADOUT if mode == "range" else WeaponData.loadout(match_settings.primary)
	player.camo = profile.worn_camo()
	add_child(player)
	var input := LocalInput.new()
	input.name = "LocalInput"
	player.add_child(input)
	player.weapon.infinite_reserve = mode == "range"

	if mode == "arena":
		match_settings.difficulty = difficulty
		skirmish = Skirmish.new()
		skirmish.name = "Skirmish"
		skirmish.process_mode = Node.PROCESS_MODE_PAUSABLE
		skirmish.setup(level, player, match_settings)
		add_child(skirmish)
		skirmish.match_over.connect(_on_match_over)
	hud.bind(player, skirmish)
	_set_state("playing" if playing else "start")


## From the menu: play a mode (rebuilt fresh) at a difficulty. The arena uses the
## current match settings.
func play(new_mode: String, new_difficulty: String) -> void:
	Settings.difficulty = new_difficulty
	load_mode(new_mode, new_difficulty)
	start_playing()


## Starts a new arena match with these settings (match_settings.gd), and remembers them.
func play_match(settings: Dictionary) -> void:
	match_settings = MatchSettings.sanitize(settings)
	# Weapons not unlocked yet fall back to the rifle.
	if not profile.has_unlock("weapon", match_settings.primary):
		match_settings.primary = "rifle"
	var remembered := match_settings.duplicate()
	remembered.erase("player_plays")  # a bots-only match is for tests; the menu always plays
	Settings.match_settings = remembered
	Settings.difficulty = match_settings.difficulty
	play("arena", match_settings.difficulty)


func _on_match_over(_result: Dictionary) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	last_match_progress = {}
	_set_state("ended")
	if skirmish.settings.player_plays:
		last_match_progress = record_match(skirmish.player_match_report())
		hud.show_progress(last_match_progress)


## Counts a finished match in this computer's profile and saves it.
## Returns {xp_gained, level_up, new_unlocks, saved, note}.
func record_match(report: Dictionary) -> Dictionary:
	var res: Dictionary = profile.apply_match(report)
	res.saved = profile.save()
	res.note = "" if res.saved else (
			"Progress isn't saved: this profile belongs to a newer version of Iron Line." if profile.read_only
			else "Your progress couldn't be saved.")
	return res


func back_to_menu() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_set_state("start")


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

	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-52.0), deg_to_rad(35.0), 0.0)
	sun.light_energy = 0.95
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 70.0
	sun.shadow_blur = 1.5
	add_child(sun)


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
	Settings.save_settings()
	get_tree().quit()


func _set_state(state: String) -> void:
	playing = state == "playing"
	if player != null:
		player.input_enabled = playing
	get_tree().paused = not playing
	hud.show_state(state)


func _unhandled_input(event: InputEvent) -> void:
	if hud.is_end_screen_open():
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
	if not playing or player.scripted or DisplayServer.get_name() == "headless":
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
		Settings.save_settings()

