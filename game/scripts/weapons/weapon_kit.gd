## Geometry for the weapon models (Phase 15), made in code: no third-party designs.
##   var k := WeaponKit.new(detail)   # detail: 1 first person, 0 third person
##   k.profile("metal", points, -0.02, 0.02)   # a side profile extruded across X
##   k.tube("metal", 0.01, Vector2(0, 0.04), -0.5, -0.3)
##   var mesh := k.commit()            # one ArrayMesh, a surface per material
## Space: metres, the barrel along -Z, up +Y, the grip point at the origin. Profiles are
## given as (z, y) points (a side view), counter-clockwise or clockwise.
## Edges are chamfered (a narrow bevel catches the light, as on machined parts). Vertex
## colour: R marks edges (the shader's edge wear), G marks recesses (darkened, like
## ambient occlusion in slots and ports). Every triangle faces outwards (Godot draws
## clockwise faces), so no back-face rendering is needed.
extends RefCounted

## 1: first person (bevels, teeth on rails, round parts with 16 sides). 0: third
## person (no bevels, 8 sides, small details left out).
var detail := 1
var _tools := {}  # material name -> SurfaceTool
var _tris := 0


## Sides of round parts in first person: 16 on Windows, 12 in the browser (lighter).
var round_sides := 16


func _init(level := 1) -> void:
	detail = level
	if OS.has_feature("web"):
		round_sides = 12


func triangles() -> int:
	return _tris


# --- Output -----------------------------------------------------------------------

## The mesh: one surface per material name, in a fixed order (the names are kept as
## the surfaces' names, for weapon_materials.gd). Call once: the kit is empty after.
func commit() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var names: Array = _tools.keys()
	names.sort()
	for n in names:
		var st: SurfaceTool = _tools[n]
		st.index()  # shared vertices once (flat faces still keep their own normals)
		st.commit(mesh)
		mesh.surface_set_name(mesh.get_surface_count() - 1, n)
	# The build buffers aren't needed once the mesh exists (they held most of the memory).
	_tools.clear()
	return mesh


func _st(mat: String) -> SurfaceTool:
	if not _tools.has(mat):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_tools[mat] = st
	return _tools[mat]


## One triangle with a normal, wound to face along it (Godot's front faces are
## clockwise as seen from outside).
func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, n: Vector3, ca: Color, cb: Color, cc: Color, na := Vector3.ZERO, nb := Vector3.ZERO, nc := Vector3.ZERO) -> void:
	if (b - a).cross(c - a).dot(n) > 0.0:
		var t := b
		b = c
		c = t
		var tc := cb
		cb = cc
		cc = tc
		var tn := nb
		nb = nc
		nc = tn
	var smooth := na != Vector3.ZERO
	st.set_color(ca)
	st.set_normal(na if smooth else n)
	st.add_vertex(a)
	st.set_color(cb)
	st.set_normal(nb if smooth else n)
	st.add_vertex(b)
	st.set_color(cc)
	st.set_normal(nc if smooth else n)
	st.add_vertex(c)
	_tris += 1


func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, ca: Color, cb: Color, cc: Color, cd: Color) -> void:
	_tri(st, a, b, c, n, ca, cb, cc)
	_tri(st, a, c, d, n, ca, cc, cd)


# --- Shapes ------------------------------------------------------------------------

## A side profile (z, y points) extruded across X from x0 to x1, with chamfered edges
## of `bevel` metres (none in third person). `xf` places it (default: as given).
## `recess`: a slot or port, darkened (vertex colour G).
func profile(mat: String, pts: PackedVector2Array, x0: float, x1: float, bevel := 0.0015, xf := Transform3D.IDENTITY, recess := false) -> void:
	var st := _st(mat)
	var b := bevel if detail >= 1 else 0.0
	b = minf(b, (x1 - x0) * 0.3)
	var poly := pts
	if _area(poly) < 0.0:
		poly.reverse()  # counter-clockwise in (z, y)
	var inset := _inset(poly, b) if b > 0.0 else poly
	var g := 1.0 if recess else 0.0
	var edge := Color(1.0, g, 0.0)
	var flat := Color(0.0, g, 0.0)
	var side := Color(0.35, g, 0.0)
	var n := poly.size()
	# Caps (the faces seen from the sides of the gun).
	var tris := Geometry2D.triangulate_polygon(inset)
	for k in range(0, tris.size(), 3):
		for sgn in [1.0, -1.0]:
			var x: float = x1 if sgn > 0.0 else x0
			var p := [inset[tris[k]], inset[tris[k + 1]], inset[tris[k + 2]]]
			_tri(st, xf * Vector3(x, p[0].y, p[0].x), xf * Vector3(x, p[1].y, p[1].x), xf * Vector3(x, p[2].y, p[2].x),
					(xf.basis * Vector3(sgn, 0, 0)).normalized(), flat, flat, flat)
	# Around the edge: the chamfer, the side wall, the other chamfer.
	for i in n:
		var j := (i + 1) % n
		var e := poly[j] - poly[i]
		var out2 := Vector2(e.y, -e.x).normalized()  # outward, for a counter-clockwise polygon
		var out3 := Vector3(0, out2.y, out2.x)
		var wall := (xf.basis * out3).normalized()
		var pi := Vector3(0, poly[i].y, poly[i].x)
		var pj := Vector3(0, poly[j].y, poly[j].x)
		if b > 0.0:
			var ii := Vector3(0, inset[i].y, inset[i].x)
			var ij := Vector3(0, inset[j].y, inset[j].x)
			for sgn in [1.0, -1.0]:
				var xo: float = x1 if sgn > 0.0 else x0
				var xi: float = xo - sgn * b
				var cn: Vector3 = (xf.basis * (out3 + Vector3(sgn, 0, 0)).normalized()).normalized()
				_quad(st, xf * (ii + Vector3(xo, 0, 0)), xf * (ij + Vector3(xo, 0, 0)), xf * (pj + Vector3(xi, 0, 0)), xf * (pi + Vector3(xi, 0, 0)),
						cn, edge, edge, edge, edge)
			_quad(st, xf * (pi + Vector3(x1 - b, 0, 0)), xf * (pj + Vector3(x1 - b, 0, 0)), xf * (pj + Vector3(x0 + b, 0, 0)), xf * (pi + Vector3(x0 + b, 0, 0)),
					wall, side, side, side, side)
		else:
			_quad(st, xf * (pi + Vector3(x1, 0, 0)), xf * (pj + Vector3(x1, 0, 0)), xf * (pj + Vector3(x0, 0, 0)), xf * (pi + Vector3(x0, 0, 0)),
					wall, side, side, side, side)


## A box from `lo` to `hi`, with chamfered edges.
func box(mat: String, lo: Vector3, hi: Vector3, bevel := 0.0012, xf := Transform3D.IDENTITY, recess := false) -> void:
	profile(mat, PackedVector2Array([Vector2(lo.z, lo.y), Vector2(hi.z, lo.y), Vector2(hi.z, hi.y), Vector2(lo.z, hi.y)]), lo.x, hi.x, bevel, xf, recess)


## A round part along Z from z0 to z1 (z0 < z1), centred at (x, y) = c: barrels,
## tubes, scope bodies. `sides` 0 picks by detail. Ends chamfered.
func tube(mat: String, r: float, c: Vector2, z0: float, z1: float, sides := 0, bevel := 0.001, xf := Transform3D.IDENTITY, r1 := -1.0) -> void:
	var st := _st(mat)
	var n := sides if sides > 0 else (round_sides if detail >= 1 else 8)
	var ra := r
	var rb := r1 if r1 > 0.0 else r
	var b := minf(bevel, minf(ra, rb) * 0.4) if detail >= 1 else 0.0
	var edge := Color(1.0, 0.0, 0.0)
	var side := Color(0.3, 0.0, 0.0)
	var flat := Color(0.0, 0.0, 0.0)
	var cz := [z0, z0 + b, z1 - b, z1]
	var cr := [ra - b, ra, rb, rb - b]
	if b <= 0.0:
		cz = [z0, z1]
		cr = [ra, rb]
	for i in n:
		var a0 := TAU * i / n
		var a1 := TAU * (i + 1) / n
		var d0 := Vector3(cos(a0), sin(a0), 0)
		var d1 := Vector3(cos(a1), sin(a1), 0)
		var dm := Vector3(cos((a0 + a1) * 0.5), sin((a0 + a1) * 0.5), 0)
		for k in cz.size() - 1:
			var p00: Vector3 = Vector3(c.x, c.y, cz[k]) + d0 * cr[k]
			var p01: Vector3 = Vector3(c.x, c.y, cz[k]) + d1 * cr[k]
			var p10: Vector3 = Vector3(c.x, c.y, cz[k + 1]) + d0 * cr[k + 1]
			var p11: Vector3 = Vector3(c.x, c.y, cz[k + 1]) + d1 * cr[k + 1]
			var is_bevel: bool = cz.size() == 4 and k != 1
			var col := edge if is_bevel else side
			var nrm := dm
			if is_bevel:
				nrm = (dm + Vector3(0, 0, -1.0 if k == 0 else 1.0)).normalized()
			var w := xf.basis
			if is_bevel:
				_tri(st, xf * p00, xf * p01, xf * p11, (w * nrm).normalized(), col, col, col)
				_tri(st, xf * p00, xf * p11, xf * p10, (w * nrm).normalized(), col, col, col)
			else:
				# The barrel's side: smooth normals, so it reads round.
				var n0 := (w * d0).normalized()
				var n1 := (w * d1).normalized()
				_tri(st, xf * p00, xf * p01, xf * p11, (w * dm).normalized(), col, col, col, n0, n1, n1)
				_tri(st, xf * p00, xf * p11, xf * p10, (w * dm).normalized(), col, col, col, n0, n1, n0)
		# End caps.
		for end in [0, 1]:
			var z: float = cz[0] if end == 0 else cz[cz.size() - 1]
			var rr: float = cr[0] if end == 0 else cr[cr.size() - 1]
			var nz := Vector3(0, 0, -1.0 if end == 0 else 1.0)
			_tri(st, xf * Vector3(c.x, c.y, z), xf * (Vector3(c.x, c.y, z) + d0 * rr), xf * (Vector3(c.x, c.y, z) + d1 * rr),
					(xf.basis * nz).normalized(), flat, flat, flat)


## An open tube (optic bodies, sight hoods): outer and inner walls and annular ends,
## so it can be looked through.
func ring(mat: String, r_out: float, r_in: float, c: Vector2, z0: float, z1: float, sides := 0, xf := Transform3D.IDENTITY) -> void:
	var st := _st(mat)
	var n := sides if sides > 0 else (20 if detail >= 1 else 8)
	var side := Color(0.3, 0.0, 0.0)
	var edge := Color(1.0, 0.0, 0.0)
	for i in n:
		var a0 := TAU * i / n
		var a1 := TAU * (i + 1) / n
		var d0 := Vector3(cos(a0), sin(a0), 0)
		var d1 := Vector3(cos(a1), sin(a1), 0)
		var dm := Vector3(cos((a0 + a1) * 0.5), sin((a0 + a1) * 0.5), 0)
		var o := Vector3(c.x, c.y, 0)
		var w := xf.basis
		# Outer wall (smooth), inner wall (facing in, smooth).
		for wall in [[r_out, 1.0], [r_in, -1.0]]:
			var r: float = wall[0]
			var s: float = wall[1]
			var p00: Vector3 = o + d0 * r + Vector3(0, 0, z0)
			var p01: Vector3 = o + d1 * r + Vector3(0, 0, z0)
			var p10: Vector3 = o + d0 * r + Vector3(0, 0, z1)
			var p11: Vector3 = o + d1 * r + Vector3(0, 0, z1)
			var n0 := (w * (d0 * s)).normalized()
			var n1 := (w * (d1 * s)).normalized()
			_tri(st, xf * p00, xf * p01, xf * p11, (w * (dm * s)).normalized(), side, side, side, n0, n1, n1)
			_tri(st, xf * p00, xf * p11, xf * p10, (w * (dm * s)).normalized(), side, side, side, n0, n1, n0)
		# The two ends.
		for end in [[z0, -1.0], [z1, 1.0]]:
			var z: float = end[0]
			var nz := (w * Vector3(0, 0, end[1])).normalized()
			_quad(st, xf * (o + d0 * r_in + Vector3(0, 0, z)), xf * (o + d1 * r_in + Vector3(0, 0, z)), xf * (o + d1 * r_out + Vector3(0, 0, z)),
					xf * (o + d0 * r_out + Vector3(0, 0, z)), nz, edge, edge, edge, edge)


## A picatinny rail along Z on top of y (centred on x = 0): a base and, in first
## person, its cross slots (teeth).
func rail(mat: String, z0: float, z1: float, y: float, width := 0.021, xf := Transform3D.IDENTITY) -> void:
	box(mat, Vector3(-width * 0.5, y, z0), Vector3(width * 0.5, y + 0.004, z1), 0.0008, xf)
	if detail < 1:
		box(mat, Vector3(-width * 0.5, y + 0.004, z0), Vector3(width * 0.5, y + 0.007, z1), 0.0, xf)
		return
	var pitch := 0.01
	var z := z0 + 0.002
	while z + 0.006 <= z1:
		box(mat, Vector3(-width * 0.5, y + 0.004, z), Vector3(width * 0.5, y + 0.0075, z + 0.0052), 0.0006, xf)
		z += pitch


## Slots, ports and vents: thin dark panels set into a surface (no real holes: they
## read as openings, with the recess darkening).
func slot(lo: Vector3, hi: Vector3, xf := Transform3D.IDENTITY) -> void:
	if detail < 1:
		return
	box("recess", lo, hi, 0.0, xf, true)


## The same slot on both sides of a part that is `half` metres wide (set into each
## side surface, not standing out of it).
func side_slots(half: float, y0: float, y1: float, z0: float, z1: float, xf := Transform3D.IDENTITY) -> void:
	slot(Vector3(half - 0.0004, y0, z0), Vector3(half + 0.0003, y1, z1), xf)
	slot(Vector3(-half - 0.0003, y0, z0), Vector3(-half + 0.0004, y1, z1), xf)


# --- Helpers -----------------------------------------------------------------------

static func _area(p: PackedVector2Array) -> float:
	var a := 0.0
	for i in p.size():
		var j := (i + 1) % p.size()
		a += p[i].x * p[j].y - p[j].x * p[i].y
	return a * 0.5


## The polygon moved inwards by d (a mitre per corner, limited on sharp corners), with
## the same corners: the chamfer joins each corner to its inset twin.
static func _inset(p: PackedVector2Array, d: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := p.size()
	for i in n:
		var prev := p[(i - 1 + n) % n]
		var cur := p[i]
		var nxt := p[(i + 1) % n]
		var e0 := (cur - prev).normalized()
		var e1 := (nxt - cur).normalized()
		var n0 := Vector2(-e0.y, e0.x)  # inward, counter-clockwise
		var n1 := Vector2(-e1.y, e1.x)
		var m := (n0 + n1)
		if m.length() < 0.001:
			m = n0
		m = m.normalized()
		var k := d / maxf(m.dot(n0), 0.35)
		out.append(cur + m * k)
	return out
