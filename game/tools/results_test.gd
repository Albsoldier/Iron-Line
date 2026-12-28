## Headless match-results test, run in CI:
##   godot --headless --path game --fixed-fps 60 --script res://tools/results_test.gd
## Checks the XP breakdown (victory, defeat, draw, difficulty), ranks and promotions,
## duplicate and capped awards, the 20-match history, statistics saved and loaded,
## abandoned matches, and the results screen after real single-player matches.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Progression := preload("res://scripts/progression.gd")
const Profile := preload("res://scripts/profile.gd")

var _failed := false
var _count := 0
var main


func _initialize() -> void:
	Settings.file = "user://test_results_settings.cfg"
	Profile.file = "user://test_results_profile.json"
	for f in [Settings.file, Profile.file]:
		for ext in ["", ".tmp", ".bak"]:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(f + ext))
	create_timer(600.0).timeout.connect(func() -> void:
		_fail("timed out: the test stopped part-way (see errors above)")
		quit(1))
	_run.call_deferred()


func _run() -> void:
	_xp_rules()
	_ranks()
	_profile_awards()
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(5)
	await _victory_screen()
	await _defeat_screen()
	await _draw_and_ffa()
	await _consecutive_and_abandoned()
	main.queue_free()
	await process_frame
	print("")
	if _failed:
		print("RESULTS TEST FAILED")
		quit(1)
	else:
		print("results test passed: %d checks" % _count)
		quit(0)


# --- rules ----------------------------------------------------------------------------

func _xp_rules() -> void:
	# Phase 19 values (progression.json): completion 250, kill 100, headshot +50, assist
	# 50, objective 150, win 500, draw 250, loss 0.
	var x: Dictionary = Progression.rules().xp
	_check(int(x.completion) == 250 and int(x.kill) == 100 and int(x.headshot) == 50 and int(x.assist) == 50
			and int(x.objective) == 150 and int(x.result.win) == 500 and int(x.result.draw) == 250 and int(x.result.loss) == 0,
			"XP values: completion 250, kill 100, headshot 50, assist 50, objective 150, win 500, draw 250, loss 0")
	var win := Progression.xp_breakdown({"difficulty": "normal", "result": "win", "kills": 4, "headshots": 1})
	_check(win.completion == 250 and win.kills == 400 and win.headshots == 50 and win.result == 500 and win.total == 1200,
			"victory, 4 kills, 1 headshot on normal: 250+400+50+500 = 1200 (%d)" % win.total)
	var obj := Progression.xp_breakdown({"difficulty": "normal", "result": "loss", "kills": 1, "assists": 2, "objectives": 3})
	_check(obj.assists == 100 and obj.objectives == 450 and obj.total == 250 + 100 + 100 + 450,
			"assists and objectives: 2 x 50 and 3 x 150 (%d)" % obj.total)
	var loss := Progression.xp_breakdown({"difficulty": "normal", "result": "loss", "kills": 0, "headshots": 0})
	_check(loss.total == 250, "defeat with no kills: completion only, 250 (%d)" % loss.total)
	var draw := Progression.xp_breakdown({"difficulty": "easy", "result": "draw", "kills": 2, "headshots": 0})
	_check(draw.total == int(round((250 + 200 + 250) * 0.5)), "a draw on easy is halved (%d)" % draw.total)
	var night := Progression.xp_breakdown({"difficulty": "nightmare", "result": "win", "kills": 1, "headshots": 0})
	_check(night.total == (250 + 100 + 500) * 2 and is_equal_approx(night.multiplier, 2.0), "nightmare doubles it (%d)" % night.total)
	var cheat := Progression.xp_breakdown({"difficulty": "nightmare", "result": "win", "kills": 100000, "headshots": 900000,
			"assists": 100000, "objectives": 100000})
	var lim: Dictionary = Progression.rules().limits
	_check(cheat.kills == int(lim.max_kills) * 100 and cheat.headshots <= cheat.kills / 2 and cheat.assists == int(lim.max_assists) * 50
			and cheat.objectives == int(lim.max_objectives) * 150, "kills, headshots, assists and objectives are capped")
	var odd := Progression.xp_breakdown({"difficulty": "godlike", "result": "flawless", "kills": -5, "assists": -3})
	_check(odd.total == 250 and odd.kills == 0 and odd.assists == 0, "an unknown result or difficulty counts as a loss on normal; negatives as 0 (%d)" % odd.total)


func _ranks() -> void:
	var ranks: Array = Progression.ranks()
	var names := ranks.map(func(r: Dictionary) -> String: return String(r.name))
	_check(names == ["Recruit", "Private", "Corporal", "Sergeant", "Lieutenant", "Captain", "Major", "Colonel",
			"Brigadier", "Major General", "General"], "eleven ranks, Recruit to General (Phase 19: three above Colonel)")
	var rising := true
	for i in range(1, ranks.size()):
		rising = rising and Progression.rank_xp(i) > Progression.rank_xp(i - 1)
	_check(rising and Progression.rank_xp(0) == 0, "each rank needs more XP than the last, from 0")
	for i in ranks.size():
		_check(Progression.rank_xp(i) == int(Progression.levels()[int(ranks[i].level) - 1]),
				"%s starts at level %d (%d XP)" % [ranks[i].name, ranks[i].level, Progression.rank_xp(i)])
	var r0 := Progression.rank_info(0)
	_check(r0.name == "Recruit" and r0.next_name == "Private" and r0.progress == 0.0, "0 XP: Recruit, next Private")
	var p1 := Progression.rank_xp(1)
	var mid := Progression.rank_info(p1 / 2)
	_check(mid.name == "Recruit" and is_equal_approx(mid.progress, 0.5), "halfway to Private shows half a bar")
	_check(Progression.rank_info(p1).name == "Private" and Progression.rank_info(p1 - 1).name == "Recruit", "Private exactly at its threshold")
	var top := Progression.rank_info(Progression.max_xp())
	_check(top.name == "General" and top.next_xp == -1 and top.progress == 1.0, "General is the top, with a full bar")


func _profile_awards() -> void:
	var p = Profile.new()
	var m := {"match_id": "abc123", "map": "compound", "mode": "tdm", "difficulty": "normal", "duration": 312,
			"result": "win", "kills": 5, "deaths": 0, "headshots": 0}
	var r: Dictionary = p.apply_match(m)
	# (Phase 21: the first challenges it completes add their own XP: challenge_xp.)
	var total := 1250 + int(r.challenge_xp)
	_check(not r.duplicate and r.xp_gained == 1250 and p.xp == total and p.wins == 1 and p.deaths == 0,
			"zero deaths: the win counts (+%d, +%d from challenges)" % [r.xp_gained, int(r.challenge_xp)])
	var again: Dictionary = p.apply_match(m)
	_check(again.duplicate and again.xp_gained == 0 and p.xp == total and p.matches == 1 and again.challenges.is_empty(),
			"the same match id is never counted twice (nor its challenges)")
	var e: Dictionary = p.recent[-1]
	var fields_ok := true
	for k in ["match_id", "at", "map", "mode", "difficulty", "duration", "result", "kills", "deaths", "headshots", "xp", "lan"]:
		fields_ok = fields_ok and e.has(k)
	_check(fields_ok and e.match_id == "abc123" and int(e.duration) == 312 and int(e.xp) == 1250, "the history entry has every field")
	# Promotion: just below Private.
	p.xp = Progression.rank_xp(1) - 10
	var promo: Dictionary = p.apply_match({"match_id": "def", "mode": "ffa", "difficulty": "normal", "result": "loss",
			"kills": 0, "deaths": 7, "headshots": 0})
	_check(promo.promoted and promo.rank_before.name == "Recruit" and promo.rank_after.name == "Private",
			"crossing a threshold is a promotion")
	_check(p.best_rank == 1, "the highest rank is remembered")
	_check(p.losses == 1 and p.deaths == 7, "zero kills: the loss and deaths count")
	# Phase 19: a LAN match's XP comes from the host's counts, worked out here; an "xp"
	# figure is ignored, and the counts are capped.
	var lan: Dictionary = p.apply_match({"match_id": "lan1", "mode": "tdm", "difficulty": "normal", "result": "draw",
			"kills": 10_000_000, "deaths": 1, "headshots": 0, "xp": 10_000_000, "lan": true})
	_check(lan.xp_gained <= Profile.max_match_xp() and lan.xp_gained == Progression.xp_breakdown({"difficulty": "normal", "result": "draw",
			"kills": int(Progression.rules().limits.max_kills)}).total and p.lan_matches == 1,
			"a LAN match: XP from the host's counts, capped; a sent XP figure is ignored (%d)" % lan.xp_gained)
	var neg: Dictionary = p.apply_match({"match_id": "lan2", "mode": "tdm", "difficulty": "normal", "result": "loss",
			"kills": -50, "deaths": 0, "headshots": -3, "assists": -9, "xp": -500, "lan": true})
	_check(neg.xp_gained == 250 and p.kills >= 0, "negative counts count as nothing: never negative XP (%d)" % neg.xp_gained)
	# The history keeps the latest 20.
	for i in 30:
		p.apply_match({"match_id": "h%d" % i, "mode": "tdm", "difficulty": "easy", "result": "loss", "kills": 0, "deaths": 0, "headshots": 0})
	_check(p.recent.size() == 20 and p.recent[-1].match_id == "h29" and p.recent[0].match_id == "h10",
			"the history keeps the latest 20 matches (%d)" % p.recent.size())
	_check(p.matches == 34, "while the totals count all of them (%d)" % p.matches)
	var ids := {}
	for i in 50:
		ids[Profile._new_match_id()] = true
	_check(ids.size() == 50, "generated match ids are unique")
	# Saved and loaded.
	p.record_abandoned()
	_check(p.save(), "the profile saves")
	var q = Profile.load_profile()
	_check(q.xp == p.xp and q.matches == p.matches and q.best_rank == p.best_rank and q.abandoned == 1
			and q.recent.size() == 20 and q.recent[-1].match_id == "h29", "rank, statistics and history are loaded back")
	var r2: Dictionary = q.apply_match({"match_id": "h29", "mode": "tdm", "difficulty": "easy", "result": "win", "kills": 9, "deaths": 0, "headshots": 0})
	_check(r2.duplicate, "a match already saved is still refused after loading")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Profile.file))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Profile.file + ".bak"))


# --- real matches ---------------------------------------------------------------------

func _victory_screen() -> void:
	main.profile = Profile.new()
	main.profile.xp = Progression.rank_xp(1) - 50  # one match from Private
	main.play_match({"mode": "tdm", "allies": 1, "enemies": 2, "difficulty": "normal", "score_limit": 3, "time_limit": 300})
	await _frames(5)
	var m = main.skirmish
	var player = main.player
	_freeze(m)
	var enemies: Array = m.bots.filter(func(b) -> bool: return b.team == 1)
	await _frames(30)
	for i in 3:
		if not enemies[i % 2].alive:
			enemies[i % 2].respawn_at(m.pick_spawn(1))
		enemies[i % 2].take_damage(999, "body", player.global_position, player)
	await _frames(3)
	var rs = main.hud.results
	_check(m.over and rs.is_open(), "the results screen opens when the match ends")
	_check(rs.size == rs.get_viewport_rect().size and rs.size.x > 0, "covering the whole window (%s)" % rs.size)
	_check(rs._buttons.get_parent() != rs._box, "with its buttons outside the scrolling part, always in view")
	_check(rs.title.text == "VICTORY", "VICTORY")
	_check(rs._summary.text.contains("3") and rs._summary.text.contains("win"), "the winning team and the final scores (%s)" % rs._summary.text)
	_check(rs._sub.text.contains(":"), "the match length (%s)" % rs._sub.text)
	_check(int(m.result.duration) >= 0 and String(m.result.match_id).length() == 16, "the result carries the duration and a match id")
	_check(_xp_text(rs).contains("K/D 3.00 (no deaths)"), "K/D with no deaths (%s)" % _xp_text(rs))
	_check(rs.xp_label.text.begins_with("+") and rs.xp_label.text.contains("XP"), "the XP earned (%s)" % rs.xp_label.text)
	_check(_xp_text(rs).contains("Match completion  +250") and _xp_text(rs).contains("Eliminations  +300")
			and _xp_text(rs).contains("Victory  +500"), "the XP breakdown, item by item (%s)" % _xp_text(rs))
	_check(rs.promotion_label.text == "PROMOTED TO PRIVATE", "the promotion is announced (%s)" % rs.promotion_label.text)
	_check(rs.rank_label.text.begins_with("Private") and rs.rank_bar.value > 0.0 and rs.rank_bar.value < 1.0,
			"the rank and its progress bar (%s)" % rs.rank_label.text)
	_check(rs.grid.get_child_count() == 5 * 5, "the scoreboard: a header and four soldiers")
	_check(not _grid_text(rs).contains("· bot"), "with one human, bots aren't marked")
	_check(main.profile.best_rank == 1 and Profile.load_profile().xp == main.profile.xp, "saved on this computer")
	_check(rs.last_build_msec < 100.0, "built in %.1f ms" % rs.last_build_msec)
	print("  results screen built in %.2f ms, saved in %.2f ms" % [rs.last_build_msec, main.last_save_msec])
	var buttons: Array = rs._buttons.get_children().map(func(b) -> String: return b.text)
	_check(buttons == ["Play again", "Main menu"], "Play again and Main menu (%s)" % [buttons])
	# Reopening the screen or recording the same result again counts nothing.
	var xp: int = main.profile.xp
	var dup: Dictionary = main.record_match(m.report_for(player))
	_check(dup.get("note") == "This match was already counted." and main.profile.xp == xp, "the same match can't be recorded twice")
	main.hud.show_progress(dup)
	_check(rs.xp_label.text == "This match was already counted.", "and the screen says so")
	main.hud.show_state("ended")
	_check(main.profile.xp == xp and main.profile.matches == 1, "reopening the screen counts nothing")


func _defeat_screen() -> void:
	main.play_match({"mode": "tdm", "allies": 1, "enemies": 2, "difficulty": "normal", "score_limit": 2, "time_limit": 300})
	await _frames(5)
	var m = main.skirmish
	var player = main.player
	_freeze(m)
	var enemy = m.bots.filter(func(b) -> bool: return b.team == 1)[0]
	await _frames(30)
	player.take_damage(999, "body", enemy.global_position, enemy)
	await _frames(2)
	var ally = m.bots.filter(func(b) -> bool: return b.team == 0)[0]
	ally.take_damage(999, "body", enemy.global_position, enemy)
	await _frames(3)
	var rs = main.hud.results
	_check(m.over and rs.title.text == "DEFEAT", "DEFEAT (%s)" % rs.title.text)
	_check(_xp_text(rs).contains("Kills 0") and _xp_text(rs).contains("K/D 0.00"), "zero kills: K/D 0.00")
	_check(_xp_text(rs).contains("Result  +0") and _xp_text(rs).contains("Match completion  +250"), "a defeat earns completion only")
	_check(rs.promotion_label.text == "", "no promotion")
	_check(main.profile.losses == 1 and main.profile.deaths == 1, "the loss is counted")


func _draw_and_ffa() -> void:
	main.play_match({"mode": "tdm", "allies": 0, "enemies": 1, "difficulty": "easy", "score_limit": 30, "time_limit": 300})
	await _frames(5)
	var m = main.skirmish
	_freeze(m)
	m.time_left = 0.1
	await _frames(10)
	var rs = main.hud.results
	_check(m.over and rs.title.text == "DRAW" and m.result.draw, "a draw")
	_check(_xp_text(rs).contains("Draw  +250") and _xp_text(rs).contains("×0.5"), "draw XP, halved on easy")
	_check(main.profile.draws == 1, "the draw is counted")
	main.play_match({"mode": "ffa", "ffa_bots": 3, "difficulty": "normal", "score_limit": 2, "time_limit": 300})
	await _frames(5)
	m = main.skirmish
	_freeze(m)
	await _frames(30)
	var bot = m.bots[0]
	for i in 2:
		if not m.bots[1].alive:
			m.bots[1].respawn_at(m.pick_spawn(1))
		m.bots[1].take_damage(999, "body", bot.global_position, bot)
	await _frames(3)
	_check(m.over and rs.title.text == "DEFEAT" and rs._summary.text.contains("wins"), "free-for-all: someone else wins (%s)" % rs._summary.text)
	_check(rs.grid.get_child_count() == 5 * 5, "the free-for-all scoreboard")


func _consecutive_and_abandoned() -> void:
	var before: int = main.profile.matches
	var ids := {}
	for i in 3:
		main.play_match({"mode": "tdm", "allies": 0, "enemies": 1, "difficulty": "easy", "score_limit": 30, "time_limit": 300})
		await _frames(5)
		_freeze(main.skirmish)
		main.skirmish.time_left = 0.05
		await _frames(8)
		ids[String(main.skirmish.match_id)] = true
	_check(ids.size() == 3 and main.profile.matches == before + 3, "three matches in a row: three ids, three records")
	_check(not main.hud.results.is_open() or main.skirmish.over, "the screen only shows after a match")
	# Leaving a match part-way earns nothing.
	var xp: int = main.profile.xp
	var n: int = main.profile.matches
	main.play_match({"mode": "tdm", "allies": 0, "enemies": 1, "difficulty": "easy", "score_limit": 30, "time_limit": 300})
	await _frames(10)
	main.back_to_menu()
	await _frames(3)
	_check(main.profile.xp == xp and main.profile.matches == n, "leaving a match part-way earns no XP")
	_check(not main.hud.results.is_open(), "and shows no results")


# --- helpers --------------------------------------------------------------------------

func _xp_text(rs) -> String:
	var parts := []
	for c in rs._xp_box.get_children():
		if c is Label:
			parts.append(c.text)
	return "\n".join(parts)


func _grid_text(rs) -> String:
	return " ".join(rs.grid.get_children().map(func(l) -> String: return l.text))


func _freeze(m) -> void:
	for b in m.bots:
		b.process_mode = Node.PROCESS_MODE_DISABLED
		b.trigger = false


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _check(ok: bool, what: String) -> void:
	_count += 1
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_failed = true


func _fail(what: String) -> void:
	_failed = true
	print("  FAIL " + what)
