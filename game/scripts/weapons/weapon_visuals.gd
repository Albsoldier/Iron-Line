## Builds a weapon's visual (Phase 15) from its design (weapon_designs.gd):
##   WeaponVisuals.build("rifle")          first person (detail 1)
##   WeaponVisuals.build("rifle", 0)       third person (detail 0)
##   WeaponVisuals.spec("rifle")           its markers and sight references
## The node:
##   Rifle (Node3D; meta "muzzle", "sight_height", "weapon_id", "spec")
##     Base (MeshInstance3D: the gun without attachments)
##     Markers
##       OpticMount (Marker3D)
##         Attachment (MeshInstance3D, meta "attachment_id")   the default red dot
##       UnderbarrelMount, Muzzle (+ its device), MagazineSlot (+ magazine),
##       StockSlot (+ stock), CosmeticSlot (Marker3D)
##       SightAlignment, AimReference, EjectionPort (Marker3D: references only)
## Phase 16 swaps an attachment by replacing the node under its marker
## (`set_attachment`), never the base. Meshes are built once per weapon and detail
## and shared by every copy (bots, other players); materials are shared too
## (weapon_materials.gd).
extends RefCounted

const WeaponDesigns := preload("res://scripts/weapons/weapon_designs.gd")
const WeaponMaterials := preload("res://scripts/weapons/weapon_materials.gd")
const WeaponVisualSpec := preload("res://scripts/weapons/weapon_visual_spec.gd")

static var _meshes := {}  # "id/detail/part" -> ArrayMesh
static var _specs := {}
static var _designs := {}
static var _tris := {}  # "id/detail" -> triangles
static var _bounds := {}


static func _design(id: String, detail: int) -> Dictionary:
	var key := "%s/%d" % [id, detail]
	if not _designs.has(key):
		var d := WeaponDesigns.design(id, detail)
		var meshes := {"base": (d.base as RefCounted).commit()}
		var tris: int = d.base.triangles()
		for marker in d.parts:
			meshes[marker] = d.parts[marker].kit.commit()
			tris += int(d.parts[marker].kit.triangles())
		_tris[key] = tris
		if detail == 0:
			# Only the merged mesh is used in third person: the parts aren't kept.
			meshes = {"merged": _merge(d, meshes)}
		_designs[key] = {"design": d, "meshes": meshes}
	return _designs[key]


## The weapon's markers and sight references (first-person geometry; the third-person
## model is the same size, so they apply to it too).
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


## The bounds of weapon `id` at `detail` (base and default attachments, in the
## weapon's space).
static func bounds(id: String, detail := 1) -> AABB:
	var key := "%s/%d" % [id, detail]
	_design(id, detail)
	if not _bounds.has(key):
		var entry: Dictionary = _designs[key]
		var d: Dictionary = entry.design
		var box: AABB
		if entry.meshes.has("merged"):
			box = (entry.meshes.merged as ArrayMesh).get_aabb()
		else:
			box = (entry.meshes.base as ArrayMesh).get_aabb()
			for marker in d.parts:
				var m: ArrayMesh = entry.meshes[marker]
				box = box.merge(Transform3D(Basis.IDENTITY, d.markers[marker]) * m.get_aabb())
		_bounds[key] = box
	return _bounds[key]


## Triangles of weapon `id` at `detail` (base and default attachments).
static func triangles(id: String, detail := 1) -> int:
	_design(id, detail)
	return int(_tris["%s/%d" % [id, detail]])


static func build(id: String, detail := 1) -> Node3D:
	var entry := _design(id, detail)
	var d: Dictionary = entry.design
	var meshes: Dictionary = entry.meshes
	var s := spec(id)
	var root := Node3D.new()
	root.name = id.capitalize()
	root.set_meta("weapon_id", id)
	root.set_meta("spec", s)
	root.set_meta("muzzle", s.muzzle_tip)
	if s.sight_type != "launcher":
		root.set_meta("sight_height", s.sight_height)
	# Third person: the base and its default attachments in one mesh, one surface per
	# finish (fewer draw calls for every soldier on screen). The mount markers stay;
	# swapping a third-person attachment means rebuilding this mesh (Phase 16).
	root.add_child(_mesh_node("Base", meshes.merged if meshes.has("merged") else meshes.base, detail))
	var markers := Node3D.new()
	markers.name = "Markers"
	root.add_child(markers)
	for name in WeaponVisualSpec.MOUNTS + WeaponVisualSpec.REFERENCES:
		var m := Marker3D.new()
		m.name = name
		m.transform = s.marker(name)
		m.gizmo_extents = 0.02
		markers.add_child(m)
		if meshes.has(name) and detail >= 1:
			var att := _mesh_node("Attachment", meshes[name], detail)
			att.set_meta("attachment_id", String(d.parts[name].id))
			m.add_child(att)
	return root


## Small finishes folded into a neighbour in third person (too small to tell apart).
const THIRD_PERSON_FINISH := {"glass": "metal", "rubber": "polymer", "recess": "polymer"}


## The base and every default attachment, placed at its marker, as one mesh with one
## surface per finish.
static func _merge(d: Dictionary, meshes: Dictionary) -> ArrayMesh:
	var tools := {}
	var parts := [[meshes.base, Transform3D.IDENTITY]]
	for marker in d.parts:
		parts.append([meshes[marker], Transform3D(Basis.IDENTITY, d.markers[marker])])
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


## Replaces the visual under mount `marker` of a built weapon (Phase 16 will call
## this with its attachment's node; null clears the mount).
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
	for i in mesh.get_surface_count():
		mi.set_surface_override_material(i, WeaponMaterials.get_material(mesh.surface_get_name(i)))
	# First person never casts shadows (it would shadow the view oddly); third person
	# does, like the soldier holding it.
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if detail >= 1 else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return mi
