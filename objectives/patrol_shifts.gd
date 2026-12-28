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
var _to_dock := {}  # Pilot ID -> true: a player whose patrol is over and who hasn't docked since.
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
				_to_dock.erase(pilot_id)
	for o in _galaxy.state.objectives.all():
		if o.type != Objective.Type.PATROL or o.is_closed() or o.claims.is_empty():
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
					over[pilot_id] = o
					ship.comms.tell(said + ". Dock to take another patrol")
				s.ends_tick = tick + SHIFT_SECONDS * NetworkTime.tickrate
				s.hits = 0
				s.unbroken = true
	for pilot_id: int in over:
		_shifts.erase(pilot_id)
		_to_dock[pilot_id] = true
		_galaxy.state.objectives.release((over[pilot_id] as Objective).id, pilot_id)
	for pilot_id: int in _shifts.keys():
		if not working.has(pilot_id):
			_shifts.erase(pilot_id)  # Dropped, docked or gone: unpaid.


## What [param c]'s client is shown of their shift: {objective_id, anchor_ship_id,
## point (the next waypoint, relative to it), next, hits, unbroken, ends_tick},
## or {} with none.
func status_of(c: Character) -> Dictionary:
	var s: Shift = _shifts.get(c.pilot_id) if c else null
	if s == null:
		return {}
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
