@tool
extends CharacterAction
## The helm of a capital ship with nothing else to do, beside a station or gate: holds the
## place it has there, moving with it (AiPilot.keep_station_beside). Left to coast it drifts
## off: a station by Io's gate rides at a fixed offset from it, which no orbit follows
## (the Hyperion was 78 km away after 81 minutes, 2026-12-30).
##
## Wherever it is when this starts: whoever flew it there meant it to be there (owner,
## 2026-12-30). Its post (ShipPost) is for ReturnToPost. Nothing is saved: after a restart
## it holds where the save put it.
##
## Fails for any other ship, while docked or cleared to dock (held, one gliding in to a
## station's dock never got there), and away from every station and gate: beside a
## moon it would hover on its jets while all else there orbits. Hyperspace has no bodies
## (KeepOffBeacons).


func _generate_name() -> String:
	return "HoldStation"


func _enter() -> void:
	var ship := get_ship()
	var body := _body_beside(ship)
	if body == &"":
		return
	var system := System.find_for(ship)
	get_character().ai_pilot.keep_station_beside(system, body, ship.global_position - system.body_position(body))


func _tick(_delta: float) -> Status:
	return RUNNING if get_ship() and get_character().ai_pilot.station().is_finite() \
			and _body_beside(get_ship()) != &"" else FAILURE


## Hands off again once it no longer holds; not if something else gave an order since.
func _exit() -> void:
	var character := get_character()
	if character and character.ai_pilot.station().is_finite():
		character.ai_pilot.stop()


## The station or gate [param ship] is to hold beside, or empty.
static func _body_beside(ship: Ship) -> StringName:
	var system := System.find_for(ship) if ship else null
	if system == null or system.ephemeris == null or not ship.is_capital or ship.is_station or ship.is_docked():
		return &""
	for other in system.get_ships():
		if other.is_station and other.deck and other.deck.cleared_lane(ship):
			return &""
	var body := system.body_at(ship.global_position)
	# Only what has no mass has no sphere of influence: a station or a gate.
	return body if body != &"" and system.ephemeris.soi_radius_of(body) == 0.0 else &""
