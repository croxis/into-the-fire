class_name AccessRules
extends RefCounted
## Who may take something someone owns (hangars slice 3, #46; owner
## 2026-12-21). The one place the rules live: a launch, the ready room's ship
## picker and NPC pilots ask it, and a captain's access (economy slice 7, #35)
## builds on it by filling ShipOwnership.assigned_pilot_id and allowed.
##
## - A private ship (ShipOwnership.is_private): its owner (a player in any
##   life, ShipOwnership.owned_by), and those they allow (my proposal, shown
##   to the owner with the question, not objected to).
## - A faction ship: only characters of its side (the same top-level faction,
##   as consoles: Console.refusal). Assigned: its pilot only, whatever their
##   rank. Unassigned: those it allows, or anyone of at least the rank asked
##   for, on the owning faction's ladder (Console.rank_on). A trading company's
##   (Faction.is_company): its own members only, or its side would borrow them all.
##   A player in a military (Faction.military; owner, 2026-12-27) takes only the
##   one assigned to them (AssignedFighter); from its any_craft_rank up (owner,
##   2026-12-30: Ensign) also an unassigned one, but none a pilot is about to
##   launch in (LaunchReserve). Asked at each launch and trade, so a demotion
##   counts from the next one; nobody is taken out of a craft in flight.
##
## What rank a ship asks for is the caller's (ShipLaunch.min_rank_for: a ship
## type's min_pilot_rank, unconfirmed), so changing that rule changes nothing here.


## Why [param who] may not take what [param ownership] describes, needing
## rank [param min_rank] when that matters, or "" when they may. Server.
## [param is_reserved]: func() -> bool, whether it is kept for a pilot about to launch;
## called only where that matters.
static func refusal(who: Character, ownership: ShipOwnership, min_rank := 0,
		is_reserved := Callable()) -> String:
	if who == null or who.is_queued_for_deletion():
		return "nobody"
	if ownership.is_private():
		if ownership.owned_by(who) or ownership.allows(who):
			return ""
		return "not yours"
	var registry := who.factions
	var owner := registry.get_by_id(ownership.owner_faction_id) if registry else null
	if owner:
		var mine := who.faction
		if mine == null or mine.top_faction != owner.top_faction:
			# The words a private ship of their own side answers with: anything else
			# would tell a pilot that a ship under a cover isn't theirs (Transponder).
			return "not yours"
		if owner.is_company() and mine != owner and not ownership.allows(who):
			return "%s's" % owner.resource_name
	if ownership.assigned_pilot_id != 0:
		return "" if who.pilot_id == ownership.assigned_pilot_id else "assigned to another pilot"
	if ownership.allows(who):
		return ""
	if who.is_player() and who.faction and who.faction.military:
		if not who.faction.takes_any_craft(who.rank):
			return "not assigned to you"
		if is_reserved.is_valid() and is_reserved.call():
			return "reserved for a pilot about to launch"
	if min_rank <= 0:
		return ""  # Any rank: a rank name off the owner's ladder (rank_on -1) is no bar.
	var ladder := owner.get_ranks() if owner else PackedStringArray()
	if Console.rank_on(who, ladder) < min_rank:
		var named := owner if owner else who.faction
		var needed := named.rank_name(min_rank) if named else ""
		return "needs rank %s" % (needed if needed else str(min_rank))
	return ""
