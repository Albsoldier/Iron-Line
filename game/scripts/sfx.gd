## Sound effects. A recording in sounds/<name>.ogg is used when there is one (Kenney,
## CC0: footsteps, landing, being hurt, impacts); everything else is synthesised at
## startup. Callers don't care which: Sfx.play(node, "rifle").
extends RefCounted

const RATE := 22050
const NAMES := ["rifle", "pistol", "smg", "shotgun", "sniper", "launcher", "explosion", "throw", "pump", "bolt",
		"dry", "reload", "equip", "hit", "kill", "headshot", "hurt", "step", "land", "impact"]

static var _cache := {}


static func stream(sound: String) -> AudioStream:
	if not _cache.has(sound):
		var path := "res://sounds/%s.ogg" % sound
		_cache[sound] = load(path) if ResourceLoader.exists(path) else _make(sound)
	return _cache[sound]


static func play(node: Node, sound: String, volume_db := 0.0, pitch_variation := 0.03) -> void:
	if node == null or not node.is_inside_tree():
		return
	var p := AudioStreamPlayer.new()
	p.stream = stream(sound)
	p.volume_db = volume_db
	p.pitch_scale = 1.0 + randf_range(-pitch_variation, pitch_variation)
	node.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


## A sound at a place in the world: quieter with distance, and from its direction.
static func play_3d(parent: Node, sound: String, pos: Vector3, volume_db := 0.0, pitch_variation := 0.04) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = stream(sound)
	p.volume_db = volume_db
	p.unit_size = 8.0
	p.max_distance = 150.0
	p.pitch_scale = 1.0 + randf_range(-pitch_variation, pitch_variation)
	parent.add_child(p)
	p.global_position = pos
	p.finished.connect(p.queue_free)
	p.play()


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
