class_name ShipPost
extends RefCounted
## Where a ship is stationed: a place beside a body of a system (a station, a gate), which
## it moves with. The Hyperion's is 5 km from Io Trade Station.
##
## The ship's own (Ship.post) and saved with it (ObjectRecord.post), not its captain's: it
## outlives every change of crew. Server only. Its helmsman holds wherever the ship is
## (HoldStation) and goes to its post only when told to, by a RETURN_TO_POST order
## (order_for, ReturnToPost). Nothing gives that order yet.

## Content ID of the system.
var system: StringName
var body_id: StringName
## From the body, metres, world axes.
var offset := Vector3.ZERO


static func at(p_system: StringName, body: StringName, p_offset: Vector3) -> ShipPost:
	var post := ShipPost.new()
	post.system = p_system
	post.body_id = body
	post.offset = p_offset
	return post


func copy() -> ShipPost:
	return at(system, body_id, offset)


## The RETURN_TO_POST order [param pilot] has for the ship they are aboard, or null.
static func order_for(galaxy: Galaxy, pilot: Character) -> Objective:
	if galaxy == null or pilot == null or pilot.current_ship == null:
		return null
	for o in galaxy.state.objectives.assigned_to(pilot.pilot_id):
		if o.type == Objective.Type.RETURN_TO_POST \
				and o.params.get("anchor_ship_id", 0) == pilot.current_ship.ship_id:
			return o
	return null
