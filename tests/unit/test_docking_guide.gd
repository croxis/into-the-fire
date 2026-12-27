extends GutTest
## The docking guide on the capital helm's HUD (owner, 2026-12-21): which way to
## slide and turn onto the line into the dock, by the server's own limits.

var galaxy: Galaxy
var system: System
var b5: Ship
var dock: CapitalDock
var ship: Ship


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)
	b5 = Content.instantiate(&"b5:babylon_5")
	b5.ship_id = galaxy.ids.next_ship()
	system.add_station(b5)
	dock = b5.get_node("CapitalDock")
	ship = Content.instantiate(&"b5:hyperion")
	ship.ship_id = galaxy.ids.next_ship()
	system.add_ship(ship)
	_place()
	ship.comms.dock_status = {"state": "cleared", "carrier": b5.ship_id, "bay": String(b5.get_path_to(dock)), "seconds": 200}


## The ship's port 500 m out on the dock's line and pointing into it, then
## [param off] metres right and up as the ship sees it, turned [param left]
## degrees to its left and rolled [param roll] degrees about its nose.
func _place(off := Vector2.ZERO, left := 0.0, roll := 0.0) -> void:
	var at := dock.global_transform.orthonormalized()
	var facing := Basis(at.basis.y, PI) * at.basis * Basis(Vector3.BACK, deg_to_rad(roll))
	var beside := facing * Vector3(off.x, off.y, 0.0)
	facing = facing * Basis(Vector3.UP, deg_to_rad(left))
	var port := ship.global_transform.affine_inverse() * ship.docking.global_position
	ship.place(Transform3D(facing, at.origin + dock.out() * 500.0 + beside - facing * port))


func _read() -> Dictionary:
	return DockingGuide.readings(ship, dock)


func test_lined_up_there_is_nothing_to_do() -> void:
	var r := _read()
	assert_almost_eq(r.distance, 500.0, 0.1)
	assert_true(r.on_line and r.straight and r.slow)
	assert_eq(DockingGuide.lines(r).map(func(l: Array) -> String: return l[0]),
			["Slide  none", "Turn  none", "Distance  500 m", "Speed  0 m/s"])


func test_it_says_which_way_to_slide_whatever_the_ships_roll() -> void:
	for roll in [0.0, 90.0, 200.0]:
		_place(Vector2(-60.0, 10.0), 0.0, roll)  # It is left of the line and above it.
		var r := _read()
		assert_almost_eq(r.slide, Vector2(60.0, -10.0), Vector2.ONE * 0.1, "roll %d" % roll)
		assert_false(r.on_line)
		assert_eq(DockingGuide.lines(r)[0], ["Slide  60 m right, 10 m down", false])


func test_it_says_which_way_to_turn() -> void:
	_place(Vector2.ZERO, 20.0)
	var r := _read()
	assert_almost_eq(r.turn, Vector2(20.0, 0.0), Vector2.ONE * 0.1)
	assert_false(r.straight)
	assert_eq(DockingGuide.lines(r)[1], ["Turn  20° right", false])


func test_it_agrees_with_the_server() -> void:
	b5.faction_id = galaxy.factions.create("Earth Alliance").faction_id
	ship.faction_id = b5.faction_id
	b5.deck.request_dock(ship)
	b5.deck.update(1)
	for off in [39.0, 41.0]:
		_place(Vector2(off, 0.0))
		assert_eq(DockingPolicy.refusal(b5, ship, dock) == "", _read().on_line, "%d m" % off)
	for left in [14.0, 16.0]:
		_place(Vector2.ZERO, left)
		assert_eq(DockingPolicy.refusal(b5, ship, dock) == "", _read().straight, "%d degrees" % left)
	_place()
	ship.linear_velocity = b5.motion_velocity() - dock.out() * (b5.max_docking_speed + 1.0)
	assert_ne(DockingPolicy.refusal(b5, ship, dock), "")
	assert_false(_read().slow)


func test_marks_within_limits_are_inside_the_ring_and_none_leaves_the_scope() -> void:
	assert_almost_eq(DockingGuide.mark_at(Vector2(40.0, 0.0), 40.0), Vector2(DockingGuide.RING, 0.0), Vector2.ONE * 0.01)
	assert_lt(DockingGuide.mark_at(Vector2(0.0, 20.0), 40.0).y, 0.0, "up is up the screen")
	assert_almost_eq(DockingGuide.mark_at(Vector2(5000.0, 0.0), 40.0).length(), DockingGuide.SCOPE, 0.01)


func test_only_while_cleared_for_a_capital_dock() -> void:
	assert_eq(DockingGuide.cleared_dock(ship), dock)
	ship.comms.dock_status.state = "waiting"
	assert_null(DockingGuide.cleared_dock(ship), "not cleared yet")
	ship.comms.dock_status.state = "cleared"
	ship.comms.dock_status.bay = "rotation/Area3DDockRotate"
	assert_null(DockingGuide.cleared_dock(ship), "a bay for small craft")
	ship.comms.dock_status = {}
	assert_null(DockingGuide.cleared_dock(ship))
	assert_null(DockingGuide.cleared_dock(null))


func test_the_helm_shows_it() -> void:
	var hud := (load("res://ui/hud/helm_hud.tscn") as PackedScene).instantiate() as HelmHud
	hud.bind_console(ship.get_node("Consoles/Helm") as Console)
	add_child_autofree(hud)
	assert_true(hud.get_node("DockingGuide").visible)
	ship.comms.dock_status = {}
	hud.update()
	assert_false(hud.get_node("DockingGuide").visible)
