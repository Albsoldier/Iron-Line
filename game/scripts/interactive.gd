## The interactive environment (Phase 23): breakable windows, lamps that can be shot
## out, small breakable crates, and doors that open for whoever walks up to them.
## One per map (the level's child "Interactive"); the map adds the objects while it is
## built, in a fixed order, so every computer gives each one the same id.
##
## Who decides: the gameplay authority (single player: this computer; LAN: the host).
## A shot that hits an object (game_authority.gd trace_shot) calls hit(); a door opens
## when a soldier (player or bot) is near it, checked a few times a second. Every
## change goes through set_state() and the `changed` signal; on the LAN host,
## net_combat.gd sends it to the clients (reliable), and sends the whole state to a
## player who joins late. Clients only apply what the host sends (apply_state()).
## Deterministic and cheap: no physics simulation, no debris bodies; a broken object
## just changes how it looks (and stops blocking shots).
##
## Doors stand outside the navigation mesh's bake (it sees doorways as open), and open
## before anyone reaches them, so bots path through as before.
extends Node3D

const LevelKit := preload("res://scripts/level_kit.gd")

signal changed(id: int, state: int)

## Object kinds, and their states: 0 intact / closed, 1 broken / open.
const GLASS := "glass"
const LAMP := "lamp"
const CRATE := "crate"
const DOOR := "door"
const INTACT := 0
const BROKEN := 1
const OPEN := 1
## A door opens when a soldier is this close (m), and closes this long after the last
## one has gone (s).
const DOOR_REACH := 2.6
const DOOR_HOLD := 3.0
const DOOR_CHECK := 0.1

## [{kind, node, ...}] by id.
var objects: Array = []
## Whether this computer decides (single player, the LAN host); clients only apply.
var authority := true
## The soldiers doors open for (set by main.gd: the match's soldiers).
var soldiers: Array = []
## For tests: how many state changes this map has had.
var changes := 0

var _door_timer := 0.0


func _init() -> void:
	name = "Interactive"


func state_of(id: int) -> int:
	return int(objects[id].state) if id >= 0 and id < objects.size() else -1


## Every object's state, in id order (a late joiner gets this).
func states() -> PackedByteArray:
	var out := PackedByteArray()
	for o in objects:
		out.append(int(o.state))
	return out


func ids_of(kind: String) -> Array:
	var out := []
	for i in objects.size():
		if objects[i].kind == kind:
			out.append(i)
	return out


# --- Building (the map, in _build or _ready) -------------------------------------------

## A window: a glass pane in a frame on a wall, `size` (width, height), centred at `pos`
## facing `normal` (out of the wall). Decorative: the wall stands behind it. Shooting
## it breaks it (and stays broken for the match).
func add_glass(size: Vector2, pos: Vector3, normal: Vector3) -> int:
	var basis := Basis.looking_at(-normal, Vector3.UP)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.transform = Transform3D(basis, pos + normal * 0.03)
	body.set_meta("surface", "glass")
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(size.x, size.y, 0.04)
	shape.shape = box
	body.add_child(shape)
	var frame := MeshInstance3D.new()
	var fm := BoxMesh.new()
	fm.size = Vector3(size.x + 0.14, size.y + 0.14, 0.03)
	frame.mesh = fm
	frame.material_override = LevelKit.mat("metal")
	frame.position = Vector3(0, 0, 0.0)
	body.add_child(frame)
	var back := MeshInstance3D.new()
	var bm := QuadMesh.new()
	bm.size = size
	back.mesh = bm
	back.material_override = _dark_material()
	back.position = Vector3(0, 0, -0.012)  # (the room "behind" the glass: just dark)
	back.rotation.y = PI
	body.add_child(back)
	var glass := MeshInstance3D.new()
	var gm := QuadMesh.new()
	gm.size = size
	glass.mesh = gm
	glass.material_override = _glass_material()
	glass.position = Vector3(0, 0, -0.02)
	glass.rotation.y = PI
	glass.name = "Glass"
	body.add_child(glass)
	var shards := MeshInstance3D.new()
	shards.mesh = _shards_mesh(size)
	shards.material_override = _glass_material()
	shards.position = Vector3(0, 0, -0.02)
	shards.rotation.y = PI
	shards.name = "Shards"
	shards.visible = false
	body.add_child(shards)
	add_child(body)
	return _register({"kind": GLASS, "node": body, "state": INTACT}, body)


## A lamp that can be shot out: `light` (already placed) goes dark when the fitting at
## `pos` is hit. The fitting is a small collider (it stops the shot) and a glowing bulb.
func add_lamp(pos: Vector3, light: Light3D, fitting_size := Vector3(0.3, 0.3, 0.3)) -> int:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = pos
	body.set_meta("surface", "metal")
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = fitting_size
	shape.shape = box
	body.add_child(shape)
	var bulb := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = minf(fitting_size.x, fitting_size.y) * 0.3
	sm.height = sm.radius * 2.0
	bulb.mesh = sm
	var mat := StandardMaterial3D.new()
	mat.emission_enabled = true
	mat.emission = light.light_color
	mat.emission_energy_multiplier = 2.5
	mat.albedo_color = light.light_color
	bulb.material_override = mat
	bulb.name = "Bulb"
	body.add_child(bulb)
	add_child(body)
	return _register({"kind": LAMP, "node": body, "light": light, "energy": light.light_energy, "state": INTACT}, body)


## A small crate (on top of other cover) that breaks when shot: it stops shots until
## then, never soldiers' movement (it isn't on the floor), and leaves splinters.
func add_crate(size: Vector3, pos: Vector3, yaw := 0.0) -> int:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = pos
	body.rotation.y = yaw
	body.set_meta("surface", "wood")
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = LevelKit.mat("crate")
	mi.name = "Crate"
	body.add_child(mi)
	var debris := MeshInstance3D.new()
	debris.mesh = _splinters_mesh(size)
	debris.material_override = LevelKit.mat("crate")
	debris.position = Vector3(0, -size.y * 0.5, 0)
	debris.name = "Splinters"
	debris.visible = false
	body.add_child(debris)
	add_child(body)
	return _register({"kind": CRATE, "node": body, "state": INTACT}, body)


## A door in a doorway: `size` (width, height, thickness), its hinge side at `hinge`
## (on the floor), closing along `along` (unit, horizontal). Opens (swings 100 degrees)
## for any soldier within DOOR_REACH; closes DOOR_HOLD seconds after. Shots and
## soldiers are stopped only while it is closed.
func add_door(size: Vector3, hinge: Vector3, along: Vector3, kind := "planks") -> int:
	var pivot := Node3D.new()
	pivot.position = hinge
	pivot.rotation.y = atan2(-along.z, along.x)
	var body := AnimatableBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.sync_to_physics = false
	body.position = Vector3(size.x * 0.5, size.y * 0.5, 0)
	body.set_meta("surface", "wood")
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.name = "Shape"
	body.add_child(shape)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = LevelKit.mat(kind)  # (the map's own kind: its look swaps it)
	body.add_child(mi)
	pivot.add_child(body)
	add_child(pivot)
	var centre := hinge + along * size.x * 0.5
	return _register({"kind": DOOR, "node": pivot, "body": body, "shape": shape, "centre": centre, "state": INTACT,
			"angle": 0.0, "hold": 0.0}, body)


func _register(o: Dictionary, body: Node) -> int:
	var id := objects.size()
	objects.append(o)
	body.set_meta("interactive", self)
	body.set_meta("interactive_id", id)
	return id


# --- Playing ----------------------------------------------------------------------------

## A shot hit object `id` (the authority only).
func hit(id: int) -> void:
	if not authority or id < 0 or id >= objects.size():
		return
	var o: Dictionary = objects[id]
	if o.kind in [GLASS, LAMP, CRATE] and int(o.state) == INTACT:
		set_state(id, BROKEN)


## Sets object `id`'s state and shows it (the authority; tells the clients through
## `changed`).
func set_state(id: int, state: int) -> void:
	if id < 0 or id >= objects.size() or int(objects[id].state) == state:
		return
	_apply(id, state)
	changed.emit(id, state)


## A client: the host's state for object `id` (or all of them).
func apply_state(id: int, state: int) -> void:
	if id >= 0 and id < objects.size() and int(objects[id].state) != state:
		_apply(id, state)


func apply_all(all: PackedByteArray) -> void:
	for i in mini(all.size(), objects.size()):
		apply_state(i, int(all[i]))


func _apply(id: int, state: int) -> void:
	var o: Dictionary = objects[id]
	o.state = state
	changes += 1
	match String(o.kind):
		GLASS:
			o.node.get_node("Glass").visible = state == INTACT
			o.node.get_node("Shards").visible = state != INTACT
			_shape_enabled(o.node, state == INTACT)
		LAMP:
			(o.light as Light3D).light_energy = float(o.energy) if state == INTACT else 0.0
			(o.light as Light3D).visible = state == INTACT
			o.node.get_node("Bulb").visible = state == INTACT
		CRATE:
			o.node.get_node("Crate").visible = state == INTACT
			o.node.get_node("Splinters").visible = state != INTACT
			_shape_enabled(o.node, state == INTACT)
		DOOR:
			(o.shape as CollisionShape3D).set_deferred("disabled", state == OPEN)


func _shape_enabled(body: Node, on: bool) -> void:
	for cs: CollisionShape3D in body.find_children("*", "CollisionShape3D", true, false):
		cs.set_deferred("disabled", not on)


func _physics_process(delta: float) -> void:
	# Doors: the authority decides open or closed; every computer animates the swing.
	var doors := false
	for o in objects:
		if o.kind != DOOR:
			continue
		doors = true
		var target := deg_to_rad(100.0) if int(o.state) == OPEN else 0.0
		o.angle = move_toward(float(o.angle), target, delta * 7.0)
		(o.node as Node3D).rotation.y = (o.node as Node3D).rotation.y - (o.node as Node3D).get_meta("last", 0.0) + float(o.angle)
		(o.node as Node3D).set_meta("last", float(o.angle))
	if not doors or not authority:
		return
	_door_timer -= delta
	if _door_timer > 0.0:
		return
	_door_timer = DOOR_CHECK
	for i in objects.size():
		var o: Dictionary = objects[i]
		if o.kind != DOOR:
			continue
		var near := false
		for s in soldiers:
			if is_instance_valid(s) and s.is_inside_tree() and ("alive" not in s or s.alive) \
					and (s.global_position - o.centre).length() < DOOR_REACH:
				near = true
				break
		if near:
			o.hold = DOOR_HOLD
			if int(o.state) != OPEN:
				set_state(i, OPEN)
		else:
			o.hold = float(o.hold) - DOOR_CHECK
			if int(o.state) == OPEN and float(o.hold) <= 0.0:
				set_state(i, INTACT)


# --- Looks ------------------------------------------------------------------------------

static var _glass: StandardMaterial3D
static var _dark: StandardMaterial3D


static func _glass_material() -> StandardMaterial3D:
	if _glass == null:
		_glass = StandardMaterial3D.new()
		_glass.albedo_color = Color(0.55, 0.62, 0.66, 0.45)
		_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_glass.roughness = 0.06
		_glass.metallic = 0.3
		_glass.metallic_specular = 0.9
		_glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _glass


static func _dark_material() -> StandardMaterial3D:
	if _dark == null:
		_dark = StandardMaterial3D.new()
		_dark.albedo_color = Color(0.03, 0.035, 0.04)
		_dark.roughness = 0.9
	return _dark


## Jagged pieces of glass left in the frame.
static func _shards_mesh(size: Vector2) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var corners := [Vector2(-hx, -hy), Vector2(hx, -hy), Vector2(hx, hy), Vector2(-hx, hy)]
	for i in 4:
		var c: Vector2 = corners[i]
		var n: Vector2 = corners[(i + 1) % 4]
		var mid := (c + n) * 0.5
		var into := -mid.normalized() * minf(hx, hy) * (0.35 + 0.15 * float(i % 2))
		for v in [c, n, mid + into]:
			st.add_vertex(Vector3(v.x, v.y, 0))
	st.generate_normals()
	return st.commit()


## A few flat splinters where a crate stood.
static func _splinters_mesh(size: Vector3) -> ArrayMesh:
	var m := ArrayMesh.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5501
	for i in 6:
		var c := Vector3(rng.randf_range(-size.x, size.x) * 0.6, 0.01, rng.randf_range(-size.z, size.z) * 0.6)
		var a := rng.randf() * TAU
		var d := Vector3(cos(a), 0, sin(a)) * rng.randf_range(0.12, 0.28)
		var w := Vector3(-d.z, 0, d.x).normalized() * 0.03
		for v in [c - d - w, c + d - w, c + d + w, c - d - w, c + d + w, c - d + w]:
			st.set_normal(Vector3.UP)
			st.add_vertex(v)
	st.commit(m)
	return m
