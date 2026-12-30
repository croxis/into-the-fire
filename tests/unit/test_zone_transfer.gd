extends GutTest
## Zone transfer (hyperspace slice 1a): a ship and its crew move from one zone
## to another. A MultiplayerSpawner only replicates nodes it spawned, and a
## reparent isn't replicated, so the destination builds a new ship node and
## the source frees the old one. Everything that names the ship (its world ID,
## its faction, its damage) and its crew (pilot IDs, players, seats, the
## server's queue of a remote pilot's inputs) must carry over.

const SystemScene := preload("res://systems/system_template.tscn")

var galaxy: Galaxy
var source: System
var destination: System


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	source = SystemScene.instantiate()
	source.name = "Source"
	galaxy.zones.add_system(source)
	destination = SystemScene.instantiate()
	destination.name = "Destination"
	galaxy.zones.add_system(destination)


func _fighter() -> Ship:
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	ship.ship_id = galaxy.ids.next_ship()
	source.add_ship(ship)
	return ship


## A pilot at the cockpit of [param ship]: an NPC, or (peer > 0) a remote player.
func _pilot(ship: Ship, pilot_name: String, peer := 0, player_id := 0) -> Character:
	var pilot: Character = ship.get_node("CrewMultiplayerSpawner").spawn(
			Character.pilot_data(pilot_name, ship.faction_id, peer, galaxy.ids.next_pilot()))
	(ship.get_node("Consoles/Cockpit") as Console).occupy(pilot)
	pilot._player_pilot_id = player_id  # After occupy: no camera RPC to a peer that isn't there.
	return pilot


func _move(ship: Ship) -> Ship:
	return ZoneTransfer.move(ship, destination, ship.global_transform, ship.linear_velocity,
			ship.angular_velocity)


func _gone(node: Node) -> bool:
	return not is_instance_valid(node) or node.is_queued_for_deletion() or not node.is_inside_tree()


func test_the_ship_arrives_in_the_destination_and_leaves_the_source() -> void:
	var ship := _fighter()
	var moved := _move(ship)
	assert_not_null(moved)
	assert_eq(System.find_for(moved), destination, "in the destination zone")
	assert_true(_gone(ship), "the old node goes")
	assert_does_not_have(source.get_ships().filter(func(s: Ship) -> bool: return not _gone(s)), ship)
	assert_eq(moved.scene_file_path, ship.scene_file_path, "the same kind of ship")


func test_it_keeps_its_identity_and_damage() -> void:
	var ea := galaxy.factions.create("Earth Alliance")
	var ship := _fighter()
	ship.faction_id = ea.faction_id
	ship.health = 37.0
	var points := ship.system_points
	points[0] = 1.5
	ship.system_points = points
	ship.priority_target_id = 42
	ship.invulnerable = true
	var id := ship.ship_id
	var moved := _move(ship)
	assert_eq(moved.ship_id, id, "the same ship to the world (objectives and orders use the ID)")
	assert_eq(moved.faction_id, ea.faction_id)
	assert_has(ea.owned_ships, moved, "its faction owns the new node")
	assert_does_not_have(ea.owned_ships, ship, "and no longer the old one")
	assert_eq(moved.health, 37.0)
	assert_eq(moved.system_points[0], 1.5, "its damaged systems stay damaged")
	assert_eq(moved.priority_target_id, 42)
	assert_true(moved.invulnerable, "a scenario's invulnerable ship stays so")


func test_it_keeps_its_place_and_motion() -> void:
	var ship := _fighter()
	var at := Transform3D(Basis(Vector3.UP, 0.7), Vector3(1000, -20, -9500))
	var velocity := Vector3(3, 0, -700)
	var spin := Vector3(0, 0.2, 0)
	var moved := ZoneTransfer.move(ship, destination, at, velocity, spin)
	assert_almost_eq(moved.global_position, at.origin, Vector3.ONE * 1e-6)
	assert_almost_eq(moved.global_basis.z, at.basis.z, Vector3.ONE * 1e-6)
	assert_eq(moved.linear_velocity, velocity)
	assert_eq(moved.angular_velocity, spin)


func test_its_crew_move_with_it_to_the_same_seats() -> void:
	var ship := _fighter()
	var old_pilot := _pilot(ship, "Alpha 1")
	var moved := _move(ship)
	var crew := moved.get_crew()
	assert_eq(crew.size(), 1)
	var pilot: Character = crew[0]
	assert_ne(pilot, old_pilot, "a new character from the new ship's spawner")
	assert_eq(String(pilot.name), "Alpha 1")
	assert_eq(pilot.pilot_id, old_pilot.pilot_id, "the same pilot")
	assert_eq(pilot.current_console, moved.get_node("Consoles/Cockpit"), "at the controls")
	assert_true(_gone(old_pilot), "the old character goes")


func test_a_remote_players_input_queue_carries_over() -> void:
	# The server's queue and cushion for this pilot: a fresh channel would start
	# its cushion again, and the pilot's next inputs would be held.
	var ship := _fighter()
	var old_pilot := _pilot(ship, "Remote", 99, 5)
	assert_eq(galaxy.inputs_from(99, InputChannel.encode(
			[InputChannel.make_record(7, Vector3(0, 0, -1), Vector3.ZERO)])), "")
	var channel := old_pilot.input_channel
	var moved := _move(ship)
	var pilot: Character = moved.get_crew()[0]
	assert_eq(pilot.multiplayer_id, 99)
	assert_eq(pilot._player_pilot_id, 5, "the same player")
	assert_same(pilot.input_channel, channel, "the same queue")
	assert_eq(galaxy.inputs_from(99, InputChannel.encode(
			[InputChannel.make_record(8, Vector3(0, 0, -1), Vector3.ZERO)])), "",
			"their inputs reach the moved pilot")
	assert_eq(pilot.input_channel.queued(), 2)


func test_the_hosts_own_fighter_moves_without_a_passenger_camera() -> void:
	# Playtest 2026-12-05 (--testserver): leaving the cockpit while still aboard
	# sends the ship's passenger view, and the host's own RPC runs right here.
	# A Starfury has no passenger camera (no camera_path), so that view must be
	# skipped, not set on null.
	var ship := _fighter()
	assert_null(ship.passenger_camera, "a fighter has no passenger view")
	var host := multiplayer.get_unique_id()
	_pilot(ship, "Host", host, 1)
	var moved := _move(ship)
	assert_not_null(moved)
	assert_eq((moved.get_crew()[0] as Character).current_console, moved.get_node("Consoles/Cockpit"),
			"back at the controls")


func test_moving_is_not_being_destroyed() -> void:
	# Destroyed, the crew would respawn at the nearest carrier and the ship
	# would count as lost.
	var ship := _fighter()
	_pilot(ship, "Alpha 1")
	var carrier: Ship = Content.instantiate(&"b5:hyperion")
	source.add_ship(carrier)
	var crew_before := carrier.get_crew().size()
	watch_signals(ship)
	_move(ship)
	assert_signal_not_emitted(ship, "destroyed")
	assert_eq(carrier.get_crew().size(), crew_before, "nobody respawned at the carrier")


func test_a_ship_leaving_is_not_a_lost_contact() -> void:
	# The fog of war lists a ship freed this frame as gone (despawned, no ghost),
	# not as leaving the picture (a ghost where it was last seen).
	var ship := _fighter()
	ship.leave()
	var listed := {}
	for system in galaxy.zones.systems():
		for object in FogOfWar.objects_in(system):
			listed[object] = true
	assert_false(listed.has(ship), "a ship on its way out is not in the world")


func test_a_ship_kept_at_zero_hull_moves_without_errors() -> void:
	# The new node gets its health before it is in the tree (no multiplayer yet).
	var ship := _fighter()
	ship.survives_zero_hull = true
	ship.health = 0
	var moved := _move(ship)
	assert_not_null(moved)
	assert_eq(float(moved.health), 0.0, "still at 0")
	assert_false(_gone(moved), "not destroyed by its own arrival")


func test_its_cargo_moves_with_it() -> void:
	var ship: Ship = Content.instantiate(&"b5:ea_freighter_medium")
	ship.ship_id = galaxy.ids.next_ship()
	source.add_ship(ship)
	ship.cargo.restore({&"b5:water": 7, &"gone:spice": 40} as Dictionary[StringName, int])
	ship.cargo.set_target(&"b5:foodstuffs", 5)
	var moved := _move(ship)
	assert_eq(moved.cargo.units(&"b5:water"), 7)
	assert_eq(moved.cargo.target(&"b5:foodstuffs"), 5)
	assert_eq(moved.cargo.contents(), {&"b5:water": 7, &"gone:spice": 40, &"b5:foodstuffs": 0}
			as Dictionary[StringName, int], "with what a save kept of a removed mod's")


## Economy slice 7a (#35): its owner, captain, access and crew list go with it.
func test_its_ownership_and_captain_move_with_it() -> void:
	var ship := _fighter()
	ship.ownership = ShipOwnership.for_faction(3, 11)
	ship.ownership.captain_pilot_id = 7
	ship.ownership.access = ShipOwnership.Access.CREW_LIST
	ship.ownership.allowed = PackedInt64Array([7, 8])
	var moved := _move(ship)
	assert_eq(moved.ownership.owner_faction_id, 3)
	assert_eq(moved.ownership.home_id, 11)
	assert_eq(moved.ownership.captain_pilot_id, 7)
	assert_eq(moved.ownership.access, ShipOwnership.Access.CREW_LIST)
	assert_eq(Array(moved.ownership.allowed), [7, 8])


func test_its_post_moves_with_it() -> void:
	var ship := _fighter()
	ship.post = ShipPost.at(&"b5:sol_system", &"io_station", Vector3(5000, 0, 0))
	assert_eq(_move(ship).post.offset, Vector3(5000, 0, 0))
