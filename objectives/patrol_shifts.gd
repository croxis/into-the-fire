class_name PatrolShifts
extends Node
## Server: patrol pay (economy slice 7b, #35; owner 2026-12-22: no military
## salary, characters earn by objectives). A pilot who holds a PATROL claim and
## is out in a small craft works 5-minute shifts of game time (netfox ticks:
## a world paused while empty stops them).
##
## - Waypoints: the shift marks the route's next waypoint (Purse.patrol, drawn
##   by ContactBrackets), starting at the one nearest the pilot. Coming within
##   HIT_RADIUS of it is a hit, and the mark moves on. Reaching another
##   waypoint first is a hit too, but breaks the run in order, and the mark
##   goes on from there. A waypoint counts again only once left and reached
##   anew, one hit a check, and only in the anchor's own zone.
## - Pay, at the end of a shift: PAY_PER_HIT a hit, x 1.5 for an unbroken run
##   of 2 or more; no hits, no pay. The posting's anchor (the carrier or
##   station patrolled round) pays from its operating fund, whole or not at
##   all: one that can't cover it pays nothing, and the pilot is told. An NPC's
##   shift costs the same, sunk: its wage, upkeep (owner).
## - An NPC's new shift starts at once while its claim is kept. A player's patrol is
##   over: its claim is released, and they take no other until they have been aboard a
##   capital ship or station (must_dock; owner, 2026-12-27).
## - Dropping the claim, or docking, ends the shift unpaid; a drop needs no docking.
## - A player's hyperspace patrol (HyperspacePatrol.keep_player_patrol_posted; owner,
##   2026-12-28) has no time limit: its marks are the circuit's points, in hyperspace,
##   one after the other, PAY_PER_HIT each. It is over, and paid, at the last, and they
##   dock as after any patrol. Leaving the ship or dropping the claim ends it unpaid.
## - Promotion (owner, 2026-12-28): a player below their faction's promotion_rank who
##   reaches promotion_waypoints in one patrol has it once they dock after it
##   (WorldState.promotions).
## - Not saved: a shift under way when the server stops is lost (5 minutes at
##   most), and who must dock. Numbers are placeholders (owner: 25 cr a hit).
##
## A child of Galaxy (Galaxy.patrol_shifts); tests drive it with check(tick).

const SHIFT_SECONDS := 300
## How near a waypoint counts as reaching it, in metres.
const HIT_RADIUS := 1000.0
const PAY_PER_HIT := 25
const UNBROKEN_BONUS := 0.5
## How often it checks, in ticks (a fighter at 2.5 km/s moves 420 m in 10).
const CHECK_TICKS := 10

var _galaxy: Galaxy
var _shifts := {}  # Pilot ID -> Shift.
## Pilot ID -> whether it earned them a promotion: a player whose patrol is over and who
## hasn't docked since.
var _to_dock := {}
var _last_check := -CHECK_TICKS


class Shift:
	var objective_id := 0
	var ends_tick := 0
	var hits := 0
	var unbroken := true
	var next := 0
	var inside := []  # The waypoints it was within at the last check: no new hit there.
	var anchor_ship_id := 0
	var point := Vector3.ZERO  # The next waypoint, relative to the anchor.
	var circuit: Array[Vector3] = []  # A hyperspace patrol's points, there; else empty.


func _init(galaxy: Galaxy) -> void:
	name = "PatrolShifts"
	_galaxy = galaxy


func _process(_delta: float) -> void:
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server() and _galaxy.has_world() \
			and NetworkTime.tick - _last_check >= CHECK_TICKS:
		_last_check = NetworkTime.tick
		check(NetworkTime.tick)


## At [param tick]: starts, counts, pays and ends shifts.
func check(tick: int) -> void:
	var working := {}
	var over := {}  # Pilot ID -> the Objective: players whose patrol ends now.
	var people := {}  # Pilot ID -> Character, found once a check, only if anyone patrols or must dock.
	if not _to_dock.is_empty():
		people = _characters()
		for pilot_id: int in _to_dock.keys():
			var c: Character = people.get(pilot_id)
			if c and _is_aboard(c):
				if _to_dock[pilot_id]:
					_promote(c)
				_to_dock.erase(pilot_id)
	for o in _galaxy.state.objectives.all():
		if o.is_closed() or o.claims.is_empty():
			continue
		if o.type == Objective.Type.HYPERSPACE_PATROL and o.is_for_players():
			if people.is_empty():
				people = _characters()
			_check_circuit(o, people, working, over)
			continue
		if o.type != Objective.Type.PATROL:
			continue
		var patrol := CrewOrders.patrol_of(_galaxy, o)
		if patrol.is_empty():
			continue
		if people.is_empty():
			people = _characters()
		var zone := System.find_for(patrol.anchor)
		for pilot_id: int in o.claims:
			var c: Character = people.get(pilot_id)
			var ship := c.current_ship if c else null
			if ship == null or _is_aboard(c) or System.find_for(ship) != zone:
				continue  # Not out (waiting to launch, docked, elsewhere): no shift.
			working[pilot_id] = true
			var s: Shift = _shifts.get(pilot_id)
			if s == null or s.objective_id != o.id:
				s = _start(o, tick, ship, patrol)
				_shifts[pilot_id] = s
			_count(s, ship, patrol)
			if tick >= s.ends_tick:
				var said := _settle(c, s, patrol.anchor)
				if c.is_player():
					over[pilot_id] = [o, _earns_promotion(c, s.hits)]
					if _can_be_promoted(c) and not over[pilot_id][1]:
						said += ". Reach %d waypoints in a patrol to be promoted" % c.faction.promotion_waypoints
					ship.comms.tell(said + ". Dock to take another patrol")
				s.ends_tick = tick + SHIFT_SECONDS * NetworkTime.tickrate
				s.hits = 0
				s.unbroken = true
	for pilot_id: int in over:
		_shifts.erase(pilot_id)
		_to_dock[pilot_id] = over[pilot_id][1]
		_galaxy.state.objectives.release((over[pilot_id][0] as Objective).id, pilot_id)
	for pilot_id: int in _shifts.keys():
		if not working.has(pilot_id):
			_shifts.erase(pilot_id)  # Dropped, docked or gone: unpaid.


## Counts and ends the circuits of the players flying hyperspace patrol [param o].
func _check_circuit(o: Objective, people: Dictionary, working: Dictionary, over: Dictionary) -> void:
	var home: String = o.params.get("system", "")
	var anchor := CrewOrders.ship_by_id(_galaxy, home, o.params.get("anchor_ship_id", 0))
	if anchor == null:
		return
	for pilot_id: int in o.claims:
		var c: Character = people.get(pilot_id)
		var ship := c.current_ship if c else null
		if ship == null or _is_aboard(c):
			continue
		var s: Shift = _shifts.get(pilot_id)
		if s == null or s.objective_id != o.id:
			s = Shift.new()
			s.objective_id = o.id
			s.anchor_ship_id = anchor.ship_id
			s.circuit = HyperspacePatrol.circuit(_galaxy, home)
			if s.circuit.is_empty():
				continue
			s.point = s.circuit[0]
			_shifts[pilot_id] = s
		working[pilot_id] = true
		if System.find_for(ship) != _galaxy.zones.hyperspace() or ship.global_position.distance_to(s.point) > HIT_RADIUS:
			continue
		s.hits += 1
		s.next += 1
		if s.next < s.circuit.size():
			s.point = s.circuit[s.next]
			continue
		s.unbroken = false  # No bonus: the points are only counted in order.
		over[pilot_id] = [o, false]
		ship.comms.tell(_settle(c, s, anchor) + ". Dock to take another patrol")


## Whether [param o] is a patrol a player takes only once docked after their last.
static func waits_for_docking(o: Objective) -> bool:
	return o.type == Objective.Type.PATROL or o.type == Objective.Type.HYPERSPACE_PATROL and o.is_for_players()


static func _can_be_promoted(c: Character) -> bool:
	return c.faction != null and c.faction.promotion_rank != "" \
			and c.rank < c.faction.get_ranks().find(c.faction.promotion_rank)


static func _earns_promotion(c: Character, hits: int) -> bool:
	return _can_be_promoted(c) and hits >= c.faction.promotion_waypoints


## [param c] has docked after the patrol that earned it.
func _promote(c: Character) -> void:
	if not _can_be_promoted(c):
		return
	var title := c.faction.promotion_rank
	c.rank = c.faction.get_ranks().find(title)
	_galaxy.state.promote(c.get_player_id(), c.faction.resource_name, title)
	_galaxy.saver.note_promotion(c)
	ShipLaunch.tell(c.current_ship, c, "You are promoted to %s: hyperspace patrols are open to you" % title)
	Log.log([c.name, " is promoted to ", title], Log.MessageType.INFO)


## What [param c]'s client is shown of their shift: {objective_id, anchor_ship_id,
## point (the next waypoint, relative to it), next, hits, unbroken, ends_tick},
## or {} with none. A circuit's has no ends_tick, but "hyperspace" (point is a place
## there) and "total", its points.
func status_of(c: Character) -> Dictionary:
	var s: Shift = _shifts.get(c.pilot_id) if c else null
	if s == null:
		return {}
	if not s.circuit.is_empty():
		return {"objective_id": s.objective_id, "anchor_ship_id": s.anchor_ship_id, "point": s.point,
				"next": s.next, "hits": s.hits, "total": s.circuit.size(), "hyperspace": true}
	return {"objective_id": s.objective_id, "anchor_ship_id": s.anchor_ship_id, "point": s.point,
			"next": s.next, "hits": s.hits, "unbroken": s.unbroken, "ends_tick": s.ends_tick}


## Whether [param c]'s last patrol is over and they must dock before they take another.
func must_dock(c: Character) -> bool:
	return c != null and _to_dock.has(c.pilot_id) and not _is_aboard(c)


## Whether [param c] is aboard a capital ship or station: not out in a small craft.
static func _is_aboard(c: Character) -> bool:
	return c.current_ship != null and (c.current_ship.is_capital or c.current_ship.is_station)


## Every living character in the world, by pilot ID.
func _characters() -> Dictionary:
	var out := {}
	for c: Character in _galaxy.zones.characters():
		if not c.is_queued_for_deletion():
			out[c.pilot_id] = c
	return out


## Pilot [param pilot_id]'s ship was destroyed: a promotion they hadn't docked for goes
## with it (a military pilot comes back as the same one).
func lost(pilot_id: int) -> void:
	if _to_dock.has(pilot_id):
		_to_dock[pilot_id] = false


## The world ended: its shifts go with it.
func forget_world() -> void:
	_shifts.clear()
	_to_dock.clear()


## What [param hits] earn, unbroken or not.
static func pay_for(hits: int, unbroken: bool) -> int:
	var pay := hits * PAY_PER_HIT
	if unbroken and hits >= 2:
		pay += roundi(pay * UNBROKEN_BONUS)
	return pay


func _start(o: Objective, tick: int, ship: Ship, patrol: Dictionary) -> Shift:
	var s := Shift.new()
	s.objective_id = o.id
	s.ends_tick = tick + SHIFT_SECONDS * NetworkTime.tickrate
	s.anchor_ship_id = (patrol.anchor as Ship).ship_id
	var route: Array[Vector3] = patrol.route
	var local := PatrolRoute.anchor_frame(patrol.anchor).affine_inverse() * ship.global_position
	for i in route.size():
		if local.distance_to(route[i]) < local.distance_to(route[s.next]):
			s.next = i
	s.point = route[s.next]
	return s


## A hit if [param ship] has come to the next waypoint, or to another (out of
## order): one it wasn't within at the last check.
func _count(s: Shift, ship: Ship, patrol: Dictionary) -> void:
	var route: Array[Vector3] = patrol.route
	var local := PatrolRoute.anchor_frame(patrol.anchor).affine_inverse() * ship.global_position
	var now := []
	for i in route.size():
		if local.distance_to(route[i]) <= HIT_RADIUS:
			now.append(i)
	var reached := now.filter(func(i: int) -> bool: return i not in s.inside)
	s.inside = now
	if reached.is_empty():
		return
	var i: int = s.next if s.next in reached else reached[0]
	if i != s.next:
		s.unbroken = false
	s.hits += 1
	s.next = (i + 1) % route.size()
	s.point = route[s.next]


## Pays [param c] for [param s] from [param anchor]'s fund. What a player is told of it.
func _settle(c: Character, s: Shift, anchor: Ship) -> String:
	var pay := pay_for(s.hits, s.unbroken)
	if pay <= 0:
		return "Patrol over: no waypoints reached, no pay"
	var ledger := _galaxy.state.economy.ledger
	var fund := ledger.account(Account.Owner.STATION, anchor.ship_id, Account.FUND_OPERATING) \
			if ledger.has_account(Account.Owner.STATION, anchor.ship_id, Account.FUND_OPERATING) else null
	if fund == null or fund.balance < pay:
		Log.log([anchor.name, " can't pay ", c.name, "'s patrol shift (", pay, " cr)"], Log.MessageType.WARNING)
		return "Patrol over: %s can't pay you for it (%d cr)" % [anchor.name, pay]
	if c.is_player():
		ledger.transfer(fund, _galaxy.state.economy.wallet_of(c), pay, "patrol shift")
	else:
		ledger.sink(fund, pay, "patrol wage")
	return "Patrol over: %d waypoints, %d cr from %s" % [s.hits, pay, anchor.name]
