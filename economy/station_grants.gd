class_name StationGrants
extends RefCounted
## Server: money a faction puts in a station's operating fund every HOURS of game
## time (#73; owner, 2026-12-24: the Earth Alliance keeps Io's station able to buy
## whatever traders bring). It comes out of the faction's treasury, as much as that
## holds: no new money. Who pays and how much: Market.grant_from, grant_credits, from
## the scenario (ScenarioShip) on every boot.
##
## Counted on the world's game time, which a save carries on, so it has no state.
## Run for each zone once a minute (EconomyTick.zone_ticked).

const HOURS := 4.0

var _galaxy: Galaxy


func _init(galaxy: Galaxy) -> void:
	_galaxy = galaxy


## Server: [param seconds] of game time passed in [param zone] (a System).
func run_zone(zone: Node, seconds: float) -> void:
	var system := zone as System
	if system == null or not _galaxy.economy_tick.hours_passed(HOURS, seconds):
		return
	var economy := _galaxy.state.economy
	for ship in system.get_ships():
		var market := ship.get_component(Market) as Market if not ship.is_queued_for_deletion() else null
		if market == null or market.grant_credits <= 0:
			continue
		var giver := _galaxy.factions.find_by_name(market.grant_from)
		if giver == null:
			continue
		var treasury := economy.treasury(giver)
		economy.ledger.transfer(treasury, market.fund(), mini(market.grant_credits, treasury.balance),
				"grant to %s" % ship.name)
