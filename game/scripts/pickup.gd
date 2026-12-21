## A weapon lying in the world: walk over it to pick it up. It comes back a while
## after being taken. Only players pick weapons up for now. The gameplay authority
## (game_authority.gd) hands the weapon over; pickups only work where it runs.
extends Area3D

const WeaponModels := preload("res://scripts/weapon_models.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const Sfx := preload("res://scripts/sfx.gd")
const GameAuthority := preload("res://scripts/game_authority.gd")

signal taken(by: Node)

var weapon_id := "launcher"
var respawn_time := 30.0
var available := true
var _respawn_left := 0.0
var _display: Node3D
var _spin := 0.0


func _ready() -> void:
	collision_layer = 0
	collision_mask = 2  # soldiers
	monitoring = true
	var shape := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.9
	cyl.height = 2.0
	shape.shape = cyl
	shape.position.y = 1.0
	add_child(shape)

	_display = Node3D.new()
	_display.position.y = 1.0
	add_child(_display)
	var model := WeaponModels.build(weapon_id)
	model.scale = Vector3.ONE * 1.5
	_display.add_child(model)
	var pad := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 0.8
	disc.bottom_radius = 0.85
	disc.height = 0.06
	pad.mesh = disc
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.95, 0.7, 0.25)
	m.emission_enabled = true
	m.emission = Color(0.9, 0.55, 0.15)
	m.emission_energy_multiplier = 0.6
	pad.material_override = m
	pad.position.y = 0.03
	add_child(pad)
	var label := Label3D.new()
	label.text = String(WeaponData.WEAPONS[weapon_id].name)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position.y = 1.7
	label.font_size = 40
	label.pixel_size = 0.006
	label.outline_size = 8
	label.modulate = Color(1.0, 0.85, 0.5)
	_display.add_child(label)
	body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node) -> void:
	try_take(body)


## Gives the weapon to `body` if it's a player and the weapon is here.
func try_take(body: Node) -> bool:
	if not available or not body.is_in_group("player") or not body.alive:
		return false
	var authority := GameAuthority.find(self)
	if authority == null or not authority.give_weapon(body, weapon_id):
		return false
	available = false
	_respawn_left = respawn_time
	_display.visible = false
	Sfx.play(body, "equip", 0.0)
	taken.emit(body)
	return true


## LAN client: the host says whether the weapon is there (a client never decides).
func net_set_available(is_available: bool) -> void:
	available = is_available
	_display.visible = is_available
	_respawn_left = INF if not is_available else 0.0


func _physics_process(delta: float) -> void:
	if not available:
		_respawn_left -= delta
		if _respawn_left <= 0.0:
			available = true
			_display.visible = true
			for body in get_overlapping_bodies():
				if try_take(body):
					break


func _process(delta: float) -> void:
	_spin += delta
	_display.rotation.y = _spin * 1.2
	_display.position.y = 1.0 + sin(_spin * 2.0) * 0.08
