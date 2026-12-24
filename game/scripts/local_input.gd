## Reads this computer's keyboard, mouse and gamepad for the local player and turns
## them into the player's commands: movement and look (player.gd), and trigger, aim,
## reload, grenade and weapon switching (weapon.gd, which asks the gameplay authority).
##
## The player and its weapon never read Input themselves. Tests set the same fields
## directly (with `scripted` on); a LAN host will fill them from a client's packets.
extends Node

const Settings := preload("res://scripts/settings.gd")

var player  # player.gd


func _init() -> void:
	# Before the player moves each physics frame, so commands apply the same frame.
	process_physics_priority = -5


func _ready() -> void:
	player = get_parent()


## Aiming (Phase 17): held, or with the toggle setting, pressed once to aim and again
## to stop. The toggle lets go when the player can't act (death, menus) or changes
## weapon.
var _aim_toggled := false
var _aim_weapon := -1


func _aim_input(weapon) -> bool:
	if not Settings.aim_toggle:
		_aim_toggled = false
		return Input.is_action_pressed("aim")
	if weapon.current != _aim_weapon:
		_aim_weapon = weapon.current
		_aim_toggled = false
	if Input.is_action_just_pressed("aim"):
		_aim_toggled = not _aim_toggled
	return _aim_toggled


func _active() -> bool:
	return player.input_enabled and player.alive


func _unhandled_input(event: InputEvent) -> void:
	if not _active() or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if event is InputEventMouseMotion and not player.scripted:
		if Time.get_ticks_msec() < player.ignore_mouse_until:
			return
		# screen_relative is the real mouse movement, unaffected by the window's stretch.
		var motion: Vector2 = event.screen_relative
		player.look(motion * Settings.mouse_sensitivity * 0.001 * player.weapon.look_scale())
		return
	var weapon = player.weapon
	if weapon.scripted:
		return
	var count: int = weapon.slots.size()
	if event.is_action_pressed("weapon_next"):
		weapon.switch_to((weapon.current + 1) % count)
	elif event.is_action_pressed("weapon_prev"):
		weapon.switch_to((weapon.current + count - 1) % count)
	else:
		for n in 6:
			if event.is_action_pressed("weapon_%d" % (n + 1)):
				weapon.switch_to(n)


func _physics_process(_delta: float) -> void:
	var active := _active()
	if not player.scripted:
		if not active:
			_aim_toggled = false
			player.move_input = Vector2.ZERO
			player.crouch_held = false
			player.sprint_held = false
		else:
			player.move_input = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
			if Input.is_action_just_pressed("jump"):
				player.jump_pressed = true
			player.crouch_held = Input.is_action_pressed("crouch")
			player.sprint_held = Input.is_action_pressed("sprint")
			var stick := Input.get_vector("look_left", "look_right", "look_up", "look_down")
			if stick != Vector2.ZERO:
				# Squared response: fine aim near the centre, fast turns at full tilt.
				player.look(stick * stick.length() * Settings.gamepad_sensitivity * player.weapon.look_scale()
						* get_physics_process_delta_time())
	var weapon = player.weapon
	if weapon.scripted:
		return
	weapon.trigger_held = active and Input.is_action_pressed("fire")
	weapon.aim_held = active and _aim_input(weapon)
	if active and Input.is_action_just_pressed("reload"):
		weapon.reload()
	if active and Input.is_action_just_pressed("grenade"):
		weapon.throw_grenade()
