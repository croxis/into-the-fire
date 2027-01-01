class_name DockingPolicy
extends RefCounted
## Server: docking. A ship flies into a carrier's bay (bays_of) slowly and it
## is in (a small ship of any side not hostile to the carrier's: side_refusal): its crew come aboard and it is gone (owner, 2026-11-28). Every check
## is in refusal; since deck control (2026-11-30) a bay takes only the ship
## cleared for it (DeckControl.request_dock).
##
## A capital ship docks at a station's CapitalDock instead: the same rules, lined
## up too, and it stays in the world, held there (CapitalDocking).
##
## A carrier checks the ships in its dock areas a few times a second
## (check_bays), not only when one enters: a ship that came in too fast and
## slows inside docks then.

## Ticks between a carrier's checks of its bays.
const CHECK_TICKS := 15
## A ship whose port is this near a dock's face (m) as its world is built was
## docked there (hold_at_docks).
const BUILT_AT_DOCK := 5.0
const TOO_BIG := "too big for a bay"


## Why [param ship] may not dock with [param carrier] now, or "" when it may.
## [param bay]: the bay it is in, checked against its clearance; null: the
## policy only (who may dock here at all).
static func refusal(carrier: Ship, ship: Ship, bay: Area3D = null) -> String:
	if ship == carrier:
		return "not into itself"
	if ship.is_queued_for_deletion() or ship.is_spawning:
		return "not in the world yet"
	if not carrier.accepts_docking:
		return "%s takes no ships" % carrier.name
	if berths_for(carrier, ship).is_empty():
		return TOO_BIG if ship.is_station or ship.is_capital else "%s has no bays" % carrier.name
	if not fits(carrier, ship):
		return TOO_BIG
	if ship.is_docked():
		return "docked already"
	var side := side_refusal(carrier, ship)
	if side:
		return side
	if bay:
		var cleared := carrier.deck.cleared_lane(ship)
		if not bay in berths_for(carrier, ship):
			return "%s is not for ships like this" % DeckControl.bay_title(bay.name)
		if cleared != bay:
			return "cleared for %s, not %s" % [DeckControl.bay_title(cleared.name), DeckControl.bay_title(bay.name)] \
					if cleared else "no clearance"
	# motion_velocity: a carrier on rails is kinematic, its linear_velocity zero (OrbitRails).
	var speed := (ship.linear_velocity - carrier.motion_velocity()).length()
	if speed > carrier.max_docking_speed:
		return "too fast (%d m/s, at most %d)" % [roundi(speed), roundi(carrier.max_docking_speed)]
	if ship.is_capital:  # Its crew stay aboard it.
		var dock := bay as CapitalDock
		var angle := ship.docking.angle_to(dock) if dock else 0.0
		if angle > CapitalDocking.MAX_ANGLE_DEG:
			return "not lined up (%d degrees off, at most %d)" % [roundi(angle), roundi(CapitalDocking.MAX_ANGLE_DEG)]
		var aside := ship.docking.aside_of(dock) if dock else 0.0
		if aside > CapitalDocking.MAX_ASIDE:
			return "off the centre line (%d m, at most %d)" % [ceili(aside), roundi(CapitalDocking.MAX_ASIDE)]
		return ""
	var crew := ship.get_crew().size()
	if carrier.get_node("Crew").get_child_count() + crew > carrier.get_node("Crew").max_crew:
		return "no room for its %d crew" % crew
	return ShipStorage.refusal(carrier, ship)


## Docks [param ship] with [param carrier] if the policy allows: its crew come
## aboard through the carrier's CrewMultiplayerSpawner (spawn_crew, as for
## respawns and launches: moved characters would be tracked by no spawner, so
## clients would lose them), and the ship is freed, which despawns it, and the
## crew who flew it, everywhere. Returns why not ("" when docked).
static func try_dock(carrier: Ship, ship: Ship, bay: Area3D = null) -> String:
	var why := refusal(carrier, ship, bay)
	if why:
		return why
	if ship.is_capital:  # Held at its dock, never brought aboard.
		if not bay is CapitalDock:
			return "not at a dock"
		carrier.deck.release(ship)
		ship.docking.dock_at(bay, NetworkTime.tick)
		var market := carrier.get_component(Market) as Market
		if market:
			market.charge_docking(ship)
		if carrier.galaxy:
			carrier.galaxy.happenings.ship_docked.emit(ship.ship_id, carrier.ship_id)
		return ""
	bring_aboard(carrier, ship)
	return ""


## Docks [param ship] with [param carrier] now, without asking the policy (a
## player who didn't come back after a restart: AbsentPlayers): try_dock's work.
## The ship is kept in a hangar that takes it (ShipStorage, hangars #44), and
## its node freed; one no hangar takes is freed all the same, as before
## hangars. Only if its whole crew fits aboard, a hangar that takes ships
## like it has room and it fits a bay; returns whether it docked.
static func bring_aboard(carrier: Ship, ship: Ship) -> bool:
	var crew: Node = carrier.get_node("Crew")
	if crew.get_child_count() + ship.get_crew().size() > crew.max_crew:
		return false  # Its crew would be freed with it.
	if ShipStorage.refusal(carrier, ship):
		return false  # Its hangar is full.
	if not fits(carrier, ship):
		return false  # It could never fly out again.
	var hangar := ShipStorage.for_ship(carrier, ship)
	Transponder.docked(ship, carrier)  # Before it is kept, and its crew leave it.
	if hangar:
		hangar.store(ship)
	Log.log([ship.name, " docked on ", carrier.name, (" in " + hangar.name) if hangar else ""],
			Log.MessageType.INFO)
	if carrier.galaxy:
		carrier.galaxy.escort_pay.docked(ship)
		carrier.galaxy.led_wings.missions.docked(ship, carrier)
	var pilots: Array[int] = []
	for c in ship.get_crew():
		pilots.append(c.pilot_id)
		var aboard := carrier.spawn_crew(c.serialize())
		if aboard and carrier.galaxy:
			# Players only (#41). A stow: the craft lives on in the hangar (#45).
			carrier.galaxy.saver.note(aboard, PlayerJournal.STOW if hangar else &"dock", carrier, ship.ship_id)
	ship.leave()  # Not a bare queue_free: its faction would list it for good.
	CrewOrders.docked(carrier, pilots)  # Orders to come home here are done.
	if carrier.galaxy:
		carrier.galaxy.happenings.ship_docked.emit(ship.ship_id, carrier.ship_id)
	return true


## Holds the capital ships of [param placed] that a world is built with at a
## dock: one a scenario starts docked, or one docked when the world was saved (a
## save keeps only where it was). Left free, it would drift: near Io a ship
## moves at 17 km/s, too fast for Jolt's 32-bit velocity to hold still beside a
## station (0.06 m/s^2, 2026-12-21). No fee: it isn't arriving.
static func hold_at_docks(placed: Array[SpaceObject], tick: int) -> void:
	var ships: Array[Ship] = []
	var docks: Array[CapitalDock] = []
	for object in placed:
		if not object is Ship:
			continue
		ships.append(object)
		if (object as Ship).accepts_docking:
			docks.append_array(capital_docks_of(object))
	for dock in docks:
		var free := true
		for ship in ships:
			free = free and not (ship.docking and ship.docking.holds_to(dock))
		for ship in ships:
			if free and _was_at(ship, dock):
				ship.docking.dock_at(dock, tick)
				free = false  # One ship a dock.


## Whether [param ship], free, is placed as one docked at [param dock] would be.
static func _was_at(ship: Ship, dock: CapitalDock) -> bool:
	return ship.is_capital and ship.docking != null and not ship.is_docked() \
			and same_side(dock.station(), ship) and System.find_for(dock) == System.find_for(ship) \
			and ship.docking.angle_to(dock) <= CapitalDocking.MAX_ANGLE_DEG \
			and ship.docking.global_position.distance_to(dock.global_position) <= BUILT_AT_DOCK


## Docks every ship in [param carrier]'s bays that may dock now.
static func check_bays(carrier: Ship) -> void:
	for bay in bays_of(carrier):
		for body in bay.get_overlapping_bodies():
			if body is Ship:
				try_dock(carrier, body, bay)
	for dock in capital_docks_of(carrier):
		for ship in dock.ships_touching():
			if ship.docking and not ship.is_docked():
				var why := try_dock(carrier, ship, dock)
				if why:
					ship.docking.tell_refusal(carrier, why)


## [param carrier]'s bays for small craft: Ship.small_craft_bays when set, else
## its Area3DDock* areas that have a shape.
static func bays_of(carrier: Ship) -> Array[Area3D]:
	var out: Array[Area3D] = []
	for path in carrier.small_craft_bays:
		var named := carrier.get_node_or_null(path) as Area3D
		if named:
			out.append(named)
	if not out.is_empty():
		return out
	for node in carrier.find_children("Area3DDock*", "Area3D", true, false):
		var area := node as Area3D
		if area.get_child_count() > 0:  # A bay with no shape is no bay.
			out.append(area)
	return out


## [param carrier]'s docks for capital ships, in scene order. Only a station has them.
static func capital_docks_of(carrier: Ship) -> Array[CapitalDock]:
	var out: Array[CapitalDock] = []
	if not carrier.is_station:
		return out
	for node in carrier.find_children("*", "Area3D", true, false):
		if node is CapitalDock:
			out.append(node)
	return out


## Where [param ship] could dock at [param carrier]: its bays for small craft,
## its capital docks for a capital ship with a docking port, none for a station.
static func berths_for(carrier: Ship, ship: Ship) -> Array[Area3D]:
	var out: Array[Area3D] = []
	if ship.is_station or (ship.is_capital and ship.docking == null):
		return out
	if ship.is_capital:
		out.assign(carrier.deck.capital_docks())
	else:
		out.assign(carrier.deck.lanes())
	return out


## Whether any of [param carrier]'s bays is big enough for [param ship], a small craft
## (BayApproach.fits). Always for a capital ship, whose docks are outside, and at a
## carrier with no bays (berths_for says that).
static func fits(carrier: Ship, ship: Ship) -> bool:
	if ship.is_capital:
		return true
	var bays := berths_for(carrier, ship)
	return bays.is_empty() or bays.any(func(bay: Area3D) -> bool: return BayApproach.fits(carrier, ship, bay))


## Why [param ship] may not dock with [param carrier] for who it is, or "".
## A small ship of any side the carrier's wouldn't attack where it is may (owner 2026-12-21,
## Q6: anyone not hostile may store a ship; no fee yet); a capital ship only of
## the carrier's own side, as before.
static func side_refusal(carrier: Ship, ship: Ship) -> String:
	# No side on either: only an unclaimed ship at an unclaimed carrier, as
	# before (a pilot of no side couldn't sit in a side's ready room to leave).
	if ship.is_capital or carrier.faction == null or ship.faction == null:
		return "" if same_side(carrier, ship) else "not on %s's side" % carrier.name
	if Hostility.attacks(carrier.faction, ship.faction_to(carrier.faction), carrier):
		return "hostile to %s" % carrier.name
	return ""


## Whether [param ship] is, or passes for, a ship of [param carrier]'s side.
static func same_side(carrier: Ship, ship: Ship) -> bool:
	var a := carrier.faction
	var b := ship.faction_to(a)
	if a == null or b == null:
		return a == b  # Neither has a side: an unclaimed ship at an unclaimed carrier.
	return a.top_faction == b.top_faction



## Why [param ship] may not even ask [param carrier] to dock (a player's
## request by comms), or "": the policy without how fast or where it is.
static func request_refusal(carrier: Ship, ship: Ship) -> String:
	if ship == null or ship == carrier:
		return "no ship to dock"
	if ship.is_queued_for_deletion() or ship.is_spawning:
		return "not in the world yet"
	if not carrier.accepts_docking:
		return "%s takes no ships" % carrier.name
	if berths_for(carrier, ship).is_empty():
		return TOO_BIG if ship.is_station or ship.is_capital else "%s takes no ships" % carrier.name
	if not fits(carrier, ship):
		return TOO_BIG
	if ship.is_docked():
		return "docked already"
	var side := side_refusal(carrier, ship)
	if side:
		return side
	if System.find_for(ship) != System.find_for(carrier):
		return "not in this system"
	return ShipStorage.refusal(carrier, ship) if not ship.is_capital else ""


## The ship [param character] flies: the one whose helm it sits at, or null.
## Only a pilot asks a carrier to dock their ship (comms).
static func piloted_by(character: Character) -> Ship:
	var console := character.current_console if character else null
	if console == null or console.get_capability(HelmCapability) == null:
		return null
	var ship := console.ship()
	return ship if ship and ship == character.current_ship else null
