## During a match, what the player's events so far would bring (Phase 19): when they
## would pass a level, a weapon's mastery level, or unlock a weapon or an attachment,
## it says so once, for the HUD's notices. A preview only: nothing is saved or given
## here. The award is made once, at the end of the match (profile.gd apply_match), from
## the same counts, plus completion and the result. Cheap: it runs on events (a kill,
## an assist, a capture), never every frame, and builds no models.
extends RefCounted

const Progression := preload("res://scripts/progression.gd")
const Unlocks := preload("res://scripts/unlocks.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const AttachmentCatalog := preload("res://scripts/weapons/attachment_catalog.gd")
const Challenges := preload("res://scripts/challenges.gd")

var _profile
var _difficulty := "regular"
var _level := 1
var _mastery := {}
var _weapons: Array = []
var _attachments := {}
## Phase 21: challenges already announced this match (each once), and the loadout used.
var _announced := {}
var _loadout := ""


func start(profile, difficulty: String) -> void:
	_profile = profile
	_difficulty = difficulty
	_level = profile.level()
	_mastery = profile.mastery()
	_weapons = Unlocks.unlocked_weapons(_level)
	_attachments = Unlocks.unlocked_attachments(_level, _mastery)
	_announced = {}
	_loadout = String(profile.loadouts.get("active", "")) if profile.loadouts is Dictionary else ""


## `report`: the player's counts so far (skirmish.gd report_for). Returns new notices:
## [{title, detail, kind, extra}] with kind "level", "weapon_level", "weapon",
## "attachment", "mastery_reward", "challenge" (Phase 21: challenges, mastery tiers and
## achievements the match so far completes; once each).
func update(report: Dictionary) -> Array:
	if _profile == null:
		return []
	var out := []
	# Player XP from the events so far (completion and the result come at the end).
	var b := Progression.xp_breakdown({"difficulty": _difficulty, "result": "loss", "kills": report.get("kills", 0),
			"headshots": report.get("headshots", 0), "assists": report.get("assists", 0), "objectives": report.get("objectives", 0)})
	var events := int(round((int(b.kills) + int(b.headshots) + int(b.assists) + int(b.objectives)) * float(b.multiplier)))
	var lv := Progression.level_for_xp(mini(int(_profile.xp) + events, Progression.max_xp()))
	if lv > _level:
		out.append({"title": "Level up", "detail": "Level %d" % lv, "kind": "level"})
	# Weapon XP from each weapon's events so far.
	var mastery := _mastery.duplicate()
	var ws = report.get("weapons", {})
	if ws is Dictionary:
		for w in ws:
			if not WeaponData.WEAPONS.has(w):
				continue
			var c: Dictionary = (ws[w] as Dictionary).duplicate()
			c.used = false
			var wl := Progression.weapon_level_for_xp(mini(int(_profile.weapon_xp(String(w))) + Progression.weapon_xp(c, _difficulty), Progression.weapon_max_xp()))
			if wl > int(mastery.get(w, 1)):
				var name := String(WeaponData.WEAPONS[w].name)
				out.append({"title": "Weapon level up", "detail": "%s   ·   Mastery %d" % [name, wl], "kind": "weapon_level"})
				if wl >= Progression.max_mastery():
					out.append({"title": "Mastery reward", "detail": "%s mastered" % name, "kind": "mastery_reward"})
				mastery[w] = wl
	if lv > _level:
		for w in Unlocks.unlocked_weapons(lv):
			if w not in _weapons:
				out.append({"title": "New weapon unlocked", "detail": String(WeaponData.WEAPONS[w].name), "kind": "weapon"})
	if lv > _level or mastery != _mastery:
		var atts := Unlocks.unlocked_attachments(lv, mastery)
		for w in atts:
			for a in atts[w]:
				if a not in _attachments.get(w, []):
					var def = AttachmentCatalog.get_def(String(a))
					out.append({"title": "New attachment unlocked", "kind": "attachment",
							"detail": "%s   ·   %s" % [String(def.display_name) if def != null else String(a), String(WeaponData.WEAPONS[w].name)]})
		_attachments = atts
		_weapons = Unlocks.unlocked_weapons(lv)
	_level = lv
	_mastery = mastery
	var overlay := Challenges.match_counts(report)
	overlay.loadout = _loadout
	for c in Challenges.preview(_profile, overlay):
		if _announced.has(c.id):
			continue
		_announced[c.id] = true
		var n := Challenges.notice(c)
		out.append({"title": n.title, "detail": n.detail, "extra": n.extra, "kind": "challenge"})
	return out
