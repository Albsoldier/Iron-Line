## Bot personalities (Phase 24): behaviour profiles over the same brain (bot_brain.gd).
## A personality never changes what a bot can do (its difficulty does: bot_skill.gd);
## it changes what it prefers: how readily it advances, takes cover, keeps with its
## squad, explores, and how long it keeps a sighting in mind.
##   aggression   0..1: closes in, presses after a sighting, holds on longer when hurt
##   caution      0..1: takes cover sooner, retreats sooner, waits longer in cover
##   cohesion     0..1: stays with its squad (follow distance, regrouping)
##   exploration  0..1: patrols farther, investigates more
##   awareness    x the noticing rate (still only what is in view)
##   memory       x how long it remembers a sighting
##   steadiness   0..1: fewer second thoughts (less random choices, longer dwell)
##   cover_health its health below which it looks for cover
##   retreat_health its health below which, outnumbered, it falls back to its squad
##   reposition   seconds fighting in one spot before it moves to another
##   follow       metres it keeps from its squad leader when following
##   objective    0..1: how strongly it sticks to the mode's objective
## Static: const Personality := preload("res://scripts/bot_personality.gd")
extends RefCounted

const IDS := ["standard", "aggressive", "defensive", "support", "scout", "veteran"]
const LABELS := {"standard": "Standard", "aggressive": "Aggressive", "defensive": "Defensive", "support": "Support",
		"scout": "Scout", "veteran": "Veteran"}
## "mixed": a varied team (mostly Standard); "standard": every bot Standard.
const VARIETY := ["mixed", "standard"]
const VARIETY_LABELS := {"mixed": "Mixed", "standard": "Standard only"}
## How often each personality comes up in a mixed team.
const WEIGHTS := {"standard": 4, "aggressive": 2, "defensive": 2, "support": 2, "scout": 1, "veteran": 1}

const PROFILES := {
	"standard": {"aggression": 0.5, "caution": 0.5, "cohesion": 0.55, "exploration": 0.5, "awareness": 1.0, "memory": 1.0,
			"steadiness": 0.5, "cover_health": 45, "retreat_health": 25, "reposition": 7.0, "follow": 6.0, "objective": 0.7},
	"aggressive": {"aggression": 0.85, "caution": 0.25, "cohesion": 0.35, "exploration": 0.6, "awareness": 1.0, "memory": 1.2,
			"steadiness": 0.45, "cover_health": 30, "retreat_health": 15, "reposition": 5.0, "follow": 7.5, "objective": 0.6},
	"defensive": {"aggression": 0.25, "caution": 0.8, "cohesion": 0.6, "exploration": 0.2, "awareness": 1.05, "memory": 1.0,
			"steadiness": 0.6, "cover_health": 60, "retreat_health": 35, "reposition": 9.0, "follow": 5.0, "objective": 0.8},
	"support": {"aggression": 0.45, "caution": 0.55, "cohesion": 0.9, "exploration": 0.3, "awareness": 1.0, "memory": 1.1,
			"steadiness": 0.55, "cover_health": 45, "retreat_health": 30, "reposition": 7.0, "follow": 4.5, "objective": 0.95},
	"scout": {"aggression": 0.55, "caution": 0.45, "cohesion": 0.25, "exploration": 0.95, "awareness": 1.2, "memory": 1.3,
			"steadiness": 0.45, "cover_health": 45, "retreat_health": 25, "reposition": 6.0, "follow": 9.0, "objective": 0.5},
	"veteran": {"aggression": 0.6, "caution": 0.6, "cohesion": 0.6, "exploration": 0.5, "awareness": 1.15, "memory": 1.4,
			"steadiness": 0.85, "cover_health": 45, "retreat_health": 25, "reposition": 6.0, "follow": 6.0, "objective": 0.75},
}


static func get_profile(id: String) -> Dictionary:
	return PROFILES.get(id, PROFILES.standard)


static func label(id: String) -> String:
	return String(LABELS.get(id, "Standard"))


## The personality for a bot: every bot Standard, or a seeded pick from the weights
## (the same match settings give the same team every time).
static func pick(variety: String, rng: RandomNumberGenerator) -> String:
	if variety != "mixed":
		return "standard"
	var total := 0
	for k in WEIGHTS:
		total += int(WEIGHTS[k])
	var r := rng.randi_range(1, total)
	for k in IDS:
		r -= int(WEIGHTS[k])
		if r <= 0:
			return k
	return "standard"
