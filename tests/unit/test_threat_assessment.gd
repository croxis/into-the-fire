extends GutTest
## Faction hostility by shared scores (Hostility), and the threat to a ship:
## what its side saw hostile lately, fading over ThreatAssessment.MEMORY_SECONDS.
## The arena rule between wings is by pilot: test_hostility.gd.

var galaxy: Galaxy
var system: System
var b5: Faction
var aircrew: Faction
var narn: Faction


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	var ea := galaxy.factions.create("Earth Alliance")
	b5 = galaxy.factions.create("Babylon 5", false, false, ea)
	aircrew = galaxy.factions.create("Aircrew", true, false, b5)
	narn = galaxy.factions.create("Narn Regime")
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)


func _ship(id: StringName, faction: Faction) -> Ship:
	var ship: Ship = Content.instantiate(id)
	ship.ship_id = galaxy.ids.next_ship()
	system.add_ship(ship)
	ship.faction_id = faction.faction_id
	return ship


func test_a_low_score_makes_both_sides_hostile() -> void:
	galaxy.factions.set_score(narn, b5.top_faction, -30)  # The Narn toward the Earth Alliance.
	assert_true(Hostility.at_war(narn, aircrew), "toward a faction covers those below it")
	assert_true(Hostility.at_war(aircrew, narn), "one score, both ways")
	assert_true(Hostility.at_war(b5, narn))
	galaxy.factions.set_score(narn, b5.top_faction, 0)
	assert_false(Hostility.hostile(aircrew, narn, null), "0 is neutral")


func test_babylon_5_sees_a_hostile_narn_ship_as_a_threat_and_intercepts_it() -> void:
	# Relations drive the commander: the Narn contact its side detects is
	# remembered, threatens, and draws an intercept from its air group.
	galaxy.factions.set_score(narn, b5.top_faction, -30)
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


func test_scores_survive_the_copy_sent_to_clients() -> void:
	# Keys are faction IDs (ints); a copy that made them strings would make
	# every standing 0 on clients, and the HUD would show no enemies.
	galaxy.factions.set_score(narn, b5.top_faction, -30)
	var copy := FactionRegistry.from_data(galaxy.factions.to_data())
	var their_aircrew := copy.find_by_name("Aircrew")
	var their_narn := copy.find_by_name("Narn Regime")
	assert_true(Hostility.at_war(their_aircrew, their_narn))
	assert_eq(ContactBrackets.side_of(_ship_of(their_narn), their_aircrew), ContactBrackets.Side.HOSTILE,
			"the HUD marks it hostile")


## A ship of [param faction] from another registry (a client's copy).
func _ship_of(faction: Faction) -> Ship:
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	autofree(ship)
	ship.faction_registry = faction.registry.get_ref()
	ship.faction_id = faction.faction_id
	return ship


func test_the_most_specific_score_wins_and_children_inherit() -> void:
	var ea := b5.top_faction
	galaxy.factions.set_score(ea, narn, -30)
	galaxy.factions.set_score(b5, narn, 2)  # Babylon 5 keeps talking to them.
	assert_true(Hostility.at_war(ea, narn))
	assert_false(Hostility.hostile(b5, narn, null), "its own entry beats its parent's")
	assert_false(Hostility.hostile(aircrew, narn, null), "its children inherit Babylon 5's")
	assert_eq(Hostility.score(aircrew, narn), 2)


func test_nothing_is_hostile_to_itself_or_to_no_faction() -> void:
	galaxy.factions.set_score(narn, narn, -30)  # Even a nonsense score with itself.
	assert_false(Hostility.hostile(narn, narn, null))
	assert_false(Hostility.hostile(narn, null, null))


func test_a_hostile_contact_seen_is_remembered_and_threatens() -> void:
	galaxy.factions.set_score(narn, b5.top_faction, -30)
	var commander := _ship(&"b5:hyperion", b5)
	var enemy := _ship(&"b5:aurora_starfury", narn)
	commander.detected_ships.append(enemy)
	ThreatAssessment.observe(commander, 10.0)
	assert_true(b5.contact_memory.has(enemy.ship_id), "remembered")
	assert_almost_eq(ThreatAssessment.threat_to(commander, 10.0), 1.0, 0.001, "fresh: full weight")
	assert_almost_eq(ThreatAssessment.threat_to(commander, 40.0),
			1.0 - 30.0 / ThreatAssessment.MEMORY_SECONDS, 0.001, "fades as it ages")


func test_a_contact_is_forgotten_after_its_memory_runs_out() -> void:
	galaxy.factions.set_score(narn, b5.top_faction, -30)
	var commander := _ship(&"b5:hyperion", b5)
	commander.detected_ships.append(_ship(&"b5:aurora_starfury", narn))
	ThreatAssessment.observe(commander, 0.0)
	var later := ThreatAssessment.MEMORY_SECONDS + 1.0
	commander.detected_ships.clear()  # Out of sight now: only the memory is left.
	ThreatAssessment.observe(commander, later)
	assert_eq(b5.contact_memory.size(), 0, "dropped from the memory")
	assert_eq(ThreatAssessment.threat_to(commander, later), 0.0)


func test_friends_and_neutrals_are_not_threats() -> void:
	var commander := _ship(&"b5:hyperion", b5)
	commander.detected_ships.append(_ship(&"b5:aurora_starfury", aircrew))  # Its own side's ship.
	commander.detected_ships.append(_ship(&"b5:aurora_starfury", narn))  # Neutral here: no score yet.
	ThreatAssessment.observe(commander, 0.0)
	assert_eq(b5.contact_memory.size(), 0, "nothing hostile to the side was seen")
	assert_eq(ThreatAssessment.threat_to(commander, 0.0), 0.0)


func test_factions_of_one_side_keep_their_own_memories() -> void:
	# They share one sensor picture, but scores can differ within a side:
	# Babylon 5 is at war with the Narn, Earthforce is not.
	var earthforce := galaxy.factions.create("Earthforce", true, false, b5.top_faction)
	galaxy.factions.set_score(narn, b5, -30)
	var station := _ship(&"b5:hyperion", b5)
	var cruiser := _ship(&"b5:hyperion", earthforce)
	var narn_ship := _ship(&"b5:aurora_starfury", narn)
	station.detected_ships.append(narn_ship)
	ThreatAssessment.observe(station, 0.0)
	ThreatAssessment.observe(cruiser, 0.0)
	assert_eq(b5.contact_memory.keys(), [narn_ship.ship_id])
	assert_eq(earthforce.contact_memory.size(), 0, "no war of Earthforce's")
	assert_eq(ThreatAssessment.threat_to(cruiser, 0.0), 0.0)


func test_in_an_arena_rival_wings_are_no_threat_to_their_carrier() -> void:
	# The commander is the carrier's staff, in no wing: neutral to all its
	# wings (Hostility), however they fight each other.
	system.arena = true
	var carrier := _ship(&"b5:hyperion", b5)
	for wing in ["Alpha Wing", "Zeta Wing"]:
		var fighter := _ship(&"b5:aurora_starfury", b5)
		var pilot := fighter.spawn_crew(Character.pilot_data("P", b5.faction_id, 0, galaxy.ids.next_pilot()))
		pilot.wing_carrier_id = carrier.ship_id
		pilot.wing = wing
		carrier.detected_ships.append(fighter)
	ThreatAssessment.observe(carrier, 0.0)
	assert_eq(b5.contact_memory.size(), 0)
	assert_eq(ThreatAssessment.threat_to(carrier, 0.0), 0.0)


func test_a_destroyed_contact_is_forgotten_at_once() -> void:
	galaxy.factions.set_score(narn, b5.top_faction, -30)
	var commander := _ship(&"b5:hyperion", b5)
	var enemy := _ship(&"b5:aurora_starfury", narn)
	commander.detected_ships.append(enemy)
	ThreatAssessment.observe(commander, 0.0)
	var id := enemy.ship_id
	enemy.free()  # Freed before the next sensor scan: still in detected_ships.
	ThreatAssessment.observe(commander, 1.0)
	assert_false(b5.contact_memory.has(id), "no intercept on a wreck")
	assert_eq(ThreatAssessment.threat_to(commander, 1.0), 0.0)


## The score as the rule says it: of every pair of these two or those above them that has one,
## the fewest steps up in all; of two as near, the lower.
func _plain_score(registry: FactionRegistry, a: Faction, b: Faction) -> int:
	var found := []
	var up_a := 0
	for x in _line(a):
		var up_b := 0
		for y in _line(b):
			var own: Variant = registry.own_score(x.faction_id, y.faction_id)
			if own != null:
				found.append([up_a + up_b, own])
			up_b += 1
		up_a += 1
	found.sort()
	return found[0][1] if found and a != b else 0


func _line(f: Faction) -> Array[Faction]:
	var out: Array[Faction] = []
	while f:
		out.append(f)
		f = f.parent_faction
	return out


func test_scores_follow_the_rule_in_any_tree() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261227
	var wrong := 0
	var set_ones := 0
	for world in 20:
		var registry := FactionRegistry.new()
		var all: Array[Faction] = []
		for i in 12:
			var parent: Faction = all[rng.randi_range(0, i - 1)] if i > 3 else null
			all.append(registry.create("F%d" % i, true, false, parent))
		for i in 16:
			registry.set_score(all[rng.randi_range(0, 11)], all[rng.randi_range(0, 11)], rng.randi_range(-5, 5))
		for a in all:
			for b in all:
				var want := _plain_score(registry, a, b)
				set_ones += int(want != 0)
				wrong += int(Hostility.score(a, b) != want)
	assert_eq(wrong, 0)
	assert_gt(set_ones, 300, "enough scores to tell")


## Counts how often it is asked for a faction.
class CountedRegistry extends FactionRegistry:
	var asked := 0

	func get_by_id(id: int) -> Faction:
		asked += 1
		return super(id)


func test_a_hostile_many_ships_see_is_looked_at_once() -> void:
	# Each of a side's ships has its own list of what it sees: with 25 seeing 12 Raiders
	# a look round took 3 ms on the dev PC, 0.35 once each was taken once (2026-12-27).
	galaxy.factions.set_score(narn, b5.top_faction, -30)
	var enemy := _ship(&"b5:aurora_starfury", narn)
	var counted := CountedRegistry.new()
	for i in narn.faction_id - 1:
		counted.create("Other %d" % i)  # Scores go by ID: the copy has the same one.
	var copy := counted.create("Narn Regime")
	galaxy.factions.set_score(copy, b5.top_faction, -30)
	enemy.faction_registry = counted
	enemy.faction_id = copy.faction_id
	var commander := _ship(&"b5:hyperion", b5)
	commander.detected_ships.append(enemy)
	counted.asked = 0
	ThreatAssessment.observe(commander, 1.0)
	var alone := counted.asked
	assert_gt(alone, 0)
	for i in 5:
		_ship(&"b5:aurora_starfury", b5).detected_ships.append(enemy)
	counted.asked = 0
	ThreatAssessment.observe(commander, 2.0)
	assert_eq(counted.asked, alone)
	assert_eq(b5.contact_memory[enemy.ship_id]["seen"], 2.0, "and remembered")
