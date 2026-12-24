## The player's weapon, as the player sees and handles it: aiming down sights or
## through a scope, spread and bloom, recoil, the first-person model with sway and
## kick, muzzle flash and sounds, and range statistics. Sits under the player's camera.
##
## Gameplay is not decided here. Firing, reloading, switching and grenades are
## requests to the gameplay authority (game_authority.gd), which checks them against
## the player's arsenal (arsenal.gd: ammunition, timers) and carries them out. The
## trigger, aim and the other commands are set by local_input.gd, or by tests with
## `scripted` on. Stats come from weapon_data.gd.
extends Node3D

const Settings := preload("res://scripts/settings.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const WeaponModels := preload("res://scripts/weapon_models.gd")
const Effects := preload("res://scripts/effects.gd")
const WeaponFx := preload("res://scripts/weapons/weapon_fx.gd")
const AdsCatalog := preload("res://scripts/ads/ads_catalog.gd")
const AdsProfile := preload("res://scripts/ads/ads_profile.gd")
const Reticle := preload("res://scripts/ads/reticle.gd")
const Sfx := preload("res://scripts/sfx.gd")
const GameAuthority := preload("res://scripts/game_authority.gd")

signal fired
## {target, zone, damage, killed, distance}
signal hit(info: Dictionary)

var player  # player.gd

## Tests set `scripted` and drive these instead of local_input.gd.
var scripted := false
var trigger_held := false
var aim_held := false
## 0 makes every shot go dead centre (tests).
var spread_scale := 1.0

## Range statistics.
var shots_fired := 0
var shots_hit := 0
var headshots := 0
var kills := 0

## The sleeves' camo (viewmodel_arms.gd CAMOS); set before the node enters the tree.
var camo := "woodland"

## The arsenal's state, read through here (tests and the HUD use these names).
var slots: Array[Dictionary]:
	get: return player.arsenal.slots
var current: int:
	get: return player.arsenal.current
var grenades: int:
	get: return player.arsenal.grenades
	set(value): player.arsenal.grenades = value
var grenades_thrown: int:
	get: return player.arsenal.grenades_thrown
var rockets_fired: int:
	get: return player.arsenal.rockets_fired
## The range gives unlimited spare ammo; matches won't.
var infinite_reserve: bool:
	get: return player.arsenal.infinite_reserve
	set(value): player.arsenal.infinite_reserve = value

var _aim := 0.0  # the gameplay aim (spread, movement): weapon_data.gd aim_time
## Phase 17, aiming down sights (presentation only): the sight in use (from the fitted
## optic, ads_catalog.gd), the view's own blend (0 hip .. 1 aimed), and the reticle.
var ads_profile: AdsProfile
var _ads := 0.0
var _ads_wanted := false
var _reticle: MeshInstance3D
var _reticle_setting := -1.0  # the brightness setting last applied
var _ads_ref: Node3D  # the sight marker lined up when aimed (looked up when the sight changes)
var _bloom := 0.0
var _since_shot := 99.0
var _trigger_was := false
var _sprint_blend := 0.0
var _kick := 0.0
var _sway := Vector2.ZERO
var _last_look := Vector2.ZERO
var _flash_left := 0.0
var _models: Array[Node3D] = []
var _model_ids: Array[String] = []
var _flash: Node3D  # WeaponFx.make_flash(): the star and the side flame
var _flash_light: OmniLight3D
var _rng := RandomNumberGenerator.new()
var _cycle_sound_left := 0.0  # pump or bolt sound after a shot
var _flash_energy := 0.0
var _kick_roll := 0.0
var _bob_phase := 0.0
var _bob_amount := 0.0


func _ready() -> void:
	player.attachments.changed.connect(_on_attachments_changed)
	_rng.randomize()
	_flash = WeaponFx.make_flash()
	_flash_light = OmniLight3D.new()
	_flash_light.light_color = Color(1.0, 0.75, 0.4)
	_flash_light.omni_range = 4.0
	_flash_light.light_energy = 0.0
	_flash_light.shadow_enabled = false
	var arsenal = player.arsenal
	arsenal.loadout_changed.connect(_sync_models)
	arsenal.equipped.connect(_on_equipped)
	arsenal.reload_started.connect(func(_seconds: float) -> void:
		if player.local:
			Sfx.play(self, "reload", -4.0))
	_sync_models()
	_on_equipped(arsenal.current)


func _authority() -> Node:
	return GameAuthority.find(self)


# --- Queries ------------------------------------------------------------------

func stats() -> Dictionary:
	return player.arsenal.stats()


func weapon_id() -> String:
	return player.arsenal.weapon_id()


func weapon_name() -> String:
	return String(stats().name)


func weapon_ids() -> Array:
	return player.arsenal.weapon_ids()


func slot_index(id: String) -> int:
	return player.arsenal.slot_index(id)


func mag() -> int:
	return player.arsenal.mag()


func reserve() -> int:
	return player.arsenal.reserve()


func is_reloading() -> bool:
	return player.arsenal.is_reloading()


func reload_progress() -> float:
	return player.arsenal.reload_progress()


func is_switching() -> bool:
	return player.arsenal.is_switching()


func wants_aim() -> bool:
	return aim_held


func aim_amount() -> float:
	return _aim


## The aimed view's field of view, as a share of the hip one (Phase 17): a scope's
## magnification, else the sight's or the weapon's zoom, scaled by the player's ADS
## zoom setting (scopes always zoom).
func aim_fov_mult() -> float:
	var p := ads_profile
	if p != null and p.is_scope():
		return 1.0 / maxf(float(p.magnification), 1.0)
	var mult := float(stats().aim_fov_mult)
	if p != null and float(p.fov_mult) > 0.0:
		mult = float(p.fov_mult)
	return lerpf(1.0, mult, Settings.ads_zoom)


## Fully aimed through a scope: the HUD draws the scope and the gun is hidden.
func is_scoped() -> bool:
	return ads_profile != null and ads_profile.is_scope() and _ads > 0.9


## The aimed view's blend (Phase 17, presentation): 0 at the hip, 1 aimed.
func ads_amount() -> float:
	return _ads


## What the first-person view is doing: "hip", "entering", "aiming", "exiting",
## "reloading", "sprinting" or "switching".
func ads_state() -> String:
	if is_switching():
		return "switching"
	if is_reloading():
		return "reloading"
	if player.sprinting:
		return "sprinting"
	if _ads >= 0.999:
		return "aiming"
	if _ads <= 0.001:
		return "hip"
	return "entering" if _ads_wanted else "exiting"


## Back to the hip view at once (Phase 17): play stopped (pause, menus) or the soldier
## died. Nothing aimed or scoped is left on screen.
func reset_ads() -> void:
	_ads = 0.0
	_ads_wanted = false
	aim_held = false


## The sight in use changed (a weapon switch or an attachment): pick its profile and
## rebuild the reticle. A missing or invalid optic gets the iron-sight view.
func refresh_ads() -> void:
	if _models.is_empty() or current >= _models.size():
		return
	var model := _models[current]
	var sight: Dictionary = model.get_meta("sight", {})
	var optic := String(sight.get("optic", ""))
	ads_profile = AdsCatalog.profile_for(weapon_id(), optic)
	_ads_ref = model.get_node_or_null("Markers/" + String(ads_profile.sight_reference if ads_profile != null else "SightAlignment")) as Node3D
	if _reticle != null and is_instance_valid(_reticle):
		_reticle.get_parent().remove_child(_reticle)
		_reticle.queue_free()
	_reticle = null
	if ads_profile != null and ads_profile.has_reticle() and player.local:
		var anchor := model.get_node_or_null("Markers/" + String(ads_profile.sight_reference)) as Node3D
		if anchor != null:
			var aim_z := float((stats().aim_pos as Vector3).z)
			_reticle = Reticle.make(ads_profile, absf(aim_z + anchor.position.z))
			anchor.add_child(_reticle)
	_update_reticle_brightness()


func _update_reticle_brightness() -> void:
	_reticle_setting = Settings.reticle_brightness
	if _reticle != null and ads_profile != null:
		Reticle.set_brightness(_reticle, float(AdsCatalog.value(ads_profile, "reticle_brightness")) * Settings.reticle_brightness)


func move_mult() -> float:
	return float(stats().get("move_mult", 1.0))


## Look speed while aimed (Phase 17): the weapon's own, times the sight's and the
## player's ADS (or scoped) sensitivity, following the aimed view.
func look_scale() -> float:
	var mult := float(stats().aim_look_mult)
	if ads_profile != null:
		if ads_profile.is_scope():
			mult *= float(ads_profile.scoped_sensitivity_mult) * Settings.scoped_sensitivity
		else:
			mult *= float(ads_profile.ads_sensitivity_mult) * Settings.ads_sensitivity
	return lerpf(1.0, mult, _ads)


func recoil_recover() -> float:
	return float(stats().recoil_recover)


func time_since_shot() -> float:
	return _since_shot


## Current cone half-angle in degrees: stance, movement, air and bloom.
func spread_degrees() -> float:
	var s := stats()
	var spread := lerpf(float(s.spread_hip), float(s.spread_aim), _aim)
	var moving := clampf(player.horizontal_speed() / 5.0, 0.0, 1.5)
	spread += float(s.spread_move) * moving * (1.0 - _aim * 0.7)
	if not player.is_on_floor():
		spread += float(s.spread_air)
	spread *= lerpf(1.0, 0.7, player.crouch_amount())
	return (spread + _bloom) * spread_scale


func accuracy() -> float:
	return float(shots_hit) / shots_fired if shots_fired > 0 else 0.0


func reset_stats() -> void:
	shots_fired = 0
	shots_hit = 0
	headshots = 0
	kills = 0


# --- Requests to the authority -----------------------------------------------------

func reload() -> void:
	var authority := _authority()
	if authority != null:
		authority.request_reload(player)


func switch_to(index: int) -> void:
	var authority := _authority()
	if authority != null:
		authority.request_switch(player, index)


## Throws a frag grenade where the player is looking. False if refused (none left,
## too soon after the last one, or dead).
func throw_grenade() -> bool:
	var authority := _authority()
	if authority == null:
		return false
	var cam: Camera3D = player.camera
	var forward := -cam.global_basis.z
	var from := cam.global_position + forward * 0.4 + cam.global_basis.x * 0.15
	var v: Vector3 = forward * float(WeaponData.GRENADE.throw_speed) + Vector3.UP * 2.5 + player.velocity * 0.6
	if not authority.request_grenade(player, from, v):
		return false
	_kick = 0.6
	return true


func _physics_process(delta: float) -> void:
	if not player.alive:
		trigger_held = false
		aim_held = false
	var s := stats()
	if _cycle_sound_left > 0.0:
		_cycle_sound_left -= delta
		if _cycle_sound_left <= 0.0 and player.local:
			Sfx.play(self, String(stats().get("cycle", "pump")), -6.0)
			_eject_casing(weapon_id())
	_since_shot += delta
	_bloom = move_toward(_bloom, 0.0, float(s.spread_recover) * delta)

	var can_aim: bool = aim_held and not player.sprinting and not is_reloading() and not is_switching()
	_aim = move_toward(_aim, 1.0 if can_aim else 0.0, delta / float(s.aim_time))
	_ads_wanted = can_aim and player.alive

	var pulled := trigger_held and not _trigger_was
	if trigger_held and (bool(s.auto) or pulled):
		if mag() > 0:
			if player.arsenal.fire_blocker() == "":
				_fire()
		elif pulled and not is_reloading():
			if player.local:
				Sfx.play(self, "dry", -6.0)
			reload()
	_trigger_was = trigger_held


func _fire() -> void:
	var authority := _authority()
	if authority == null:
		return
	var s := stats()
	var id := weapon_id()
	var cam: Camera3D = player.camera
	var res: Dictionary = authority.request_fire(player, cam.global_position, -cam.global_basis.z,
			deg_to_rad(spread_degrees()), deg_to_rad(float(s.get("pellet_spread", 0.0)) * spread_scale))
	if not res.ok:
		return
	_since_shot = 0.0
	shots_fired += 1
	var best: Dictionary = res.best
	if not best.is_empty():
		shots_hit += 1
		if best.zone == "head":
			headshots += 1
		if best.killed:
			kills += 1
		hit.emit(best)
	if s.has("cycle"):
		_cycle_sound_left = 0.35  # pump or work the bolt
	_bloom = minf(_bloom + float(s.spread_per_shot), float(s.spread_max))
	if not player.local:
		# A LAN host firing for someone else: their own computer shows the kick, flash
		# and sound (its view angles arrive with its commands); others see the shot
		# from outside.
		fired.emit()
		return
	var kick := lerpf(1.0, 0.65, _aim)
	player.add_recoil(deg_to_rad(float(s.recoil_pitch) * kick), deg_to_rad(_rng.randf_range(-1.0, 1.0) * float(s.recoil_yaw) * kick))
	_kick = 1.0
	_kick_roll = _rng.randf_range(-1.0, 1.0)
	_flash_left = 0.04
	WeaponFx.shape_flash(_flash, id, _rng)
	_flash.scale = Vector3.ONE * float(_models[current].get_meta("flash_scale", 1.0))  # (a suppressor: small)
	_shot_fx(id)
	Sfx.play(self, String(s.sound), -2.0, 0.06, float(s.get("sound_pitch", 1.0)))
	fired.emit()


# --- Firing effects (Phase 15: weapons/weapon_fx.gd; visual only) ----------------

func _shot_fx(id: String) -> void:
	var st := WeaponFx.style(id)
	var fx := WeaponFx.settings()
	_flash_energy = (float(st[2]) if bool(fx[2]) else 0.0) * float(_models[current].get_meta("flash_scale", 1.0))
	var model := _models[current]
	var muzzle_xf := model.global_transform * Transform3D(Basis.IDENTITY, model.get_meta("muzzle"))
	WeaponFx.smoke(player.get_parent(), muzzle_xf.origin, -model.global_basis.z.normalized())
	if bool(st[4]):
		_eject_casing(id)


## A casing (or shell) out of the ejection port of the weapon shown.
func _eject_casing(id: String) -> void:
	if current >= _models.size():
		return
	var port: Node3D = _models[current].get_node_or_null("Markers/EjectionPort")
	if port != null and _models[current].visible:
		WeaponFx.eject(player.get_parent(), port.global_transform, String(WeaponFx.style(id)[3]))


# --- First-person model --------------------------------------------------------

## A weapon's attachments changed (Phase 16): its model wears the new ones, and the
## flash moves to the new muzzle. Visual only.
func _on_attachments_changed(weapon_id: String) -> void:
	for i in _models.size():
		if _model_ids[i] != weapon_id:
			continue
		player.attachments.apply_to(_models[i])
		if i == current and _flash.get_parent() == _models[i]:
			var muzzle: Vector3 = _models[i].get_meta("muzzle")
			_flash.position = muzzle
			_flash_light.position = muzzle
		if i == current:
			refresh_ads()  # (Phase 17) the new optic's view, without a restart

## Builds or removes models so there is one per carried weapon, in slot order.
func _sync_models() -> void:
	var ids: Array = weapon_ids()
	if _flash.get_parent():
		_flash.get_parent().remove_child(_flash)
		_flash_light.get_parent().remove_child(_flash_light)
	var keep: Array[Node3D] = []
	var keep_ids: Array[String] = []
	for id in ids:
		var at := _model_ids.find(String(id))
		var model: Node3D
		if at >= 0:
			model = _models[at]
			_models.remove_at(at)
			_model_ids.remove_at(at)
		else:
			model = WeaponModels.build(String(id), true, camo)
			model.visible = false
			add_child(model)
			player.attachments.apply_to(model)  # (Phase 16) what this weapon wears
		keep.append(model)
		keep_ids.append(String(id))
	for old in _models:
		old.queue_free()
	_models = keep
	_model_ids = keep_ids


func _on_equipped(index: int) -> void:
	_bloom = 0.0
	if _models.size() != player.arsenal.slots.size():
		_sync_models()
	for i in _models.size():
		_models[i].visible = i == index
	var model := _models[index]
	if _flash.get_parent():
		_flash.get_parent().remove_child(_flash)
		_flash_light.get_parent().remove_child(_flash_light)
	model.add_child(_flash)
	model.add_child(_flash_light)
	var muzzle: Vector3 = model.get_meta("muzzle")
	_flash.position = muzzle
	_flash_light.position = muzzle
	_ads = 0.0  # (Phase 17) a new weapon comes up at the hip: no scope left on screen
	refresh_ads()
	if player.local:
		Sfx.play(self, "equip", -8.0)


func _process(delta: float) -> void:
	var s := stats()
	var model := _models[current]
	# The aimed view (Phase 17): its own blend, over the sight's transition time (by
	# default the weapon's aim time, so the picture and the accuracy move together).
	if not player.alive:
		_ads = 0.0
	else:
		var t := float(AdsCatalog.value(ads_profile, "transition")) if ads_profile != null else 0.0
		if t <= 0.0:
			t = float(s.aim_time)
		_ads = move_toward(_ads, 1.0 if _ads_wanted else 0.0, delta / maxf(t, 0.01))
	model.visible = not (is_scoped() and ads_profile.hide_weapon)
	if _reticle != null and _reticle_setting != Settings.reticle_brightness:
		_update_reticle_brightness()  # (the setting moved)
	var aim_e := ease(_ads, -2.0)
	var aim_pos: Vector3 = s.aim_pos
	var ref := _ads_ref if _ads_ref != null and is_instance_valid(_ads_ref) and _ads_ref.is_inside_tree() and model.is_ancestor_of(_ads_ref) else null
	if ref != null and (ads_profile == null or ads_profile.sight_type != "launcher"):
		# Line the sight in use up with the centre of the screen.
		aim_pos = Vector3(-ref.position.x, -ref.position.y, aim_pos.z)
	if ads_profile != null:
		aim_pos += AdsCatalog.value(ads_profile, "camera_offset") as Vector3
	var pos: Vector3 = (s.hip_pos as Vector3).lerp(aim_pos, aim_e)
	var rot := Vector3.ZERO

	_sprint_blend = move_toward(_sprint_blend, 1.0 if player.sprinting else 0.0, delta * 6.0)
	pos += Vector3(-0.05, -0.04, 0.03) * _sprint_blend
	rot += Vector3(-0.3, 0.7, 0.25) * _sprint_blend

	if is_reloading():
		var d := sin(reload_progress() * PI)
		pos.y -= 0.07 * d
		rot += Vector3(-0.45, 0.0, 0.5) * d
	if is_switching():
		var k: float = player.arsenal.switch_left / float(s.equip_time)
		pos.y -= 0.25 * k
		rot.x -= 0.7 * k

	_kick = move_toward(_kick, 0.0, delta * 12.0)
	pos.z += 0.045 * _kick * lerpf(1.0, 0.5, _ads)
	rot.x += 0.07 * _kick * lerpf(1.0, 0.3, _ads)
	rot.z += 0.03 * _kick * _kick_roll * lerpf(1.0, 0.3, _ads)  # (Phase 15) a little roll

	# Walking bob and idle breathing (Phase 15): the gun only; the camera doesn't move.
	var flat := Vector2(player.velocity.x, player.velocity.z).length()
	var walking := clampf(flat / 5.0, 0.0, 1.0) if player.is_on_floor() else 0.0
	_bob_amount = move_toward(_bob_amount, walking, delta * 4.0)
	_bob_phase += delta * lerpf(1.2, 9.0, _bob_amount) * (1.35 if player.sprinting else 1.0)
	var bob_scale := lerpf(1.0, 0.2, _ads)
	pos.x += sin(_bob_phase) * 0.006 * _bob_amount * bob_scale
	pos.y += (-absf(cos(_bob_phase)) * 0.008 * _bob_amount + sin(_bob_phase * 0.5) * 0.0012 * (1.0 - _bob_amount)) * bob_scale
	rot.z += sin(_bob_phase) * 0.01 * _bob_amount * bob_scale

	# Sway: the gun lags a little behind fast turns.
	var look := Vector2(player.rotation.y, player.head.rotation.x)
	var turn := Vector2(wrapf(look.x - _last_look.x, -PI, PI), look.y - _last_look.y)
	_last_look = look
	var target_sway := (turn / maxf(delta, 0.001) * 0.012).limit_length(0.06)
	_sway = _sway.lerp(target_sway, 1.0 - exp(-delta * 10.0))
	var sway_scale := lerpf(1.0, 0.15, _ads)
	pos.x += _sway.x * sway_scale
	pos.y -= _sway.y * sway_scale
	rot.y -= _sway.x * sway_scale * 2.0

	model.position = pos
	model.rotation = rot

	_flash_left -= delta
	_flash.visible = _flash_left > 0.0
	_flash_light.light_energy = _flash_energy if _flash_left > 0.0 else 0.0
