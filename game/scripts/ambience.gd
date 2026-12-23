## A level's ambience (Phase 11): wind with occasional gusts outside, quiet room tone
## and a little reverb inside the Compound's building, and the low hum of the
## generator prop. Smooth crossfades when you walk in or out. Ambience bus, well below
## gameplay sounds; nothing in it sounds like gunfire or explosions, and nothing
## depends on other soldiers. Belongs to the level, so it stops when the level goes.
extends Node3D

const Sfx := preload("res://scripts/sfx.gd")

## The Compound's building, inside the walls (x and z within 4.85 m, below 3.2 m).
const BUILDING := AABB(Vector3(-4.85, 0.0, -4.85), Vector3(9.7, 3.2, 9.7))
const GENERATOR := Vector3(-10.0, 0.6, -21.0)
const FADE_SPEED := 1.0  # full crossfade in about a second

var arena := true
## The level's enclosed spaces (room tone and reverb inside) and its humming machines
## (Phase 13: each map gives its own; the Compound's building and generator by default).
var indoor_boxes: Array = [BUILDING]
var hum_points: Array = [GENERATOR]
var hums: Array = []
var wind: AudioStreamPlayer
var room: AudioStreamPlayer
var hum: AudioStreamPlayer3D
var gust: AudioStreamPlayer
## 0 outside, 1 inside (eased).
var indoor := 0.0
var _gust_in := 8.0
var _fade := 0.0


func _init(is_arena := true, indoors = null, machines = null) -> void:
	name = "Ambience"
	arena = is_arena
	if indoors is Array:
		indoor_boxes = indoors
	if machines is Array:
		hum_points = machines
	if not arena:
		indoor_boxes = []
		hum_points = []


func _ready() -> void:
	if not Sfx.enabled:
		set_process(false)


## The loops start on the level's first running frame, not under the main menu (where
## the level is paused): the menu stays silent.
func _start() -> void:
	wind = _loop("amb_wind")
	room = _loop("amb_room")
	room.volume_db = -60.0
	gust = AudioStreamPlayer.new()
	gust.bus = Sfx.bus_of("amb_gust")
	add_child(gust)
	for pos in hum_points:
		var h := AudioStreamPlayer3D.new()
		h.stream = Sfx.stream("amb_hum")
		h.bus = Sfx.bus_of("amb_hum")
		h.unit_size = 2.5
		h.max_distance = 28.0
		h.volume_db = -8.0
		h.position = pos
		add_child(h)
		h.play()
		hums.append(h)
	hum = hums[0] if not hums.is_empty() else null
	for i in indoor_boxes.size():
		_reverb_area(indoor_boxes[i], i)
	_gust_in = randf_range(6.0, 14.0)
	_fade = 0.0
	_mix(0.0)


func _loop(sound: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = Sfx.stream(sound)
	p.bus = Sfx.bus_of(sound)
	p.volume_db = -60.0
	add_child(p)
	# Start somewhere in the loop, so it doesn't sound the same every match.
	p.play(randf() * maxf(p.stream.get_length() - 1.0, 0.0))
	return p


## Stop the loops as the level goes (or the game quits): a player freed while playing
## leaves its playback with the audio server, reported as leaked at exit.
func _exit_tree() -> void:
	for p in [wind, room, gust] + hums:
		if p != null and is_instance_valid(p):
			p.stop()


## Sounds inside a building get a little room reverb (the Indoor bus).
func _reverb_area(room_box: AABB, index: int) -> void:
	var area := Area3D.new()
	area.name = "IndoorReverb" if index == 0 else "IndoorReverb%d" % (index + 1)
	area.collision_layer = Sfx.AUDIO_AREA_LAYER  # (a layer nothing else uses)
	area.collision_mask = 0
	area.monitoring = false
	area.monitorable = true
	area.reverb_bus_enabled = true
	area.reverb_bus_name = &"Indoor"
	area.reverb_bus_amount = 0.35
	area.reverb_bus_uniformity = 0.4
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = room_box.size
	shape.shape = box
	shape.position = room_box.get_center()
	area.add_child(shape)
	add_child(area)


func _process(delta: float) -> void:
	if wind == null:
		_start()
	_fade = minf(_fade + delta / 3.0, 1.0)  # fade in over 3 s when the level starts
	var want := 0.0
	var cam := get_viewport().get_camera_3d() if get_viewport() != null else null
	if cam != null:
		for b: AABB in indoor_boxes:
			if b.grow(0.3).has_point(cam.global_position):
				want = 1.0
				break
	indoor = move_toward(indoor, want, delta * FADE_SPEED)
	_mix(indoor)
	_gust_in -= delta
	if _gust_in <= 0.0:
		_gust_in = randf_range(10.0, 24.0)
		gust.stream = Sfx.stream("amb_gust")
		gust.volume_db = randf_range(-9.0, -3.0) - indoor * 10.0 + linear_to_db(maxf(_fade, 0.001))
		gust.pitch_scale = randf_range(0.92, 1.06)
		gust.play()


## Outside: wind; inside: wind muffled and quieter, room tone up.
func _mix(inside: float) -> void:
	var s := smoothstep(0.0, 1.0, inside)
	var fade_in := linear_to_db(maxf(_fade, 0.001))
	wind.volume_db = lerpf(-6.0, -15.0, s) + fade_in
	room.volume_db = lerpf(-40.0, -10.0, s) + fade_in
