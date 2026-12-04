class_name JumpEntrance
extends SpaceObjectComponent
## Where a ship passing a jump point's transition goes: hyperspace. Until
## there is a hyperspace sector to go to (zone transfer, deferred), the ship
## leaves the system as if it jumped: the server logs it and removes the ship,
## its crew handled as for any lost ship (owner, 2026-12-03).

## Server: [param ship] passed the transition.
signal entered(ship: Ship)


## Server: [param ship] passed the transition (VortexHazard).
func enter(ship: Ship) -> void:
	Log.log(["Ship ", ship.name, " entered hyperspace through ", object.name if object else "?"],
			Log.MessageType.INFO)
	entered.emit(ship)
	# TODO: zone transfer to the hyperspace sector, once it exists.
	ship.destroy()
