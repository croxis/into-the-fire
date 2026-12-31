extends GutTest
## The Centauri and Narn factions and their militaries (Centauri Royal Navy, Narn Military) in the
## Sandbox. None takes players yet: a player may not choose or start in any of them.

var galaxy: Galaxy


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	assert_true(galaxy.start_new_world())  # The Sandbox, the default.


func after_each() -> void:
	NetworkTime._tick = 0  # WorldClock moved the game's clock; tests share it.


func test_centauri_is_a_faction_no_player_may_join() -> void:
	var centauri := galaxy.factions.find_by_name("Centauri")
	assert_not_null(centauri)
	assert_null(centauri.parent_faction)
	assert_false(centauri.accept_players)


func test_narn_and_its_military_are_factions_no_player_may_join() -> void:
	var narn := galaxy.factions.find_by_name("Narn")
	var military := galaxy.factions.find_by_name("Narn Military")
	assert_not_null(narn)
	assert_null(narn.parent_faction)
	assert_false(narn.accept_players)
	assert_eq(military.parent_faction, narn)
	assert_true(military.military)
	assert_false(military.accept_players)


func test_royal_navy_is_centauris_military_and_no_player_may_join() -> void:
	var centauri := galaxy.factions.find_by_name("Centauri")
	var navy := galaxy.factions.find_by_name("Centauri Royal Navy")
	assert_not_null(navy)
	assert_eq(navy.parent_faction, centauri)
	assert_true(navy.military)
	assert_false(navy.accept_players)
