class_name EscortDuty
extends RefCounted
## Server: an ESCORT order's rules (#67, #68; owner, 2026-12-23), without nodes of its
## own (the escort tree's tasks call this). Fighters of a carrier's or station's air
## group keep beside a ship, the charge, until it is home.
##
## The order names the charge by its ship ID: docking and launching make a new node
## of it (ShipStorage), so it is looked up each time. In one system for now: they
## leave a cargo shuttle at the gate, before its vortex can take them too, and any
## other charge that leaves by one counts as gone (step 3, #69).
##
## Near a station the charge docks, launches and waits its turn, and a place beside
## it could be inside the hull. So its escorts hold off that station's bay instead
## (waits_at), from when it comes within CargoRun.NEAR of it until it is that far out.
##
## Its pilots are picked as it is posted and claim it at once. One that drops out
## (shot down, or too damaged) is not replaced (owner): the slot goes with it.
##
## They fight only hostiles within LEASH of the charge (guards, asked by
## Engagement.nearest_hostile), so a fight can't draw them away from it. Once the
## order is over, one with a hostile to fight finishes that first, then goes home.

const CHARGE_HOME := "charge is home"
## Whose way in it holds beside: past the spots ships waiting to dock take first.
const HOLD_SLOTS_FROM := AiPilot.HOLD_RING_SHIPS
## How far from the charge (m) a hostile may be for its escorts to fight it (owner).
const LEASH := 5000.0
## A charge leaving home waits for its escorts this long at most (a minute; owner)...
const CHARGE_WAIT_TICKS := 3600
## ...until each is this near it (m)...
const GATHERED := 1000.0
## ...and only this near its home's way in (m): further on, they catch up.
const GATHER_WITHIN := 8000.0
## A ship whose player asked for its escort, left alone this long (10 minutes: docked
## away from its escorts' home, or nobody connected aboard), has it no more.
const IDLE_TICKS := 36_000


## Orders [param pilots], of [param home]'s air group, to escort [param charge];
## they are taken off their patrol. Null when none of them could take it.
static func post(galaxy: Galaxy, issuer_id: int, home: Ship, charge: Ship, pilots: Array[Character]) -> Objective:
	var system := System.find_for(home)
	if pilots.is_empty() or system == null or System.find_for(charge) != system:
		return null
	var board := galaxy.state.objectives
	var order := board.post(Objective.Type.ESCORT, issuer_id, home.faction_id, pilots.size(), {
		"anchor_ship_id": home.ship_id,
		"charge_id": charge.ship_id,
		"system": String(system.name),
		"places": pilots.map(func(c: Character) -> int: return c.pilot_id),  # Whose is which (place_of).
	}, "Escort %s until it is back at %s" % [charge.name, home.name])
	for pilot in pilots:
		board.release_all(pilot.pilot_id)
		var why := board.claim(order.id, pilot.pilot_id, pilot.faction, galaxy.factions, pilot.wing_carrier_id)
		if why:
			Log.log([pilot.name, " could not claim ", order, ": ", why], Log.MessageType.WARNING)
	_close_open_slots(galaxy, order)
	if order.is_closed():
		return null
	Log.log([home.name, " sends ", order.claims.size(), " to escort ", charge.name], Log.MessageType.INFO)
	return order


## Up to [param most] NPC pilots [param home] can send: those its patrols and
## reinforcements don't need (they come first), then, only with [param off_patrol],
## those flying its patrol.
static func pilots_for(galaxy: Galaxy, home: Ship, most: int, off_patrol: bool) -> Array[Character]:
	var board := galaxy.state.objectives
	var promised := 0  # To reinforcements nobody has taken yet; spare_pilots leaves those to its caller.
	for o in board.all():
		if o.type == Objective.Type.REINFORCE and o.params.get("anchor_ship_id") == home.ship_id:
			promised += o.open_slots()
	var out := CommanderReinforce.spare_pilots(board, home).slice(promised)
	if off_patrol:
		for o in board.all():
			if o.type != Objective.Type.PATROL or o.params.get("anchor_ship_id") != home.ship_id:
				continue
			for id in o.claims:
				var pilot := galaxy.zones.character_by_pilot_id(id)
				if pilot and not pilot.is_player() and Engagement.is_fighter(pilot) \
						and System.find_for(pilot.current_ship) == System.find_for(home):
					out.append(pilot)
	return out.slice(0, most)


## The ESCORT order [param character] holds, or null.
static func held_by(character: Character, galaxy: Galaxy) -> Objective:
	var held := CrewOrders.held_claim(character, galaxy) if character and galaxy else null
	return held if held and held.type == Objective.Type.ESCORT else null


## The escort order for the ship with [param ship_id], or null. Not one that is over,
## its last pilots still fighting (finish).
static func order_for(galaxy: Galaxy, ship_id: int) -> Objective:
	for o in galaxy.state.objectives.all():
		if o.type == Objective.Type.ESCORT and o.params.get("charge_id") == ship_id and not o.params.has("ended"):
			return o
	return null


# The charge --------------------------------------------------------------------

## [param order]'s charge, out in the order's system; null when it is in a hangar,
## or gone.
static func charge_of(galaxy: Galaxy, order: Objective) -> Ship:
	return CrewOrders.ship_by_id(galaxy, order.params.get("system", ""), order.params.get("charge_id", 0))


## The station (or carrier) [param order]'s charge is docked at, or null.
static func docked_at(galaxy: Galaxy, order: Objective) -> Ship:
	var charge := charge_of(galaxy, order)
	if charge:
		return charge.docking.station() if charge.is_docked() else null
	var system := galaxy.zones.get_system(order.params.get("system", ""))
	for carrier in system.get_ships() if system else ([] as Array[Ship]):
		if carrier.is_queued_for_deletion():
			continue
		for hangar in ShipStorage.all_of(carrier):
			for record in hangar.stored():
				if record.object_id == order.params.get("charge_id", 0):
					return carrier
	return null


## What [param character] must stay near, or null when they escort nothing: the
## charge, or the station it is docked at.
static func guards(character: Character, galaxy: Galaxy) -> Ship:
	var order := held_by(character, galaxy)
	if order == null or order.params.has("ended"):
		return null
	var charge := charge_of(galaxy, order)
	return charge if charge else docked_at(galaxy, order)


## Whether [param charge], just out of its escorts' home, should wait for them: clear
## of the station but still near it, with one of them not with it yet. One that is
## fighting is not waited for.
static func charge_waits(galaxy: Galaxy, charge: Ship) -> bool:
	var order := order_for(galaxy, charge.ship_id)
	var home := _home_of(galaxy, order) if order else null
	if home == null:
		return false
	var way := AiPilot.approach_to(home, charge.global_position)
	if way.is_empty() or charge.global_position.distance_to(way[0]) > GATHER_WITHIN or waits_at(galaxy, order):
		return false
	for id: int in order.claims:
		var pilot := galaxy.zones.character_by_pilot_id(id)
		var ship := pilot.current_ship if pilot else null
		if ship and not pilot.ai_pilot.is_engaging() \
				and (ship == home or ship.global_position.distance_to(charge.global_position) > GATHERED):
			return true
	return false


## Whether [param order] is over (_why_over).
## Once found so (finish), it stays so, even if the charge sets out again.
static func is_over(galaxy: Galaxy, order: Objective) -> bool:
	return order.params.has("ended") or _why_over(galaxy, order) != ""


## Why [param order] ends now, or "": its charge is home, gone, found to be hostile
## (an asker's cover blown) or left alone by its player; or the home is gone.
static func _why_over(galaxy: Galaxy, order: Objective) -> String:
	var home := _home_of(galaxy, order)
	if home == null:
		return "home is gone"
	var at := docked_at(galaxy, order)
	if at == home:
		return CHARGE_HOME
	var charge := charge_of(galaxy, order)
	if at == null and charge == null:
		return "charge is gone"
	if charge and at == null and CargoRun.leaves_by_gate(galaxy, charge):
		return "charge leaves the system"
	if charge and order.params.has("asker") and Hostility.hostile(home.faction, charge.faction_to(home.faction)):
		return "charge is hostile"
	return "charge is left alone" if _left_alone(galaxy, order, charge if at == null else null) else ""


## Whether the ship a player asked [param order] for has been left alone for IDLE_TICKS.
## [param flying]: that ship, null while it is docked. The order keeps since when (-1:
## it isn't), so a save does too.
static func _left_alone(galaxy: Galaxy, order: Objective, flying: Ship) -> bool:
	if not order.params.has("asker"):
		return false  # A shuttle's run goes on by itself.
	var idle := flying == null or not flying.get_crew().any(
			func(c: Character) -> bool: return c.is_player() and c.player_connected)
	var since := int(order.params.get("idle_tick", -1))
	if idle != (since >= 0):
		since = NetworkTime.tick if idle else -1
		galaxy.state.objectives.set_params(order.id, {"idle_tick": since})
	return idle and NetworkTime.tick - since >= IDLE_TICKS


## The station or carrier [param order]'s escorts wait outside, or null: where the
## charge is docked, or the space station (its home too) whose way in it is near.
## A carrier it only passes doesn't count.
static func waits_at(galaxy: Galaxy, order: Objective) -> Ship:
	var at := docked_at(galaxy, order)
	var charge := charge_of(galaxy, order)
	if at or charge == null:
		return at
	for station in System.find_for(charge).get_ships():
		if station == charge or not station.is_station or not station.accepts_docking \
				or station.is_queued_for_deletion() or Hostility.hostile(charge.faction, station.faction):
			continue
		# The cheap test first: finding a bay's way in searches the station's scene.
		if charge.global_position.distance_to(station.global_position) \
				<= station.visual_radius() + AiPilot.DOCK_APPROACH + CargoRun.NEAR and CargoRun.is_near(charge, station):
			return station
	return null


## Which place in the formation (AiPilot.formation_offset) is [param pilot_id]'s, for
## good: one left alone doesn't cross to the other side.
static func place_of(order: Objective, pilot_id: int) -> int:
	return maxi(0, (order.params.get("places", []) as Array).find(pilot_id))


## The spot [param pilot_id] holds at outside a station (AiPilot.hold_off): in the
## second ring, two escorts' pilots side by side only by chance.
static func hold_spot(order: Objective, pilot_id: int) -> int:
	return HOLD_SLOTS_FROM + (order.id * 2 + place_of(order, pilot_id)) % AiPilot.HOLD_RING_SHIPS


# Its end -----------------------------------------------------------------------

## [param order] is over (is_over): its pilots go home, those with a hostile to fight
## only after it (their tree calls this again then). The last one closes it: COMPLETED
## when the charge got home.
static func finish(galaxy: Galaxy, order: Objective) -> void:
	var board := galaxy.state.objectives
	if not order.params.has("ended"):
		var how := _why_over(galaxy, order)
		_end(galaxy, order, how, how == CHARGE_HOME, "Your escort goes home")
	for id: int in order.claims.duplicate():
		var pilot := galaxy.zones.character_by_pilot_id(id)
		if pilot == null or pilot.is_player() or Engagement.pick_target(pilot) == null:
			_send_home(galaxy, order, id)
	_close_open_slots(galaxy, order)


## The player [param order]'s fighters escort sends them home (EscortRequest).
static func dismiss(galaxy: Galaxy, order: Objective) -> void:
	_end(galaxy, order, "charge needs it no more", true, "Your escort goes home")
	finish(galaxy, order)


## Marks [param order] ended, COMPLETED once its pilots are off it if it [param went_well],
## and tells its charge's players, or who asked for it, [param text].
static func _end(galaxy: Galaxy, order: Objective, how: String, went_well: bool, text: String) -> void:
	Log.log([order, " is over: its ", how], Log.MessageType.INFO)
	galaxy.state.objectives.set_params(order.id, {"ended": how, "got_home": went_well})
	EscortRequest.tell_over(galaxy, order, text)


## Pilot [param pilot_id] leaves [param order] for good: home, if out flying.
## Nobody takes the place (owner). The last one out ends it.
static func drop(galaxy: Galaxy, order: Objective, pilot_id: int) -> void:
	_send_home(galaxy, order, pilot_id)
	_close_open_slots(galaxy, order)


## Pilot [param pilot_id]'s ship was destroyed (SpawnService): off any escort. Kept,
## the pilot would launch for it again from wherever they respawn.
static func lost(galaxy: Galaxy, pilot_id: int) -> void:
	for order in galaxy.state.objectives.claimed_by(pilot_id):
		if order.type == Objective.Type.ESCORT:
			galaxy.state.objectives.release(order.id, pilot_id)
			_close_open_slots(galaxy, order)


## [param pilot_id] lets go of [param order] and goes home; with that gone, to the
## nearest carrier of its side here, or it would keep an order to dock at nothing.
## Still aboard, it no longer waits to launch.
static func _send_home(galaxy: Galaxy, order: Objective, pilot_id: int) -> void:
	var pilot := galaxy.zones.character_by_pilot_id(pilot_id)
	var ship := pilot.current_ship if pilot else null
	var out := ship != null and not ship.is_station and not ship.is_capital
	if ship and not out:
		ship.deck.cancel_launch(pilot)
	if _home_of(galaxy, order) != null or not out:
		HyperspacePatrol.send_home(galaxy, order, pilot_id)
		return
	galaxy.state.objectives.release(order.id, pilot_id)
	var system := System.find_for(ship)
	var carrier := system.nearest_carrier_for(pilot, ship) if system else null
	if carrier:
		galaxy.state.objectives.assign(Objective.Type.DOCK, order.issuer_id, pilot_id, order.faction_id,
				{"carrier_id": carrier.ship_id, "system": String(system.name)}, "Dock at " + carrier.name)


## The places left by those who are gone go with them; with nobody left it is closed.
static func _close_open_slots(galaxy: Galaxy, order: Objective) -> void:
	var board := galaxy.state.objectives
	if not order.claims.is_empty():
		board.set_slots(order.id, order.claims.size())
		return
	if order.params.has("asker") and not order.params.has("ended"):
		_end(galaxy, order, "escorts are gone", false, "You have no escort left")
	if order.params.get("got_home", false):
		board.complete(order.id)
	else:
		board.cancel(order.id)


static func _home_of(galaxy: Galaxy, order: Objective) -> Ship:
	return CrewOrders.ship_by_id(galaxy, order.params.get("system", ""), order.params.get("anchor_ship_id", 0))
