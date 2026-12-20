extends GutTest
## Saves slice 6 (#41): player characters the journal brought back after a
## restart wait away for their players. One whose player hasn't logged in after
## the grace (game time) is docked aboard the nearest carrier on their side in
## their system, or flown home by the AI, per server setting (owner, 2026-12-20).

const PLAYER_ID := 3
const GRACE := 600  # Ticks.

var store: SaveStore


func before_each() -> void:
	store = SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	NetworkTime._tick = 0


func after_each() -> void:
	store.close()
	NetworkTime._tick = 0


func _galaxy() -> Galaxy:
	var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	return galaxy


func _hyperion(galaxy: Galaxy) -> Ship:
	for system in galaxy.zones.systems():
		for ship in system.get_ships():
			if Content.registry.id_of(ship.scene_file_path) == &"b5:hyperion":
				return ship
	return null


## A sandbox world with Ivanova aboard the Hyperion (in a fighter she launched
## when [param launched]), saved at tick 1000 and killed, then continued; her
## character, back and away.
func _restarted(launched: bool) -> Character:
	var world := _galaxy()
	assert_true(world.start_new_world())
	world.saver.store = store
	var hyperion := _hyperion(world)
	var ivanova := world.spawns.enter_world(hyperion, "Ivanova", world.factions.get_by_id(hyperion.faction_id),
			0, PLAYER_ID)
	if launched:
		assert_eq(ShipLaunch.launch(hyperion, ivanova, world.ids), "")
	NetworkTime._tick = 1000
	assert_eq(world.saver.save_now(), OK)
	world.saver.store = null
	remove_child(world)
	world.free()
	var galaxy := _galaxy()
	galaxy.absent.grace_ticks = GRACE
	assert_true(galaxy.continue_world(WorldSave.load_from(store)))
	var back := galaxy.zones.player_character(PLAYER_ID)
	assert_not_null(back)
	return back


func _galaxy_of(c: Character) -> Galaxy:
	return Galaxy.find_for(c)


func test_within_the_grace_nothing_happens() -> void:
	var ivanova := _restarted(true)
	var galaxy := _galaxy_of(ivanova)
	galaxy.absent.mode = AbsentPlayers.Mode.DOCK
	var fighter := ivanova.current_ship
	galaxy.absent.check(1000 + GRACE - 1)
	assert_eq(galaxy.zones.player_character(PLAYER_ID).current_ship, fighter, "still in her fighter")


func test_dock_puts_her_aboard_the_nearest_carrier_after_the_grace() -> void:
	var ivanova := _restarted(true)
	var galaxy := _galaxy_of(ivanova)
	galaxy.absent.mode = AbsentPlayers.Mode.DOCK
	var fighter := ivanova.current_ship
	galaxy.absent.check(1000 + GRACE)
	var aboard := galaxy.zones.player_character(PLAYER_ID)
	assert_not_null(aboard)
	assert_true(aboard.current_ship.is_capital or aboard.current_ship.is_station, "aboard a carrier")
	assert_eq(System.find_for(aboard.current_ship), System.find_for(fighter), "in her own system")
	assert_true(fighter.is_queued_for_deletion(), "her fighter goes")
	assert_false(aboard.player_connected, "still away")


func test_ai_gives_her_an_order_to_dock_and_flies_her_after_the_grace() -> void:
	var ivanova := _restarted(true)
	var galaxy := _galaxy_of(ivanova)
	galaxy.absent.mode = AbsentPlayers.Mode.AI
	galaxy.absent.check(1000 + GRACE)
	var orders := galaxy.state.objectives.assigned_to(ivanova.pilot_id)
	assert_eq(orders.size(), 1)
	assert_eq(orders[0].type, Objective.Type.DOCK, "sent home")
	var carrier_id: int = orders[0].params.carrier_id
	var carriers := System.find_for(ivanova).get_ships().filter(
			func(s: Ship) -> bool: return s.ship_id == carrier_id and (s.is_capital or s.is_station))
	assert_eq(carriers.size(), 1, "to a carrier in her system")
	assert_true(ivanova.ai_flies, "the AI flies her")
	assert_true(ivanova.hsm.is_active(), "her brain runs")
	assert_eq(ivanova.hsm.get_active_state().name, &"OperatingConsoleState", "at her console's trees")
	assert_eq(TakeOrders.claim(ivanova, galaxy), orders[0], "her pilot tree takes the order")
	assert_true(CrewOrders.fly_orders(ivanova, galaxy), "and flies it")


func test_a_player_who_logs_in_in_time_keeps_their_character_as_it_is() -> void:
	var ivanova := _restarted(true)
	var galaxy := _galaxy_of(ivanova)
	galaxy.absent.mode = AbsentPlayers.Mode.AI
	ivanova.pilot_rejoined(2)  # SpawnService.resume's part on the server.
	galaxy.absent.check(1000 + GRACE)
	assert_false(ivanova.ai_flies)
	assert_eq(galaxy.state.objectives.assigned_to(ivanova.pilot_id), [], "no order")


func test_logging_in_takes_her_back_from_the_ai() -> void:
	var ivanova := _restarted(true)
	var galaxy := _galaxy_of(ivanova)
	galaxy.absent.mode = AbsentPlayers.Mode.AI
	galaxy.absent.check(1000 + GRACE)
	var order: Objective = galaxy.state.objectives.assigned_to(ivanova.pilot_id)[0]
	ivanova.pilot_rejoined(2)
	assert_false(ivanova.ai_flies, "her player flies again")
	assert_false(ivanova.hsm.is_active(), "her brain stops")
	assert_eq(order.state, Objective.State.CANCELLED, "the AI's order to dock goes")


func test_one_already_aboard_a_carrier_stays_aboard() -> void:
	var ivanova := _restarted(false)
	var galaxy := _galaxy_of(ivanova)
	galaxy.absent.mode = AbsentPlayers.Mode.DOCK
	var hyperion := ivanova.current_ship
	galaxy.absent.check(1000 + GRACE)
	assert_eq(galaxy.zones.player_character(PLAYER_ID).current_ship, hyperion)


func test_dock_leaves_her_be_when_no_carrier_has_room() -> void:
	var ivanova := _restarted(true)
	var galaxy := _galaxy_of(ivanova)
	galaxy.absent.mode = AbsentPlayers.Mode.DOCK
	var fighter := ivanova.current_ship
	for ship in System.find_for(fighter).get_ships():
		if ship.is_capital or ship.is_station:
			ship.get_node("Crew").max_crew = ship.get_crew().size()  # Full.
	galaxy.absent.check(1000 + GRACE)
	assert_false(fighter.is_queued_for_deletion(), "her fighter stays")
	assert_eq(galaxy.zones.player_character(PLAYER_ID), ivanova, "and so does she")
