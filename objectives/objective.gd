class_name Objective
extends RefCounted
## One order passed down from an issuer (a commander, NPC or player) to the
## characters below it: posted, with slots any eligible character may claim,
## or assigned to one character. Plain data (IDs, not nodes), so saves can keep
## it and it can be sent to clients. Changed only through its ObjectiveBoard.
##
## General objectives (capture a system, maximise trade) and specific ones (buy
## 50 food here, fly this route) are the same record; what differs is the type
## and whether any NPC has behaviour for it. NPCs carry out PATROL, INTERCEPT,
## DOCK (CrewOrders), TRAVEL (NpcTravel), HYPERSPACE_PATROL (HyperspacePatrol) and
## REINFORCE (CommanderReinforce), CARGO_RUN (CargoRun), ESCORT (EscortDuty), RAID (RaidDuty), SCOUT (CommanderRaid)
## and LED_WING (LedWings) so far.

enum Type {
	CAPTURE,
	COLLECT,
	CUSTOM,
	DEFEND,
	DESTROY,
	DISABLE,
	DOCK,
	EXPLORE,
	FORMATION_CHANGE,
	LAUNCH,
	PATROL,
	REACH_LOCATION,
	REPAIR,
	RETREAT,
	TRADE,
	INTERCEPT,  # Not in order: types are sent as numbers, so new ones go at the end.
	MAN_CONSOLE,
	TRAVEL,
	HYPERSPACE_PATROL,
	REINFORCE,
	CARGO_RUN,
	ESCORT,
	RAID,
	SCOUT,
	HOLD_STATION,
	RETURN_TO_POST,
	LED_WING,
	WING_MISSION,
}

## Who it is for: any eligible character (POSTED) or one character (ASSIGNED).
enum Audience { POSTED, ASSIGNED }

## OPEN: slots to claim. FILLED: every slot claimed, being carried out.
## COMPLETED, CANCELLED, EXPIRED: over, takes no claims.
enum State { OPEN, FILLED, COMPLETED, CANCELLED, EXPIRED }

var id := 0
var type := Type.CUSTOM
var description := ""
## Pilot ID of the issuer; 0 when the world itself issues it (a scenario).
var issuer_id := 0
## The side it belongs to. A posting is open to this faction and the factions
## below it, never to the sides above it.
var faction_id := FactionRegistry.NO_FACTION
var audience := Audience.POSTED
## ASSIGNED: the one pilot it is for.
var assignee_id := 0
## How many characters it wants (an assignment has 1).
var slots := 1
## Pilot IDs that have claimed it, in claim order.
var claims: Array[int] = []
## What to do, by type: PATROL has "route" (Array of Vector3, relative to the
## ship "anchor_ship_id" in its frame without scale: PatrolRoute.from_anchor)
## and "system" (the system's name); with "players_only" (true) NPCs may not take it
## (is_for_players; CommanderPatrol.keep_player_patrol_posted).
## A player takes one with "min_rank" (a rank's name) only at that rank or above
## (rank_allows), and none with "npcs_only". INTERCEPT has "position" (where the side last
## saw the contact: from "body", System.body_at; a point in system space without
## one), "contact_ship_id", "anchor_ship_id" (the issuer's ship) and "system". MAN_CONSOLE (a commander's order, assigned):
## "ship_id" and "console" (its path from that ship); a standing order until
## cancelled (CrewConsoles). TRAVEL (assigned for now): "destination" (a
## system's name) and optionally "via_gate_id" (the gate to leave by; else the
## nearest); NpcTravel. HYPERSPACE_PATROL (a commander's posting) has
## "anchor_ship_id" (its carrier) and "system" (home, the carrier's system):
## out along each tachyon beam from that system's beacon and back; HyperspacePatrol.
## REINFORCE (a commander's posting) has "anchor_ship_id" (its carrier), "home"
## (the carrier's system) and "system" (the one to help); CommanderReinforce.
## CARGO_RUN (assigned): a station's own shuttle carries "units" of "good" from
## station "from_id" (in "from_system") to "to_id" ("to_system"), one of them its
## home "anchor_ship_id" (in "system"), within "buy_limit" and "sell_floor"; and how
## far it is: "step", "craft_id", "craft_type", "due", "sold", "spent", "earned"
## (CargoRun.assign), "shelter" (CargoRun.find_way_home), and while it runs from a
## threat "alarm", "refuge_id" and the like (CargoAlarm). "company_id": a trading
## company's (CompanyTrade), between any two stations.
## ESCORT (a posting its pilots claim as it is made) has "charge_id" (the ship to
## stay beside), "anchor_ship_id" (their home, and where it ends), "system", "places"
## (its pilots' IDs, by place in the formation), and once over "ended" (why) and
## "got_home"; EscortDuty.
## RAID (a posting its pilots claim as it is made) has "prey_id" (the cargo ship),
## "anchor_ship_id" (their carrier), "system" (hyperspace), "beacon" and "out" (where the
## prey is bound, and the way back along the beam), "places" (its pilots' IDs; the first
## keeps to the prey), "sent" (how many went), "since" and "seen" (ticks), "seen_at" and
## "seen_speed" (where, and how fast toward the beacon), and once over
## "ended" (why), "hurt" (pilots too damaged to go on),
## "turned" (those that had to turn back before the gate); RaidDuty.
## SCOUT (claimed the same way) has "anchor_ship_id", "system", "beacon", "out" and
## "position" (where to watch the beam from); CommanderRaid.
## RETURN_TO_POST (assigned to a ship's helm): "anchor_ship_id", the ship to take back to
## its post (ShipPost); completed once there. Nothing gives it yet.
## LED_WING (claimed the same way) has "wing_id" (LedWing), "anchor_ship_id" (its pilots' home),
## "system" and "places" as ESCORT, and "charge_id" (the leader's ship, or with "aboard" the
## station or carrier they are aboard), and "paid" (the pilots who had their first wages); LedWings.
## WING_MISSION (claimed by players; WingMissions) has "kind" ("patrol" or "escort"), "anchor_ship_id" (the
## base) and "system", a patrol "route" and "minutes" and an escort "charge_id" (the cargo ship); "min_rank"
## until somebody leads it, then "leader" (their name with title, is_led), "pilots" (how many are in the wing, NPCs too), "players" and "since" (who is in
## it, and the tick each joined), and once under way "started" and "ends" (ticks) and "paid_for" (how often
## its players were paid).
## TRADE with units (a goods contract, ObjectiveBoard.post_delivery) has "good"
## (its content ID) and "station_id" (where to).
var params := {}
var state := State.OPEN
## Server: the tick it was put on the board, or a slot last reopened (NPCs leave
## that to players for a while, CrewOrders.claim_posted). Not sent or saved: a world just loaded
## has nobody in it to wait for.
var posted_tick := 0
## The server tick it expires at; 0 for never.
var expires_tick := 0
## Credits it pays: a goods contract for each unit delivered, anything else in
## all, shared by those who claimed it when it is completed. Held in escrow
## from when it is posted (ObjectiveBoard.post_rewarded). 0: none.
var reward := 0
## The account that put the reward up, and gets back what isn't earned.
var payer_account_id := 0
## A goods contract: units wanted, and brought so far. 0: not a contract.
var units := 0
var delivered := 0
## Mercenary work: any side not hostile to the poster's may take it.
var open_to_outsiders := false


## This objective as plain data (to send to a client; later, to save).
func to_data() -> Dictionary:
	return {"id": id, "type": type, "description": description, "issuer_id": issuer_id,
		"faction_id": faction_id, "audience": audience, "assignee_id": assignee_id, "slots": slots,
		"claims": Array(claims), "params": params.duplicate(true), "state": state,
		"expires_tick": expires_tick, "reward": reward, "payer_account_id": payer_account_id,
		"units": units, "delivered": delivered, "open_to_outsiders": open_to_outsiders}


## An objective from [method to_data] output.
static func from_data(data: Dictionary) -> Objective:
	var o := Objective.new()
	o.id = data.get("id", 0)
	o.type = data.get("type", Type.CUSTOM)
	o.description = data.get("description", "")
	o.issuer_id = data.get("issuer_id", 0)
	o.faction_id = data.get("faction_id", FactionRegistry.NO_FACTION)
	o.audience = data.get("audience", Audience.POSTED)
	o.assignee_id = data.get("assignee_id", 0)
	o.slots = data.get("slots", 1)
	o.claims.assign(data.get("claims", []))
	o.params = data.get("params", {}).duplicate(true)
	o.state = data.get("state", State.OPEN)
	o.expires_tick = data.get("expires_tick", 0)
	o.reward = data.get("reward", 0)
	o.payer_account_id = data.get("payer_account_id", 0)
	o.units = data.get("units", 0)
	o.delivered = data.get("delivered", 0)
	o.open_to_outsiders = bool(data.get("open_to_outsiders", false))
	return o


## True when it is over and takes no more claims.
func is_closed() -> bool:
	return state in [State.COMPLETED, State.CANCELLED, State.EXPIRED]


## Whether it is a goods contract: paid per unit delivered, nobody claims it.
func is_contract() -> bool:
	return units > 0


## Units a goods contract still wants.
func units_left() -> int:
	return maxi(0, units - delivered)


## Whether player [param c] has the rank this asks for ("min_rank"), if any.
func rank_allows(c: Character) -> bool:
	var need: String = params.get("min_rank", "")
	if need.is_empty():
		return true
	var at := c.faction.get_ranks().find(need) if c and c.faction else -1
	return at >= 0 and c.rank >= at


## Whether player [param c] is shown this at all: what their rank lets them take, and a wing mission nobody
## leads yet, so they learn of it before they can join (owner, 2027-01-01).
func is_shown_to(c: Character) -> bool:
	return rank_allows(c) or (type == Type.WING_MISSION and not is_led())


## Whether only players may claim it (ObjectiveBoard.claim). In params, which saves and
## clients get whole.
func is_for_players() -> bool:
	return params.get("players_only", false)


## Whether it is a wing mission somebody leads, which anyone of the side may join.
func is_led() -> bool:
	return params.get("leader", "") != ""


func open_slots() -> int:
	return maxi(0, slots - claims.size())


func _to_string() -> String:
	return "Objective %d (%s, %s, %d/%d)" % [id, Type.keys()[type], State.keys()[state],
			claims.size(), slots]
