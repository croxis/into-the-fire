class_name ScoreCommands
extends RefCounted
## The host's console command (LimboConsole, the ` key) that shows and sets the scores factions
## share (FactionScores, #122). Only where the world is hosted: a joined player's console refuses.
##
## A score covers the factions below both, unless they have one of their own. So it says
## where a pair's score comes from, and after a change which others moved and which did not.

const USAGE := "faction_score \"Narn Regime\" \"Earth Alliance\" -20"

var _galaxy: Galaxy


func _init(galaxy: Galaxy) -> void:
	_galaxy = galaxy


## Adds the command to the console (once per run: entry.gd).
func register() -> void:
	LimboConsole.register_command(faction_score, "faction_score",
			"Show or set the score two factions share, 0 neutral, -30 war: " + USAGE
			+ ". Without a number: what it is; one faction: all of its scores; none: every score set (host only)")


func faction_score(faction := "", other := "", score := "") -> void:
	if not _galaxy.multiplayer.is_server():
		LimboConsole.warn("Only the host can see or set scores here")
	else:
		LimboConsole.info(answer(faction, other, score))


## What the command says to the host, having done it.
func answer(faction := "", other := "", score := "") -> String:
	if not _galaxy.has_world():
		return "No world is running."
	if faction.is_empty():
		return _all_set()
	var sides: Array[Faction] = []
	for title: String in [faction, other]:
		if title.is_empty():
			continue
		var found := _galaxy.factions.names_like(title)
		if found.size() != 1:
			return ("No faction called \"%s\"." if found.is_empty() else "\"%s\" matches several factions.") % title
		sides.append(found[0])
	if sides.size() == 1:
		return _scores_of(sides[0])
	if score.is_empty():
		if FactionScores.are_one_side(sides[0], sides[1]):
			return _sentence(FactionScores.refusal(_galaxy.factions, sides[0], sides[1], 0))
		return "\n".join(PackedStringArray([_line(sides[0], sides[1])]) + _others(sides[0], sides[1]))
	if not score.is_valid_int() or absf(score.to_float()) > FactionScores.LIMIT:  # As a float: to_int fails past 64 bits.
		return "\"%s\" is no score: a whole number from -%d to %d. For example: %s" % [
				score, FactionScores.LIMIT, FactionScores.LIMIT, USAGE]
	return _change(sides[0], sides[1], score.to_int())


func _change(a: Faction, b: Faction, score: int) -> String:
	var before := Hostility.score(a, b)
	var moved := _galaxy.factions.moved_by(a, b, score)
	var why := FactionScores.change_to(_galaxy, a, b, score)
	if why:
		return "Not changed: %s." % why
	var out := PackedStringArray(["%s It was %d." % [_line(a, b), before]])
	moved.erase(FactionRegistry.pair(a.faction_id, b.faction_id))
	if moved:
		out.append("Changed with it: %s." % "; ".join(moved.map(_names_of)))
	out.append_array(_others(a, b))
	return "\n".join(out)


func _all_set() -> String:
	var out := PackedStringArray()
	var scores := _galaxy.factions.scores()
	for p: Vector2i in scores:
		out.append(_line(_galaxy.factions.get_by_id(p.x), _galaxy.factions.get_by_id(p.y)))
	if out.is_empty():
		return "No scores are set: all factions are neutral."
	return "Each covers the factions below both, unless they have one of their own:\n" + "\n".join(out)


func _scores_of(f: Faction) -> String:
	var out := PackedStringArray()
	for other in _galaxy.factions.all():
		if other != f and not f.is_a_parent(other) and not other.is_a_parent(f):
			out.append(_line(f, other))
	return "\n".join(out) if out else "%s has nobody to share a score with." % f.resource_name


## "Babylon 5 and Narn Regime: -20, war on their border (from Earth Alliance and Narn Regime)."
func _line(a: Faction, b: Faction) -> String:
	var score := Hostility.score(a, b)
	var from := Hostility.deciding_pair(a, b)
	var notes := PackedStringArray()
	if from != Vector2i.ZERO and from != FactionRegistry.pair(a.faction_id, b.faction_id):
		notes.append("from %s" % _names_of(from))
	if _galaxy.factions.is_locked(a, b):
		notes.append("locked")
	return "%s and %s: %d, %s%s." % [a.resource_name, b.resource_name, score, _meaning(score),
			" (%s)" % ", ".join(notes) if notes else ""]


## The pairs below [param a] and [param b] that go by a score of their own, or of others between, if any.
func _others(a: Faction, b: Faction) -> PackedStringArray:
	var apart := PackedStringArray()
	var key := FactionRegistry.pair(a.faction_id, b.faction_id)
	if _galaxy.factions.own_score(a.faction_id, b.faction_id) == null:
		return apart
	for mine in _with_those_below(a):
		for theirs in _with_those_below(b):
			if Hostility.deciding_pair(mine, theirs) != key:
				apart.append("%s and %s (%d)" % [mine.resource_name, theirs.resource_name, Hostility.score(mine, theirs)])
	return PackedStringArray(["Not covered by it: %s." % "; ".join(apart)]) if apart else apart


func _with_those_below(f: Faction) -> Array[Faction]:
	return _galaxy.factions.all().filter(func(o: Faction) -> bool: return o == f or o.is_a_parent(f))


func _names_of(p: Vector2i) -> String:
	return "%s and %s" % [_galaxy.factions.get_by_id(p.x).resource_name, _galaxy.factions.get_by_id(p.y).resource_name]


static func _meaning(score: int) -> String:
	if score <= Hostility.WAR:
		return "war everywhere"
	if score <= Hostility.BORDER:
		return "war on their border and in systems each controls"
	if score <= Hostility.CLAIMS:
		return "each attacks in systems it controls"
	return "no fighting"


static func _sentence(why: String) -> String:
	return why.left(1).to_upper() + why.substr(1) + "."
