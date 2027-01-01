class_name Transponder
extends SpaceObjectComponent
## A hacked transponder (#61; owner, 2026-12-22): its ship broadcasts another
## faction's ID, its cover, so everyone but its own side takes it for theirs:
## their HUDs, sensors' pictures, NPCs, docking and trade. It lets Raiders sell
## what they stole.
##
## Every EA cargo shuttle's scene has one, most of them not fitted
## (cover_faction_id 0). A scene of its own for the fitted ones would give them
## away: a client is told which scene to spawn.
##
## The server keeps the truth (SpaceObject.faction_id, Character.faction_id) and
## asks SpaceObject.faction_to / Character.faction_to what somebody takes them
## for. Clients are sent the shown faction only (shown_faction_id); those of its
## own side learn the truth from CoverBook. So nothing here goes in get_state,
## which every client that knows the ship is sent, and nobody else is told that
## there is anything to look for.
##
## A pilot has the cover too, from the ship they board (board), and keeps it
## aboard a station they docked at, where the selling is done.
##
## The cover is blown, for everybody at once, when the ship is
## - seen leaving or docking with a ship of its own side (left, docked),
## - seen collecting dumped cargo, anyone's (collected; owner, 2026-12-31),
## - caught attacking (attacked), or
## - scanned close by: the hack leaks (leak_output), and a sensor with a
##   leak_sensitive picks that up (scanned). Stations have none.
## It stays blown until the ship docks, unseen, with a ship of its own side.

const NOBODY := FactionRegistry.NO_FACTION

## What the hack gives off, as SpaceObject.em_output is: 1.0 is a signal of 1.0
## at 1 km, falling off with the square of the distance.
@export var leak_output := 1.0

## Server, and clients of its own side (CoverBook): the faction it pretends to
## be of. 0: not fitted, an honest transponder.
var cover_faction_id := NOBODY:
	set(id):
		cover_faction_id = id
		_changed()
## Its cover is blown: everyone sees its true faction.
var blown := false:
	set(value):
		blown = value
		_changed()


## The faction it passes for now, or 0: not fitted, blown, or a cover of its own
## side, which hides nothing (an Earth Alliance pilot bought what Raiders sold).
func cover() -> int:
	if blown or cover_faction_id == NOBODY:
		return NOBODY
	var registry := object.factions if object else null
	if registry and _same_side(object.faction, registry.get_by_id(cover_faction_id)):
		return NOBODY
	return cover_faction_id


## Server: everyone knows it now, and its crew. [param why], for the crew.
func blow(why: String) -> void:
	if cover() == NOBODY:
		return
	blown = true
	Log.log([_ship().name, " (", _ship().ship_id, ")'s cover is blown: ", why], Log.MessageType.INFO)
	for c in _ship().get_crew():
		c.cover_faction_id = NOBODY
	_ship().comms.tell("Cover blown: %s" % why)


## Whether [param sensor] at [param from] picks up the hack's leak. A zone's
## space doesn't dull it (SensorMedium): it only reaches a few hundred metres.
func leaks_to(sensor: Sensor, from: Vector3) -> bool:
	if sensor == null or sensor.leak_sensitive <= 0.0 or cover() == NOBODY:
		return false
	var km_squared := from.distance_squared_to(object.global_position) / 1e6
	return leak_output * sensor.leak_sensitive > km_squared


func _ship() -> Ship:
	return SpaceObject.owning(self) as Ship


func _changed() -> void:
	if object and object.galaxy:
		object.galaxy.covers.dirty = true


## Who [param viewer] takes something of [param truth] for, whose cover is
## [param cover_id] (0: none): its own side knows better.
static func seen_as(truth: Faction, cover_id: int, viewer: Faction, registry: FactionRegistry) -> Faction:
	if cover_id == NOBODY or registry == null or _same_side(truth, viewer):
		return truth
	return registry.get_by_id(cover_id)


## Server: [param by]'s sensors swept [param other] (Ship.sensor_check).
static func scanned(by: Ship, other: SpaceObject) -> void:
	if by.sensor == null or by.sensor.leak_sensitive <= 0.0 or other.transponder == null:
		return
	if _outsider(by, other) and other.transponder.leaks_to(by.sensor, by.global_position):
		other.transponder.blow("scanned by %s" % by.name)


## Server: a shot of [param shooter]'s hit [param target] (ShotField).
static func attacked(shooter: Ship, target: SpaceObject) -> void:
	if shooter.transponder and _outsider(target, shooter):
		shooter.transponder.blow("you attacked %s" % target.name)


## Server: [param ship] docks with [param carrier], both still in space. Unseen
## with a ship of its own side, its cover is as good as new; seen, it is blown,
## until the next time. A stranger's dock changes nothing.
static func docked(ship: Ship, carrier: Ship) -> void:
	var t := ship.transponder
	if t == null or t.cover_faction_id == NOBODY or not _same_side(ship.faction, carrier.faction):
		return
	var witness := _witness(ship, carrier)
	if witness:
		t.blow("%s saw you dock with %s" % [witness.name, carrier.name])
	else:
		t.blown = false


## Server: [param ship] picks up cargo from [param container] (DumpedCargo). Returns what to
## tell its crew along with what they got; "" when nobody saw, or it has no cover to lose.
static func collected(ship: Ship, container: SpaceObject) -> String:
	if ship.transponder == null or ship.transponder.cover() == NOBODY:
		return ""
	var witness := _witness(ship, container)
	if witness == null:
		return ""
	var why := "%s saw you take the cargo" % witness.name
	ship.transponder.blow(why)
	return "Cover blown: %s" % why


## Server: [param ship] leaves [param carrier]. Call it before anyone is shown
## the ship, so a client is never sent a cover that didn't hold. Returns what
## to tell its pilot, who isn't aboard yet; "" when nobody saw.
static func left(ship: Ship, carrier: Ship) -> String:
	if ship.transponder == null or ship.transponder.cover() == NOBODY \
			or not _same_side(ship.faction, carrier.faction):
		return ""
	var witness := _witness(ship, carrier)
	if witness == null:
		return ""
	var why := "%s saw you leave %s" % [witness.name, carrier.name]
	ship.transponder.blow(why)
	return "Cover blown: %s" % why


## Server: [param crew], just made from [param data], boards [param ship]
## (crew_multiplayer_spawner.gd): gives them their cover, then disguises
## [param data], which Godot sends to every client that knows the ship once the
## spawn function returns. The one place every way aboard goes through.
static func board(crew: Character, ship: Ship, data: Dictionary) -> void:
	var registry := ship.factions if ship else null
	if registry and _same_side(registry.get_by_id(crew.faction_id), ship.faction):
		crew.cover_faction_id = ship.transponder.cover() if ship.transponder else NOBODY
	# Aboard anyone else's ship they keep the cover they came with.
	data.erase("cover_faction_id")
	data.erase("wing_commander")
	if crew.cover_faction_id == NOBODY:
		return
	data["faction_id"] = crew.shown_faction_id
	data["wing_carrier_id"] = crew.shown_wing_carrier_id
	data["wing"] = crew.shown_wing
	data["rank"] = crew.shown_rank
	for key: String in data.keys():
		if key.begins_with("bb_"):
			data.erase(key)  # What its AI knows; only the server runs it.


## [param from] became [param to], the same ship (ZoneTransfer.move).
static func carry_over(from: Ship, to: Ship) -> void:
	if from.transponder and to.transponder:
		to.transponder.cover_faction_id = from.transponder.cover_faction_id
		to.transponder.blown = from.transponder.blown


static func _same_side(a: Faction, b: Faction) -> bool:
	return a != null and b != null and a.top_faction == b.top_faction


## Whether [param other] is of another side than [param covered]. What has no
## side has nobody to tell.
static func _outsider(other: SpaceObject, covered: SpaceObject) -> bool:
	return other.faction != null and covered.faction != null and not _same_side(other.faction, covered.faction)


## A ship of another side that senses both [param ship] and [param beside], a carrier or a container,
## now, or null. Asked of its sensors, not of detected_ships: a ship just
## launched is in nobody's yet.
static func _witness(ship: Ship, beside: SpaceObject) -> Ship:
	var system := System.find_for(beside)
	for other in system.get_ships() if system else []:
		if not other.is_queued_for_deletion() and _outsider(other, ship) \
				and other.can_sense(ship) and other.can_sense(beside):
			return other
	return null
