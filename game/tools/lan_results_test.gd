## Match results in LAN matches across separate Godot processes, run in CI:
##   godot --headless --path game --script res://tools/lan_results_test.gd
## This process is the host (the real game) and starts two client processes
## (lan_sync_client.gd, the real game). Four matches:
## 1. Team deathmatch with bots: the host's result and XP reach each client, victory on
##    one team and defeat on the other, a promotion, bots never earn XP, the result
##    sent again counts nothing, everyone back to the lobby, the host plays again.
## 2. A draw: a fresh match id and fresh match statistics; then A leaves the lobby and
##    joins again.
## 3. B leaves mid-match: abandoned, no XP; A (who rejoined) still earns its match.
## 4. The host leaves mid-match: nobody earns XP.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const Progression := preload("res://scripts/progression.gd")
const Ctl := preload("res://tools/lan_sync_ctl.gd")

const PORT := 28201
const CLIENTS := ["A", "B"]

var main
var ctl
var _failed := false
var _count := 0
var _pids := {}
var _results := {}
var _ids := {}


func _initialize() -> void:
	load("res://scripts/lan_lobby.gd").countdown = 0  # (no "get ready" countdown: these tests fire at once)
	Settings.file = "user://test_results_host_settings.cfg"
	Profile.file = "user://test_results_host_profile.json"
	for ext in ["", ".tmp", ".bak"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Profile.file + ext))
	create_timer(300.0).timeout.connect(func() -> void:
		_fail("timed out: the test stopped part-way (see errors above)")
		_end())
	_run.call_deferred()


func _until(cond: Callable, seconds: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if cond.call():
			return true
		await process_frame
	return bool(cond.call())


func _wait(seconds: float) -> void:
	await _until(func() -> bool: return false, seconds)


func _act(who: String, action: String, args := []) -> Dictionary:
	var id: int = _ids[who]
	if ctl.reports.has(id):
		ctl.reports[id].erase("state")
	ctl.act.rpc_id(id, action, args)
	await _until(func() -> bool: return ctl.reports.has(id) and ctl.reports[id].has("state"), 10.0)
	return ctl.reports[id].get("state", {}) if ctl.reports.has(id) else {}


func _report(who: String) -> Dictionary:
	return await _act(who, "report")


func _sk():
	return main.skirmish


func _soldier(id: int):
	return main.net_match.soldiers.get(id)


func _client_profile(who: String) -> Dictionary:
	var text := FileAccess.get_file_as_string("user://test_sync_%s_profile.json" % who)
	var d = JSON.parse_string(text) if text != "" else null
	return d if d is Dictionary else {}


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	ctl = Ctl.new()
	main.add_child(ctl)
	await _wait(0.2)
	main.profile.name = "Host"
	main.open_lan()
	main.network.game_port = PORT
	main.network.discovery_port = PORT + 1
	_check(main.lan_menu.host_game() == "", "the real game hosts")
	for who in CLIENTS:
		var result := ProjectSettings.globalize_path("user://test_results_result_%s.json" % who)
		DirAccess.remove_absolute(result)
		_results[who] = result
		_pids[who] = OS.create_process(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
				"--script", "res://tools/lan_sync_client.gd", "--", "--iron-line-port=%d" % PORT,
				"--iron-line-discovery-port=%d" % (PORT + 1), "--name=" + who, "--result=" + result])
	var lobby = main.network.lobby
	if not _check(await _until(func() -> bool: return lobby.players().size() == 3, 60.0), "two client processes join: three players"):
		_end()
		return
	for p in lobby.players():
		_ids[String(p.name)] = int(p.id)

	await _victory_and_defeat()
	await _draw_then_rejoin()
	await _client_leaves()
	await _host_leaves()
	_end()


func _start(settings: Dictionary, from_lobby := true) -> bool:
	var lobby = main.network.lobby
	if from_lobby:
		var why: String = lobby.set_settings(settings)
		_check(why == "", "settings %s %s" % [str(settings), why])
		_check(lobby.start_match() == "", "the host starts the match")
	var everyone_in := func() -> bool:
		return main.lan_match_running() and main.net_combat != null and not main.skirmish.over \
				and main.net_match._ready_peers.size() == lobby.players().size() - 1
	var ok := await _until(everyone_in, 20.0)
	_check(ok, "every client is in the match")
	await _wait(1.5)  # past the spawn protection
	# The bots can't see: the test decides who scores.
	for b in main.skirmish.bots:
		var blind: Dictionary = b.skill.duplicate()
		blind.sight_range = 0.5
		b.skill = blind
		b.trigger = false
	return ok


## `killer` (a peer id) kills an enemy bot `n` times.
func _kills(killer: int, n: int) -> void:
	var k = _soldier(killer)
	for i in n:
		var victim = main.skirmish.bots.filter(func(b) -> bool: return b.team != k.team)[0]
		if not victim.alive:
			victim.respawn_at(main.skirmish.pick_spawn(victim.team))
			await _wait(0.1)
		# (Phase 19: as a shot from the weapon in hand, so the host credits that weapon.)
		main.authority.damage_source = String(k.arsenal.weapon_id())
		victim.take_damage(999, "body", k.global_position, k)
		main.authority.damage_source = ""
		await _wait(0.1)


func _results_open(who: String) -> Dictionary:
	var r := {}
	var deadline := Time.get_ticks_msec() + 10000
	while Time.get_ticks_msec() < deadline:
		r = await _report(who)
		if r.get("results", {}).get("open", false) and r.get("progress", {}).has("xp_gained"):
			break
		await _wait(0.02)
	return r


# --- Match 1 ----------------------------------------------------------------------

func _victory_and_defeat() -> void:
	var a_xp0 := Progression.rank_xp(1) - 100  # 100 XP from Private
	await _act("A", "set_xp", [a_xp0])
	await _start({"mode": "tdm", "team_size": 3, "score_limit": 30, "time_limit": 300, "difficulty": "normal", "bots": "fill"})
	var sk = _sk()
	var a_team: int = _soldier(_ids.A).team
	var b_team: int = _soldier(_ids.B).team
	_check(a_team != b_team, "A and B are on different teams (%d, %d)" % [a_team, b_team])
	var a_weapon := String(_soldier(_ids.A).arsenal.weapon_id())
	await _kills(_ids.A, 2)
	_check(sk.team_score(a_team) == 2, "A scores two kills for their team")
	var host_team: int = _soldier(1).team
	var nc = main.net_combat
	var t0 := Time.get_ticks_msec()
	sk._end("score")  # the host decides when the match is over
	var sent: Array = nc._last_result.duplicate(true)  # what the host sent (its match nodes go now)
	var ra := await _results_open("A")
	var sync_ms := Time.get_ticks_msec() - t0
	var rb := await _results_open("B")
	print("  match end reaches A's results screen within %d ms (polled, includes the report's round trip)" % sync_ms)
	_check(ra.results.open and ra.results.title == "VICTORY", "A's team won: VICTORY (%s)" % ra.results.get("title"))
	_check(rb.results.open and rb.results.title == "DEFEAT", "B's team lost: DEFEAT (%s)" % rb.results.get("title"))
	_check(main.hud.results.is_open() and main.hud.results.title.text == ("VICTORY" if host_team == a_team else "DEFEAT"),
			"the host's own screen agrees (%s)" % main.hud.results.title.text)
	var rows: Array = sent[1]
	var row_of := func(id: int) -> Dictionary:
		for r in rows:
			if int(r.id) == id:
				return r
		return {}
	var a_award := int(row_of.call(_ids.A).get("xp", -1))
	_check(a_award == 250 + 2 * 100 + 500, "the host awards A 950 XP: completion, two kills, the win (%d)" % a_award)
	_check(int(row_of.call(_ids.B).get("xp", -1)) == 250, "and B 250: completion (a defeat gives nothing more)")
	_check((row_of.call(_ids.A).get("progress", {}).get("weapons", {}).get(a_weapon, {}) as Dictionary).get("kills", 0) == 2,
			"the host sends A's counts: two kills with its %s (Phase 19)" % a_weapon)
	_check(rows.filter(func(r: Dictionary) -> bool: return r.bot).all(func(r: Dictionary) -> bool: return not r.has("xp")),
			"bots get no XP")
	# (Phase 21: challenges completed by the match add their own XP: challenge_xp.)
	var a_ch := int(ra.progress.get("challenge_xp", 0))
	_check(int(ra.progress.xp_gained) == a_award and ra.xp == a_xp0 + a_award + a_ch and ra.saved.xp == ra.xp,
			"A records the host's award and saves it on A's computer (%d XP, %d of it from challenges)" % [ra.xp, a_ch])
	# Phase 21: challenges from the host's counts. Two kills in a row, no deaths: the host
	# sends A's streak; A's computer completes its first challenges from it, once.
	var a_prog: Dictionary = row_of.call(_ids.A).get("progress", {})
	_check(int(a_prog.get("best_streak", -1)) == 2 and int((a_prog.get("weapons", {}).get(a_weapon, {}) as Dictionary).get("best_streak", -1)) == 2,
			"the host sends A's streak: 2, with its %s (Phase 21)" % a_weapon)
	var a_done: Array = (ra.progress.get("challenges", []) as Array).map(func(c: Dictionary) -> String: return String(c.id))
	_check("c:first_contact" in a_done and "c:first_win" in a_done and "a:first_blood" in a_done and ("w:%s:streak:bronze" % a_weapon) in a_done,
			"A completes First Contact, Victory, First Blood and its weapon's Bronze Streak (%s)" % str(a_done))
	_check(a_ch > 0 and String(ra.results.get("challenges", "")).contains("CHALLENGES"), "A's results screen lists them (%s)" % ra.results.get("challenges", ""))
	_check(ra.results.lines.contains("Kills 2") and ra.results.lines.contains("K/D 2.00 (no deaths)"), "A's kills, deaths and K/D")
	_check(int(ra.pweapons.get(a_weapon, 0)) == 200 + int(ra.progress.get("challenge_weapon_xp", 0)),
			"A's computer turns them into weapon XP for that weapon only, plus its challenges' (%s)" % str(ra.pweapons))
	_check(ra.results.xp.contains("+950 XP") and ra.results.promotion == "PROMOTED TO PRIVATE" and ra.pstats.best_rank == 1,
			"A is promoted to Private (%s / %s)" % [ra.results.xp, ra.results.promotion])
	_check(ra.results.rank.begins_with("Private"), "A's rank line (%s)" % ra.results.rank)
	_check(ra.results.summary.contains("2") and ra.results.grid.contains("· bot"), "the team scores, and bots marked on the scoreboard")
	_check(rb.pstats.losses == 1 and rb.matches == 1 and rb.xp == 250 + int(rb.progress.get("challenge_xp", 0)) and rb.results.promotion == "",
			"B: one defeat, 250 XP (+%d from challenges), no promotion" % int(rb.progress.get("challenge_xp", 0)))
	_check(ra.results.buttons == ["Return to lobby", "Main menu"], "a client can return to the lobby (%s)" % [ra.results.buttons])
	var host_buttons: Array = main.hud.results._buttons.get_children().map(func(b) -> String: return b.text)
	_check(host_buttons == ["Play again", "Return to lobby", "Main menu"], "the host can play again (%s)" % [host_buttons])
	_check(main.profile.matches == 1 and main.profile.recent[-1].match_id == sk.match_id, "the host records its own match once")

	# The result arrives again (a resend, a slow network): nothing is counted twice.
	await _act("A", "redeliver", sent)
	await _act("A", "redeliver", sent)
	var ra2 := await _report("A")
	_check(ra2.xp == ra.xp and ra2.matches == 1 and ra2.pstats.recent.size() == 1 and ra2.pweapons == ra.pweapons
			and ra2.challenges_done == ra.challenges_done,
			"the result sent twice more: A counts it once (weapon XP and challenges too)")
	_check(ra2.results.title == "VICTORY", "and A's screen still shows it")

	# Everyone back to the lobby; the host plays again.
	var first_id: String = sk.match_id
	await _act("A", "press", ["Return to lobby"])
	await _act("B", "press", ["Return to lobby"])
	await _wait(0.3)
	ra = await _report("A")
	_check(ra.in_lobby and not ra.results.open and main.network.lobby.players().size() == 3,
			"Return to lobby: A is in the lobby, the LAN game goes on with three players")
	for b in main.hud.results._buttons.get_children():
		if b.text == "Play again":
			b.pressed.emit()
	await _start({}, false)
	_check(_sk() != sk and _sk().match_id != first_id, "Play again: a new match with a new id")
	_check(_sk().team_score(0) == 0 and _sk().team_score(1) == 0 and _sk().player_kills == 0, "match statistics start again at zero")
	ra = await _report("A")
	_check(ra.view.kills == 0 and ra.view.deaths == 0 and not ra.results.open, "on A's screen too")


# --- Match 2 ----------------------------------------------------------------------

func _draw_then_rejoin() -> void:
	var a0 := await _report("A")
	_sk()._end("time")  # nobody scored
	var ra := await _results_open("A")
	var rb := await _results_open("B")
	_check(ra.results.title == "DRAW" and rb.results.title == "DRAW", "no score at time-up: a draw for both")
	_check(ra.pstats.draws == 1 and ra.matches == 2 and ra.xp == a0.xp + 500 + int(ra.progress.get("challenge_xp", 0)),
			"A: a draw, 500 XP (250 + 250, +%d from challenges)" % int(ra.progress.get("challenge_xp", 0)))
	_check(ra.pstats.recent.size() == 2 and ra.pstats.recent[0] != ra.pstats.recent[1], "two matches in A's history, with different ids")
	await _act("A", "press", ["Return to lobby"])
	await _act("B", "press", ["Return to lobby"])
	main.back_to_menu()  # the host's Return to lobby
	await _wait(0.5)
	_check(main.lan_open and not main.lan_match_running(), "the host is back in its lobby")
	# A leaves the LAN game and joins it again.
	var old_id: int = _ids.A
	ctl.act.rpc_id(old_id, "rejoin", [])
	var lobby = main.network.lobby
	_check(await _until(func() -> bool: return lobby.players().size() == 2, 10.0), "A leaves the lobby")
	_check(await _until(func() -> bool: return lobby.players().size() == 3, 20.0), "and joins again")
	for p in lobby.players():
		_ids[String(p.name)] = int(p.id)
	_check(_ids.A != old_id, "A has a new peer id (%d)" % _ids.A)
	await _wait(0.5)


# --- Match 3 ----------------------------------------------------------------------

func _client_leaves() -> void:
	var ra0 := await _report("A")
	var rb0 := await _report("B")
	_check(ra0.matches == 2 and ra0.pstats.recent.size() == 2, "A's profile survived leaving and joining again")
	await _start({"mode": "tdm", "team_size": 2, "score_limit": 30, "time_limit": 300, "difficulty": "hard", "bots": "fill"})
	await _kills(_ids.A, 1)
	# B leaves mid-match: the game goes back to single player and B's process ends.
	ctl.act.rpc_id(_ids.B, "back_to_menu", [])
	_check(await _until(func() -> bool: return not OS.is_process_running(_pids.B), 15.0), "B leaves mid-match")
	var bp := _client_profile("B")
	_check(int(bp.get("stats", {}).get("abandoned", -1)) == 1, "B's computer counts the match as abandoned (%s)" % bp.get("stats", {}).get("abandoned"))
	_check(int(bp.get("xp", -1)) == rb0.xp and int(bp.get("stats", {}).get("matches", -1)) == 2,
			"with no XP and no match added (%s XP)" % bp.get("xp"))
	_ids.erase("B")
	await _wait(0.5)
	var a_team: int = _soldier(_ids.A).team
	var won: bool = _sk().leading_team() == a_team
	_sk()._end("score")
	var ra := await _results_open("A")
	var expected := int(round((250 + 100 + (500 if won else 0)) * 1.5))
	_check(ra.matches == 3 and int(ra.progress.xp_gained) == expected, "A, after joining again, still earns the match: +%d on Hard (%s)"
			% [expected, ra.progress.get("xp_gained")])
	_check(ra.pstats.recent.size() == 3, "and it's in A's history")
	await _act("A", "press", ["Return to lobby"])
	main.back_to_menu()
	await _wait(0.5)


# --- Match 4 ----------------------------------------------------------------------

func _host_leaves() -> void:
	var ra0 := await _report("A")
	var host_abandoned: int = main.profile.abandoned
	var host_xp: int = main.profile.xp
	await _start({"mode": "tdm", "team_size": 2, "score_limit": 30, "time_limit": 300, "difficulty": "normal", "bots": "fill"})
	await _kills(_ids.A, 2)
	main.leave_lan_to_menu()  # the host's Main menu, mid-match
	_check(main.profile.abandoned == host_abandoned + 1 and main.profile.xp == host_xp, "the host's own match counts as abandoned, no XP")
	_check(await _until(func() -> bool: return not main.network.is_online() and not main.lan_open, 5.0), "the host has left the LAN game (online %s, lan open %s)" % [main.network.is_online(), main.lan_open])
	_check(await _until(func() -> bool: return not OS.is_process_running(_pids.A), 20.0), "A's game sees the host go")
	var ap := _client_profile("A")
	_check(int(ap.get("xp", -1)) == ra0.xp and int(ap.get("stats", {}).get("matches", -1)) == 3,
			"A earns nothing from the unfinished match (%s XP)" % ap.get("xp"))
	var text := FileAccess.get_file_as_string(_results.A)
	var r = JSON.parse_string(text) if text != "" else null
	_check(r is Dictionary and r.ended_reason == "The host closed the game." and r.mode == "range", "A goes back to single player")


func _end() -> void:
	for who in _pids:
		if OS.is_process_running(_pids[who]):
			OS.kill(_pids[who])
	print("")
	if _failed:
		print("LAN RESULTS TEST FAILED")
		quit(1)
	else:
		print("lan results test passed: %d checks" % _count)
		quit(0)


func _check(ok: bool, what: String) -> bool:
	_count += 1
	if ok:
		print("  ok   " + what)
	else:
		_fail(what)
	return ok


func _fail(what: String) -> void:
	_failed = true
	print("  FAIL " + what)
