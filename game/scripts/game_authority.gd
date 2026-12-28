## The gameplay authority: the one place where combat is decided.
##
## Soldiers, bots and the first-person weapon don't change gameplay state themselves:
## they *request* an action (fire, reload, switch weapon, throw a grenade) and the
## authority validates it against the soldier's arsenal (arsenal.gd), carries it out,
## and reports what happened through signals. It also owns damage and health
## (friendly fire, blasts, deaths, regeneration) and respawns. The match rules
## (score, timer, respawn timing) are in skirmish.gd, which uses this.
##
## Single player runs everything through here, exactly as a LAN host will. In a LAN
## match (Phase 3 onwards) the host keeps `is_authority` true; a client would set it
## false and forward its requests to the host instead. No networking code is here.
##
## Methods of other scripts whose names start with `auth_` change gameplay state and
## are called only from this file (authority_test.gd checks that).
extends Node

const Explosives := preload("res://scripts/explosives.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")

## A request was accepted and a shot fired. `ends` are where each pellet's ray
## stopped (for tracers); `hits` the pellets that hit something that takes damage.
signal shot_fired(shooter: Node, origin: Vector3, ends: Array, hits: Array)
## A bullet hit something: where, facing which way, and what it hit (effects.gd surface).
signal impact(pos: Vector3, normal: Vector3, surface: String)
## Damage was applied (after validation).
signal damage_applied(victim: Node, amount: int, zone: String, from: Vector3, attacker: Node, killed: bool)
## What is dealing damage right now (Phase 19, for weapon progression): the weapon id
## of a shot, "launcher" for a rocket's blast, "grenade", or "" (anything else). Set
## while a shot or a blast is applied, so damage_applied and soldier_died handlers can
## read it.
var damage_source := ""
## A soldier died. `killer` can be null (a fall, a blast with no thrower).
signal soldier_died(victim: Node, killer: Node, headshot: bool)
signal soldier_respawned(soldier: Node)
signal grenade_thrown(thrower: Node, from: Vector3, velocity: Vector3)
## A grenade or rocket was created (`kind` "grenade" or "rocket"); LAN hosts show it
## to clients.
signal projectile_spawned(kind: String, node: Node, from: Vector3, velocity: Vector3)
## An explosion went off at `pos`.
signal exploded(pos: Vector3, radius: float, attacker: Node)

const GROUP := "game_authority"
## How far a shot's origin may be from where the authority thinks the shooter's eyes are.
const MAX_ORIGIN_ERROR := 0.75
const HIT_MASK := 1 | 4  # world + hitboxes
const REGEN_DELAY := 5.0
const REGEN_RATE := 15.0
const GRENADE_COOLDOWN := 0.9

## True on the machine that runs the simulation: always in single player.
var is_authority := true
## Shots and grenades allowed. Off in LAN matches until shooting is synchronised
## (Phase 5); moving, switching weapons and reloading still work.
var combat_enabled := true
## Where a LAN client's requests go instead (switching weapons, reloading): a
## callable (kind: String, soldier: Node, value) set by net_match.gd. The host
## carries them out; the client never does.
var request_sink := Callable()
## LAN host: called as trace_rewind.call(shooter, true) before a shot's traces and
## (shooter, false) after, to put the other players where the shooter saw them
## (net_combat.gd). Unset in single player.
var trace_rewind := Callable()
## Seconds after a respawn during which a soldier can't be hurt by others (0: off,
## as in single player).
var spawn_protection := 0.0
## Damage refused because of spawn protection (tests).
var protected_hits := 0
## Registered soldiers (player.gd and bot.gd): their arsenals and health are run here.
var soldiers: Array = []


## The authority running the game `node` is in, or null.
static func find(node: Node) -> Node:
	if node == null or not node.is_inside_tree():
		return null
	return node.get_tree().get_first_node_in_group(GROUP)


func _init() -> void:
	# Before soldiers and weapons each physics frame, so timers advance first (as
	# they did when each soldier ran its own).
	process_physics_priority = -10


func _enter_tree() -> void:
	add_to_group(GROUP)


func register(soldier: Node) -> void:
	if soldier not in soldiers:
		soldiers.append(soldier)
		soldier.tree_exiting.connect(unregister.bind(soldier), CONNECT_ONE_SHOT)


func unregister(soldier: Node) -> void:
	soldiers.erase(soldier)


func _physics_process(delta: float) -> void:
	if not is_authority:
		return
	for s in soldiers:
		if not is_instance_valid(s) or not s.can_process():
			continue  # frozen (tests) or paused soldiers keep their timers and health
		s.arsenal.tick(delta)
		_regen(s, delta)


# --- Requests -------------------------------------------------------------------

## A soldier asks to fire its current weapon from `origin` towards `dir`.
## `cone` is the aim's spread (radians), rolled here; `pellet_cone` the extra spread
## of each shotgun pellet. Returns {ok, reason, hits, best}: `best` is the hit to
## report (a kill first, then a headshot), with `damage` totalled over the pellets.
func request_fire(shooter: Node, origin: Vector3, dir: Vector3, cone: float, pellet_cone: float) -> Dictionary:
	var forwarded = _forward("fire", shooter, null)
	if forwarded != null:
		return forwarded if forwarded is Dictionary else {"ok": false, "reason": "forwarded", "hits": [], "best": {}}
	var refused := _check_shooter(shooter)
	if refused == "" and not combat_enabled:
		refused = "combat off"
	if refused == "":
		refused = shooter.arsenal.fire_blocker()
	if refused == "" and origin.distance_to(shooter.eye_position()) > MAX_ORIGIN_ERROR:
		refused = "bad origin"
	if refused != "":
		return {"ok": false, "reason": refused, "hits": [], "best": {}}
	var arsenal = shooter.arsenal
	var s: Dictionary = arsenal.stats()
	var weapon_index: int = arsenal.current
	arsenal.consume_shot()
	var aim := spread(dir.normalized(), cone, shooter.rng)
	var hits := []
	var ends := []
	if String(s.get("projectile", "")) == "rocket":
		arsenal.rockets_fired += 1
		var from := origin + aim * 0.6
		var rocket := Explosives.fire_rocket(_world_parent(shooter), from, aim, shooter, s, shooter.hitbox_rids())
		projectile_spawned.emit("rocket", rocket, from, aim * float(s.projectile_speed))
		ends.append(from)
		# Out of rockets: the launcher is dropped.
		if arsenal.mag() == 0 and arsenal.reserve() == 0 and not arsenal.infinite_reserve:
			arsenal.drop.call_deferred(weapon_index)
	else:
		if trace_rewind.is_valid():
			trace_rewind.call(shooter, true)
		damage_source = String(arsenal.weapon_id())
		for i in int(s.get("pellets", 1)):
			var r := trace_shot(shooter, origin, spread(aim, pellet_cone, shooter.rng), s)
			ends.append(r.end)
			if r.has("target"):
				hits.append(r)
		damage_source = ""
		if trace_rewind.is_valid():
			trace_rewind.call(shooter, false)
	var best := {}
	var total := 0
	for r in hits:
		total += int(r.damage)
		if best.is_empty() or (r.killed and not best.killed) or (r.zone == "head" and best.zone != "head"):
			best = r
	if not best.is_empty():
		best = best.duplicate()
		best.damage = total
	shot_fired.emit(shooter, origin, ends, hits)
	return {"ok": true, "reason": "", "hits": hits, "best": best}


func request_reload(soldier: Node) -> bool:
	if _forward("reload", soldier, null) != null:
		return false
	if _check_shooter(soldier) != "":
		return false
	return soldier.arsenal.start_reload()


func request_switch(soldier: Node, index: int) -> bool:
	if _forward("switch", soldier, index) != null:
		return false
	if _check_shooter(soldier) != "":
		return false
	var arsenal = soldier.arsenal
	if index == arsenal.current or index < 0 or index >= arsenal.slots.size():
		return false
	arsenal.equip(index)
	return true


## A soldier throws a grenade from `from` at `velocity` (it aimed the throw itself).
func request_grenade(thrower: Node, from: Vector3, velocity: Vector3) -> bool:
	var forwarded = _forward("grenade", thrower, null)
	if forwarded != null:
		return forwarded == true
	if _check_shooter(thrower) != "" or not combat_enabled:
		return false
	var arsenal = thrower.arsenal
	if arsenal.grenades <= 0 or arsenal.throw_cooldown > 0.0:
		return false
	if from.distance_to(thrower.eye_position()) > MAX_ORIGIN_ERROR + 0.5 or velocity.length() > 40.0:
		return false
	arsenal.grenades -= 1
	arsenal.grenades_thrown += 1
	arsenal.throw_cooldown = GRENADE_COOLDOWN
	arsenal.reload_left = 0.0
	var g := Explosives.throw_grenade(_world_parent(thrower), from, velocity, thrower, WeaponData.GRENADE)
	grenade_thrown.emit(thrower, from, velocity)
	projectile_spawned.emit("grenade", g, from, velocity)
	return true


## Gives a soldier weapon `id` (a pickup). False if it can't take it.
func give_weapon(soldier: Node, id: String) -> bool:
	if not is_authority or not soldier.is_alive() or not WeaponData.WEAPONS.has(id):
		return false
	soldier.arsenal.give(id)
	return true


## Not the authority but a request sink is set (a LAN client): pass the request on.
## Returns null if not forwarded, otherwise the sink's answer (true if it gave none).
func _forward(kind: String, soldier: Node, value):
	if is_authority or not request_sink.is_valid():
		return null
	var answer = request_sink.call(kind, soldier, value)
	return true if answer == null else answer


func _check_shooter(shooter: Node) -> String:
	if not is_authority:
		return "not the authority"
	if shooter == null or not is_instance_valid(shooter) or shooter not in soldiers:
		return "unknown soldier"
	if not shooter.is_alive():
		return "dead"
	return ""


# --- Hitscan (players and bots alike) ------------------------------------------------

## Traces one shot from `origin` along `dir` and applies its damage.
## Returns {end, position} for a miss or the world, plus {target, zone, damage,
## killed, distance} when it hit something that takes damage.
func trace_shot(shooter: Node, origin: Vector3, dir: Vector3, s: Dictionary) -> Dictionary:
	var to := origin + dir * float(s.range)
	var query := PhysicsRayQueryParameters3D.create(origin, to, HIT_MASK, shooter.hitbox_rids())
	query.collide_with_areas = true
	var res: Dictionary = shooter.get_world_3d().direct_space_state.intersect_ray(query)
	if res.is_empty():
		return {"end": to}
	var pos: Vector3 = res.position
	var normal: Vector3 = res.normal
	var collider: Object = res.collider
	var receiver := receiver_of(collider)
	if receiver == null:
		impact.emit(pos, normal, String(collider.get_meta("surface", "concrete")) if collider else "concrete")
		# Phase 23: a window, lamp or crate breaks (interactive.gd; the authority decides).
		if collider != null and collider.has_meta("interactive"):
			var owner = collider.get_meta("interactive")
			if is_instance_valid(owner):
				owner.hit(int(collider.get_meta("interactive_id")))
		return {"end": pos, "position": pos}
	if not can_damage(shooter, receiver):
		impact.emit(pos, normal, "flesh")
		return {"end": pos, "position": pos}  # no friendly fire
	var zone := String(collider.get_meta("zone", "body"))
	var distance := origin.distance_to(pos)
	var damage := int(round(WeaponData.damage_at(s, distance) * WeaponData.zone_mult(s, zone)))
	var killed := apply_damage(receiver, damage, zone, origin, shooter)
	impact.emit(pos, normal, String(collider.get_meta("surface", "target")))
	return {"end": pos, "position": pos, "target": receiver, "zone": zone, "damage": damage,
			"killed": killed, "distance": distance}


## A random direction within `cone` radians of `dir`, spread evenly over the cone's area.
static func spread(dir: Vector3, cone: float, rng: RandomNumberGenerator) -> Vector3:
	if cone <= 0.0:
		return dir
	var basis := Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT)
	var r := tan(cone) * sqrt(rng.randf())
	var a := rng.randf() * TAU
	return (dir + basis.x * r * cos(a) + basis.y * r * sin(a)).normalized()


## The node that takes damage for a collider (a soldier, a range target), or null.
static func receiver_of(collider: Object) -> Node:
	var node := collider as Node
	while node != null:
		if node.has_method("auth_take_damage"):
			return node
		node = node.get_parent()
	return null


# --- Damage and health ------------------------------------------------------------

## The friendly-fire rule: teammates can't hurt each other; a soldier can hurt itself
## (its own blast) and anything without a team (range targets).
func can_damage(attacker, victim) -> bool:
	if attacker == null or not is_instance_valid(attacker) or attacker == victim:
		return true
	if "team" in attacker and "team" in victim:
		return attacker.team != victim.team
	return true


## Applies `amount` damage to `victim` (a soldier or a range target). Shots and blasts
## have already checked friendly fire. Returns true if it killed.
func apply_damage(victim: Node, amount: int, zone: String, from: Vector3, attacker: Node) -> bool:
	if not is_authority or amount <= 0 or victim == null or not victim.has_method("auth_take_damage"):
		return false
	if not is_instance_valid(attacker):  # also catches a thrower that has since been freed
		attacker = null
	if "alive" in victim and not victim.alive:
		return false
	if spawn_protection > 0.0 and attacker != victim and "spawned_at" in victim \
			and Time.get_ticks_msec() - int(victim.spawned_at) < int(spawn_protection * 1000.0):
		protected_hits += 1
		return false
	if "since_damage" in victim:
		victim.since_damage = 0.0
	var killed: bool = victim.auth_take_damage(amount, zone, from, attacker)
	victim.set_meta("last_hit_zone", zone)  # (display only: the kill feed names blast kills)
	damage_applied.emit(victim, amount, zone, from, attacker, killed)
	if killed and victim in soldiers:
		soldier_died.emit(victim, attacker, zone == "head")
	return killed


## Health comes back after REGEN_DELAY seconds alive without damage (time spent
## dead doesn't count).
func _regen(s: Node, delta: float) -> void:
	if not s.alive:
		return
	s.since_damage += delta
	if s.since_damage < REGEN_DELAY or s.health >= s.max_health:
		return
	s.regen_carry += REGEN_RATE * delta
	var whole := int(s.regen_carry)
	s.regen_carry -= whole
	s.health = mini(s.health + whole, s.max_health)


## A blast at `pos`: hurts everything within `radius` that it reaches in a straight
## line (walls and cover protect), less further out. Never the attacker's teammates;
## the attacker themselves by `self_mult`. Returns how many it hurt.
func explode(pos: Vector3, radius: float, damage: float, attacker, self_mult := 0.6, source := "") -> int:
	if not is_authority or not is_inside_tree():
		return 0
	if not is_instance_valid(attacker):  # also catches a thrower that has since been freed
		attacker = null
	var space := get_viewport().find_world_3d().direct_space_state
	var sphere := SphereShape3D.new()
	sphere.radius = radius
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = sphere
	q.transform = Transform3D(Basis.IDENTITY, pos)
	q.collision_mask = 4  # hitboxes
	q.collide_with_areas = true
	q.collide_with_bodies = true
	var hurt := {}
	for hit in space.intersect_shape(q, 64):
		var receiver := receiver_of(hit.collider)
		if receiver == null or hurt.has(receiver):
			continue
		var point: Vector3 = receiver.chest_position() if receiver.has_method("chest_position") else (hit.collider as Node3D).global_position
		var d := pos.distance_to(point)
		if d > radius:
			continue
		var ray := PhysicsRayQueryParameters3D.create(pos + Vector3(0, 0.25, 0), point, 1)
		if not space.intersect_ray(ray).is_empty():
			continue  # walls and cover block the blast
		if not can_damage(attacker, receiver):
			continue
		var amount := damage * (1.0 - d / radius)
		if receiver == attacker:
			amount *= self_mult
		var whole := int(round(amount))
		if whole <= 0:
			continue
		hurt[receiver] = true
		damage_source = source
		apply_damage(receiver, whole, "blast", pos, attacker)
		damage_source = ""
	exploded.emit(pos, radius, attacker)
	return hurt.size()


# --- Respawn ----------------------------------------------------------------------

## Brings a soldier back at `xform` with full health and its loadout.
func respawn(soldier: Node, xform: Transform3D) -> void:
	if not is_authority:
		return
	soldier.auth_respawn(xform)
	soldier.arsenal.refill()
	if "spawned_at" in soldier:
		soldier.spawned_at = Time.get_ticks_msec()
	soldier_respawned.emit(soldier)


## Where projectiles and grenades go: next to the soldier, in the level.
func _world_parent(soldier: Node) -> Node:
	return soldier.get_parent()
