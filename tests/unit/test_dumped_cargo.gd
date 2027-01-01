extends GutTest
## Picking up dumped cargo, and how long it lasts (#62; owner, 2026-12-23): the
## pilot targets it and asks, within 500 m and slower than 50 m/s beside it; the
## ship takes what fits. After 30 minutes of game time it is gone.

const WATER := &"b5:water"
const FOOD := &"b5:foodstuffs"
const QUANTIUM := &"b5:quantium_40"

var galaxy: Galaxy
var system: System
var container: SpaceObject
var dumped: DumpedCargo
var ship: Ship
var _saved_tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	NetworkTime._tick = 1000
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)
	container = Content.instantiate(&"b5:cargo_container")
	system.add_object(container)
	dumped = container.get_component(DumpedCargo)
	ship = _ship(&"b5:ea_shuttle_cargo", Vector3(200, 0, 0))


func after_each() -> void:
	NetworkTime._tick = _saved_tick


func _ship(content_id: StringName, at: Vector3) -> Ship:
	var s := Content.instantiate(content_id) as Ship
	s.position = at
	system.add_object(s)
	return s


## A player of this machine at the helm of [param s].
func _player_flies(s: Ship) -> Character:
	var pilot := s.spawn_crew(Character.pilot_data("Garibaldi", 0, 1, galaxy.ids.next_pilot()))
	pilot._player_pilot_id = 5
	for console in s.get_node("Consoles").get_children():
		if console is Console and console.get_capability(HelmCapability):
			console.occupy(pilot)
			break
	return pilot


# Picking up ------------------------------------------------------------------

func test_a_ship_beside_it_takes_everything_and_it_is_gone() -> void:
	container.cargo.add(WATER, 120)
	container.cargo.add(FOOD, 30)
	assert_eq(dumped.refusal_for(ship), "")
	assert_eq(dumped.pick_up(ship), {WATER: 120, FOOD: 30} as Dictionary[StringName, int])
	assert_eq(ship.cargo.units(WATER), 120)
	assert_eq(ship.cargo.units(FOOD), 30)
	assert_true(container.is_queued_for_deletion())


func test_what_does_not_fit_stays() -> void:
	container.cargo.add(WATER, 1500)
	assert_eq(dumped.pick_up(ship), {WATER: 1000} as Dictionary[StringName, int])
	assert_eq(container.cargo.units(WATER), 500)
	assert_false(container.is_queued_for_deletion())
	assert_ne(dumped.refusal_for(ship), "", "full now")
	assert_eq(dumped.pick_up(ship), {} as Dictionary[StringName, int])


func test_the_most_valuable_goods_for_their_room_go_first() -> void:
	container.cargo.add(WATER, 1000)
	container.cargo.add(QUANTIUM, 100)
	dumped.pick_up(ship)
	assert_eq(ship.cargo.units(QUANTIUM), 100)
	assert_eq(ship.cargo.units(WATER), 990)


func test_two_ships_never_both_get_it() -> void:
	container.cargo.add(WATER, 100)
	var other := _ship(&"b5:ea_shuttle_cargo", Vector3(-200, 0, 0))
	dumped.pick_up(ship)
	assert_ne(dumped.refusal_for(other), "")
	assert_eq(dumped.pick_up(other), {} as Dictionary[StringName, int])
	assert_eq(ship.cargo.units(WATER) + other.cargo.units(WATER), 100)


func test_too_far_too_fast_or_no_hold_it_refuses() -> void:
	container.cargo.add(WATER, 100)
	ship.place(Transform3D(Basis(), Vector3(500.0 + ship.visual_radius() + 10.0, 0, 0)))
	assert_ne(dumped.refusal_for(ship), "", "too far")
	ship.place(Transform3D(Basis(), Vector3(200, 0, 0)))
	ship.linear_velocity = Vector3(0, 0, 60)
	assert_ne(dumped.refusal_for(ship), "", "too fast")
	ship.linear_velocity = Vector3(0, 0, 40)
	assert_eq(dumped.refusal_for(ship), "")
	var holdless := _ship(&"b5:raider_fighter", Vector3(0, 200, 0))
	holdless.cargo.capacity_m3 = 0.0
	assert_ne(dumped.refusal_for(holdless), "", "no hold")
	assert_ne(dumped.refusal_for(null), "")
	assert_eq(container.cargo.units(WATER), 100, "asking moves nothing")


func test_not_from_another_system() -> void:
	container.cargo.add(WATER, 100)
	var elsewhere: System = preload("res://systems/system_template.tscn").instantiate()
	elsewhere.name = "elsewhere"
	galaxy.zones.add_system(elsewhere)
	var s := Content.instantiate(&"b5:ea_shuttle_cargo") as Ship
	elsewhere.add_ship(s)  # At the same coordinates, another space.
	assert_ne(dumped.refusal_for(s), "")


# Asking ----------------------------------------------------------------------

func test_the_pilot_asks_and_hears_what_came_aboard() -> void:
	container.cargo.add(WATER, 1200)
	_player_flies(ship)
	dumped.request_from(ship)
	assert_eq(ship.cargo.units(WATER), 1000)
	assert_string_contains(ship.comms.reply, "1000 Water")
	assert_string_contains(ship.comms.reply, "200")


func test_a_refused_pilot_hears_why() -> void:
	container.cargo.add(WATER, 100)
	_player_flies(ship)
	ship.linear_velocity = Vector3(0, 0, 90)
	dumped.request_from(ship)
	assert_eq(ship.cargo.units(WATER), 0)
	assert_string_contains(ship.comms.reply, "50 m/s")


func test_a_request_from_nobody_at_a_helm_does_nothing() -> void:
	# The host's own request with no character: sender_character is null.
	container.cargo.add(WATER, 100)
	dumped.request_pickup()
	assert_eq(container.cargo.units(WATER), 100)


func test_the_comms_menu_offers_it_to_the_pilot_with_what_is_in_it() -> void:
	container.cargo.add(WATER, 120)
	var pilot := _player_flies(ship)
	var options := CommsMenu.options_for(pilot, container)
	assert_eq(options.size(), 1)
	assert_eq(options[0].action, "pick_up_cargo")
	assert_string_contains(options[0].text, "120 Water")
	pilot.current_console.vacate()
	assert_eq(CommsMenu.options_for(pilot, container)[0].action, "", "a passenger has no say")


func test_clients_that_know_it_are_told_what_is_in_it() -> void:
	container.cargo.add(WATER, 120)
	var state: Variant = dumped.get_state()
	var copy := Content.instantiate(&"b5:cargo_container") as SpaceObject
	system.add_object(copy)
	var theirs := copy.get_component(DumpedCargo) as DumpedCargo
	theirs.apply_state(state)
	assert_eq(theirs.goods_seen(), {WATER: 120} as Dictionary[StringName, int])


# How long it lasts -----------------------------------------------------------

func test_it_lasts_half_an_hour_of_game_time() -> void:
	container.cargo.add(WATER, 100)
	assert_eq(dumped.expires_tick, 1000 + 1800 * NetworkTime.tickrate)
	dumped.server_tick(dumped.expires_tick - 1)
	assert_false(container.is_queued_for_deletion())
	dumped.server_tick(dumped.expires_tick)
	assert_true(container.is_queued_for_deletion())
	assert_ne(dumped.refusal_for(ship), "", "gone")
