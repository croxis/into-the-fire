class_name CargoDesk
extends SpaceObjectComponent
## Where a station's cargo runs are ordered from (NPC freighters, slice 2, #63).
## Whoever commands the station (its Command console) sends them: an NPC from its
## tree (SendCargoRuns). Under a player they go on by themselves, once a minute
## on the economy tick, unless that player stops them (owner, 2026-12-23).
##
## The switch is the player's while they command: the next NPC commander starts
## runs again, or a player who left would have stopped the station's trade for
## good. So it isn't saved. Shuttles already out finish their runs either way.

## A player commanding the station stopped its runs. Clients are told.
var stopped := false


func get_state() -> Variant:
	return stopped


func apply_state(state: Variant) -> void:
	stopped = bool(state)


## The desk of [param ship] if [param character] commands it (at its Command
## console), else null. On the server and on clients.
static func commanded_by(character: Character, ship: Ship) -> CargoDesk:
	if character == null or ship == null or character.current_ship != ship or character.current_console == null \
			or character.current_console.get_capability(CommandCapability) == null:
		return null
	return ship.get_component(CargoDesk) as CargoDesk


## Server: who commands the station, or null.
func commander() -> Character:
	for c in (object as Ship).get_crew():
		if not c.is_queued_for_deletion() and commanded_by(c, object as Ship) == self:
			return c
	return null


## Server: its commander sends one shuttle out, if there is one to send and a run
## that pays. The order, or null.
func think(galaxy: Galaxy) -> Objective:
	var who := commander()
	if who == null:
		return null
	if not who.is_player():
		stopped = false
	return null if stopped else CommanderCargo.send_one(galaxy, who.pilot_id, object as Ship)


## Server: its commander sends fighters with the shuttles that need them
## (CommanderEscort). Not once a player has stopped the runs. The orders posted.
func send_escorts(galaxy: Galaxy) -> Array[Objective]:
	if stopped or commander() == null:
		return []
	return CommanderEscort.send(galaxy, object as Ship)


## Server, once a minute in each zone: the stations a player commands. An NPC's
## tree does this for the rest.
static func run_zone(galaxy: Galaxy, zone: Node) -> void:
	var system := zone as System
	for ship in system.get_ships() if system else ([] as Array[Ship]):
		var desk := ship.get_component(CargoDesk) as CargoDesk if not ship.is_queued_for_deletion() else null
		var who := desk.commander() if desk else null
		if who and who.is_player():
			ThreatAssessment.observe(ship, ThreatAssessment.now())  # As an NPC's tree does.
			desk.send_escorts(galaxy)
			while desk.think(galaxy):
				pass  # Ends at the fleet's limit.


## Server: [param by] starts or stops the station's runs. Why not, or "".
func set_runs(by: Character, on: bool) -> String:
	if commanded_by(by, object as Ship) != self:
		return "not commanding this station"
	stopped = not on
	Log.log([by.name, " starts" if on else " stops", " the cargo runs of ", object.name], Log.MessageType.INFO)
	return ""


## The player commanding here asks. Who asks comes from the connection.
@rpc("any_peer", "call_local", "reliable")
func request_runs(on: bool) -> void:
	if multiplayer.is_server():
		set_runs(sender_character(), on)
