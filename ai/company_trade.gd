class_name CompanyTrade
extends RefCounted
## Server: a trading company's NPCs, who live by buying and selling at whatever stations pay best
## (owner, 2026-12-25: Interplanetary Expeditions). Functions only, run for each zone once a
## minute on the economy tick.
##
## A company (Faction.is_company) has no station: its ships are kept at its base, another
## faction's (ScenarioFaction.based_at), and its pilots are aboard there in no wing, so nobody
## sends them on patrol. Each with nothing to do takes one of the company's ships where they are, on the run that earns
## most an hour from there: a CARGO_RUN with "company_id" (CargoRun), between any two stations
## of its side, or a neutral's it has seen. It ends where its hold is empty, and the next starts there.
##
## - Money: the company's treasury pays and is paid, at its base too.
## - Pilots waiting at the same time share its money (_share).
## - It leaves nothing for others (owner: whatever pays best), unlike a station's own runs
##   (CommanderCargo.leave_room). What is on the way counts as gone and arrived, as there.
## - A ship lost is bought again from the treasury (HangarUpkeep), and a new pilot
##   hired for it: NPCs lost away from home stay dead. Never more than Faction.fleet_size.
## - Its players fly its ships too (AccessRules: members only), with their own money. A pilot
##   left without one goes to where one stands, as a passenger nobody sees.


static func run_zone(galaxy: Galaxy, zone: Node) -> void:
	var system := zone as System
	if system == null:
		return
	for company in galaxy.factions.all():
		if not company.is_company():
			continue
		var base := _ship(galaxy, company.base_id)
		if base == null:
			continue  # Its pilots stay where they are.
		if System.find_for(base) == system:
			_hire(galaxy, company, base)
		for station in system.get_ships():
			if not station.is_station or station.is_queued_for_deletion():
				continue
			for pilot in _idle(galaxy, company, station):
				_send(galaxy, company, base, pilot)


## [param pilot], with nothing to do, takes a ship of the company's here on the best run there is.
## The order, or null.
static func _send(galaxy: Galaxy, company: Faction, base: Ship, pilot: Character) -> Objective:
	var at := pilot.current_ship
	var ships := _free_ships(galaxy, company, at)
	if ships.is_empty():
		_ride(galaxy, company, pilot)
		return null
	var views := _views(galaxy, company, base, at)
	var best := _best_sale(galaxy, company, at, ships[0], views)
	if best.is_empty():
		best = best_run(galaxy, company, at, ships[0], views)
	if best.is_empty():
		return null
	CargoPayers.clear_for(at, ships[0], pilot)  # What a player left aboard is not the company's to sell.
	Log.log([company.resource_name, " sends ", pilot.name, " from ", at.name, ": ", best.units, " ", best.good, ", ",
			best.from.name, " to ", best.to.name, ", worth ", best.profit, " credits"], Log.MessageType.INFO)
	return CargoRun.assign_company(galaxy, company, base, pilot, ships[0], best.from, best.to, best.good, best.units,
			best.limits)


## The run that earns [param company] most an hour, for its ship [param craft] kept at [param at], counting
## the way to where it loads: {"from", "to", "good", "units", "profit", "limits"}, or empty.
## [param views]: _views.
static func best_run(galaxy: Galaxy, company: Faction, at: Ship, craft: ObjectRecord, views: Dictionary) -> Dictionary:
	var purse := float(_share(galaxy, company))
	var cargo := CargoPayers.cleared_hold(at, craft)
	var best := {}
	var best_rate := 0.0
	for from: Ship in views:
		for to: Ship in views:
			if from == to:
				continue
			var seconds := _seconds(galaxy, at, from) + _seconds(galaxy, from, to)
			if seconds > CommanderCargo.MAX_TRIP:
				continue
			for good: StringName in views[from].goods:
				if not views[to].goods.has(good):
					continue
				var room := cargo.units_that_fit(good)
				var plan := CommanderCargo._plan(views[from], views[to], good, room, views[to].fund, true, purse)
				var rate: float = plan.profit / (seconds / 3600.0)
				if plan.profit >= CommanderCargo.MIN_PROFIT and rate > best_rate:
					best_rate = rate
					best = {"from": from, "to": to, "good": good, "units": plan.units, "profit": plan.profit,
							"limits": plan.limits}
					best.limits["cost"] = plan.cost
	cargo.free()
	return best


## The stations [param company] may trade with from [param at] and still get to [param base]: station -> what its
## market is taken to be (CommanderCargo._view).
static func _views(galaxy: Galaxy, company: Faction, base: Ship, at: Ship) -> Dictionary:
	var due := CommanderCargo._on_the_way(galaxy, company)
	var views := {}
	for system in galaxy.zones.systems():
		for ship in system.get_ships():
			if ship.is_station and not ship.is_queued_for_deletion() and ship.get_component(Market) != null \
					and not Hostility.attacks(ship.faction, company, ship) \
					and _seconds(galaxy, at, ship) + _seconds(galaxy, ship, base) <= CommanderCargo.MAX_TRIP:
				views[ship] = CommanderCargo._view(company, ship, due)
	return views


## Goods still aboard [param craft] (a run cut short, or a station that couldn't take them all) are sold
## first, or they would fill its hold for good: a run as best_run gives, already loaded; or empty.
static func _best_sale(galaxy: Galaxy, company: Faction, at: Ship, craft: ObjectRecord, views: Dictionary) -> Dictionary:
	var best := {}
	var best_rate := 0.0
	var aboard: Dictionary = craft.cargo.units if craft.cargo else {}
	for to: Ship in views:
		for good: StringName in aboard:
			if not views[to].goods.has(good):
				continue
			var there: Dictionary = views[to].goods[good]
			var units := mini(craft.cargo.units_for(good, CargoLot.of(CargoLot.Payer.FACTION, company.faction_id)), there.buys)
			if units < 1:
				continue
			var kind := Content.registry.good(good)
			var worth := func(k: int) -> int: return kind.price_at(there.stock + k, there.target)
			var total := minf(CommanderCargo._sum(worth, units, there.target - there.stock), views[to].fund)
			var rate := total / maxf(_seconds(galaxy, at, to), CommanderCargo.DOCKING_TIME)
			if total >= CommanderCargo.MIN_PROFIT and rate > best_rate:
				best_rate = rate
				best = {"from": at, "to": to, "good": good, "units": units, "profit": roundi(total),
						"limits": {"due": roundi(total), "step": CargoRun.Step.SELL}}
	return best


## How long from [param from] until docked at [param to] (s): nothing where it stands already,
## INF with no way.
static func _seconds(galaxy: Galaxy, from: Ship, to: Ship) -> float:
	return 0.0 if from == to else CommanderCargo.DOCKING_TIME / 2.0 + NpcTravel.seconds_between(galaxy, from, to)


## What one more run may cost: the treasury, less what is promised, shared among the pilots with nothing
## to do, or the first to go would take it all and the others wait for it to come back.
static func _share(galaxy: Galaxy, company: Faction) -> int:
	var waiting := 0
	for system in galaxy.zones.systems():
		for ship in system.get_ships():
			if ship.is_station and not ship.is_queued_for_deletion():
				waiting += _idle(galaxy, company, ship).size()
	return (galaxy.state.economy.treasury(company).balance - _promised(galaxy, company)) / maxi(waiting, 1)


## What the company's runs still have to pay for their goods.
static func _promised(galaxy: Galaxy, company: Faction) -> int:
	var out := 0
	for o in galaxy.state.objectives.all():
		if o.type == Objective.Type.CARGO_RUN and int(o.params.get("company_id", 0)) == company.faction_id \
				and int(o.params.step) == CargoRun.Step.BUY:
			out += int(o.params.get("cost", 0))
	return out


## [param company]'s NPCs aboard [param station] with no orders.
static func _idle(galaxy: Galaxy, company: Faction, station: Ship) -> Array[Character]:
	return _pilots(company, station).filter(func(c: Character) -> bool: return not CargoRun._is_busy(c, galaxy))


static func _pilots(company: Faction, ship: Ship) -> Array[Character]:
	var out: Array[Character] = []
	for c in ship.get_crew():
		if not c.is_player() and not c.is_queued_for_deletion() and c.faction_id == company.faction_id:
			out.append(c)
	return out


## [param company]'s cargo ships kept at [param station] that no run has.
static func _free_ships(galaxy: Galaxy, company: Faction, station: Ship) -> Array[ObjectRecord]:
	var taken := {}
	for o in galaxy.state.objectives.all():
		if o.type == Objective.Type.CARGO_RUN and int(o.params.craft_id) != 0:
			taken[int(o.params.craft_id)] = true
	var out: Array[ObjectRecord] = []
	for hangar in ShipStorage.all_of(station):
		for record in hangar.stored():
			var owner := hangar.ownership_of(record)
			if not owner.is_private() and owner.owner_faction_id == company.faction_id \
					and owner.assigned_pilot_id == 0 and not taken.has(record.object_id) \
					and StoredHold.capacity_of(record) >= StoredHold.MIN_LISTED_M3:
				out.append(record)
	return out


## [param pilot], with no ship of the company's here, goes to a station with more of them than pilots
## for them (a player left it there), if there is one.
static func _ride(galaxy: Galaxy, company: Faction, pilot: Character) -> void:
	for system in galaxy.zones.systems():
		for station in system.get_ships():
			if station == pilot.current_ship or not station.is_station or station.is_queued_for_deletion() \
					or _free_ships(galaxy, company, station).size() <= _idle(galaxy, company, station).size():
				continue
			CargoRun._bring_home(pilot, station)
			return


## A new pilot aboard [param base] for a ship there nobody is left to fly.
static func _hire(galaxy: Galaxy, company: Faction, base: Ship) -> void:
	if not base.has_crew_room() \
			or _free_ships(galaxy, company, base).size() <= _idle(galaxy, company, base).size():
		return
	var living := 0
	for system in galaxy.zones.systems():
		for ship in system.get_ships():
			if not ship.is_queued_for_deletion():
				living += _pilots(company, ship).size()
	if living >= company.fleet_size:
		return
	var id := galaxy.ids.next_pilot()
	var hired := base.spawn_crew(Character.pilot_data("%s Pilot %d" % [company.resource_name, id], company.faction_id, 0, id))
	if hired:
		Log.log([company.resource_name, " hires ", hired.name, " at ", base.name], Log.MessageType.INFO)


static func _ship(galaxy: Galaxy, ship_id: int) -> Ship:
	for system in galaxy.zones.systems():
		for ship in system.get_ships():
			if ship.ship_id == ship_id and not ship.is_queued_for_deletion():
				return ship
	return null
