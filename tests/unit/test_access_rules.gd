extends GutTest
## Who may take a ship (hangars slice 3, #46; owner 2026-12-21): a faction ship
## goes to its assigned pilot, or, unassigned, to anyone on its side of high
## enough rank; a private ship to its owner and whoever the owner allows.
## AccessRules is the one check: the launch, the picker, NPCs and later a
## captain's access (#35) all ask it.

var registry: FactionRegistry
var ea: Faction
var aircrew: Faction
var raiders: Faction
var _next_pilot := 100


func before_each() -> void:
	registry = FactionRegistry.new()
	ea = registry.create("Earth Alliance")
	ea.ranks = PackedStringArray(["Crewman", "Ensign", "Lieutenant", "Commander"])
	aircrew = registry.create("Aircrew", true, false, ea)
	raiders = registry.create("Raiders")


func _who(faction: Faction, rank := 0) -> Character:
	var c := Character.new()
	c.faction_registry = registry
	c.faction_id = faction.faction_id
	c.rank = rank
	_next_pilot += 1
	c.pilot_id = _next_pilot
	autofree(c)
	return c


func _faction_ship(faction: Faction) -> ShipOwnership:
	return ShipOwnership.for_faction(faction.faction_id)


func test_an_unassigned_faction_ship_goes_to_anyone_on_its_side_of_rank() -> void:
	var ship := _faction_ship(ea)
	assert_eq(AccessRules.refusal(_who(aircrew, 0), ship), "", "a child faction is its side; rank 0 needed")
	assert_eq(AccessRules.refusal(_who(raiders), ship), "not your side's")
	assert_eq(AccessRules.refusal(_who(aircrew, 1), ship, 2), "needs rank Lieutenant")
	assert_eq(AccessRules.refusal(_who(aircrew, 2), ship, 2), "")
	assert_eq(AccessRules.refusal(_who(ea, 3), ship, 2), "", "a higher rank may take it")


func test_an_assigned_faction_ship_goes_to_its_pilot_only() -> void:
	var pilot := _who(aircrew, 0)
	var ship := _faction_ship(ea)
	ship.assigned_pilot_id = pilot.pilot_id
	assert_eq(AccessRules.refusal(pilot, ship, 3), "", "its pilot, whatever the rank")
	assert_eq(AccessRules.refusal(_who(ea, 3), ship), "assigned to another pilot")


func test_a_faction_ship_allows_whom_it_lets_in() -> void:
	var guest := _who(aircrew, 0)
	var ship := _faction_ship(ea)
	ship.allowed = PackedInt64Array([guest.pilot_id])
	assert_eq(AccessRules.refusal(guest, ship, 3), "", "let in (a captain's choice, #35): no rank needed")
	assert_eq(AccessRules.refusal(_who(raiders), ship), "not your side's", "never someone of another side")


func test_a_private_ship_goes_to_its_owner_and_who_they_allow() -> void:
	var owner := _who(raiders)
	var friend := _who(ea)
	var ship := ShipOwnership.for_pilot(owner.pilot_id)
	ship.allowed = PackedInt64Array([friend.pilot_id])
	assert_eq(AccessRules.refusal(owner, ship, 3), "")
	assert_eq(AccessRules.refusal(friend, ship, 3), "", "allowed, any side or rank")
	assert_eq(AccessRules.refusal(_who(raiders, 3), ship), "not yours")


func test_nobody_takes_a_ship_without_a_character() -> void:
	assert_eq(AccessRules.refusal(null, _faction_ship(ea)), "nobody")


func test_ownership_resolves_from_a_faction_when_unset() -> void:
	var resolved := ShipOwnership.resolve(null, ea.faction_id)
	assert_eq(resolved.owner_faction_id, ea.faction_id)
	assert_eq(resolved.owner_pilot_id, 0)
	assert_false(resolved.is_private())
	var mine := ShipOwnership.for_pilot(7)
	assert_eq(ShipOwnership.resolve(mine, ea.faction_id), mine, "set: itself")


func test_a_child_faction_with_its_own_ladder_takes_a_ship_that_asks_for_no_rank() -> void:
	aircrew.ranks = PackedStringArray(["Flight Officer"])  # Not a rank name on EA's ladder.
	assert_eq(AccessRules.refusal(_who(aircrew, 0), _faction_ship(ea)), "", "rank 0: no bar")
