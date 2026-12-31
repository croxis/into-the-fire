extends GutTest
## WorldHappenings (story events 1, #120): what happens in a world is announced once,
## on the server, by ID, the same for players and NPCs.

const Ticks := preload("res://tests/unit/ticks.gd")
const SystemScene := preload("res://systems/system_template.tscn")
const STARFURY := &"b5:aurora_starfury"
const HOUR := 3600 * 60  # Ticks.

var galaxy: Galaxy
var system: System
var ea: Faction
var narn: Faction
var _heard: Array[Array] = []  # [signal name, its arguments...], in order.
var _saved_tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	_heard.clear()
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	_listen(galaxy)
	ea = galaxy.factions.create("Earth Alliance", true)
	narn = galaxy.factions.create("Narn Regime", true)  # Neutral to it.


func after_each() -> void:
	NetworkTime._tick = _saved_tick


func _listen(to: Galaxy) -> void:
	var h := to.happenings
	h.ship_destroyed.connect(func(a: int, b: int) -> void: _heard.append([&"destroyed", a, b]))
	h.ship_attacked.connect(func(a: int, b: int, c: int, d: int) -> void: _heard.append([&"attacked", a, b, c, d]))
	h.ship_docked.connect(func(a: int, b: int) -> void: _heard.append([&"docked", a, b]))
	h.ship_launched.connect(func(a: int, b: int) -> void: _heard.append([&"launched", a, b]))
	h.ship_arrived.connect(func(a: int, b: String) -> void: _heard.append([&"arrived", a, b]))
	h.gate_opened.connect(func(a: int, b: JumpVortex.Direction) -> void: _heard.append([&"gate", a, b]))
	h.objective_closed.connect(func(a: int, b: Objective.State) -> void: _heard.append([&"objective", a, b]))


## What was announced under [param what], without its name.
func _of(what: StringName) -> Array:
	return _heard.filter(func(e: Array) -> bool: return e[0] == what).map(func(e: Array) -> Array: return e.slice(1))


func _add_system(system_name := "epsilon") -> System:
	var added := SystemScene.instantiate() as System
	added.name = system_name
	galaxy.zones.add_system(added)
	return added


func _ship(content_id: StringName, side: Faction) -> Ship:
	var ship: Ship = Content.instantiate(content_id)
	ship.ship_id = galaxy.ids.next_ship()
	ship.position = Vector3(0, 0, 20_000 * ship.ship_id)
	system.add_ship(ship)
	ship.faction_id = side.faction_id
	return ship


## Someone aboard [param ship]: a player of this machine's, or an NPC.
func _crew(ship: Ship, who: String, player: bool) -> Character:
	var player_id := 0
	if player:
		var players: Players = galaxy.get_node("Players")
		players.check_player(who, "pw", multiplayer.get_unique_id())
		player_id = (players.get_node(who) as Player).player_id
	return ship.spawn_crew(Character.pilot_data(who, ship.faction_id,
			multiplayer.get_unique_id() if player else 0, galaxy.ids.next_pilot(), player_id, 0))


## A Starfury with its pilot at the controls.
func _fighter(who: String, player: bool) -> Ship:
	var ship := _ship(STARFURY, ea)
	ShipLaunch.helm_console(ship).occupy(_crew(ship, who, player))
	return ship


## A shot of [param by]'s that hits [param target], as ShotField has it.
func _hit(target: Ship, by: Ship, damage := 1.0) -> void:
	var shot := Shot.new(Vector3.ZERO, Vector3.ZERO, 0, damage, by)
	shot.sign(by.get_crew()[0])
	target.take_shot(damage, shot)


# Destroyed ------------------------------------------------------------------

func test_a_destroyed_ship_player_or_npc() -> void:
	system = _add_system()
	for player: bool in [true, false]:
		_heard.clear()
		var ship := _fighter("Ann" if player else "Bob", player)
		ship.destroy()
		ship.destroy()
		ship.health = -5.0
		assert_eq(_of(&"destroyed"), [[ship.ship_id, ea.faction_id]], "player: %s" % player)


func test_a_ship_that_only_leaves_is_not_destroyed() -> void:
	system = _add_system()
	_fighter("Bob", false).leave()
	assert_eq(_heard, [] as Array[Array])


# Attacked -------------------------------------------------------------------

func test_a_hit_on_a_neutral_ship_names_who_fired() -> void:
	system = _add_system()
	var target := _ship(STARFURY, narn)
	assert_false(Hostility.hostile(ea, narn, null), "neutral")
	for player: bool in [true, false]:
		_heard.clear()
		var by := _fighter("Ann" if player else "Bob", player)
		_hit(target, by)
		assert_eq(_of(&"attacked"), [[target.ship_id, by.ship_id, ea.faction_id, by.get_crew()[0].get_player_id()]],
				"player: %s" % player)
		assert_eq(_of(&"attacked")[0][3] != 0, player, "0 is an NPC")


func test_a_ship_that_takes_no_damage_was_still_attacked() -> void:
	system = _add_system()
	var target := _ship(STARFURY, narn)
	target.invulnerable = true
	_hit(target, _fighter("Bob", false))
	assert_eq(_of(&"attacked").size(), 1)


func test_the_shooter_is_known_after_its_ship_is_gone() -> void:
	system = _add_system()
	var target := _ship(STARFURY, narn)
	var by := _fighter("Bob", false)
	var by_id := by.ship_id
	var shot := Shot.new(Vector3.ZERO, Vector3.ZERO, 0, 1.0, by)
	shot.sign(by.get_crew()[0])
	by.leave()
	await wait_process_frames(2)
	assert_false(is_instance_valid(by), "freed while its shot flies")
	target.take_shot(1.0, shot)
	assert_eq(_of(&"attacked"), [[target.ship_id, by_id, ea.faction_id, 0]])


func test_the_attack_comes_before_the_loss_and_a_wreck_is_not_attacked() -> void:
	system = _add_system()
	var target := _ship(STARFURY, narn)
	var by := _fighter("Bob", false)
	_hit(target, by, 1_000_000.0)
	_hit(target, by)  # Another shot, the same tick.
	assert_eq(_heard.map(func(e: Array) -> StringName: return e[0]), [&"attacked", &"destroyed"])


func test_damage_without_a_shot_is_no_attack() -> void:
	system = _add_system()
	_ship(STARFURY, narn).take_shot(1.0, null)
	assert_eq(_of(&"attacked"), [])


# Docked and launched ----------------------------------------------------------

func test_a_small_ship_docks_and_launches_again() -> void:
	system = _add_system()
	var carrier := _ship(&"b5:hyperion", ea)
	for player: bool in [true, false]:
		_heard.clear()
		var who := "Ann" if player else "Bob"
		var ship := _fighter(who, player)
		var id := ship.ship_id
		assert_true(DockingPolicy.bring_aboard(carrier, ship))
		assert_eq(_of(&"docked"), [[id, carrier.ship_id]], "player: %s" % player)
		await wait_process_frames(2)
		var pilot: Character = carrier.get_crew().filter(func(c: Character) -> bool: return c.name == who)[0]
		assert_eq(ShipLaunch.launch(carrier, pilot, galaxy.ids, id), "")
		assert_eq(_of(&"launched"), [[id, carrier.ship_id]], "the same ship, player: %s" % player)
		assert_eq(_of(&"docked").size(), 1)
		assert_eq(_of(&"destroyed"), [], "nothing was lost")
		for out in system.get_ships():
			if out.ship_id == id:
				out.leave()  # Its bay is clear for the next.
		await wait_process_frames(2)


func test_a_ship_that_is_refused_did_not_dock() -> void:
	system = _add_system()
	var carrier := _ship(&"b5:hyperion", ea)
	assert_ne(DockingPolicy.try_dock(carrier, _ship(&"b5:hyperion", narn)), "")
	assert_eq(_of(&"docked"), [])


func test_a_capital_ship_docks_and_departs() -> void:
	var ship := await _docked_at_babylon_5()
	var b5 := ship.docking.station()
	assert_eq(_of(&"docked"), [[ship.ship_id, b5.ship_id]])
	assert_eq(_of(&"launched"), [])
	assert_eq(ship.docking.depart(), "")
	assert_ne(ship.docking.depart(), "", "leaving already")
	assert_eq(_of(&"launched"), [[ship.ship_id, b5.ship_id]])


func test_a_capital_ship_whose_station_is_destroyed_did_not_launch() -> void:
	var ship := await _docked_at_babylon_5()
	var b5 := ship.docking.station()
	var b5_id := b5.ship_id
	b5.destroy()
	assert_eq(ship.docking.depart(), "", "asked before the dock lets go")
	await Ticks.run(3, 40)
	assert_false(ship.is_docked())
	assert_eq(_of(&"destroyed"), [[b5_id, ea.faction_id]], "this says it")
	assert_eq(_of(&"launched"), [])


## A Hyperion with an NPC at the helm, docked at Babylon 5.
func _docked_at_babylon_5() -> Ship:
	system = Content.instantiate(&"b5:ran") as System
	galaxy.zones.add_system(system)
	var b5: Ship = Content.instantiate(&"b5:babylon_5")
	b5.ship_id = galaxy.ids.next_ship()
	system.add_station(b5)
	b5.faction_id = ea.faction_id
	var dock: CapitalDock = b5.get_node("CapitalDock")
	var ship := _ship(&"b5:hyperion", ea)
	var helm := ship.get_node("Consoles/Helm") as Console
	helm.min_rank = 0
	assert_eq(helm.take(_crew(ship, "Bob", false)), "")
	var facing := Basis(dock.global_basis.orthonormalized().y, PI) * dock.global_basis.orthonormalized()
	var port := ship.global_transform.affine_inverse() * ship.docking.global_position
	ship.place(Transform3D(facing, dock.global_position + dock.out() * 5.0 - facing * port))
	ship.linear_velocity = b5.motion_velocity()
	b5.deck.request_dock(ship)
	await Ticks.run(40)
	assert_true(ship.is_docked())
	return ship


# Arrived ----------------------------------------------------------------------

func test_a_ship_that_jumps_arrives_in_the_other_system() -> void:
	system = _add_system()
	var there := _add_system("proxima")
	for player: bool in [true, false]:
		_heard.clear()
		var ship := _fighter("Ann" if player else "Bob", player)
		assert_not_null(ZoneTransfer.move(ship, there, Transform3D(), Vector3.ZERO, Vector3.ZERO))
		assert_eq(_heard, [[&"arrived", ship.ship_id, "proxima"]] as Array[Array], "player: %s" % player)


func test_a_recurring_ship_arrives_but_a_new_worlds_ships_do_not() -> void:
	NetworkTime._tick = 1000
	var world: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(world)
	_listen(world)
	assert_true(world.start_new_world())  # The Sandbox: a Raider carrier every hour.
	assert_eq(_heard, [] as Array[Array], "building a world is nothing happening in it")
	var ids := []
	world.arrivals.arrived.connect(func(ship: Ship) -> void: ids.append(ship.ship_id))
	world.arrivals.server_tick(1000 + HOUR)
	assert_eq(ids.size(), 1)
	assert_eq(_of(&"arrived"), [[ids[0], String(world.zones.hyperspace().name)]])


func test_a_waves_ships_arrive_by_the_gate() -> void:
	var world: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(world)
	_listen(world)
	world.scenario_id = &"b5:pve"
	assert_true(world.start_new_world())
	world.waves.rules.first_wave_seconds = 0.0
	world.waves.next_wave_tick = 0
	var tick := 0
	while world.waves.wave < 1 and tick < 900:
		await Ticks.run(10, tick, 10)
		tick += 10
	var came := world.waves.enemies().map(func(s: Ship) -> Array:
			return [s.ship_id, String(s.get_current_system().name)])
	assert_gt(came.size(), 0)
	assert_eq(_of(&"arrived"), came, "each of them, once")
	assert_eq(_of(&"gate"), [[world.waves.gate().object.ship_id, JumpVortex.Direction.EXIT]])


# Gates ------------------------------------------------------------------------

func test_a_gate_opens_once_its_vortex_is_there() -> void:
	system = _add_system()
	galaxy.zones.add_system(Content.instantiate(Zones.HYPERSPACE))
	var gate := Content.instantiate(&"b5:jump_gate") as SpaceObject
	gate.ship_id = galaxy.ids.next_ship()
	system.add_object(gate)
	var drive: JumpDrive = gate.get_component(JumpDrive)
	assert_true(drive.open(0))
	drive.server_tick(drive.vortex_tick() - 1)
	assert_eq(_of(&"gate"), [], "not while it only flashes")
	drive.server_tick(drive.vortex_tick())
	drive.server_tick(drive.vortex_tick() + 1)
	assert_eq(_of(&"gate"), [[gate.ship_id, JumpVortex.Direction.ENTRY]])


func test_a_loaded_gate_that_was_open_already_is_not_announced_again() -> void:
	system = _add_system()
	var gate := Content.instantiate(&"b5:jump_gate") as SpaceObject
	gate.ship_id = galaxy.ids.next_ship()
	var drive: JumpDrive = gate.get_component(JumpDrive)
	drive.apply_state([TimedEffect.Target.OPEN, 100, JumpVortex.Direction.ENTRY])  # As WorldSpawner does.
	system.add_object(gate)
	drive.server_tick(drive.vortex_tick() + 50)
	assert_not_null(drive.jump_point(), "its vortex is made again")
	assert_eq(_of(&"gate"), [])


func test_a_loaded_gate_that_was_only_flashing_is_announced_when_it_opens() -> void:
	system = _add_system()
	var gate := Content.instantiate(&"b5:jump_gate") as SpaceObject
	gate.ship_id = galaxy.ids.next_ship()
	var drive: JumpDrive = gate.get_component(JumpDrive)
	drive.apply_state([TimedEffect.Target.OPEN, 100, JumpVortex.Direction.EXIT])
	system.add_object(gate)
	drive.server_tick(101)
	drive.server_tick(drive.vortex_tick())
	assert_eq(_of(&"gate"), [[gate.ship_id, JumpVortex.Direction.EXIT]])


# Objectives ---------------------------------------------------------------------

func test_an_objective_that_is_over_however_it_ended() -> void:
	var ends := {
		Objective.State.COMPLETED: func(board: ObjectiveBoard, id: int) -> void: board.complete(id),
		Objective.State.CANCELLED: func(board: ObjectiveBoard, id: int) -> void: board.cancel(id),
		Objective.State.EXPIRED: func(board: ObjectiveBoard, id: int) -> void:
				board.get_objective(id).expires_tick = 5
				board.expire(5),
	}
	for state: Objective.State in ends:
		_heard.clear()
		var o := _patrol()
		galaxy.state.objectives.set_slots(o.id, 3)
		assert_eq(_heard, [] as Array[Array], "posted and changed, not over")
		ends[state].call(galaxy.state.objectives, o.id)
		galaxy.state.objectives.complete(o.id)
		assert_eq(_heard, [[&"objective", o.id, state]] as Array[Array])


func test_objectives_are_still_heard_on_a_new_board_and_in_a_new_world() -> void:
	galaxy.state.objectives = ObjectiveBoard.new(galaxy.ids)  # A restart, or a save's.
	var o := _patrol()
	galaxy.state.objectives.complete(o.id)
	assert_eq(_of(&"objective").size(), 1)
	galaxy.leave_world()  # A whole new WorldState.
	ea = galaxy.factions.create("Earth Alliance", true)
	o = _patrol()
	galaxy.state.objectives.complete(o.id)
	assert_eq(_of(&"objective").size(), 2)


func _patrol() -> Objective:
	return galaxy.state.objectives.post(Objective.Type.PATROL, 0, ea.faction_id, 1, {}, "Patrol")


func test_each_world_hears_only_its_own() -> void:
	var other: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(other)
	other.state.objectives.complete(other.state.objectives.post(Objective.Type.PATROL, 0, 0, 1, {}, "Patrol").id)
	assert_eq(_heard, [] as Array[Array])
	galaxy.state.objectives.complete(_patrol().id)
	assert_eq(_of(&"objective").size(), 1, "its own")
