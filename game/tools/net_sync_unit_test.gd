## Headless unit test of LAN player synchronisation pieces that a real network can't
## easily provoke, run in CI:
##   godot --headless --path game --script res://tools/net_sync_unit_test.gd
## Remote-player interpolation with lost, late, repeated and out-of-order snapshots;
## the host's command checks; and the snapshot encoding.
extends SceneTree

const NetPuppet := preload("res://scripts/net_puppet.gd")
const NetMatch := preload("res://scripts/net_match.gd")

var _failed := false
var _count := 0


func _initialize() -> void:
	_run.call_deferred()


func _snap(t: float, x: float, vx := 5.0) -> Dictionary:
	return {"t": t, "pos": Vector3(x, 0, 0), "vel": Vector3(vx, 0, 0), "yaw": 0.0, "pitch": 0.0, "crouch": 0.0,
			"on_floor": true, "aiming": false, "sprinting": false, "alive": true, "weapon_id": "rifle",
			"reloading": false, "switching": false}


func _run() -> void:
	var p := NetPuppet.new()
	p.setup(7, "Ana", 0, Transform3D.IDENTITY, "rifle")
	root.add_child(p)
	await process_frame

	# A player walking +x at 5 m/s, snapshots every 0.05 s.
	for i in [0, 1, 3, 2, 4]:  # 3 arrives before 2
		p.push(_snap(i * 0.05, i * 0.25))
	var order: Array = p.snapshots.map(func(s: Dictionary) -> int: return roundi(float(s.t) * 100.0))
	_check(order == [0, 5, 10, 15, 20], "out-of-order snapshots are put back in order (%s)" % str(order))
	p.push(_snap(0.1, 0.5))
	_check(p.snapshots.size() == 5 and p.late_snapshots == 1, "a repeated snapshot is ignored")
	p.render(0.075, 0.016)
	_check(absf(p.global_position.x - 0.375) < 0.001, "between two snapshots the player is interpolated (x %.3f)" % p.global_position.x)
	p.push(_snap(0.06, 9.0))
	_check(p.late_snapshots == 2, "a snapshot older than what is already shown is ignored")

	# A lost snapshot: 0.25 never arrives; 0.3 does. In between it interpolates across the gap.
	p.push(_snap(0.3, 1.5))
	p.render(0.25, 0.016)
	_check(absf(p.global_position.x - 1.25) < 0.001, "a lost snapshot is bridged by interpolating across the gap (x %.3f)" % p.global_position.x)

	# Snapshots stop: it carries on along the velocity briefly, then holds.
	p.render(0.35, 0.016)
	_check(absf(p.global_position.x - 1.75) < 0.001, "with no newer snapshot it extrapolates a little (x %.3f)" % p.global_position.x)
	p.render(1.0, 0.016)
	var held := 1.5 + 5.0 * NetPuppet.MAX_EXTRAPOLATION
	_check(absf(p.global_position.x - held) < 0.001, "then holds instead of running off (x %.3f)" % p.global_position.x)

	# Turning the short way round.
	var q := NetPuppet.new()
	q.setup(8, "Ben", 1, Transform3D.IDENTITY, "rifle")
	root.add_child(q)
	await process_frame
	var a := _snap(0.0, 0.0)
	a.yaw = 3.0
	var b := _snap(0.1, 0.0)
	b.yaw = -3.0
	q.push(a)
	q.push(b)
	q.render(0.05, 0.016)
	_check(absf(absf(q.rotation.y) - PI) < 0.05, "rotation turns the short way round (%.2f)" % q.rotation.y)
	q.teleport(Transform3D(Basis.IDENTITY, Vector3(20, 0, 0)))
	_check(q.snapshots.is_empty() and q.global_position.x == 20.0, "a respawn jumps there and forgets old snapshots")
	_check(p.body.playing() == "Run", "a moving player shows the running animation (%s)" % p.body.playing())

	# Commands.
	var ok := PackedFloat32Array([5, 0.3, -1, 3 | 16, 1.2, 0.4, 1, 2, 1, 12.5])
	_check(NetMatch.valid_command(ok), "a normal command is valid")
	var bad := {
		"wrong size": PackedFloat32Array([1, 0, 0]),
		"NaN": PackedFloat32Array([1, NAN, 0, 0, 0, 0, 0, 0, 0, 0]),
		"infinite": PackedFloat32Array([1, 0, INF, 0, 0, 0, 0, 0, 0, 0]),
		"sequence 0": PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
		"fractional sequence": PackedFloat32Array([1.5, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
		"move 50": PackedFloat32Array([1, 50, 0, 0, 0, 0, 0, 0, 0, 0]),
		"unknown flags": PackedFloat32Array([1, 0, 0, 99, 0, 0, 0, 0, 0, 0]),
		"grenades -1": PackedFloat32Array([1, 0, 0, 0, 0, 0, 0, 0, -1, 0]),
		"fractional grenades": PackedFloat32Array([1, 0, 0, 0, 0, 0, 0, 0, 1.5, 0]),
		"negative view time": PackedFloat32Array([1, 0, 0, 0, 0, 0, 0, 0, 0, -3]),
		"pitch 9": PackedFloat32Array([1, 0, 0, 0, 0, 9, 0, 0, 0, 0]),
		"slot -1": PackedFloat32Array([1, 0, 0, 0, 0, 0, -1, 0, 0, 0]),
		"slot 2.5": PackedFloat32Array([1, 0, 0, 0, 0, 0, 2.5, 0, 0, 0]),
	}
	var accepted := []
	for why in bad:
		if NetMatch.valid_command(bad[why]):
			accepted.append(why)
	_check(accepted.is_empty(), "malformed commands are refused (%s)" % ", ".join(accepted))

	# Snapshot encoding.
	var pistol: int = load("res://scripts/weapon_data.gd").WEAPONS.keys().find("pistol")
	var data := PackedFloat32Array([1, 2, 3, 4, 5, 6, 0.5, -0.3, 1.0, 1 | 4 | 8, pistol, 0.7, 0.0, 1, 9, 36, 2, 64, 0.25])
	var st := NetMatch.decode(data, 0)
	_check(st.pos == Vector3(1, 2, 3) and st.vel == Vector3(4, 5, 6) and st.on_floor and st.aiming and st.alive and not st.sprinting,
			"a snapshot decodes")
	_check(st.weapon_id == "pistol" and st.reloading and not st.switching and st.slot == 1, "with the weapon state (%s)" % st.weapon_id)
	_check(st.mag == 9 and st.reserve == 36 and st.grenades == 2 and st.health == 64, "ammunition, grenades and health")
	_check(is_equal_approx(st.aim_yaw, 0.25), "and where the gun points relative to the body")
	var odd := NetMatch.decode(PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 999, 0, 0, 0, 0, 0, 0, 0, 0]), 0)
	_check(odd.weapon_id == "rifle", "an unknown weapon falls back to the rifle")

	# Footsteps from the replicated movement (Phase 11): walking makes steps, crouching or
	# being in the air makes none.
	var w := NetPuppet.new()
	w.setup(9, "Cy", 0, Transform3D.IDENTITY, "rifle")
	root.add_child(w)
	await process_frame
	for i in 60:
		w.push(_snap(i * 0.05, i * 0.25))
	for i in 50:
		w.render(i * 0.05, 0.05)
	var walking := w.steps_played
	w.snapshots.clear()
	w.steps_played = 0
	for i in 60:
		var c := _snap(3.0 + i * 0.05, i * 0.25)
		c.crouch = 1.0
		w.push(c)
	for i in 50:
		w.render(3.0 + i * 0.05, 0.05)
	var crouched := w.steps_played
	w.snapshots.clear()
	for i in 60:
		var j := _snap(6.0 + i * 0.05, i * 0.25)
		j.on_floor = false
		w.push(j)
	for i in 50:
		w.render(6.0 + i * 0.05, 0.05)
	_check(walking >= 4 and crouched == 0 and w.steps_played == 0,
			"a remote player's footsteps: %d walking 12 m, none crouched or in the air" % walking)

	print("")
	if _failed:
		print("NET SYNC UNIT TEST FAILED")
		quit(1)
	else:
		print("net sync unit test passed: %d checks" % _count)
		quit(0)


func _check(ok: bool, what: String) -> void:
	_count += 1
	if ok:
		print("  ok   " + what)
	else:
		_fail(what)


func _fail(what: String) -> void:
	_failed = true
	print("  FAIL " + what)
