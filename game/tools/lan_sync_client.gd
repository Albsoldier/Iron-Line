## A client process for lan_sync_test.gd: the real game, joined to the test's host by
## address. It does what the host's test tells it (move, jump, turn, send bad
## messages...) and reports what it sees. When the session ends it checks the match
## was cleaned up and writes a result file.
## Arguments (after --): --iron-line-port=N --name=A --result=path
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const Ctl := preload("res://tools/lan_sync_ctl.gd")
const NetMatch := preload("res://scripts/net_match.gd")
const ProgressionDev := preload("res://scripts/dev/progression_dev.gd")
const Loadouts := preload("res://scripts/loadouts.gd")

var main
var ctl
var _name := "?"
var _max_seconds := 170.0
var _result_path := ""
var _watch := {}  # id -> {until, max_y, min_y, airborne, anims, reloading, switching, weapons, max_step, last}
var _done := false
## Combat helpers (lan_combat_test.gd).
var _aim_at := 0  # puppet id to keep aiming at
var _aim_part := "chest"
var _fire_until := 0
var _strafe_until := 0
var _strafe_dir := 1.0
var _strafe_switch := 0
var _hits := 0
var _damage_taken := 0
var _forge_fire_until := 0
var _count_ai := false
## Results helpers (lan_results_test.gd).
var _stay := false  # leaving on purpose to join again: don't finish
## Attachments helpers (lan_attachments_test.gd): what this player's profile wears.
var _attachments = null
## Phase 18: the primary and sidearm this player chose in the menu ("" = the defaults).
var _weapons := ""
## Phase 19: this player's real progression ("level=50,all=20,rifle=8"), and what it
## states to the host instead (a tampered client: it then also sends its attachments
## unfiltered).
var _progress := ""
var _claim := ""


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--name="):
			_name = arg.get_slice("=", 1)
		elif arg.begins_with("--result="):
			_result_path = arg.get_slice("=", 1)
		elif arg.begins_with("--load-delay="):
			NetMatch.test_ready_delay = float(arg.get_slice("=", 1))  # a slow-loading computer
		elif arg.begins_with("--max-seconds="):
			_max_seconds = float(arg.get_slice("=", 1))
		elif arg.begins_with("--progress="):
			_progress = arg.substr(arg.find("=") + 1)
		elif arg.begins_with("--claim="):
			_claim = arg.substr(arg.find("=") + 1)
		elif arg.begins_with("--weapons="):
			_weapons = arg.get_slice("=", 1)  # "primary,sidearm" (lan_attachments_test.gd)
		elif arg.begins_with("--attachments="):
			_attachments = JSON.parse_string(arg.substr(arg.find("=") + 1))  # (lan_attachments_test.gd)
	Settings.file = "user://test_sync_%s_settings.cfg" % _name
	Profile.file = "user://test_sync_%s_profile.json" % _name
	for path in [Settings.file, Profile.file]:
		for ext in ["", ".tmp", ".bak"]:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path + ext))  # a fresh player each run
	create_timer(_max_seconds).timeout.connect(func() -> void: _finish({"error": "timed out"}))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	ctl = Ctl.new()
	main.add_child(ctl)
	ctl.handler = _act
	for i in 10:
		await process_frame
	main.profile.name = _name
	if _attachments != null:
		main.profile.attachments = _attachments  # (as a profile would hold it, unchecked)
		# (Phase 20: the active loadout's weapons wear what it says: give it these too.)
		var act: Dictionary = main.profile.active_loadout()
		for slot in Loadouts.SLOTS:
			var w := String(act[slot])
			if _attachments is Dictionary and _attachments.get(w) is Dictionary:
				act[slot + "_config"] = _attachments[w]
	if _weapons != "":
		main.match_settings.primary = _weapons.get_slice(",", 0)
		main.match_settings.sidearm = _weapons.get_slice(",", 1)
	if _progress != "":
		var real := _spec(_progress)
		ProgressionDev.set_level(main.profile, int(real.level))
		for w in real.mastery:
			ProgressionDev.set_mastery(main.profile, String(w), int(real.mastery[w]))
	main.open_lan()
	main.network.session_ended.connect(func(reason: String) -> void:
		if not _stay:
			_ended.call_deferred(reason))
	main.network.connection_failed.connect(func(reason: String) -> void:
		if not _stay:
			_ended.call_deferred(reason))  # refused (full, other version...) or no answer
	main.lan_menu.join_address("127.0.0.1")
	if _claim != "":
		# (The hello goes once connected: what it will carry can still be changed.)
		main.network.lobby.my_progress = _spec(_claim)
		main.network.lobby.my_attachments = main.profile.attachments.duplicate(true)
	physics_frame.connect(_on_physics)
	physics_frame.connect(_combat_frame)


## "level=20,all=1,rifle=8" -> {level, mastery: {weapon: level}} ("all": every weapon).
func _spec(text: String) -> Dictionary:
	var out := {"level": 1, "mastery": {}}
	for part in text.split(","):
		var k := part.get_slice("=", 0)
		var v := int(part.get_slice("=", 1))
		if k == "level":
			out.level = v
		elif k == "all":
			for w in load("res://scripts/weapon_data.gd").PRIMARIES + load("res://scripts/weapon_data.gd").SIDEARMS:
				out.mastery[w] = v
		else:
			out.mastery[k] = v
	return out


## Each match builds a new player: count its hits and damage.
func _hook_player() -> void:
	var p = _player()
	if p != null and not p.has_meta("hooked"):
		p.set_meta("hooked", true)
		p.weapon.hit.connect(func(_info: Dictionary) -> void: _hits += 1)
		p.damaged.connect(func(amount: int, _f: Vector3, _a) -> void: _damage_taken += amount)


func _puppet_point(id: int) -> Vector3:
	var nm = main.net_match
	var pp = nm.puppets.get(id) if nm != null else null
	if pp == null or not is_instance_valid(pp):
		return Vector3.ZERO
	return pp.global_position + Vector3(0, 1.55 if _aim_part == "head" else 1.0, 0)


func _combat_frame() -> void:
	if main == null or main.net_match == null:
		return
	_hook_player()
	var p = _player()
	var t := Time.get_ticks_msec()
	if _aim_at != 0:
		var at := _puppet_point(_aim_at)
		if at != Vector3.ZERO:
			p.look_at_point(at)
	if _fire_until > 0:
		p.weapon.scripted = true
		p.weapon.trigger_held = t < _fire_until
		if t >= _fire_until:
			_fire_until = 0
	if _strafe_until > 0:
		p.scripted = true
		if t >= _strafe_until:
			_strafe_until = 0
			p.move_input = Vector2.ZERO
		else:
			if t >= _strafe_switch:
				_strafe_switch = t + 700
				_strafe_dir = -_strafe_dir
			p.move_input = Vector2(_strafe_dir, 0)
	if _forge_fire_until > 0:
		var nm = main.net_match
		if t >= _forge_fire_until:
			_forge_fire_until = 0
		else:
			# Ten commands a frame, all with the trigger down, as fast as possible.
			for i in 10:
				nm._seq += 1
				nm.send_commands(PackedFloat32Array([nm._seq, 0, 0, 16, p.rotation.y, p.head.rotation.x,
						p.arsenal.current, nm._reloads, nm._grenades, 0]))


func _player():
	return main.player


func _act(action: String, args: Array) -> void:
	var p = _player()
	var nm = main.net_match
	match action:
		"move":
			p.scripted = true
			p.move_input = Vector2(args[0], args[1])
			p.sprint_held = args[2] if args.size() > 2 else false
		"stop":
			p.move_input = Vector2.ZERO
			p.sprint_held = false
		"jump":
			p.scripted = true
			p.jump_pressed = true
		"crouch":
			p.scripted = true
			p.crouch_held = bool(args[0])
		"turn":
			p.rotation.y = float(args[0])
			p.head.rotation.x = float(args[1])
		"switch":
			p.weapon.scripted = true
			p.weapon.switch_to(int(args[0]))
		"reload":
			p.weapon.reload()
		"ads":
			p.weapon.scripted = true
			p.weapon.aim_held = bool(args[0])  # (Phase 17: aim down sights; "aim" aims at a target)
		"nudge":
			p.global_position += Vector3(float(args[0]), 0, 0)  # a wrong prediction
		"pause":
			main.pause()  # (the pause menu: the LAN match must keep running)
		"resume":
			main.start_playing()
		"watch":
			_watch[int(args[0])] = {"until": Time.get_ticks_msec() + int(float(args[1]) * 1000.0), "max_y": -INF, "min_y": INF,
					"airborne": false, "anims": [], "reloading": false, "switching": false, "weapons": [], "max_step": 0.0,
					"last": null, "frames": 0}
		"bad_commands":
			# Wrong size, not numbers, out of range, a sequence far ahead, then a flood.
			nm.send_commands(PackedFloat32Array([1, 2, 3]))
			nm.send_commands(PackedFloat32Array([999999, NAN, 0, 0, 0, 0, 0, 0, 0, 0]))
			nm.send_commands(PackedFloat32Array([999999, 50, -50, 0, 0, 0, 0, 0, 0, 0]))
			nm.send_commands(PackedFloat32Array([999999, 0, -1, 99, 0, 0, 0, 0, 0, 0]))
			nm.send_commands(PackedFloat32Array([nm._seq + 5000, 0, -1, 2, 0, 0, 0, 0, 0, 0]))
			for i in 120:
				var s: int = nm._seq + 1 + i
				nm.send_commands(PackedFloat32Array([s, 0, -1, 2, 0, 0, 0, 0, 0, 0]))
			nm._seq += 121
			main.multiplayer.send_bytes(PackedByteArray([1, 2, 3]))  # raw junk
		"impersonate":
			# Pretend to be the host: move another player, remove the host's player.
			var victim := int(args[0])
			var far := Transform3D(Basis.IDENTITY, Vector3(0, 40, 0))
			nm._respawn.rpc_id(1, victim, far)
			nm._respawn.rpc_id(victim, victim, far)
			nm._despawn.rpc_id(victim, 1)
			nm._spawn_all.rpc_id(victim, [{"id": 4242, "name": "Fake", "team": 1, "xform": far, "weapon_id": "rifle"}])
			nm._snap.rpc_id(victim, 1.0e9, PackedInt32Array([victim]), PackedInt32Array([1]),
					PackedFloat32Array([0, 40, 0, 0, 0, 0, 0, 0, 0, 8, 0, 0, 0, 0, 30, 90, 2, 100, 0]))
		"aim":
			_aim_at = int(args[0])
			_aim_part = String(args[1]) if args.size() > 1 else "chest"
		"stop_aim":
			_aim_at = 0
		"fire":
			_fire_until = Time.get_ticks_msec() + int(float(args[0]) * 1000.0)
		"fire_once":
			# Down for two physics ticks (a rendered frame may have none), then up.
			p.weapon.scripted = true
			p.weapon.trigger_held = true
			await physics_frame
			await physics_frame
			await physics_frame
			p.weapon.trigger_held = false
		"throw_at":
			p.look_at_point(Vector3(args[0], args[1], args[2]))
			p.weapon.throw_grenade()
		"strafe":
			_strafe_until = Time.get_ticks_msec() + int(float(args[0]) * 1000.0)
			_strafe_switch = 0
		"forge_fire":
			_forge_fire_until = Time.get_ticks_msec() + int(float(args[0]) * 1000.0)
		"forge_events":
			# Pretend to be the host: damage someone, and announce a kill.
			var victim := int(args[0])
			main.net_combat._damage.rpc_id(1, 999999, victim, 0, 100, 0, "body", Vector3.ZERO, true)
			main.net_combat._damage.rpc_id(victim, 999999, victim, 0, 100, 0, "body", Vector3.ZERO, true)
			main.net_combat._kill.rpc_id(victim, 999999, main.multiplayer.get_unique_id(), victim, true)
		"forge_zones":
			# Pretend to be the host: announce zone A captured by my team (Phase 13).
			main.net_combat._zones.rpc_id(1, [[int(p.team), 1.0, false], [-1, 0.0, false], [-1, 0.0, false]])
			main.net_combat._zone_event.rpc_id(1, 999999, "A", "captured", int(p.team))
		"count_ai":
			_count_ai = true
		"back_to_menu":
			main.back_to_menu()
		"quit":
			main.network.leave()
			return
		"redeliver":
			# The host's result arriving again.
			main.net_combat._match_over(args[0], args[1], args[2])
		"close_game":
			# The window's close button (or Quit): the real game's shutdown.
			main.quit_game()
			return
		"loadout":
			# (Phase 20) a new loadout [name, primary, secondary, primary config], made
			# active: in the lobby, the host is asked to accept it.
			var data: Dictionary = main.profile.loadouts
			var r := Loadouts.create(data, String(args[0]))
			var l := Loadouts.find(data, String(r.id))
			l.primary = String(args[1])
			l.secondary = String(args[2])
			l.primary_config = args[3]
			l.secondary_config = {}
			main.select_loadout(String(r.id))
		"loadout_active":
			main.select_loadout(String(args[0]))
		"set_xp":
			main.profile.xp = int(args[0])
			main.profile.save()
		"press":
			# A button on the results screen, by its text.
			for b in main.hud.results._buttons.get_children():
				if b.text == String(args[0]):
					b.pressed.emit()
		"rejoin":
			# Leave the LAN game from the lobby, then join it again.
			_stay = true
			main.leave_lan_to_menu()
			for i in 10:
				await process_frame
			main.open_lan()
			main.lan_menu.join_address("127.0.0.1")
			for i in 30:
				await process_frame
			_stay = false
	ctl.report.rpc_id(1, "state", _report())


## What a third-person body's shown gun is and wears (Phase 16).
func _gun_info(body) -> Dictionary:
	var gun = body._gun
	if gun == null or not is_instance_valid(gun):
		return {}
	return {"weapon": String(gun.get_meta("weapon_id", "")), "key": String(gun.get_meta("attachment_key", "")),
			"tip": body._gun_tip.position if body._gun_tip != null else Vector3.ZERO}


func _report() -> Dictionary:
	var p = _player()
	var nm = main.net_match
	var out := {"name": _name, "id": main.multiplayer.get_unique_id(), "client_match": main.lan_client_match,
			"tree_paused": paused, "pause_menu": main.hud.is_pause_menu_open(),
			"authority": main.authority.is_authority, "skirmish": main.skirmish != null}
	var pr = main.profile
	out.matches = pr.matches
	out.xp = pr.xp
	out.progress = main.last_match_progress.duplicate()
	var pw := {}
	for w in pr.weapons:
		pw[w] = pr.weapon_xp(String(w))
	out.pweapons = pw  # (Phase 19: weapon XP by weapon)
	out.pstats = {"wins": pr.wins, "losses": pr.losses, "draws": pr.draws, "kills": pr.kills, "deaths": pr.deaths,
			"abandoned": pr.abandoned, "best_rank": pr.best_rank, "recent": pr.recent.map(func(e: Dictionary) -> String: return String(e.match_id))}
	var saved = Profile.load_profile()
	out.saved = {"xp": saved.xp, "matches": saved.matches, "abandoned": saved.abandoned}
	var rs = main.hud.results
	var xp_lines := []
	for c in rs._xp_box.get_children():
		if c is Label:
			xp_lines.append(c.text)
	out.results = {"open": rs.is_open(), "title": rs.title.text, "summary": rs._summary.text, "xp": rs.xp_label.text,
			"lines": "\n".join(xp_lines), "promotion": rs.promotion_label.text, "rank": rs.rank_label.text,
			"grid": " | ".join(rs.grid.get_children().map(func(l) -> String: return l.text)),
			"buttons": rs._buttons.get_children().map(func(b) -> String: return b.text), "build_ms": rs.last_build_msec,
			"save_ms": main.last_save_msec,
			"challenges": "\n".join(rs.challenges_box.get_children().filter(func(l) -> bool: return l is Label).map(func(l) -> String: return l.text))}
	# Phase 21: the challenges this computer has completed (ids).
	out.challenges_done = (pr.challenges.get("completed", {}) as Dictionary).keys()
	out.challenges_done.sort()
	out.in_lobby = main.lan_open and not main.lan_client_match
	out.lobby_players = main.network.lobby.players().map(func(pl: Dictionary) -> String: return String(pl.name)) if main.network != null else []
	out.lobby_entries = {}
	if main.network != null:
		for pl in main.network.lobby.players():
			out.lobby_entries[String(pl.name)] = {"primary": pl.get("primary"), "sidearm": pl.get("sidearm"), "attachments": pl.get("attachments", {})}
	out.active_loadout = String(main.profile.loadouts.get("active", ""))
	if nm == null:
		return out
	out.spawned = nm.spawned
	out.pos = p.global_position
	out.yaw = p.rotation.y
	out.attachments = p.attachments.to_dict()
	out.ads = {"state": p.weapon.ads_state(), "amount": p.weapon.ads_amount(),
			"sight": p.weapon.ads_profile.id if p.weapon.ads_profile != null else ""}
	out.team = p.team
	out.slot = p.arsenal.current
	out.stats = nm.stats()
	out.duplicates = nm.duplicate_spawns_ignored
	var puppets := {}
	for id in nm.puppets:
		var pp = nm.puppets[id]
		if not is_instance_valid(pp):
			continue
		var st: Dictionary = pp.shown
		puppets[id] = {"bot": pp.is_bot, "alive": pp.alive, "name": pp.player_name, "team": pp.team, "pos": pp.global_position, "yaw": pp.rotation.y,
				"pitch": st.get("pitch", 0.0), "crouch": st.get("crouch", 0.0), "weapon": st.get("weapon_id", ""),
				"anim": pp.body.playing(), "visible": pp.visible, "buffer": pp.snapshots.size(),
				"attachments": pp.attachments.to_dict(), "gun": _gun_info(pp.body), "aiming": bool(st.get("aiming", false))}
	out.puppets = puppets
	# This computer runs no bots: no bot.gd (with a brain) anywhere in its tree. (A
	# whole-tree search, so only when asked: it costs a frame.)
	if _count_ai:
		_count_ai = false
		out.ai_nodes = root.find_children("*", "CharacterBody3D", true, false).filter(func(n: Node) -> bool: return "brain" in n).size()
	out.health = p.health
	out.alive = p.alive
	out.mag = p.arsenal.mag()
	out.reserve = p.arsenal.reserve()
	out.grenades = p.arsenal.grenades
	out.weapon = p.arsenal.weapon_id()
	out.reloading = p.arsenal.is_reloading()
	out.hits = _hits
	out.damage_taken = _damage_taken
	out.feed = main.hud.kill_feed_lines()
	out.end_screen = main.hud.is_end_screen_open()
	out.progress = main.last_match_progress.duplicate()
	out.lan_matches = main.profile.lan_matches
	if not main.profile.recent.is_empty():
		var last: Dictionary = main.profile.recent[main.profile.recent.size() - 1]
		out.last_match = {"map": String(last.get("map", "")), "mode": String(last.get("mode", "")), "result": String(last.get("result", ""))}
	out.matches = main.profile.matches
	out.xp = main.profile.xp
	var v = main.lan_view
	if v != null:
		out.view = {"over": v.over, "time_left": v.time_left, "rows": v.rows, "team_scores": v.team_scores,
				"kills": v.player_kills, "deaths": v.player_deaths, "killer": v.last_killer_name,
				"result": {"reason": v.result.get("reason", ""), "player_won": v.result.get("player_won", false),
						"draw": v.result.get("draw", false), "winner_team": v.result.get("winner_team", -1)},
				"mode": v.mode, "countdown": v.countdown_left,
				"zones": v.zones.map(func(z: Dictionary) -> Array: return [String(z.id), int(z.owner), float(z.value), bool(z.contested)])}
		# Phase 13: the map, fire held during the countdown, the HUD's zones and banner.
		out.map = String(main.level.map_id) if main.level != null and "map_id" in main.level else ""
		# Phase 23: the weather, and the interactive objects' states.
		out.weather = String(main.weather)
		out.env = Array(main.level.interactive.states()) if main.level != null and main.level.get("interactive") != null else []
		out.combat_enabled = main.authority.combat_enabled
		out.banner = main.hud.last_banner()
		out.chips = main.hud.objectives.shown() if main.hud.objectives.visible else {}
		out.countdown_text = String(main.hud.find_child("Countdown", true, false).text)
	if main.net_combat != null:
		out.combat = main.net_combat.stats()
		out.projectiles = main.net_combat.projectiles_received
	out.watch = {}
	for id in _watch:
		var w: Dictionary = _watch[id].duplicate()
		w.erase("last")
		var speeds: Array = w.get("speeds", []).duplicate()
		speeds.sort()
		w.p95 = speeds[int(speeds.size() * 0.95)] if not speeds.is_empty() else 0.0
		w.erase("speeds")
		out.watch[id] = w
	return out


func _on_physics() -> void:
	var nm = main.net_match if main != null else null
	if nm == null:
		return
	var t := Time.get_ticks_msec()
	for id in _watch:
		var w: Dictionary = _watch[id]
		if t > int(w.until) or not nm.puppets.has(id):
			continue
		var pp = nm.puppets[id]
		var st: Dictionary = pp.shown
		var pos: Vector3 = pp.global_position
		w.frames = int(w.frames) + 1
		w.max_y = maxf(float(w.max_y), pos.y)
		w.min_y = minf(float(w.min_y), pos.y)
		if not st.get("on_floor", true):
			w.airborne = true
		if st.get("reloading", false):
			w.reloading = true
		if not pp.alive:
			w.died = true
		elif w.get("died", false):
			w.revived = true
		if st.get("switching", false):
			w.switching = true
		var anim: String = pp.body.playing()
		if anim not in w.anims:
			w.anims.append(anim)
		var wid := String(st.get("weapon_id", ""))
		if wid != "" and wid not in w.weapons:
			w.weapons.append(wid)
		# Shown speed: distance over how far the render clock moved, the clock the
		# puppets move along (net_match.gd). Wall-clock time between frames isn't used:
		# on a busy PC frames come unevenly while the render clock stays smooth, so an
		# even walk looked 1.3 to 2 times too fast. A real jump still shows (the position
		# leaps, the clock doesn't), and so does a render clock that resets.
		var rt := float(nm._render_t)
		var dt := rt - float(w.get("last_rt", rt))
		if w.last != null and dt > 0.0005:
			var v := Vector2(pos.x - w.last.x, pos.z - w.last.z).length() / dt
			w.max_step = maxf(float(w.max_step), v)
			if not w.has("speeds"):
				w.speeds = []
			w.speeds.append(v)
		if w.last == null or dt > 0.0005:
			w.last = pos
			w.last_rt = rt


func _ended(reason: String) -> void:
	for i in 5:
		await process_frame
	_finish({"name": _name, "ended_reason": reason, "client_match": main.lan_client_match, "net_match": main.net_match != null,
			"mode": main.mode, "lan_open": main.lan_open, "authority": main.authority.is_authority,
			"browse": main.lan_menu.view == "browse"})


func _finish(result: Dictionary) -> void:
	if _done:
		return
	_done = true
	if _result_path != "":
		var f := FileAccess.open(_result_path, FileAccess.WRITE)
		f.store_string(JSON.stringify(result))
		f.close()
	quit(0)
