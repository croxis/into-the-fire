class_name FactionLeaders
extends RefCounted
## Server: players who lead a faction (#102; owner, 2026-12-28). documentation/faction_leaders.md.
##
## - The host appoints them (LeaderCommands, DiscordAdmin); no RPC does, so a joined player
##   can't appoint anyone.
## - Kept by player ID (Faction.leader_player_id), so it survives death, logging out and saves.
##   They stand in for the scenario's NPC leader, if there is one.
## - A leader who starts in another faction leaves the post (joined): to the NPC leader if alive,
##   else the highest-ranked player online there (a tie: the longest service), else the first
##   of its players to log in.
## - A leader sets the faction's trade terms (set_terms), and members online are told.

## The most a leader may take of their members' profit, in percent, and the most of the
## faction's money they may let each member tie up in cargo (owner, 2026-12-28).
const MAX_SHARE := 50
const MAX_CARGO_LIMIT := 50_000


## The host makes player [param player_name], online or not, leader of [param faction_name].
## Without a player: who leads it. Returns what to tell the host. Names may differ in case,
## unless that leaves several.
static func appoint(galaxy: Galaxy, faction_name: String, player_name := "") -> String:
	if not galaxy.has_world():  # Or one half built, where nobody is aboard yet.
		return "No world is running."
	var found := galaxy.factions.all().filter(func(f: Faction) -> bool: return f.resource_name == faction_name)
	if found.is_empty():
		found = galaxy.factions.all().filter(func(f: Faction) -> bool:
			return f.resource_name.to_lower() == faction_name.to_lower())
	if found.is_empty():
		return "No faction called \"%s\"." % faction_name
	if found.size() > 1:
		return "\"%s\" matches several factions." % faction_name
	var faction: Faction = found[0]
	var title := faction.resource_name
	if player_name.is_empty():
		return _who_leads(galaxy, faction)
	if not faction.accept_players:
		return "%s takes no players." % title
	var names := galaxy.state.players.names_like(player_name)
	if names.is_empty():
		return "No player called \"%s\" has joined this world." % player_name
	if names.size() > 1:
		return "\"%s\" matches several players: %s. Type the name exactly." % [player_name, ", ".join(names)]
	var player_id: int = galaxy.state.players.record(names[0]).player_id
	var character := galaxy.zones.player_character(player_id)
	if character and character.faction_id != faction.faction_id:
		return "%s is in %s, not %s." % [character.titled_name(),
				character.faction.resource_name if character.faction else "no faction", title]
	var before := leader_name(galaxy, faction)
	var who := character.titled_name() if character else names[0]
	var text := "%s now leads %s" % [who, title]
	if faction.leader_player_id == player_id:
		return "%s already leads %s." % [who, title]
	_make_leader(galaxy, faction, player_id)
	_leave_others(galaxy, player_id, faction)
	text += (", in place of %s." % before) if before else "."
	if character == null:
		text += " They have no character now, so it counts once they start there."
	return text


## Player character [param c] entered the world, or its player logged back in: they lead no
## other faction any more, and take the post here if it waits for somebody.
static func joined(galaxy: Galaxy, c: Character) -> void:
	_leave_others(galaxy, c.get_player_id(), c.faction)
	if c.faction and c.faction.leader_player_id == Faction.SUCCESSOR_WANTED:
		_succeed(galaxy, c.faction)


## [param by] sets their faction's share of its players' profit (percent) and the credits of
## its money each may have in cargo, kept within the ranges above. Why not, or "".
static func set_terms(galaxy: Galaxy, by: Character, share: int, cargo_limit: int) -> String:
	if by == null or by.faction == null or not by.faction.led_by(by):
		return "not a faction's leader"
	var economy := galaxy.state.economy
	var before := economy.trade_terms(by.faction)
	economy.set_trade_terms(by.faction, clampi(share, 0, MAX_SHARE), before.cut,
			clampi(cargo_limit, 0, MAX_CARGO_LIMIT))
	var text := change_text(by.faction, before, economy.trade_terms(by.faction))
	if text:
		Log.log([by.name, " sets terms: ", text], Log.MessageType.INFO)
		_tell_members(galaxy, by.faction, text)
	return ""


## What members of [param faction] are told when its terms go from [param before] to
## [param after]; "" when nothing changed.
static func change_text(faction: Faction, before: Dictionary, after: Dictionary) -> String:
	var lines := PackedStringArray()
	if after.share != before.share:
		lines.append("%s now takes %d%% of your trading profit." % [faction.resource_name, after.share])
	if after.cargo_limit != before.cargo_limit:
		var whose := "its" if not lines.is_empty() else faction.resource_name + "'s"
		if after.cargo_limit == 0:
			lines.append("Only its leader may buy cargo with %s money now." % whose)
		else:
			lines.append("You may now have %d credits of %s money in cargo." % [after.cargo_limit, whose])
	return " ".join(lines)


## The characters of [param faction]'s players who are connected now.
static func members_online(galaxy: Galaxy, faction: Faction) -> Array[Character]:
	return galaxy.zones.characters().filter(func(c: Character) -> bool:
		return c.is_player() and c.player_connected and c.faction_id == faction.faction_id \
				and not c.is_queued_for_deletion())


## Who leads [param faction]: a player's name, an NPC's with "(NPC)", or "".
static func leader_name(galaxy: Galaxy, faction: Faction) -> String:
	if faction.leader_player_id > 0:
		var leader := galaxy.zones.player_character(faction.leader_player_id)
		if leader:
			return leader.titled_name()
		return String(galaxy.state.players.login_of(faction.leader_player_id).get("name", "a player"))
	var npc := _npc_leader(galaxy, faction)
	return "%s (NPC)" % npc.titled_name() if npc else ""


static func _who_leads(galaxy: Galaxy, faction: Faction) -> String:
	var who := leader_name(galaxy, faction)
	if who:
		return "%s leads %s." % [who, faction.resource_name]
	var text := "Nobody leads %s." % faction.resource_name
	if faction.leader_player_id == Faction.SUCCESSOR_WANTED:
		text += " The first of its players to log in will."
	return text


static func _npc_leader(galaxy: Galaxy, faction: Faction) -> Character:
	return galaxy.zones.character_by_pilot_id(faction.leader_id) if faction.leader_id != 0 else null


static func _make_leader(galaxy: Galaxy, faction: Faction, player_id: int) -> void:
	faction.leader_player_id = player_id
	var text := "%s now leads %s." % [leader_name(galaxy, faction), faction.resource_name]
	Log.log([text], Log.MessageType.INFO)
	_tell_members(galaxy, faction, text)


## Player [param player_id] leads no faction but [param theirs].
static func _leave_others(galaxy: Galaxy, player_id: int, theirs: Faction) -> void:
	for f in galaxy.factions.all():
		if f != theirs and f.leader_player_id == player_id:
			_succeed(galaxy, f)


## Fills [param faction]'s empty post, or leaves it waiting.
static func _succeed(galaxy: Galaxy, faction: Faction) -> void:
	if _npc_leader(galaxy, faction):
		faction.leader_player_id = 0
		return
	faction.leader_player_id = Faction.SUCCESSOR_WANTED
	var economy := galaxy.state.economy
	var best: Character = null
	for c in members_online(galaxy, faction):
		if best == null or c.rank > best.rank \
				or (c.rank == best.rank and economy.service_of(c) > economy.service_of(best)):
			best = c
	if best:
		_make_leader(galaxy, faction, best.get_player_id())


static func _tell_members(galaxy: Galaxy, faction: Faction, text: String) -> void:
	for c in members_online(galaxy, faction):
		SidePay.tell(galaxy, c.get_player_id(), text)
