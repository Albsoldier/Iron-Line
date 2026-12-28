## Weapon attachments over LAN (Phase 16), across separate Godot processes, run in CI:
##   godot --headless --path game --script res://tools/lan_attachments_test.gd
## This process is the host (the real game, with its own attachments); it starts two
## client processes (lan_sync_client.gd, the real game):
## - A brings a valid configuration;
## - B brings invalid entries (unknown ids, wrong categories, incompatible, an unknown
##   weapon, junk) and one valid one, and loads the match late (it gets everyone's
##   configuration when it is ready, after the others).
## Checks: the host keeps only what is valid; every computer shows every soldier's
## (players' and bots') configuration, on the gun it holds; switching weapons shows
## the other weapon's configuration; nothing about the weapons' behaviour changes.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const Ctl := preload("res://tools/lan_sync_ctl.gd")
const AttachmentCatalog := preload("res://scripts/weapons/attachment_catalog.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")

const PORT := 28041
const HOST_CONFIG := {"rifle": {"optic": "reflex_mini", "underbarrel": "tac_light"}}
const A_CONFIG := {"rifle": {"optic": "holo", "muzzle": "suppressor", "stock": "skeleton_stock", "finish": "tan"},
		"pistol": {"optic": "reflex_mini", "muzzle": "suppressor"}}
const B_SENT := {
	"rifle": {"optic": "laser_cannon", "muzzle": "holo", "magazine": "mag_extended"},  # unknown, wrong category, valid
	"smg": {"optic": "scope_8x"},          # doesn't fit the K5
	"bazooka": {"optic": "red_dot"},       # no such weapon
	"pistol": "not a configuration",       # junk
	"lmg_anvil": {"optic": "holo"},        # fits, but locked for what B states (Phase 19)
}
const B_KEPT := {"rifle": {"magazine": "mag_extended"}}
## Phase 18: B brings weapons from the expanded arsenal.
const B_WEAPONS := "lmg_anvil,pistol_viper"

var main
var ctl
var _failed := false
var _count := 0
var _pids := {}
var _ids := {}


func _initialize() -> void:
	load("res://scripts/lan_lobby.gd").countdown = 0
	Settings.file = "user://test_attach_host_settings.cfg"
	Profile.file = "user://test_attach_host_profile.json"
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


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	ctl = Ctl.new()
	main.add_child(ctl)
	await _wait(0.2)
	main.profile.name = "Host"
	main.profile.attachments = HOST_CONFIG.duplicate(true)
	main.profile.active_loadout().primary_config = HOST_CONFIG.rifle.duplicate()  # (Phase 20: the active loadout)
	# Phase 19: attachments unlock with mastery. The host and A have everything; B has
	# level 20 and mastery 8, but states mastery 1 (8 on the AR-7) to the host and sends
	# its attachments unfiltered, like a tampered client.
	var Dev = load("res://scripts/dev/progression_dev.gd")
	Dev.set_level(main.profile, 50)
	Dev.set_mastery(main.profile, "all", 20)
	main.open_lan()
	main.network.game_port = PORT
	main.network.discovery_port = PORT + 1
	_check(main.lan_menu.host_game() == "", "the real game hosts")
	for who in ["A", "B"]:
		var result := ProjectSettings.globalize_path("user://test_attach_result_%s.json" % who)
		DirAccess.remove_absolute(result)
		var args := ["--headless", "--path", ProjectSettings.globalize_path("res://"),
				"--script", "res://tools/lan_sync_client.gd", "--", "--iron-line-port=%d" % PORT,
				"--iron-line-discovery-port=%d" % (PORT + 1), "--name=" + who, "--result=" + result,
				"--attachments=" + JSON.stringify(A_CONFIG if who == "A" else B_SENT)]
		if who == "B":
			args.append("--load-delay=2.5")  # B is ready last: it gets everyone at once, late
			args.append("--weapons=" + B_WEAPONS)  # (Phase 18) a new primary and sidearm
			args.append("--progress=level=20,all=8")
			args.append("--claim=level=20,all=1,rifle=8")
		else:
			args.append("--progress=level=50,all=20")
		_pids[who] = OS.create_process(OS.get_executable_path(), args)
	var lobby = main.network.lobby
	if not _check(await _until(func() -> bool: return lobby.players().size() == 3, 60.0), "two client processes join: three players"):
		_end()
		return
	for p in lobby.players():
		_ids[String(p.name)] = int(p.id)

	# 1. The lobby: the host keeps what is valid, drops the rest.
	var entries := {}
	for p in lobby.players():
		entries[String(p.name)] = p.get("attachments", {})
	_check(entries.Host == HOST_CONFIG, "the host's own configuration is in the lobby (%s)" % str(entries.Host))
	_check(entries.A == A_CONFIG, "A's valid configuration is kept as sent (%s)" % str(entries.A))
	_check(entries.B == B_KEPT, "B's invalid entries are dropped, its valid one kept (%s)" % str(entries.B))
	_check(lobby.rejected_attachments >= 5, "the host counted B's rejected entries (%d)" % lobby.rejected_attachments)
	_check(lobby.refused_locked >= 1 and not entries.B.has("lmg_anvil"),
			"the host refuses what B's stated progression doesn't unlock: the holographic sight on its MG-60 (Phase 19, %d)" % lobby.refused_locked)

	# 1b. Phase 20: A picks another loadout in the lobby (the K5 with a finish); the
	# host checks it and everyone sees it. Then A goes back to its first one.
	var first_loadout := String((await _act("A", "report")).get("active_loadout", ""))
	await _act("A", "loadout", ["Night", "smg", "pistol_viper", {"optic": "red_dot", "finish": "woodland"}])
	var a_entry := func() -> Dictionary:
		for p in lobby.players():
			if String(p.name) == "A":
				return p
		return {}
	_check(await _until(func() -> bool: return String(a_entry.call().get("primary", "")) == "smg", 5.0)
			and a_entry.call().sidearm == "pistol_viper" and a_entry.call().attachments.get("smg") == {"optic": "red_dot", "finish": "woodland"},
			"A changes loadout in the lobby: the host checks it and accepts it (%s)" % str(a_entry.call()))
	var seen_b: Dictionary = (await _act("B", "report")).get("lobby_entries", {}).get("A", {})
	_check(String(seen_b.get("primary", "")) == "smg" and seen_b.get("attachments", {}).get("smg") == {"optic": "red_dot", "finish": "woodland"},
			"B's lobby shows A's new loadout, finish included (%s)" % str(seen_b))
	await _act("A", "loadout_active", [first_loadout])
	_check(await _until(func() -> bool: return String(a_entry.call().get("primary", "")) == "rifle" and a_entry.call().attachments == A_CONFIG, 5.0),
			"and back to its first loadout")

	# 2. A match with bots.
	_check(lobby.set_settings({"mode": "tdm", "team_size": 3, "score_limit": 50, "time_limit": 300, "difficulty": "easy", "bots": "fill"}) == "", "settings")
	_check(lobby.start_match() == "", "the host starts the match")
	var everyone_in := func() -> bool:
		return main.lan_match_running() and main.net_combat != null and main.net_match._ready_peers.size() == 2
	_check(await _until(everyone_in, 25.0), "both clients are in the match (B late)")
	await _wait(1.0)
	var nm = main.net_match
	var host_view := {}
	for id in nm.soldiers:
		host_view[id] = nm.soldiers[id].attachments.to_dict()
	_check(host_view[1] == HOST_CONFIG and host_view[_ids.A] == A_CONFIG and host_view[_ids.B] == B_KEPT,
			"the host's soldiers wear the lobby's configurations")
	var bots: Array = nm.soldiers.keys().filter(func(id: int) -> bool: return id < 0)
	_check(bots.size() == 3, "three bots fill the places")
	var bots_valid := true
	for id in bots:
		var cfg: Dictionary = host_view[id]
		for w in cfg:
			if AttachmentCatalog.clean(w, cfg[w]).config != cfg[w]:
				bots_valid = false
	_check(bots_valid, "every bot's configuration is valid (%s)" % str(bots.map(func(id: int) -> Dictionary: return host_view[id])))

	for who in ["A", "B"]:
		var r := await _act(who, "report")
		var seen: Dictionary = r.get("puppets", {})
		var all_match := true
		var guns_match := true
		for id in nm.soldiers:
			if id == _ids[who]:
				continue
			if not seen.has(id):
				all_match = false
				continue
			# (Only the weapons a soldier carries travel: Phase 16. B carries no rifle since
			# Phase 18, so its rifle configuration stays on the host.)
			var carried: Dictionary = nm.soldiers[id].attachments.for_weapons(nm.soldiers[id].arsenal.weapon_ids())
			if seen[id].attachments != carried:
				all_match = false
				print("  info %s sees soldier %d wearing %s; the host sends %s" % [who, id, str(seen[id].attachments), str(carried)])
			var gun: Dictionary = seen[id].gun
			var w := String(gun.get("weapon", ""))
			if String(gun.get("key", "")) != AttachmentCatalog.key(host_view[id].get(w, {})):
				guns_match = false
		_check(all_match, "%s sees every other soldier's configuration as the host has it (players and bots)" % who)
		_check(guns_match, "%s: each soldier's gun wears its configuration" % who)
		var mine = nm.soldiers[_ids[who]]
		_check(r.get("attachments", {}) == mine.attachments.for_weapons(mine.arsenal.weapon_ids()),
				"%s's own player wears what the host accepted, for the weapons it carries" % who)

	# 3. Switching weapons: the other weapon's configuration shows.
	var a_id: int = _ids.A
	var pistol_slot := 1  # a match loadout: the main weapon, then the pistol
	await _act("A", "switch", [pistol_slot])
	await _wait(1.5)
	var rb := await _act("B", "report")
	var gun_b: Dictionary = rb.get("puppets", {}).get(a_id, {}).get("gun", {})
	_check(String(gun_b.get("weapon", "")) == "pistol" and String(gun_b.get("key", "")) == AttachmentCatalog.key(A_CONFIG.pistol),
			"after A switches to the pistol, B sees the pistol with A's pistol configuration (%s)" % str(gun_b))
	var tip: Vector3 = gun_b.get("tip", Vector3.ZERO)
	_check(tip.z < -0.2, "and its muzzle (for tracers and the flash) is at the suppressor's end (z %.3f)" % tip.z)

	# 3b. Aiming down sights (Phase 17): A aims through the P9's mini reflex. Its view
	# is its own (nothing new on the network); others see it aiming, as before.
	var pos_before: Vector3 = (await _act("B", "report")).get("puppets", {}).get(a_id, {}).get("pos", Vector3.ZERO)
	await _act("A", "ads", [true])
	await _act("A", "move", [1.0, 0.0])
	await _wait(1.2)
	var ra := await _act("A", "report")
	_check(String(ra.get("ads", {}).get("state", "")) == "aiming" and String(ra.get("ads", {}).get("sight", "")) == "reflex_mini",
			"A aims through its own mini reflex sight (%s)" % str(ra.get("ads", {})))
	var rb2 := await _act("B", "report")
	var pa: Dictionary = rb2.get("puppets", {}).get(a_id, {})
	_check(bool(pa.get("aiming", false)) and String(pa.get("gun", {}).get("key", "")) == AttachmentCatalog.key(A_CONFIG.pistol),
			"B sees A aiming, with the same optic on its gun")
	_check((pa.get("pos", Vector3.ZERO) as Vector3).distance_to(pos_before) > 0.5, "and moving while aimed: movement sync carries on")
	await _act("A", "move", [0.0, 0.0])
	await _act("A", "ads", [false])

	# 3c. The expanded arsenal (Phase 18): B joined (late) with the MG-60 and the MP-18.
	var b_id: int = _ids.B
	var b_soldier = nm.soldiers[b_id]
	_check(b_soldier.weapon.weapon_ids() == ["lmg_anvil", "pistol_viper"], "the host gives B its chosen MG-60 and MP-18 (%s)" % str(b_soldier.weapon.weapon_ids()))
	var lobby_b: Dictionary = lobby.players().filter(func(e: Dictionary) -> bool: return int(e.id) == b_id)[0]
	_check(String(lobby_b.get("primary")) == "lmg_anvil" and String(lobby_b.get("sidearm")) == "pistol_viper", "the lobby lists B's weapons")
	var seen_by_a: Dictionary = (await _act("A", "report")).get("puppets", {}).get(b_id, {}).get("gun", {})
	_check(String(seen_by_a.get("weapon", "")) == "lmg_anvil", "A sees B holding the MG-60 (%s)" % str(seen_by_a))
	await _act("B", "switch", [1])
	await _wait(1.5)
	seen_by_a = (await _act("A", "report")).get("puppets", {}).get(b_id, {}).get("gun", {})
	_check(String(seen_by_a.get("weapon", "")) == "pistol_viper" and String(b_soldier.arsenal.weapon_id()) == "pistol_viper",
			"B switches to its MP-18: the host and A see it (%s)" % str(seen_by_a))

	# 4. Gameplay unchanged: on the host, A's soldier's weapon has the game's own stats.
	var a_soldier = nm.soldiers[a_id]
	var w: String = a_soldier.arsenal.weapon_id()
	var st: Dictionary = a_soldier.arsenal.stats()
	var base: Dictionary = WeaponData.WEAPONS[w]
	_check(["damage", "fire_rate", "mag", "reload_time"].all(func(k: String) -> bool: return not base.has(k) or st.get(k) == base[k]),
			"the weapon's stats are the game's own, whatever it wears (%s)" % w)
	_end()


func _end() -> void:
	for who in _pids:
		if OS.is_process_running(_pids[who]):
			OS.kill(_pids[who])
	if _failed:
		print("LAN ATTACHMENTS TEST FAILED")
		quit(1)
	else:
		print("lan attachments test passed: %d checks" % _count)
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
