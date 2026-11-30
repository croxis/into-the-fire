extends GutTest
## The Hyperion's consoles (consoles slice 1): a bridge (Command, Commander and
## up, filled first), a helm (Lieutenant and up, flies the ship) and a ready
## room. NPC crew take them by priority and rank.

const Ticks := preload("res://tests/unit/ticks.gd")

var galaxy: Galaxy
var ea: Faction
var hyperion: Ship


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance")
	ea.ranks = PackedStringArray(["Crewman", "Petty Officer", "Ensign", "Lieutenant",
			"Lieutenant Commander", "Commander", "Captain"])
	var system: System = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)
	hyperion = Content.instantiate(&"b5:hyperion")
	hyperion.ship_id = galaxy.ids.next_ship()
	system.add_ship(hyperion)
	hyperion.faction_id = ea.faction_id


func _npc(npc_name: String, rank: int) -> Character:
	return hyperion.spawn_crew(Character.pilot_data(npc_name, ea.faction_id, 0, galaxy.ids.next_pilot(), 0, rank))


func test_the_hyperion_has_a_bridge_a_helm_and_a_ready_room() -> void:
	var bridge := hyperion.get_node("Consoles/Bridge") as Console
	var helm := hyperion.get_node("Consoles/Helm") as Console
	assert_eq(ea.rank_name(bridge.min_rank), "Commander")
	assert_eq(ea.rank_name(helm.min_rank), "Lieutenant")
	assert_gt(bridge.priority, helm.priority, "the bridge is filled first")
	assert_eq((bridge.get_capability(CommandCapability) as CommandCapability).ship, hyperion)
	var helm_capability := helm.get_capability(HelmCapability) as HelmCapability
	assert_eq(helm_capability.ship, hyperion)
	assert_eq(helm_capability.system, hyperion.get_node("Engines"))
	assert_not_null(bridge.camera, "a view for a player there")
	assert_not_null(hyperion.ready_room())


func test_the_bridge_and_helm_switch_to_the_chase_camera_and_back() -> void:
	var chase := hyperion.get_node("Camera3DChase") as Camera3D
	for console_name in ["Bridge", "Helm"]:
		var console := hyperion.get_node("Consoles/" + console_name) as Console
		assert_eq(console.views_in_turn(), [console.camera, chase] as Array[Camera3D])
		console.camera.current = true
		console.change_camera()
		assert_true(chase.current, "%s: to the chase camera" % console_name)
		console.change_camera()
		assert_true(console.camera.current, "%s: and back" % console_name)


func test_the_starfury_cockpit_keeps_its_own_cameras() -> void:
	var starfury: Ship = Content.instantiate(&"b5:aurora_starfury")
	add_child_autofree(starfury)
	var cockpit := starfury.get_node("Consoles/Cockpit") as Console
	assert_eq(cockpit.views_in_turn(), [] as Array[Camera3D], "its three cameras, switched as before")


func test_crew_take_the_bridge_and_helm_by_rank() -> void:
	var crewman := _npc("Crewman", 0)
	var lieutenant := _npc("Lieutenant", 3)
	var captain := _npc("Captain", 6)
	CrewConsoles.fill(hyperion, galaxy.state.objectives)
	assert_eq(captain.current_console, hyperion.get_node("Consoles/Bridge"))
	assert_eq(lieutenant.current_console, hyperion.get_node("Consoles/Helm"))
	assert_true(crewman.current_console.get_capability(TurretCapability) != null,
			"too junior for either: a gunner (the ready room isn't filled)")


## Stands in for the engines: records what the helm asks of them.
class RecordingEngines:
	extends Node
	var asked: Array = []
	func request_thrust(linear: Vector3, rotation: Vector3) -> void:
		asked.append([linear, rotation])


func test_the_helm_asks_its_system_for_thrust_each_tick() -> void:
	# Wiring only (the helm's system is the Hyperion's Engines: tested above).
	# The Hyperion doesn't move yet: none of its thrusters faces forward and
	# none has a max_force (0 by default); its engines are content to set up.
	var helm := (hyperion.get_node("Consoles/Helm") as Console).get_capability(HelmCapability) as HelmCapability
	var engines := RecordingEngines.new()
	autofree(engines)
	helm.system = engines
	helm.throttle = Vector3(0, 0, -1)  # Ahead full: -Z is forward.
	await Ticks.run(1, 1000)
	assert_eq(engines.asked.size(), 1, "once a tick")
	assert_eq(engines.asked[0][0], Vector3(0, 0, -1), "ahead full, as set at the helm")
	Ticks.excuse_jolt_job_pool(get_errors())
