class_name WingOrder
extends RefCounted
## What somebody in a led wing was told to do (LedWing.orders): plain data, by ID, as saves keep it.
## LedWings gives and ends it, WingDuty says what it means in flight.

var kind := LedWings.Order.FORM_UP
## The ship to attack or cover, 0 for none: covering, that is the leader. Holding: the station whose bay they
## keep out of, if they hold near one.
var target_id := 0
## The name of the system the target or the place is in.
var system := ""
## Holding: the place, from [member body] (System.body_at), as everything on rails leaves a bare point behind.
var body := &""
var place := Vector3.ZERO

# Known only while running: the server looks again twice a second (LedWings.check).
## Its target is in that system, and the wing's side sees it. Nobody may use the target without this.
var seen := false
var lost_seconds := 0.0
var target_name := ""


static func of(order: LedWings.Order) -> WingOrder:
	var o := WingOrder.new()
	o.kind = order
	return o


## Attack or cover [param ship], in [param where].
static func about(order: LedWings.Order, ship: Ship, where: System) -> WingOrder:
	var o := of(order)
	o.target_id = ship.ship_id
	o.target_name = String(ship.name)
	o.system = String(where.name)
	o.seen = true
	return o


## Hold where [param ship] is now, off the bay of [param station] if that is near.
static func hold_at(ship: Ship, where: System, station: Ship) -> WingOrder:
	var o := of(LedWings.Order.HOLD_HERE)
	o.system = String(where.name)
	o.body = where.body_at(ship.global_position)
	# Over it, so nobody's spot is inside a capital ship its leader flies.
	o.place = ship.global_position + Vector3.UP * ship.visual_radius() - where.body_position(o.body)
	o.target_id = station.ship_id if station else 0
	return o


## Whether it is about a ship that can be lost: attack, or cover somebody but the leader.
func has_target() -> bool:
	return target_id != 0 and kind in [LedWings.Order.ATTACK, LedWings.Order.COVER]
