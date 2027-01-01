class_name WingRules
extends Resource
## Who may summon a wing in a faction, how many pilots they get and what those cost
## (LedWings). Scenario data (ScenarioFaction.wing_rules), so a mod or another game sets its
## own. Applied on every boot, never saved. A faction without any lends no wings; it isn't
## passed on to the factions below it.
##
## Owner's numbers, 2026-12-30 (documentation/wing_leaders.md).

## Rank, by name in the faction's ladder -> the most NPC pilots it gets. A rank above one of
## these that isn't here itself gets as many as the one below it.
@export var pilots: Dictionary[String, int] = {}
## Credits an NPC pilot costs for every LedWings.PAY_SECONDS.
@export var wage := 100
## The leader pays, from their own wallet; else the faction's treasury.
@export var leader_pays := false
## The most NPC pilots who fly a wing mission beside its leader, whatever the leader's rank
## (WingMissions); 0: the faction's players lead none.
@export var mission_pilots := 0
## Wings of the bases' air groups that are never lent: the cargo shuttles' pilots.
@export var kept_wings := PackedStringArray()


## How many pilots rank [param rank] of [param ladder] gets; 0: it may not summon a wing.
func pilots_for(rank: int, ladder: PackedStringArray) -> int:
	for i in range(mini(rank, ladder.size() - 1), -1, -1):
		if pilots.has(ladder[i]):
			return pilots[ladder[i]]
	return 0


## The lowest rank that may summon a wing, by name.
func first_rank(ladder: PackedStringArray) -> String:
	for title in ladder:
		if pilots.has(title):
			return title
	return ""


## What is wrong with them for a faction with [param ladder], in a scenario whose ships have
## the wings [param wings].
func problems(ladder: PackedStringArray, wings: PackedStringArray) -> PackedStringArray:
	var out := PackedStringArray()
	if pilots.is_empty():
		out.append("no rank gets a wing's pilots")
	for title in pilots:
		if title not in ladder:
			out.append("wing leaders' rank '%s' is not in its ladder" % title)
		if pilots[title] < 1:
			out.append("wing leaders' rank '%s' gets no pilots" % title)
	if mission_pilots < 0:
		out.append("a wing mission's pilots are below 0")
	if wage < 0:
		out.append("wing pilots' wage is below 0")
	for wing in kept_wings:
		if wing not in wings:
			out.append("kept wing '%s' is no ship's" % wing)
	return out
