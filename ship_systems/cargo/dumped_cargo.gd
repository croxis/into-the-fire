class_name DumpedCargo
extends SpaceObjectComponent
## Cargo adrift in a container of its own (#62): what CargoDump drops, and any
## ship with a hold may pick up. The goods are the container's CargoHold's, and
## only move between holds on the server's main thread within one call, so two
## ships never both get them. The container is nobody's: no faction, not marked stolen
## (owner). Whoever paid for the cargo, or a member of the faction that did, picks it up as
## it was; to anyone else it is loot, theirs and at no cost (owner, 2026-12-27 and 28).
##
## It hangs still beside the body it was dropped near (OrbitRails), placed by
## the clock on every machine: no snapshots, no physics. In hyperspace, which has
## no bodies, it stays where it is.
##
## A pilot asks by comms (CommsMenu); an NPC's code calls pick_up. Everyone who
## senses it sees what is in it (get_state).

## Metres from the ship's hull to it, at most (owner, 2026-12-23).
const PICKUP_RANGE := 500.0
## Metres a second past it, at most (owner, 2026-12-23).
const PICKUP_SPEED := 50.0
## Game time until it is gone, goods and all (owner, 2026-12-23: 30 minutes).
const LASTS_SECONDS := 1800.0

## Server: the tick it is gone. -1: LASTS_SECONDS from when it enters the world.
var expires_tick := -1
var _seen: Dictionary[StringName, int] = {}  # Client: what the server says is in it.
var _cover_blown := ""  # Server: what the last pick-up cost the ship that did it (Transponder.collected).


## Before it enters [param system]: [param container], where its position is,
## rides the body it is near, if there is one.
static func hold_beside_body(container: SpaceObject, system: System) -> void:
	var ephemeris := system.ephemeris
	if ephemeris == null or not ephemeris.valid:
		return
	var now := System.seconds_at(NetworkTime.tick + system.ticks_ahead())
	var rails := container.get_component(OrbitRails) as OrbitRails
	rails.body_id = FrameShift.choose_body(ephemeris, &"", container.position, now)
	if rails.body_id != &"":
		rails.offset = container.position - ephemeris.position_of(rails.body_id, now)


func _ready() -> void:
	if not multiplayer.is_server():
		return
	if expires_tick < 0:
		expires_tick = NetworkTime.tick + roundi(LASTS_SECONDS * NetworkTime.tickrate)
	NetworkTime.on_tick.connect(func(_dt: float, tick: int) -> void: server_tick(tick))


## Server, each tick: its time is up.
func server_tick(tick: int) -> void:
	if tick >= expires_tick and not object.is_queued_for_deletion():
		object.leave()  # Not destroyed: nobody shot it.


## Why [param ship] can't pick any of it up now, or "".
func refusal_for(ship: Ship) -> String:
	if object.is_queued_for_deletion() or object.cargo.goods().is_empty():
		return "The cargo is gone"
	if ship == null or ship.is_queued_for_deletion() or System.find_for(ship) != System.find_for(object):
		return "No ship here to pick it up"
	if not ship.cargo.exists():
		return "This ship has no cargo hold"
	if ship.global_position.distance_to(object.global_position) - ship.visual_radius() > PICKUP_RANGE:
		return "Too far from the cargo: come within %d m" % PICKUP_RANGE
	var drift := ship.motion_velocity() - OrbitRails.velocity_of(object, NetworkTime.tick)
	if drift.length() > PICKUP_SPEED:
		return "Too fast: slow to %d m/s beside the cargo" % PICKUP_SPEED
	if not object.cargo.goods().any(func(id: StringName) -> bool: return ship.cargo.units_that_fit(id) > 0):
		return "The hold is full"
	return ""


## Server: [param ship] takes all that fits, what is worth most for its room
## first; once empty it is gone. Returns what it took (good ID -> units), empty
## if refused. Whoever sees it done sees through a hacked transponder (Transponder.collected).
func pick_up(ship: Ship) -> Dictionary[StringName, int]:
	var taken: Dictionary[StringName, int] = {}
	_cover_blown = ""
	if refusal_for(ship) != "":
		return taken
	var ids := object.cargo.goods()
	ids.sort_custom(func(a: StringName, b: StringName) -> bool: return _worth(a) > _worth(b))
	var pilot: Character = null
	for c in ship.get_crew():
		if DockingPolicy.piloted_by(c) == ship:
			pilot = c
	var finder := CargoPayers.wallet_payer(pilot) if pilot and pilot.is_player() else CargoPayers.owner_of(ship)
	for id in ids:
		var units := mini(object.cargo.units(id), ship.cargo.units_that_fit(id))
		if units < 1:
			continue
		taken[id] = units
		for lot in object.cargo.take(id, units):
			ship.cargo.put(lot if CargoPayers.may_sell(lot, pilot) else finder.with(id, lot.units, 0))
	Log.log([ship.name, " picked up ", describe(taken)], Log.MessageType.INFO)
	_cover_blown = Transponder.collected(ship, object)
	if object.cargo.goods().is_empty():
		object.leave()
	return taken


## Server: [param ship]'s pilot asks for it; its players hear what came of it.
func request_from(ship: Ship) -> void:
	var why := refusal_for(ship)
	if why == "":
		why = "Picked up " + describe(pick_up(ship))
		var left := object.cargo.goods()
		if not left.is_empty():
			var units: Dictionary[StringName, int] = {}
			for id in left:
				units[id] = object.cargo.units(id)
			why += ". Hold full, left behind: " + describe(units)
		if _cover_blown != "":
			why = _cover_blown + ". " + why  # One line shows at a time.
	ship.comms.tell(why)


## A client asks for it. The ship is the one its sender flies, whatever they
## claim; a client that hasn't been told of this container gets no answer.
@rpc("any_peer", "call_local", "reliable")
func request_pickup() -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender != 0 and sender != multiplayer.get_unique_id() \
			and not (object.galaxy and object.galaxy.interest.knows(sender, object)):
		return
	var ship := DockingPolicy.piloted_by(sender_character())
	if ship:
		request_from(ship)


## What this machine knows is in it: good ID -> units.
func goods_seen() -> Dictionary[StringName, int]:
	if not _seen.is_empty():
		return _seen
	var out: Dictionary[StringName, int] = {}
	for id in object.cargo.goods():
		out[id] = object.cargo.units(id)
	return out


func get_state() -> Variant:
	return goods_seen()


func apply_state(state: Variant) -> void:
	if state is Dictionary:
		_seen.assign(state)


## [param goods] in words: "120 Water, 30 Foodstuffs".
static func describe(goods: Dictionary[StringName, int]) -> String:
	var parts := PackedStringArray()
	for id in goods:
		var known := Content.registry.get_kind(id) == &"good"  # A mod's good, the mod since removed.
		parts.append("%d %s" % [goods[id], Content.registry.good(id).display_name if known else String(id)])
	return ", ".join(parts)


## Credits per cubic metre at the base price.
func _worth(id: StringName) -> float:
	var good := Content.registry.good(id)
	return good.base_price / object.cargo.unit_volume(id) if good else 0.0
