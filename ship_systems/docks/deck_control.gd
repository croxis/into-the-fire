class_name DeckControl
extends RefCounted
## Server: a carrier's launch and recovery traffic (deck control slice 1, owner
## 2026-11-30). One per ship (Ship.deck), made when first used.
##
## Lanes are the carrier's docking bays (DockingPolicy.bays_of): one ship at a
## time each (B5's main bay, each of the Hyperion's three bays, which launch too).
## A lane is free when nobody is cleared for it, nothing is inside it, and its
## cooldown is over: COOLDOWN_TICKS from when the last ship left its area
## (owner: the cooldown starts after the ship leaves the bay's collision area).
##
## A station's CapitalDocks are lanes too, for capital ships only: each kind of
## ship waits for its own, so a capital waiting never holds up the fighters.
##
## Docking needs a clearance (request_dock): a free lane is reserved for that
## ship, or it waits in a queue, first come first served among those near
## (CLEARANCE_RANGE), granted as lanes free up (update, a few times a second). A clearance lapses after CLEARANCE_TICKS,
## or when its ship is gone or docked. One given to a ship still far out is taken
## back for a near ship that waits, and the far one goes to the front of the
## queue (_take_back, owner 2026-12-27). Launches use a lane only when it is free
## (may_launch_from); a launch that finds no free bay waits in its own queue and
## goes when one is (queue_launch). Waiting ships come first: they are in space.
##
## Controller (slice 2, owner 2026-11-30): with a player seated at a deck
## console (DeckControlCapability), docking waits for their approve (the
## nearest free bay), deny (docking or launching refused DENY_TICKS) or reorder; launches wait for
## approval only while ships wait to dock. Empty or an NPC there: automatic.

## How long a bay stays shut after a ship leaves it (3 s; placeholder).
const COOLDOWN_TICKS := 180
## How long a clearance holds its lane for a ship flying in (2 min; placeholder).
const CLEARANCE_TICKS := 7200
## A capital ship is slow to line up: its clearance holds this long (5 min; placeholder).
const CAPITAL_CLEARANCE_TICKS := 18000
## A bay goes to the first waiting ship within this distance (m), so it isn't
## held through a long flight home; to one farther only when none is, and only
## until one is (_take_back; placeholder).
const CLEARANCE_RANGE := 10000.0
## How long a denied ship's requests are refused (30 s, owner).
const DENY_TICKS := 1800


class Lane:
	var area: Area3D
	var capital := false  # A CapitalDock: for capital ships only.
	var cleared: WeakRef = null  # The Ship cleared to dock here, if any.
	var cleared_until := 0
	var from_afar := false  # Its ship was cleared beyond CLEARANCE_RANGE, and hasn't been within it since.
	var busy := false  # Something was inside at the last update.
	var cool_until := 0

	func cleared_ship() -> Ship:
		var s: Ship = cleared.get_ref() if cleared else null
		return s if s and s.is_inside_tree() and not s.is_queued_for_deletion() else null


var _carrier: Ship
var _lanes: Array[Lane] = []
var _found := false
var _now := 0
var _dock_queue: Array[WeakRef] = []  # Ships waiting for a lane, in order.
var _hold_slots := {}  # Waiting ship's instance id -> the spot it holds at (hold_slot).
var _launch_queue: Array[WeakRef] = []  # Characters waiting to launch, in order.
var _launch_crafts := {}  # Waiting character's instance id -> the stored ship it picked (0: any it may take).
var _denied := {}  # Ship instance id -> the tick its requests are heard again.
var _launch_denied := {}  # Pilot id -> the tick it may ask to launch again.
var _told := {}  # Ship instance id -> hash of the dock status its players last got.


func _init(carrier: Ship) -> void:
	_carrier = carrier


## The small craft lanes' areas, in scene order.
func lanes() -> Array[Area3D]:
	return _areas(false)


## The capital ships' lanes: the station's CapitalDocks, in scene order.
func capital_docks() -> Array[Area3D]:
	return _areas(true)


func _areas(capital: bool) -> Array[Area3D]:
	var out: Array[Area3D] = []
	for lane in _all():
		if lane.capital == capital:
			out.append(lane.area)
	return out


## The lane [param ship] is cleared for, or null.
func cleared_lane(ship: Ship) -> Area3D:
	for lane in _all():
		if lane.cleared_ship() == ship:
			return lane.area
	return null


## Where [param ship] stands in the docking queue: 1 next, 0 not waiting.
func place_in_queue(ship: Ship) -> int:
	_prune(_dock_queue)
	for i in _dock_queue.size():
		if _dock_queue[i].get_ref() == ship:
			return i + 1
	return 0


## How many ships of its kind dock before waiting [param ship]: those cleared now,
## and those in the queue whose turn comes first (_next_to_dock).
func ships_ahead(ship: Ship) -> int:
	var ahead := 0
	for lane in _all():
		if lane.capital == ship.is_capital and lane.cleared_ship():
			ahead += 1
	var by_range := not is_manual()  # A controller goes by the queue they see.
	var near := _is_near(ship)
	var place := place_in_queue(ship) - 1
	for i in _dock_queue.size():
		var other: Ship = _dock_queue[i].get_ref()
		if other == ship or other.is_capital != ship.is_capital:
			continue
		if by_range and _is_near(other) != near:
			ahead += 0 if near else 1
		elif i < place:
			ahead += 1
	return ahead


## Which holding spot [param ship] waits at (AiPilot.hold_off): the lowest no
## other waiting ship has, and the same one for as long as it waits, so a queue
## that moves up doesn't send ships through each other.
func hold_slot(ship: Ship) -> int:
	_prune(_dock_queue)
	var waiting := _dock_queue.map(func(w: WeakRef) -> int: return w.get_ref().get_instance_id())
	for id in _hold_slots.keys():
		if not id in waiting:
			_hold_slots.erase(id)
	var own := ship.get_instance_id()
	if not _hold_slots.has(own):
		var slot := 0
		while slot in _hold_slots.values():
			slot += 1
		_hold_slots[own] = slot
	return _hold_slots[own]


## [param ship] asks to dock: the lane it is cleared for (now or before; asking
## again renews it), else null and it waits in the queue. A free lane goes to
## the first in the queue, so a newcomer never jumps it; of free lanes, the
## nearest.
func request_dock(ship: Ship) -> Area3D:
	if _now < _denied.get(ship.get_instance_id(), 0):
		return null  # Denied a moment ago: not even queued.
	var held := _lane_of(ship)
	if held:
		held.cleared_until = _now + (CAPITAL_CLEARANCE_TICKS if held.capital else CLEARANCE_TICKS)
		return held.area
	if place_in_queue(ship) == 0:
		_dock_queue.append(weakref(ship))
	_grant_docking()
	return cleared_lane(ship)


## [param ship] no longer wants to dock here (its order changed): its
## clearance or place in the queue goes to the next.
func release(ship: Ship) -> void:
	var lane := _lane_of(ship)
	if lane:
		lane.cleared = null
		Log.log([ship.name, " gives up its clearance for ", lane.area.name, " on ", _carrier.name],
				Log.MessageType.INFO)
	for i in range(_dock_queue.size() - 1, -1, -1):
		if _dock_queue[i].get_ref() == ship:
			_dock_queue.remove_at(i)


## A ship was just launched from lane [param area] (the Hyperion's spawner):
## the bay counts as busy at once, so the next launch can't take it before
## physics sees the ship, and its cooldown starts once the ship is clear.
func mark_used(area: Area3D) -> void:
	for lane in _all():
		if lane.area == area:
			lane.busy = true


## Whether a launch may use [param area] now: a lane only when it is free; a
## launch bay that is no lane (a B5 cobra arm), always.
func may_launch_from(area: Node) -> bool:
	for lane in _all():
		if lane.area == area:
			return _free(lane)
	return true


## [param character] waits for a free launch bay, to fly out in the stored ship
## [param craft_id] (0: the first it may take; checked again as it goes,
## ShipLaunch.launch); launched by update. True when added (false when already
## waiting: its pick is updated).
func queue_launch(character: Character, craft_id := 0) -> bool:
	if _now < _launch_denied.get(character.pilot_id, 0):
		return false
	_prune(_launch_queue)
	for w in _launch_queue:
		if w.get_ref() == character:
			_launch_crafts[character.get_instance_id()] = craft_id
			return false
	_launch_queue.append(weakref(character))
	_launch_crafts[character.get_instance_id()] = craft_id
	Log.log([character.name, " waits for a launch bay on ", _carrier.name, " (", _launch_queue.size(),
			" waiting)"], Log.MessageType.INFO)
	return true


## [param character] no longer wants to launch (its order ended aboard).
func cancel_launch(character: Character) -> void:
	_remove(_launch_queue, character)
	_launch_crafts.erase(character.get_instance_id())


## The stored ship [param character] waits to launch in (0: any it may take).
func launch_craft(character: Character) -> int:
	return _launch_crafts.get(character.get_instance_id(), 0)


## The characters waiting to launch who still may, first come first.
func launch_queue() -> Array[Character]:
	_prune(_launch_queue)
	var out: Array[Character] = []
	for w in _launch_queue:
		if _still_waiting(w.get_ref()) == "":
			out.append(w.get_ref())
	return out


## Why [param character] still waits to launch, as players read it; "" when it doesn't.
func launch_wait(character: Character) -> String:
	_prune(_launch_queue)
	for i in _launch_queue.size():
		if _launch_queue[i].get_ref() == character:
			if launch_needs_approval():
				return "Waiting to launch: deck control decides, as ships are waiting to dock"
			return "Waiting to launch: every launch bay is in use" + (". %d ahead of you" % i if i > 0 else "")
	return ""


## Why [param character] may not even wait to launch: the controller said no a moment ago
## (deny_launch). "" when it may.
func launch_denial(character: Character) -> String:
	var ticks: int = _launch_denied.get(character.pilot_id, 0) - _now
	return "deck control turned you down. You can ask again in %d s" % ceili(ticks / 60.0) if ticks > 0 else ""


## How many wait to launch.
func launches_waiting() -> int:
	_prune(_launch_queue)
	return _launch_queue.size()


## Server, a few times a second (Ship._rollback_tick): notes who is inside each
## lane and starts cooldowns, lets lapsed clearances go, grants waiting ships
## their lanes, then launches who waits while a bay is free.
func update(tick: int) -> void:
	_now = tick
	for lane in _all():
		var occupied := _occupied(lane.area)
		if lane.busy and not occupied:
			lane.cool_until = tick + COOLDOWN_TICKS
		lane.busy = occupied
		# A clearance lapses, unless its ship is in the bay by then (slowing to dock).
		var inside := lane.cleared_ship() != null and lane.area.overlaps_body(lane.cleared_ship())
		if lane.cleared_ship() and _is_near(lane.cleared_ship()):
			lane.from_afar = false
		if lane.cleared and (lane.cleared_ship() == null or (tick > lane.cleared_until and not inside)):
			var s: Ship = lane.cleared.get_ref()
			if s and tick > lane.cleared_until and not s.is_queued_for_deletion():
				Log.log([s.name, "'s clearance for ", lane.area.name, " on ", _carrier.name, " lapsed"],
						Log.MessageType.INFO)
			lane.cleared = null
	for d: Dictionary in [_denied, _launch_denied]:
		for k in d.keys():
			if d[k] <= tick:
				d.erase(k)
	_turn_away_hostiles()
	_grant_docking()
	_launch_waiting()
	tell_pilots()
	if controller():
		var shown := view()
		for console in deck_consoles():
			(console.get_capability(DeckControlCapability) as DeckControlCapability).send_view(shown)


## Ships whose side became an enemy since they asked (FactionScores) lose their clearance or their
## place in the queue, and their players are told why: their bay would stay shut until it lapsed.
func _turn_away_hostiles() -> void:
	_prune(_dock_queue)
	var asked: Array[Ship] = []
	asked.assign(_dock_queue.map(func(w: WeakRef) -> Ship: return w.get_ref()))
	for lane in _all():
		if lane.cleared_ship():
			asked.append(lane.cleared_ship())
	for ship in asked:
		var why := DockingPolicy.side_refusal(_carrier, ship)
		if why:
			release(ship)
			forget(ship)  # Or tell_pilots would say at once that there is nothing to say.
			tell(ship, {"state": "refused", "carrier": _carrier.ship_id, "reason": why})


func _grant_docking() -> void:
	_prune(_dock_queue)
	if is_manual():
		return  # The controller approves each.
	for capital: bool in [false, true]:
		_grant_queue(capital)


## Clears the ships of one kind in the queue while a lane of theirs is free, or
## held for a far ship when a near one waits.
func _grant_queue(capital: bool) -> void:
	while true:
		var next := _next_to_dock(capital)
		if next < 0:
			return
		var ship: Ship = _dock_queue[next].get_ref()
		var lane := _free_lane_for(ship)
		if lane == null and _is_near(ship):
			lane = _take_back(capital)
		if lane == null:
			return
		_clear(ship, lane)
		Log.log([ship.name, " cleared to dock on ", _carrier.name, " at ", lane.area.name], Log.MessageType.INFO)


func _clear(ship: Ship, lane: Lane) -> void:
	_remove(_dock_queue, ship)
	lane.cleared = weakref(ship)
	lane.cleared_until = _now + (CAPITAL_CLEARANCE_TICKS if lane.capital else CLEARANCE_TICKS)
	lane.from_afar = not _is_near(ship)


## Takes the clearance of the farthest ship still on its way from beyond
## CLEARANCE_RANGE, and returns its lane, free now; null when there is none. That
## ship goes to the front of the queue. One that has been near keeps its bay, so
## two ships at the edge of the range don't take it from each other.
func _take_back(capital: bool) -> Lane:
	var best: Lane = null
	var farthest := CLEARANCE_RANGE
	for lane in _all():
		var ship := lane.cleared_ship()
		if ship == null or lane.capital != capital or not lane.from_afar or not _usable(lane):
			continue
		var away := ship.global_position.distance_to(_carrier.global_position)
		if away > farthest:
			best = lane
			farthest = away
	if best:
		var ship := best.cleared_ship()
		best.cleared = null
		_dock_queue.push_front(weakref(ship))
		Log.log([ship.name, "'s clearance for ", best.area.name, " on ", _carrier.name,
				" goes to a nearer ship"], Log.MessageType.INFO)
	return best


## Whose turn it is in the docking queue among ships that are [param capital]
## or not: CLEARANCE_RANGE. -1: none of them wait.
func _next_to_dock(capital: bool) -> int:
	var first := -1
	for i in _dock_queue.size():
		var ship: Ship = _dock_queue[i].get_ref()
		if ship.is_capital != capital:
			continue
		if first < 0:
			first = i
		if _is_near(ship):
			return i
	return first


func _is_near(ship: Ship) -> bool:
	return ship.global_position.distance_to(_carrier.global_position) <= CLEARANCE_RANGE


func _free_lane_for(ship: Ship) -> Lane:
	var best: Lane = null
	for lane in _all():
		if lane.capital != ship.is_capital or not _free(lane):
			continue
		if best == null or _closer(ship, lane, best):
			best = lane
	return best


func _closer(ship: Ship, a: Lane, b: Lane) -> bool:
	var p := ship.global_position
	return a.area.global_position.distance_squared_to(p) < b.area.global_position.distance_squared_to(p)


func _launch_waiting() -> void:
	# One a pass: a ship just launched only shows in its bay after a physics
	# step (mark_used covers the Hyperion's bays; B5's arms keep their own state).
	_prune(_launch_queue)
	var waiting := _launch_queue.map(func(w: WeakRef) -> int: return w.get_ref().get_instance_id())
	for id: int in _launch_crafts.keys():
		if not id in waiting:
			_launch_crafts.erase(id)  # Gone from the queue (left, freed): its pick too.
	if _launch_queue.is_empty() or launch_needs_approval():
		return
	# The first that can go: each hangar launches from its own bays (#47), so
	# one waiting for a held main bay mustn't hold up a cobra arm launch behind it.
	for w: WeakRef in _launch_queue.duplicate():
		if _launch(w.get_ref()) != ShipLaunch.NO_FREE_BAY:
			return


## Launches [param c] from the launch queue if it still may: "" when launched
## (or given up, logged), else why it waits (no free bay).
func _launch(c: Character) -> String:
	var galaxy := _carrier.galaxy
	var why := _still_waiting(c)
	if why == "":
		why = ShipLaunch.launch(_carrier, c, galaxy.ids, launch_craft(c)) if galaxy else "no world"
	if why == ShipLaunch.NO_FREE_BAY:
		return why
	_remove(_launch_queue, c)
	_launch_crafts.erase(c.get_instance_id())
	if why:
		Log.log([c.name, " stops waiting to launch from ", _carrier.name, ": ", why], Log.MessageType.INFO)
		if c.is_player():
			ShipLaunch.tell(_carrier, c, "Launch refused: " + ShipLaunch.in_words(why))
	return ""


## Why [param c] may no longer launch from the queue ("" when it may): still
## aboard, connected, and in the ready room if the carrier has one.
func _still_waiting(c: Character) -> String:
	if not c in _carrier.get_crew():
		return "not aboard"
	if c.is_player() and not c.player_connected:
		return "disconnected"
	var room := _carrier.ready_room()
	if c.is_player() and room and c.current_console != room:
		return "you left the ready room"
	if not c.is_player() and c.current_console and not c.current_console.get_capability(HangarCapability):
		return "at a console"
	return ""


func _free(lane: Lane) -> bool:
	return lane.cleared_ship() == null and _usable(lane)


## Whether [param lane] is empty and rested, whoever is cleared for it.
func _usable(lane: Lane) -> bool:
	return not lane.busy and not _occupied(lane.area) and _now >= lane.cool_until


## Whether a body other than the carrier is inside [param area].
func _occupied(area: Area3D) -> bool:
	if not area.is_inside_tree():
		return false
	for body in area.get_overlapping_bodies():
		if not _own(body):
			return true
	return false


## Whether [param body] is the carrier or part of it (B5's rotating section).
func _own(body: Node) -> bool:
	return body == _carrier or _carrier.is_ancestor_of(body)


func _lane_of(ship: Ship) -> Lane:
	for lane in _all():
		if lane.cleared_ship() == ship:
			return lane
	return null


func _all() -> Array[Lane]:
	if not _found:
		_found = true
		for area in DockingPolicy.bays_of(_carrier):
			var lane := Lane.new()
			lane.area = area
			_lanes.append(lane)
		for dock in DockingPolicy.capital_docks_of(_carrier):
			var lane := Lane.new()
			lane.area = dock
			lane.capital = true
			_lanes.append(lane)
	return _lanes


## Drops entries whose ship or character is gone.
static func _prune(queue: Array[WeakRef]) -> void:
	for i in range(queue.size() - 1, -1, -1):
		var n: Node = queue[i].get_ref()
		if n == null or not n.is_inside_tree() or n.is_queued_for_deletion():
			queue.remove_at(i)


# Controller (slice 2) -----------------------------------------------------

## The player controlling this deck: connected and seated at a console with a
## DeckControlCapability aboard; null when there is none (automatic).
func controller() -> Character:
	for console in deck_consoles():
		for c in console.occupants:
			if is_instance_valid(c) and c.is_player() and c.player_connected:
				return c
	return null


## The carrier's consoles with a DeckControlCapability.
func deck_consoles() -> Array[Console]:
	var out: Array[Console] = []
	var consoles := _carrier.get_node_or_null("Consoles")
	if consoles:
		for c in consoles.get_children():
			if c is Console and (c as Console).get_capability(DeckControlCapability):
				out.append(c)
	return out


## Whether a player decides (see controller).
func is_manual() -> bool:
	return controller() != null


## Whether a launch waits for the controller: only while ships wait to dock
## (owner, 2026-11-30); otherwise launches go by themselves.
func launch_needs_approval() -> bool:
	_prune(_dock_queue)
	return is_manual() and not _dock_queue.is_empty()


## The controller clears waiting ship [param ship_id] for the nearest free bay.
## Returns why not ("" when cleared).
func approve_dock(ship_id: int) -> String:
	var ship := _queued_ship(ship_id)
	if ship == null:
		return "not waiting"
	var lane := _free_lane_for(ship)
	if lane == null:
		return "no free bay"
	_clear(ship, lane)
	Log.log([ship.name, " cleared to dock on ", _carrier.name, " at ", lane.area.name, " by deck control"],
			Log.MessageType.INFO)
	return ""


## The controller refuses waiting ship [param ship_id]: out of the queue, its
## requests refused for DENY_TICKS.
func deny_dock(ship_id: int) -> String:
	var ship := _queued_ship(ship_id)
	if ship == null:
		return "not waiting"
	_remove(_dock_queue, ship)
	_denied[ship.get_instance_id()] = _now + DENY_TICKS
	Log.log([ship.name, " denied docking on ", _carrier.name], Log.MessageType.INFO)
	return ""


## The controller moves waiting ship [param ship_id] [param by] places (-1:
## nearer the front).
func move_dock(ship_id: int, by: int) -> String:
	var ship := _queued_ship(ship_id)
	if ship == null:
		return "not waiting"
	var at := place_in_queue(ship) - 1
	var to := clampi(at + by, 0, _dock_queue.size() - 1)
	var entry := _dock_queue[at]
	_dock_queue.remove_at(at)
	_dock_queue.insert(to, entry)
	return ""


## The controller launches waiting pilot [param pilot_id] now. Returns why
## not ("" when launched).
func approve_launch(pilot_id: int) -> String:
	var c := _queued_character(pilot_id)
	if c == null:
		return "not waiting"
	return _launch(c)


## The controller refuses waiting pilot [param pilot_id] a launch, for now:
## out of the queue (they may ask again).
func deny_launch(pilot_id: int) -> String:
	var c := _queued_character(pilot_id)
	if c == null:
		return "not waiting"
	_remove(_launch_queue, c)
	_launch_crafts.erase(c.get_instance_id())
	_launch_denied[c.pilot_id] = _now + DENY_TICKS
	Log.log([c.name, " denied a launch from ", _carrier.name], Log.MessageType.INFO)
	if c.is_player():
		ShipLaunch.tell(_carrier, c, "Launch refused: " + launch_denial(c))
	return ""


## What the controller's HUD shows: bays (name, state), ships waiting to dock
## and pilots waiting to launch (id, name), and the mode.
func view() -> Dictionary:
	var lanes_out: Array[Dictionary] = []
	for lane in _all():
		var state := "free"
		if lane.cleared_ship():
			state = "cleared: %s" % lane.cleared_ship().name
		elif lane.busy:
			state = "busy"
		elif _now < lane.cool_until:
			state = "resting %d s" % ceili((lane.cool_until - _now) / 60.0)
		lanes_out.append({"name": bay_title(lane.area.name), "state": state})
	_prune(_dock_queue)
	_prune(_launch_queue)
	var docks: Array[Dictionary] = []
	for w in _dock_queue:
		var s: Ship = w.get_ref()
		docks.append({"id": s.ship_id, "name": String(s.name)})
	var launches: Array[Dictionary] = []
	for w in _launch_queue:
		var c: Character = w.get_ref()
		launches.append({"id": c.pilot_id, "name": c.titled_name()})
	return {"lanes": lanes_out, "docks": docks, "launches": launches, "manual": is_manual(),
			"launch_approval": launch_needs_approval()}


func _queued_ship(ship_id: int) -> Ship:
	_prune(_dock_queue)
	for w in _dock_queue:
		var s: Ship = w.get_ref()
		if s.ship_id == ship_id:
			return s
	return null


func _queued_character(pilot_id: int) -> Character:
	_prune(_launch_queue)
	for w in _launch_queue:
		var c: Character = w.get_ref()
		if c.pilot_id == pilot_id:
			return c
	return null


static func _remove(queue: Array[WeakRef], node: Node) -> void:
	for i in range(queue.size() - 1, -1, -1):
		if queue[i].get_ref() == node:
			queue.remove_at(i)



# Telling pilots (slice 3) --------------------------------------------------

## A bay's name as players read it, from its node's name or path: "Spawner/Bay1" is "Bay 1".
static func bay_title(bay: String) -> String:
	return bay.get_file().capitalize()


## What [param ship]'s pilots are told about docking here: "state" is
## "cleared" (with "bay", the bay's path from the carrier, and "seconds" left),
## "waiting" ("ahead": ships_ahead), "denied" ("seconds" until it may ask
## again) or "none"; "carrier" is this carrier's ship_id.
func status_of(ship: Ship) -> Dictionary:
	var out := {"state": "none", "carrier": _carrier.ship_id}
	var lane := _lane_of(ship)
	if lane:
		out.state = "cleared"
		out.bay = String(_carrier.get_path_to(lane.area))
		out.seconds = maxi(0, ceili((lane.cleared_until - _now) / 60.0))
	elif place_in_queue(ship) > 0:
		out.state = "waiting"
		out.ahead = ships_ahead(ship)
	elif _now < _denied.get(ship.get_instance_id(), 0):
		out.state = "denied"
		out.seconds = ceili((_denied[ship.get_instance_id()] - _now) / 60.0)
	return out


## Server: sends each player-flown ship that asked here its status when it
## changed (Ship.comms._receive_dock_status), and "none" once when it no longer has one.
func tell_pilots() -> void:
	var ships := {}
	for lane in _all():
		if lane.cleared_ship():
			ships[lane.cleared_ship().get_instance_id()] = lane.cleared_ship()
	for w in _dock_queue:
		var queued: Ship = w.get_ref()
		if queued:
			ships[queued.get_instance_id()] = queued
	for id in _denied.keys() + _told.keys():
		var s := instance_from_id(id) as Ship
		if s and is_instance_valid(s) and not s.is_queued_for_deletion():
			ships[id] = s
		elif not s or not is_instance_valid(s):
			_told.erase(id)
	for id in ships:
		var s: Ship = ships[id]
		var status := status_of(s)
		var h := var_to_str(status).hash()
		if _told.get(id, 0) == h:
			continue
		if status.state == "none":
			_told.erase(id)
		else:
			_told[id] = h
		tell(s, status)


## Server: a pilot who logged back in starts with no dock status (their client
## is new), so every carrier in [param system] says it again to [param ship]'s
## pilots, even where nothing has changed since last time (SpawnService.resume).
static func resend_to(ship: Ship, system: System) -> void:
	for carrier in system.get_ships():
		if carrier == ship:
			continue
		var deck := carrier.deck
		deck.forget(ship)
		deck.tell_pilots()


## Server: [param ship] is forgotten here, so the next tell_pilots sends its
## status again if it still has one.
func forget(ship: Ship) -> void:
	_told.erase(ship.get_instance_id())


## Server: [param status] (status_of) to every player aboard [param ship].
static func tell(ship: Ship, status: Dictionary) -> void:
	ship.tell_players(ship.comms._receive_dock_status, status)
