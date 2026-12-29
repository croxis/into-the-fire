extends GutTest
## Earthforce players start as Crewmen (owner, 2026-12-28). A patrol with 3 waypoints
## reached, finished by docking, makes them Petty Officers, which opens a patrol of their own
## in hyperspace: one circuit along the beams, then dock. The promotion is theirs for
## good, through death and restarts.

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
	earthforce.promotion_rank = "Petty Officer"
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
	assert_eq(pilot.rank_name(), "Crewman", "not before docking")
	_dock()
	assert_eq(pilot.rank_name(), "Petty Officer")
	assert_eq(galaxy.state.promoted_rank(_player_id, "Earthforce"), "Petty Officer")


func test_two_waypoints_are_not_enough() -> void:
	_launch()
	_fly_patrol(2)
	assert_string_contains(fighter.comms.reply, "3 waypoints")
	_dock()
	assert_eq(pilot.rank_name(), "Crewman")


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
	store.flush()
	var row: PlayerJournal.Entry = PlayerJournal.load_from(store)[0]
	assert_eq([row.left_ship_id, row.rank], [left, 1])
	assert_eq(store.query("SELECT title FROM player_ranks")[0].title, "Petty Officer")
	galaxy.saver.store = null
	store.close()


func test_the_npc_posting_of_an_older_save_is_hidden_too() -> void:
	_launch()
	earthforce.promotion_rank = ""
	var theirs := HyperspacePatrol.keep_posted(galaxy.state.objectives, 77, carrier, 2)
	earthforce.promotion_rank = "Petty Officer"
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


func test_no_hyperspace_patrol_where_nobody_is_promoted() -> void:
	earthforce.promotion_rank = ""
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
	assert_eq(posting.claims, [] as Array[int], "over")
	assert_true(shifts.must_dock(pilot))
	assert_string_contains(fighter.comms.reply, "Dock")
	assert_eq(_claim(posting), "dock before you take another patrol")
