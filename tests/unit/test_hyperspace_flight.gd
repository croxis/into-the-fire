extends GutTest
## Flying in hyperspace (slice 2, owner 2026-12-13): no autobreak there and no
## velocity readouts to lean on. The zone says so (System.autobreak_works,
## System.velocity_shown); normal space is as it was.

var galaxy: Galaxy
var normal: System
var hyperspace: System


func before_each() -> void:
	galaxy = load("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	normal = load("res://systems/system_template.tscn").instantiate()
	normal.name = "Normal"
	galaxy.zones.add_system(normal)
	hyperspace = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)


func _ship(zone: System, id := &"b5:aurora_starfury") -> Ship:
	var ship: Ship = Content.instantiate(id)
	ship.ship_id = galaxy.ids.next_ship()
	zone.add_ship(ship)
	return ship


func _helm(ship: Ship) -> HelmCapability:
	return ship._helms()[0]


func _beacon(at: Vector3) -> SpaceObject:
	var beacon := Content.instantiate(NavBeacons.SCENE_ID) as SpaceObject
	hyperspace.add_object(beacon)
	beacon.place(Transform3D(Basis(), at))
	return beacon


const COASTING := {"throttle": Vector3.ZERO, "rotation": Vector3.ZERO, "autospin": true, "autobreak": true}


func test_only_hyperspace_takes_autobreak_away() -> void:
	assert_true(normal.autobreak_works)
	assert_false(hyperspace.autobreak_works)
	assert_true(normal.velocity_shown)
	assert_false(hyperspace.velocity_shown)


func test_autobreak_pushes_nothing_in_hyperspace() -> void:
	var motion := Vector3(40, -10, -300)
	var spin := Vector3(0, 0.3, 0)
	var there := _helm(_ship(hyperspace)).assist(COASTING, motion, spin, 1.0 / 60.0)
	assert_eq(there[0], Vector3.ZERO, "coasts")
	assert_ne(there[1].y, 0.0, "autospin still works")
	assert_ne(_helm(_ship(normal)).assist(COASTING, motion, spin, 1.0 / 60.0)[0], Vector3.ZERO, "as ever here")


func test_a_ship_without_reverse_thrust_does_not_flip_and_burn_there() -> void:
	var helm := _helm(_ship(hyperspace, &"b5:hyperion"))
	var out := helm.assist(COASTING, Vector3(0, 0, -300), Vector3.ZERO, 1.0 / 60.0)
	assert_eq(out[0], Vector3.ZERO)
	assert_eq(out[1], Vector3.ZERO, "nor turns to")


func test_a_prediction_replay_leaves_autobreak_out_too() -> void:
	# The server's tick and the pilot's replay must agree, or every tick of a
	# coast is a correction.
	var ship := _ship(hyperspace)
	ship.flight = FlightIntegrator.from_body(PhysicsServer3D.body_get_direct_state(ship.get_rid()))
	var s := FlightIntegrator.FlightState.new()
	s.linear_velocity = Vector3(40, 0, -300)
	assert_almost_eq(ship.replay_thrust([COASTING], s, 5)[0], Vector3.ZERO, Vector3.ONE * 1e-6)


func test_it_cannot_be_toggled_in_hyperspace_and_keeps_its_setting() -> void:
	for setting: bool in [false, true]:
		var helm := _helm(_ship(hyperspace))
		helm.autobreak = setting
		assert_eq(helm.toggle_autobreak(), setting)
		assert_eq(helm.autobreak, setting, "as it will be on leaving")
	var here := _helm(_ship(normal))
	assert_true(here.toggle_autobreak())


func test_the_helm_settings_go_through_a_jump_and_back() -> void:
	var ship := _ship(normal)
	_helm(ship).autobreak = true
	_helm(ship).autospin = true
	var there := ZoneTransfer.move(ship, hyperspace, Transform3D(), Vector3.ZERO, Vector3.ZERO)
	assert_true(_helm(there).autospin)
	_helm(there).toggle_autobreak()  # Does nothing there.
	var back := ZoneTransfer.move(there, normal, Transform3D(), Vector3.ZERO, Vector3.ZERO)
	assert_true(_helm(back).autobreak, "the pilot's setting is back")
	assert_true(_helm(back).autospin)


func test_a_ship_left_in_hyperspace_drifts() -> void:
	# Its pilot disconnected (Character.pilot_disconnected).
	var helm := _helm(_ship(hyperspace))
	helm.bring_to_rest()
	assert_true(helm.autospin, "holds its heading")
	assert_false(helm.autobreak, "the pilot's own setting stays")
	helm._rollback_tick(1.0 / 60.0, 1, true)
	assert_eq(helm.throttle, Vector3.ZERO)


# --- HUD -----------------------------------------------------------------------

func test_the_cockpit_shows_no_autobreak_line_there() -> void:
	for zone: System in [normal, hyperspace]:
		var ui: Control = _ship(zone).get_node("SubViewportCenter/center_ui")
		ui._process(0.0)
		assert_eq(ui.get_node("VBoxContainer/AutoBreak").visible, zone == normal, zone.name)
		assert_true(ui.get_node("VBoxContainer/AutoSpin").visible)


func test_the_cockpit_glass_shows_no_velocity_bars_there() -> void:
	for zone: System in [normal, hyperspace]:
		var ui: Control = _ship(zone).get_node("SubViewportWindow/window_ui")
		ui._process(0.0)
		for bar: String in ["Velocity", "X_Velocity", "Y_Velocity"]:
			assert_eq(ui.get_node(bar).visible, zone == normal, "%s in %s" % [bar, zone.name])


func test_the_cockpit_shows_no_speed_line_there_not_even_by_a_beacon() -> void:
	# Owner, 2026-12-13, after the first playtest.
	_beacon(Vector3(0, 0, -20000))
	for zone: System in [normal, hyperspace]:
		var ship := _ship(zone)
		ship.linear_velocity = Vector3(0, 0, -300)
		zone.ship_scanner_check()
		var ui: Control = ship.get_node("SubViewportCenter/center_ui")
		ui._process(0.0)
		assert_eq(ui.get_node("VBoxContainer/Speed").visible, zone == normal, zone.name)
		if zone == normal:
			assert_true(ui.get_node("VBoxContainer/Speed").text.contains("300"))


func test_the_cockpit_shows_the_tachyon_signal_only_there() -> void:
	# Owner, 2026-12-14, after the second playtest: the beam's strength as a percent.
	for zone: System in [normal, hyperspace]:
		var ship := _ship(zone)
		ship.beam.receive(0.874, Vector3.RIGHT)
		var ui: Control = ship.get_node("SubViewportCenter/center_ui")
		ui._process(0.0)
		var line: Label = ui.get_node("VBoxContainer/Tachyon")
		assert_eq(line.visible, zone == hyperspace, zone.name)
		if zone == hyperspace:
			assert_eq(line.text, "TACHYON: 87%")


func test_outside_views_show_no_velocity_bars_there() -> void:
	var was_player := LocalGameManager.player_id
	var ship := _ship(hyperspace)
	var pilot := ship.spawn_crew(Character.pilot_data("Pilot", 0, 0, galaxy.ids.next_pilot()))
	pilot._player_pilot_id = 5
	LocalGameManager.player_id = 5
	(ship.get_node("Consoles/Cockpit") as Console).occupy(pilot)
	galaxy.zone_view.view(hyperspace)
	(ship.get_node("Consoles/Cockpit/Camera3DChase") as Camera3D).current = true
	galaxy.hud.update_targeting()
	galaxy.hud.targeting.update()
	assert_true(galaxy.hud.targeting.get_node("OnScreen").visible, "the marks are there")
	assert_false(galaxy.hud.targeting.get_node("OnScreenFlight").visible)
	LocalGameManager.player_id = was_player
