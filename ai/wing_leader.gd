class_name WingLeader
extends RefCounted
## Server: how an NPC leads a wing on a mission (#117; owner, 2026-12-30), without nodes of its own: the
## lead-wing tree (ai/trees/lead_wing.tres) calls this twice a second. Taking a mission: WingMissions.take_as_npc.
##
## It gives a player's own orders, by LedWings.give_order, and obeys those to the whole wing itself (WingDuty).
## Four rules, no plans:
##
## - Half the wing lost: home.
## - A patrol: form up on the way; attack a hostile that comes near, or, with several, engage at will.
## - An escort: cover the cargo ship throughout. They fly beside it and fight within EscortDuty.LEASH of it,
##   so attacking would only draw them away.
## - Somebody badly hit, with a hostile near: the nearest sound wingman covers them until it is over.
##
## Hold here is never given: nothing in these rules needs it.

## Below this part of its hull a ship is badly hit. Below doctrine's retreat line it goes home instead.
const BADLY_HIT := 0.5
## A hostile they are after is near until it is this many times further off, or they would be told to form
## up and to attack in turn.
const LET_GO := 1.5
## How long (s) the wing fights on with no hostile near: sensors lose one now and then for a moment. Less than
## LedWings.LOST_SECONDS, after which an attack's target counts as gone.
const LOST_FOR := 3.0


## The wing NPC [param c] leads on a mission, or null.
static func wing_of(c: Character, galaxy: Galaxy) -> LedWing:
	if c == null or galaxy == null or c.is_player():
		return null
	var w := galaxy.led_wings.led_by(c.pilot_id)
	return w if w and w.objective_id and c.current_ship else null


## Whether half of [param w] or more is lost: of the NPC pilots it set out with, those shot down or gone home
## damaged, less the players out flying with it, who fight as well. Those a leader sent home aren't lost.
static func half_is_lost(galaxy: Galaxy, w: LedWing) -> bool:
	var order := galaxy.led_wings.order_of(w)
	if order == null:
		return false
	var left := order.claims.size()
	for id in w.members:
		var c := galaxy.zones.character_by_pilot_id(id)
		if c and c.is_player() and not LedWings.is_away(c):
			left += 1
	return left * 2 <= (order.params.get("places", []) as Array).size() - int(order.params.get("sent_home", 0))


## The hostiles near [param w], nearest first: seen by [param c]'s side in their system, within the
## doctrine's intercept_range of any of its ships, and on a patrol no further from the base than the patrol
## may be flown (LedWings.RANGE), so nobody is led away from it. A neutral one counts once it has hit any of them.
static func hostiles_near(c: Character, galaxy: Galaxy, w: LedWing) -> Array[Ship]:
	var out: Array[Ship] = []
	var doctrine := c.faction.get_doctrine() if c.faction else null
	var system := System.find_for(c.current_ship)
	if doctrine == null or system == null:
		return out
	var near := doctrine.intercept_range
	if is_attacking(w):
		near *= LET_GO
	var ours := _ships_of(galaxy, w, system)
	var base := CrewOrders.ship_by_id(galaxy, String(system.name), w.base_id) \
			if galaxy.led_wings.missions.leads_patrol(c) else null
	var away: Dictionary[Ship, float] = {}
	for seen in Engagement.seen_by_side(c, galaxy):
		if System.find_for(seen) != system:
			continue
		var nearest := INF
		for ship in ours:
			nearest = minf(nearest, ship.global_position.distance_to(seen.global_position))
		if nearest > near or not (Hostility.hostile_to(c, seen, system.arena)
				or ours.any(func(ship: Ship) -> bool: return Hostility.hit_first(c, ship, seen))) \
				or (base and base.global_position.distance_to(seen.global_position) > LedWings.RANGE):
			continue
		away[seen] = nearest
		out.append(seen)
	out.sort_custom(func(a: Ship, b: Ship) -> bool: return away[a] < away[b])
	return out


## Whether the whole of [param w] is told to fight.
static func is_attacking(w: LedWing) -> bool:
	return w.order_of(0) in [LedWings.Order.ATTACK, LedWings.Order.ENGAGE_AT_WILL]


## Tells the whole wing to fight [param hostiles]: all of them attack the only one; with several each takes
## their own, and goes on so when one is left. So too with one that is hostile only to a wingman it hit: the
## leader can't have it attacked (LedWings._cant_target), but whoever it hit fights back.
static func attack(c: Character, galaxy: Galaxy, w: LedWing, hostiles: Array[Ship]) -> void:
	if hostiles.size() == 1 and w.order_of(0) != LedWings.Order.ENGAGE_AT_WILL \
			and Hostility.hostile_to(c, hostiles[0], System.find_for(hostiles[0]).arena):
		tell(c, galaxy, w, LedWings.Order.ATTACK, 0, hostiles[0])
	else:
		tell(c, galaxy, w, LedWings.Order.ENGAGE_AT_WILL)


## Gives [param order], unless it is what they were last told: everybody in the wing who is a player reads it.
static func tell(c: Character, galaxy: Galaxy, w: LedWing, order: LedWings.Order, pilot_id := 0,
		target: Ship = null) -> void:
	var now: WingOrder = w.orders.get(pilot_id)
	if now == null and pilot_id == 0:
		now = WingOrder.new()  # Nobody was told anything yet: form up.
	if now and now.kind == order and now.target_id == (target.ship_id if target else 0):
		return
	galaxy.led_wings.give_order(c, order, pilot_id, target.ship_id if target else 0)


## Has a wingman cover each of [param w] who is badly hit with a hostile near, and those whose ship needs it
## no more do as the rest again. On an escort nobody covers its leader: to cover them means the cargo ship there.
static func cover_badly_hit(c: Character, galaxy: Galaxy, w: LedWing) -> void:
	var hurt: Dictionary[int, Ship] = {}  # By ship ID.
	var escorts := galaxy.led_wings.missions.charge_for(w) != null
	for ship in _ships_of(galaxy, w, System.find_for(c.current_ship)):
		if _is_badly_hit(ship) and not (escorts and ship == c.current_ship):
			hurt[ship.ship_id] = ship
	var covering := w.orders.keys().filter(func(id: int) -> bool:
			return id != 0 and w.orders[id].kind == LedWings.Order.COVER)
	if hurt.is_empty() and covering.is_empty():
		return  # Most of the time. Looking for hostiles is what costs.
	var hostiles := hostiles_near(c, galaxy, w)
	for ship_id: int in hurt.keys():
		if not _needs_cover(c, hurt[ship_id], hostiles):
			hurt.erase(ship_id)
	for id: int in covering:
		var helper := galaxy.zones.character_by_pilot_id(id)
		# Without a target it is their leader they cover (LedWings.give_order).
		var ship_id := w.orders[id].target_id if w.orders[id].has_target() else c.current_ship.ship_id
		if hurt.has(ship_id) and helper and not _is_badly_hit(helper.current_ship):
			hurt.erase(ship_id)  # Seen to.
		else:
			galaxy.led_wings.rejoin(w, id)
	for ship: Ship in hurt.values():
		var helper := _nearest_sound(c, galaxy, w, ship)
		if helper:
			tell(c, galaxy, w, LedWings.Order.COVER, helper.pilot_id, ship)


static func _needs_cover(c: Character, ship: Ship, hostiles: Array[Ship]) -> bool:
	return _is_badly_hit(ship) and hostiles.any(func(h: Ship) -> bool:
			return h.global_position.distance_to(ship.global_position) <= c.faction.get_doctrine().intercept_range)


static func _is_badly_hit(ship: Ship) -> bool:
	return ship != null and ship.max_health > 0 and float(ship.health) / ship.max_health < BADLY_HIT


## The NPC wingman nearest to [param ship] in its system who isn't badly hit and has no order of their own, or null.
static func _nearest_sound(c: Character, galaxy: Galaxy, w: LedWing, ship: Ship) -> Character:
	var best: Character = null
	var nearest := INF
	for id in w.members:
		var mate := galaxy.zones.character_by_pilot_id(id)
		if mate == null or mate.is_player() or mate.current_ship == ship or not _is_out(mate, System.find_for(ship)) \
				or _is_badly_hit(mate.current_ship) or w.orders.has(id):
			continue
		var d := mate.current_ship.global_position.distance_to(ship.global_position)
		if d < nearest:
			best = mate
			nearest = d
	return best


## The ships of everybody in [param w], its leader's too, out flying in [param system].
static func _ships_of(galaxy: Galaxy, w: LedWing, system: System) -> Array[Ship]:
	var out: Array[Ship] = []
	for id: int in [w.leader_pilot_id] + w.members:
		var c := galaxy.zones.character_by_pilot_id(id)
		if c and _is_out(c, system):
			out.append(c.current_ship)
	return out


static func _is_out(c: Character, system: System) -> bool:
	return not LedWings.is_away(c) and not c.current_ship.is_queued_for_deletion() \
			and System.find_for(c.current_ship) == system
