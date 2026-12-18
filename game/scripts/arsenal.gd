## A soldier's weapons as gameplay state: the carried weapons and their ammunition,
## fire-rate cooldown, reload and weapon-switch timers, and grenades. One per soldier
## (player.gd and bot.gd both have one, as `arsenal`).
##
## Only the gameplay authority (game_authority.gd) changes it: it ticks the timers,
## validates requests against it and applies them. Everything else (the first-person
## weapon, the HUD, bots' decisions) only reads it.
extends RefCounted

const WeaponData := preload("res://scripts/weapon_data.gd")

## The carried weapons changed (new loadout, a pickup, a weapon dropped).
signal loadout_changed
## Slot `index` was equipped.
signal equipped(index: int)
## A reload started; `seconds` long.
signal reload_started(seconds: float)

var slots: Array[Dictionary] = []  # {id, stats, mag, reserve}
var current := 0
var grenades := 0
## The weapons given at spawn and after every respawn (weapon_data.gd ids).
var loadout: Array = []
## Grenades given at spawn.
var grenade_count := int(WeaponData.GRENADE.count)

## Tuning that differs between soldiers. The player uses the defaults; bots fire a
## little slower, reload a little slower, never run out of spare ammunition, start
## reloading on their own when empty, and don't spend time switching weapons.
var infinite_reserve := false
var fire_rate_mult := 1.0
var reload_mult := 1.0
var empty_reload_time := true  # use reload_empty_time when the magazine is empty
var auto_reload := false
var equip_delay := true

var cooldown := 0.0
var reload_left := 0.0
var reload_total := 1.0
var switch_left := 0.0
var throw_cooldown := 0.0

## Counters (tests and statistics).
var shots_fired := 0
var grenades_thrown := 0
var rockets_fired := 0


# --- Reading ---------------------------------------------------------------------

func stats() -> Dictionary:
	return slots[current].stats


func weapon_id() -> String:
	return slots[current].id


func mag() -> int:
	return slots[current].mag


func reserve() -> int:
	return slots[current].reserve


func slot_index(id: String) -> int:
	for i in slots.size():
		if slots[i].id == id:
			return i
	return -1


func weapon_ids() -> Array:
	return slots.map(func(slot: Dictionary) -> String: return slot.id)


func is_reloading() -> bool:
	return reload_left > 0.0


func reload_progress() -> float:
	return 1.0 - reload_left / reload_total if is_reloading() else 0.0


func is_switching() -> bool:
	return switch_left > 0.0


## Why a shot can't be fired right now, or "" if it can.
func fire_blocker() -> String:
	if slots.is_empty():
		return "no weapon"
	if is_reloading():
		return "reloading"
	if is_switching():
		return "switching"
	if mag() <= 0:
		return "empty"
	if cooldown > 0.0:
		return "cooldown"
	return ""


# --- Changing (game_authority.gd only) ---------------------------------------------

## Advances the timers by `delta` seconds; finishes reloads.
func tick(delta: float) -> void:
	throw_cooldown = maxf(throw_cooldown - delta, 0.0)
	cooldown = maxf(cooldown - delta, 0.0)
	if switch_left > 0.0:
		switch_left = maxf(switch_left - delta, 0.0)
	if reload_left > 0.0:
		reload_left -= delta
		if reload_left <= 0.0:
			_finish_reload()
	elif auto_reload and not slots.is_empty() and mag() <= 0:
		start_reload()


## Replaces the carried weapons with `ids` (full ammunition) and equips the first.
func set_loadout(ids: Array) -> void:
	loadout = ids.duplicate()
	slots.clear()
	for id in ids:
		_add_slot(String(id))
	grenades = grenade_count
	reload_left = 0.0
	loadout_changed.emit()
	equip(0)


## Back to the loadout with full ammunition and grenades (respawn): picked-up
## weapons are lost.
func refill() -> void:
	set_loadout(loadout)
	cooldown = 0.0
	throw_cooldown = 0.0


func equip(index: int) -> void:
	reload_left = 0.0
	current = index
	switch_left = float(stats().equip_time) if equip_delay else 0.0
	equipped.emit(index)


## Adds weapon `id` (or refills it if carried) and switches to it.
func give(id: String) -> void:
	var i := slot_index(id)
	if i < 0:
		_add_slot(id)
		i = slots.size() - 1
		loadout_changed.emit()
	else:
		var st: Dictionary = slots[i].stats
		slots[i].mag = int(st.magazine)
		slots[i].reserve = int(st.reserve)
	if i != current:
		equip(i)


## Removes slot `i` (an empty launcher) and goes back to the first weapon.
func drop(i: int) -> void:
	if slots.size() <= 1 or i < 0 or i >= slots.size():
		return
	slots.remove_at(i)
	current = mini(current, slots.size() - 1)
	loadout_changed.emit()
	equip(0)


## Uses one round and starts the fire-rate cooldown.
func consume_shot() -> void:
	slots[current].mag -= 1
	cooldown += 1.0 / (float(stats().fire_rate) * fire_rate_mult)
	shots_fired += 1


## Starts a reload if it makes sense. Returns true if it started.
func start_reload() -> bool:
	var slot := slots[current]
	if is_reloading() or is_switching() or slot.mag >= int(stats().magazine):
		return false
	if slot.reserve <= 0 and not infinite_reserve:
		return false
	var s := stats()
	var base: float = s.reload_empty_time if (empty_reload_time and slot.mag == 0) else s.reload_time
	reload_total = float(base) * reload_mult
	reload_left = reload_total
	reload_started.emit(reload_total)
	return true


func _finish_reload() -> void:
	reload_left = 0.0
	var slot := slots[current]
	var need: int = int(stats().magazine) - slot.mag
	var take: int = need if infinite_reserve else mini(need, slot.reserve)
	slot.mag += take
	if not infinite_reserve:
		slot.reserve -= take


func _add_slot(id: String) -> void:
	var stats_for: Dictionary = WeaponData.WEAPONS[id]
	slots.append({"id": id, "stats": stats_for, "mag": int(stats_for.magazine), "reserve": int(stats_for.reserve)})
