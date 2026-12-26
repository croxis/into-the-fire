extends GutTest
## A jump point: the jump vortex as an object of its own, placed in a system,
## staying where it opened (owner, 2026-12-03). Ships enter through the mouth;
## touching its wall (sides, back) destroys them; at the transition, about
## 9.5 km in, they go to hyperspace (for now: they leave the system). It stays
## open until its maker closes it, and fails if its maker is destroyed.
## Ships in it while it collapses are destroyed.
##
## Its origin is the centre of the mouth; the cone runs along its -Z.

var galaxy: Galaxy
var system: System
var point: SpaceObject
var timeline: VortexTimeline
var hazard: VortexHazard
var entrance: JumpEntrance
var vortex: JumpVortex
var open_at: int  # The first tick it is fully open.


func before_each() -> void:
	galaxy = load("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	system = load("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)
	point = Content.instantiate(&"b5:jump_point")
	system.add_object(point)
	timeline = point.get_component(VortexTimeline)
	hazard = point.get_component(VortexHazard)
	entrance = point.get_component(JumpEntrance)
	vortex = point.get_component(JumpVortex)
	timeline.open(0)
	open_at = timeline.ticks_for(&"open")


func _ship(at: Vector3) -> Ship:
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	system.add_ship(ship)
	_move(ship, at)
	return ship


## Puts [param ship] at [param at] in the jump point's frame.
func _move(ship: Ship, at: Vector3) -> void:
	ship.place(Transform3D(Basis(), point.global_transform * at))


## A point [param outside] metres beyond the wall (negative: inside it), on
## its X side, [param depth] metres in from the mouth.
func _by_wall(depth: float, outside: float) -> Vector3:
	return Vector3(hazard.mouth_width * (1.0 - depth / hazard.length) + outside, 0, -depth)


func _gone(ship: Ship) -> bool:
	return not is_instance_valid(ship) or ship.is_queued_for_deletion()


func test_it_is_made_of_its_parts() -> void:
	assert_not_null(timeline)
	assert_not_null(hazard)
	assert_not_null(entrance)
	assert_false(point.takes_fire, "weapon fire doesn't affect it (owner): no lead pip")


## The style a drawing machine would make (tests run headless, so none is made
## by itself).
func _show_style(p: SpaceObject = point) -> VortexStyle:
	var visual: VortexVisual = p.get_component(VortexVisual)
	visual.show_style(Content.registry.load_scene(VortexVisual.DEFAULT_STYLE))
	return visual.current_style()


func test_a_headless_machine_draws_no_vortex() -> void:
	# A dedicated server has no GPU: no style, no mesh, and its timing is its own.
	assert_null(point.get_component(VortexVisual).current_style())
	assert_eq(point.find_children("*", "MeshInstance3D", true, false).size(), 0)
	assert_gt(open_at, 0, "it still takes time to open")


func test_the_vortex_starts_closed() -> void:
	var fresh: SpaceObject = Content.instantiate(&"b5:jump_point")
	system.add_object(fresh)
	var vortex: Node3D = _show_style(fresh).get_node("Vortex")
	assert_false(vortex.visible, "its timeline shows it opening")
	assert_lt(vortex.scale.x, 1.0)


func test_the_style_shows_the_timeline() -> void:
	var style := _show_style()
	var player := style.animation_player()
	timeline.update_to(0.0)
	assert_eq(player.current_animation, "open", "the style's animation is the timeline's effect")
	timeline.update_to(float(open_at) * 10.0)
	assert_eq(player.current_animation, "open", "shown once, not restarted")


func test_the_cone_shape() -> void:
	assert_true(hazard.is_inside(Vector3(0, 0, -1000)), "on the axis, in from the mouth")
	assert_false(hazard.is_inside(Vector3(0, 0, 1000)), "in front of the mouth")
	assert_false(hazard.is_inside(Vector3(0, 0, -hazard.length - 10)), "beyond its end")
	assert_false(hazard.is_inside(_by_wall(4000, 10)))
	assert_true(hazard.is_inside(_by_wall(4000, -10)))
	assert_almost_eq(hazard.wall_distance(Vector3(hazard.mouth_width, 0, 0)), 0.0, 0.01, "the rim, across")
	assert_almost_eq(hazard.wall_distance(Vector3(0, hazard.mouth_height, 0)), 0.0, 0.01, "the rim, up")
	assert_gt(hazard.wall_distance(Vector3(0, 0, -1000)), 500.0)


func test_a_ship_flying_in_through_the_mouth_lives() -> void:
	var ship := _ship(Vector3(0, 0, 500))
	hazard.server_tick(open_at)
	_move(ship, Vector3(0, 0, -500))
	hazard.server_tick(open_at + 1)
	_move(ship, Vector3(0, 0, -3000))
	hazard.server_tick(open_at + 2)
	assert_false(_gone(ship))
	assert_has(hazard.occupants(), ship)


func test_a_ship_partway_in_is_in_it() -> void:
	var ship := _ship(Vector3(0, 0, ship_radius_part()))
	assert_has(hazard.occupants(), ship, "its nose is past the mouth")


func ship_radius_part() -> float:
	var probe: Ship = Content.instantiate(&"b5:aurora_starfury")
	system.add_ship(probe)
	var r := probe.visual_radius()
	probe.free()
	return r * 0.5


func test_touching_the_side_destroys_it() -> void:
	var ship := _ship(_by_wall(4000, 1.0))
	hazard.server_tick(open_at)
	assert_true(_gone(ship))


func test_touching_the_back_destroys_it() -> void:
	var ship := _ship(Vector3(0, 0, -hazard.length - 1.0))
	hazard.server_tick(open_at)
	assert_true(_gone(ship))


func test_clear_of_the_wall_it_lives() -> void:
	var beside := _ship(_by_wall(4000, 300))
	var behind := _ship(Vector3(0, 0, -hazard.length - 500))
	hazard.server_tick(open_at)
	assert_false(_gone(beside))
	assert_false(_gone(behind))
	assert_does_not_have(hazard.occupants(), beside)


func test_crossing_the_wall_between_ticks_destroys_it() -> void:
	# Fast ships move further than their size in a tick: what counts is the path.
	var ship := _ship(_by_wall(4000, 300))
	hazard.server_tick(open_at)
	_move(ship, _by_wall(4000, -300))
	hazard.server_tick(open_at + 1)
	assert_true(_gone(ship))


func test_backing_out_through_the_mouth_lives() -> void:
	var ship := _ship(Vector3(0, 0, 500))
	hazard.server_tick(open_at)
	_move(ship, Vector3(0, 0, -800))
	hazard.server_tick(open_at + 1)
	_move(ship, Vector3(0, 0, 800))
	hazard.server_tick(open_at + 2)
	assert_false(_gone(ship))
	assert_does_not_have(hazard.occupants(), ship)


func test_at_the_transition_it_enters_hyperspace() -> void:
	watch_signals(entrance)
	var ship := _ship(Vector3(0, 0, 500))
	hazard.server_tick(open_at)
	_move(ship, Vector3(0, 0, -hazard.transition_depth + 100))
	hazard.server_tick(open_at + 1)
	assert_false(_gone(ship), "not yet")
	_move(ship, Vector3(0, 0, -hazard.transition_depth - 10))
	hazard.server_tick(open_at + 2)
	assert_signal_emitted_with_parameters(entrance, "entered", [ship])
	assert_true(_gone(ship), "it leaves the system (no hyperspace in this world: lost)")


func test_with_hyperspace_in_the_world_it_moves_there() -> void:
	var hyperspace: System = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)
	var ship := _ship(Vector3(0, 0, 500))
	var id := ship.ship_id
	hazard.server_tick(open_at)
	_move(ship, Vector3(0, 0, -hazard.transition_depth - 10))
	var at := ship.global_position
	hazard.server_tick(open_at + 1)
	assert_true(_gone(ship), "it leaves this system")
	var arrived := hyperspace.get_ships()
	assert_eq(arrived.size(), 1, "and arrives in hyperspace")
	if arrived.size() == 1:
		assert_eq(arrived[0].ship_id, id, "the same ship")
		# Placeholder until star anchors (owner, 2026-12-05): where it was.
		assert_almost_eq(arrived[0].global_position, at, Vector3.ONE * 1e-3)


# --- Entry and exit (owner, 2026-12-04): a yellow vortex goes into hyperspace,
# a blue one comes out of it.

func _vortex_material(style: VortexStyle) -> Material:
	return (style.get_node("Vortex") as MeshInstance3D).get_surface_override_material(0)


func test_by_default_it_is_a_yellow_entry() -> void:
	var style := _show_style()
	assert_eq(vortex.direction, JumpVortex.Direction.ENTRY)
	assert_eq(_vortex_material(style), style.entry_material)
	assert_ne(style.entry_material, style.exit_material)


func test_an_exit_is_blue() -> void:
	var style := _show_style()
	vortex.direction = JumpVortex.Direction.EXIT
	assert_eq(_vortex_material(style), style.exit_material, "changes with its direction")


func test_nobody_enters_hyperspace_through_an_exit() -> void:
	vortex.direction = JumpVortex.Direction.EXIT
	watch_signals(entrance)
	var ship := _ship(Vector3(0, 0, 500))
	hazard.server_tick(open_at)
	_move(ship, Vector3(0, 0, -hazard.transition_depth - 10))
	hazard.server_tick(open_at + 1)
	assert_signal_not_emitted(entrance, "entered")
	assert_false(_gone(ship))


func test_an_exits_wall_still_destroys() -> void:
	vortex.direction = JumpVortex.Direction.EXIT
	var ship := _ship(_by_wall(4000, 0.0))
	hazard.server_tick(open_at)
	assert_true(_gone(ship))


func test_its_direction_reaches_clients() -> void:
	vortex.direction = JumpVortex.Direction.EXIT
	var copy: SpaceObject = Content.instantiate(&"b5:jump_point")
	copy.component_state = point.component_state
	add_child_autofree(copy)
	var v: JumpVortex = copy.get_component(JumpVortex)
	assert_eq(v.direction, JumpVortex.Direction.EXIT)
	var style := _show_style(copy)
	assert_eq(_vortex_material(style), style.exit_material)


func test_harmless_until_fully_open() -> void:
	var ship := _ship(_by_wall(4000, 1.0))
	hazard.server_tick(open_at - 1)
	assert_false(_gone(ship))


func test_once_closed_it_leaves_its_factions_list() -> void:
	var registry := FactionRegistry.new()
	var side := registry.create("Side")
	point.faction_registry = registry
	point.faction_id = side.faction_id
	assert_has(side.owned_ships, point)
	timeline.close(open_at + 10)
	timeline.server_tick(open_at + 10 + timeline.ticks_for(&"close"))
	assert_does_not_have(side.owned_ships, point)


func test_closed_by_its_maker_it_goes() -> void:
	var at := open_at + 100
	assert_true(timeline.close(at))
	var done := at + timeline.ticks_for(&"close")
	timeline.server_tick(done - 1)
	assert_false(point.is_queued_for_deletion(), "still closing")
	timeline.server_tick(done)
	assert_true(point.is_queued_for_deletion())


func test_closing_it_spares_ships_outside() -> void:
	var ship := _ship(_by_wall(4000, 1.0))
	timeline.close(open_at + 10)
	hazard.server_tick(open_at + 11)
	assert_false(_gone(ship))


func test_a_ship_inside_when_it_collapses_is_destroyed() -> void:
	# Owner, 2026-12-03: any ship in it short of the transition when it collapses.
	var ship := _ship(Vector3(0, 0, -3000))
	hazard.server_tick(open_at)
	timeline.close(open_at + 10)
	hazard.server_tick(open_at + 10)
	assert_true(_gone(ship))


func test_a_ship_partway_in_when_it_collapses_is_destroyed() -> void:
	var ship := _ship(Vector3(0, 0, ship_radius_part()))
	timeline.close(open_at + 10)
	hazard.server_tick(open_at + 11)
	assert_true(_gone(ship))


func test_flying_into_it_while_it_collapses_destroys() -> void:
	var ship := _ship(Vector3(0, 0, 5000))
	timeline.close(open_at + 10)
	hazard.server_tick(open_at + 11)
	assert_false(_gone(ship), "still outside")
	_move(ship, Vector3(0, 0, -500))
	hazard.server_tick(open_at + 12)
	assert_true(_gone(ship))


func test_an_exit_collapsing_destroys_ships_in_it() -> void:
	vortex.direction = JumpVortex.Direction.EXIT
	var ship := _ship(Vector3(0, 0, -3000))
	timeline.close(open_at + 10)
	hazard.server_tick(open_at + 11)
	assert_true(_gone(ship))


func test_once_closed_it_is_harmless() -> void:
	var ship := _ship(Vector3(0, 0, -3000))
	timeline.close(open_at + 10)
	hazard.server_tick(open_at + 10 + timeline.ticks_for(&"close"))
	assert_false(_gone(ship))


func test_a_ship_inside_dies_when_its_maker_is_destroyed() -> void:
	var maker := _ship(Vector3(0, 0, 5000))
	timeline.bind_maker(maker)
	var ship := _ship(Vector3(0, 0, -3000))
	maker.destroy()
	hazard.server_tick(NetworkTime.tick + 1)
	assert_true(_gone(ship))


func test_it_fails_when_its_maker_is_destroyed() -> void:
	var maker := _ship(Vector3(0, 0, 5000))
	timeline.bind_maker(maker)
	maker.destroy()
	assert_eq(timeline.target, TimedEffect.Target.CLOSED)


func test_its_state_reaches_clients() -> void:
	var copy: SpaceObject = Content.instantiate(&"b5:jump_point")
	copy.component_state = point.component_state
	add_child_autofree(copy)
	var t: VortexTimeline = copy.get_component(VortexTimeline)
	assert_eq(t.target, TimedEffect.Target.OPEN)
	assert_eq(t.since_tick, 0)


func test_systems_can_spawn_it() -> void:
	var spawner: MultiplayerSpawner = system.get_node("ShipSpawner")
	var scenes: Array[String] = []
	for i in spawner.get_spawnable_scene_count():
		scenes.append(ResourceUID.ensure_path(spawner.get_spawnable_scene(i)))
	assert_has(scenes, point.scene_file_path, "else clients never get it")
