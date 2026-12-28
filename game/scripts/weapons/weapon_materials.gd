## The weapons' shared materials (Phase 15): one ShaderMaterial per finish
## (shaders/weapon.gdshader), shared by every weapon, first and third person. The
## mesh surfaces are named after them (weapon_kit.gd), so a part picks its finish by
## name. Quality (graphics.gd): Low flat colours; Medium the micro detail; High and
## Ultra also edge wear at full strength and sharper detail. Textures: the Windows set
## (assets/weapons/textures_hq, 2K) or the browser's (assets/weapons/textures, 1K).
##   const WeaponMaterials := preload("res://scripts/weapons/weapon_materials.gd")
extends RefCounted

const Graphics := preload("res://scripts/graphics.gd")
const SHADER := preload("res://shaders/weapon.gdshader")

## Finish -> [albedo, metallic, roughness, wear albedo, wear metallic, wear roughness,
## wear amount, grain amount]. Phosphate-black steel, bare steel, matte black and
## flat-dark-earth polymer, olive-drab painted steel, rubber, optic glass, and the
## near-black of slots and ports.
const FINISHES := {
	# (Painted or phosphated steel reflects like paint, not metal: barely metallic. Only
	# bare steel, and worn edges, are metallic.)
	"metal": [Color(0.105, 0.105, 0.11), 0.1, 0.56, Color(0.42, 0.42, 0.43), 0.9, 0.3, 0.45, 0.0],
	"steel": [Color(0.2, 0.2, 0.205), 0.8, 0.34, Color(0.4, 0.4, 0.41), 0.95, 0.26, 0.2, 0.0],
	"polymer": [Color(0.075, 0.075, 0.072), 0.0, 0.72, Color(0.16, 0.16, 0.155), 0.0, 0.6, 0.25, 0.6],
	"fde": [Color(0.4, 0.34, 0.25), 0.0, 0.74, Color(0.55, 0.5, 0.42), 0.0, 0.6, 0.25, 0.6],
	"od": [Color(0.25, 0.28, 0.2), 0.15, 0.62, Color(0.36, 0.36, 0.36), 0.85, 0.35, 0.55, 0.2],
	"rubber": [Color(0.03, 0.03, 0.03), 0.0, 0.92, Color(0.05, 0.05, 0.05), 0.0, 0.9, 0.0, 0.4],
	"glass": [Color(0.02, 0.04, 0.045), 0.6, 0.06, Color(0.02, 0.04, 0.045), 0.6, 0.06, 0.0, 0.0],
	"recess": [Color(0.02, 0.02, 0.021), 0.2, 0.85, Color(0.02, 0.02, 0.021), 0.2, 0.85, 0.0, 0.0],
	# Phase 20: the cosmetic finishes' paints (weapon_finishes.gd). Shared like the rest:
	# a finish only swaps which of these a surface uses.
	"paint_tan": [Color(0.42, 0.36, 0.27), 0.1, 0.6, Color(0.42, 0.42, 0.43), 0.9, 0.3, 0.5, 0.0],
	"paint_olive": [Color(0.24, 0.27, 0.18), 0.1, 0.64, Color(0.4, 0.4, 0.41), 0.9, 0.3, 0.5, 0.15],
	"gunmetal": [Color(0.16, 0.17, 0.19), 0.85, 0.24, Color(0.45, 0.46, 0.48), 0.95, 0.2, 0.35, 0.0],
	"camo_woodland": [Color(0.27, 0.29, 0.19), 0.05, 0.7, Color(0.42, 0.42, 0.43), 0.9, 0.3, 0.45, 0.1],
	"camo_arid": [Color(0.55, 0.47, 0.33), 0.05, 0.72, Color(0.45, 0.44, 0.42), 0.9, 0.3, 0.45, 0.1],
	"camo_urban": [Color(0.38, 0.39, 0.4), 0.05, 0.7, Color(0.45, 0.45, 0.46), 0.9, 0.3, 0.45, 0.1],
	# Phase 21: mastery finishes, metal plating (cosmetic only). Metallic kept below 1 so
	# they read as plating under any sky (the preview's small world included).
	"mastery_bronze": [Color(0.56, 0.34, 0.17), 0.7, 0.38, Color(0.8, 0.58, 0.38), 0.9, 0.25, 0.3, 0.0],
	"mastery_silver": [Color(0.5, 0.51, 0.53), 0.7, 0.34, Color(0.86, 0.86, 0.88), 0.9, 0.2, 0.3, 0.0],
	"mastery_gold": [Color(0.9, 0.67, 0.24), 0.72, 0.3, Color(1.0, 0.87, 0.55), 0.9, 0.18, 0.3, 0.0],
	"mastery_platinum": [Color(0.88, 0.92, 1.0), 0.68, 0.2, Color(0.98, 0.99, 1.0), 0.9, 0.12, 0.2, 0.0],
	"mastery_master": [Color(0.06, 0.06, 0.07), 0.6, 0.22, Color(0.9, 0.7, 0.3), 0.9, 0.18, 0.35, 0.0],
}

## Phase 20: camouflage patterns (shader camo_amount): the base colour above, then two
## more blotches, from a 3D noise in the weapon's own space (no textures, no UVs).
const CAMO := {
	"camo_woodland": [Color(0.17, 0.13, 0.08), Color(0.07, 0.08, 0.06), 9.0],
	"camo_arid": [Color(0.38, 0.29, 0.18), Color(0.7, 0.62, 0.46), 8.0],
	"camo_urban": [Color(0.2, 0.21, 0.22), Color(0.6, 0.61, 0.62), 10.0],
	"mastery_master": [Color(0.82, 0.6, 0.18), Color(0.12, 0.1, 0.06), 12.0],
}

static var _mats := {}
static var _quality := ""


static func texture_dir() -> String:
	return "res://assets/weapons/textures_hq/" if Graphics.high_detail() else "res://assets/weapons/textures/"


## The shared material for finish `name` (the "metal" finish if unknown).
static func get_material(name: String) -> ShaderMaterial:
	if not FINISHES.has(name):
		name = "metal"
	if _mats.has(name):
		return _mats[name]
	var m := ShaderMaterial.new()
	m.resource_name = "weapon_" + name
	m.shader = SHADER
	var f: Array = FINISHES[name]
	m.set_shader_parameter("albedo", f[0])
	m.set_shader_parameter("metallic", f[1])
	m.set_shader_parameter("roughness", f[2])
	m.set_shader_parameter("wear_albedo", f[3])
	m.set_shader_parameter("wear_metallic", f[4])
	m.set_shader_parameter("wear_roughness", f[5])
	m.set_meta("wear", float(f[6]))
	m.set_shader_parameter("grain_amount", f[7])
	if CAMO.has(name):
		var c: Array = CAMO[name]
		m.set_shader_parameter("camo_amount", 1.0)
		m.set_shader_parameter("camo_b", c[0])
		m.set_shader_parameter("camo_c", c[1])
		m.set_shader_parameter("camo_scale", float(c[2]))
	_mats[name] = m
	_apply(m)
	return m


## Applies the current graphics quality to every weapon material (main.gd's
## apply_graphics calls it).
static func apply_quality() -> void:
	for m in _mats.values():
		_apply(m)


static func _apply(m: ShaderMaterial) -> void:
	var q := Graphics.quality()
	var low := q == "low"
	m.set_shader_parameter("detail", 0.0 if low else 1.0)
	var wear := float(m.get_meta("wear", 0.0))
	m.set_shader_parameter("wear_amount", wear * (0.8 if q == "medium" else 1.0))
	m.set_shader_parameter("scratch_normal_strength", 0.3 if q in ["high", "ultra"] else 0.2)
	if low:
		return
	var dir := texture_dir()
	m.set_shader_parameter("scratch_packed", _tex(dir + "scratched_paint_packed.jpg"))
	m.set_shader_parameter("grain", _grain())


static var _textures := {}

static func _tex(path: String) -> Texture2D:
	if not _textures.has(path):
		_textures[path] = load(path) if ResourceLoader.exists(path) else null
	return _textures[path]


## A fine stipple for polymer (generated: no download).
static var _grain_tex: Texture2D

static func _grain() -> Texture2D:
	if _grain_tex != null:
		return _grain_tex
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_CELLULAR
	noise.frequency = 0.08
	noise.seed = 7
	var img := noise.get_seamless_image(128, 128)
	img.generate_mipmaps()
	_grain_tex = ImageTexture.create_from_image(img)
	return _grain_tex
