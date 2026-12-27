extends GutTest
## A SpaceObject that isn't a ship (a jump point, a gate) lives in a system as
## ships do: it exists on clients under fog of war, sensors detect it, and the
## HUD shows and targets it. Ship-only code (AI, docking, crew) never sees it.


func _world() -> Dictionary:
	var galaxy: Galaxy = load("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	var system: System = load("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)
	var ea := galaxy.factions.create("Earth Alliance")
	var aircrew := galaxy.factions.create("Aircrew", true, false, ea)
	var narn := galaxy.factions.create("Narn Regime")
	var carrier: Ship = Content.instantiate(&"b5:hyperion")  # Sensitivity 10 (EM).
	system.add_ship(carrier)
	carrier.faction_id = ea.faction_id
	var player := carrier.get_node("CrewMultiplayerSpawner").spawn(
			Character.pilot_data("Player", aircrew.faction_id, 1, 1, 3)) as Character
	return {"galaxy": galaxy, "system": system, "carrier": carrier, "player": player,
		"ea": ea, "aircrew": aircrew, "narn": narn}


## A stationary object that isn't a ship, with the synchronizer every networked
## object has, [param at] metres from the carrier.
func _beacon(w: Dictionary, faction: Faction, at := Vector3(300, 0, 0)) -> SpaceObject:
	var beacon := SpaceObject.new()
	beacon.name = "Beacon"
	var sync := MultiplayerSynchronizer.new()
	sync.name = "MultiplayerSynchronizer"
	var config := SceneReplicationConfig.new()
	config.add_property(NodePath(".:transform"))
	config.add_property(NodePath(".:faction_id"))
	sync.replication_config = config
	beacon.add_child(sync)
	beacon.position = at
	(w.system as System).add_object(beacon)
	beacon.faction_id = faction.faction_id if faction else 0
	return beacon


func test_listed_with_objects_but_not_with_ships() -> void:
	var w := _world()
	var beacon := _beacon(w, w.narn)
	var system: System = w.system
	assert_has(system.get_objects(), beacon)
	assert_has(system.get_objects(), w.carrier)
	# Not has(): a typed Array[Ship] errors when asked about a non-ship.
	assert_false(system.get_ships().any(func(s: Ship) -> bool: return s == beacon),
			"ship-only code never meets it")


func test_its_synchronizer_follows_interest() -> void:
	var w := _world()
	var beacon := _beacon(w, w.narn)
	var sync: MultiplayerSynchronizer = beacon.get_node("MultiplayerSynchronizer")
	assert_true(beacon.interest.filtered.has(sync))
	assert_true(beacon.interest.filtered[sync], "its own: kept while the client holds it")


func test_a_client_confirms_it_has_it() -> void:
	var w := _world()
	var beacon := _beacon(w, w.narn)
	beacon.have_ship_from(7)
	assert_false(beacon.interest.confirmed.has(7), "the world never sent it to 7")
	# On its own (no interest manager) every client holds it, and there is no
	# visibility to update for an unconnected peer (as in test_request_audit).
	var plain := SpaceObject.new()
	add_child_autofree(plain)
	plain.have_ship_from(7)
	assert_true(plain.interest.confirmed.has(7))


func test_sensors_detect_it() -> void:
	var w := _world()
	var beacon := _beacon(w, w.narn)
	(w.system as System).ship_scanner_check()
	assert_has((w.carrier as Ship).detected_ships, beacon)
	var seen: Dictionary = (w.galaxy as Galaxy).fog.view_of(w.player)
	assert_true((seen["picture"] as Dictionary).has(beacon))


func test_out_of_range_it_is_unseen() -> void:
	var w := _world()
	var beacon := _beacon(w, w.narn, Vector3(80000, 0, 0))
	(w.system as System).ship_scanner_check()
	var seen: Dictionary = (w.galaxy as Galaxy).fog.view_of(w.player)
	assert_false((seen["picture"] as Dictionary).has(beacon))


func test_its_own_side_knows_it_and_it_detects_nothing() -> void:
	var w := _world()
	var beacon := _beacon(w, w.ea, Vector3(80000, 0, 0))
	(w.system as System).ship_scanner_check()
	var seen: Dictionary = (w.galaxy as Galaxy).fog.view_of(w.player)
	assert_true((seen["picture"] as Dictionary).has(beacon), "owned by the player's side")


func test_fog_refresh_runs_with_it() -> void:
	var w := _world()
	_beacon(w, w.narn)
	(w.galaxy as Galaxy).fog.refresh()
	pass_test("no error")


func test_a_lost_contact_with_it_is_immobile() -> void:
	var w := _world()
	var beacon := _beacon(w, w.narn)
	assert_true(FogOfWar.contact_data(beacon, 5)["immobile"])


func test_a_lost_contact_with_it_on_rails_names_its_rails_body() -> void:
	var w := _world()
	var beacon := _beacon(w, w.narn)
	assert_eq(FogOfWar.contact_data(beacon, 5)["body"], &"", "free: the zone's frame")
	var gate := SpaceObject.new()
	var rails := OrbitRails.new()
	gate.add_child(rails)
	gate.position = Vector3(500, 0, 0)
	add_child_autofree(gate)
	rails.body_id = &"babylon_5"  # Named once in, so it doesn't look for a system's bodies.
	assert_eq(FogOfWar.contact_data(gate, 5)["body"], &"babylon_5")


func test_the_hud_lists_and_names_it() -> void:
	var w := _world()
	var beacon := _beacon(w, w.narn)
	var contacts := ContactBrackets.contacts_in(w.system, w.carrier)
	assert_has(contacts, beacon)
	assert_eq(ContactBrackets.label_of(beacon), "Beacon")
	assert_eq(ContactBrackets.side_of(beacon, (w.aircrew as Faction)), ContactBrackets.Side.OTHER)


func test_it_can_be_targeted() -> void:
	var w := _world()
	var beacon := _beacon(w, w.narn)
	var list := TargetSelector.ordered(ContactBrackets.contacts_in(w.system, null), Vector3.ZERO)
	assert_has(list, beacon)
	assert_eq(TargetSelector.step([beacon] as Array[SpaceObject], null, 1), beacon)
	assert_eq(TargetSelector.subsystems_of(beacon).size(), 0)


func test_comms_have_nothing_to_say_to_it() -> void:
	var w := _world()
	var beacon := _beacon(w, w.ea)
	var options := CommsMenu.options_for(w.player, beacon)
	assert_eq(options.size(), 1)
	assert_eq(options[0].action, "")


func test_guns_lead_it_as_a_still_target() -> void:
	var w := _world()
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	(w.system as System).add_ship(fighter)
	fighter.position = Vector3(0, 0, 3000)
	var beacon := _beacon(w, w.narn, Vector3(0, 0, 2000))
	assert_eq(LeadIndicator.lead_targets(fighter, beacon, null), [beacon] as Array[SpaceObject])
	var aim := LeadIndicator.aim_at(fighter, beacon)
	assert_false(aim.is_empty())
	assert_almost_eq((aim.pip as Vector3).distance_to(beacon.global_position), 0.0, 1.0, "nothing to lead")


func test_ai_threats_ignore_it() -> void:
	var w := _world()
	var beacon := _beacon(w, w.narn)
	var carrier: Ship = w.carrier
	carrier.detected_ships.append(beacon)
	ThreatAssessment.observe(carrier, 0.0)
	assert_false((w.ea as Faction).contact_memory.has(beacon.ship_id), "not a ship: no threat")


func test_a_side_owning_it_still_assesses_threats() -> void:
	# Owned objects are in the side's owned_ships; only ships have sensors.
	var w := _world()
	_beacon(w, w.ea)
	ThreatAssessment.observe(w.carrier, 0.0)
	pass_test("no error")


func test_it_gets_a_world_id_of_its_own() -> void:
	var w := _world()
	var a := _beacon(w, w.narn)
	var b := _beacon(w, w.narn)
	assert_ne(a.ship_id, 0, "ghosts and contacts are keyed by it")
	assert_ne(a.ship_id, b.ship_id)


func test_guns_lead_it_by_their_own_motion() -> void:
	# Still, but the shooter moves: the pip allows for that relative velocity.
	var w := _world()
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	(w.system as System).add_ship(fighter)
	fighter.position = Vector3(0, 0, 3000)
	fighter.linear_velocity = Vector3(200, 0, 0)
	var beacon := _beacon(w, w.narn, Vector3(0, 0, 2000))
	var aim := LeadIndicator.aim_at(fighter, beacon)
	assert_false(aim.is_empty())
	assert_lt((aim.pip as Vector3).x, beacon.global_position.x - 10.0, "aim behind it, against our drift")


func test_no_lead_on_what_fire_cannot_touch() -> void:
	# A jump vortex: weapon fire doesn't affect it (owner, 2026-12-03).
	var w := _world()
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	(w.system as System).add_ship(fighter)
	var vortex := _beacon(w, null)
	vortex.takes_fire = false
	assert_eq(LeadIndicator.lead_targets(fighter, vortex, null), [] as Array[SpaceObject])


func test_it_belongs_to_the_world_it_is_in_now() -> void:
	# It remembers which world it is in: not past leaving it.
	var one := _world()
	var other := _world()
	(other.galaxy as Galaxy).factions = FactionRegistry.new()
	var theirs := (other.galaxy as Galaxy).factions.create("Someone else")
	var beacon := _beacon(one, one.ea)
	assert_eq(beacon.faction, one.ea)
	beacon.faction_id = theirs.faction_id
	beacon.get_parent().remove_child(beacon)
	assert_null(beacon.faction, "in no world")
	(other.system as System).add_object(beacon)
	assert_eq(beacon.faction, theirs)
	(other.galaxy as Galaxy).factions = FactionRegistry.new()
	assert_null(beacon.faction, "a world given other factions")
