class_name CommanderEscort
extends RefCounted
## Server: a station commander sending fighters with its cargo shuttles (escorts, step
## 4, #70; owner, 2026-12-23), without nodes of its own (CargoDesk calls this).
##
## Only while its side remembers hostiles on the run's way (ThreatMemory: here, where the
## shuttle goes, or in hyperspace between them),
## and as many as doctrine's escort_fighters at most. The station's patrols come first
## (CommanderReinforce.spare_pilots): with nobody free the shuttle goes alone, and is
## looked at again while it is outward bound.
##
## A wing that an NPC can lead goes instead of the pair (WingMissions.sends_wing; owner, 2027-01-01).
##
## A run gets one escort: it is marked "escorted", so those shot down are not replaced
## (owner), nor when it is saved and loaded in between.


## Sends an escort with each of [param station]'s shuttles that should have one and
## hasn't. The orders posted.
static func send(galaxy: Galaxy, station: Ship) -> Array[Objective]:
	var out: Array[Objective] = []
	var doctrine := station.faction.get_doctrine() if station.faction else null
	var system := System.find_for(station)
	if doctrine == null or doctrine.escort_fighters <= 0 or system == null:
		return out
	for run in CommanderCargo.runs_of(galaxy, station):
		var shuttle := _shuttle_of(galaxy, station, run)
		if shuttle == null or not is_threatened(galaxy, station.faction, system, run) \
				or galaxy.led_wings.missions.sends_wing(station, run):
			continue
		var pilots := EscortDuty.pilots_for(galaxy, station, doctrine.escort_fighters, false)
		if pilots.is_empty():
			break
		var order := EscortDuty.post(galaxy, run.issuer_id, station, shuttle, pilots)
		if order:
			galaxy.state.objectives.set_params(run.id, {"escorted": true})
			out.append(order)
	return out


## [param run]'s shuttle if it is to be escorted: out flying, not on its way back to
## [param station], and never escorted on this run. Else null.
static func _shuttle_of(galaxy: Galaxy, station: Ship, run: Objective) -> Ship:
	if run.params.get("escorted", false) or CargoRun.next_station(galaxy, run) == station:
		return null
	var craft_id := int(run.params.craft_id)
	var shuttle := CrewOrders.ship_by_id(galaxy, run.params.system, craft_id) if craft_id else null
	return shuttle if shuttle and EscortDuty.order_for(galaxy, craft_id) == null \
			and shuttle.rides.entry == null else null


## Whether [param side] remembers hostiles in [param here], or in the system of the station
## [param run]'s shuttle goes to next.
static func is_threatened(galaxy: Galaxy, side: Faction, here: System, run: Objective) -> bool:
	var bound_for := CargoRun.next_station(galaxy, run)
	var there := System.find_for(bound_for) if bound_for else null
	for system: System in [here, there]:
		if system and not ThreatMemory.threats_in(side, String(system.name)).is_empty():
			return true
	# Between two systems the way is through hyperspace (owner, 2026-12-24).
	return there != null and there != here and ThreatMemory.in_hyperspace(side)
