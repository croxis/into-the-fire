class_name EscortRequest
extends RefCounted
## Server: a player asks a station or carrier, by comms, for fighters to escort the
## ship they fly, or sends them home (Ship.comms.request_escort, cancel_escort; escorts step
## 5, #71). Free, for ships of its side only (owner, 2026-12-23).
##
## Whoever commands it, NPC or player, grants it when fighters are free: patrols and
## reinforcements come first (EscortDuty.pilots_for), and doctrine's escort_fighters is
## the most. Unlike a shuttle's escort (CommanderEscort), no hostiles need be remembered.

## How far off (m) a ship may ask: further, they would take minutes to reach it.
const RANGE := 50_000.0


## Why [param station] sends no escort to [param ship], or "".
static func refusal(galaxy: Galaxy, station: Ship, ship: Ship) -> String:
	if ship == null or ship == station or ship.is_station or ship.is_queued_for_deletion() or ship.is_spawning:
		return "no ship to escort"
	if station.faction == null or ship.faction == null or not DockingPolicy.same_side(station, ship):
		return "not on its side"
	if System.find_for(ship) != System.find_for(station):
		return "not in this system"
	if ship.global_position.distance_to(station.global_position) > RANGE:
		return "too far away"
	if ship.is_docked():
		return "docked"
	var doctrine := station.faction.get_doctrine()
	if doctrine == null or doctrine.escort_fighters <= 0 or not station.has_launch_bays():
		return "sends no escorts"
	if _commander(station) == null:
		return "nobody is in command"
	if EscortDuty.order_for(galaxy, ship.ship_id):
		return "you already have an escort"
	if ship.get_crew().any(func(c: Character) -> bool: return galaxy.led_wings.led_by(c.pilot_id) != null):
		return "your wing flies with you"  # In the places escorts would take.
	if EscortDuty.pilots_for(galaxy, station, 1, false).is_empty():
		return "no fighters free"
	return ""


## [param asker] asks [param station] to escort [param ship], which they fly; its
## players hear the answer. An escort they still have for another ship goes home.
static func ask(galaxy: Galaxy, station: Ship, ship: Ship, asker: Character) -> void:
	var why := refusal(galaxy, station, ship)
	var order: Objective = null
	if why == "":
		var most := station.faction.get_doctrine().escort_fighters
		order = EscortDuty.post(galaxy, _commander(station).pilot_id, station, ship,
				EscortDuty.pilots_for(galaxy, station, most, false))
		if order == null:
			why = "no fighters free"
	if why:
		Log.log([ship.name, " asks ", station.name, " for an escort: ", why], Log.MessageType.INFO)
		var current := EscortDuty.order_for(galaxy, ship.ship_id)
		tell(ship, int(current.params.anchor_ship_id) if current else 0, "%s sends no escort: %s" % [station.name, why]
				if why != "sends no escorts" else "%s sends no escorts" % station.name)
		return
	for o in galaxy.state.objectives.all():
		if o.type == Objective.Type.ESCORT and o.params.get("asker") == asker._player_pilot_id \
				and not o.params.has("ended"):
			EscortDuty.dismiss(galaxy, o)
	galaxy.state.objectives.set_params(order.id, {"asker": asker._player_pilot_id})
	var fighters := "%d fighter%s" % [order.claims.size(), "" if order.claims.size() == 1 else "s"]
	tell(ship, station.ship_id, "%s sends %s to escort you" % [station.name, fighters])
	var commander := _commander(station)
	if commander.is_player():
		ShipLaunch.tell(station, commander, "%s asked for an escort: %s sent" % [ship.name, fighters])


## [param ship] needs [param station]'s escort no more.
static func dismiss(galaxy: Galaxy, station: Ship, ship: Ship) -> void:
	var order := EscortDuty.order_for(galaxy, ship.ship_id)
	if order and order.params.get("anchor_ship_id") == station.ship_id:
		EscortDuty.dismiss(galaxy, order)


## Tells the players aboard [param ship] whose escort it has now ([param from_id]: a
## ship ID, 0 for none) and [param text].
static func tell(ship: Ship, from_id: int, text: String) -> void:
	ship.tell_players(ship.comms._receive_escort_status, {"from": from_id, "text": text})


## [param ship] has just launched: its players hear of the escort it still has, since
## docking made a new node of it.
static func remind(galaxy: Galaxy, ship: Ship) -> void:
	var order := EscortDuty.order_for(galaxy, ship.ship_id)
	if order:
		tell(ship, int(order.params.anchor_ship_id), "Your escort is with you")


## [param order] is over: the players aboard its charge hear [param text], or, with that
## in a hangar or gone, whoever asked for it, where they are.
static func tell_over(galaxy: Galaxy, order: Objective, text: String) -> void:
	var charge := EscortDuty.charge_of(galaxy, order)
	if charge:
		tell(charge, 0, text)
		return
	var asker: Character = galaxy.zones.player_character(order.params.asker) if order.params.has("asker") else null
	if asker:
		ShipLaunch.tell(asker.current_ship, asker, text)


## Who sits at [param station]'s Command console, or null.
static func _commander(station: Ship) -> Character:
	for c in station.get_crew():
		if not c.is_queued_for_deletion() and c.current_console \
				and c.current_console.get_capability(CommandCapability):
			return c
	return null
