## Audio measurements (Phase 11, docs/PHASE_11_AUDIO_ATMOSPHERE.md):
##   godot --headless --path game --script res://tools/audio_bench.gd [-- --iron-line-assets=web]
## Load time and memory of every sound, then a 12-soldier battle (5 allies, 6 enemies
## and you, hard bots) twice for the same real time: with sound, then with nothing
## played. Prints frame times, voices at once and sounds per second.
extends SceneTree

const Sfx := preload("res://scripts/sfx.gd")
const SECONDS := 20.0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var mem0 := OS.get_static_memory_usage()
	var t0 := Time.get_ticks_usec()
	var files := 0
	for name in Sfx.NAMES:
		files += Sfx.variations(name).size()
	var load_ms := (Time.get_ticks_usec() - t0) / 1000.0
	var mem := (OS.get_static_memory_usage() - mem0) / 1048576.0
	print("BENCH sounds %s: %d files, loaded in %.0f ms, %.2f MB of memory" % [Sfx.sound_dir(), files, load_ms, mem])
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for on in [true, false]:
		Sfx.enabled = on
		main.play_match({"mode": "tdm", "allies": 5, "enemies": 6, "difficulty": "hard", "score_limit": 500, "time_limit": 900})
		main.start_playing()
		paused = false
		for i in 30:
			await process_frame
		Sfx.reset_counts()
		var times: Array = []
		var start := Time.get_ticks_usec()
		var last := start
		var voices_sum := 0
		while Time.get_ticks_usec() - start < int(SECONDS * 1e6):
			await process_frame
			var now := Time.get_ticks_usec()
			times.append((now - last) / 1000.0)
			last = now
			voices_sum += Sfx.active
		times.sort()
		var total := 0
		for k in Sfx.play_counts:
			total += int(Sfx.play_counts[k])
		print("BENCH battle, sound %s: %d frames, mean %.2f ms, p95 %.2f ms, max %.2f ms; %d sounds (%.1f/s), %.1f voices on average, %d at most, %d skipped" % [
			"on" if on else "off", times.size(), times.reduce(func(a, b): return a + b, 0.0) / times.size(), times[int(times.size() * 0.95)],
			times[-1], total, total / SECONDS, float(voices_sum) / times.size(), Sfx.peak_active, Sfx.skipped])
	quit(0)
