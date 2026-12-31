extends GutTest
## The host's npc_raiders command, for playtests (WingCommands; #115): the Testbox has no hostiles otherwise.

const Build := preload("res://tests/unit/build.gd")

var _was_player: int


func before_each() -> void:
	_was_player = LocalGameManager.player_id


func after_each() -> void:
	LocalGameManager.player_id = _was_player
	NetworkTime._tick = 0  # The world's clock moved it.


func test_it_brings_raiders_hostile_to_the_hosts_ship_in_the_testbox() -> void:
	var galaxy := Build.galaxy(self)
	galaxy.scenario_id = &"b5:testbox"
	assert_true(galaxy.start_new_world())
	var ran := galaxy.zones.system_for_content(&"b5:ran")
	var b5 := ran.get_node("ships/Babylon 5") as Ship
	var commands := WingCommands.new(galaxy)
	assert_false(commands.npc_raiders(), "nobody to attack")
	var own := Build.starfury(galaxy, ran, b5.faction, b5.global_position + Vector3(0, 0, 30_000))
	var me := Build.player(galaxy, own, "Anna")
	LocalGameManager.player_id = me.get_player_id()
	var before := ran.get_ships()
	assert_true(commands.npc_raiders(2, 5.0))
	var came := ran.get_ships().filter(func(s: Ship) -> bool: return not s in before)
	assert_eq(came.size(), 2)
	for ship: Ship in came:
		assert_true(Hostility.hostile_to(me, ship, ran.arena))
		assert_almost_eq(ship.global_position.distance_to(own.global_position), 5000.0, 50.0)
		var pilot := ship.get_crew()[0]
		assert_eq(pilot.current_console, ShipLaunch.helm_console(ship), "at the controls")
		assert_true(galaxy.state.objectives.assigned_to(pilot.pilot_id).any(
				func(o: Objective) -> bool: return o.type == Objective.Type.INTERCEPT))
