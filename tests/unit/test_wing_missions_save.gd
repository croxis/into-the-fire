extends GutTest
## Wing missions over a restart (#116): offered ones and ones under way go on, with who led and for how
## long. The commander's tree offers them, and the host's command does, in the Testbox's own Babylon 5.

const Build := preload("res://tests/unit/build.gd")

var store: SaveStore
var galaxies: Array[Galaxy] = []
var _was_player: int


func before_each() -> void:
	_was_player = LocalGameManager.player_id
	store = SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	NetworkTime._tick = 0


func after_each() -> void:
	for galaxy in galaxies:
		if is_instance_valid(galaxy):
			galaxy.saver.store = null
	galaxies.clear()
	store.close()
	NetworkTime._tick = 0
	LocalGameManager.player_id = _was_player


func _galaxy() -> Galaxy:
	var galaxy := Build.galaxy(self)
	galaxies.append(galaxy)
	return galaxy


func _world() -> Galaxy:
	var galaxy := _galaxy()
	galaxy.scenario_id = &"b5:testbox"
	assert_true(galaxy.start_new_world())
	galaxy.saver.store = store
	return galaxy


func _restart(galaxy: Galaxy, tick: int) -> Galaxy:
	NetworkTime._tick = tick
	assert_eq(galaxy.saver.save_now(), OK)
	assert_eq(store.flush(), OK)
	galaxy.saver.store = null
	remove_child(galaxy)
	galaxy.free()
	var back := _galaxy()
	assert_true(back.continue_world(WorldSave.load_from(store)))
	back.saver.store = store
	return back


func _base(galaxy: Galaxy) -> Ship:
	return galaxy.zones.system_for_content(&"b5:ran").get_node("ships/Babylon 5") as Ship


## A Lieutenant of Babylon 5 in its ready room: this machine's player.
func _anna(galaxy: Galaxy) -> Character:
	var base := _base(galaxy)
	var me := Build.player(galaxy, base, "Anna")
	galaxy.state.air_groups.add(base.ship_id, "Alpha Wing", me.pilot_id)
	galaxy.state.air_groups.tag(me)
	assert_true(galaxy.merit.set_rank(me, "Lieutenant"))
	if me.current_console:
		me.current_console.vacate(me)
	base.ready_room().occupy(me)
	LocalGameManager.player_id = me.get_player_id()
	return me


func _missions(galaxy: Galaxy) -> Array[Objective]:
	return galaxy.state.objectives.all().filter(
			func(o: Objective) -> bool: return o.type == Objective.Type.WING_MISSION)


func test_one_under_way_goes_on_with_who_led_it() -> void:
	var galaxy := _world()
	var me := _anna(galaxy)
	assert_true(WingCommands.new(galaxy).wing_mission("patrol", 7))
	var mission := _missions(galaxy)[0]
	assert_eq(galaxy.led_wings.missions.take(me, mission), "")
	var w := galaxy.led_wings.missions.wing_on(mission)
	var members := w.members.duplicate()
	assert_eq(members.size(), 3)
	w.led = {me.pilot_id: 90.5, members[0]: 30.0, 4242: 12.0} as Dictionary[int, float]
	galaxy.state.objectives.set_params(mission.id, {"started": 100, "ends": 25_300, "paid_for": 1})
	var back := _restart(galaxy, 600)
	var kept := _missions(back)[0]
	assert_eq([kept.params.started, kept.params.ends, kept.params.paid_for, kept.params.minutes], [100, 25_300, 1, 7])
	assert_eq(kept.params.players.size(), 1)
	assert_true(kept.is_led())
	var wing := back.led_wings.missions.wing_on(kept)
	assert_eq(wing.members, members, "neither its leader nor who has left is a member")
	assert_eq(wing.led, {kept.params.players[0]: 90.5, members[0]: 30.0, 4242: 12.0} as Dictionary[int, float])


func test_one_offered_is_still_offered_and_one_without_its_wing_is_off() -> void:
	var galaxy := _world()
	var me := _anna(galaxy)
	var commands := WingCommands.new(galaxy)
	assert_true(commands.wing_mission("patrol"))
	assert_true(commands.wing_mission("patrol"))
	var all := _missions(galaxy)
	assert_eq(galaxy.led_wings.missions.take(me, all[0]), "")
	galaxy.state.led_wings.clear()
	var id := all[1].id
	var back := _restart(galaxy, 600)
	assert_eq(_missions(back).map(func(o: Objective) -> int: return o.id), [id])
	back.led_wings.check(0.5)
	assert_eq(_missions(back).size(), 1, "the host asked for it: no threat is needed")


func test_the_command_says_what_it_cant_do() -> void:
	var galaxy := _world()
	var commands := WingCommands.new(galaxy)
	assert_false(commands.wing_mission("patrol"), "nobody is playing")
	_anna(galaxy)
	assert_false(commands.wing_mission("escort"), "no cargo ship is out")
	assert_false(commands.wing_mission("hunt"))
	assert_eq(_missions(galaxy).size(), 0)


func test_babylon_5s_commander_offers_a_patrol_once_threatened() -> void:
	var root: BTTask = (load("res://ai/roles/command.tres") as BehaviorTree).root_task
	var scripts := []
	for i in root.get_child_count():
		scripts.append((root.get_child(i).get_script() as Script).resource_path.get_file()
				if root.get_child(i).get_script() else "")
	assert_gt(scripts.find("post_wing_missions.gd"), scripts.find("send_cargo_runs.gd"))
	var galaxy := _world()
	_anna(galaxy)
	var base := _base(galaxy)
	WingMissions.keep_offered(galaxy, base)
	assert_eq(_missions(galaxy).size(), 0)
	base.faction.contact_memory[999] = {"system": String(System.find_for(base).name)}
	WingMissions.keep_offered(galaxy, base)
	assert_eq(_missions(galaxy).size(), 1)
	assert_eq(_missions(galaxy)[0].params.min_rank, "Lieutenant")
