## The Challenges page (Phase 21), from the main menu: weapon mastery (every weapon's
## tier and its next tier's challenges), combat, match and general challenges, career
## achievements and the rewards earned (titles, medals, mastery finishes). Filters:
## weapon, weapon category, status, reward. Read-only, except the title shown with the
## player's name (saved at once). Built when opened, never during a match.
extends PanelContainer

const UI := preload("res://scripts/ui_theme.gd")
const Challenges := preload("res://scripts/challenges.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const Unlocks := preload("res://scripts/unlocks.gd")

signal closed

const TABS := [["weapons", "Weapon mastery"], ["combat", "Combat"], ["match", "Match"], ["general", "General"],
		["career", "Achievements"], ["rewards", "Rewards"]]
const STATUS := [["all", "Any status"], ["active", "Active"], ["completed", "Completed"], ["locked", "Locked"]]
const REWARDS := [["all", "Any reward"], ["xp", "XP"], ["finish", "Finish"], ["title", "Title"], ["medal", "Medal"]]
const CATEGORY_NAMES := {"assault": "Assault rifles", "smg": "SMGs", "shotgun": "Shotguns", "sniper": "Sniper rifles",
		"pistol": "Pistols", "lmg": "Light machine guns", "dmr": "Marksman rifles"}
## Rows shown at most (the rest: narrow the filters).
const ROWS_MAX := 80

var main
## For tests: the tab shown, the filters, the rows shown [{id, state}], the tab buttons.
var tab := "weapons"
var filter_weapon := ""
var filter_category := ""
var filter_status := "all"
var filter_reward := "all"
var rows: Array = []
var tab_buttons := {}

var _summary: Label
var _list: VBoxContainer
var _weapon_pick: OptionButton
var _category_pick: OptionButton
var _status_pick: OptionButton
var _reward_pick: OptionButton
var _title_pick: OptionButton
var _note: Label


func _init() -> void:
	name = "Challenges"
	custom_minimum_size = Vector2(1120, 630)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	v.add_child(head)
	var title := UI.label("CHALLENGES", UI.SIZE_HEADING, UI.INK)
	head.add_child(title)
	_summary = UI.label("", UI.SIZE_SMALL + 1, UI.OLIVE_BRIGHT)
	_summary.name = "Summary"
	_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_summary)
	head.add_child(UI.label("Title", UI.SIZE_SMALL, UI.DIM))
	_title_pick = OptionButton.new()
	_title_pick.name = "TitlePick"
	_title_pick.custom_minimum_size = Vector2(190, 32)
	_title_pick.item_selected.connect(_title_chosen)
	head.add_child(_title_pick)
	head.add_child(UI.button("Done", func() -> void: closed.emit(), true, 15))

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 6)
	v.add_child(tabs)
	for t in TABS:
		var id := String(t[0])
		var b := UI.button(String(t[1]), func() -> void: set_tab(id), false, 15)
		b.custom_minimum_size = Vector2(0, 34)
		b.name = "Tab_" + id
		tabs.add_child(b)
		tab_buttons[id] = b

	var filters := HBoxContainer.new()
	filters.add_theme_constant_override("separation", 8)
	v.add_child(filters)
	_weapon_pick = _pick(filters, "WeaponFilter", 200)
	_weapon_pick.add_item("Every weapon")
	for w in Challenges.weapons():
		_weapon_pick.add_item(Challenges.weapon_name(w))
	_weapon_pick.item_selected.connect(func(i: int) -> void:
		filter_weapon = "" if i == 0 else String(Challenges.weapons()[i - 1])
		refresh())
	_category_pick = _pick(filters, "CategoryFilter", 190)
	_category_pick.add_item("Every category")
	for c in Challenges.CATEGORIES:
		_category_pick.add_item(String(CATEGORY_NAMES[c]))
	_category_pick.item_selected.connect(func(i: int) -> void:
		filter_category = "" if i == 0 else String(Challenges.CATEGORIES[i - 1])
		refresh())
	_status_pick = _pick(filters, "StatusFilter", 150)
	for s in STATUS:
		_status_pick.add_item(String(s[1]))
	_status_pick.item_selected.connect(func(i: int) -> void:
		filter_status = String(STATUS[i][0])
		refresh())
	_reward_pick = _pick(filters, "RewardFilter", 150)
	for r in REWARDS:
		_reward_pick.add_item(String(r[1]))
	_reward_pick.item_selected.connect(func(i: int) -> void:
		filter_reward = String(REWARDS[i][0])
		refresh())
	_note = UI.label("", UI.SIZE_SMALL, UI.DIM, HORIZONTAL_ALIGNMENT_RIGHT)
	_note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_note.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	filters.add_child(_note)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	_list = VBoxContainer.new()
	_list.name = "List"
	_list.add_theme_constant_override("separation", 4)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)


func _pick(parent: Control, n: String, width: int) -> OptionButton:
	var o := OptionButton.new()
	o.name = n
	o.custom_minimum_size = Vector2(width, 32)
	o.add_theme_font_size_override("font_size", 14)
	parent.add_child(o)
	return o


func open(m, which := "") -> void:
	main = m
	if which != "":
		tab = which
	refresh()


func set_tab(id: String) -> void:
	tab = id
	refresh()


## Sets the filters (tests, and the menus) and shows the result.
func set_filters(weapon := "", category := "", status := "all", reward := "all") -> void:
	filter_weapon = weapon
	filter_category = category
	filter_status = status
	filter_reward = reward
	_weapon_pick.select(Challenges.weapons().find(weapon) + 1 if weapon != "" else 0)
	_category_pick.select(Challenges.CATEGORIES.find(category) + 1 if category != "" else 0)
	_status_pick.select(maxi(STATUS.map(func(s: Array) -> String: return s[0]).find(status), 0))
	_reward_pick.select(maxi(REWARDS.map(func(s: Array) -> String: return s[0]).find(reward), 0))
	refresh()


# --- What is shown -------------------------------------------------------------------------

## A challenge's state for this profile: "completed", "locked" (its weapon isn't
## unlocked, or the tier before isn't done) or "active".
func state_of(def: Dictionary) -> String:
	var p = main.profile
	if Challenges.is_done(p, String(def.id)):
		return "completed"
	if String(def.weapon) != "":
		if not Unlocks.weapon_unlocked(String(def.weapon), p.level()):
			return "locked"
		if int(def.tier) > 0 and def.kind == "line":
			var prev := "w:%s:%s:%s" % [def.weapon, def.line, Challenges.tiers()[int(def.tier) - 1].id]
			if not Challenges.is_done(p, prev):
				return "locked"
	return "active"


func _passes(def: Dictionary) -> bool:
	if filter_weapon != "" and String(def.weapon) != "" and String(def.weapon) != filter_weapon:
		return false
	if filter_weapon != "" and String(def.weapon) == "" and tab == "weapons":
		return false
	if filter_category != "" and String(def.weapon) != "" and String(def.weapon_category) != filter_category:
		return false
	if filter_status != "all" and state_of(def) != filter_status:
		return false
	if filter_reward != "all" and filter_reward not in Challenges.reward_kinds(def):
		return false
	return true


## Rebuilds the list for the tab and filters (only when something changes).
func refresh() -> void:
	if main == null:
		return
	var p = main.profile
	for k in tab_buttons:
		(tab_buttons[k] as Button).add_theme_color_override("font_color", UI.OLIVE_BRIGHT if k == tab else UI.INK)
	var all := Challenges.definitions()
	var ch := Challenges.tally(p, all.filter(func(d: Dictionary) -> bool: return d.kind != "achievement"))
	var ach := Challenges.tally(p, all.filter(func(d: Dictionary) -> bool: return d.kind == "achievement"))
	_summary.text = "%d / %d challenges   ·   %d / %d achievements   ·   %d titles" % [ch.done, ch.total, ach.done, ach.total,
			(p.challenges.titles as Array).size()]
	_fill_titles()
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	rows = []
	var filtering := tab != "rewards"
	for o in [_weapon_pick, _category_pick, _status_pick, _reward_pick]:
		(o as Control).visible = filtering
	_weapon_pick.visible = tab == "weapons"
	_category_pick.visible = tab == "weapons"
	match tab:
		"weapons":
			_fill_weapons()
		"rewards":
			_fill_rewards()
		"career":
			_fill_defs(all.filter(func(d: Dictionary) -> bool: return d.kind == "achievement"))
		_:
			_fill_defs(all.filter(func(d: Dictionary) -> bool: return d.kind == "challenge" and d.category == tab))
	_note.text = "" if rows.size() < ROWS_MAX else "Showing the first %d: narrow the filters" % ROWS_MAX


func _fill_defs(defs: Array) -> void:
	for d in defs:
		if rows.size() >= ROWS_MAX:
			return
		if _passes(d):
			_row(d)
	if rows.is_empty():
		_list.add_child(UI.label("Nothing matches these filters.", UI.SIZE_BODY, UI.DIM))


## Weapon mastery: each weapon's card (tier, next tier's four challenges); one weapon
## chosen: all its challenges, tier by tier.
func _fill_weapons() -> void:
	var p = main.profile
	if filter_weapon != "":
		_weapon_header(filter_weapon)
		for t in Challenges.tiers().size():
			var tier_def := Challenges.get_def(Challenges.tier_id(filter_weapon, String(Challenges.tiers()[t].id)))
			if _passes(tier_def):
				_row(tier_def)
			for line in Challenges.data().weapon_lines:
				var d := Challenges.get_def("w:%s:%s:%s" % [filter_weapon, line.id, Challenges.tiers()[t].id])
				if _passes(d) and rows.size() < ROWS_MAX:
					_row(d)
		return
	for w in Challenges.weapons():
		if rows.size() >= ROWS_MAX:
			return
		if filter_category != "" and String(WeaponData.WEAPONS[w].category) != filter_category:
			continue
		var t := Challenges.weapon_tier(p, w)
		var defs := []
		if t < Challenges.tiers().size():
			for line in Challenges.data().weapon_lines:
				defs.append(Challenges.get_def("w:%s:%s:%s" % [w, line.id, Challenges.tiers()[t].id]))
		defs = defs.filter(func(d: Dictionary) -> bool: return _passes(d))
		if filter_status != "all" or filter_reward != "all":
			if defs.is_empty():
				continue
		_weapon_header(w)
		for d in defs:
			_row(d)


func _weapon_header(w: String) -> void:
	var p = main.profile
	var t := Challenges.weapon_tier(p, w)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	_list.add_child(h)
	h.add_child(_badge(t))
	var name := UI.label(Challenges.weapon_name(w).to_upper(), UI.SIZE_BODY, UI.INK)
	h.add_child(name)
	var cat := String(WeaponData.WEAPONS[w].get("category", ""))
	h.add_child(UI.label(String(CATEGORY_NAMES.get(cat, cat)), UI.SIZE_SMALL, UI.DIM))
	var state := "Locked: level %d" % Unlocks.weapon_level(w) if not Unlocks.weapon_unlocked(w, p.level()) else (
			"%s tier" % String(Challenges.tiers()[t - 1].name) if t > 0 else "No tier yet")
	var sl := UI.label(state + "   ·   mastery %d" % p.weapon_level(w), UI.SIZE_SMALL, UI.OLIVE_BRIGHT if t > 0 else UI.DIM)
	h.add_child(sl)
	if t >= Challenges.tiers().size():
		h.add_child(UI.label("All tiers complete", UI.SIZE_SMALL, UI.GOLD))


## A metallic tier badge: 0 none, 1 Bronze ... 5 Master.
func _badge(t: int) -> Control:
	var b := PanelContainer.new()
	b.custom_minimum_size = Vector2(64, 22)
	var c := Color(0.3, 0.31, 0.29) if t <= 0 else Color(String(Challenges.tiers()[t - 1].color))
	b.add_theme_stylebox_override("panel", UI.box(Color(c, 0.25 if t <= 0 else 0.85), c.lightened(0.3), 1, 3, Vector2(6, 1)))
	var l := UI.label("—" if t <= 0 else String(Challenges.tiers()[t - 1].name).to_upper(), 11,
			UI.DIM if t <= 0 else Color(0.06, 0.06, 0.05), HORIZONTAL_ALIGNMENT_CENTER)
	b.add_child(l)
	return b


## One challenge: tier stripe, name and description, progress bar and figures, reward,
## state.
func _row(d: Dictionary) -> void:
	var p = main.profile
	var st := state_of(d)
	var pr := Challenges.progress(p, d)
	rows.append({"id": d.id, "state": st, "value": pr.value, "target": pr.target})
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UI.box(UI.BG if st != "completed" else Color(UI.OLIVE_DARK, 0.55),
			UI.EDGE_SOFT if st != "completed" else UI.OLIVE, 1, 2, Vector2(10, 5)))
	panel.modulate.a = 0.55 if st == "locked" else 1.0
	_list.add_child(panel)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	panel.add_child(h)
	var stripe := ColorRect.new()
	stripe.custom_minimum_size = Vector2(5, 0)
	stripe.color = Color(String(Challenges.tiers()[int(d.tier)].color)) if int(d.tier) >= 0 else (UI.GOLD if d.kind == "achievement" else UI.OLIVE)
	h.add_child(stripe)
	var text := VBoxContainer.new()
	text.add_theme_constant_override("separation", 0)
	text.custom_minimum_size = Vector2(420, 0)
	h.add_child(text)
	var who := (Challenges.weapon_name(String(d.weapon)) + "   ·   ") if String(d.weapon) != "" and d.kind == "line" and tab != "weapons" else ""
	text.add_child(UI.label(who + String(d.name), UI.SIZE_BODY, UI.INK))
	var desc := UI.label(String(d.description), UI.SIZE_SMALL, UI.DIM)
	desc.clip_text = true
	desc.custom_minimum_size = Vector2(420, 0)
	text.add_child(desc)
	var bars := VBoxContainer.new()
	bars.add_theme_constant_override("separation", 1)
	bars.custom_minimum_size = Vector2(220, 0)
	h.add_child(bars)
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(220, 10)
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.value = float(pr.fraction)
	bar.add_theme_stylebox_override("fill", UI.box(UI.GOLD if st == "completed" else UI.OLIVE_BRIGHT, Color(0, 0, 0, 0), 0, 2, Vector2.ZERO))
	bars.add_child(bar)
	bars.add_child(UI.label("%s / %s   ·   %d%%" % [_n(int(pr.value)), _n(int(pr.target)), int(round(float(pr.fraction) * 100.0))], UI.SIZE_SMALL, UI.INK))
	var reward := UI.label("Reward: " + Challenges.reward_text(d), UI.SIZE_SMALL, UI.OLIVE_BRIGHT)
	reward.custom_minimum_size = Vector2(250, 0)
	reward.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	reward.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(reward)
	var tag_text: String = {"completed": "COMPLETED", "locked": "LOCKED", "active": "ACTIVE"}[st]
	var tag_color: Color = {"completed": UI.GOLD, "locked": UI.FAINT, "active": UI.OLIVE_BRIGHT}[st]
	var tg := UI.tag(tag_text, tag_color)
	tg.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(tg)


## Rewards: titles (and which is shown), medals, mastery finishes by weapon.
func _fill_rewards() -> void:
	var p = main.profile
	var st: Dictionary = p.challenges
	_list.add_child(UI.section("Titles"))
	_list.add_child(UI.label(", ".join(st.titles) if not (st.titles as Array).is_empty() else "None yet: achievements and hard challenges give titles.",
			UI.SIZE_BODY, UI.INK if not (st.titles as Array).is_empty() else UI.DIM))
	_list.add_child(UI.section("Medals"))
	var medals := HFlowContainer.new()
	medals.add_theme_constant_override("h_separation", 8)
	medals.add_theme_constant_override("v_separation", 6)
	_list.add_child(medals)
	for d in Challenges.definitions():
		if d.kind != "achievement":
			continue
		var got := Challenges.is_done(p, String(d.id))
		var m := PanelContainer.new()
		m.add_theme_stylebox_override("panel", UI.box(Color(UI.GOLD, 0.2) if got else Color(0.2, 0.2, 0.19, 0.5),
				UI.GOLD if got else UI.EDGE_SOFT, 1, 10, Vector2(10, 4)))
		m.add_child(UI.label(("★ " if got else "") + String(d.name), UI.SIZE_SMALL, UI.GOLD if got else UI.FAINT))
		medals.add_child(m)
		rows.append({"id": d.id, "state": "completed" if got else "locked"})
	_list.add_child(UI.section("Mastery finishes"))
	var fin := Challenges.mastery_finishes(p)
	if fin.is_empty():
		_list.add_child(UI.label("Complete a weapon's four Bronze challenges to unlock its Bronze finish (then Silver, Gold, Platinum, Master).",
				UI.SIZE_BODY, UI.DIM))
	for w in fin:
		_list.add_child(UI.label("%s:  %s" % [Challenges.weapon_name(String(w)), ", ".join((fin[w] as Array).map(
				func(f: String) -> String: return Challenges.finish_name(f)))], UI.SIZE_BODY, UI.INK))


func _fill_titles() -> void:
	var p = main.profile
	_title_pick.clear()
	_title_pick.add_item("No title")
	var titles: Array = p.challenges.titles
	for t in titles:
		_title_pick.add_item(String(t))
	_title_pick.select(titles.find(p.title()) + 1 if p.title() != "" else 0)
	_title_pick.disabled = titles.is_empty()


func _title_chosen(i: int) -> void:
	var p = main.profile
	var titles: Array = p.challenges.titles
	choose_title("" if i == 0 else String(titles[i - 1]))


## Shows title `t` with the player's name, saved at once. False if it isn't unlocked.
func choose_title(t: String) -> bool:
	if not main.profile.set_title(t):
		return false
	main.profile.save()
	if main.hud != null and main.hud.has_method("refresh_player_card"):
		main.hud.refresh_player_card()
	return true


static func _n(n: int) -> String:
	return Challenges._thousands(n)
