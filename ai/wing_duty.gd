class_name WingDuty
extends RefCounted
## Server: what the orders of a led wing (LedWings, WingOrder; #115; owner, 2026-12-31) mean to its NPC
## pilots in flight, without nodes of its own: the wing's tree and Engagement call this.
##
## - Form up: beside the leader (EscortDuty), and never fires, whoever shoots at it.
## - Attack: the target, however far off in its system. While nobody sees it, as Cover.
## - Engage at will: any hostile its doctrine lets it take on by itself, then back beside the leader.
## - Cover: beside a ship, or the leader, fighting hostiles within EscortDuty.LEASH of it.
## - Hold here: the same about a place, whether the leader stays or not.
##
## A pilot too damaged goes home whatever the order (the wing's tree, and the fight tree fights no more).


## What NPC [param character] was told in the wing it flies in, or null when it is in none.
static func given_to(character: Character, galaxy: Galaxy) -> WingOrder:
	var held := CrewOrders.held_claim(character, galaxy) if character and galaxy else null
	if held == null or held.type != Objective.Type.LED_WING:
		return null
	var w: LedWing = galaxy.state.led_wings.get(int(held.params.get("wing_id", 0)))
	return w.given_to(character.pilot_id) if w else WingOrder.new()  # Being summoned, or just over.


## The ship [param character] was told to attack if it may shoot at it now: in its system, seen by its
## side and hostile to it, or to the leader for having shot them. Null: none.
static func target_for(character: Character, galaxy: Galaxy, given: WingOrder) -> Ship:
	if given.kind != LedWings.Order.ATTACK:
		return null
	var system := System.find_for(character.current_ship)
	for ship in Engagement.seen_by_side(character, galaxy):
		if ship.ship_id == given.target_id:
			return ship if System.find_for(ship) == system and (Hostility.hostile_to(character, ship, system.arena) \
					or Hostility.hit_first(character, EscortDuty.guards(character, galaxy), ship)) else null
	return null


## The ship [param character] was told to cover, or null: none but the leader, not seen now, or the one it
## flies itself (the whole wing told to cover one of its own).
static func covered_by(character: Character, galaxy: Galaxy, given: WingOrder) -> Ship:
	if given == null or given.kind != LedWings.Order.COVER or not given.has_target() or not given.seen:
		return null
	var ship := CrewOrders.ship_by_id(galaxy, given.system, given.target_id)
	return ship if ship != character.current_ship else null


## Whether [param character] has a place of its own away from the leader: one to hold, or beside a ship to cover.
static func has_post(character: Character, galaxy: Galaxy) -> bool:
	var given := given_to(character, galaxy)
	return given != null and (given.kind == LedWings.Order.HOLD_HERE or covered_by(character, galaxy, given) != null)


## Where [param character] must stay near as it fights: {"system", "at"}, the system null for nowhere, so
## it fights nobody. Empty: anywhere.
static func leash(character: Character, galaxy: Galaxy, given: WingOrder) -> Dictionary:
	match given.kind:
		LedWings.Order.ENGAGE_AT_WILL:
			return {}
		LedWings.Order.ATTACK, LedWings.Order.COVER:
			var ship := covered_by(character, galaxy, given)
			if ship == null:
				ship = EscortDuty.guards(character, galaxy)
			return {"system": System.find_for(ship) if ship else null, "at": ship.global_position if ship else Vector3.ZERO}
		LedWings.Order.HOLD_HERE:
			var where := galaxy.zones.get_system(given.system)
			return {"system": where, "at": where.body_position(given.body) + given.place if where else Vector3.ZERO}
	return {"system": null, "at": Vector3.ZERO}


## The station whose bay those covering [param ship] hold off, or null: itself, the one it is docked at,
## or the one it is near, where a place beside it could be inside the hull.
static func waits_at(ship: Ship) -> Ship:
	if ship.is_station:
		return ship
	return ship.docking.station() if ship.is_docked() else EscortDuty.station_near(ship)
