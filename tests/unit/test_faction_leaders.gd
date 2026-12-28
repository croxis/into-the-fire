extends GutTest
## Players who lead a faction (#102; owner, 2026-12-28): the host appoints them by name,
## leadership is the player's (not one character's), a successor takes over from a leader
## who leaves, and only the leader changes the faction's trade terms. documentation/faction_leaders.md.

var galaxy: Galaxy
var system: System
var economy: Economy
var players: Players
var ipx: Faction
var ea: Faction
var b5: Ship


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.active_galaxy = true  # A world, as far as commands go; nothing built.
	economy = galaxy.state.economy
	players = galaxy.get_node("Players")
	ea = galaxy.factions.create("Earth Alliance", true)
	ea.ranks = PackedStringArray(["Crewman", "Ensign", "Captain"])
	ipx = galaxy.factions.create("Interplanetary Expeditions", true, false, ea)
	system = preload("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)
	b5 = Content.instantiate(&"b5:babylon_5")
	b5.ship_id = galaxy.ids.next_ship()
	system.add_station(b5)
	b5.faction_id = ea.faction_id
	economy.set_trade_terms(ipx, 10, 25, 5000)


## Player [param title], logged in from [param peer], with a new life in [param side].
func _player(title: String, peer: int, side: Faction = ipx, rank := 0) -> Character:
	players.check_player(title, "pw", peer)
	return _life(title, peer, side, rank)


func _life(title: String, peer: int, side: Faction, rank := 0) -> Character:
	var c := b5.spawn_crew(Character.pilot_data(title, side.faction_id, peer, galaxy.ids.next_pilot(),
			galaxy.state.players.record(title).player_id, rank))
	side.add_member(c)
	FactionLeaders.joined(galaxy, c)
	return c


func _npc(title: String, side: Faction, rank := 0) -> Character:
	var c := b5.spawn_crew(Character.pilot_data(title, side.faction_id, 0, galaxy.ids.next_pilot(), 0, rank))
	side.add_member(c)
	return c


func _die(c: Character) -> void:
	c.free()


func _appoint(faction_name: String, player_name: String) -> String:
	return FactionLeaders.appoint(galaxy, faction_name, player_name)


# Appointing ----------------------------------------------------------------------

func test_an_appointed_player_leads() -> void:
	var ann := _player("Ann", 41)
	var bob := _player("Bob", 42)
	assert_eq(_appoint("Interplanetary Expeditions", "Ann"), "Ann now leads Interplanetary Expeditions.")
	assert_true(ipx.led_by(ann))
	assert_false(ipx.led_by(bob))
	assert_eq(_appoint("interplanetary expeditions", "bob"),
			"Bob now leads Interplanetary Expeditions, in place of Ann.", "case doesn't matter")
	assert_false(ipx.led_by(ann))
	assert_true(ipx.led_by(bob))


func test_an_offline_player_can_be_appointed() -> void:
	var ann := _player("Ann", 41)
	ann.pilot_disconnected()
	players.player_disconnect(41)
	_appoint("Interplanetary Expeditions", "Ann")
	assert_true(ipx.led_by(ann))


func test_a_player_between_lives_can_be_appointed() -> void:
	_die(_player("Ann", 41))
	assert_eq(_appoint("Interplanetary Expeditions", "Ann"), "Ann now leads Interplanetary Expeditions."
			+ " They have no character now, so it counts once they start there.")
	assert_true(ipx.led_by(_life("Ann", 41, ipx)))


func test_leadership_survives_death() -> void:
	var ann := _player("Ann", 41)
	_appoint("Interplanetary Expeditions", "Ann")
	_die(ann)
	assert_true(ipx.led_by(_life("Ann", 41, ipx)), "a new pilot ID, the same player")


func test_a_member_of_another_faction_is_refused() -> void:
	_player("Ann", 41, ea)
	assert_eq(_appoint("Interplanetary Expeditions", "Ann"),
			"Ann is in Earth Alliance, not Interplanetary Expeditions.")
	assert_eq(ipx.leader_player_id, 0)


func test_names_that_match_nobody_or_several_are_refused() -> void:
	_player("Ann", 41)
	_player("ANN", 42)
	assert_eq(_appoint("Interplanetary Expeditions", "Zed"), "No player called \"Zed\" has joined this world.")
	assert_eq(_appoint("Interplanetary Expeditions", "ann"),
			"\"ann\" matches several players: ANN, Ann. Type the name exactly.")
	assert_eq(ipx.leader_player_id, 0)
	_appoint("Interplanetary Expeditions", "Ann")
	assert_eq(ipx.leader_player_id, galaxy.state.players.record("Ann").player_id, "the exact name wins")


func test_unknown_and_closed_factions_are_refused() -> void:
	_player("Ann", 41)
	galaxy.factions.create("Drakh")
	assert_eq(_appoint("Minbari", "Ann"), "No faction called \"Minbari\".")
	assert_eq(_appoint("Drakh", "Ann"), "Drakh takes no players.")


func test_without_a_player_it_says_who_leads() -> void:
	assert_eq(_appoint("Interplanetary Expeditions", ""), "Nobody leads Interplanetary Expeditions.")
	_player("Ann", 41)
	_appoint("Interplanetary Expeditions", "Ann")
	assert_eq(_appoint("Interplanetary Expeditions", ""), "Ann leads Interplanetary Expeditions.")
	var general := _npc("Harlan", ea, 2)
	ea.leader_id = general.pilot_id
	assert_eq(_appoint("Earth Alliance", ""), "Harlan (NPC) leads Earth Alliance.")


func test_a_player_leader_stands_in_for_the_npc_one() -> void:
	var general := _npc("Harlan", ea, 2)
	ea.leader_id = general.pilot_id
	var ann := _player("Ann", 41, ea)
	assert_true(ea.led_by(general))
	_appoint("Earth Alliance", "Ann")
	assert_true(ea.led_by(ann))
	assert_false(ea.led_by(general))


# Succession ----------------------------------------------------------------------

func test_the_highest_ranked_player_online_succeeds() -> void:
	_player("Ann", 41)
	var low := _player("Low", 42, ipx, 0)
	var high := _player("High", 43, ipx, 1)
	var away := _player("Away", 44, ipx, 2)
	away.pilot_disconnected()
	_npc("Nell", ipx, 2)
	_appoint("Interplanetary Expeditions", "Ann")
	_die(galaxy.zones.player_character(galaxy.state.players.record("Ann").player_id))
	_life("Ann", 41, ea)
	assert_true(ipx.led_by(high))
	assert_false(ipx.led_by(low))


func test_a_tie_goes_to_the_longest_service() -> void:
	var ann := _player("Ann", 41)
	var fresh := _player("Fresh", 42)
	var old := _player("Old", 43)
	economy.add_service(fresh, 60)
	economy.add_service(old, 3600)
	_appoint("Interplanetary Expeditions", "Ann")
	_die(ann)
	_life("Ann", 41, ea)
	assert_true(ipx.led_by(old))


func test_an_empty_post_waits_for_the_first_member_to_log_in() -> void:
	var ann := _player("Ann", 41)
	var bob := _player("Bob", 42)
	bob.pilot_disconnected()
	_appoint("Interplanetary Expeditions", "Ann")
	_die(ann)
	_life("Ann", 41, ea)
	assert_eq(ipx.leader_player_id, Faction.SUCCESSOR_WANTED)
	assert_eq(_appoint("Interplanetary Expeditions", ""), "Nobody leads Interplanetary Expeditions."
			+ " The first of its players to log in will.")
	bob.player_connected = true
	FactionLeaders.joined(galaxy, bob)
	assert_true(ipx.led_by(bob))


func test_the_npc_leader_takes_over_again() -> void:
	var general := _npc("Harlan", ea, 2)
	ea.leader_id = general.pilot_id
	var ann := _player("Ann", 41, ea)
	_player("Bob", 42, ea)
	_appoint("Earth Alliance", "Ann")
	_die(ann)
	_life("Ann", 41, ipx)
	assert_true(ea.led_by(general))


func test_nobody_inherits_a_faction_that_never_had_a_player_leader() -> void:
	_player("Ann", 41)
	assert_eq(ipx.leader_player_id, 0)


func test_a_leader_who_moves_to_another_faction_leads_the_old_one_no_more() -> void:
	var ann := _player("Ann", 41)
	_appoint("Interplanetary Expeditions", "Ann")
	ea.add_member(ann)
	assert_eq(ipx.leader_player_id, Faction.SUCCESSOR_WANTED)


# Terms ---------------------------------------------------------------------------

func test_the_leader_sets_the_terms_within_their_ranges() -> void:
	var ann := _player("Ann", 41)
	_appoint("Interplanetary Expeditions", "Ann")
	assert_eq(FactionLeaders.set_terms(galaxy, ann, 20, 8000), "")
	assert_eq(economy.trade_terms(ipx), {"share": 20, "cut": 25, "cargo_limit": 8000})
	FactionLeaders.set_terms(galaxy, ann, 100, 9_000_000)
	assert_eq(economy.trade_terms(ipx), {"share": 50, "cut": 25, "cargo_limit": 50_000})
	FactionLeaders.set_terms(galaxy, ann, -5, -5)
	assert_eq(economy.trade_terms(ipx), {"share": 0, "cut": 25, "cargo_limit": 0})


func test_nobody_else_sets_the_terms() -> void:
	_player("Ann", 41)
	var bob := _player("Bob", 42)
	var outsider := _player("Cid", 43, ea)
	_appoint("Interplanetary Expeditions", "Ann")
	for who: Character in [bob, outsider, null]:
		assert_eq(FactionLeaders.set_terms(galaxy, who, 50, 0), "not a faction's leader")
	assert_eq(economy.trade_terms(ipx).share, 10)


func test_a_request_is_the_senders_own() -> void:
	# No remote sender: the host's own player, peer 1.
	var ann := _player("Ann", 41)
	var host := _player("Host", 1)
	_appoint("Interplanetary Expeditions", "Ann")
	galaxy.purse.request_terms(50, 0)
	assert_eq(economy.trade_terms(ipx).share, 10, "the host's player does not lead")
	_appoint("Interplanetary Expeditions", "Host")
	galaxy.purse.request_terms(50, 0)
	assert_eq(economy.trade_terms(ipx).share, 50)
	assert_false(ipx.led_by(ann))
	assert_true(ipx.led_by(host))


func test_the_host_is_refused_without_a_world() -> void:
	_player("Ann", 41)
	galaxy.active_galaxy = false
	assert_eq(_appoint("Interplanetary Expeditions", "Ann"), "No world is running.")
	assert_eq(ipx.leader_player_id, 0)


func test_spawning_elsewhere_and_logging_in_settle_who_leads() -> void:
	# The game's own way in: SpawnService.enter_world and resume, from this machine.
	var peer := multiplayer.get_unique_id()
	var ann_id := galaxy.state.players.log_in("Ann", "pw")
	var ann := galaxy.spawns.enter_world(b5, "Ann", ipx, peer, ann_id)
	_appoint("Interplanetary Expeditions", "Ann")
	assert_true(ipx.led_by(ann))
	var bob_id := galaxy.state.players.log_in("Bob", "pw")
	var bob := galaxy.spawns.enter_world(b5, "Bob", ipx, peer, bob_id)
	bob.pilot_disconnected()
	_die(ann)
	galaxy.spawns.enter_world(b5, "Ann", ea, peer, ann_id)
	assert_eq(ipx.leader_player_id, Faction.SUCCESSOR_WANTED)
	galaxy.spawns.resume(bob, peer)
	assert_true(ipx.led_by(bob))


func test_a_member_playing_here_is_told_of_a_change() -> void:
	var ann := _player("Ann", multiplayer.get_unique_id())
	_appoint("Interplanetary Expeditions", "Ann")
	assert_eq(b5.comms.reply, "Ann now leads Interplanetary Expeditions.")
	FactionLeaders.set_terms(galaxy, ann, 15, 5000)
	assert_eq(b5.comms.reply, "Interplanetary Expeditions now takes 15% of your trading profit.")


func test_who_is_told_and_what() -> void:
	var told := []
	var ann := _player("Ann", 41)
	_player("Bob", 42)
	_player("Cid", 43, ea)
	_player("Away", 44).pilot_disconnected()
	_appoint("Interplanetary Expeditions", "Ann")
	assert_eq(FactionLeaders.members_online(galaxy, ipx).map(func(c: Character) -> String: return String(c.name)),
			["Ann", "Bob"])
	told.append(FactionLeaders.change_text(ipx, {"share": 10, "cargo_limit": 5000}, {"share": 15, "cargo_limit": 5000}))
	told.append(FactionLeaders.change_text(ipx, {"share": 10, "cargo_limit": 5000}, {"share": 15, "cargo_limit": 0}))
	told.append(FactionLeaders.change_text(ipx, {"share": 10, "cargo_limit": 5000}, {"share": 10, "cargo_limit": 5000}))
	assert_eq(told, ["Interplanetary Expeditions now takes 15% of your trading profit.",
			"Interplanetary Expeditions now takes 15% of your trading profit."
			+ " Only its leader may buy cargo with its money now.", ""])
	assert_eq(FactionLeaders.set_terms(galaxy, ann, 15, 5000), "")


func test_only_the_leader_is_sent_the_panels_values() -> void:
	var ann := _player("Ann", 41)
	var bob := _player("Bob", 42)
	_appoint("Interplanetary Expeditions", "Ann")
	assert_eq(galaxy.purse.purse_of(ann).leads,
			{"name": "Interplanetary Expeditions", "share": 10, "cargo_limit": 5000})
	assert_eq(galaxy.purse.purse_of(bob).leads, {})


# The host's console ----------------------------------------------------------------

func test_the_console_command_appoints_for_the_host() -> void:
	var ann := _player("Ann", 41)
	var commands := LeaderCommands.new(galaxy)
	commands.faction_leader("Interplanetary Expeditions", "Ann")
	assert_true(ipx.led_by(ann))


func test_the_console_command_refuses_a_joined_player() -> void:
	_player("Ann", 41)
	var client := ENetMultiplayerPeer.new()
	assert_eq(client.create_client("127.0.0.1", 9), OK)
	var api := SceneMultiplayer.new()
	get_tree().set_multiplayer(api, galaxy.get_path())
	api.multiplayer_peer = client
	LeaderCommands.new(galaxy).faction_leader("Interplanetary Expeditions", "Ann")
	assert_eq(ipx.leader_player_id, 0, "a client is not the host")
	client.close()
	get_tree().set_multiplayer(null, galaxy.get_path())
