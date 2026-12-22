## Audio buses and volumes (Phase 11, docs/PHASE_11_AUDIO_ATMOSPHERE.md). Static:
## `const Audio := preload("res://scripts/audio.gd")`.
##
##   Master  <- a hard limiter (no clipping, however many sounds play at once)
##     SFX       weapons, footsteps, impacts, explosions, being hurt
##       Indoor    reverb only (wet), fed by sounds inside the building (ambience.gd)
##     Ambience  wind, gusts, room tone, the generator's hum
##     UI        clicks, hit markers, match notifications
## There is no music in the game, so no Music bus.
extends RefCounted

const BUSES := ["SFX", "Ambience", "UI", "Indoor"]


static func ensure_buses() -> void:
	if AudioServer.get_bus_index("SFX") >= 0:
		return
	for name in BUSES:
		AudioServer.add_bus()
		var i := AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, name)
		AudioServer.set_bus_send(i, "SFX" if name == "Indoor" else "Master")
	var reverb := AudioEffectReverb.new()
	reverb.room_size = 0.35
	reverb.damping = 0.6
	reverb.spread = 0.7
	reverb.hipass = 0.15
	reverb.dry = 0.0
	reverb.wet = 0.5
	AudioServer.add_bus_effect(AudioServer.get_bus_index("Indoor"), reverb)
	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = -1.0
	limiter.pre_gain_db = 0.0
	AudioServer.add_bus_effect(0, limiter)


## Volumes are linear, 0 to 1. Muted silences everything, keeping the levels.
static func apply_volumes(master: float, sfx: float, ambience: float, ui: float, muted: bool) -> void:
	ensure_buses()
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(master, 0.0001)))
	AudioServer.set_bus_mute(0, muted or master <= 0.0001)
	for pair in [["SFX", sfx], ["Ambience", ambience], ["UI", ui]]:
		var i := AudioServer.get_bus_index(pair[0])
		AudioServer.set_bus_volume_db(i, linear_to_db(maxf(float(pair[1]), 0.0001)))
		AudioServer.set_bus_mute(i, float(pair[1]) <= 0.0001)
