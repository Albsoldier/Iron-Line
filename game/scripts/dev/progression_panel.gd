## The development progression panel (Phase 19): F9 in the menu or on the training
## ground, in development builds (or with --iron-line-dev). Its buttons work only on
## the isolated test profile the game uses when started with --iron-line-dev-profile;
## on the player's own profile it says why and does nothing. dev/progression_dev.gd
## does the work.
extends PanelContainer

const UI := preload("res://scripts/ui_theme.gd")
const Dev := preload("res://scripts/dev/progression_dev.gd")
const Progression := preload("res://scripts/progression.gd")

var main
var output: Label
var _weapon := "rifle"


func setup(the_main) -> void:
	main = the_main
	name = "ProgressionPanel"
	add_theme_stylebox_override("panel", UI.box(UI.BG, UI.WARN, 1, 2, Vector2(16, 12)))
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	position = Vector2(20, 60)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	add_child(v)
	v.add_child(UI.label("DEV  ·  PROGRESSION (test profile only)", UI.SIZE_BODY, UI.WARN))
	if main.player != null and main.player.arsenal != null:
		_weapon = String(main.player.arsenal.weapon_id())
	var row1 := HBoxContainer.new()
	v.add_child(row1)
	_btn(row1, "+1,000 XP", func() -> String: return Dev.grant_xp(main.profile, 1000))
	_btn(row1, "Level +1", func() -> String: return Dev.set_level(main.profile, main.profile.level() + 1))
	_btn(row1, "Level 50", func() -> String: return Dev.set_level(main.profile, Progression.max_level()))
	var row2 := HBoxContainer.new()
	v.add_child(row2)
	_btn(row2, "%s mastery +1" % _weapon, func() -> String: return Dev.set_mastery(main.profile, _weapon, main.profile.weapon_level(_weapon) + 1))
	_btn(row2, "All mastery 20", func() -> String: return Dev.set_mastery(main.profile, "all", Progression.max_mastery()))
	var row3 := HBoxContainer.new()
	v.add_child(row3)
	_btn(row3, "Unlock all", func() -> String: return Dev.unlock_all(main.profile))
	_btn(row3, "Reset", func() -> String: return Dev.reset(main.profile))
	_btn(row3, "Simulate a win", func() -> String:
		var r := Dev.simulate(main.profile, {"kills": 12, "headshots": 3, "assists": 4, "objectives": 2, "result": "win",
				"weapons": {_weapon: {"kills": 12, "headshots": 3, "assists": 4, "objectives": 2, "used": true}}})
		return String(r.get("error", "")))
	output = UI.label("", UI.SIZE_SMALL, UI.INK)
	output.name = "Output"
	v.add_child(output)
	_show(Dev.allowed(main.profile))


func _btn(parent: Control, text: String, action: Callable) -> void:
	var b := UI.button(text, func() -> void: _show(action.call()), false, 14)
	b.custom_minimum_size = Vector2(150, 30)
	b.disabled = Dev.allowed(main.profile) != ""
	parent.add_child(b)


func _show(why: String) -> void:
	output.text = (why + "\n") if why != "" else ""
	output.text += Dev.inspect(main.profile)
