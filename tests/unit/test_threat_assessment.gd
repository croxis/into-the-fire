extends GutTest
## Arena hostility (a System.arena zone, as Ran in PvP): the wings under one parent fight each other,
## the parent is neutral to them. The threat to a ship is what its side saw
## hostile lately, fading over ThreatAssessment.MEMORY_SECONDS.

var galaxy: Galaxy
var system: System
var b5: Faction
var alpha: Faction
var beta: Faction
var narn: Faction


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	var ea := galaxy.factions.create("Earth Alliance")
	b5 = galaxy.factions.create("Babylon 5", false, false, false, ea)
	alpha = galaxy.factions.create("Alpha Wing", true, true, false, b5)
	beta = galaxy.factions.create("Beta Wing", true, true, false, b5)
	narn = galaxy.factions.create("Narn Regime")
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "arena"
	system.arena = true
	galaxy.zones.add_system(system)


func _ship(id: StringName, faction: Faction) -> Ship:
	var ship: Ship = Content.instantiate(id)
	ship.ship_id = galaxy.ids.next_ship()
	system.add_ship(ship)
	ship.faction_id = faction.faction_id
	return ship


func test_wings_under_one_parent_are_hostile_to_each_other_in_an_arena() -> void:
	assert_true(Hostility.hostile(alpha, beta, true))
	assert_true(Hostility.hostile(beta, alpha, true))


func test_no_hostility_outside_an_arena() -> void:
	assert_false(Hostility.hostile(alpha, beta, false))


func test_the_parent_is_neutral_to_its_wings() -> void:
	assert_false(Hostility.hostile(b5, alpha, true))
	assert_false(Hostility.hostile(alpha, b5, true))


func test_a_negative_standing_makes_both_sides_hostile() -> void:
	narn.relations[b5.top_faction.faction_id] = -5  # The Narn toward the Earth Alliance.
	assert_true(Hostility.hostile(narn, alpha, false), "toward a faction covers those below it")
	assert_true(Hostility.hostile(alpha, narn, false), "both ways: the attacked see a threat too")
	assert_true(Hostility.hostile(b5, narn, false))
	narn.relations[b5.top_faction.faction_id] = 0
	assert_false(Hostility.hostile(alpha, narn, false), "0 is neutral")


func test_babylon_5_sees_a_hostile_narn_ship_as_a_threat_and_intercepts_it() -> void:
	# Outside an arena, relations drive the commander: the Narn contact its side
	# detects is remembered, threatens, and draws an intercept from its wings.
	system.arena = false
	narn.relations[b5.top_faction.faction_id] = -10
	var station := _ship(&"b5:hyperion", b5)
	var cruiser := _ship(&"b5:hyperion", narn)
	cruiser.place(Transform3D(Basis(), Vector3(9000, 0, 0)))
	station.detected_ships.append(cruiser)
	ThreatAssessment.observe(station, 0.0)
	assert_almost_eq(ThreatAssessment.threat_to(station, 0.0), 1.0, 0.001)
	var board := ObjectiveBoard.new(galaxy.ids)
	var posted := CommanderIntercept.keep_intercepts_posted(board, 99, station, 2, 20000.0)
	assert_eq(posted.size(), 1)
	assert_eq(posted[0].params.contact_ship_id, cruiser.ship_id)


func test_relations_survive_the_copy_sent_to_clients() -> void:
	# Keys are faction IDs (ints); a copy that made them strings would make
	# every standing 0 on clients, and the HUD would show no enemies.
	narn.relations[b5.top_faction.faction_id] = -10
	var copy := FactionRegistry.from_data(galaxy.factions.to_data())
	var their_alpha := copy.find_by_name("Alpha Wing")
	var their_narn := copy.find_by_name("Narn Regime")
	assert_true(Hostility.hostile(their_alpha, their_narn, false))
	assert_eq(ContactBrackets.side_of(_ship_of(their_narn), their_alpha), ContactBrackets.Side.HOSTILE,
			"the HUD marks it hostile")


## A ship of [param faction] from another registry (a client's copy).
func _ship_of(faction: Faction) -> Ship:
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	autofree(ship)
	ship.faction_registry = faction.registry.get_ref()
	ship.faction_id = faction.faction_id
	return ship


func test_the_most_specific_standing_wins_and_wings_inherit() -> void:
	var ea := b5.top_faction
	ea.relations[narn.faction_id] = -5
	b5.relations[narn.faction_id] = 2  # Babylon 5 keeps talking to them.
	assert_true(Hostility.hostile(ea, narn, false))
	assert_false(Hostility.hostile(b5, narn, false), "its own entry beats its parent's")
	assert_false(Hostility.hostile(alpha, narn, false), "its wings inherit Babylon 5's")
	assert_eq(Hostility.standing(alpha, narn), 2)


func test_nothing_is_hostile_to_itself_or_to_no_faction() -> void:
	assert_false(Hostility.hostile(alpha, alpha, true))
	assert_false(Hostility.hostile(alpha, null, true))


func test_a_hostile_contact_seen_is_remembered_and_threatens() -> void:
	# A wing's commander: its side is hostile to the other wing, so it has a threat.
	var commander := _ship(&"b5:aurora_starfury", alpha)
	var enemy := _ship(&"b5:aurora_starfury", beta)
	commander.detected_ships.append(enemy)
	ThreatAssessment.observe(commander, 10.0)
	assert_true(alpha.contact_memory.has(enemy.ship_id), "remembered")
	assert_almost_eq(ThreatAssessment.threat_to(commander, 10.0), 1.0, 0.001, "fresh: full weight")
	assert_almost_eq(ThreatAssessment.threat_to(commander, 40.0),
			1.0 - 30.0 / ThreatAssessment.MEMORY_SECONDS, 0.001, "fades as it ages")


func test_a_contact_is_forgotten_after_its_memory_runs_out() -> void:
	var commander := _ship(&"b5:aurora_starfury", alpha)
	commander.detected_ships.append(_ship(&"b5:aurora_starfury", beta))
	ThreatAssessment.observe(commander, 0.0)
	var later := ThreatAssessment.MEMORY_SECONDS + 1.0
	commander.detected_ships.clear()  # Out of sight now: only the memory is left.
	ThreatAssessment.observe(commander, later)
	assert_eq(alpha.contact_memory.size(), 0, "dropped from the memory")
	assert_eq(ThreatAssessment.threat_to(commander, later), 0.0)


func test_friends_and_neutrals_are_not_threats() -> void:
	var commander := _ship(&"b5:aurora_starfury", alpha)
	commander.detected_ships.append(_ship(&"b5:hyperion", b5))  # Its own side's ship.
	commander.detected_ships.append(_ship(&"b5:aurora_starfury", narn))  # Neutral here: no relations yet.
	ThreatAssessment.observe(commander, 0.0)
	assert_eq(alpha.contact_memory.size(), 0, "nothing hostile to the side was seen")
	assert_eq(ThreatAssessment.threat_to(commander, 0.0), 0.0)


func test_two_wings_of_one_side_keep_their_own_memories() -> void:
	# They share one sensor picture, but each is the other's enemy: what Alpha
	# remembers as a threat is Beta's own ship, never a threat to Beta.
	var alpha_lead := _ship(&"b5:aurora_starfury", alpha)
	var beta_lead := _ship(&"b5:aurora_starfury", beta)
	alpha_lead.detected_ships.append(beta_lead)
	beta_lead.detected_ships.append(alpha_lead)
	ThreatAssessment.observe(alpha_lead, 0.0)
	ThreatAssessment.observe(beta_lead, 0.0)
	assert_eq(alpha.contact_memory.keys(), [beta_lead.ship_id])
	assert_eq(beta.contact_memory.keys(), [alpha_lead.ship_id])
	assert_almost_eq(ThreatAssessment.threat_to(beta_lead, 0.0), 1.0, 0.001, "one enemy each, not two")


func test_a_destroyed_contact_is_forgotten_at_once() -> void:
	var commander := _ship(&"b5:aurora_starfury", alpha)
	var enemy := _ship(&"b5:aurora_starfury", beta)
	commander.detected_ships.append(enemy)
	ThreatAssessment.observe(commander, 0.0)
	var id := enemy.ship_id
	enemy.free()  # Freed before the next sensor scan: still in detected_ships.
	ThreatAssessment.observe(commander, 1.0)
	assert_false(alpha.contact_memory.has(id), "no intercept on a wreck")
	assert_eq(ThreatAssessment.threat_to(commander, 1.0), 0.0)
