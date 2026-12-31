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
## The mission it flies (slice 7); 0: summoned.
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
## Pilot ID -> LedWings.Order, for those told anything but to form up. Not saved until slice 6
## (led_wing_orders): only a player can hold one, told to go home and still there.
var orders: Dictionary[int, int] = {}


## What [param pilot_id] was last ordered.
func order_of(pilot_id: int) -> int:
	return orders.get(pilot_id, LedWings.Order.FORM_UP)


func remove(pilot_id: int) -> void:
	members.erase(pilot_id)
	orders.erase(pilot_id)
