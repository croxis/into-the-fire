extends GutTest
## Arena hostility (test_system): the wings under one parent fight each other,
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
