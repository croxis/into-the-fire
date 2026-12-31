extends GutTest
## The factions of the Sandbox that no player may join yet: Centauri and Narn, each with a
## military; the Minbari, its three castes (its Warrior caste a military); and the Shadows,
## the Vorlons and the Firstones. None takes players, and each is set up as the others are.

var galaxy: Galaxy


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	assert_true(galaxy.start_new_world())  # The Sandbox, the default.


func after_each() -> void:
	NetworkTime._tick = 0  # WorldClock moved the game's clock; tests share it.


func _faction(faction_name: String) -> Faction:
	var f := galaxy.factions.find_by_name(faction_name)
	assert_not_null(f, faction_name)
	return f


func test_centauri_is_a_faction_no_player_may_join() -> void:
	var centauri := _faction("Centauri")
	assert_null(centauri.parent_faction)
	assert_false(centauri.accept_players)


func test_royal_navy_is_centauris_military_and_no_player_may_join() -> void:
	var navy := _faction("Centauri Royal Navy")
	assert_eq(navy.parent_faction, _faction("Centauri"))
	assert_true(navy.military)
	assert_false(navy.accept_players)


func test_narn_and_its_military_are_factions_no_player_may_join() -> void:
	var narn := _faction("Narn")
	assert_null(narn.parent_faction)
	assert_false(narn.accept_players)
	var military := _faction("Narn Military")
	assert_eq(military.parent_faction, narn)
	assert_true(military.military)
	assert_false(military.accept_players)


func test_minbari_castes_are_closed_and_only_the_warriors_are_military() -> void:
	var minbari := _faction("Minbari")
	assert_null(minbari.parent_faction)
	assert_false(minbari.accept_players)
	for caste in ["Minbari Worker Caste", "Minbari Warrior Caste", "Minbari Religious Caste"]:
		var f := _faction(caste)
		assert_eq(f.parent_faction, minbari, caste)
		assert_false(f.accept_players, caste)
		assert_eq(f.military, caste == "Minbari Warrior Caste", caste)


func test_warrior_caste_has_the_fleet_ranks_under_the_same_rules() -> void:
	# The warrior caste's eight ranks, lowest first: Galrin (trainee) to War Leader.
	var warriors := _faction("Minbari Warrior Caste")
	var earthforce := _faction("Earthforce")
	assert_eq(warriors.ranks.size(), 8)
	assert_eq(warriors.rank_titles.size(), 8)
	assert_false(warriors.ranks.has("Crewman"), "its own names, not Earthforce's")
	assert_eq(warriors.starting_rank, "Galrin")  # Earthforce's: Crewman, the lowest
	assert_eq(warriors.any_craft_rank, "Hiai'i")  # Earthforce's: Ensign
	# The same thresholds as Earthforce's merit: Petty Officer 25, Ensign 100, Lieutenant 300.
	var merit: MeritRules = warriors.merit_rules
	assert_eq(merit.ranks.values(), earthforce.merit_rules.ranks.values())
	assert_eq(merit.ranks.keys(), ["Kor", "Hiai'i", "Hiai'sa"])
	assert_eq(merit.senior_rank, "Hiai'i")  # Earthforce's: Ensign
	assert_eq(merit.hyperspace_patrol_rank, "Kor")  # Earthforce's: Petty Officer
	for rank_name in merit.ranks:
		assert_true(warriors.ranks.has(rank_name), rank_name)


func test_shadows_vorlons_and_firstones_are_factions_no_player_may_join() -> void:
	for faction_name in ["Shadows", "Vorlons", "Firstones"]:
		var f := _faction(faction_name)
		assert_null(f.parent_faction, faction_name)
		assert_false(f.accept_players, faction_name)
