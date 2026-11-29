class_name DockingPolicy
extends RefCounted
## Server: docking. A ship flies into a carrier's bay (a dock area, Area3DDock*)
## slowly and it is in: its crew come aboard and it is gone (owner,
## 2026-11-28). Every check is in refusal, so the later flow (a ship requests
## docking; faction doctrine and the ship's and station's settings grant or
## deny it, perhaps as an assigned DOCK objective, a clearance) is one more
## check there.
##
## A carrier checks the ships in its dock areas a few times a second
## (check_bays), not only when one enters: a ship that came in too fast and
## slows inside docks then.

## Ticks between a carrier's checks of its bays.
const CHECK_TICKS := 15


## Why [param ship] may not dock with [param carrier] now, or "" when it may.
static func refusal(carrier: Ship, ship: Ship) -> String:
	if ship == carrier:
		return "not into itself"
	if ship.is_queued_for_deletion() or ship.is_spawning:
		return "not in the world yet"
	if not carrier.accepts_docking:
		return "%s takes no ships" % carrier.name
	if ship.is_station or ship.is_capital:
		return "too big for a bay"
	if not _same_side(carrier, ship):
		return "not on %s's side" % carrier.name
	var speed := (ship.linear_velocity - carrier.linear_velocity).length()
	if speed > carrier.max_docking_speed:
		return "too fast (%d m/s, at most %d)" % [roundi(speed), roundi(carrier.max_docking_speed)]
	var crew := ship.get_crew().size()
	if carrier.get_node("Crew").get_child_count() + crew > carrier.get_node("Crew").max_crew:
		return "no room for its %d crew" % crew
	return ""


## Docks [param ship] with [param carrier] if the policy allows: its crew come
## aboard through the carrier's CrewMultiplayerSpawner (spawn_crew, as for
## respawns and launches: moved characters would be tracked by no spawner, so
## clients would lose them), and the ship is freed, which despawns it, and the
## crew who flew it, everywhere. Returns why not ("" when docked).
static func try_dock(carrier: Ship, ship: Ship) -> String:
	var why := refusal(carrier, ship)
	if why:
		return why
	Log.log([ship.name, " docked on ", carrier.name], Log.MessageType.INFO)
	var pilots: Array[int] = []
	for c in ship.get_crew():
		pilots.append(c.pilot_id)
		carrier.spawn_crew(c.serialize())
	ship.queue_free()
	CrewOrders.docked(carrier, pilots)  # Orders to come home here are done.
	return ""


## Docks every ship in [param carrier]'s bays that may dock now.
static func check_bays(carrier: Ship) -> void:
	for bay in bays_of(carrier):
		for body in bay.get_overlapping_bodies():
			if body is Ship:
				try_dock(carrier, body)


## [param carrier]'s dock areas (Area3DDock, Babylon 5's rotation/Area3DDockRotate).
static func bays_of(carrier: Ship) -> Array[Area3D]:
	var out: Array[Area3D] = []
	for node in carrier.find_children("Area3DDock*", "Area3D", true, false):
		var area := node as Area3D
		if area.get_child_count() > 0:  # A bay with no shape is no bay.
			out.append(area)
	return out


static func _same_side(carrier: Ship, ship: Ship) -> bool:
	var a := carrier.faction
	var b := ship.faction
	if a == null or b == null:
		return a == b  # Neither has a side: an unclaimed ship at an unclaimed carrier.
	return a.top_faction == b.top_faction
