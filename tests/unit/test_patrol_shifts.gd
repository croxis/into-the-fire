extends GutTest
## Economy slice 7b (#35; owner 2026-12-22): no salaries; a pilot on a local
## patrol works 5-minute shifts. The HUD marks the route's next waypoint; flying
## within 1 km of it is a hit and moves the mark on. At the end of a shift the
## posting carrier's operating fund pays 25 cr a hit, half again for an
## unbroken run in order; no hits, no pay; a fund that can't cover it pays
## nothing and the pilot is told. An NPC's shifts repeat while its claim is kept;
## a player's patrol is over after one, and they must dock before they take another
## (owner, 2026-12-27). Dropping it or docking ends one unpaid. An NPC's shift costs
## the fund the same, sunk (its wage, upkeep).

const SHIFT := PatrolShifts.SHIFT_SECONDS * 60  # Ticks, at 60 a second.
const NEAR := Vector3(0, 0, -5000)  # Waypoint 0, from the carrier.
const FAR := Vector3(5000, 0, 0)  # Waypoint 1.

var galaxy: Galaxy
var system: System
var ea: Faction
var carrier: Ship
var fighter: Ship
var pilot: Character
var patrol: Objective
var shifts: PatrolShifts


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance")
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)
	carrier = Content.instantiate(&"b5:hyperion")
	carrier.ship_id = galaxy.ids.next_ship()
	system.add_ship(carrier)
	carrier.faction_id = ea.faction_id
	_ledger().open_with(Account.Owner.STATION, carrier.ship_id, 1000, Account.FUND_OPERATING)
	patrol = galaxy.state.objectives.post(Objective.Type.PATROL, 0, ea.faction_id, 2, {
		"route": [NEAR, FAR, Vector3(0, 0, 5000)],
		"anchor_ship_id": carrier.ship_id,
		"system": "epsilon",
	}, "Patrol")
	shifts = galaxy.patrol_shifts


func _ledger() -> Ledger:
	return galaxy.state.economy.ledger


func _fund() -> int:
	return _ledger().account(Account.Owner.STATION, carrier.ship_id, Account.FUND_OPERATING).balance


## A Starfury out at [param at] (from the carrier) flown by a player (or an NPC)
## who has claimed the patrol.
func _launch(at: Vector3, player := true) -> void:
	fighter = Content.instantiate(&"b5:aurora_starfury")
	fighter.ship_id = galaxy.ids.next_ship()
	system.add_ship(fighter)
	fighter.faction_id = ea.faction_id
	fighter.place(Transform3D(Basis(), carrier.global_position + at))
	var player_id := 0
	if player:
		var players: Players = galaxy.get_node("Players")
		players.check_player("Ann", "pw", multiplayer.get_unique_id())
		player_id = (players.get_node("Ann") as Player).player_id
	pilot = fighter.spawn_crew(Character.pilot_data("Ann" if player else "Npc", ea.faction_id,
			multiplayer.get_unique_id() if player else 0, galaxy.ids.next_pilot(), player_id, 0))
	pilot.wing_carrier_id = carrier.ship_id
	assert_eq(galaxy.state.objectives.claim(patrol.id, pilot.pilot_id, ea, galaxy.factions), "")


func _fly_to(at: Vector3) -> void:
	fighter.place(Transform3D(Basis(), carrier.global_position + at))


func _wallet() -> int:
	return galaxy.state.economy.wallet_of(pilot).balance


func test_a_shift_starts_at_the_waypoint_nearest_the_pilot() -> void:
	_launch(FAR + Vector3(0, 0, 3000))
	shifts.check(100)
	var s := shifts.status_of(pilot)
	assert_eq(s.objective_id, patrol.id)
	assert_eq(s.next, 1, "the nearest waypoint")
	assert_eq(s.hits, 0)
	assert_eq(s.ends_tick, 100 + SHIFT)
	assert_eq(s.point, FAR, "the waypoint, relative to its anchor")
	assert_eq(s.anchor_ship_id, carrier.ship_id)


func test_no_shift_until_launched() -> void:
	pilot = carrier.spawn_crew(Character.pilot_data("Bo", ea.faction_id, 0, galaxy.ids.next_pilot(), 0, 0))
	galaxy.state.objectives.claim(patrol.id, pilot.pilot_id, ea, galaxy.factions)
	shifts.check(100)
	assert_eq(shifts.status_of(pilot), {}, "waiting aboard the carrier")


func test_reaching_the_next_waypoint_is_a_hit_and_moves_the_mark_on() -> void:
	_launch(NEAR + Vector3(0, 0, -3000))
	shifts.check(0)
	assert_eq(shifts.status_of(pilot).next, 0)
	_fly_to(NEAR + Vector3(900, 0, 0))
	shifts.check(10)
	assert_eq(shifts.status_of(pilot).hits, 1)
	assert_eq(shifts.status_of(pilot).next, 1)
	shifts.check(11)
	assert_eq(shifts.status_of(pilot).hits, 1, "once per waypoint")


func test_an_unbroken_run_pays_half_again() -> void:
	_launch(NEAR)
	shifts.check(0)  # Starts at waypoint 0, and is on it: a hit.
	_fly_to(FAR)
	shifts.check(10)
	assert_eq(shifts.status_of(pilot).hits, 2)
	shifts.check(SHIFT)
	assert_eq(_wallet(), 75, "2 hits x 25, x 1.5 for an unbroken run")
	assert_eq(_fund(), 925)
	assert_string_contains(fighter.comms.reply, "75")


func test_a_waypoint_out_of_order_breaks_the_run() -> void:
	_launch(NEAR)
	shifts.check(0)  # Hit 0; next is 1.
	_fly_to(Vector3(0, 0, 5000))  # Waypoint 2, skipping 1.
	shifts.check(10)
	var s := shifts.status_of(pilot)
	assert_eq(s.hits, 2)
	assert_false(s.unbroken)
	assert_eq(s.next, 0, "on from the one reached")
	shifts.check(SHIFT)
	assert_eq(_wallet(), 50, "no bonus")


func test_no_hits_no_pay() -> void:
	_launch(Vector3(30000, 0, 0))
	shifts.check(0)
	shifts.check(SHIFT)
	assert_eq(_wallet(), 0)
	assert_eq(_fund(), 1000)


func test_a_fund_that_cannot_cover_it_pays_nothing() -> void:
	_ledger().sink(_ledger().account(Account.Owner.STATION, carrier.ship_id, Account.FUND_OPERATING), 990, "t")
	_launch(NEAR)
	shifts.check(0)
	shifts.check(SHIFT)
	assert_eq(_wallet(), 0)
	assert_eq(_fund(), 10, "untouched")
	assert_string_contains(fighter.comms.reply, "can't pay")


func test_an_npcs_shift_is_sunk_from_the_fund() -> void:
	_launch(NEAR, false)
	shifts.check(0)
	shifts.check(SHIFT)
	assert_eq(_fund(), 975, "1 hit, its wage")
	assert_eq(patrol.claims, [pilot.pilot_id] as Array[int], "it flies on")
	assert_eq(shifts.status_of(pilot).ends_tick, SHIFT * 2, "the next shift has begun")
	assert_eq(_wallet(), 0, "nothing to the NPC")


func test_dropping_the_patrol_ends_the_shift_unpaid() -> void:
	_launch(NEAR)
	shifts.check(0)
	galaxy.state.objectives.release(patrol.id, pilot.pilot_id)
	shifts.check(10)
	assert_eq(shifts.status_of(pilot), {})
	shifts.check(SHIFT)
	assert_eq(_wallet(), 0)


func test_docking_ends_the_shift_unpaid() -> void:
	_launch(NEAR)
	shifts.check(0)
	var id := pilot.pilot_id
	fighter.crew.remove_passenger(pilot)
	pilot.free()
	pilot = carrier.spawn_crew(Character.pilot_data("Ann", ea.faction_id, 0, id, 0, 0))
	shifts.check(10)
	assert_eq(shifts.status_of(pilot), {}, "aboard the carrier")
	shifts.check(SHIFT)
	assert_eq(_fund(), 1000)


func test_the_players_purse_carries_the_shift() -> void:
	_launch(NEAR)
	shifts.check(0)
	assert_eq(galaxy.purse.purse_of(pilot).patrol, shifts.status_of(pilot))


func test_the_hud_marks_the_next_waypoint() -> void:
	_launch(FAR + Vector3(0, 0, 3000))
	shifts.check(100)
	var shift := shifts.status_of(pilot)
	assert_almost_eq(ContactBrackets.waypoint_position(galaxy, shift), carrier.global_position + FAR,
			Vector3.ONE * 1e-3)
	assert_eq(ContactBrackets.waypoint_text(shift, 100 + 60 * 48, 60), "Patrol: 0 hits, 4:12 left")
	assert_eq(ContactBrackets.waypoint_position(galaxy, {}), Vector3.INF, "no shift: no mark")


func test_two_waypoints_close_together_count_once_each() -> void:
	galaxy.state.objectives.set_params(patrol.id, {"route": [NEAR, NEAR + Vector3(500, 0, 0)]})
	_launch(NEAR + Vector3(250, 0, 0))
	for t in 10:
		shifts.check(t)
	assert_eq(shifts.status_of(pilot).hits, 1, "inside both at once: one hit, not one every check")
	_fly_to(Vector3(30000, 0, 0))
	shifts.check(20)
	_fly_to(NEAR + Vector3(250, 0, 0))
	shifts.check(30)
	assert_eq(shifts.status_of(pilot).hits, 2, "left and back: one more")


func test_no_hits_in_another_zone() -> void:
	_launch(Vector3(30000, 0, 0))
	shifts.check(0)
	var elsewhere: System = preload("res://systems/system_template.tscn").instantiate()
	elsewhere.name = "Elsewhere"
	galaxy.zones.add_system(elsewhere)
	fighter = ZoneTransfer.move(fighter, elsewhere, Transform3D(Basis(), carrier.global_position + NEAR),
			Vector3.ZERO, Vector3.ZERO)
	pilot = fighter.get_crew()[0]
	shifts.check(10)
	assert_eq(shifts.status_of(pilot), {}, "the patrol is round its anchor, in its zone")


## The player's fighter docks: they are aboard the carrier, the same pilot.
func _dock() -> void:
	var data := pilot.serialize()
	fighter.crew.remove_passenger(pilot)
	pilot.free()
	pilot = carrier.get_node("CrewMultiplayerSpawner").spawn(data)


func test_a_players_patrol_is_over_after_its_shift_until_they_dock() -> void:
	var me := multiplayer.get_unique_id()
	_launch(NEAR)
	shifts.check(0)
	shifts.check(SHIFT)
	assert_eq(patrol.claims, [] as Array[int], "over")
	assert_eq(shifts.status_of(pilot), {}, "no new shift")
	assert_string_contains(fighter.comms.reply, "25 cr")
	assert_string_contains(fighter.comms.reply, "Dock")
	assert_true(galaxy.purse.purse_of(pilot).must_dock, "their HUD knows")
	assert_eq(galaxy.replicator.claim_for_peer(me, patrol.id), "dock before you take another patrol")
	assert_eq(patrol.claims, [] as Array[int])
	_dock()
	assert_eq(galaxy.replicator.claim_for_peer(me, patrol.id), "", "at once, aboard")
	shifts.check(SHIFT + 10)
	assert_false(galaxy.purse.purse_of(pilot).must_dock)


func test_a_patrol_without_a_hit_is_over_too() -> void:
	_launch(Vector3(30000, 0, 0))
	shifts.check(0)
	shifts.check(SHIFT)
	assert_eq(patrol.claims, [] as Array[int])
	assert_string_contains(fighter.comms.reply, "no waypoints")
	assert_true(shifts.must_dock(pilot))


func test_docking_is_remembered_after_they_launch_again() -> void:
	_launch(NEAR)
	shifts.check(0)
	shifts.check(SHIFT)
	_dock()
	shifts.check(SHIFT + 10)  # Aboard.
	var data := pilot.serialize()
	carrier.crew.remove_passenger(pilot)
	pilot.free()
	pilot = fighter.get_node("CrewMultiplayerSpawner").spawn(data)
	assert_false(shifts.must_dock(pilot))
	assert_eq(galaxy.replicator.claim_for_peer(multiplayer.get_unique_id(), patrol.id), "")


func test_dropping_a_patrol_early_needs_no_docking() -> void:
	_launch(NEAR)
	shifts.check(0)
	galaxy.replicator.release_for_peer(multiplayer.get_unique_id(), patrol.id)
	shifts.check(10)
	assert_eq(galaxy.replicator.claim_for_peer(multiplayer.get_unique_id(), patrol.id), "")


func test_the_hud_says_dock_instead_of_accept() -> void:
	_launch(NEAR)
	shifts.check(0)
	shifts.check(SHIFT)
	var panel := ObjectivesPanel.new()
	add_child_autofree(panel)
	panel.refresh(galaxy.state.objectives, pilot, galaxy.factions, true)
	assert_null(panel.find_child("Accept%d" % patrol.id, true, false), "nothing to press")
	var texts := panel.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)
	assert_true(texts.any(func(t: String) -> bool: return "Dock to take" in t), str(texts))
	panel.refresh(galaxy.state.objectives, pilot, galaxy.factions, false)
	assert_not_null(panel.find_child("Accept%d" % patrol.id, true, false), "docked: offered again")
