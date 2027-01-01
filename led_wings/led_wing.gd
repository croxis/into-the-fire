class_name LedWing
extends RefCounted
## A wing somebody leads for one flight: plain data, by ID (WorldState.led_wings), as saves
## keep it. LedWings holds its rules and alone changes it. Not one of a carrier's air group
## (AirGroups): those are where pilots belong.

var id := 0
## The leader's faction as they summoned it.
var faction_id := FactionRegistry.NO_FACTION
## The ship ID of the station or carrier its NPC pilots come from and go home to.
var base_id := 0
## The WING_MISSION it flies (WingMissions); 0: summoned.
var objective_id := 0
var leader_pilot_id := 0
## The account its NPC pilots' wages come from.
var payer_account_id := 0
## Game time until the next wages are due, counted from the first launch.
var seconds_to_pay := 0.0
## How long its leader has been away.
var leader_away_seconds := 0.0
## The pilot IDs of everyone else in it: first the NPCs, who hold its LED_WING order, then
## the players who joined.
var members: Array[int] = []
## Pilot ID -> what they were told, for those told something else than the rest; 0 -> what the whole
## wing was last told, which goes for whoever joins later too. Without either: form up.
var orders: Dictionary[int, WingOrder] = {}
## On a mission: pilot ID -> how long (s) they have led it, flying. Whoever has left it since is still here:
## the leader's merit is split by all of it.
var led: Dictionary[int, float] = {}


## What [param pilot_id] was last told.
func given_to(pilot_id: int) -> WingOrder:
	var given: WingOrder = orders.get(pilot_id, orders.get(0))
	return given if given else WingOrder.new()


## The same as a LedWings.Order.
func order_of(pilot_id: int) -> LedWings.Order:
	return given_to(pilot_id).kind


## Tells [param pilot_id] (0: everybody, whatever each was told before).
func tell(pilot_id: int, order: WingOrder) -> void:
	if pilot_id == 0:
		orders.clear()
	orders[pilot_id] = order


## Puts [param order] in place of the one kept for [param key], 0 being the whole wing's: those told
## something else keep theirs.
func tell_one(key: int, order: WingOrder) -> void:
	orders[key] = order


## Those whom the order kept for [param pilot_id] is for (0: all with none of their own).
func told_by(pilot_id: int) -> Array[int]:
	if pilot_id:
		return [pilot_id]
	return members.filter(func(id: int) -> bool: return not orders.has(id))


func remove(pilot_id: int) -> void:
	members.erase(pilot_id)
	orders.erase(pilot_id)
