## Sound effects (Phase 11: docs/PHASE_11_AUDIO_ATMOSPHERE.md). Callers don't care
## where a sound comes from: Sfx.play(node, "rifle").
##
## Sounds are files made by tools/audio/build_audio.py: sounds/win/ (Windows, the
## primary platform: 44.1 kHz) or sounds/web/ (the browser: 22 kHz mono, smaller), each
## with several variations (<name>_<n>.wav, or .ogg for the long ambience loops; listed
## in sounds/manifest.json). A different
## variation each time, never the same one twice in a row. A sound with no file is
## synthesised at startup, as before Phase 11 (_make).
##
## Buses (audio.gd): weapons, footsteps, impacts -> SFX; hit markers, clicks and
## notifications -> UI; ambience -> Ambience. World sounds are 3D: from their
## direction, quieter with distance, duller far away (air absorption), with a little
## room reverb inside the building (audio.gd), and guns or explosions far away switch
## to their distant recordings. Voices are capped so a 12-soldier fight can't pile up
## hundreds of players (quiet sounds give way first).
extends RefCounted

const RATE := 22050
## Every sound the game plays (smoke_test.gd checks each one loads).
const NAMES := ["rifle", "pistol", "smg", "shotgun", "sniper", "launcher", "rifle_far", "pistol_far", "smg_far",
		"shotgun_far", "sniper_far", "explosion", "explosion_far", "throw", "pump", "bolt", "dry", "reload", "equip",
		"hit", "kill", "headshot", "hurt", "step_dirt", "step_concrete", "land", "impact_concrete", "impact_dirt",
		"impact_metal", "ui_click", "notify_start", "notify_end", "notify_promotion", "amb_wind", "amb_room", "amb_hum",
		"amb_gust"]
const MANIFEST := "res://sounds/manifest.json"
## Beyond this distance (m) from the listener, a gun or explosion uses its "_far" version.
const FAR_DISTANCE := 70.0
## At most this many sounds at once, and per kind (footsteps, impacts, guns).
const MAX_VOICES := 48
const KIND_CAPS := {"step": 10, "impact": 10, "gun": 18, "explosion": 6}
const GUNS := ["rifle", "pistol", "smg", "shotgun", "sniper", "launcher"]
## The physics layer audio areas (the building's reverb) are on; nothing else uses it.
const AUDIO_AREA_LAYER := 1 << 15

static var _manifest := {}
static var _streams := {}  # name -> [AudioStream]
static var _last := {}  # name -> last variation played
## Measurements and tests: how often each sound was played, voices now and at most.
static var play_counts := {}
static var skipped := 0
static var active := 0
static var peak_active := 0
static var _active_kind := {}
## False plays nothing, ambience included: the --iron-line-no-sound launch option or
## IRON_LINE_NO_SOUND=1 (troubleshooting; the benchmarks compare with and without sound).
static var enabled: bool = not ("--iron-line-no-sound" in OS.get_cmdline_user_args()
		or OS.get_environment("IRON_LINE_NO_SOUND") == "1")


## The folder of this platform's sound files.
static func sound_dir() -> String:
	var web := OS.has_feature("web")
	for a in OS.get_cmdline_user_args():
		if a == "--iron-line-assets=web":
			web = true
	return "res://sounds/web/" if web else "res://sounds/win/"


static func manifest() -> Dictionary:
	if _manifest.is_empty() and FileAccess.file_exists(MANIFEST):
		var d = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
		if d is Dictionary:
			_manifest = d.get("sounds", {})
	return _manifest


static func has_sound(sound: String) -> bool:
	return manifest().has(sound)


## Every variation of a sound (loaded once).
static func variations(sound: String) -> Array:
	if not _streams.has(sound):
		var list := []
		var m: Dictionary = manifest().get(sound, {})
		for i in int(m.get("count", 0)):
			var path := sound_dir() + "%s_%d.%s" % [sound, i + 1, String(m.get("ext", "ogg"))]
			if ResourceLoader.exists(path):
				var st: AudioStream = load(path)
				if st is AudioStreamOggVorbis:
					(st as AudioStreamOggVorbis).loop = bool(m.get("loop", false))
				list.append(st)
		if list.is_empty():
			list.append(_make(sound))
		_streams[sound] = list
	return _streams[sound]


## Loads every sound now (once, at startup).
static func load_all() -> void:
	for name in NAMES:
		variations(name)


## One variation: random, but not the one played last.
static func stream(sound: String) -> AudioStream:
	var list := variations(sound)
	if list.size() == 1:
		return list[0]
	var i := randi() % list.size()
	if i == int(_last.get(sound, -1)):
		i = (i + 1 + randi() % (list.size() - 1)) % list.size()
	_last[sound] = i
	return list[i]


static func bus_of(sound: String) -> StringName:
	var b := String(manifest().get(sound, {}).get("bus", "SFX"))
	return StringName(b) if AudioServer.get_bus_index(b) >= 0 else &"Master"


static func _kind(sound: String) -> String:
	if sound.begins_with("step") or sound == "land":
		return "step"
	if sound.begins_with("impact"):
		return "impact"
	if sound.begins_with("explosion"):
		return "explosion"
	if sound.trim_suffix("_far") in GUNS:
		return "gun"
	return "other"


## Room for one more voice of this kind? Quiet, frequent sounds give way first.
static func _admit(sound: String) -> bool:
	if not enabled:
		return false
	var kind := _kind(sound)
	var cap: int = KIND_CAPS.get(kind, 16)
	var limit := MAX_VOICES - 8 if kind in ["step", "impact"] else MAX_VOICES
	if active >= limit or int(_active_kind.get(kind, 0)) >= cap:
		skipped += 1
		return false
	return true


static func _track(p: Node, sound: String) -> void:
	var kind := _kind(sound)
	active += 1
	peak_active = maxi(peak_active, active)
	_active_kind[kind] = int(_active_kind.get(kind, 0)) + 1
	play_counts[sound] = int(play_counts.get(sound, 0)) + 1
	var done := func() -> void:
		if p.has_meta("counted"):
			return
		p.set_meta("counted", true)
		active -= 1
		_active_kind[kind] = int(_active_kind.get(kind, 1)) - 1
	# A player freed while still playing leaves its playback with the audio server
	# (reported as leaked when the game quits): stop it as it leaves the tree.
	p.tree_exiting.connect(func() -> void:
		p.stop()
		done.call())
	p.finished.connect(func() -> void:
		done.call()
		p.queue_free())


## `pitch` shifts the whole sound (weapons that share a gunshot family, Phase 18).
static func play(node: Node, sound: String, volume_db := 0.0, pitch_variation := 0.03, pitch := 1.0) -> void:
	# (A paused node starts no sound: it would wait, paused, and play late.)
	if node == null or not node.is_inside_tree() or not node.can_process() or not _admit(sound):
		return
	var p := AudioStreamPlayer.new()
	p.stream = stream(sound)
	p.volume_db = volume_db
	p.bus = bus_of(sound)
	p.pitch_scale = pitch * (1.0 + randf_range(-pitch_variation, pitch_variation))
	node.add_child(p)
	_track(p, sound)
	p.play()


## Interface sounds (UI bus): clicks, hit markers, notifications.
static func ui(node: Node, sound: String, volume_db := 0.0) -> void:
	play(node, sound, volume_db, 0.0)


## A sound at a place in the world: quieter with distance, and from its direction.
static func play_3d(parent: Node, sound: String, pos: Vector3, volume_db := 0.0, pitch_variation := 0.04, pitch := 1.0) -> void:
	if parent == null or not parent.is_inside_tree() or not parent.can_process():
		return
	var listener := _listener(parent)
	var dist := listener.distance_to(pos) if listener != Vector3.INF else 0.0
	var kind := _kind(sound)
	if (kind == "gun" or kind == "explosion") and dist > FAR_DISTANCE and has_sound(sound + "_far"):
		sound += "_far"
		volume_db += 4.0  # (the distant version is mixed quieter; attenuation does the rest)
	if not _admit(sound):
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = stream(sound)
	p.volume_db = volume_db
	p.bus = bus_of(sound)
	match kind:
		"gun", "explosion":
			p.unit_size = 14.0
			p.max_distance = 400.0
		"step":
			p.unit_size = 4.0
			p.max_distance = 45.0
		"impact":
			p.unit_size = 5.0
			p.max_distance = 60.0
		_:
			p.unit_size = 8.0
			p.max_distance = 150.0
	# Air absorption: far sounds lose their high end (Godot's own filter).
	p.attenuation_filter_cutoff_hz = 6000.0
	p.attenuation_filter_db = -18.0
	p.area_mask = 1 | AUDIO_AREA_LAYER  # the building's reverb (audio.gd)
	p.pitch_scale = pitch * (1.0 + randf_range(-pitch_variation, pitch_variation))
	parent.add_child(p)
	p.global_position = pos
	_track(p, sound)
	p.play()


static func _listener(node: Node) -> Vector3:
	var cam := node.get_viewport().get_camera_3d() if node.get_viewport() != null else null
	return cam.global_position if cam != null else Vector3.INF


## A footstep at `pos`, on whatever is underfoot: dirt or concrete. Walking, running
## (louder) and crouching (much quieter) as before. 3D for others, 2D for your own.
static func footstep(node: Node, pos: Vector3, volume_db: float, own: bool) -> void:
	var sound := "step_" + surface_under(node, pos)
	if not has_sound(sound):
		sound = "step"
	if own:
		play(node, sound, volume_db, 0.06)
	else:
		play_3d(node, sound, pos, volume_db, 0.08)


## What is underfoot at `pos`: "dirt" or "concrete" (a collider's "footstep" tag, set
## by level_kit.gd; metal counts as concrete).
static func surface_under(node: Node, pos: Vector3) -> String:
	if not (node is Node3D) or not node.is_inside_tree():
		return "concrete"
	var space := (node as Node3D).get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3(0, 0.3, 0), pos - Vector3(0, 0.5, 0), 1)
	var hit := space.intersect_ray(q)
	if hit.is_empty() or hit.collider == null:
		return "concrete"
	return "dirt" if String(hit.collider.get_meta("footstep", "")) == "dirt" else "concrete"


## A bullet hitting something: metal rings, concrete cracks, the ground thuds. Hits
## on the ground (low, facing up) count as dirt.
static func impact(parent: Node, pos: Vector3, normal: Vector3, surface: String) -> void:
	var sound := "impact_concrete"
	if surface == "metal":
		sound = "impact_metal"
	elif surface == "flesh" or surface == "target":
		return
	elif pos.y < 0.08 and normal.y > 0.8:
		sound = "impact_dirt"
	if not has_sound(sound):
		if surface == "metal":
			play_3d(parent, "impact", pos, -14.0, 0.15)
		return
	play_3d(parent, sound, pos, -12.0 if sound != "impact_dirt" else -14.0, 0.1)


## Stops and frees the game-world sounds under `root` (not the interface's, which
## always run). A sound left paused under the menu would wait there for good, and
## still be registered with the audio server when the game quits.
static func stop_world(root: Node) -> void:
	for p in root.find_children("*", "AudioStreamPlayer", true, false) + root.find_children("*", "AudioStreamPlayer3D", true, false):
		if p.can_process() or p.get_parent() is CanvasLayer or p.process_mode == Node.PROCESS_MODE_ALWAYS:
			continue  # (running: an interface sound, or a sound of the live game)
		if p.get_parent() != null and p.get_parent().name == &"Ambience":
			continue  # (the level's own loops: they resume with it)
		p.stop()
		p.queue_free()


## Tests: forget counts.
static func reset_counts() -> void:
	play_counts.clear()
	skipped = 0
	peak_active = active


static func _make(sound: String) -> AudioStreamWAV:
	match sound:
		"rifle":
			return _gunshot(0.42, 70.0, 0.55, 0.06)
		"pistol":
			return _gunshot(0.3, 110.0, 0.35, 0.12)
		"smg":
			return _gunshot(0.26, 95.0, 0.35, 0.18)
		"shotgun":
			return _gunshot(0.7, 52.0, 0.9, -0.1)
		"sniper":
			return _gunshot(0.95, 60.0, 0.8, 0.25)
		"launcher":
			return _whoosh(0.9, 0.35)
		"explosion":
			return _boom(1.6)
		"throw":
			return _whoosh(0.3, 0.9)
		"pump":
			return _clicks([0.0, 0.16], 900.0, 0.3)
		"bolt":
			return _clicks([0.0, 0.2, 0.32], 1300.0, 0.45)
		"dry":
			return _clicks([0.0], 2600.0, 0.05)
		"reload":
			return _clicks([0.05, 0.55, 0.95], 1500.0, 1.1)
		"equip":
			return _clicks([0.0, 0.12], 2000.0, 0.2)
		"hit":
			return _tone([0.0], 1900.0, 0.06)
		"kill":
			return _tone([0.0, 0.07], 1500.0, 0.16)
		"headshot":
			return _tone([0.0], 2600.0, 0.09)
		"hurt":
			return _gunshot(0.18, 55.0, 0.8, -0.2)
	return _tone([0.0], 440.0, 0.1)


## A noise crack, a falling low thump and a short echoing tail.
static func _gunshot(length: float, thump_hz: float, thump_level: float, brightness: float) -> AudioStreamWAV:
	var n := int(length * RATE)
	var samples := PackedFloat32Array()
	samples.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(thump_hz * 1000.0)
	var lp := 0.0
	var tail := 0.0
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var noise := rng.randf_range(-1.0, 1.0)
		lp += (noise - lp) * (0.35 + brightness)
		tail += (noise - tail) * 0.05
		phase += TAU * (thump_hz * (1.0 + 2.0 * exp(-t * 40.0))) / RATE
		var v := lp * exp(-t * 28.0) * 0.9
		v += sin(phase) * exp(-t * 16.0) * thump_level
		v += tail * exp(-t * 7.0) * 0.6
		samples[i] = v
	return _encode(samples)


## Rushing air, rising then fading (a rocket leaving the tube, a throw).
static func _whoosh(length: float, attack: float) -> AudioStreamWAV:
	var n := int(length * RATE)
	var samples := PackedFloat32Array()
	samples.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(length * 1000.0)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var k := t / length
		lp += (rng.randf_range(-1.0, 1.0) - lp) * (0.08 + 0.25 * k)
		var env := minf(k / attack, 1.0) * (1.0 - k)
		samples[i] = lp * env * 2.2
	return _encode(samples)


## A deep blast with a long rumbling tail.
static func _boom(length: float) -> AudioStreamWAV:
	var n := int(length * RATE)
	var samples := PackedFloat32Array()
	samples.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var lp := 0.0
	var rumble := 0.0
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var noise := rng.randf_range(-1.0, 1.0)
		lp += (noise - lp) * 0.3
		rumble += (noise - rumble) * 0.02
		phase += TAU * (45.0 * (1.0 + exp(-t * 8.0))) / RATE
		var v := lp * exp(-t * 14.0)
		v += sin(phase) * exp(-t * 4.0) * 0.8
		v += rumble * exp(-t * 2.2) * 3.0
		samples[i] = v * 0.8
	return _encode(samples)


static func _clicks(times: Array, hz: float, length: float) -> AudioStreamWAV:
	var n := int(length * RATE)
	var samples := PackedFloat32Array()
	samples.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(hz)
	for i in n:
		var t := float(i) / RATE
		var v := 0.0
		for start in times:
			var dt := t - float(start)
			if dt >= 0.0 and dt < 0.08:
				v += (sin(TAU * hz * dt) * 0.6 + rng.randf_range(-0.5, 0.5)) * exp(-dt * 90.0)
		samples[i] = v * 0.7
	return _encode(samples)


static func _tone(times: Array, hz: float, length: float) -> AudioStreamWAV:
	var n := int(length * RATE)
	var samples := PackedFloat32Array()
	samples.resize(n)
	for i in n:
		var t := float(i) / RATE
		var v := 0.0
		for start in times:
			var dt := t - float(start)
			if dt >= 0.0:
				v += sin(TAU * hz * dt) * exp(-dt * 45.0)
		samples[i] = v * 0.45
	return _encode(samples)


static func _encode(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = data
	return wav
