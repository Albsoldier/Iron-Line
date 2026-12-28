## Development progression tool (Phase 19), headless, on a test profile only:
##   godot --headless --path game --script res://tools/progression_dev.gd -- \
##     --profile=user://dev_profile.json [--reset] [--grant-xp=5000] [--set-level=12]
##     [--set-mastery=rifle:10 | --set-mastery=all:20] [--unlock-all]
##     [--simulate=kills:12,headshots:3,assists:4,objectives:2,result:win,weapon:rifle]
##     [--inspect]
## Steps run in the order given. It refuses the player's own profile (user://profile.json).
extends SceneTree

const Profile := preload("res://scripts/profile.gd")
const Dev := preload("res://scripts/dev/progression_dev.gd")
const Settings := preload("res://scripts/settings.gd")


func _initialize() -> void:
	Settings.file = "user://dev_tool_settings.cfg"  # never the player's settings
	var args := OS.get_cmdline_user_args()
	var path := ""
	for a in args:
		if a.begins_with("--profile="):
			path = a.get_slice("=", 1)
	if path == "" or path == Profile.PATH:
		print("REFUSED: give --profile=user://<test file>.json (not %s)" % Profile.PATH)
		quit(2)
		return
	Profile.file = path
	var p = Profile.load_profile()
	var code := 0
	for a in args:
		var why := ""
		if a == "--reset":
			why = Dev.reset(p)
		elif a.begins_with("--grant-xp="):
			why = Dev.grant_xp(p, int(a.get_slice("=", 1)))
		elif a.begins_with("--set-level="):
			why = Dev.set_level(p, int(a.get_slice("=", 1)))
		elif a.begins_with("--set-mastery="):
			var v := a.get_slice("=", 1)
			why = Dev.set_mastery(p, v.get_slice(":", 0), int(v.get_slice(":", 1)))
		elif a == "--unlock-all":
			why = Dev.unlock_all(p)
		elif a.begins_with("--simulate="):
			var m := {}
			var weapon := ""
			for kv in a.get_slice("=", 1).split(","):
				var k := kv.get_slice(":", 0)
				var v := kv.get_slice(":", 1)
				if k == "weapon":
					weapon = v
				elif k == "result" or k == "difficulty" or k == "mode":
					m[k] = v
				else:
					m[k] = int(v)
			if weapon != "":
				m.weapons = {weapon: {"kills": int(m.get("kills", 0)), "headshots": int(m.get("headshots", 0)),
						"assists": int(m.get("assists", 0)), "objectives": int(m.get("objectives", 0)), "used": true}}
			var r := Dev.simulate(p, m)
			why = String(r.get("error", ""))
			if why == "":
				print("simulated: +%d XP, level %d -> %d, new weapons %s, new attachments %d" % [int(r.xp_gained), int(r.level_before),
						int(r.level_after), str(r.new_weapons), (r.new_attachments as Array).size()])
		elif a == "--inspect":
			print(Dev.inspect(p))
		else:
			continue
		if why != "":
			print("ERROR %s: %s" % [a, why])
			code = 1
	quit(code)
