class_name MeritRules
extends Resource
## What a faction's players earn merit for, and the ranks it brings (Merit). Scenario data
## (ScenarioFaction.merit), so a mod or another game sets its own. Applied on every boot,
## never saved. A faction without any gives its players no merit and no promotions; it isn't
## passed on to the factions below it.
##
## Owner's numbers, 2026-12-30 (documentation/wing_leaders.md).

## Rank, by name in the faction's ladder -> the merit it takes, rising with the ladder. A
## rank not here is never earned (the Raiders' Captain).
@export var ranks: Dictionary[String, int] = {}
## The first rank that earns the smaller sums below; empty: none does.
@export var senior_rank := ""

## Each waypoint of a patrol (PatrolShifts).
@export var waypoint := 2
@export var waypoint_senior := 1
## A whole circuit of the players' patrol in hyperspace.
@export var circuit := 10
@export var circuit_senior := 5
## A hostile destroyed, split by damage done (KillPay): a fighter or shuttle; a capital ship or station.
@export var small_craft := 10
@export var capital := 100
## A minute beside a cargo ship of their side, once it docks (EscortPay).
@export var guard_minute := 1
## A wing mission completed (WingMissions), and on top what its leaders share.
@export var mission := 20
@export var mission_leader := 10
## For every 100 credits stolen cargo fetches at their own side's carrier or station
## (Market); 0: none.
@export var stolen_per_100_cr := 0

## The faction's bases post a patrol in hyperspace for players of this rank and up
## (HyperspacePatrol); empty: none.
@export var hyperspace_patrol_rank := ""


## Whether rank [param rank] of [param ladder] earns the smaller sums.
func is_senior(rank: int, ladder: PackedStringArray) -> bool:
	return senior_rank != "" and rank >= ladder.find(senior_rank)


## The highest rank [param total] merit reaches, as an index into [param ladder]; -1: none.
func rank_for(total: int, ladder: PackedStringArray) -> int:
	var best := -1
	for title in ranks:
		if total >= ranks[title]:
			best = maxi(best, ladder.find(title))
	return best


## The next rank after [param rank] that merit brings, by name, or "" (none is left).
func next_after(rank: int, ladder: PackedStringArray) -> String:
	for i in range(rank + 1, ladder.size()):
		if ranks.has(ladder[i]):
			return ladder[i]
	return ""


## What is wrong with them for a faction with [param ladder] whose players start at [param start].
func problems(ladder: PackedStringArray, start: int) -> PackedStringArray:
	var out := PackedStringArray()
	for title: String in ranks.keys() + [senior_rank, hyperspace_patrol_rank]:
		if title and title not in ladder:
			out.append("merit rank '%s' is not in its ladder" % title)
	var before := 0
	for i in ladder.size():
		if not ranks.has(ladder[i]):
			continue
		if i <= start:
			out.append("merit rank '%s' is not above the starting rank" % ladder[i])
		if ranks[ladder[i]] <= before:
			out.append("merit rank '%s' takes no more than the one before it" % ladder[i])
		before = ranks[ladder[i]]
	for value: int in [waypoint, waypoint_senior, circuit, circuit_senior, small_craft, capital, guard_minute, mission,
			mission_leader, stolen_per_100_cr]:
		if value < 0:
			out.append("a merit value is below 0")
			break
	return out
