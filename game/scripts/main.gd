## Starts the game: loads settings, builds the training ground, the player and the HUD,
## and handles mouse capture and pausing (the browser needs a click before it lets a
## page lock the mouse pointer).
extends Node3D

const Settings := preload("res://scripts/settings.gd")
const RangeLevel := preload("res://scripts/range_level.gd")
const PlayerScript := preload("res://scripts/player.gd")
const Hud := preload("res://scripts/hud.gd")

var level: Node3D
var player: PlayerScript
var hud: Hud
var playing := false
## Browsers lock the pointer a moment after the request, or refuse it: only pause
## for a lost mouse once the game has really had it.
var _had_capture := false
var _capture_wait := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Settings.load_settings()
	Settings.ensure_input_map()
	_build_environment()

	level = RangeLevel.new()
	level.name = "Level"
	level.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(level)

	player = PlayerScript.new()
	player.name = "Player"
	player.process_mode = Node.PROCESS_MODE_PAUSABLE
	player.position = level.spawn_point
	player.rotation.y = level.spawn_yaw
	add_child(player)
	player.weapon.infinite_reserve = true

	hud = Hud.new()
	hud.name = "Hud"
	hud.setup(self)
	add_child(hud)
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
	player.input_enabled = playing
	get_tree().paused = state == "paused"
	hud.show_state(state)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		if playing:
			pause()
		elif hud.is_pause_menu_open():
			start_playing()
		get_viewport().set_input_as_handled()
	elif not playing and not hud.is_pause_menu_open() and event is InputEventJoypadButton and event.pressed:
		start_playing()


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

