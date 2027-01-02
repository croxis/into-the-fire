class_name FactionScores
extends RefCounted
## Changes the score of a pair of factions during play (story events 3, #122): change_to is the one
## way to, for the host's command (ScoreCommands), events, kills and trade alike. Scores before
## play (scenarios, saves) are set on the registry itself (FactionRegistry.set_score).
##
## It stays where it is left: nothing here pulls it back (owner, 2026-12-30). Locked pairs never
## move (FactionRegistry.lock). Every client is told at once (WorldReplicator.send_score), and
## Galaxy.happenings announces it on the server. Saved with the factions, by the next autosave.
##
## Who fights whom is asked anew all the time (Hostility), so that follows by itself. Only
## fighting back (DamageLog) remembers: in a dogfight each hit gives the other side a minute more, so
## it would outlast any peace. So a score that rises past a step of war is a truce (is_forgiven).

const LIMIT := ScenarioLoader.SCORE_LIMIT
## Shots fired up to this long after a truce start no fight where they hit (3 s): NPCs look whom
## they fight twice a second, and a player has to hear of it.
const TRUCE_TICKS := 180
const NEVER := -0x7fffffff


## Server: [param a] and [param b] share [param score] from now on, kept within LIMIT. For a
## change by some points: Hostility.score(a, b) + points. Returns why not, or "".
## Announced only if their score differs from before: not when it gives them as their
## own the one they had from factions above them.
static func change_to(galaxy: Galaxy, a: Faction, b: Faction, score: int) -> String:
	if not galaxy.multiplayer.is_server():
		return "only the server changes scores"
	score = clampi(score, -LIMIT, LIMIT)
	var why := refusal(galaxy.factions, a, b, score)
	if why:
		return why
	if galaxy.factions.own_score(a.faction_id, b.faction_id) == score:
		return ""
	var before := Hostility.score(a, b)
	var claims := _claims(galaxy)
	apply(galaxy, a, b, score)
	_release_claims(galaxy, claims)
	galaxy.replicator.send_score(a, b, score)
	if before != score:
		var key := FactionRegistry.pair(a.faction_id, b.faction_id)
		Log.log(["The score of ", a.resource_name, " and ", b.resource_name, " goes from ", before, " to ", score],
				Log.MessageType.INFO)
		galaxy.happenings.standing_changed.emit(key.x, key.y, before, score)
	return ""


## Why the score of [param a] and [param b] may not become [param score], or "".
static func refusal(registry: FactionRegistry, a: Faction, b: Faction, score: int) -> String:
	if a == null or b == null:
		return "no such faction"
	if are_one_side(a, b):
		return "%s and %s are one side: one is the other, or above it" % [a.resource_name, b.resource_name]
	if registry.is_locked(a, b):
		return "the score of %s and %s is locked" % [a.resource_name, b.resource_name]
	# A locked pair takes its score from others when it has none of its own.
	for p in registry.moved_by(a, b, score):
		var one := registry.get_by_id(p.x)
		var other := registry.get_by_id(p.y)
		if registry.is_locked(one, other):
			return "it would move the score of %s and %s, which is locked" % [one.resource_name, other.resource_name]
	return ""


## Whether they share no score, being the same or one above the other.
static func are_one_side(a: Faction, b: Faction) -> bool:
	return a == b or a.is_a_parent(b) or b.is_a_parent(a)


## Server and clients: sets the score in [param galaxy]'s registry, with a truce where it ends a step of war.
static func apply(galaxy: Galaxy, a: Faction, b: Faction, score: int) -> void:
	var registry := galaxy.factions
	var moved := registry.moved_by(a, b, score)
	var steps := moved.map(_step_of.bind(registry))
	registry.set_score(a, b, score)
	for i in moved.size():
		var step := _step_of(moved[i], registry)
		if step < steps[i]:
			registry.truces[moved[i]] = NetworkTime.tick
		elif step > steps[i]:
			registry.truces.erase(moved[i])


## How far into war the pair [param p] is: 0 not at all, 3 everywhere (Hostility).
static func _step_of(p: Vector2i, registry: FactionRegistry) -> int:
	var score := Hostility.score(registry.get_by_id(p.x), registry.get_by_id(p.y))
	return [Hostility.CLAIMS, Hostility.BORDER, Hostility.WAR].filter(func(at: int) -> bool: return score <= at).size()


## Whether the hit [param by] landed on [param mine] is forgotten: done in a war that a truce ended since, and
## they don't fight where it is now. Asked when it matters (Hostility.hit_first), not cleared at the
## truce, so it holds too for one that is docked, or that a client can't see, as peace comes.
static func is_forgiven(mine: Ship, by: SpaceObject) -> bool:
	var theirs := by.faction_to(mine.faction)
	var truce: int = _truce(mine.faction, theirs)
	return mine.damage_log.tick_of_hit(by.ship_id) <= truce and not Hostility.hostile(mine.faction, theirs, by)


## Whether a shot of [param by]'s fired at [param tick] still belongs to a war with [param target]
## that ended as it flew, or just before.
static func is_of_old_war(by: Faction, target: Faction, tick: int) -> bool:
	return tick <= _truce(by, target) + TRUCE_TICKS


## The tick of the last truce between [param a] and [param b], or one before any other.
static func _truce(a: Faction, b: Faction) -> int:
	var registry: FactionRegistry = a.registry.get_ref() if a and a.registry and b else null
	return registry.truces.get(FactionRegistry.pair(a.faction_id, b.faction_id), NEVER) if registry else NEVER


## The claims on objectives their pilots may have by now: [the objective, the pilot].
static func _claims(galaxy: Galaxy) -> Array[Array]:
	var out: Array[Array] = []
	for o in galaxy.state.objectives.all():
		for id in o.claims:
			var pilot := galaxy.zones.character_by_pilot_id(id)
			if pilot and not o.is_closed() and _may_have(galaxy, o, pilot):
				out.append([o, pilot])
	return out


## Releases those of [param claims] that a war has taken from their pilots: a station's Earthforce pilot
## flies, and is paid for, no patrol of a side Earthforce is at war with.
static func _release_claims(galaxy: Galaxy, claims: Array[Array]) -> void:
	for claim in claims:
		var o: Objective = claim[0]
		var pilot: Character = claim[1]
		if not _may_have(galaxy, o, pilot):
			galaxy.state.objectives.release(o.id, pilot.pilot_id)
			if pilot.is_player() and pilot.current_ship:
				pilot.current_ship.comms.tell("Order withdrawn: your sides are at war")


static func _may_have(galaxy: Galaxy, o: Objective, pilot: Character) -> bool:
	return galaxy.state.objectives.is_for(o, pilot.faction, galaxy.factions, pilot.wing_carrier_id)
