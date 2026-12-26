extends GutTest
## Sitting characters at consoles.

const CharacterScene := preload("res://characters/character.tscn")


## A console like the Starfury cockpit: capabilities mixed with other children.
func _console() -> Console:
	var console := Console.new()
	console.name = "Cockpit"
	var camera := Camera3D.new()
	camera.name = "Camera"
	console.add_child(camera)
	console.camera_path = NodePath("Camera")
	var helm := ConsoleCapability.new()
	helm.name = "Helm"
	console.add_child(helm)
	var reticles := Node3D.new()  # Not a capability.
	reticles.name = "TargetRecticles"
	console.add_child(reticles)
	add_child_autofree(console)
	return console


func _character() -> Character:
	var c: Character = CharacterScene.instantiate()
	c.name = "Pilot"
	c.multiplayer_id = multiplayer.get_unique_id()
	add_child_autofree(c)
	return c


func test_occupy_ignores_children_that_are_not_capabilities() -> void:
	var console := _console()
	var pilot := _character()

	assert_true(console.occupy(pilot))
	assert_eq(console.occupant, pilot)
	assert_eq(pilot.current_console, console)


func test_occupied_console_refuses_a_second_character() -> void:
	var console := _console()
	console.occupy(_character())
	var second := _character()
	assert_false(console.occupy(second))
	assert_null(second.current_console)


func test_get_capability_finds_by_type_not_node_name() -> void:
	var console := _console()
	var command := CommandCapability.new()
	command.name = "CapabilityCommand"  # Node names vary between scenes.
	console.add_child(command)

	assert_eq(console.get_capability(CommandCapability), command)
	assert_null(console.get_capability(WeaponsCapability), "no weapons on this console")


func test_has_capability_is_case_insensitive() -> void:
	var console := _console()
	assert_true(console.has_capability("helm"))
	assert_false(console.has_capability("TargetRecticles"), "only capabilities count")


# The occupant's HUD and camera. A HudLayer is passed in directly; in the game
# the console finds Galaxy.hud.

func _player() -> Character:
	var c := _character()
	c._player_pilot_id = 3
	return c


func _console_with_hud() -> Console:
	var console := _console()
	console.hud_scene = preload("res://tests/unit/fake_console_hud.gd").scene()
	console.hud_layer = HudLayer.new()
	add_child_autofree(console.hud_layer)
	return console


func test_player_at_a_console_sees_its_hud() -> void:
	var console := _console_with_hud()
	console.occupy(_player())
	assert_not_null(console.hud_layer.console_hud)
	assert_eq(console.hud_layer.console_hud.console, console)


func test_leaving_the_console_removes_its_hud() -> void:
	var console := _console_with_hud()
	console.occupy(_player())
	console.vacate()
	assert_null(console.hud_layer.console_hud)


func test_npc_at_a_console_leaves_the_local_screen_alone() -> void:
	# NPC crew carry the server's peer id, so on a host-and-play server an RPC
	# "to the occupant" would land on the host player's own screen.
	var view := Camera3D.new()  # What the local player is looking through.
	add_child_autofree(view)
	view.current = true
	var console := _console_with_hud()
	console.occupy(_character())
	assert_null(console.hud_layer.console_hud)
	assert_true(view.current, "the NPC's camera must not become the view")


# Seats reach clients (netcode N3a): occupy() runs on the server only, so the
# character carries a synced path to its console.

func test_occupying_records_the_seat() -> void:
	var console := _console()
	var pilot := _character()
	console.occupy(pilot)
	assert_eq(pilot.get_node(pilot.seat), console)


func test_leaving_clears_the_seat() -> void:
	var console := _console()
	var pilot := _character()
	console.occupy(pilot)
	console.vacate()
	assert_true(pilot.seat.is_empty())
	assert_null(pilot.current_console)


func test_a_synced_seat_tells_a_client_where_it_sits() -> void:
	# What a client sees: only the replicated seat path, no occupy() call.
	var console := _console()
	var pilot := _character()
	pilot.seat = pilot.get_path_to(console)
	assert_eq(pilot.current_console, console)


func test_seats_are_replicated() -> void:
	var config: SceneReplicationConfig = (CharacterScene.instantiate() as Node).get_node("CharacterSync").replication_config
	assert_true(config.has_property(NodePath(".:seat")))


# Its capabilities are remembered (every ship asks for them each tick, 2026-12-26)
# and looked up again when its children change.

## Notes what its console says it has as it is added.
class Curious:
	extends ConsoleCapability
	var seen_entering: Array = []
	var seen_ready: Array = []

	func _enter_tree() -> void:
		seen_entering = Array(get_parent().capabilities)

	func _ready() -> void:
		seen_ready = Array(get_parent().capabilities)


func test_capabilities_follow_its_children() -> void:
	var console := _console()
	var helm: ConsoleCapability = console.get_node("Helm")
	assert_eq(console.capabilities, [helm])
	var command := CommandCapability.new()
	console.add_child(command)
	assert_eq(console.capabilities, [helm, command], "added")
	console.move_child(command, 0)
	assert_eq(console.capabilities, [command, helm], "in scene order")
	console.remove_child(command)
	assert_eq(console.capabilities, [helm], "removed")
	assert_null(console.get_capability(CommandCapability))
	var weapons := WeaponsCapability.new()
	helm.replace_by(weapons)
	assert_eq(console.capabilities, [weapons], "one for another")
	helm.free()
	weapons.free()
	assert_eq(console.capabilities, [], "freed")
	console.add_child(command)
	assert_eq(console.capabilities, [command], "back again")


func test_a_capability_finds_itself_as_it_is_added() -> void:
	var console := _console()
	var helm: ConsoleCapability = console.get_node("Helm")
	assert_eq(console.capabilities, [helm])
	var curious := Curious.new()
	console.add_child(curious)
	assert_eq(curious.seen_entering, [helm, curious])
	assert_eq(curious.seen_ready, [helm, curious])


func test_nobody_can_change_a_consoles_capabilities_by_accident() -> void:
	var console := _console()
	assert_true(console.capabilities.is_read_only())
	var before := console.capabilities
	console.add_child(CommandCapability.new())
	assert_eq(before.size(), 1, "a list someone is going through stays as it was")
