## Builds a weapon's visual (Phase 15) from its design (weapon_designs.gd), wearing a
## configuration of attachments (Phase 16, attachment_catalog.gd):
##   WeaponVisuals.build("rifle")                         first person, defaults
##   WeaponVisuals.build("rifle", 0)                      third person (detail 0)
##   WeaponVisuals.build("rifle", 1, {"optic": "holo"})   with a holographic sight
##   WeaponVisuals.apply(node, {"muzzle": "suppressor"})  change a built weapon in place
##   WeaponVisuals.spec("rifle")                          its markers (default attachments)
## The node:
##   Rifle (Node3D; metas below)
##     Base (MeshInstance3D: the gun; in third person, the gun and its attachments merged)
##     Markers
##       OpticMount (Marker3D)
##         Attachment (first person: the part on this mount, meta "attachment_id")
##       UnderbarrelMount, Muzzle, MagazineSlot, StockSlot, CosmeticSlot (the same)
##       SightAlignment, AimReference, EjectionPort (Marker3D: references only)
## Metas: "weapon_id", "spec" (defaults), "attachments" (the configuration worn),
## "muzzle" (the muzzle tip), "sight_height" (not on the launcher), "sight" ({point,
## eye_relief, sight_type, optic}: the sight in use, for Phase 17), "flash_scale".
## The sight and muzzle follow the attachments: SightAlignment, AimReference and the
## metas move with the optic and the muzzle device.
## Meshes are built once per weapon, attachment and detail (third person: once per
## configuration) and shared by every copy; materials are shared too
## (weapon_materials.gd). Configurations must be clean (AttachmentCatalog.clean).
extends RefCounted

const WeaponDesigns := preload("res://scripts/weapons/weapon_designs.gd")
const WeaponMaterials := preload("res://scripts/weapons/weapon_materials.gd")
const WeaponVisualSpec := preload("res://scripts/weapons/weapon_visual_spec.gd")
const AttachmentDesigns := preload("res://scripts/weapons/attachment_designs.gd")
const AttachmentCatalog := preload("res://scripts/weapons/attachment_catalog.gd")
const WeaponFinishes := preload("res://scripts/weapons/weapon_finishes.gd")

static var _specs := {}
static var _designs := {}  # "id/detail" -> {design, base}
static var _parts := {}  # "attachment/weapon/detail" -> {mesh, tris}
static var _merged := {}  # "id/config key" -> ArrayMesh (third person)
static var _bounds := {}


static func _design(id: String, detail: int) -> Dictionary:
	var key := "%s/%d" % [id, detail]
	if not _designs.has(key):
		var d := WeaponDesigns.design(id, detail)
		var tris: int = d.base.triangles()
		_designs[key] = {"design": d, "base": (d.base as RefCounted).commit(), "tris": tris}
	return _designs[key]


## The mesh of attachment `att` shaped for weapon `weapon_id` (cached).
static func _part(att: String, weapon_id: String, detail: int) -> Dictionary:
	var key := "%s/%s/%d" % [att, weapon_id, detail]
	if not _parts.has(key):
		var def = AttachmentCatalog.get_def(att)
		var design := String(def.design) if def != null and def.design != "" else att
		var built := AttachmentDesigns.build(design, weapon_id, detail)
		if built.is_empty():
			_parts[key] = {}
		else:
			_parts[key] = {"mesh": (built.kit as RefCounted).commit(), "tris": int(built.kit.triangles())}
	return _parts[key]


## The weapon's markers and sight references with its default attachments.
static func spec(id: String) -> WeaponVisualSpec:
	if _specs.has(id):
		return _specs[id]
	var d: Dictionary = _design(id, 1).design
	var s := WeaponVisualSpec.new()
	s.weapon_id = id
	for name in d.markers:
		s.markers[name] = Transform3D(Basis.IDENTITY, d.markers[name])
	s.markers["AimReference"] = Transform3D(Basis.IDENTITY, d.markers.get("SightAlignment", Vector3.ZERO) + Vector3(0, 0, float(d.eye_relief)))
	s.sight_height = float(d.sight_height)
	s.eye_relief = float(d.eye_relief)
	s.sight_type = String(d.sight_type)
	s.muzzle_tip = d.muzzle_tip
	for marker in WeaponVisualSpec.MOUNTS:
		s.default_attachments[marker] = String(d.parts[marker].id) if d.parts.has(marker) else ""
	_specs[id] = s
	return s


## The sight weapon `id` uses with `config`: {point, eye_relief, sight_type, optic}.
## The optic's own sight if one is fitted, else the gun's iron sights.
static func sight_for(id: String, config: Dictionary) -> Dictionary:
	var d: Dictionary = _design(id, 1).design
	var optic := String(config.get("optic", AttachmentCatalog.default_id(id, "optic")))
	var info := AttachmentDesigns.info(_design_id(optic), id) if optic != "" else {}
	if info.has("sight"):
		var def = AttachmentCatalog.get_def(optic)
		var at: Vector3 = d.markers.get(def.mount_marker() if def != null else "OpticMount", Vector3.ZERO)
		var off: Transform3D = def.offset_for(id) if def != null else Transform3D.IDENTITY
		return {"point": at + off * (info.sight as Vector3), "eye_relief": float(info.eye_relief),
				"sight_type": String(info.sight_type), "optic": optic}
	if d.has("base_sight"):
		return {"point": d.base_sight, "eye_relief": float(d.base_eye_relief), "sight_type": "iron", "optic": ""}
	return {"point": d.markers.get("SightAlignment", Vector3.ZERO), "eye_relief": float(d.eye_relief),
			"sight_type": String(d.sight_type), "optic": ""}


## The muzzle tip and flash size of weapon `id` with `config`.
static func muzzle_for(id: String, config: Dictionary) -> Dictionary:
	var d: Dictionary = _design(id, 1).design
	var dev := String(config.get("muzzle", AttachmentCatalog.default_id(id, "muzzle")))
	var info := AttachmentDesigns.info(_design_id(dev), id) if dev != "" else {}
	var def = AttachmentCatalog.get_def(dev) if dev != "" else null
	var off: Transform3D = def.offset_for(id) if def != null else Transform3D.IDENTITY
	return {"tip": d.markers.Muzzle + off * (info.get("tip", Vector3.ZERO) as Vector3), "flash": float(info.get("flash", 1.0))}


static func _design_id(att: String) -> String:
	var def = AttachmentCatalog.get_def(att)
	return String(def.design) if def != null and def.design != "" else att


## The bounds of weapon `id` at `detail` with its default attachments (in the weapon's
## space). Third person fits the gun to the soldier with these, whatever it wears.
static func bounds(id: String, detail := 1) -> AABB:
	var key := "%s/%d" % [id, detail]
	if not _bounds.has(key):
		var entry := _design(id, detail)
		var d: Dictionary = entry.design
		var box: AABB = (entry.base as ArrayMesh).get_aabb()
		for marker in d.parts:
			var p := _part(String(d.parts[marker].id), id, detail)
			if not p.is_empty():
				box = box.merge(Transform3D(Basis.IDENTITY, d.markers[marker]) * (p.mesh as ArrayMesh).get_aabb())
		_bounds[key] = box
	return _bounds[key]


## Triangles of weapon `id` at `detail` with `config` (base and attachments).
static func triangles(id: String, detail := 1, config := {}) -> int:
	var entry := _design(id, detail)
	var tris := int(entry.tris)
	var worn := AttachmentCatalog.resolve(id, config)
	for marker in worn:
		tris += int(_part(String(worn[marker]), id, detail).get("tris", 0))
	return tris


static func build(id: String, detail := 1, config := {}) -> Node3D:
	var entry := _design(id, detail)
	var d: Dictionary = entry.design
	var s := spec(id)
	var root := Node3D.new()
	root.name = id.capitalize()
	root.set_meta("weapon_id", id)
	root.set_meta("spec", s)
	root.set_meta("detail", detail)
	root.add_child(_mesh_node("Base", entry.base, detail))
	var markers := Node3D.new()
	markers.name = "Markers"
	root.add_child(markers)
	for name in WeaponVisualSpec.MOUNTS + WeaponVisualSpec.REFERENCES:
		var m := Marker3D.new()
		m.name = name
		m.transform = s.marker(name)
		m.gizmo_extents = 0.02
		markers.add_child(m)
	root.set_meta("attachments", {})
	root.set_meta("attachment_key", "?")  # (forces the first apply)
	apply(root, config)
	return root


## Makes built weapon `weapon` wear `config` (clean): only the mounts that change are
## rebuilt (first person); third person swaps its merged mesh. Old parts are freed.
## Moves the sight and muzzle references to match. Returns true if anything changed.
static func apply(weapon: Node3D, config: Dictionary) -> bool:
	var id := String(weapon.get_meta("weapon_id", ""))
	var detail := int(weapon.get_meta("detail", 1))
	var key := AttachmentCatalog.key(config)
	if String(weapon.get_meta("attachment_key", "")) == key:
		return false
	var d: Dictionary = _design(id, detail).design
	var worn := AttachmentCatalog.resolve(id, config)
	if detail >= 1:
		for marker in WeaponVisualSpec.MOUNTS:
			var want := String(worn.get(marker, ""))
			var m := weapon.get_node_or_null("Markers/" + marker)
			if m == null:
				continue
			var old := m.get_node_or_null("Attachment")
			if old != null and String(old.get_meta("attachment_id", "")) == want:
				continue
			set_attachment(weapon, marker, _attachment_node(want, id, detail) if want != "" else null)
	else:
		var base: MeshInstance3D = weapon.get_node("Base")
		var mesh := _merged_mesh(id, config, worn)
		if base.mesh != mesh:
			base.mesh = mesh
			_set_materials(base)
		# Hand-made third-person scenes can't be merged: they hang on their markers.
		for marker in WeaponVisualSpec.MOUNTS:
			var want := String(worn.get(marker, ""))
			var def = AttachmentCatalog.get_def(want) if want != "" else null
			var has_scene: bool = def != null and def.third_person_scene != null
			var m := weapon.get_node_or_null("Markers/" + marker)
			var old := m.get_node_or_null("Attachment") if m != null else null
			if has_scene and (old == null or String(old.get_meta("attachment_id", "")) != want):
				set_attachment(weapon, marker, _attachment_node(want, id, detail))
			elif not has_scene and old != null:
				set_attachment(weapon, marker, null)
	# The references that follow the attachments.
	var sight := sight_for(id, config)
	var muzzle := muzzle_for(id, config)
	(weapon.get_node("Markers/SightAlignment") as Node3D).position = sight.point
	(weapon.get_node("Markers/AimReference") as Node3D).position = (sight.point as Vector3) + Vector3(0, 0, float(sight.eye_relief))
	weapon.set_meta("sight", sight)
	if String(d.sight_type) != "launcher":
		weapon.set_meta("sight_height", (sight.point as Vector3).y)
	weapon.set_meta("muzzle", muzzle.tip)
	weapon.set_meta("flash_scale", muzzle.flash)
	apply_finish(weapon, WeaponFinishes.of(config))
	weapon.set_meta("attachments", config.duplicate())
	weapon.set_meta("attachment_key", key)
	var tip := weapon.get_node_or_null("Tip") as Node3D
	if tip != null:
		tip.position = muzzle.tip
	return true


## The node for attachment `att` on weapon `weapon_id`: its hand-made scene if it has
## one for this detail, else its built mesh; placed by its per-weapon offset.
static func _attachment_node(att: String, weapon_id: String, detail: int) -> Node3D:
	var def = AttachmentCatalog.get_def(att)
	var scene: PackedScene = null
	if def != null:
		scene = def.first_person_scene if detail >= 1 else def.third_person_scene
	var node: Node3D
	if scene != null:
		node = scene.instantiate()
	else:
		var p := _part(att, weapon_id, detail)
		if p.is_empty():
			return null
		node = _mesh_node("Attachment", p.mesh, detail)
	node.set_meta("attachment_id", att)
	if def != null:
		node.transform = def.offset_for(weapon_id)
	return node


## Third person: the gun and everything it wears in one mesh, one surface per finish
## (cached per configuration).
static func _merged_mesh(id: String, config: Dictionary, worn: Dictionary) -> ArrayMesh:
	var key := "%s/%s" % [id, AttachmentCatalog.parts_key(config)]  # (a finish is materials only)
	if _merged.has(key):
		return _merged[key]
	var entry := _design(id, 0)
	var d: Dictionary = entry.design
	var parts := [[entry.base, Transform3D.IDENTITY]]
	for marker in worn:
		var att := String(worn[marker])
		var def = AttachmentCatalog.get_def(att)
		if def != null and def.third_person_scene != null:
			continue
		var p := _part(att, id, 0)
		if p.is_empty():
			continue
		var off: Transform3D = def.offset_for(id) if def != null else Transform3D.IDENTITY
		parts.append([p.mesh, Transform3D(Basis.IDENTITY, d.markers[marker]) * off])
	var mesh := _merge(parts)
	_merged[key] = mesh
	return mesh


## Small finishes folded into a neighbour in third person (too small to tell apart).
const THIRD_PERSON_FINISH := {"glass": "metal", "rubber": "polymer", "recess": "polymer"}


## Meshes placed by their transforms, as one mesh with one surface per finish.
static func _merge(parts: Array) -> ArrayMesh:
	var tools := {}
	for part in parts:
		var mesh: ArrayMesh = part[0]
		for i in mesh.get_surface_count():
			var name: String = THIRD_PERSON_FINISH.get(mesh.surface_get_name(i), mesh.surface_get_name(i))
			if not tools.has(name):
				var st := SurfaceTool.new()
				st.begin(Mesh.PRIMITIVE_TRIANGLES)
				tools[name] = st
			(tools[name] as SurfaceTool).append_from(mesh, i, part[1])
	var out := ArrayMesh.new()
	var names := tools.keys()
	names.sort()
	for name in names:
		(tools[name] as SurfaceTool).index()
		(tools[name] as SurfaceTool).commit(out)
		out.surface_set_name(out.get_surface_count() - 1, name)
	return out


## How many third-person meshes are cached (one per weapon and configuration seen).
static func merged_cache_size() -> int:
	return _merged.size()


## Replaces the visual under mount `marker` of a built weapon (null clears the mount).
## The old one is freed.
static func set_attachment(weapon: Node3D, marker: String, visual: Node3D) -> void:
	var m := weapon.get_node_or_null("Markers/" + marker)
	if m == null:
		return
	var old := m.get_node_or_null("Attachment")
	if old != null:
		m.remove_child(old)
		old.queue_free()
	if visual != null:
		visual.name = "Attachment"
		m.add_child(visual)


static func _mesh_node(name: String, mesh: ArrayMesh, detail: int) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = mesh
	_set_materials(mi)
	# First person never casts shadows (it would shadow the view oddly); third person
	# does, like the soldier holding it.
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if detail >= 1 else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return mi


## Phase 20: dresses every mesh of a built weapon (its parts included) in finish `id`:
## each surface takes the shared material the finish names for it. Materials only: the
## meshes are shared and untouched.
static func apply_finish(weapon: Node3D, id: String) -> void:
	weapon.set_meta("finish", id)
	for mi in weapon.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if not m.mesh is ArrayMesh:
			continue  # (primitive meshes: reticles, effects)
		for i in m.mesh.get_surface_count():
			var surface: String = m.mesh.surface_get_name(i)
			if not WeaponMaterials.FINISHES.has(surface):
				continue  # (not a weapon surface: the arms, effects)
			m.set_surface_override_material(i, WeaponMaterials.get_material(WeaponFinishes.material_for(id, surface)))


static func _set_materials(mi: MeshInstance3D) -> void:
	for i in mi.mesh.get_surface_count():
		mi.set_surface_override_material(i, WeaponMaterials.get_material(mi.mesh.surface_get_name(i)))
