class_name CargoRun
extends RefCounted
## Server: a station's own shuttle carrying goods between two stations (NPC
## freighters, #63; owner 2026-12-21: commanders send the station's own ships).
## Functions only: the crew tree's and the cargo tree's tasks (ai/tasks/cargo/)
## call these.
##
## A CARGO_RUN order is assigned to one pilot of the station (its home), and
## goes from one station to another, one of them home: from home, goods it has
## to spare are sold; to home, goods it lacks are fetched. Its step says what
## it does at the next dock: BUY (at `from`), SELL (at `to`), HOME. Each step is
## done aboard, once docked, on the shuttle's record in the hangar there, as a
## player trades from aboard (StoredHold). Trade and step change in one call, so
## a save has both or neither, and a run goes on after a reload from the order alone.
##
## Money: home's operating fund pays and earns, never the pilot's wallet. At
## home the goods are its own: they only change holds.
##
## Whatever stops a run (turn_back) sends the shuttle home, where unsold goods
## go back in store. Home itself gone: it docks at the run's other station and
## the goods stay in the shuttle. The shuttle lost: the order is over (lost).
##
## Kept apart from TRADE, a goods contract nobody claims, open to any trader
## (ObjectiveBoard.post_delivery). A run may well fill one: the fund is paid.

enum Step { BUY, SELL, HOME }

## How long a shuttle waits near a station that has no room or bay for it
## before it gives up and goes home (10 min; placeholder). For home it waits on.
const PATIENCE_TICKS := 36000
## How near the way in to its station's bay (m) a shuttle asks for a bay: a trade station has just one,
## held for it from then on, and it takes a minute or two to line up and go in.
const NEAR := 3000.0
## How far from the middle of the bay it left (m) a shuttle, 50 m long, may turn.
const LEFT_BAY := 150.0


# Giving a run ------------------------------------------------------------------

## Gives [param pilot] a run for station [param home]: [param units] of
## [param good_id] from station [param from] to [param to]. [param limits] (credits a unit,
## 0 or left out: any price): "buy_limit", the most to pay, and "sell_floor",
## the least to take; units past them are left where they are. Null when refused (refusal).
static func assign(galaxy: Galaxy, issuer_id: int, home: Ship, pilot: Character, from: Ship, to: Ship,
		good_id: StringName, units: int, limits := {}) -> Objective:
	if refusal(galaxy, home, pilot, from, to, good_id, units):
		return null
	return galaxy.state.objectives.assign(Objective.Type.CARGO_RUN, issuer_id, pilot.pilot_id, home.faction_id, {
		"anchor_ship_id": home.ship_id,
		"system": String(System.find_for(home).name),
		"from_id": from.ship_id,
		"to_id": to.ship_id,
		"good": good_id,
		"units": units,
		"buy_limit": int(limits.get("buy_limit", 0)),
		"sell_floor": int(limits.get("sell_floor", 0)),
		"step": Step.BUY,
		"craft_id": 0,  # The shuttle's ship ID, once picked, and its content ID.
		"craft_type": "",
		"due": int(limits.get("due", 0)),  # What it expects to pay or be paid (CommanderCargo).
		"sold": 0,  # Units brought to `to`, and the fund's credits so far.
		"spent": 0,
		"earned": 0,
	}, "Carry %d %s from %s to %s" % [units, good_id, from.name, to.name])


## Why [param pilot] can't be given that run (assign), or "".
static func refusal(galaxy: Galaxy, home: Ship, pilot: Character, from: Ship, to: Ship, good_id: StringName,
		units: int) -> String:
	if home == null or from == null or to == null or from == to:
		return "needs two stations"
	if home != from and home != to:
		return "a run starts or ends at home"
	var system := System.find_for(home)
	if system == null or System.find_for(from) != system or System.find_for(to) != system:
		return "not in one system"
	if units < 1:
		return "nothing to carry"
	for station: Ship in [from, to]:
		var market := station.get_component(Market) as Market
		if market == null or not market.trades(good_id):
			return "%s doesn't trade %s" % [station.name, good_id]
		if Hostility.hostile(home.faction, station.faction):
			return "%s is hostile" % station.name
	if pilot == null or pilot.is_player() or pilot.current_ship != home or pilot.wing_carrier_id != home.ship_id:
		return "no pilot of the station's own aboard"
	if _is_busy(pilot, galaxy):
		return "%s has orders" % pilot.name
	return "" if room_for(galaxy, home, pilot, good_id) > 0 else "no shuttle free"


## The units of [param good_id] that fit in the shuttle [param pilot] would take
## from [param home] (_pick_craft); 0 when none is free.
static func room_for(galaxy: Galaxy, home: Ship, pilot: Character, good_id: StringName) -> int:
	var record := _pick_craft(galaxy, home, pilot, good_id, true)
	if record == null:
		return 0
	var cargo := StoredHold.hold_of(record)
	var room := cargo.units_that_fit(good_id)
	cargo.free()
	return room


## Of [param station]'s own ships of type [param content_id], how many are away on
## a run: not in its hangars, but it keeps them (ShipSales).
static func away_from(station: Ship, content_id: StringName) -> int:
	var out := 0
	for o in station.galaxy.state.objectives.all():
		if o.type == Objective.Type.CARGO_RUN and o.params.anchor_ship_id == station.ship_id \
				and StringName(o.params.get("craft_type", "")) == content_id and craft_in(station, o) == null:
			out += 1
	return out


## A pilot of [param home]'s air group aboard it with no orders, its own
## faction's before others (Earthforce's fly its patrols); null when none.
static func free_pilot(galaxy: Galaxy, home: Ship) -> Character:
	var best: Character = null
	for c in home.get_crew():
		if c.is_player() or c.is_queued_for_deletion() or c.wing_carrier_id != home.ship_id or _is_busy(c, galaxy):
			continue
		if c.faction_id == home.faction_id:
			return c
		best = best if best else c
	return best


static func _is_busy(pilot: Character, galaxy: Galaxy) -> bool:
	var board := galaxy.state.objectives
	return not (board.claimed_by(pilot.pilot_id).is_empty() and board.assigned_to(pilot.pilot_id).is_empty())


# Where it is going ---------------------------------------------------------------

## The run [param character] holds, or null.
static func held_by(character: Character, galaxy: Galaxy) -> Objective:
	var held := CrewOrders.held_claim(character, galaxy)
	return held if held and held.type == Objective.Type.CARGO_RUN else null


## Where [param run]'s shuttle docks next: the station of its step. HOME with
## home gone is the run's other station, unless hostile. Null when that is gone.
static func destination(galaxy: Galaxy, run: Objective) -> Ship:
	match int(run.params.step):
		Step.BUY:
			return _station(galaxy, run, "from_id")
		Step.SELL:
			return _station(galaxy, run, "to_id")
	var home := _station(galaxy, run, "anchor_ship_id")
	if home:
		return home
	var side := galaxy.factions.get_by_id(run.faction_id)
	for key: String in ["from_id", "to_id"]:
		var station := _station(galaxy, run, key)
		if station and not Hostility.hostile(side, station.faction):
			return station
	return null


## Why [param ship] can't go on with [param run]'s step, or "": its station (or
## home, whose run it is) is gone, or will not have it. Room is no reason here:
## it may come free (PATIENCE_TICKS). Never for HOME: there is nowhere better.
static func trouble(ship: Ship, run: Objective, galaxy: Galaxy) -> String:
	if int(run.params.step) == Step.HOME:
		return ""
	if ship.is_spawning or ship.is_queued_for_deletion():
		return ""  # Just launched, or just docked: nothing would take it now.
	if _station(galaxy, run, "anchor_ship_id") == null:
		return "its home is gone"
	var station := destination(galaxy, run)
	if station == null:
		return "its station is gone"
	var why := DockingPolicy.request_refusal(station, ship)
	return "" if why == ShipStorage.refusal(station, ship) else why


## [param run] can't go on: home, with whatever is aboard.
static func turn_back(galaxy: Galaxy, run: Objective, why: String) -> void:
	Log.log([run, " turns back: ", why], Log.MessageType.INFO)
	galaxy.state.objectives.set_params(run.id, {"step": Step.HOME})


## [param run]'s shuttle is out with nowhere left to dock: the run is over, its
## goods still aboard.
static func strand(galaxy: Galaxy, run: Objective) -> void:
	_end(galaxy, run, false, "nowhere to go")


## Whether [param ship] is near enough to [param station] to ask for a bay:
## NEAR its bay's approach point, not its middle, which at Babylon 5 is 4.5 km further.
static func is_near(ship: Ship, station: Ship) -> bool:
	var way := AiPilot.approach_to(station, ship.global_position)
	var at := way[0] if way else station.global_position
	return ship.global_position.distance_to(at) <= NEAR


## Whether [param ship] should ask [param station] for a bay: near, and there is
## room for it. Without room it waits outside: in the bay, it would keep in the
## launches that make room.
static func may_ask(ship: Ship, station: Ship) -> bool:
	return is_near(ship, station) and ShipStorage.refusal(station, ship) == ""


## The bay [param ship] is still in, or not yet LEFT_BAY clear of, but one of
## [param bound_for]'s, where it goes in: {"station", "bay"}, or empty. Told from
## where it is, so a reload in the middle of a launch makes no difference.
static func bay_around(ship: Ship, bound_for: Ship) -> Dictionary:
	var system := System.find_for(ship)
	for station in system.get_ships() if system else ([] as Array[Ship]):
		if station == bound_for or not station.accepts_docking or not (station.is_station or station.is_capital) \
				or ship == station:
			continue
		for bay in station.deck.lanes():
			for middle in AiPilot.boxes_of(bay):
				if middle.distance_to(ship.global_position) < LEFT_BAY:
					return {"station": station, "bay": bay}
	return {}


## [param pilot_id]'s ship, or the one they were aboard, is destroyed: their run is
## over, and its goods went with the shuttle (CargoDump leaves some behind).
static func lost(galaxy: Galaxy, pilot_id: int) -> void:
	for o in galaxy.state.objectives.assigned_to(pilot_id):
		if o.type == Objective.Type.CARGO_RUN:
			_end(galaxy, o, false, "its shuttle is lost")


# Aboard a station -------------------------------------------------------------------

## [param character], aboard a station with [param run], does what its step
## asks there. False when that is elsewhere: it launches (CrewOrders.launch_for_orders).
static func work_aboard(character: Character, galaxy: Galaxy, run: Objective) -> bool:
	var at := character.current_ship
	if not _work(character, galaxy, run):
		return false
	at.deck.cancel_launch(character)  # It may have been waiting to go where it no longer does.
	return true


static func _work(character: Character, galaxy: Galaxy, run: Objective) -> bool:
	var at := character.current_ship
	if at == null or run == null:
		return false
	var home := _station(galaxy, run, "anchor_ship_id")
	if home == null and int(run.params.step) != Step.HOME:
		turn_back(galaxy, run, "its home is gone")
	var record := craft_in(at, run)
	if record == null and at == home and int(run.params.step) == Step.BUY:
		record = _pick_craft(galaxy, home, character, run.params.good)  # None yet, or taken before it was loaded.
		if record:
			if record.object_id == 0:
				record.object_id = galaxy.ids.next_ship()
			galaxy.state.objectives.set_params(run.id, {"craft_id": record.object_id,
					"craft_type": String(record.content_id)})
	if record == null:
		_end(galaxy, run, false, "no shuttle at " + at.name)
		_bring_home(character, home)
		return true
	var next := destination(galaxy, run)
	if next == null:
		if int(run.params.step) == Step.HOME:
			_end(galaxy, run, false, "nowhere to go")
		else:
			turn_back(galaxy, run, "its station is gone")
		return true
	if next != at:
		return false
	match int(run.params.step):
		Step.BUY:
			_buy(galaxy, run, home, at, record)
		Step.SELL:
			_sell(galaxy, run, home, at, record)
		Step.HOME:
			if at == home:
				_market(home).move_own(record, run.params.good, _units_in(record, run), true)
			_end(galaxy, run, int(run.params.sold) > 0, "")
	return true


## Server: [param character], left without a shuttle at another station, is back
## aboard [param home]: a passenger on some flight nobody sees, or they could never
## fly again. They stay where they are when home is gone or full.
static func _bring_home(character: Character, home: Ship) -> void:
	var at := character.current_ship
	if home == null or at == home or not home.has_crew_room():
		return
	Log.log([character.name, " goes home from ", at.name, " as a passenger"], Log.MessageType.INFO)
	home.spawn_crew(character.serialize())
	at.get_node("Crew").remove_passenger(character)
	character.queue_free()


## [param run]'s shuttle in one of [param station]'s hangars, or null.
static func craft_in(station: Ship, run: Objective) -> ObjectRecord:
	var id := int(run.params.craft_id)
	if id == 0:
		return null
	for hangar in ShipStorage.all_of(station):
		for record in hangar.stored():
			if record.object_id == id:
				return record
	return null


static func _buy(galaxy: Galaxy, run: Objective, home: Ship, at: Ship, record: ObjectRecord) -> void:
	var good: StringName = run.params.good
	var market := _market(at)
	var want := maxi(int(run.params.units) - _units_in(record, run), 0)  # Some may be left from an earlier run.
	var spent := 0
	if at == home:
		market.move_own(record, good, want, false)
	else:
		var count := market.count_to_buy(record, good, want, int(run.params.buy_limit), _market(home).fund().balance)
		var price := market.quote_buy(good, count)
		if count > 0 and market.trade_for(home, record, good, count, false) == "":
			spent = price
	var loaded := _units_in(record, run)
	if loaded == 0:
		turn_back(galaxy, run, "nothing to load at " + at.name)
		return
	Log.log([run, ": ", loaded, " ", good, " aboard at ", at.name, ", ", spent, " credits"], Log.MessageType.INFO)
	galaxy.state.objectives.set_params(run.id, {"step": Step.SELL, "spent": int(run.params.spent) + spent})


static func _sell(galaxy: Galaxy, run: Objective, home: Ship, at: Ship, record: ObjectRecord) -> void:
	var good: StringName = run.params.good
	var market := _market(at)
	var sold := 0
	var earned := 0
	if at == home:
		sold = market.move_own(record, good, _units_in(record, run), true, true)
	else:
		var count := market.count_to_sell(record, good, int(run.params.sell_floor))
		var price := market.quote_sell(good, count)
		if count > 0 and market.trade_for(home, record, good, count, true) == "":
			sold = count
			earned = price
	Log.log([run, ": ", sold, " ", good, " delivered at ", at.name, ", ", earned, " credits, ",
			_units_in(record, run), " left aboard"], Log.MessageType.INFO)
	galaxy.state.objectives.set_params(run.id, {"step": Step.HOME, "sold": sold, "earned": earned})


static func _end(galaxy: Galaxy, run: Objective, done: bool, why: String) -> void:
	Log.log([run, " is over: ", "done" if done else why if why else "nothing was sold", " (", run.description, ": ",
			run.params.sold, " delivered, ", run.params.spent, " spent, ", run.params.earned, " earned)"],
			Log.MessageType.INFO)
	if done:
		galaxy.state.objectives.complete(run.id)
	else:
		galaxy.state.objectives.cancel(run.id)


## The stored ship of [param home]'s own that [param pilot] takes for a run:
## the one with the most room for [param good_id], the oldest on a tie; null for
## none. Never a visitor's or a private one, nor one another run has. With
## [param spare], for a new order: also null when other pilots with orders, who
## haven't taken theirs yet, need every one there is.
static func _pick_craft(galaxy: Galaxy, home: Ship, pilot: Character, good_id: StringName,
		spare := false) -> ObjectRecord:
	var taken := {}
	var waiting := 0
	var free := 0
	for o in galaxy.state.objectives.all():
		if o.type == Objective.Type.CARGO_RUN:
			taken[int(o.params.craft_id)] = true
			if o.params.anchor_ship_id == home.ship_id and int(o.params.craft_id) == 0 \
					and o.assignee_id != pilot.pilot_id:
				waiting += 1
	var best: ObjectRecord = null
	var best_room := 0
	for hangar in ShipStorage.all_of(home):
		for record in hangar.stored():
			var owner := hangar.ownership_of(record)
			if owner.is_private() or owner.home_id != home.ship_id or StoredHold.capacity_of(record) < StoredHold.MIN_LISTED_M3 \
					or (record.object_id != 0 and taken.has(record.object_id)) \
					or ShipLaunch.craft_refusal(hangar, record, pilot) != "":
				continue
			var cargo := StoredHold.hold_of(record)
			var room := cargo.units_that_fit(good_id)
			cargo.free()
			free += 1
			if room > best_room:
				best = record
				best_room = room
	return null if spare and free <= waiting else best


static func _units_in(record: ObjectRecord, run: Objective) -> int:
	return record.cargo.units.get(run.params.good, 0) if record.cargo else 0


static func _market(station: Ship) -> Market:
	return station.get_component(Market) as Market


static func _station(galaxy: Galaxy, run: Objective, key: String) -> Ship:
	return CrewOrders.ship_by_id(galaxy, run.params.system, int(run.params[key]))
