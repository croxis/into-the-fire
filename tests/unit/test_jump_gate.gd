extends GutTest
## The four-pylon jump gate as a SpaceObject (step 5): its JumpDrive plays the
## gate's flashes and sound, and opens a jump point (the vortex, an object of
## its own) at its mouth when the flashes end. A gate never closes its vortex
## while a ship is in it (owner, 2026-12-03); it fails if the gate is destroyed.

var galaxy: Galaxy
var system: System
var gate: SpaceObject
var drive: JumpDrive


func before_each() -> void:
	galaxy = load("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	system = load("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)
	galaxy.zones.add_system(Content.instantiate(Zones.HYPERSPACE))  # Where the gate leads.
	gate = Content.instantiate(&"b5:jump_gate")
	system.add_object(gate)
	drive = gate.get_component(JumpDrive)


func _points() -> Array[SpaceObject]:
	var out: Array[SpaceObject] = []
	for o in system.get_objects():
		if o.get_component(VortexTimeline) and not o.is_queued_for_deletion():
			out.append(o)
	return out


## Opens the gate at tick 0 and runs the drive until its vortex is fully open.
func _open() -> SpaceObject:
	drive.open(0)
	var at := drive.vortex_tick()
	drive.server_tick(at)
	var point: SpaceObject = _points()[0]
	var timeline: VortexTimeline = point.get_component(VortexTimeline)
	return point if timeline.is_open(at + timeline.ticks_for(&"open")) else null


func test_it_is_a_space_object_with_a_jump_drive() -> void:
	assert_not_null(drive)
	assert_eq(drive.object, gate)
	assert_true(drive.has_vortex(), "a gate makes the vortex")


func test_systems_can_spawn_it() -> void:
	var spawner: MultiplayerSpawner = system.get_node("ShipSpawner")
	var scenes: Array[String] = []
	for i in spawner.get_spawnable_scene_count():
		scenes.append(ResourceUID.ensure_path(spawner.get_spawnable_scene(i)))
	assert_has(scenes, gate.scene_file_path)


func test_the_vortex_is_no_longer_the_gates() -> void:
	var animation: AnimationPlayer = gate.get_node("JumpPointAnimation")
	for name in [&"open", &"close"]:
		var a := animation.get_animation(name)
		for t in a.get_track_count():
			assert_false(String(a.track_get_path(t)).contains("VortexOut"), "%s: %s" % [name, a.track_get_path(t)])


func test_the_vortex_opens_when_the_flashes_end() -> void:
	drive.open(0)
	drive.server_tick(drive.vortex_tick() - 1)
	assert_eq(_points().size(), 0, "flashes first")
	drive.server_tick(drive.vortex_tick())
	assert_eq(_points().size(), 1)
	var point: SpaceObject = _points()[0]
	var timeline: VortexTimeline = point.get_component(VortexTimeline)
	assert_eq(timeline.target, TimedEffect.Target.OPEN)
	assert_eq(timeline.since_tick, drive.vortex_tick(), "on the gate's clock")
	drive.server_tick(drive.vortex_tick() + 1)
	assert_eq(_points().size(), 1, "one vortex per opening")


func test_a_gate_opens_a_yellow_entry() -> void:
	var point := _open()
	assert_eq((point.get_component(JumpVortex) as JumpVortex).direction, JumpVortex.Direction.ENTRY)


func test_it_can_open_a_blue_exit() -> void:
	# Ships coming out of hyperspace (debug only until hyperspace exists).
	drive.open(0, JumpVortex.Direction.EXIT)
	drive.server_tick(drive.vortex_tick())
	var point: SpaceObject = _points()[0]
	assert_eq((point.get_component(JumpVortex) as JumpVortex).direction, JumpVortex.Direction.EXIT)


func test_the_vortex_sits_at_the_gates_mouth() -> void:
	gate.place(Transform3D(Basis(Vector3.UP, PI / 2), Vector3(0, 0, 35000)))
	var point := _open()
	var mouth: Node3D = drive.get_node(drive.vortex_at)
	assert_almost_eq(point.global_position.distance_to(mouth.global_position), 0.0, 0.01)
	# Ships enter flying along the gate's -X: into the point's -Z.
	var into := -point.global_basis.z
	assert_almost_eq(into.dot(-gate.global_basis.x), 1.0, 0.0001)
	# The cone's wide radius lies along the gate's Z, as the gate's own vortex did.
	assert_almost_eq(absf(point.global_basis.y.dot(gate.global_basis.z)), 1.0, 0.0001)


func test_the_model_is_10_82_km_long_along_the_mouths_axis() -> void:
	var box := _model_bounds()
	assert_almost_eq(box.size.x, 10820.0, 1.0)
	assert_almost_eq(box.get_center(), Vector3.ZERO, Vector3.ONE * 1.0, "the axis runs through the gate")
	var mouth: Node3D = drive.get_node(drive.vortex_at)
	assert_between(mouth.position.x - box.end.x, 0.0, 300.0, "the vortex opens just past its end")


func test_the_vortex_fills_the_gate_and_stays_inside_its_pylons() -> void:
	var box := _model_bounds()
	var hazard: VortexHazard = _open().get_component(VortexHazard)
	# Up the gate is the vortex's X, level across it (the gate's Z) its Y.
	assert_between(hazard.mouth_width / (box.size.y / 2.0), 0.8, 1.0)
	assert_between(hazard.mouth_height / (box.size.z / 2.0), 0.8, 1.0)


func _model_bounds() -> AABB:
	var box := AABB()
	var first := true
	for mesh: MeshInstance3D in gate.get_node("Model").find_children("*", "MeshInstance3D", true, false):
		var b := gate.global_transform.affine_inverse() * mesh.global_transform * mesh.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func test_its_vortex_is_its_sides() -> void:
	var b5 := galaxy.factions.create("Babylon 5")
	gate.faction_id = b5.faction_id
	var point := _open()
	assert_eq(point.faction_id, b5.faction_id)


func test_closing_closes_the_vortex() -> void:
	var point := _open()
	var at := drive.vortex_tick() + 600
	assert_true(drive.close(at))
	assert_eq((point.get_component(VortexTimeline) as VortexTimeline).target, TimedEffect.Target.CLOSED)


func test_never_closes_on_a_ship_in_the_vortex() -> void:
	var point := _open()
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	system.add_ship(ship)
	ship.place(Transform3D(Basis(), point.global_transform * Vector3(0, 0, -3000)))
	assert_false(drive.close(drive.vortex_tick() + 600), "a ship is in it")
	assert_eq(drive.target, TimedEffect.Target.OPEN)
	ship.place(Transform3D(Basis(), point.global_transform * Vector3(0, 0, 3000)))
	assert_true(drive.close(drive.vortex_tick() + 601), "clear now")


func test_destroyed_its_vortex_fails() -> void:
	var point := _open()
	gate.destroy()
	assert_eq((point.get_component(VortexTimeline) as VortexTimeline).target, TimedEffect.Target.CLOSED)


func test_closed_during_the_flashes_no_vortex_opens() -> void:
	drive.open(0)
	assert_true(drive.close(10))
	drive.server_tick(drive.vortex_tick())
	assert_eq(_points().size(), 0)


func test_a_late_arrival_hears_the_loop_not_the_opening() -> void:
	# A client that comes to know the gate 20 s after it opened.
	var sound: AudioStreamPlayer3D = gate.get_node("Sound")
	var stream := sound.stream as AudioStreamWAV
	var begin := float(stream.loop_begin) / stream.mix_rate
	var tick := ceili(20.0 / NetworkTime.ticktime)
	drive.apply_state([TimedEffect.Target.OPEN, 0])
	drive.update_to(tick)
	assert_true(sound.playing)
	var expected := begin + fmod(20.0 - begin, stream.get_length() - begin)
	assert_almost_eq(TimedEffect.stream_position(stream, 20.0), expected, 0.001)
	assert_almost_eq(sound.get_playback_position(), expected, 0.1)


func test_stream_position() -> void:
	var stream := AudioStreamWAV.new()
	stream.mix_rate = 100
	var data := PackedByteArray()
	data.resize(1000)  # 8-bit mono: 10 s.
	stream.data = data
	assert_almost_eq(TimedEffect.stream_position(stream, 3.0), 3.0, 0.001)
	assert_eq(TimedEffect.stream_position(stream, 12.0), -1.0, "a sound that doesn't loop is over")
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 500
	stream.loop_end = 1000
	assert_almost_eq(TimedEffect.stream_position(stream, 12.0), 7.0, 0.001, "5 s into the 5 s loop, plus 2")


func test_the_debug_command_opens_and_closes_it() -> void:
	var commands := JumpCommands.new(galaxy)
	assert_true(commands.jump_open(""), "the only gate")
	assert_eq(drive.target, TimedEffect.Target.OPEN)
	assert_false(commands.jump_open("No Such Gate"))
	assert_true(commands.jump_close(String(gate.name)))
	assert_eq(drive.target, TimedEffect.Target.CLOSED)


func test_a_scenario_places_it_turned() -> void:
	var b5 := galaxy.factions.create("Babylon 5")
	var scenario := Scenario.new()
	scenario.systems = [&"b5:ran"] as Array[StringName]
	var entry := ScenarioShip.new()
	entry.content_id = &"b5:jump_gate"
	entry.ship_name = "Gate"
	entry.system = &"b5:ran"
	entry.position = Vector3(0, 0, 35000)
	entry.rotation_degrees = Vector3(0, 90, 0)
	entry.faction = "Babylon 5"
	scenario.ships = [entry] as Array[ScenarioShip]
	var placed := ScenarioLoader.populate(scenario, Content.registry, galaxy.factions,
			{&"b5:ran": system}, galaxy.ids, 1)
	assert_eq(placed.size(), 0, "only ships are returned")
	var placed_gate := system.get_node("ships/Gate") as SpaceObject
	assert_not_null(placed_gate)
	assert_eq(placed_gate.faction_id, b5.faction_id)
	assert_ne(placed_gate.ship_id, 0)
	assert_almost_eq(placed_gate.global_basis.x, Vector3(0, 0, -1), Vector3.ONE * 0.0001, "its mouth faces B5")


func test_the_sandbox_has_a_gate_by_babylon_5() -> void:
	var scenario: Scenario = load("res://content/scenarios/sandbox.tres")
	var gates := scenario.ships.filter(func(e: ScenarioShip) -> bool:
		return e.content_id == &"b5:jump_gate" and e.system == &"b5:ran")
	assert_eq(gates.size(), 1)
	if gates.is_empty():
		return
	var g: ScenarioShip = gates[0]
	assert_eq(g.faction, "Babylon 5")
	# In Ran it rides its own body, 50 km off B5 away from the planet
	# (documentation/star_systems.md), so it has its own frame (test_gate_frames.gd).
	assert_eq(g.rails_body, &"jump_gate")
	var bodies := load(Content.path_of(&"b5:epsilon_eridani")) as CelestialSystem
	assert_eq(bodies.find(&"jump_gate").parent_id, &"babylon_5")
	assert_almost_eq(bodies.find(&"jump_gate").offset.length(), 50000.0, 1.0, "50 km from the station")


func test_the_sandbox_has_a_gate_in_orbit_round_io_in_sol() -> void:
	var scenario: Scenario = load("res://content/scenarios/sandbox.tres")
	var gates := scenario.ships.filter(func(e: ScenarioShip) -> bool:
		return e.content_id == &"b5:jump_gate" and e.system == &"b5:sol_system")
	assert_eq(gates.size(), 1)
	if gates.is_empty():
		return
	assert_eq((gates[0] as ScenarioShip).rails_body, &"jump_gate")
	assert_true(scenario.systems.has(&"b5:sol_system"))


func test_no_reopening_while_its_vortex_still_closes() -> void:
	var point := _open()
	var at := drive.vortex_tick() + 600
	drive.close(at)
	assert_false(drive.open(at + 1), "the old vortex is still collapsing")
	drive.exit_point().free()  # Its blue pair in hyperspace closes with it.
	point.free()  # Gone: the server frees them once closed.
	assert_true(drive.open(at + drive.recharge_ticks()), "gone and recharged")


func test_it_recharges_two_minutes_after_it_closes() -> void:
	# Owner, 2026-12-04: a gate opens again only 2 minutes after its last close.
	assert_eq(drive.recharge_seconds, 120.0)
	assert_true(drive.open(0), "never closed: ready")
	drive.close(100)
	assert_false(drive.open(100 + drive.recharge_ticks() - 1), "still recharging")
	assert_true(drive.open(100 + drive.recharge_ticks()))


func test_a_recharging_gate_says_how_long() -> void:
	drive.open(0)
	drive.close(100)
	var fighter := _fighter(Vector3(0, 0, 20000))
	var why := _control().refusal_for(fighter, 100 + drive.recharge_ticks() - roundi(30 / NetworkTime.ticktime))
	assert_string_contains(why, "recharging")
	assert_string_contains(why, "30 s")
	assert_eq(_control().refusal_for(fighter, 100 + drive.recharge_ticks()), "")



# --- Requests and automation (owner, 2026-12-04): a pilot targets the gate,
# presses C and picks Request jump; the gate, fully automated, opens itself.

func _fighter(at: Vector3, faction: Faction = null) -> Ship:
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	system.add_ship(ship)
	ship.place(Transform3D(Basis(), at))
	if faction:
		ship.faction_id = faction.faction_id
	return ship


func _control() -> JumpGateControl:
	return gate.get_component(JumpGateControl) as JumpGateControl


func test_comms_offer_a_jump() -> void:
	var fighter := _fighter(Vector3(0, 0, 20000))
	var me := fighter.get_node("CrewMultiplayerSpawner").spawn(
			Character.pilot_data("Pilot", 0, 1, 1, 0)) as Character
	var options := CommsMenu.options_for(me, gate)
	assert_eq(options.size(), 1)
	assert_eq(options[0].action, "request_jump")
	drive.open(0)
	assert_eq(CommsMenu.options_for(me, gate)[0].action, "", "already open: nothing to ask")


func test_a_request_opens_it() -> void:
	var fighter := _fighter(Vector3(0, 0, 20000))
	assert_eq(_control().refusal_for(fighter), "")
	_control().request_from(fighter, 5)
	assert_eq(drive.target, TimedEffect.Target.OPEN)
	assert_eq(drive.since_tick, 5)


func test_too_far_away_it_refuses() -> void:
	var fighter := _fighter(Vector3(0, 0, _control().request_range + 1000))
	assert_ne(_control().refusal_for(fighter), "")
	_control().request_from(fighter, 5)
	assert_eq(drive.target, TimedEffect.Target.CLOSED)


func test_a_refused_pilot_hears_why() -> void:
	# Refusals were only logged: the pilot saw nothing happen.
	var fighter := _fighter(Vector3(0, 0, _control().request_range + 1000))
	var pilot := fighter.spawn_crew(Character.pilot_data("Pilot", 0, 1, galaxy.ids.next_pilot()))  # Peer 1: here.
	pilot._player_pilot_id = 5
	_control().request_from(fighter, 5)
	assert_string_contains(fighter.comms.reply, String(gate.name))
	assert_string_contains(fighter.comms.reply, "too far away")
	assert_true(CommsReplyLabel.shows(fighter, fighter.comms.reply_usec + 1000))
	assert_false(CommsReplyLabel.shows(fighter, fighter.comms.reply_usec + CommsReplyLabel.SHOW_USEC + 1),
			"said once, then goes")


func test_only_connected_players_hear_and_only_refusals() -> void:
	var fighter := _fighter(Vector3(0, 0, 20000))
	var pilot := fighter.spawn_crew(Character.pilot_data("Pilot", 0, 1, galaxy.ids.next_pilot()))
	pilot._player_pilot_id = 5
	_control().request_from(fighter, 5)
	assert_eq(fighter.comms.reply, "", "it opens: nothing to say")
	pilot.player_connected = false
	fighter.comms.tell("x")
	assert_eq(fighter.comms.reply, "", "a disconnected player isn't told")


func test_with_no_hyperspace_it_refuses() -> void:
	# A world without hyperspace (PvP, owner 2026-12-06): a ship going in would
	# be lost (JumpEntrance), so the gate stays shut and says why.
	galaxy.zones.hyperspace().free()
	var fighter := _fighter(Vector3(0, 0, 20000))
	assert_string_contains(_control().refusal_for(fighter), "hyperspace")
	_control().request_from(fighter, 5)
	assert_eq(drive.target, TimedEffect.Target.CLOSED)


func test_it_opens_for_its_owners_enemies_too() -> void:
	# Owner, 2026-12-13: gates serve every ship, whatever its side.
	var b5 := galaxy.factions.create("Babylon 5")
	var narn := galaxy.factions.create("Narn Regime")
	galaxy.factions.set_score(b5, narn, -30)
	gate.faction_id = b5.faction_id
	var fighter := _fighter(Vector3(0, 0, 20000), narn)
	assert_true(Hostility.at_war(b5, narn), "the test's sides are hostile")
	assert_eq(_control().refusal_for(fighter), "")


func test_unused_it_closes_itself() -> void:
	drive.open(0)
	drive.server_tick(drive.vortex_tick())
	var point := drive.jump_point()
	var open_at := drive.vortex_tick() + (point.get_component(VortexTimeline) as VortexTimeline).ticks_for(&"open")
	var idle := roundi(_control().idle_close_seconds / NetworkTime.ticktime)
	_control().server_tick(open_at + idle - 1)
	assert_eq(drive.target, TimedEffect.Target.OPEN, "not yet")
	_control().server_tick(open_at + idle)
	assert_eq(drive.target, TimedEffect.Target.CLOSED)


## #93: it stood open for 30 s behind the last ship, every time.
func test_used_and_nobody_coming_it_closes_soon() -> void:
	var c := _used_gate()
	_control().server_tick(c.left + c.soon - 1)
	assert_eq(drive.target, TimedEffect.Target.OPEN, "not yet")
	_control().server_tick(c.left + c.soon)
	assert_eq(drive.target, TimedEffect.Target.CLOSED)


func test_used_it_waits_as_long_as_ever_for_a_player_who_could_make_it() -> void:
	var c := _used_gate()
	var late := _fighter(c.point.global_transform * Vector3(0, 0, 9000))
	_seat(late, 2)
	_control().server_tick(c.left + c.soon)
	assert_eq(drive.target, TimedEffect.Target.OPEN, "9 km out: there in time")
	_control().server_tick(c.left + roundi(_control().idle_close_seconds / NetworkTime.ticktime))
	assert_eq(drive.target, TimedEffect.Target.CLOSED, "but no longer than before")


func test_used_it_does_not_wait_for_a_player_who_could_not_make_it() -> void:
	var c := _used_gate()
	_seat(_fighter(c.point.global_transform * Vector3(0, 0, 45000)), 2)
	_control().server_tick(c.left + c.soon)
	assert_eq(drive.target, TimedEffect.Target.CLOSED)


func test_used_it_waits_for_npcs_only_if_they_are_going_in() -> void:
	var c := _used_gate()
	var fighter := _fighter(c.point.global_transform * Vector3(0, 0, 3000))
	var pilot := _seat(fighter, 0)
	pilot.ai_pilot.fly_to(fighter.global_position)
	assert_false(_control().is_anyone_coming(c.left), "only flying about")
	pilot.ai_pilot.thread_vortex(c.point)
	assert_true(_control().is_anyone_coming(c.left), "going in")
	NpcTravel.fly_to_approach(pilot, gate)
	assert_true(_control().is_anyone_coming(c.left), "on its way to the gate")
	_control().server_tick(c.left + c.soon)
	assert_eq(drive.target, TimedEffect.Target.OPEN)


## The gate open, and a ship just gone through it: {point, left: the tick it was last in the
## vortex, soon: how many ticks after that it closes with nobody coming}.
func _used_gate() -> Dictionary:
	drive.open(0)
	drive.server_tick(drive.vortex_tick())
	var point := drive.jump_point()
	var open_at := drive.vortex_tick() + (point.get_component(VortexTimeline) as VortexTimeline).ticks_for(&"open")
	var fighter := _fighter(point.global_transform * Vector3(0, 0, -2000))
	_control().server_tick(open_at + 60)
	fighter.queue_free()
	return {"point": point, "left": open_at + 60, "soon": roundi(_control().used_close_seconds / NetworkTime.ticktime)}


## A pilot at the helm of [param ship]: the player [param player], or an NPC for 0.
func _seat(ship: Ship, player: int) -> Character:
	var pilot := ship.spawn_crew(Character.pilot_data("Pilot", ship.faction_id, 1, galaxy.ids.next_pilot(), player))
	(ship.get_node("Consoles/Cockpit") as Console).occupy(pilot)
	return pilot


func test_in_use_it_stays_open() -> void:
	drive.open(0)
	drive.server_tick(drive.vortex_tick())
	var point := drive.jump_point()
	var open_at := drive.vortex_tick() + (point.get_component(VortexTimeline) as VortexTimeline).ticks_for(&"open")
	var idle := roundi(_control().idle_close_seconds / NetworkTime.ticktime)
	var fighter := _fighter(point.global_transform * Vector3(0, 0, -2000))
	_control().server_tick(open_at + idle)
	assert_eq(drive.target, TimedEffect.Target.OPEN, "a ship is in it")
	fighter.place(Transform3D(Basis(), point.global_transform * Vector3(0, 0, 5000)))
	_control().server_tick(open_at + idle + 1)
	assert_eq(drive.target, TimedEffect.Target.OPEN, "the wait starts again once it's empty")
	_control().server_tick(open_at + 2 * idle + 1)
	assert_eq(drive.target, TimedEffect.Target.CLOSED)
