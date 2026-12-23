## Headless audio test (Phase 11), run in CI:
##   godot --headless --path game --fixed-fps 60 --script res://tools/audio_test.gd
## Buses and the limiter; volumes, mute, defaults and old settings files; every sound's
## files on both platforms; variations without repeats; footsteps and impacts by
## surface; distant gunfire; the voice cap (and no leaked players); ambience, its indoor
## crossfade and its cleanup; clicks and notifications; your own shot heard once; and a
## 5v5 battle (simultaneous sounds measured).
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const Sfx := preload("res://scripts/sfx.gd")
const Audio := preload("res://scripts/audio.gd")

var _failed := false
var _count := 0
var main


func _initialize() -> void:
	Settings.file = "user://test_audio_settings.cfg"
	Profile.file = "user://test_audio_profile.json"
	for f in [Settings.file, Profile.file]:
		for ext in ["", ".tmp", ".bak"]:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(f + ext))
	create_timer(600.0).timeout.connect(func() -> void:
		_fail("timed out")
		quit(1))
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


## Audio plays in real time, whatever --fixed-fps does to game time.
func _real_seconds(sec: float) -> void:
	var end := Time.get_ticks_msec() + int(sec * 1000.0)
	while Time.get_ticks_msec() < end:
		await process_frame


func _run() -> void:
	_files()
	_buses_and_settings()
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(5)
	await _variations()
	await _surfaces_and_distance()
	await _voice_cap()
	await _ambience()
	await _ui_and_notifications()
	await _own_shot_once()
	await _battle()
	await _menu_silent()
	main.queue_free()
	await _frames(2)
	print("")
	if _failed:
		print("AUDIO TEST FAILED")
		quit(1)
	else:
		print("audio test passed: %d checks" % _count)
		quit(0)


func _files() -> void:
	var m := Sfx.manifest()
	var missing := []
	var total := {"win": 0, "web": 0}
	for name in m:
		for plat in ["win", "web"]:
			for i in int(m[name].count):
				var p := "res://sounds/%s/%s_%d.%s" % [plat, name, i + 1, String(m[name].get("ext", "ogg"))]
				if not ResourceLoader.exists(p):
					missing.append(p)
				total[plat] += 1
	_check(m.size() == Sfx.NAMES.size() and missing.is_empty(), "every sound has its files for Windows and the browser (%d sounds, %d files each)" % [m.size(), total.win])
	_check(Sfx.sound_dir() == "res://sounds/win/", "the desktop plays the Windows set")
	var loops := m.keys().filter(func(n: String) -> bool: return bool(m[n].loop))
	loops.sort()
	_check(loops == ["amb_hum", "amb_room", "amb_wind"], "only the ambience beds loop (%s)" % str(loops))
	var multi := m.keys().filter(func(n: String) -> bool: return int(m[n].count) >= 3)
	_check(["rifle", "pistol", "smg", "step_dirt", "step_concrete", "impact_concrete", "impact_dirt", "impact_metal", "reload", "explosion"].all(
			func(n: String) -> bool: return n in multi), "frequent sounds have at least three variations")


func _buses_and_settings() -> void:
	Audio.ensure_buses()
	var ok := true
	for b in ["SFX", "Ambience", "UI", "Indoor"]:
		ok = ok and AudioServer.get_bus_index(b) >= 0
	_check(ok and AudioServer.get_bus_send(AudioServer.get_bus_index("Indoor")) == &"SFX"
			and AudioServer.get_bus_send(AudioServer.get_bus_index("UI")) == &"Master", "buses: SFX (with Indoor reverb), Ambience, UI")
	_check(AudioServer.get_bus_effect(0, 0) is AudioEffectHardLimiter, "a limiter on Master (no clipping)")
	Settings.volume = 0.5
	Settings.sfx_volume = 0.25
	Settings.ambience_volume = 0.0
	Settings.ui_volume = 1.0
	Settings.muted = false
	Settings.apply_audio()
	_check(is_equal_approx(AudioServer.get_bus_volume_db(0), linear_to_db(0.5)) and is_equal_approx(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("SFX")), linear_to_db(0.25))
			and AudioServer.is_bus_mute(AudioServer.get_bus_index("Ambience")) and not AudioServer.is_bus_mute(0), "volumes go to their buses; 0 mutes a bus")
	Settings.muted = true
	Settings.apply_audio()
	_check(AudioServer.is_bus_mute(0), "Mute silences everything")
	Settings.save_settings()
	Settings.restore_audio_defaults()
	_check(Settings.volume == 0.8 and Settings.sfx_volume == 1.0 and Settings.ambience_volume == 0.7 and Settings.ui_volume == 0.8
			and not Settings.muted and not AudioServer.is_bus_mute(0), "Restore defaults: 80% master, full effects, 70% ambience, 80% interface, not muted")
	Settings.load_settings()
	_check(Settings.volume == 0.5 and Settings.sfx_volume == 0.25 and Settings.ambience_volume == 0.0 and Settings.muted, "audio settings are saved and loaded")
	var f := FileAccess.open(Settings.file, FileAccess.WRITE)
	f.store_string("[meta]\nversion=2\n\n[audio]\nvolume=0.6\n")
	f.close()
	Settings.restore_audio_defaults()
	Settings.load_settings()
	_check(is_equal_approx(Settings.volume, 0.6) and Settings.sfx_volume == 1.0 and not Settings.muted, "a settings file from before Phase 11: its volume is the master volume, the rest defaults")
	Settings.restore_audio_defaults()


func _variations() -> void:
	var seen := {}
	var repeats := 0
	var last: AudioStream = null
	for i in 40:
		var s := Sfx.stream("rifle")
		seen[s] = true
		if s == last:
			repeats += 1
		last = s
	_check(seen.size() >= 3 and repeats == 0, "rifle shots vary (%d variations used) and never repeat back to back" % seen.size())


func _surfaces_and_distance() -> void:
	main.load_mode("arena")
	await _frames(5)
	var lvl: Node3D = main.level
	_check(Sfx.surface_under(lvl, Vector3(0, 0, 20)) == "dirt", "footsteps on the arena's ground are dirt")
	_check(Sfx.surface_under(lvl, Vector3(-24, 2, 3)) == "concrete", "on the concrete platform, concrete")
	main.load_mode("range")
	await _frames(5)
	_check(Sfx.surface_under(main.level, main.level.spawn_point) == "concrete", "the training ground's floor is concrete")
	main.load_mode("arena")
	await _frames(5)
	main.start_playing()  # (the level is paused under the menu, and so are its sounds)
	paused = false
	Sfx.reset_counts()
	Sfx.impact(main.level, Vector3(3, 0, 20), Vector3.UP, "concrete")
	Sfx.impact(main.level, Vector3(0, 1.6, 5), Vector3.BACK, "concrete")
	Sfx.impact(main.level, Vector3(17, 1, 3), Vector3.RIGHT, "metal")
	Sfx.impact(main.level, Vector3(0, 1, 0), Vector3.UP, "flesh")
	_check(Sfx.play_counts.get("impact_dirt", 0) == 1 and Sfx.play_counts.get("impact_concrete", 0) == 1 and Sfx.play_counts.get("impact_metal", 0) == 1
			and Sfx.play_counts.size() == 3, "impacts: the ground sounds like dirt, walls like concrete, props like metal (%s)" % str(Sfx.play_counts))
	var cam: Vector3 = main.player.camera.global_position
	Sfx.play_3d(main.level, "rifle", cam + Vector3(0, 0, -20), 0.0)
	Sfx.play_3d(main.level, "rifle", cam + Vector3(0, 0, -150), 0.0)
	Sfx.play_3d(main.level, "explosion", cam + Vector3(120, 0, 0), 0.0)
	_check(Sfx.play_counts.get("rifle", 0) == 1 and Sfx.play_counts.get("rifle_far", 0) == 1 and Sfx.play_counts.get("explosion_far", 0) == 1,
			"distant gunfire and explosions use their distant versions")


func _voice_cap() -> void:
	await _real_seconds(2.0)  # (earlier sounds finish)
	Sfx.reset_counts()
	for i in 200:
		Sfx.play_3d(main.level, "impact_concrete", Vector3(randf_range(-20, 20), 1, randf_range(-20, 20)))
	for i in 60:
		Sfx.play_3d(main.level, "smg", Vector3(randf_range(-20, 20), 1, randf_range(-20, 20)))
	print("  voices: %d playing at most, %d skipped (cap %d)" % [Sfx.peak_active, Sfx.skipped, Sfx.MAX_VOICES])
	_check(Sfx.peak_active <= Sfx.MAX_VOICES and int(Sfx._active_kind.get("impact", 0)) <= Sfx.KIND_CAPS.impact
			and int(Sfx._active_kind.get("gun", 0)) <= Sfx.KIND_CAPS.gun and Sfx.skipped > 200, "260 sounds at once: capped (%d voices, %d skipped)" % [Sfx.peak_active, Sfx.skipped])
	await _real_seconds(2.0)
	# (The arena's bots keep making sounds: those are fine. A finished sound must be gone,
	# and the voice count must match the players there are.)
	var tracked := []
	for q in root.find_children("*", "", true, false):
		# (A sound that finished this very frame is already queued for freeing: it stays in
		# the tree, stopped, until the frame ends. The bots keep firing, so one can land
		# in the snapshot; it isn't left over.)
		if (q is AudioStreamPlayer or q is AudioStreamPlayer3D) and not _in_ambience(q) and not q.is_queued_for_deletion():
			tracked.append(q)
	var stopped := tracked.filter(func(q: Node) -> bool: return not q.playing)
	_check(stopped.is_empty() and Sfx.active == tracked.size(),
			"finished sounds are freed; the voice count matches (%d playing, %d counted, %d left stopped)" % [tracked.size(), Sfx.active, stopped.size()])


func _in_ambience(n: Node) -> bool:
	while n != null:
		if n.name == &"Ambience":
			return true
		n = n.get_parent()
	return false


func _ambience() -> void:
	main.start_playing()  # (the level is paused under the menu; so is its ambience)
	paused = false
	var amb: Node = main.level.get_node_or_null("Ambience")
	_check(amb != null and amb.wind.playing and amb.room.playing and amb.hum != null and amb.hum.playing,
			"the Compound's ambience: wind, room tone and the generator, playing")
	_check(amb.wind.bus == &"Ambience" and amb.hum.bus == &"Ambience", "ambience is on the Ambience bus")
	_check(amb.get_node_or_null("IndoorReverb") != null and amb.get_node("IndoorReverb").collision_layer == Sfx.AUDIO_AREA_LAYER,
			"the building's reverb area is on its own layer (no gameplay effect)")
	# The arena's bots stay still meanwhile: one could shoot the player, whose respawn
	# would move the camera out of the building in the middle of the check (it did on CI).
	if main.skirmish != null:
		for b in main.skirmish.bots:
			b.process_mode = Node.PROCESS_MODE_DISABLED
	main.player.camera.global_position = Vector3(0, 1.6, 20)
	main.player.global_position = Vector3(0, 0, 20)
	await _frames(200)
	var wind_out: float = amb.wind.volume_db
	var room_out: float = amb.room.volume_db
	main.player.global_position = Vector3(1, 0, 1)
	await _frames(150)
	_check(amb.indoor > 0.95 and amb.wind.volume_db < wind_out - 6.0 and amb.room.volume_db > room_out + 20.0,
			"walking into the building: wind down, room tone up (%.0f -> %.0f dB, %.0f -> %.0f dB; player %s at %s)" % [wind_out,
			amb.wind.volume_db, room_out, amb.room.volume_db, "alive" if main.player.alive else "dead", str(main.player.global_position.round())])
	main.player.global_position = Vector3(1, 0, 8)
	await _frames(30)
	_check(amb.indoor > 0.2 and amb.indoor < 0.8, "and smoothly back out (no jump: %.2f half a second later)" % amb.indoor)
	_check(amb.wind.volume_db < -5.0 and amb.room.volume_db < -9.0, "ambience stays well below gameplay sounds (wind %.0f dB at most)" % amb.wind.volume_db)
	var amb_ref: WeakRef = weakref(amb)
	main.load_mode("range")
	await _frames(5)
	_check(amb_ref.get_ref() == null and main.level.get_node_or_null("Ambience") != null and main.level.get_node("Ambience").hum == null,
			"leaving the arena stops its ambience; the training ground has wind only")
	main.load_mode("arena")
	await _frames(5)


func _ui_and_notifications() -> void:
	Sfx.reset_counts()
	var b := Button.new()
	main.hud.add_child(b)
	b.pressed.emit()
	_check(int(Sfx.play_counts.get("ui_click", 0)) == 1, "buttons click (UI bus)")
	b.queue_free()
	_check(Sfx.bus_of("ui_click") == &"UI" and Sfx.bus_of("hit") == &"UI" and Sfx.bus_of("rifle") == &"SFX", "interface sounds on UI, the rest on SFX")
	Sfx.reset_counts()
	main.play_match({"mode": "tdm", "allies": 0, "enemies": 1, "difficulty": "easy", "score_limit": 30, "time_limit": 300})
	await _frames(5)
	_check(int(Sfx.play_counts.get("notify_start", 0)) == 1, "a match starts with a notification")
	for b2 in main.skirmish.bots:
		b2.process_mode = Node.PROCESS_MODE_DISABLED
	main.skirmish.time_left = 0.05
	await _frames(10)
	_check(int(Sfx.play_counts.get("notify_end", 0)) == 1, "and ends with one (once)")
	main.hud.show_state("ended")
	_check(int(Sfx.play_counts.get("notify_end", 0)) == 1, "reopening the results doesn't play it again")


func _own_shot_once() -> void:
	main.play_match({"mode": "tdm", "allies": 0, "enemies": 1, "difficulty": "easy", "score_limit": 30, "time_limit": 300})
	await _frames(10)
	main.start_playing()
	paused = false
	await _frames(30)
	for b in main.skirmish.bots:
		b.process_mode = Node.PROCESS_MODE_DISABLED
	Sfx.reset_counts()
	var w = main.player.weapon
	w.scripted = true
	w.trigger_held = true
	await _frames(2)
	w.trigger_held = false
	await _frames(5)
	var shots := 0
	for k in Sfx.play_counts:
		if String(k).trim_suffix("_far") in Sfx.GUNS:
			shots += int(Sfx.play_counts[k])
	_check(shots == 1, "your own shot is heard once, not again as a world sound (%s)" % str(Sfx.play_counts))


func _battle() -> void:
	main.play_match({"mode": "tdm", "allies": 4, "enemies": 5, "difficulty": "hard", "score_limit": 200, "time_limit": 600})
	await _frames(5)
	Sfx.reset_counts()
	var t0 := Time.get_ticks_usec()
	var frames := 0
	var worst := 0.0
	var last := t0
	while Time.get_ticks_usec() - t0 < 12_000_000:
		await process_frame
		var now := Time.get_ticks_usec()
		worst = maxf(worst, (now - last) / 1000.0)
		last = now
		frames += 1
	var guns := 0
	for k in Sfx.play_counts:
		if String(k).trim_suffix("_far") in Sfx.GUNS:
			guns += int(Sfx.play_counts[k])
	var steps := int(Sfx.play_counts.get("step_dirt", 0)) + int(Sfx.play_counts.get("step_concrete", 0))
	print("  5v5, 12 s: %d gunshots, %d footsteps, %d impacts, %d sounds at once at most, %d skipped by the cap" % [guns, steps,
			int(Sfx.play_counts.get("impact_dirt", 0)) + int(Sfx.play_counts.get("impact_concrete", 0)) + int(Sfx.play_counts.get("impact_metal", 0)),
			Sfx.peak_active, Sfx.skipped])
	_check(guns > 20 and steps > 20 and Sfx.peak_active <= Sfx.MAX_VOICES, "a 5v5 battle: gunfire and footsteps heard, voices within the cap")


## Back on the main menu, no game sound is left waiting, paused: it would still be
## registered with the audio server when the game quits ("resources still in use",
## which CI's exported-game check fails on).
func _menu_silent() -> void:
	Sfx.play(main.player, "equip")  # (as when the menu's background player spawns)
	main._set_state("start")
	await _frames(3)
	var waiting := []
	for q in main.find_children("*", "AudioStreamPlayer", true, false) + main.find_children("*", "AudioStreamPlayer3D", true, false):
		if not q.can_process() and not q.is_queued_for_deletion() and q.get_parent().name != &"Ambience":
			waiting.append(q.name)
	_check(waiting.is_empty(), "the main menu leaves no game sound waiting, paused (%d left)" % waiting.size())


func _check(ok: bool, what: String) -> void:
	_count += 1
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_failed = true


func _fail(what: String) -> void:
	_failed = true
	print("  FAIL " + what)
