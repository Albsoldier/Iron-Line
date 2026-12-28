## Adaptive bot difficulty (Phase 24): single player only, off by default. Between
## matches (never during one) it nudges the bots' skill a little towards how the
## player is doing: up after a clear win, down after a clear loss, within a range
## round the difficulty the player chose (one or two levels either way). It changes
## only the bots' skill (bot_skill.gd blended); never the player's statistics, XP
## (always for the chosen difficulty), the match rules, or anything in a LAN match.
##
## Its state is kept in the settings file (settings.gd, section [bots]): an older
## version of the game ignores it.
## Static: const Adaptive := preload("res://scripts/adaptive_difficulty.gd")
extends RefCounted

const BotSkill := preload("res://scripts/bot_skill.gd")

## 0: off; 1 or 2: how many levels either side of the chosen difficulty it may go.
const RANGES := [0, 1, 2]
const RANGE_LABELS := {0: "Off", 1: "±1 level", 2: "±2 levels"}
## The steps it takes after one match (in levels).
const STEP_CLEAR := 0.25
const STEP_SMALL := 0.1


## Where the bots' skill sits for a match at `base` (a difficulty id), as a level
## position 0..4 (bot_skill.gd blended), or -1 when adaptive difficulty is off.
static func skill_at(settings_script, base: String) -> float:
	var r := int(settings_script.adaptive_range)
	if r <= 0:
		return -1.0
	if String(settings_script.adaptive_base) != BotSkill.normalize(base):
		return float(BotSkill.index(base))  # (a new difficulty chosen: start from it)
	return clampf(float(settings_script.adaptive_at), _lo(base, r), _hi(base, r))


## After a single-player match the player played: the new position for the next one.
## `report`: {result: "win"/"draw"/"loss", kills, deaths}. Returns the change made.
static func after_match(settings_script, base: String, report: Dictionary) -> float:
	var r := int(settings_script.adaptive_range)
	if r <= 0:
		return 0.0
	var at := skill_at(settings_script, base)
	var kd := float(int(report.get("kills", 0))) / maxf(float(int(report.get("deaths", 0))), 1.0)
	var step := 0.0
	match String(report.get("result", "")):
		"win":
			step = STEP_CLEAR if kd >= 1.5 else STEP_SMALL
		"loss":
			step = -STEP_CLEAR if kd < 0.7 else -STEP_SMALL
		_:
			step = 0.0
	var next := clampf(at + step, _lo(base, r), _hi(base, r))
	settings_script.adaptive_base = BotSkill.normalize(base)
	settings_script.adaptive_at = next
	return next - at


## A short description for menus: "Hardened +0.25" style.
static func describe(at: float) -> String:
	if at < 0.0:
		return "Off"
	var lo := int(floor(at + 0.001))
	var frac := at - float(lo)
	var name := BotSkill.label(BotSkill.LEVELS[clampi(lo, 0, BotSkill.LEVELS.size() - 1)])
	return name if frac < 0.01 else "%s +%d%%" % [name, roundi(frac * 100.0)]


static func _lo(base: String, r: int) -> float:
	return maxf(float(BotSkill.index(base) - r), 0.0)


static func _hi(base: String, r: int) -> float:
	return minf(float(BotSkill.index(base) + r), float(BotSkill.LEVELS.size() - 1))
