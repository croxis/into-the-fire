class_name ScenarioFaction
extends Resource
## One faction in a Scenario.

@export var name := ""
## The parent faction's name, or empty for a top-level faction.
@export var parent := ""
@export var accept_players := false
## What a player does in it, a sentence or two, shown as they pick a faction to join
## (Faction.description). Write one for every faction that accepts players.
@export_multiline var description := ""
## A military: each player is assigned a fighter at their base, and flies only that and
## their own ships (Faction.military, AssignedFighter). Not passed on to its child factions.
@export var military := false
## The rank players join at, by name in its ladder; empty: the lowest.
@export var starting_rank := ""
## The rank its players are promoted to after a patrol with `promotion_waypoints` reached,
## once they dock (PatrolShifts), from their ladder; empty: none. It also gets this faction's
## bases a hyperspace patrol for players of that rank and up (HyperspacePatrol).
@export var promotion_rank := ""
@export var promotion_waypoints := 3
## Its place among the starts a new player is shown first on the join screen, from 1 (Faction.track);
## 0: with the other factions. A scenario where none has one shows them all alike.
@export var track := 0
## The checklist a new player of it gets on their first flight: patrol, trade or raid
## (Faction.first_steps, FirstSteps.LISTS); empty: none.
@export var first_steps := &""
## Other sides' stations (their ship_name) its players may start at too, and come back to when
## they lose their ship nearby (Faction.start_ids). Not its NPCs, and nothing else of its moves there.
@export var starts_at := PackedStringArray()
@export var accept_children := false
## AI settings for the faction. Copied into the world, so play never changes
## the scenario resource.
@export var doctrine: FactionDoctrine
## Kept out of its top-level faction's shared picture (see Faction).
@export var excluded_from_picture := false
## Its rank ladder, lowest first (Faction.ranks). Empty: its parent's.
@export var ranks := PackedStringArray()
## The short form of each of its `ranks`, in the same order, put in front of names
## ("Lt": Faction.rank_titles). Empty: its members are shown by name only.
@export var rank_titles := PackedStringArray()
## Its standing toward other factions, by their names here: -10..10, below 0
## hostile (Hostility). Covers the factions below each; its own child factions
## inherit it.
@export var relations: Dictionary[String, int] = {}
## Credits its treasury has in a new world.
@export var starting_money := 0
## Who may spend its treasury (Economy.set_spending_rules): members of this rank
## and up, by place in its ladder from 0. -1: only its leader.
@export var spend_min_rank := -1
## The most each of them may spend in a period, and the most at once.
@export var spend_allowance := 0
@export var spend_approval_over := 0
## Percent of the profit it takes when its players trade with their own money, and gives a
## player who sells its cargo (Economy.set_trade_terms, #97).
@export_range(0, 100) var profit_share := Economy.PROFIT_SHARE
@export_range(0, 100) var seller_cut := Economy.SELLER_CUT
## Credits of its money a member may have tied up in cargo. 0: only its leader buys cargo with it.
@export var cargo_limit := 0
## A trading company (CompanyTrade): the station (its ship_name) it is based at, which may be
## another faction's. Its players start there. Empty: no company.
@export var based_at := ""
## With based_at: its own ships there in a new world, by content ID: count. Its NPCs (crew of that
## station of this faction, in no wing) trade with them. Never more than these: a lost one is
## bought again from its treasury.
@export var fleet: Dictionary[StringName, int] = {}
