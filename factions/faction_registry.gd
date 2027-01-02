class_name FactionRegistry
extends RefCounted
## All factions in one game world, and the IDs that identify them.
##
## Galaxy owns one registry per world ([member Galaxy.factions]). Only the server
## creates or changes factions; clients get a copy through [method to_data] and
## [method from_data]. Because it is a plain object, a new game or a loaded save
## replaces the whole set at once, and each unit test can make its own.
##
## ID 0 means "no faction" and is never assigned, so an unset faction_id (which
## defaults to 0) can't silently put a ship or character into a real faction.

const NO_FACTION := 0

## id (int) -> Faction
var _factions := {}
var _next_id := 1
## Vector2i of two faction IDs, lower first (pair) -> the score they share. Hostility.score asks
## for those of the factions above too.
var _scores: Dictionary[Vector2i, int] = {}
## The pairs whose score never moves (lock), as keys. The scenario's on every boot: not saved, not sent.
var _locked: Dictionary[Vector2i, bool] = {}
## The pairs that stopped fighting somewhere, and the tick they did (FactionScores). Not saved, not sent.
var truces: Dictionary[Vector2i, int] = {}


## Creates a faction with the next free ID.
func create(faction_name: String, accept_players := false, accept_children := false,
		parent: Faction = null) -> Faction:
	var f := Faction.new()
	f.resource_name = faction_name
	f.accept_players = accept_players
	f.accept_children = accept_children
	f.parent_faction = parent
	f.active = true
	_add(f, _next_id)
	Log.log(["Faction created:", f.faction_id, faction_name], Log.MessageType.INFO)
	return f


## The faction with [param id], or null for [constant NO_FACTION] or an unknown ID.
func get_by_id(id: int) -> Faction:
	return _factions.get(id)


## The first faction named [param faction_name], or null.
func find_by_name(faction_name: String) -> Faction:
	for f: Faction in _factions.values():
		if f.resource_name == faction_name:
			return f
	return null


## Those named [param faction_name]: exactly so, or if none is, whatever their capitals.
func names_like(faction_name: String) -> Array[Faction]:
	var found: Array[Faction] = all().filter(func(f: Faction) -> bool: return f.resource_name == faction_name)
	if found.is_empty():
		found = all().filter(func(f: Faction) -> bool: return f.resource_name.to_lower() == faction_name.to_lower())
	return found


func has_id(id: int) -> bool:
	return _factions.has(id)


func size() -> int:
	return _factions.size()


## All factions, in ID order.
func all() -> Array[Faction]:
	var result: Array[Faction] = []
	var ids := _factions.keys()
	ids.sort()
	for id in ids:
		result.append(_factions[id])
	return result


## The key two factions share, whichever is named first.
static func pair(a: int, b: int) -> Vector2i:
	return Vector2i(mini(a, b), maxi(a, b))


## Sets the score [param a] and [param b] share, theirs and that of the factions below them
## without one of their own (Hostility). Only for building a world: during play,
## FactionScores.change_to, which asks about locks and tells the clients.
func set_score(a: Faction, b: Faction, score: int) -> void:
	if a and b and a != b:
		_scores[pair(a.faction_id, b.faction_id)] = score


## The score set for just these two, or null: none.
func own_score(a: int, b: int) -> Variant:
	return _scores.get(pair(a, b)) if a != b else null


## The pairs, in ID order, whose score (Hostility.score) would be another if [param a] and
## [param b] had [param score]: theirs, and those below them that have none of their own.
func moved_by(a: Faction, b: Faction, score: int) -> Array[Vector2i]:
	var before := _all_scores()
	var key := pair(a.faction_id, b.faction_id)
	var own: Variant = _scores.get(key)
	_scores[key] = score
	var after := _all_scores()
	if own == null:
		_scores.erase(key)
	else:
		_scores[key] = own
	var out: Array[Vector2i] = []
	for p: Vector2i in before:
		if before[p] != after[p]:
			out.append(p)
	return out


func _all_scores() -> Dictionary[Vector2i, int]:
	var out: Dictionary[Vector2i, int] = {}
	var sides := all()
	for i in sides.size():
		for j in range(i + 1, sides.size()):
			out[pair(sides[i].faction_id, sides[j].faction_id)] = Hostility.score(sides[i], sides[j])
	return out


## Forgets every score: all neutral.
func clear_scores() -> void:
	_scores.clear()


## The scores set, by pair, in ID order.
func scores() -> Dictionary[Vector2i, int]:
	var out: Dictionary[Vector2i, int] = {}
	var pairs := _scores.keys()
	pairs.sort()
	for p: Vector2i in pairs:
		out[p] = _scores[p]
	return out


## The score of [param a] and [param b], and of those below them, never moves (a scenario's
## locked_relations): the Raiders and the Earth Alliance.
func lock(a: Faction, b: Faction) -> void:
	if a and b and a != b:
		_locked[pair(a.faction_id, b.faction_id)] = true


## Whether the score of [param a] and [param b] is locked, by itself or for factions above them.
func is_locked(a: Faction, b: Faction) -> bool:
	var mine := a
	while mine:
		var theirs := b
		while theirs:
			if _locked.has(pair(mine.faction_id, theirs.faction_id)):
				return true
			theirs = theirs.parent_faction
		mine = mine.parent_faction
	return false


## Locks what [param other] (a scenario's own registry) has locked, by the factions' names.
func copy_locks(other: FactionRegistry) -> void:
	for p: Vector2i in other._locked:
		lock(find_by_name(other.get_by_id(p.x).resource_name), find_by_name(other.get_by_id(p.y).resource_name))


## Factions with no parent, in ID order.
func top_level() -> Array[Faction]:
	return all().filter(func(f: Faction) -> bool: return f.parent_faction == null)


## Direct children of [param parent], in ID order.
func children_of(parent: Faction) -> Array[Faction]:
	return all().filter(func(f: Faction) -> bool: return f.parent_faction == parent)


## Plain data describing every faction, safe to send over the network or save.
##
## Doctrine is left out: it is AI configuration that only the server uses.
## Server-only runtime lists (owned and detected ships) are left out too, and
## so is excluded_from_picture: which factions are covert is the server's to know.
func to_data() -> Dictionary:
	var list: Array[Dictionary] = []
	for f in all():
		list.append({
			"id": f.faction_id,
			"name": f.resource_name,
			"parent_id": f.parent_faction.faction_id if f.parent_faction else NO_FACTION,
			"accept_players": f.accept_players,
			"accept_children": f.accept_children,
			"active": f.active,
			"leader_id": f.leader_id,
			"leader_player_id": f.leader_player_id,
			"member_ids": f.member_ids.duplicate(),
			"relations": _relations_of(f.faction_id),
			"ranks": f.ranks.duplicate(),
			"rank_titles": f.rank_titles.duplicate(),
			"description": f.description,
			"military": f.military,
			"track": f.track,
			"first_steps": f.first_steps,
		})
	return {"next_id": _next_id, "factions": list}


## Builds a registry from [method to_data] output. IDs are kept as they were.
## Keys it doesn't know are skipped: an older record's "is_wing" (wing
## factions, replaced by carrier air groups in 2026-12) loads as a plain child
## faction.
static func from_data(data: Dictionary) -> FactionRegistry:
	var registry := FactionRegistry.new()
	var list: Array = data.get("factions", [])
	# Two passes, so a parent listed after its child still links up.
	for entry: Dictionary in list:
		var f := Faction.new()
		f.resource_name = entry.get("name", "")
		f.accept_players = entry.get("accept_players", false)
		f.accept_children = entry.get("accept_children", false)
		f.active = entry.get("active", true)
		f.leader_id = entry.get("leader_id", 0)
		f.leader_player_id = entry.get("leader_player_id", 0)
		f.member_ids.assign(entry.get("member_ids", []))
		f.ranks = PackedStringArray(entry.get("ranks", PackedStringArray()))
		f.rank_titles = PackedStringArray(entry.get("rank_titles", PackedStringArray()))
		f.description = entry.get("description", "")
		f.military = entry.get("military", false)
		f.track = entry.get("track", 0)
		f.first_steps = entry.get("first_steps", &"")
		registry._add(f, entry["id"])
	for entry: Dictionary in list:
		var parent_id: int = entry.get("parent_id", NO_FACTION)
		if parent_id != NO_FACTION:
			registry.get_by_id(entry["id"]).parent_faction = registry.get_by_id(parent_id)
	for entry: Dictionary in list:
		var relations: Dictionary = entry.get("relations", {})
		for other: int in relations:
			# Older records had one each way, and either was enough to fight: the worse one.
			var key := pair(entry["id"], other)
			if key.x != key.y:
				registry._scores[key] = mini(registry._scores.get(key, relations[other]), relations[other])
	# Never hand out an ID that is already taken, whatever next_id says.
	var highest := 0
	for id: int in registry._factions:
		highest = maxi(highest, id)
	registry._next_id = maxi(int(data.get("next_id", 1)), highest + 1)
	return registry


## Its scores by the other's ID, as records have them: each pair is with both of its factions.
func _relations_of(id: int) -> Dictionary:
	var out := {}
	var all_scores := scores()
	for p: Vector2i in all_scores:
		if id in [p.x, p.y]:
			out[p.y if p.x == id else p.x] = all_scores[p]
	return out


func _add(f: Faction, id: int) -> void:
	f.faction_id = id
	f.registry = weakref(self)
	_factions[id] = f
	_next_id = maxi(_next_id, id + 1)
