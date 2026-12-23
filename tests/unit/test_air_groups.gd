extends GutTest
## Carrier air groups (owner, 2026-12-14): a carrier holds named wings of pilot
## IDs, kept in the world's record (WorldState.air_groups), not as factions.

var groups: AirGroups


func before_each() -> void:
	groups = AirGroups.new()


func test_a_pilot_is_in_one_wing_of_one_carrier() -> void:
	groups.add(5, "Zeta Wing", 11)
	groups.add(5, "Zeta Wing", 12)
	groups.add(5, "Alpha Wing", 13)
	assert_eq(groups.carrier_of(11), 5)
	assert_eq(groups.wing_of(13), "Alpha Wing")
	assert_eq(groups.wings(5), PackedStringArray(["Zeta Wing", "Alpha Wing"]), "in the order first named")
	assert_eq(groups.pilots(5, "Zeta Wing"), [11, 12] as Array[int])


func test_nobody_is_in_an_air_group_until_added() -> void:
	assert_eq(groups.carrier_of(11), 0)
	assert_eq(groups.wing_of(11), "")
	assert_eq(groups.wings(5), PackedStringArray())
	assert_eq(groups.pilots(5, "Zeta Wing"), [] as Array[int])


func test_adding_a_pilot_again_moves_them() -> void:
	groups.add(5, "Zeta Wing", 11)
	groups.add(7, "Alpha Wing", 11)
	assert_eq(groups.carrier_of(11), 7)
	assert_eq(groups.pilots(5, "Zeta Wing"), [] as Array[int], "out of the old wing")
	groups.add(7, "Alpha Wing", 11)
	assert_eq(groups.pilots(7, "Alpha Wing"), [11] as Array[int], "never twice")


func test_removing_a_pilot() -> void:
	groups.add(5, "Zeta Wing", 11)
	groups.remove(11)
	assert_eq(groups.carrier_of(11), 0)
	groups.remove(99)  # Nobody: nothing happens.


func test_the_record_round_trips_as_plain_data() -> void:
	# What a save will keep: dictionaries and arrays, IDs not nodes.
	groups.add(5, "Zeta Wing", 11)
	groups.add(5, "Alpha Wing", 12)
	groups.add(7, "Omega Wing", 13)
	var copy := AirGroups.from_data(groups.to_data())
	assert_eq(copy.wings(5), PackedStringArray(["Zeta Wing", "Alpha Wing"]))
	assert_eq(copy.pilots(7, "Omega Wing"), [13] as Array[int])
	assert_eq(copy.carrier_of(12), 5)


func test_the_record_survives_json() -> void:
	# JSON has no ints, only floats: from_data turns IDs back into ints.
	groups.add(5, "Zeta Wing", 11)
	var copy := AirGroups.from_data(JSON.parse_string(JSON.stringify(groups.to_data())))
	assert_eq(copy.pilots(5, "Zeta Wing"), [11] as Array[int])
	assert_eq(copy.carrier_of(11), 5)


func test_a_world_starts_with_none() -> void:
	assert_eq(WorldState.new().air_groups.wings(1), PackedStringArray())


func test_the_smallest_wing_has_the_fewest_pilots() -> void:
	# Where a Sandbox player who spawns aboard is put (owner, 2026-12-15).
	groups.add(5, "Zeta Wing", 11)
	groups.add(5, "Zeta Wing", 12)
	groups.add(5, "Alpha Wing", 13)
	assert_eq(groups.smallest_wing(5), "Alpha Wing")
	groups.add(5, "Alpha Wing", 14)
	assert_eq(groups.smallest_wing(5), "Zeta Wing", "a tie: the wing named first")


func test_an_emptied_wing_is_the_smallest() -> void:
	groups.add(5, "Zeta Wing", 11)
	groups.add(5, "Alpha Wing", 12)
	groups.add(5, "Alpha Wing", 13)
	groups.remove(11)  # Zeta Wing's only pilot died.
	assert_eq(groups.smallest_wing(5), "Zeta Wing")


func test_a_ship_with_no_air_group_has_no_smallest_wing() -> void:
	assert_eq(groups.smallest_wing(5), "")


func test_off_duty_pilots_are_not_counted() -> void:
	# A disconnected player is off duty (owner, 2026-12-15).
	groups.add(5, "Zeta Wing", 11)
	groups.add(5, "Zeta Wing", 12)
	groups.add(5, "Alpha Wing", 13)
	assert_eq(groups.smallest_wing(5, [11, 12] as Array[int]), "Zeta Wing", "nobody on duty there")


func test_a_lost_carriers_wings_move_to_another() -> void:
	# Owner, 2026-12-15: survivors go to the nearest carrier group; same names
	# merge; empty wings go with the carrier.
	groups.add(5, "Alpha Wing", 11)
	groups.add(5, "Beta Wing", 12)
	groups.add(5, "Delta Wing", 13)
	groups.remove(13)
	groups.add(7, "Alpha Wing", 21)
	groups.relocate(5, 7)
	assert_eq(groups.wings(5), PackedStringArray(), "the lost carrier has none")
	assert_eq(groups.wings(7), PackedStringArray(["Alpha Wing", "Beta Wing"]), "Delta Wing was empty")
	assert_eq(groups.pilots(7, "Alpha Wing"), [21, 11] as Array[int], "merged")
	assert_eq(groups.carrier_of(12), 7)


func test_a_lost_carriers_wings_stay_with_nowhere_to_go() -> void:
	groups.add(5, "Alpha Wing", 11)
	groups.add(5, "Delta Wing", 13)
	groups.remove(13)
	groups.relocate(5, 0)
	assert_eq(groups.wings(5), PackedStringArray(["Alpha Wing"]), "only the empty wing goes")
	assert_eq(groups.carrier_of(11), 5)


func test_a_wing_can_be_named_before_it_has_pilots() -> void:
	# Testbox (owner, 2026-12-16): Babylon 5's wings start empty, for players.
	groups.add_wing(5, "Alpha Wing")
	groups.add_wing(5, "Zeta Wing")
	assert_eq(groups.wings(5), PackedStringArray(["Alpha Wing", "Zeta Wing"]), "in the order named")
	assert_eq(groups.pilots(5, "Alpha Wing"), [] as Array[int])
	assert_eq(groups.smallest_wing(5), "Alpha Wing")


func test_naming_a_wing_again_keeps_its_pilots() -> void:
	groups.add(5, "Zeta Wing", 11)
	groups.add_wing(5, "Zeta Wing")
	assert_eq(groups.pilots(5, "Zeta Wing"), [11] as Array[int])


func test_an_empty_wing_survives_a_save() -> void:
	groups.add_wing(5, "Zeta Wing")
	assert_eq(AirGroups.from_data(groups.to_data()).wings(5), PackedStringArray(["Zeta Wing"]))


# A pilot's wing on their character (PvP arena, owner 2026-12-16) ------------
# Air groups live on the server, but clients colour contacts by wing in an
# arena, so the server copies each pilot's wing onto their Character, which
# replicates it (CharacterSync) like faction_id.

func _pilot(pilot_id: int) -> Character:
	var c: Character = preload("res://characters/character.tscn").instantiate()
	c.pilot_id = pilot_id
	add_child_autofree(c)  # serialize() reads its state machine, set up in the tree.
	return c


func test_tag_copies_a_pilots_wing_onto_their_character() -> void:
	groups.add(5, "Zeta Wing", 11)
	var pilot := _pilot(11)
	groups.tag(pilot)
	assert_eq(pilot.wing_carrier_id, 5)
	assert_eq(pilot.wing, "Zeta Wing")
	groups.remove(11)
	groups.tag(pilot)
	assert_eq(pilot.wing_carrier_id, 0, "out of every wing")
	assert_eq(pilot.wing, "")


func test_a_characters_wing_travels_with_it() -> void:
	# Launching, docking and respawning make a new Character from serialize().
	var pilot := _pilot(11)
	pilot.wing_carrier_id = 5
	pilot.wing = "Zeta Wing"
	var copy := _pilot(0)
	copy.restore(pilot.serialize())
	assert_eq(copy.wing_carrier_id, 5)
	assert_eq(copy.wing, "Zeta Wing")


func test_a_characters_wing_replicates_to_clients() -> void:
	var c: Character = preload("res://characters/character.tscn").instantiate()
	autofree(c)
	var config: SceneReplicationConfig = (c.get_node("CharacterSync") as MultiplayerSynchronizer).replication_config
	# The shown ones: a pilot under a cover flies in no wing (#61, test_transponder.gd).
	for property in [NodePath(".:shown_wing_carrier_id"), NodePath(".:shown_wing")]:
		assert_true(config.has_property(property), str(property))
		if config.has_property(property):
			assert_true(config.property_get_spawn(property), "%s: sent at spawn" % property)
			assert_eq(config.property_get_replication_mode(property),
					SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE, "%s: and when it changes" % property)
