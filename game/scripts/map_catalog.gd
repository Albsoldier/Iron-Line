## Every battle map (Phase 13): its id, name, description, the players it suits, its
## preview image and the script that builds it. The single-player setup, the LAN
## lobby (which validates the host's choice against this list), the results and the
## profile's history all read it.
##   const MapCatalog := preload("res://scripts/map_catalog.gd")
extends RefCounted

const ORDER := ["compound", "industrial", "woodland"]
const MAPS := {
	"compound": {
		"name": "Compound",
		"description": "A walled desert yard: a roofless central building, containers, sandbags and two raised platforms. Short sightlines, fast fights.",
		"players": "2 to 12 (best 6 to 10)",
		"size": "60 x 60 m",
		"script": "res://scripts/arena_level.gd",
		"preview": "res://textures/maps/compound.jpg",
		"weather": "clear",
	},
	"industrial": {
		"name": "Industrial District",
		"description": "Two streets cross between brick warehouses and container yards. Long sightlines down the streets, close fights inside the warehouses, chimneys to steer by.",
		"players": "4 to 12 (best 8 to 12)",
		"size": "80 x 80 m",
		"script": "res://scripts/industrial_level.gd",
		"preview": "res://textures/maps/industrial.jpg",
		"weather": "overcast",
	},
	"woodland": {
		"name": "Woodland Outpost",
		"description": "A fenced outpost in a misty pine forest: an HQ, a barracks and two guard towers round a courtyard, storage sheds on the dirt roads, woods and boulders on the flanks.",
		"players": "4 to 12 (best 8 to 12)",
		"size": "80 x 80 m",
		"script": "res://scripts/woodland_level.gd",
		"preview": "res://textures/maps/woodland.jpg",
		"weather": "fog",
	},
}


static func has(id: String) -> bool:
	return MAPS.has(id)


## Phase 23: the map's default weather (weather.gd id), used when a match says "map".
static func weather_of(id: String) -> String:
	return String(MAPS.get(id, {}).get("weather", "clear"))


static func name_of(id: String) -> String:
	return String(MAPS.get(id, MAPS.compound).name)


static func info(id: String) -> Dictionary:
	return MAPS.get(id, MAPS.compound)


## A new level node for map `id` (the Compound for an unknown id).
static func make_level(id: String) -> Node3D:
	var path := String(info(id).script)
	return load(path).new()


## {id -> name}, in menu order.
static func names() -> Dictionary:
	var out := {}
	for id in ORDER:
		out[id] = MAPS[id].name
	return out


static func preview(id: String) -> Texture2D:
	var path := String(info(id).get("preview", ""))
	return load(path) if path != "" and ResourceLoader.exists(path) else null
