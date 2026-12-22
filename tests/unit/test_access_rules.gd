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


## A player's character: player [param player_id], a pilot ID of its own (a
## new one for each life).
func _player(faction: Faction, player_id: int) -> Character:
	var c := _who(faction)
	c._player_pilot_id = player_id
	return c


func test_a_players_private_ship_stays_theirs_after_they_respawn() -> void:
	# Owner 2026-12-22: a player who dies and respawns keeps the ships they own
	# (a destroyed ship is gone; one in a hangar is still theirs).
	var first_life := _player(raiders, 7)
	var ship := ShipOwnership.for_owner(first_life)
	assert_eq(ship.owner_player_id, 7, "owned by the player")
	assert_eq(ship.owner_pilot_id, 0, "not by one life of theirs")
	assert_true(ship.is_private())
	var next_life := _player(raiders, 7)
	assert_eq(AccessRules.refusal(next_life, ship, 3), "", "theirs in their next life")
	assert_true(ship.owned_by(next_life))
	assert_eq(AccessRules.refusal(_player(raiders, 8), ship), "not yours", "another player's")
	var npc := _who(raiders)
	npc.pilot_id = 7  # A pilot ID equal to the player ID: still not theirs.
	assert_eq(AccessRules.refusal(npc, ship), "not yours")


func test_an_npc_owner_is_its_character() -> void:
	var npc := _who(raiders)
	var ship := ShipOwnership.for_owner(npc)
	assert_eq(ship.owner_pilot_id, npc.pilot_id)
	assert_eq(ship.owner_player_id, 0)
	assert_eq(AccessRules.refusal(npc, ship), "")


func test_a_player_let_fly_a_ship_is_let_in_every_life() -> void:
	var owner := _player(raiders, 7)
	var ship := ShipOwnership.for_owner(owner)
	ship.allow(_player(ea, 9))
	assert_eq(Array(ship.allowed_players), [9])
	assert_eq(AccessRules.refusal(_player(ea, 9), ship, 3), "", "the friend's next life too")
	var faction_ship := _faction_ship(ea)
	faction_ship.allow(_player(aircrew, 9))
	assert_eq(AccessRules.refusal(_player(aircrew, 9), faction_ship, 3), "", "on a faction ship too")
