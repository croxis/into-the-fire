extends GutTest
## Earthforce players start as Crewmen (owner, 2026-12-28). Patrols earn merit (#111), which
## makes them Petty Officers once they dock. That opens a patrol of their own in hyperspace:
## one circuit along the beams, then dock. The rest of merit: test_merit.gd.

const SHIFT := PatrolShifts.SHIFT_SECONDS * 60  # Ticks, at 60 a second.
const ROUTE: Array[Vector3] = [Vector3(0, 0, -5000), Vector3(5000, 0, 0)]
const HOME_POINT := Vector3(10000, 2000, -5000)

var galaxy: Galaxy
var home: System
var hyperspace: System
var earthforce: Faction
var carrier: Ship
var fighter: Ship
var pilot: Character
var patrol: Objective
var shifts: PatrolShifts
var _player_id := 0


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.state.world_seed = 1234
	earthforce = galaxy.factions.create("Earthforce", true)
	earthforce.ranks = PackedStringArray(["Crewman", "Petty Officer", "Ensign", "Lieutenant"])
	earthforce.starting_rank = "Crewman"
	earthforce.merit_rules = MeritRules.new()
	earthforce.merit_rules.ranks.assign({"Petty Officer": 6, "Ensign": 100})
	earthforce.merit_rules.senior_rank = "Ensign"
	earthforce.merit_rules.hyperspace_patrol_rank = "Petty Officer"
	home = _system("Home", HOME_POINT)
	_system("East", HOME_POINT + Vector3(300000, 0, 0))
	hyperspace = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)
	NavBeacons.place_all(galaxy)
	carrier = Content.instantiate(&"b5:hyperion")
	carrier.ship_id = galaxy.ids.next_ship()
	home.add_ship(carrier)
	carrier.faction_id = earthforce.faction_id
	galaxy.state.economy.ledger.open_with(Account.Owner.STATION, carrier.ship_id, 10000, Account.FUND_OPERATING)
	patrol = galaxy.state.objectives.post(Objective.Type.PATROL, 0, earthforce.faction_id, 4, {
		"route": ROUTE, "anchor_ship_id": carrier.ship_id, "system": "Home", "players_only": true,
	}, "Patrol")
	shifts = galaxy.patrol_shifts


func _system(title: String, point: Vector3) -> System:
	var s: System = preload("res://systems/system_template.tscn").instantiate()
	s.name = title
	s.hyperspace_point = point
	galaxy.zones.add_system(s)
	var gate: SpaceObject = Content.instantiate(&"b5:jump_gate")
	gate.ship_id = galaxy.ids.next_ship()
	gate.name = "Gate"
	s.add_object(gate)
	return s


## The player out in a Starfury, a Crewman unless [param rank] says.
func _launch(rank := 0) -> void:
	fighter = Content.instantiate(&"b5:aurora_starfury")
	fighter.ship_id = galaxy.ids.next_ship()
	home.add_ship(fighter)
	fighter.faction_id = earthforce.faction_id
	fighter.place(Transform3D(Basis(), carrier.global_position + Vector3(0, 0, 200)))
	var players: Players = galaxy.get_node("Players")
	players.check_player("Ann", "pw", multiplayer.get_unique_id())
	_player_id = (players.get_node("Ann") as Player).player_id
	pilot = fighter.spawn_crew(Character.pilot_data("Ann", earthforce.faction_id,
			multiplayer.get_unique_id(), galaxy.ids.next_pilot(), _player_id, rank))
	pilot.wing_carrier_id = carrier.ship_id


func _claim(o: Objective) -> String:
	return galaxy.replicator.claim_for_peer(multiplayer.get_unique_id(), o.id)


func _dock() -> void:
	var data := pilot.serialize()
	pilot.current_ship.crew.remove_passenger(pilot)
	pilot.free()
	pilot = carrier.get_node("CrewMultiplayerSpawner").spawn(data)
	shifts.check(SHIFT + 10)
	galaxy.merit.check()


func _merit() -> int:
	return galaxy.merit.status_of(pilot).total


## A whole shift, reaching [param hits] waypoints in turn.
func _fly_patrol(hits: int) -> void:
	assert_eq(_claim(patrol), "")
	for i in hits:
		fighter.place(Transform3D(Basis(), carrier.global_position + ROUTE[i % 2]))
		shifts.check(10 + i * 10)
	fighter.place(Transform3D(Basis(), carrier.global_position + Vector3(0, 0, 200)))
	shifts.check(10 + SHIFT)


func test_three_waypoints_and_docking_make_a_petty_officer() -> void:
	_launch()
	_fly_patrol(3)
	assert_eq(_merit(), 6, "2 a waypoint")
	assert_eq(pilot.rank_name(), "Crewman", "not before docking")
	_dock()
	assert_eq(pilot.rank_name(), "Petty Officer")
	assert_eq(galaxy.state.promoted_rank(_player_id, "Earthforce"), "Petty Officer")


func test_two_waypoints_are_not_enough() -> void:
	_launch()
	_fly_patrol(2)
	_dock()
	assert_eq(_merit(), 4)
	assert_eq(pilot.rank_name(), "Crewman")
	assert_false(shifts.must_dock(pilot))


func test_two_patrols_add_up() -> void:
	_launch()
	_fly_patrol(2)
	_dock()
	pilot.free()
	_launch()
	galaxy.merit.award(_player_id, earthforce, 2)
	_dock()
	assert_eq(pilot.rank_name(), "Petty Officer")


func test_from_ensign_up_a_waypoint_earns_less() -> void:
	_launch(2)
	_fly_patrol(3)
	assert_eq(_merit(), 3)


func test_no_merit_while_the_ai_flies_for_them() -> void:
	_launch()
	pilot.ai_flies = true
	_fly_patrol(3)
	assert_eq(_merit(), 0)


func test_shot_down_on_the_way_back_loses_the_promotion() -> void:
	_launch()
	_fly_patrol(3)
	galaxy.spawns.rules.mode = RespawnRules.Mode.NONE
	var id := pilot.pilot_id
	galaxy.spawns.on_ship_destroyed(fighter)
	_launch()
	pilot.pilot_id = id  # A military pilot comes back as the same one.
	_dock()
	assert_eq(pilot.rank_name(), "Crewman")


func test_a_promoted_player_spawns_as_a_petty_officer_again() -> void:
	_launch()
	galaxy.state.promote(_player_id, "Earthforce", "Petty Officer")
	var other := galaxy.spawns.enter_world(carrier, "Ann", earthforce, multiplayer.get_unique_id(), _player_id)
	assert_eq(other.rank_name(), "Petty Officer")


func test_a_promotion_is_saved() -> void:
	var store := SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	galaxy.state.promote(3, "Earthforce", "Ensign")
	assert_eq(WorldSave.save(galaxy, store, 0), OK)
	var saved := WorldSave.load_from(store)
	assert_eq(saved.promotions.get(3, {}), {"Earthforce": "Ensign"})
	store.close()


## The dock's journal row says which craft to stow after a crash: a promotion keeps it.
func test_promoting_keeps_the_docks_journal_row() -> void:
	var store := SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	galaxy.saver.store = store
	galaxy.scenario_id = &"b5:sandbox"
	galaxy.active_galaxy = true  # The saver journals only a whole, saved world.
	_launch()
	_fly_patrol(3)
	var left := fighter.ship_id
	var data := pilot.serialize()
	fighter.crew.remove_passenger(pilot)
	pilot.free()
	pilot = carrier.get_node("CrewMultiplayerSpawner").spawn(data)
	galaxy.saver.note(pilot, &"dock", carrier, left)
	shifts.check(SHIFT + 10)
	galaxy.merit.check()
	store.flush()
	var row: PlayerJournal.Entry = PlayerJournal.load_from(store)[0]
	assert_eq([row.left_ship_id, row.rank], [left, 1])
	assert_eq(store.query("SELECT title FROM player_ranks")[0].title, "Petty Officer")
	assert_eq(store.query("SELECT merit FROM player_merit")[0].merit, 6)
	galaxy.saver.store = null
	store.close()


func test_the_npc_posting_of_an_older_save_is_hidden_too() -> void:
	_launch()
	earthforce.merit_rules.hyperspace_patrol_rank = ""
	var theirs := HyperspacePatrol.keep_posted(galaxy.state.objectives, 77, carrier, 2)
	earthforce.merit_rules.hyperspace_patrol_rank = "Petty Officer"
	HyperspacePatrol.keep_posted(galaxy.state.objectives, 77, carrier, 2)
	assert_does_not_have(galaxy.replicator.relevant_for(pilot), theirs)


func _hyper_posting() -> Objective:
	return HyperspacePatrol.keep_player_patrol_posted(galaxy.state.objectives, carrier)


func test_the_hyperspace_patrol_is_for_petty_officers() -> void:
	_launch()
	var posting := _hyper_posting()
	assert_does_not_have(galaxy.replicator.relevant_for(pilot), posting)
	assert_ne(_claim(posting), "")
	pilot.rank = 1
	assert_has(galaxy.replicator.relevant_for(pilot), posting)
	assert_has(galaxy.replicator.relevant_for(pilot), patrol, "the first patrol stays open to them")
	assert_eq(_claim(posting), "")


func test_the_npcs_hyperspace_patrol_is_not_offered_to_players() -> void:
	_launch(1)
	var theirs := HyperspacePatrol.keep_posted(galaxy.state.objectives, 77, carrier, 2)
	assert_does_not_have(galaxy.replicator.relevant_for(pilot), theirs)
	assert_ne(_claim(theirs), "")


func test_no_hyperspace_patrol_without_a_rank_for_it() -> void:
	earthforce.merit_rules.hyperspace_patrol_rank = ""
	assert_null(_hyper_posting())


func test_a_circuit_flown_in_hyperspace_pays_and_ends_the_patrol() -> void:
	_launch(1)
	var posting := _hyper_posting()
	assert_eq(_claim(posting), "")
	var legs := HyperspacePatrol.circuit(galaxy, "Home")
	assert_gt(legs.size(), 0)
	shifts.check(10)
	assert_eq(shifts.status_of(pilot).point, legs[0])
	assert_eq(shifts.status_of(pilot).total, legs.size())
	home.get_node("ships").remove_child(fighter)
	hyperspace.get_node("ships").add_child(fighter)
	var wallet := galaxy.state.economy.wallet_of(pilot)
	var before := wallet.balance
	# Far past a shift's 5 minutes: a circuit has no time limit.
	for i in legs.size():
		fighter.place(Transform3D(Basis(), legs[i]))
		shifts.check(SHIFT * 2 + i * 10)
	assert_eq(wallet.balance - before, legs.size() * PatrolShifts.PAY_PER_HIT)
	assert_eq(_merit(), 10, "for the whole circuit, not each mark")
	assert_eq(posting.claims, [] as Array[int], "over")
	assert_true(shifts.must_dock(pilot))
	assert_string_contains(fighter.comms.reply, "Dock")
	assert_eq(_claim(posting), "dock before you take another patrol")


func test_an_ensigns_circuit_earns_less() -> void:
	_launch(2)
	var posting := _hyper_posting()
	assert_eq(_claim(posting), "")
	shifts.check(10)
	home.get_node("ships").remove_child(fighter)
	hyperspace.get_node("ships").add_child(fighter)
	for leg in HyperspacePatrol.circuit(galaxy, "Home"):
		fighter.place(Transform3D(Basis(), leg))
		shifts.check(20)
	assert_eq(_merit(), 5)


func _reach(point: Vector3, tick: int) -> void:
	fighter.place(Transform3D(Basis(), carrier.global_position + point))
	shifts.check(tick)


## Back and forth over the edge of one waypoint is no patrol.
func test_the_same_waypoint_twice_running_earns_once() -> void:
	_launch()
	assert_eq(_claim(patrol), "")
	for i in 5:
		_reach(ROUTE[0], 10 + i * 20)
		_reach(ROUTE[0] + Vector3(0, 0, -1100), 20 + i * 20)
	assert_eq(_merit(), 2)
	_reach(ROUTE[1], 200)
	_reach(ROUTE[0], 210)
	assert_eq(_merit(), 6, "but again after another")


func test_dropping_and_taking_the_patrol_again_there_earns_nothing_more() -> void:
	_launch()
	for i in 3:
		assert_eq(_claim(patrol), "")
		_reach(ROUTE[0], 10 + i * 20)
		galaxy.state.objectives.release(patrol.id, pilot.pilot_id)
		shifts.check(20 + i * 20)
	assert_eq(_merit(), 2)


func test_a_demoted_pilot_loses_a_patrol_above_their_rank() -> void:
	_launch()
	galaxy.merit.award(_player_id, earthforce, 6)
	_dock()
	pilot.free()
	_launch(1)
	var posting := _hyper_posting()
	assert_eq(_claim(posting), "")
	galaxy.merit.award(_player_id, earthforce, 1)
	fighter.destroy()
	assert_eq(_merit_of_player(), 5)
	assert_eq(posting.claims, [] as Array[int])


func _merit_of_player() -> int:
	return galaxy.state.merit[_player_id]["Earthforce"].total


## Hosting again starts the ticks at 0 (NetworkTime.start), far below the last world's.
func test_a_new_world_is_checked_from_its_first_ticks() -> void:
	for counter: Node in [shifts, galaxy.escort_pay, galaxy.merit]:
		counter._last_check = 200_000
		counter.forget_world()
		assert_lt(counter._last_check, 0, counter.name)
