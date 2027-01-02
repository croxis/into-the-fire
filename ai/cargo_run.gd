class_name CargoRun
extends RefCounted
## Server: a station's own shuttle carrying goods between two stations (NPC
## freighters, #63; owner 2026-12-21: commanders send the station's own ships).
## Functions only: the tasks (ai/tasks/cargo/) of the trees work_cargo_run.tres, aboard a
## station, and cargo_run.tres, in flight, call these.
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
## The stations may be in different systems (slice 3): the cargo tree then runs
## the travel tree (NpcTravel) until the shuttle is in the next station's. With
## the way home gone too (a gate lost), find_way_home picks where it ends.
##
## A trading company's run (CompanyTrade; owner, 2026-12-25) has "company_id": its treasury pays and
## earns at every station, home (its base) too, and neither end need be home. It ends wherever its
## hold is empty, and the next one starts there.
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
	return _post(galaxy, issuer_id, home.faction_id, home, pilot, from, to, good_id, units, limits)


## Gives [param pilot] a run for trading company [param company], in its ship [param craft] kept where
## the pilot is. CompanyTrade picked it all, so nothing is checked again here.
static func assign_company(galaxy: Galaxy, company: Faction, base: Ship, pilot: Character, craft: ObjectRecord,
		from: Ship, to: Ship, good_id: StringName, units: int, limits: Dictionary) -> Objective:
	if craft.object_id == 0:
		craft.object_id = galaxy.ids.next_ship()
	return _post(galaxy, 0, company.faction_id, base, pilot, from, to, good_id, units, limits, {
		"company_id": company.faction_id,
		"craft_id": craft.object_id,
		"craft_type": String(craft.content_id),
		"cost": int(limits.get("cost", 0)),
		"step": int(limits.get("step", Step.BUY)),
	})


## Whether [param run] is a trading company's, not a station's.
static func is_companys(run: Objective) -> bool:
	return int(run.params.get("company_id", 0)) != 0


static func _post(galaxy: Galaxy, issuer_id: int, faction_id: int, home: Ship, pilot: Character, from: Ship, to: Ship,
		good_id: StringName, units: int, limits: Dictionary, more := {}) -> Objective:
	var params := {
		"anchor_ship_id": home.ship_id,
		"system": String(System.find_for(home).name),  # Home's.
		"from_id": from.ship_id,
		"from_system": String(System.find_for(from).name),
		"to_id": to.ship_id,
		"to_system": String(System.find_for(to).name),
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
	}
	params.merge(more, true)
	return galaxy.state.objectives.assign(Objective.Type.CARGO_RUN, issuer_id, pilot.pilot_id, faction_id, params,
			"Carry %d %s from %s to %s" % [units, good_id, from.name, to.name])


## Why [param pilot] can't be given that run (assign), or "".
static func refusal(galaxy: Galaxy, home: Ship, pilot: Character, from: Ship, to: Ship, good_id: StringName,
		units: int) -> String:
	if home == null or from == null or to == null or from == to:
		return "needs two stations"
	if home != from and home != to:
		return "a run starts or ends at home"
	var there := System.find_for(to if home == from else from)
	if not NpcTravel.can_reach(galaxy, System.find_for(home), there) \
			or not NpcTravel.can_reach(galaxy, there, System.find_for(home)):
		return "no way between them"
	if units < 1:
		return "nothing to carry"
	for station: Ship in [from, to]:
		var market := station.get_component(Market) as Market
		if market == null or not market.trades(good_id):
			return "%s doesn't trade %s" % [station.name, good_id]
		if Hostility.attacks(station.faction, home.faction, station):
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
	return _room_in(home, record, good_id) if record else 0


## The units of [param good_id] that fit in [param record], kept at [param home], once what others
## left aboard is out (CargoPayers.clear_for).
static func _room_in(home: Ship, record: ObjectRecord, good_id: StringName) -> int:
	var cargo := CargoPayers.cleared_hold(home, record)
	var room := cargo.units_that_fit(good_id)
	cargo.free()
	return room


## Of [param station]'s own ships of type [param content_id], how many are away on
## a run: not in its hangars, but it keeps them (ShipSales).
static func away_from(station: Ship, content_id: StringName) -> int:
	var out := 0
	for o in station.galaxy.state.objectives.all():
		if o.type == Objective.Type.CARGO_RUN and o.params.anchor_ship_id == station.ship_id and not is_companys(o) \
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


## Where [param run]'s shuttle docks next: while it runs from a threat, its refuge
## (CargoAlarm), else next_station.
static func destination(galaxy: Galaxy, run: Objective) -> Ship:
	var refuge := CargoAlarm.refuge_of(galaxy, run)
	return refuge if refuge else next_station(galaxy, run)


## Where [param run] goes next: the station of its step. HOME with
## home gone, hostile, or out of reach (find_way_home), is the run's other station, unless
## hostile. Null when that is gone.
static func next_station(galaxy: Galaxy, run: Objective) -> Ship:
	match int(run.params.step):
		Step.BUY:
			return _station(galaxy, run, "from_id")
		Step.SELL:
			return _station(galaxy, run, "to_id")
	var shelter := _station(galaxy, run, run.params.shelter) if run.params.has("shelter") else null
	if _takes_us(galaxy, run, shelter):
		return shelter
	var home := _station(galaxy, run, "anchor_ship_id")
	if _takes_us(galaxy, run, home):
		return home
	for key: String in ["from_id", "to_id"]:
		if _takes_us(galaxy, run, _station(galaxy, run, key)):
			return _station(galaxy, run, key)
	return null


static func _takes_us(galaxy: Galaxy, run: Objective, station: Ship) -> bool:
	return station != null and not Hostility.attacks(station.faction, galaxy.factions.get_by_id(run.faction_id), station)


## Whether [param run] can't get from [param here] to its next station (not gone),
## or, before it buys, on from there to where it sells: home's money would be spent
## on goods it can't deliver.
static func _cut_off(galaxy: Galaxy, run: Objective, here: System) -> bool:
	var next := System.find_for(next_station(galaxy, run))
	if not NpcTravel.can_reach(galaxy, here, next):
		return true
	return int(run.params.step) == Step.BUY \
			and not NpcTravel.can_reach(galaxy, next, System.find_for(_station(galaxy, run, "to_id")))


## Server: [param run], going HOME, has somewhere it can get to from
## [param here]. With no way to where it is bound (a gate lost), that becomes the
## first of its stations it can reach, kept in the order as "shelter". False when
## there is none: it is stranded (strand).
static func find_way_home(galaxy: Galaxy, run: Objective, here: System) -> bool:
	var bound_for := next_station(galaxy, run)
	if bound_for and NpcTravel.can_reach(galaxy, here, System.find_for(bound_for)):
		return true
	for key: String in ["anchor_ship_id", "from_id", "to_id"]:
		var station := _station(galaxy, run, key)
		if _takes_us(galaxy, run, station) and NpcTravel.can_reach(galaxy, here, System.find_for(station)):
			Log.log([run, " can't get home; it goes to ", station.name], Log.MessageType.INFO)
			galaxy.state.objectives.set_params(run.id, {"shelter": key})
			return true
	return false


## The system [param ship] must travel to before it can dock for [param run], or
## null when it is there already.
static func system_to_reach(galaxy: Galaxy, run: Objective, ship: Ship) -> System:
	var station := destination(galaxy, run)
	var there := System.find_for(station) if station else null
	return there if there != System.find_for(ship) else null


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
	if CargoAlarm.is_running(run):
		return ""  # First it gets away: whether it can go on is looked at then.
	var station := destination(galaxy, run)
	if station == null:
		return "its station is gone"
	if _cut_off(galaxy, run, System.find_for(ship)):
		return "no way there"
	if system_to_reach(galaxy, run, ship):  # Bays and room are looked at once there.
		return DockingPolicy.side_refusal(station, ship)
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
	if System.find_for(ship) != System.find_for(station):
		return false  # Their places are in different spaces.
	var way := BayApproach.to(station, ship.global_position)
	var at := way[0] if way else station.global_position
	return ship.global_position.distance_to(at) <= NEAR


## Whether [param ship] should ask [param station] for a bay: near, and there is
## room for it in a hangar that takes it (without one, ship and goods would be gone).
## Without room it waits outside: in the bay, it would keep in the launches that make room.
static func may_ask(ship: Ship, station: Ship) -> bool:
	return is_near(ship, station) and ShipStorage.for_ship(station, ship) != null


## The bay [param ship] is still in, or not yet LEFT_BAY clear of, but one of
## [param bound_for]'s, where it goes in: {"station", "bay"}, or empty. Told from
## where it is, so a reload in the middle of a launch makes no difference.
## The nearest: a capital ship's may be beside a station's.
static func bay_around(ship: Ship, bound_for: Ship) -> Dictionary:
	var system := System.find_for(ship)
	var nearest := {}
	var distance := LEFT_BAY
	for station in system.get_ships() if system else ([] as Array[Ship]):
		if station == bound_for or not station.accepts_docking or not (station.is_station or station.is_capital) \
				or ship == station:
			continue
		for bay in station.deck.lanes():
			for middle in BayApproach.boxes_of(bay):
				if middle.distance_to(ship.global_position) < distance:
					distance = middle.distance_to(ship.global_position)
					nearest = {"station": station, "bay": bay}
	return nearest


## [param pilot_id]'s ship, or the one they were aboard, is destroyed: their run is
## over, and its goods went with the shuttle (CargoDump leaves some behind).
static func lost(galaxy: Galaxy, pilot_id: int) -> void:
	for o in galaxy.state.objectives.assigned_to(pilot_id):
		if o.type == Objective.Type.CARGO_RUN:
			_end(galaxy, o, false, "its shuttle is lost")


# Aboard a station -------------------------------------------------------------------

# What a pilot does with its run there is the tree ai/trees/work_cargo_run.tres; these are its tasks' rules and steps.

## [param run] has no home to trade for any more: from now on it only looks for a place to end.
static func turn_back_without_home(galaxy: Galaxy, run: Objective) -> void:
	if int(run.params.step) != Step.HOME and _station(galaxy, run, "anchor_ship_id") == null:
		turn_back(galaxy, run, "its home is gone")


## Whether [param run]'s shuttle is in a hangar of the station [param character] is aboard. At home, about
## to load with none yet, or one that was taken, it picks one.
static func find_shuttle(character: Character, galaxy: Galaxy, run: Objective) -> bool:
	var at := character.current_ship
	if craft_in(at, run):
		return true
	if at.ship_id != int(run.params.anchor_ship_id) or int(run.params.step) != Step.BUY or is_companys(run):
		return false
	var record := _pick_craft(galaxy, at, character, run.params.good)
	if record == null:
		return false
	if record.object_id == 0:
		record.object_id = galaxy.ids.next_ship()
	CargoPayers.clear_for(at, record, character)  # What somebody left aboard, before it loads.
	galaxy.state.objectives.set_params(run.id, {"craft_id": record.object_id, "craft_type": String(record.content_id)})
	return true


## [param run] is over, its shuttle not where [param character] is: they go home without.
static func give_up(character: Character, galaxy: Galaxy, run: Objective) -> void:
	_end(galaxy, run, false, "no shuttle at " + character.current_ship.name)
	_bring_home(character, _station(galaxy, run, "anchor_ship_id"))


## Whether [param run] is a company's that has traded, its shuttle empty at [param at] and no threat about:
## it ends there, and the next one starts there.
static func companys_is_done(at: Ship, run: Objective) -> bool:
	return is_companys(run) and int(run.params.step) == Step.HOME and _units_in(craft_in(at, run), run) == 0 \
			and not CargoAlarm.is_running(run)


## [param run] ends here: done if anything was sold.
static func finish(galaxy: Galaxy, run: Objective) -> void:
	_end(galaxy, run, int(run.params.sold) > 0, "")


## Whether [param run] can go on from [param at]: its next station is there, and in reach. Going HOME
## it may be another than before (find_way_home).
static func can_go_on(galaxy: Galaxy, run: Objective, at: Ship) -> bool:
	if int(run.params.step) == Step.HOME:
		return find_way_home(galaxy, run, System.find_for(at))
	return next_station(galaxy, run) != null and not _cut_off(galaxy, run, System.find_for(at))


## [param run] can't go on (can_go_on): it turns back, or is over when it was going HOME already.
static func turn_back_or_strand(galaxy: Galaxy, run: Objective) -> void:
	if int(run.params.step) == Step.HOME:
		strand(galaxy, run)
	else:
		turn_back(galaxy, run, "its station is gone" if next_station(galaxy, run) == null else "no way there")


## Loads what [param run] carries at [param at], where it buys, and goes on to SELL, or with nothing to load turns back.
static func buy(galaxy: Galaxy, run: Objective, at: Ship) -> void:
	_buy(galaxy, run, _station(galaxy, run, "anchor_ship_id"), at, craft_in(at, run))


## Sells or unloads [param run]'s goods at [param at], and goes on to HOME.
static func sell(galaxy: Galaxy, run: Objective, at: Ship) -> void:
	_sell(galaxy, run, _station(galaxy, run, "anchor_ship_id"), at, craft_in(at, run))


## [param character] is back with [param run]'s shuttle, or where it ends instead: what is left aboard goes
## in store at home (a company's is sold for what it fetches), and the run is over.
static func unload_at_home(character: Character, galaxy: Galaxy, run: Objective) -> void:
	var at := character.current_ship
	var home := _station(galaxy, run, "anchor_ship_id")
	var record := craft_in(at, run)
	if at == home and is_companys(run):
		_sell(galaxy, run, home, at, record, true)
	elif at == home:
		_market(home).move_own(record, run.params.good, _units_in(record, run), true)
	finish(galaxy, run)
	if at != home:
		_bring_home(character, home)


## Server: [param character], left without a shuttle at another station, is back
## aboard [param home]: a passenger on some flight nobody sees, or they could never
## fly again. They stay where they are when home is gone or full.
static func _bring_home(character: Character, home: Ship) -> void:
	var at := character.current_ship
	if home == null or at == home or not home.has_crew_room():
		return
	Log.log([character.name, " goes home from ", at.name, " as a passenger"], Log.MessageType.INFO)
	at.deck.cancel_launch(character)  # Now: the tree's CancelLaunch comes after they left.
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
	if at == home and not is_companys(run):
		market.move_own(record, good, want, false)
	else:
		var count := market.count_to_buy(record, good, want, int(run.params.buy_limit),
				_payer(galaxy, run, home).balance)
		var price := market.quote_buy(good, count)
		if count > 0 and _trade(galaxy, run, home, market, record, count, false) == "":
			spent = price
	var loaded := _units_in(record, run)
	if loaded == 0:
		turn_back(galaxy, run, "nothing to load at " + at.name)
		return
	Log.log([run, ": ", loaded, " ", good, " aboard at ", at.name, ", ", spent, " credits"], Log.MessageType.INFO)
	galaxy.state.objectives.set_params(run.id, {"step": Step.SELL, "spent": int(run.params.spent) + spent})


## [param any_price]: past the order's sell_floor.
static func _sell(galaxy: Galaxy, run: Objective, home: Ship, at: Ship, record: ObjectRecord,
		any_price := false) -> void:
	var good: StringName = run.params.good
	var market := _market(at)
	var sold := 0
	var earned := 0
	if at == home and not is_companys(run):
		sold = market.move_own(record, good, _units_in(record, run), true, true)
	else:
		var count := market.count_to_sell(record, good, 0 if any_price else int(run.params.sell_floor),
				_owner(run))
		var price := market.quote_sell(good, count)
		if count > 0 and _trade(galaxy, run, home, market, record, count, true) == "":
			sold = count
			earned = price
	Log.log([run, ": ", sold, " ", good, " delivered at ", at.name, ", ", earned, " credits, ",
			_units_in(record, run), " left aboard"], Log.MessageType.INFO)
	galaxy.state.objectives.set_params(run.id, {"step": Step.HOME, "sold": int(run.params.sold) + sold,
			"earned": int(run.params.earned) + earned})


## Whose money [param run] trades with: its company's treasury, else its home's operating fund.
static func _payer(galaxy: Galaxy, run: Objective, home: Ship) -> Account:
	if is_companys(run):
		return galaxy.state.economy.treasury(galaxy.factions.get_by_id(run.faction_id))
	return _market(home).fund()


static func _trade(galaxy: Galaxy, run: Objective, home: Ship, market: Market, record: ObjectRecord, count: int,
		selling: bool) -> String:
	if not is_companys(run):
		return market.trade_for(home, record, run.params.good, count, selling)
	var company := galaxy.factions.get_by_id(run.faction_id)
	return market.trade_from(_payer(galaxy, run, home), company, company.resource_name, record, run.params.good,
			count, selling)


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
## none. Never a visitor's, a private one or a company's based there, nor one another run has. With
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
			if owner.is_private() or owner.home_id != home.ship_id \
					or owner.owner_faction_id != home.faction_id or StoredHold.capacity_of(record) < StoredHold.CARGO_SHIP_M3 \
					or (record.object_id != 0 and taken.has(record.object_id)) \
					or ShipLaunch.craft_refusal(hangar, record, pilot) != "":
				continue
			var room := _room_in(home, record, good_id)
			free += 1
			if room > best_room:
				best = record
				best_room = room
	return null if spare and free <= waiting else best


## The units of its good in [param record] that are [param run]'s to sell: whoever pays for it did.
static func _units_in(record: ObjectRecord, run: Objective) -> int:
	return record.cargo.units_for(run.params.good, _owner(run)) if record.cargo else 0


## Who pays for [param run]'s goods, and is paid for them (_payer's account).
static func _owner(run: Objective) -> CargoLot:
	return CargoLot.of(CargoLot.Payer.FACTION, run.faction_id) if is_companys(run) \
			else CargoLot.of(CargoLot.Payer.STATION, int(run.params.anchor_ship_id))


static func _market(station: Ship) -> Market:
	return station.get_component(Market) as Market


## An order from before slice 3 names one system, home's.
static func _station(galaxy: Galaxy, run: Objective, key: String) -> Ship:
	var system: String = run.params.get(key.replace("_id", "_system"), run.params.system)
	return CrewOrders.ship_by_id(galaxy, system, int(run.params[key]))
